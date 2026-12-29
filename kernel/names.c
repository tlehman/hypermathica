/* The world has addresses of functions of the kernel in it, and names the program they are in, so
   that they can be moved when it is loaded. On macOS the name is the program's path, and then the
   world is lost when the app is moved. So here the kernel goes by one name, wherever it is. */
#ifdef __APPLE__
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <mach-o/ldsyms.h>

__attribute__((visibility("default"))) const char *_dyld_get_image_name(uint32_t i) {
    static const char *(*real)(uint32_t);
    if (_dyld_get_image_header(i) == (const struct mach_header *)&_mh_execute_header) return "hyperkernel";
    if (!real) real = (const char *(*)(uint32_t))dlsym(RTLD_NEXT, "_dyld_get_image_name");
    return real ? real(i) : 0;
}
#else
/* elsewhere the main program has no name */
typedef int nothing;
#endif
