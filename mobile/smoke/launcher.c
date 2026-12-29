/* Loads the smoke test the way an APK does: dlopen without RTLD_GLOBAL, so that dlsym(RTLD_DEFAULT)
   only sees Lean if the lookup falls back to the caller's own library group. */
#include <dlfcn.h>
#include <stdio.h>
int main(int argc, char **argv) {
    void *h = dlopen("libsmoke.so", RTLD_NOW | RTLD_LOCAL);
    int (*run)(int, char **) = h ? (int (*)(int, char **))dlsym(h, "main") : 0;
    if (!run) { fprintf(stderr, "%s\n", dlerror()); return 1; }
    return run(argc, argv);
}
