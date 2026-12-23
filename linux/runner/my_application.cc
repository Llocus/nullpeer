#include "my_application.h"


#include <dlfcn.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>
#include <flutter_linux/flutter_linux.h>
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"
#include "patch_loader.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  GtkWindow* window;
  FlMethodChannel* window_channel;
  gboolean start_hidden;
  gboolean start_minimized;
  gboolean tray_ok;
  gboolean quitting;
  void* indicator;
  gchar* icon_dir;
  gboolean focused;
  gchar* geometry;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static void notify_focus(MyApplication* self);

static void notify_visibility(MyApplication* self, gboolean visible) {
  if (self->window_channel == nullptr) return;
  fl_method_channel_invoke_method(self->window_channel, "visibilityChanged",
                                  fl_value_new_bool(visible), nullptr, nullptr,
                                  nullptr);
}

static void show_window(MyApplication* self) {
  if (self->window == nullptr) return;
  gtk_widget_show(GTK_WIDGET(self->window));
  gtk_window_deiconify(self->window);
  gtk_window_present_with_time(self->window, GDK_CURRENT_TIME);
  notify_visibility(self, TRUE);
  notify_focus(self);
}

static void hide_window(MyApplication* self) {
  if (self->window == nullptr) return;
  gtk_widget_hide(GTK_WIDGET(self->window));
  notify_visibility(self, FALSE);
  notify_focus(self);
}

static void quit_app(MyApplication* self) {
  self->quitting = TRUE;
  g_application_quit(G_APPLICATION(self));
}

static gboolean window_delete_cb(GtkWidget* widget, GdkEvent* event,
                                 MyApplication* self) {
  if (self->tray_ok && !self->quitting) {
    hide_window(self);
    return TRUE;
  }
  return FALSE;
}

static void tray_open_cb(GtkMenuItem* item, MyApplication* self) {
  show_window(self);
}

static void tray_quit_cb(GtkMenuItem* item, MyApplication* self) {
  quit_app(self);
}

typedef void* (*AppIndicatorNewFn)(const gchar*, const gchar*, int);
typedef void (*AppIndicatorSetStatusFn)(void*, int);
typedef void (*AppIndicatorSetMenuFn)(void*, GtkMenu*);
typedef void (*AppIndicatorSetIconThemePathFn)(void*, const gchar*);
typedef void (*AppIndicatorSetTitleFn)(void*, const gchar*);
typedef void (*AppIndicatorSetSecondaryTargetFn)(void*, GtkWidget*);
typedef void (*AppIndicatorSetIconFullFn)(void*, const gchar*, const gchar*);

static AppIndicatorSetIconFullFn indicator_set_icon_full = nullptr;
static AppIndicatorSetTitleFn indicator_set_title = nullptr;

static gboolean create_tray(MyApplication* self, const gchar* icon_dir) {
  void* lib = dlopen("libayatana-appindicator3.so.1", RTLD_LAZY);
  if (lib == nullptr) lib = dlopen("libappindicator3.so.1", RTLD_LAZY);
  if (lib == nullptr) return FALSE;

  auto indicator_new = (AppIndicatorNewFn)dlsym(lib, "app_indicator_new");
  auto set_status = (AppIndicatorSetStatusFn)dlsym(lib, "app_indicator_set_status");
  auto set_menu = (AppIndicatorSetMenuFn)dlsym(lib, "app_indicator_set_menu");
  auto set_theme_path =
      (AppIndicatorSetIconThemePathFn)dlsym(lib, "app_indicator_set_icon_theme_path");
  auto set_title = (AppIndicatorSetTitleFn)dlsym(lib, "app_indicator_set_title");
  auto set_secondary = (AppIndicatorSetSecondaryTargetFn)dlsym(
      lib, "app_indicator_set_secondary_activate_target");
  if (indicator_new == nullptr || set_status == nullptr || set_menu == nullptr) {
    return FALSE;
  }

  void* indicator = indicator_new("nullpeer", "app_icon", 1);
  if (indicator == nullptr) return FALSE;
  self->indicator = indicator;
  indicator_set_title = set_title;
  indicator_set_icon_full = (AppIndicatorSetIconFullFn)dlsym(lib, "app_indicator_set_icon_full");
  if (set_theme_path != nullptr && icon_dir != nullptr) set_theme_path(indicator, icon_dir);
  if (set_title != nullptr) set_title(indicator, "NullPeer");

  GtkWidget* menu = gtk_menu_new();
  const gchar* language = g_get_language_names()[0];
  const gboolean portuguese = g_str_has_prefix(language, "pt");
  const gboolean spanish = g_str_has_prefix(language, "es");
  GtkWidget* open_item = gtk_menu_item_new_with_label(portuguese || spanish ? "Abrir NullPeer" : "Open NullPeer");
  GtkWidget* separator = gtk_separator_menu_item_new();
  GtkWidget* quit_item = gtk_menu_item_new_with_label(portuguese ? "Sair" : spanish ? "Salir" : "Quit");
  g_signal_connect(open_item, "activate", G_CALLBACK(tray_open_cb), self);
  g_signal_connect(quit_item, "activate", G_CALLBACK(tray_quit_cb), self);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), open_item);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), separator);
  gtk_menu_shell_append(GTK_MENU_SHELL(menu), quit_item);
  gtk_widget_show_all(menu);

  set_menu(indicator, GTK_MENU(menu));
  if (set_secondary != nullptr) set_secondary(indicator, open_item);
  set_status(indicator, 1);
  return TRUE;
}

