#pragma once

#include <glib.h>
#include <malloc.h>

static constexpr int kMemoryPools = 4;
static constexpr guint kReturnEverySeconds = 120;

inline gpointer return_free_memory(gpointer) {
  malloc_trim(0);
  return nullptr;
}

inline gboolean schedule_memory_return(gpointer) {
  GThread* thread = g_thread_try_new("memory-return", return_free_memory, nullptr, nullptr);
  if (thread != nullptr) g_thread_unref(thread);
  return G_SOURCE_CONTINUE;
}

inline void keep_memory_small() {
  mallopt(M_ARENA_MAX, kMemoryPools);
  g_timeout_add_seconds(kReturnEverySeconds, schedule_memory_return, nullptr);
}
