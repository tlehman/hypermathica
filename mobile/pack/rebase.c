/* rebase <first-address> <out-dir> < closure.txt
   Rewrites .olean/.ir.sig/.ir files so that their saved base addresses are consecutive, starting at
   <first-address>, instead of hashed over 127 TB. Lean mmaps such a file at its saved address, or
   else reads it into the heap and relocates it; phones have far smaller address spaces (39 bits on
   most Android kernels, less on iOS). This is the walk of `region_reader::read` in
   src/runtime/compact.cpp, done once ahead of time. */
#include <lean/lean.h>
typedef struct { int _mp_alloc, _mp_size; size_t *_mp_d; } mpz; /* GMP __mpz_struct */
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

enum { HEADER = 88, BASE_OFF = 80, ALIGN = 1 << 16 }; /* `olean_header` in src/library/module.cpp */
typedef struct { size_t old_base, new_base, size; } region;
static size_t next;

static void die(char const *what, char const *file) { fprintf(stderr, "rebase: %s: %s\n", what, file); exit(1); }

static region regs[2]; /* the file being read last; `.ir` may point into its `.ir.sig` */
static int nregs;
static char const *cur;

static size_t fix(size_t p) {
    if (p & 1) return p; /* scalar */
    for (int i = nregs; i-- > 0;)
        if (p >= regs[i].old_base && p < regs[i].old_base + regs[i].size) return p - regs[i].old_base + regs[i].new_base;
    die("pointer outside of the file", cur);
    return 0;
}

static void mkdirs(char *path) {
    for (char *p = path + 1; *p; p++)
        if (*p == '/') { *p = 0; mkdir(path, 0777); *p = '/'; }
}

static void rebase(char const *in, char *out) {
    cur = in;
    int fd = open(in, O_RDONLY);
    struct stat st;
    if (fd < 0 || fstat(fd, &st)) die("cannot open", in);
    char *b = malloc(st.st_size);
    for (off_t n = 0; n < st.st_size;) {
        ssize_t r = read(fd, b + n, st.st_size - n);
        if (r <= 0) die("cannot read", in);
        n += r;
    }
    close(fd);
    if (memcmp(b, "olean", 5) || b[5] != 4) die("not an .olean of version 4", in);
    size_t data_size;
    region *r = &regs[nregs++];
    memcpy(&r->old_base, b + BASE_OFF, 8);
    memcpy(&data_size, b + HEADER, 8);
    r->new_base = next;
    r->size = st.st_size;
    next = (next + st.st_size + ALIGN - 1) & ~(size_t)(ALIGN - 1);
    memcpy(b + BASE_OFF, &r->new_base, 8);

    char *p = b + HEADER + 8, *end = p + data_size;
    if (end + 4 > b + st.st_size || *(uint32_t *)end != 0) die("contains closures", in);
    *(size_t *)p = fix(*(size_t *)p); /* root */
    p += 8;
    while (p < end) {
        lean_object *o = (lean_object *)p;
        size_t *it = 0, n = 0, sz;
        switch (lean_ptr_tag(o)) {
        case LeanArray: it = (size_t *)lean_array_cptr(o); n = lean_array_size(o); sz = lean_array_byte_size(o); break;
        case LeanScalarArray: sz = lean_sarray_byte_size(o); break;
        case LeanString: sz = lean_string_byte_size(o); break;
        case LeanThunk: it = (size_t *)&lean_to_thunk(o)->m_value; n = 1; sz = sizeof(lean_thunk_object); break;
        case LeanRef: it = (size_t *)&lean_to_ref(o)->m_value; n = 1; sz = sizeof(lean_ref_object); break;
        case LeanTask: it = (size_t *)&lean_to_task(o)->m_value; n = 1; sz = sizeof(lean_task_object); break;
        case LeanMPZ: {
            mpz *z = (mpz *)(o + 1);
            it = (size_t *)&z->_mp_d;
            n = 1;
            sz = sizeof(lean_object) + sizeof *z + sizeof(size_t) * abs(z->_mp_size);
            break;
        }
        default:
            if (lean_ptr_tag(o) > LeanMaxCtorTag) die("unexpected object", in);
            it = (size_t *)lean_ctor_obj_cptr(o);
            n = lean_ctor_num_objs(o);
            sz = o->m_cs_sz;
        }
        for (; n; n--, it++) *it = fix(*it);
        p += (sz + 7) & ~(size_t)7;
    }
    mkdirs(out);
    fd = open(out, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (fd < 0) die("cannot create", out);
    for (off_t n = 0; n < st.st_size;) {
        ssize_t w = write(fd, b + n, st.st_size - n);
        if (w <= 0) die("cannot write", out);
        n += w;
    }
    close(fd);
    free(b);
}

int main(int argc, char **argv) {
    static char line[8192], out[4096], path[1024];
    if (argc != 3) die("usage: rebase <first-address> <out-dir>", "");
    next = strtoull(argv[1], 0, 0);
    size_t first = next, files = 0;
    snprintf(out, sizeof out, "%s/manifest.txt", argv[2]);
    mkdirs(out);
    FILE *man = fopen(out, "w");
    if (!man) die("cannot create", out);
    while (fgets(line, sizeof line, stdin)) {
        char *mod = strtok(line, " \n"), *olean = strtok(0, " \n"), *sig = strtok(0, " \n"), *ir = strtok(0, " \n");
        if (!mod || !olean) continue;
        size_t k = 0;
        for (char *c = mod; *c; c++)
            if (*c == '.') path[k++] = '/';
            else if (*c == (char)0xc2 || *c == (char)0xe2) path[k++] = *c; /* « » would be 2 bytes; not expected */
            else path[k++] = *c;
        path[k] = 0;
        nregs = 0;
        snprintf(out, sizeof out, "%s/%s.olean", argv[2], path); rebase(olean, out); files++;
        if (ir) {
            nregs = 0;
            snprintf(out, sizeof out, "%s/%s.ir.sig", argv[2], path); rebase(sig, out);
            snprintf(out, sizeof out, "%s/%s.ir", argv[2], path); rebase(ir, out);
            files += 2;
        }
        fprintf(man, "%s%s\n", mod, ir ? " ir" : "");
    }
    fclose(man);
    printf("%zu files, addresses %#zx..%#zx (%zu MB)\n", files, first, next, (next - first) >> 20);
    return 0;
}
