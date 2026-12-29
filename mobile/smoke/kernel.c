/* The kernel library with nothing around it: starts it, runs some cells, prints what comes back.
   usage: kernel <home>, where <home>/lib has the packed .olean files */
#include <pthread.h>
#include <stdio.h>
#include <string.h>

void hm_start(const char *home, void (*out)(const char *));
void hm_send(const char *line);

static pthread_mutex_t lock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t change = PTHREAD_COND_INITIALIZER;
static int ready, done, stopped;

static void out(const char *line) {
    printf("%.1500s\n", line);
    fflush(stdout);
    pthread_mutex_lock(&lock);
    if (strstr(line, "\"ready\"")) ready = 1;
    if (strstr(line, "\"stopped\"")) stopped = 1;
    if (strstr(line, "\"result\"")) done = 1;
    pthread_cond_signal(&change);
    pthread_mutex_unlock(&lock);
}

static void wait_for(int *what) {
    pthread_mutex_lock(&lock);
    while (!*what && !stopped) pthread_cond_wait(&change, &lock);
    pthread_mutex_unlock(&lock);
}

int main(int argc, char **argv) {
    if (argc != 2) return 2;
    hm_start(argv[1], out);
    wait_for(&ready);
    if (stopped) return 1;
    hm_send("{\"id\":1,\"method\":\"run\",\"params\":{\"from\":0,\"cells\":["
            "\"A := [a b; c d] in SL(2, \u2124)\\nB := [e f; g h] in SL(2, \u2124)\\nA * B\","
            "\"integrate x * exp x for x\\nfactor x^4 - 1\","
            "\"graph G := 0-1, 1-2, 2-3, 3-0\"]}}");
    wait_for(&done);
    return stopped;
}