static void notify_focus(MyApplication* self) {
  if (self->window_channel == nullptr || self->window == nullptr) return;
  GdkWindow* gdk_window = gtk_widget_get_window(GTK_WIDGET(self->window));
  gboolean iconified = gdk_window != nullptr && (gdk_window_get_state(gdk_window) & GDK_WINDOW_STATE_ICONIFIED);
  gboolean focused = gtk_widget_get_visible(GTK_WIDGET(self->window)) && gtk_window_is_active(self->window) && !iconified;
  if (focused) gtk_window_set_urgency_hint(self->window, FALSE);
  if (focused == self->focused) return;
  self->focused = focused;
  fl_method_channel_invoke_method(self->window_channel, "focusChanged", fl_value_new_bool(focused), nullptr, nullptr, nullptr);
}

static void window_active_cb(GObject* object, GParamSpec* spec, MyApplication* self) {
  notify_focus(self);
}

static gboolean window_state_cb(GtkWidget* widget, GdkEventWindowState* event, MyApplication* self) {
  notify_focus(self);
  return FALSE;
}

static void emit_launcher_count(const gchar* uri, gint64 count) {
  GDBusConnection* bus = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
  if (bus == nullptr) return;
  GVariantBuilder properties;
  g_variant_builder_init(&properties, G_VARIANT_TYPE("a{sv}"));
  g_variant_builder_add(&properties, "{sv}", "count", g_variant_new_int64(count));
  g_variant_builder_add(&properties, "{sv}", "count-visible", g_variant_new_boolean(count > 0));
  g_dbus_connection_emit_signal(bus, nullptr, "/com/nullpeer/app", "com.canonical.Unity.LauncherEntry", "Update",
                                g_variant_new("(sa{sv})", uri, &properties), nullptr);
  g_object_unref(bus);
}

static gboolean copy_image(FlValue* args) {
  if (args == nullptr || fl_value_get_type(args) != FL_VALUE_TYPE_UINT8_LIST) return FALSE;
  g_autoptr(GdkPixbufLoader) loader = gdk_pixbuf_loader_new();
  gboolean written = gdk_pixbuf_loader_write(loader, fl_value_get_uint8_list(args), fl_value_get_length(args), nullptr);
  gboolean closed = gdk_pixbuf_loader_close(loader, nullptr);
  GdkPixbuf* image = written && closed ? gdk_pixbuf_loader_get_pixbuf(loader) : nullptr;
  if (image == nullptr) return FALSE;
  GtkClipboard* clipboard = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
  gtk_clipboard_set_image(clipboard, image);
  gtk_clipboard_store(clipboard);
  return TRUE;
}

