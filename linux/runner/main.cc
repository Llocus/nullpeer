#include <dlfcn.h>

#include "my_application.h"

static void load_mpv() {
  const char* names[] = {"libmpv.so.2", "libmpv.so.1", "libmpv.so"};
  for (const char* name : names) {
    if (dlopen(name, RTLD_NOW | RTLD_GLOBAL) != nullptr) return;
  }
}

int main(int argc, char** argv) {
  load_mpv();
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
