/* The embedding sequence an app has to follow, as a command-line program.
   usage: smoke <packed-dir | olean-root[:root...]> <Module[+Module...][,...]> */
#include <lean/lean.h>
#include <pthread.h>
#include <stdio.h>
#include <time.h>
#ifdef __APPLE__
#include <mach/mach.h>
#endif

void lean_initialize(void);
void lean_init_task_manager(void);
void lean_io_mark_end_initialization(void);
lean_object *initialize_Smoke(uint8_t builtin);
lean_object *smoke_run(lean_object *path, lean_object *mods);

/* memory the OS charges to us: what iOS's jetsam looks at, resp. private dirty + swap */
uint32_t smoke_footprint_mb(void) {
#ifdef __APPLE__
    task_vm_info_data_t info;
    mach_msg_type_number_t n = TASK_VM_INFO_COUNT;
    if (task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &n)) return 0;
    return (uint32_t)(info.phys_footprint >> 20);
#else
    char line[256];
    unsigned long kb, sum = 0;
    FILE *f = fopen("/proc/self/smaps_rollup", "r");
    if (!f) return 0;
    while (fgets(line, sizeof line, f))
        if (sscanf(line, "Private_Dirty: %lu", &kb) == 1 || sscanf(line, "Swap: %lu", &kb) == 1) sum += kb;
    fclose(f);
    return (uint32_t)(sum >> 10);
#endif
}

static char **g_argv;
static int g_rc = 1;

static void *lean_thread(void *unused) {
    struct timespec a, b;
    clock_gettime(CLOCK_MONOTONIC, &a);
    lean_initialize(); /* runtime + Init + Std + Lean, with builtin elaborators */
    lean_object *r = initialize_Smoke(1);
    if (lean_io_result_is_ok(r)) {
        lean_dec_ref(r);
        lean_io_mark_end_initialization();
        lean_init_task_manager();
        clock_gettime(CLOCK_MONOTONIC, &b);
        printf("init %ld ms, footprint %u MB\n",
               (b.tv_sec - a.tv_sec) * 1000 + (b.tv_nsec - a.tv_nsec) / 1000000, smoke_footprint_mb());
        fflush(stdout);
        r = smoke_run(lean_mk_string(g_argv[1]), lean_mk_string(g_argv[2]));
    }
    if (lean_io_result_is_ok(r)) g_rc = 0; else lean_io_result_show_error(r);
    lean_dec(r);
    fflush(stdout);
    return 0;
}

int main(int argc, char **argv) {
    if (argc != 3) { fprintf(stderr, "usage: smoke <olean-roots> <modules>\n"); return 2; }
    g_argv = argv;
    /* iOS main threads have 1 MB of stack, secondary ones 512 KB: always bring your own. */
    pthread_attr_t attr;
    pthread_t t;
    pthread_attr_init(&attr);
    pthread_attr_setstacksize(&attr, 256u << 20);
    if (pthread_create(&t, &attr, lean_thread, 0)) return 3;
    pthread_join(t, 0);
    return g_rc;
}
