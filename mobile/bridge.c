/* The kernel inside an app: Lean on a thread of its own, and lines in and out. */
#include <lean/lean.h>
#include <pthread.h>
#include <stdlib.h>
#include <string.h>

void lean_initialize(void);
void lean_init_task_manager(void);
void lean_io_mark_end_initialization(void);
lean_object *initialize_hypermathica_Mobile(uint8_t builtin);
lean_object *hm_lean_start(lean_object *home);
lean_object *hm_lean_send(lean_object *server, lean_object *line);

#define API __attribute__((visibility("default")))

typedef struct line { struct line *next; char text[]; } line;
static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t more = PTHREAD_COND_INITIALIZER;
static line *first, **last = &first;
static void (*on_line)(const char *);
static char *home;

/* called by Lean, from any of its threads */
API lean_object *hm_out(b_lean_obj_arg s) {
    on_line(lean_string_cstr(s));
    return lean_io_result_mk_ok(lean_box(0));
}

static int failed(lean_object *r) {
    if (lean_io_result_is_ok(r)) return 0;
    lean_io_result_show_error(r);
    on_line("{\"event\":{\"stopped\":\"Lean could not start\"}}");
    return 1;
}

static void *run(void *unused) {
    (void)unused;
    lean_initialize();
    lean_object *r = initialize_hypermathica_Mobile(1);
    if (failed(r)) return 0;
    lean_dec_ref(r);
    lean_io_mark_end_initialization();
    lean_init_task_manager();
    r = hm_lean_start(lean_mk_string(home));
    if (failed(r)) return 0;
    lean_object *server = lean_io_result_take_value(r);
    lean_mark_mt(server);
    for (;;) {
        pthread_mutex_lock(&lock);
        while (!first) pthread_cond_wait(&more, &lock);
        line *l = first;
        if (!(first = l->next)) last = &first;
        pthread_mutex_unlock(&lock);
        lean_inc(server);
        r = hm_lean_send(server, lean_mk_string(l->text));
        if (!lean_io_result_is_ok(r)) lean_io_result_show_error(r);
        lean_dec(r);
        free(l);
    }
}

API void hm_start(const char *dir, void (*out)(const char *)) {
    pthread_attr_t attr;
    pthread_t t;
    if (home) return;
    home = strdup(dir);
    on_line = out;
    pthread_attr_init(&attr);
    /* elaboration recurses deeply, and a phone gives a thread 512 KB */
    pthread_attr_setstacksize(&attr, (size_t)256 << 20);
    pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED);
    if (pthread_create(&t, &attr, run, 0)) out("{\"event\":{\"stopped\":\"no memory for a thread\"}}");
}

API void hm_send(const char *text) {
    size_t n = strlen(text) + 1;
    line *l = malloc(sizeof *l + n);
    if (!l) return;
    l->next = 0;
    memcpy(l->text, text, n);
    pthread_mutex_lock(&lock);
    *last = l;
    last = &l->next;
    pthread_cond_signal(&more);
    pthread_mutex_unlock(&lock);
}