static void set_badge(MyApplication* self, FlValue* args) {
  gint64 count = 0;
  if (args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_MAP) {
    FlValue* value = fl_value_lookup_string(args, "count");
    if (value != nullptr && fl_value_get_type(value) == FL_VALUE_TYPE_INT) count = fl_value_get_int(value);
  }
  emit_launcher_count("application://nullpeer.desktop", count);
  if (self->window != nullptr && count > 0 && !self->focused) gtk_window_set_urgency_hint(self->window, TRUE);
  if (count == 0 && self->window != nullptr) gtk_window_set_urgency_hint(self->window, FALSE);
  if (self->indicator == nullptr) return;
  if (indicator_set_icon_full != nullptr) {
    g_autofree gchar* badge = self->icon_dir == nullptr ? nullptr : g_build_filename(self->icon_dir, "nullpeer-badge.png", nullptr);
    gboolean dot = count > 0 && badge != nullptr && g_file_test(badge, G_FILE_TEST_EXISTS);
    indicator_set_icon_full(self->indicator, dot ? badge : "app_icon", "NullPeer");
  }
  if (indicator_set_title != nullptr) {
    g_autofree gchar* title = count > 0 ? g_strdup_printf("NullPeer (%" G_GINT64_FORMAT ")", count) : g_strdup("NullPeer");
    indicator_set_title(self->indicator, title);
  }
}

static void window_method_cb(FlMethodChannel* channel, FlMethodCall* call,
                             gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  const gchar* method = fl_method_call_get_name(call);
  g_autoptr(FlMethodResponse) response = nullptr;

  if (g_strcmp0(method, "isVisible") == 0) {
    gboolean visible = self->window != nullptr &&
                       gtk_widget_get_visible(GTK_WIDGET(self->window));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(fl_value_new_bool(visible)));
  } else if (g_strcmp0(method, "hasTray") == 0) {
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(fl_value_new_bool(self->tray_ok)));
  } else if (g_strcmp0(method, "geometry") == 0) {
    gint x = 0, y = 0, w = 1280, h = 720;
    gboolean maximized = FALSE;
    if (self->window != nullptr) {
      gtk_window_get_position(self->window, &x, &y);
      gtk_window_get_size(self->window, &w, &h);
      maximized = gtk_window_is_maximized(self->window);
    }
    g_autofree gchar* geo = g_strdup_printf("%d,%d,%d,%d,%d", x, y, w, h, maximized ? 1 : 0);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(fl_value_new_string(geo)));
  } else if (g_strcmp0(method, "isMinimized") == 0) {
    gboolean minimized = FALSE;
    if (self->window != nullptr) {
      GdkWindow* gdk_window = gtk_widget_get_window(GTK_WIDGET(self->window));
      minimized = gdk_window != nullptr &&
                  (gdk_window_get_state(gdk_window) & GDK_WINDOW_STATE_ICONIFIED);
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(fl_value_new_bool(minimized)));
  } else if (g_strcmp0(method, "show") == 0) {
    show_window(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "attention") == 0) {
    show_window(self);
    if (self->window != nullptr) gtk_window_set_urgency_hint(self->window, TRUE);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "hide") == 0) {
    if (self->tray_ok) hide_window(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "setFullscreen") == 0) {
    FlValue* args = fl_method_call_get_args(call);
    gboolean on = args != nullptr && fl_value_get_type(args) == FL_VALUE_TYPE_BOOL && fl_value_get_bool(args);
    if (self->window != nullptr) {
      if (on) gtk_window_fullscreen(self->window); else gtk_window_unfullscreen(self->window);
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "setBadge") == 0) {
    set_badge(self, fl_method_call_get_args(call));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (g_strcmp0(method, "copyImage") == 0) {
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(fl_value_new_bool(copy_image(fl_method_call_get_args(call)))));
  } else if (g_strcmp0(method, "isFocused") == 0) {
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(fl_value_new_bool(self->focused)));
  } else if (g_strcmp0(method, "quit") == 0) {
    quit_app(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(call, response, nullptr);
}

static void first_frame_cb(MyApplication* self, FlView* view) {
  if (self->start_hidden && self->tray_ok) {
    notify_visibility(self, FALSE);
    notify_focus(self);
    return;
  }
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
  if (self->start_minimized && self->window != nullptr) {
    gtk_window_iconify(self->window);
  }
  notify_visibility(self, TRUE);
  notify_focus(self);
}

static const gint badge_side = 64;

static void write_badge(const gchar* dir, const gchar* icon_path) {
  g_autoptr(GdkPixbuf) icon = gdk_pixbuf_new_from_file_at_scale(icon_path, badge_side, badge_side, TRUE, nullptr);
  if (icon == nullptr) return;
  const double side = badge_side;
  const double radius = side * 0.2;
  const double center_x = side - radius - side * 0.04;
  const double center_y = radius + side * 0.04;
  g_autofree gchar* path = g_build_filename(dir, "nullpeer-badge.png", nullptr);
  cairo_surface_t* surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, badge_side, badge_side);
  cairo_t* cr = cairo_create(surface);
  gdk_cairo_set_source_pixbuf(cr, icon, 0, 0);
  cairo_paint(cr);
  cairo_arc(cr, center_x, center_y, radius + side * 0.04, 0, 2 * G_PI);
  cairo_set_source_rgb(cr, 0x0B / 255.0, 0x0F / 255.0, 0x14 / 255.0);
  cairo_fill(cr);
  cairo_arc(cr, center_x, center_y, radius, 0, 2 * G_PI);
  cairo_set_source_rgb(cr, 1.0, 0x3B / 255.0, 0x4A / 255.0);
  cairo_fill(cr);
  cairo_destroy(cr);
  cairo_surface_write_to_png(surface, path);
  cairo_surface_destroy(surface);
}

