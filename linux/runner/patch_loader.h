#ifndef RUNNER_PATCH_LOADER_H_
#define RUNNER_PATCH_LOADER_H_

#include <glib.h>

gchar* patch_loader_active_library(const gchar* application_id, const gchar* version);

#endif
