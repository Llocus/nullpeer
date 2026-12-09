#include "patch_loader.h"

#include <glib/gstdio.h>
#include <stdlib.h>
#include <string.h>

static const gint kMaxBootAttempts = 2;

static gchar* file_sha256(const gchar* path) {
  gchar* contents = nullptr;
  gsize length = 0;
  if (!g_file_get_contents(path, &contents, &length, nullptr)) {
    return nullptr;
  }
  gchar* digest = g_compute_checksum_for_data(G_CHECKSUM_SHA256, reinterpret_cast<const guchar*>(contents), length);
  g_free(contents);
  return digest;
}

static void clear_patches(const gchar* directory) {
  g_autoptr(GDir) dir = g_dir_open(directory, 0, nullptr);
  if (dir == nullptr) {
    return;
  }
  const gchar* name;
  while ((name = g_dir_read_name(dir)) != nullptr) {
    g_autofree gchar* path = g_build_filename(directory, name, nullptr);
    g_remove(path);
  }
}

gchar* patch_loader_active_library(const gchar* application_id, const gchar* version) {
  g_autofree gchar* directory = g_build_filename(g_get_user_data_dir(), application_id, "patches", nullptr);
  g_autofree gchar* manifest_path = g_build_filename(directory, "active", nullptr);
  g_autoptr(GKeyFile) manifest = g_key_file_new();
  g_autofree gchar* raw = nullptr;
  if (!g_file_get_contents(manifest_path, &raw, nullptr, nullptr)) {
    return nullptr;
  }
  g_autofree gchar* grouped = g_strconcat("[patch]\n", raw, nullptr);
  if (!g_key_file_load_from_data(manifest, grouped, -1, G_KEY_FILE_NONE, nullptr)) {
    clear_patches(directory);
    return nullptr;
  }
  g_autofree gchar* patch_version = g_key_file_get_string(manifest, "patch", "version", nullptr);
  g_autofree gchar* file = g_key_file_get_string(manifest, "patch", "file", nullptr);
  g_autofree gchar* expected = g_key_file_get_string(manifest, "patch", "sha256", nullptr);
  if (patch_version == nullptr || file == nullptr || expected == nullptr || g_strcmp0(patch_version, version) != 0 ||
      strchr(file, '/') != nullptr) {
    clear_patches(directory);
    return nullptr;
  }
  gchar* library = g_build_filename(directory, file, nullptr);
  g_autofree gchar* actual = file_sha256(library);
  if (actual == nullptr || g_strcmp0(actual, expected) != 0) {
    g_free(library);
    clear_patches(directory);
    return nullptr;
  }
  g_autofree gchar* attempts_path = g_build_filename(directory, "boot_attempts", nullptr);
  g_autofree gchar* attempts_raw = nullptr;
  gint attempts = 0;
  if (g_file_get_contents(attempts_path, &attempts_raw, nullptr, nullptr)) {
    attempts = atoi(attempts_raw);
  }
  if (attempts >= kMaxBootAttempts) {
    g_free(library);
    clear_patches(directory);
    g_autofree gchar* rejected_path = g_build_filename(directory, "rejected", nullptr);
    g_file_set_contents(rejected_path, expected, -1, nullptr);
    return nullptr;
  }
  g_autofree gchar* next = g_strdup_printf("%d", attempts + 1);
  g_file_set_contents(attempts_path, next, -1, nullptr);
  return library;
}