static gchar* tray_icon_dir(const gchar* bundled) {
  if (bundled == nullptr) return nullptr;
  g_autofree gchar* dir = g_build_filename(g_get_user_cache_dir(), APPLICATION_ID, "tray", nullptr);
  if (g_mkdir_with_parents(dir, 0700) != 0) return g_strdup(bundled);
  g_autofree gchar* source_path = g_build_filename(bundled, "app_icon.png", nullptr);
  g_autofree gchar* target_path = g_build_filename(dir, "app_icon.png", nullptr);
  g_autoptr(GFile) source = g_file_new_for_path(source_path);
  g_autoptr(GFile) target = g_file_new_for_path(target_path);
  if (!g_file_copy(source, target, G_FILE_COPY_OVERWRITE, nullptr, nullptr, nullptr, nullptr)) return g_strdup(bundled);
  write_badge(dir, target_path);
  return g_strdup(dir);
}

static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  if (self->window != nullptr) {
    show_window(self);
    return;
  }

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;

  gboolean use_header_bar = TRUE;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "NullPeer");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

    GtkCssProvider* css_provider = gtk_css_provider_new();
    const gchar* header_css =
        "window.csd decoration, decoration {"
        "  border: none;"
        "  box-shadow: none;"
        "}"
        "window headerbar.titlebar, headerbar, .titlebar, window headerbar {"
        "  min-height: 28px;"
        "  padding-top: 0px;"
        "  padding-bottom: 0px;"
        "  padding-left: 6px;"
        "  padding-right: 6px;"
        "  margin: 0px;"
        "  background-color: #0E0E0E;"
        "  background-image: none;"
        "  border-top: none;"
        "  border-top-width: 0px;"
        "  border-left: none;"
        "  border-right: none;"
        "  border-bottom: 1px solid #141414;"
        "  box-shadow: none;"
        "  outline: none;"
        "}"
        "headerbar .title, .titlebar .title {"
        "  font-size: 11px;"
        "  font-weight: 500;"
        "  color: #9E9E9E;"
        "  padding: 0px;"
        "  margin: 0px;"
        "}"
        "headerbar box {"
        "  min-height: 22px;"
        "  padding: 0px;"
        "  margin: 0px;"
        "}"
        "headerbar button.titlebutton {"
        "  min-height: 22px;"
        "  min-width: 24px;"
        "  padding: 0px 4px;"
        "  margin: 0px 1px;"
        "}";
    gtk_css_provider_load_from_data(css_provider, header_css, -1, nullptr);
    gtk_style_context_add_provider_for_screen(
        gdk_screen_get_default(), GTK_STYLE_PROVIDER(css_provider),
        GTK_STYLE_PROVIDER_PRIORITY_USER);
    g_object_unref(css_provider);
  } else {
    gtk_window_set_title(window, "NullPeer");
  }

  gtk_window_set_default_size(window, 1280, 720);
  if (self->geometry != nullptr) {
    gint x = 0, y = 0, w = 0, h = 0, maximized = 0;
    if (sscanf(self->geometry, "%d,%d,%d,%d,%d", &x, &y, &w, &h, &maximized) == 5) {
      if (w > 200 && h > 200) gtk_window_set_default_size(window, w, h);
      gtk_window_move(window, x, y);
      if (maximized) gtk_window_maximize(window);
    }
  }

  g_autofree gchar* exe_path = g_file_read_link("/proc/self/exe", nullptr);
  g_autofree gchar* icon_dir = nullptr;
  if (exe_path != nullptr) {
    g_autofree gchar* exe_dir = g_path_get_dirname(exe_path);
    icon_dir = g_build_filename(exe_dir, "data", "flutter_assets", "assets", "images", nullptr);
    g_autofree gchar* icon_path = g_build_filename(icon_dir, "app_icon.png", nullptr);
    if (g_file_test(icon_path, G_FILE_TEST_EXISTS)) {
      gtk_window_set_icon_from_file(window, icon_path, nullptr);
      gtk_window_set_default_icon_from_file(icon_path, nullptr);
    }
  }

  self->icon_dir = tray_icon_dir(icon_dir);
  self->focused = TRUE;
  self->tray_ok = create_tray(self, self->icon_dir);
  g_signal_connect(window, "delete-event", G_CALLBACK(window_delete_cb), self);
  g_signal_connect(window, "notify::is-active", G_CALLBACK(window_active_cb), self);
  g_signal_connect(window, "window-state-event", G_CALLBACK(window_state_cb), self);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  g_autofree gchar* patch = patch_loader_active_library(APPLICATION_ID, FLUTTER_VERSION);
  if (patch != nullptr) {
    fl_dart_project_set_aot_library_path(project, patch);
  }
  fl_dart_project_set_enable_impeller(project, TRUE);
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->window_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)), "nullpeer/window",
      FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->window_channel, window_method_cb,
                                            self, nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

