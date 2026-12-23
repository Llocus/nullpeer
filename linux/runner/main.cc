#include <dlfcn.h>
#include <gio/gio.h>

#include "memory_return.h"
#include "my_application.h"

static void load_mpv() {
  const char* names[] = {"libmpv.so.2", "libmpv.so.1", "libmpv.so"};
  for (const char* name : names) {
    if (dlopen(name, RTLD_NOW | RTLD_GLOBAL) != nullptr) return;
  }
}

static void prefer_system_file_dialog() {
  if (g_getenv("GTK_USE_PORTAL") != nullptr) return;
  g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
  if (bus == nullptr) return;
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      bus, "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameHasOwner",
      g_variant_new("(s)", "org.freedesktop.portal.Desktop"), G_VARIANT_TYPE("(b)"), G_DBUS_CALL_FLAGS_NONE, 1000, nullptr,
      nullptr);
  gboolean owned = FALSE;
  if (reply != nullptr) g_variant_get(reply, "(b)", &owned);
  if (owned) g_setenv("GTK_USE_PORTAL", "1", FALSE);
}

int main(int argc, char** argv) {
  keep_memory_small();
  load_mpv();
  prefer_system_file_dialog();
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