static void primary_vanished_cb(GDBusConnection* connection, const gchar* name,
                                gpointer data) {
  gboolean* gone = static_cast<gboolean*>(data);
  *gone = TRUE;
}

static gboolean wait_timeout_cb(gpointer data) {
  gboolean* timed_out = static_cast<gboolean*>(data);
  *timed_out = TRUE;
  return G_SOURCE_REMOVE;
}

static gboolean primary_exits_soon(GApplication* application) {
  GDBusConnection* bus = g_application_get_dbus_connection(application);
  if (bus == nullptr) return FALSE;
  gboolean gone = FALSE;
  gboolean timed_out = FALSE;
  guint watch = g_bus_watch_name_on_connection(
      bus, APPLICATION_ID, G_BUS_NAME_WATCHER_FLAGS_NONE, nullptr,
      primary_vanished_cb, &gone, nullptr);
  guint timer = g_timeout_add(5000, wait_timeout_cb, &timed_out);
  while (!gone && !timed_out) g_main_context_iteration(nullptr, TRUE);
  g_bus_unwatch_name(watch);
  if (!timed_out) g_source_remove(timer);
  return gone;
}

static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  GPtrArray* dart_args = g_ptr_array_new();
  for (gchar** arg = *arguments + 1; *arg != nullptr; arg++) {
    if (g_strcmp0(*arg, "--hidden") == 0) {
      self->start_hidden = TRUE;
    } else if (g_strcmp0(*arg, "--minimized") == 0) {
      self->start_minimized = TRUE;
    } else if (g_str_has_prefix(*arg, "--geometry=")) {
      g_free(self->geometry);
      self->geometry = g_strdup(*arg + strlen("--geometry="));
    } else {
      g_ptr_array_add(dart_args, g_strdup(*arg));
    }
  }
  g_ptr_array_add(dart_args, nullptr);
  self->dart_entrypoint_arguments = (char**)g_ptr_array_free(dart_args, FALSE);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  if (g_application_get_is_remote(application)) {
    g_application_activate(application);
    if (primary_exits_soon(application)) {
      execv("/proc/self/exe", *arguments);
    }
    *exit_status = 0;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

static void my_application_startup(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

static void my_application_shutdown(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  g_clear_object(&self->window_channel);
  g_clear_pointer(&self->geometry, g_free);
  g_clear_pointer(&self->icon_dir, g_free);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  g_set_prgname(APPLICATION_ID);
  g_set_application_name("NullPeer");

#ifdef NDEBUG
  GApplicationFlags flags = (GApplicationFlags)0;
  if (g_getenv("NULLPEER_MULTI_INSTANCE") != nullptr) flags = G_APPLICATION_NON_UNIQUE;
#else
  GApplicationFlags flags = G_APPLICATION_NON_UNIQUE;
#endif
  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     flags, nullptr));
}
