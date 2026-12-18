#include "portal_screencast.h"

#include <cstdlib>

#ifdef HAVE_PIPEWIRE

#include <dlfcn.h>
#include <gio/gio.h>
#include <gio/gunixfdlist.h>
#include <unistd.h>

#include <algorithm>

#pragma GCC diagnostic push
#pragma GCC diagnostic ignored "-Wmissing-field-initializers"
#pragma GCC diagnostic ignored "-Wpedantic"
#pragma GCC diagnostic ignored "-Wgnu-statement-expression"
#pragma GCC diagnostic ignored "-Wc99-extensions"
#include <pipewire/pipewire.h>
#if __has_include(<spa/param/buffers.h>)
#include <spa/param/buffers.h>
#else
#include <spa/param/param.h>
#endif
#include <spa/param/video/format-utils.h>
#include <spa/pod/builder.h>
#pragma GCC diagnostic pop

#include "rtc_video_frame.h"

namespace flutter_webrtc_plugin {

namespace {

constexpr const char* kPortal = "org.freedesktop.portal.Desktop";
constexpr const char* kPortalPath = "/org/freedesktop/portal/desktop";
constexpr const char* kScreenCast = "org.freedesktop.portal.ScreenCast";
constexpr uint32_t kWindowSource = 2;
constexpr uint32_t kEmbeddedCursor = 2;

struct PipeWire {
  decltype(&pw_init) init = nullptr;
  decltype(&pw_thread_loop_new) loop_new = nullptr;
  decltype(&pw_thread_loop_get_loop) loop_get = nullptr;
  decltype(&pw_thread_loop_start) loop_start = nullptr;
  decltype(&pw_thread_loop_stop) loop_stop = nullptr;
  decltype(&pw_thread_loop_destroy) loop_destroy = nullptr;
  decltype(&pw_thread_loop_lock) lock = nullptr;
  decltype(&pw_thread_loop_unlock) unlock = nullptr;
  decltype(&pw_context_new) context_new = nullptr;
  decltype(&pw_context_destroy) context_destroy = nullptr;
  decltype(&pw_context_connect_fd) connect_fd = nullptr;
  decltype(&pw_core_disconnect) core_disconnect = nullptr;
  decltype(&pw_stream_new) stream_new = nullptr;
  decltype(&pw_stream_add_listener) stream_listen = nullptr;
  decltype(&pw_stream_connect) stream_connect = nullptr;
  decltype(&pw_stream_destroy) stream_destroy = nullptr;
  decltype(&pw_stream_dequeue_buffer) dequeue = nullptr;
  decltype(&pw_stream_queue_buffer) queue = nullptr;
  decltype(&pw_stream_update_params) update_params = nullptr;
  decltype(&pw_proxy_destroy) proxy_destroy = nullptr;
  bool ready = false;
};

template <typename T>
bool Bind(void* library, const char* name, T& target) {
  target = reinterpret_cast<T>(dlsym(library, name));
  return target != nullptr;
}

const PipeWire& Library() {
  static PipeWire pw = [] {
    PipeWire result;
    void* library = dlopen("libpipewire-0.3.so.0", RTLD_NOW | RTLD_LOCAL);
    if (!library) {
      return result;
    }
    bool bound = Bind(library, "pw_init", result.init) &&
                 Bind(library, "pw_thread_loop_new", result.loop_new) &&
                 Bind(library, "pw_thread_loop_get_loop", result.loop_get) &&
                 Bind(library, "pw_thread_loop_start", result.loop_start) &&
                 Bind(library, "pw_thread_loop_stop", result.loop_stop) &&
                 Bind(library, "pw_thread_loop_destroy", result.loop_destroy) &&
                 Bind(library, "pw_thread_loop_lock", result.lock) &&
                 Bind(library, "pw_thread_loop_unlock", result.unlock) &&
                 Bind(library, "pw_context_new", result.context_new) &&
                 Bind(library, "pw_context_destroy", result.context_destroy) &&
                 Bind(library, "pw_context_connect_fd", result.connect_fd) &&
                 Bind(library, "pw_core_disconnect", result.core_disconnect) &&
                 Bind(library, "pw_stream_new", result.stream_new) &&
                 Bind(library, "pw_stream_add_listener", result.stream_listen) &&
                 Bind(library, "pw_stream_connect", result.stream_connect) &&
                 Bind(library, "pw_stream_destroy", result.stream_destroy) &&
                 Bind(library, "pw_stream_dequeue_buffer", result.dequeue) &&
                 Bind(library, "pw_stream_queue_buffer", result.queue) &&
                 Bind(library, "pw_stream_update_params", result.update_params) &&
                 Bind(library, "pw_proxy_destroy", result.proxy_destroy);
    if (bound) {
      result.init(nullptr, nullptr);
      result.ready = true;
    }
    return result;
  }();
  return pw;
}

GVariant* Options(const std::string& token,
                  std::initializer_list<std::pair<const char*, GVariant*>> extra) {
  GVariantBuilder builder;
  g_variant_builder_init(&builder, G_VARIANT_TYPE_VARDICT);
  g_variant_builder_add(&builder, "{sv}", "handle_token",
                        g_variant_new_string(token.c_str()));
  for (const auto& entry : extra) {
    g_variant_builder_add(&builder, "{sv}", entry.first, entry.second);
  }
  return g_variant_builder_end(&builder);
}

uint32_t PortalProperty(GDBusConnection* bus, const char* name) {
  GVariant* reply = g_dbus_connection_call_sync(
      bus, kPortal, kPortalPath, "org.freedesktop.DBus.Properties", "Get",
      g_variant_new("(ss)", kScreenCast, name), G_VARIANT_TYPE("(v)"),
      G_DBUS_CALL_FLAGS_NONE, 2000, nullptr, nullptr);
  if (!reply) {
    return 0;
  }
  GVariant* boxed = nullptr;
  g_variant_get(reply, "(v)", &boxed);
  uint32_t value = g_variant_is_of_type(boxed, G_VARIANT_TYPE_UINT32)
                       ? g_variant_get_uint32(boxed)
                       : 0;
  g_variant_unref(boxed);
  g_variant_unref(reply);
  return value;
}

struct Pending {
  std::shared_ptr<PortalScreenCast> owner;
  std::function<void(GVariant*)> next;
  std::function<void()> fail;
};

}  // namespace

struct PortalScreenCast::Pipe {
  pw_thread_loop* loop = nullptr;
  pw_context* context = nullptr;
  pw_core* core = nullptr;
  pw_stream* stream = nullptr;
  spa_hook listener{};
  pw_registry* registry = nullptr;
  spa_hook registry_listener{};
  uint32_t node = 0;
  bool named = false;
  spa_video_info_raw format{};
  PortalScreenCast* owner = nullptr;
};

namespace {

void OnParamChanged(void* data, uint32_t id, const spa_pod* param) {
  auto* pipe = static_cast<PortalScreenCast::Pipe*>(data);
  if (!param || id != SPA_PARAM_Format) {
    return;
  }
  if (spa_format_video_raw_parse(param, &pipe->format) < 0) {
    return;
  }
  uint8_t storage[256];
  spa_pod_builder builder = SPA_POD_BUILDER_INIT(storage, sizeof(storage));
  const spa_pod* params[1];
  params[0] = static_cast<const spa_pod*>(spa_pod_builder_add_object(
      &builder, SPA_TYPE_OBJECT_ParamBuffers, SPA_PARAM_Buffers,
      SPA_PARAM_BUFFERS_dataType,
      SPA_POD_CHOICE_FLAGS_Int((1 << SPA_DATA_MemPtr) | (1 << SPA_DATA_MemFd))));
  Library().update_params(pipe->stream, params, 1);
}

void OnProcess(void* data) {
  auto* pipe = static_cast<PortalScreenCast::Pipe*>(data);
  const PipeWire& pw = Library();
  pw_buffer* latest = nullptr;
  while (pw_buffer* next = pw.dequeue(pipe->stream)) {
    if (latest) {
      pw.queue(pipe->stream, latest);
    }
    latest = next;
  }
  if (!latest) {
    return;
  }
  spa_buffer* buffer = latest->buffer;
  if (buffer->n_datas > 0 && buffer->datas[0].data && buffer->datas[0].chunk &&
      buffer->datas[0].chunk->size > 0) {
    const spa_data& plane = buffer->datas[0];
    const int width = static_cast<int>(pipe->format.size.width);
    const int height = static_cast<int>(pipe->format.size.height);
    const int stride = plane.chunk->stride > 0 ? plane.chunk->stride : width * 4;
    const uint32_t offset = plane.maxsize > 0 ? plane.chunk->offset % plane.maxsize : 0;
    const bool rgb = pipe->format.format == SPA_VIDEO_FORMAT_RGBx ||
                     pipe->format.format == SPA_VIDEO_FORMAT_RGBA;
    if (width > 1 && height > 1 &&
        static_cast<uint64_t>(offset) + static_cast<uint64_t>(stride) * height <= plane.maxsize) {
      pipe->owner->OnFrame(static_cast<const uint8_t*>(plane.data) + offset,
                           width, height, stride, rgb);
    }
  }
  pw.queue(pipe->stream, latest);
}

pw_stream_events StreamEvents() {
  pw_stream_events events{};
  events.version = PW_VERSION_STREAM_EVENTS;
  events.param_changed = OnParamChanged;
  events.process = OnProcess;
  return events;
}

const pw_stream_events kStreamEvents = StreamEvents();

void OnGlobal(void* data, uint32_t id, uint32_t, const char*, uint32_t, const spa_dict* props) {
  auto* pipe = static_cast<PortalScreenCast::Pipe*>(data);
  if (pipe->named || id != pipe->node || !props) {
    return;
  }
  pipe->named = true;
  std::string name;
  const char* keys[] = {"node.name", "media.name", "node.description", "application.name", "pipewire.access.portal.app_id"};
  for (const char* key : keys) {
    const char* value = spa_dict_lookup(props, key);
    if (value && *value) {
      name += std::string(name.empty() ? "" : " ") + value;
    }
  }
  pipe->owner->Name(name);
}

pw_registry_events RegistryEvents() {
  pw_registry_events events{};
  events.version = PW_VERSION_REGISTRY_EVENTS;
  events.global = OnGlobal;
  return events;
}

const pw_registry_events kRegistryEvents = RegistryEvents();

}  // namespace

PortalScreenCast::PortalScreenCast(scoped_refptr<RTCVideoSource> source,
                                   int max_width, int max_height, int fps)
    : source_(source),
      max_width_(std::max(320, max_width)),
      max_height_(std::max(180, max_height)),
      frame_gap_(std::chrono::microseconds(1000000 / std::max(1, std::min(fps, 60)) - 2000)) {}

PortalScreenCast::~PortalScreenCast() {
  Stop();
}

std::string PortalScreenCast::NextToken() {
  return "nullpeer" + std::to_string(getpid()) + "_" + std::to_string(++token_);
}

void PortalScreenCast::Start(Ready ready, Named named) {
  ready_ = std::move(ready);
  named_ = std::move(named);
  if (!Library().ready) {
    Finish(false);
    return;
  }
  bus_ = g_bus_get_sync(G_BUS_TYPE_SESSION, nullptr, nullptr);
  if (!bus_ || (PortalProperty(bus_, "AvailableSourceTypes") & kWindowSource) == 0) {
    Finish(false);
    return;
  }
  std::string unique = g_dbus_connection_get_unique_name(bus_);
  sender_.clear();
  for (char c : unique.substr(1)) {
    sender_ += c == '.' ? '_' : c;
  }
  const std::string token = NextToken();
  const std::string session_token = NextToken();
  Call("CreateSession",
       g_variant_new("(@a{sv})",
                     Options(token, {{"session_handle_token",
                                      g_variant_new_string(session_token.c_str())}})),
       token, [this](GVariant* results) { OnSession(results); });
}

void PortalScreenCast::Call(const char* method, GVariant* parameters,
                            const std::string& token,
                            std::function<void(GVariant*)> next) {
  if (stopped_) {
    g_variant_unref(g_variant_ref_sink(parameters));
    return;
  }
  const std::string path =
      std::string(kPortalPath) + "/request/" + sender_ + "/" + token;
  auto* pending = new Pending{shared_from_this(), std::move(next),
                              [this] { Finish(false); }};
  request_signal_ = g_dbus_connection_signal_subscribe(
      bus_, kPortal, "org.freedesktop.portal.Request", "Response", path.c_str(),
      nullptr, G_DBUS_SIGNAL_FLAGS_NONE,
      [](GDBusConnection* bus, const gchar*, const gchar*, const gchar*,
         const gchar*, GVariant* signal, gpointer data) {
        auto* pending = static_cast<Pending*>(data);
        auto owner = pending->owner;
        auto next = pending->next;
        auto fail = pending->fail;
        uint32_t response = 2;
        GVariant* results = nullptr;
        g_variant_get(signal, "(u@a{sv})", &response, &results);
        g_dbus_connection_signal_unsubscribe(bus, owner->request_signal_);
        owner->request_signal_ = 0;
        if (response == 0 && !owner->stopped_) {
          next(results);
        } else {
          fail();
        }
        if (results) {
          g_variant_unref(results);
        }
      },
      pending, [](gpointer data) { delete static_cast<Pending*>(data); });
  g_dbus_connection_call(
      bus_, kPortal, kPortalPath, kScreenCast, method, parameters,
      G_VARIANT_TYPE("(o)"), G_DBUS_CALL_FLAGS_NONE, -1, nullptr,
      [](GObject* bus, GAsyncResult* result, gpointer data) {
        auto* owner = static_cast<std::shared_ptr<PortalScreenCast>*>(data);
        GVariant* reply = g_dbus_connection_call_finish(G_DBUS_CONNECTION(bus), result, nullptr);
        if (reply) {
          g_variant_unref(reply);
        } else {
          (*owner)->Finish(false);
        }
        delete owner;
      },
      new std::shared_ptr<PortalScreenCast>(shared_from_this()));
}

void PortalScreenCast::OnSession(GVariant* results) {
  const gchar* handle = nullptr;
  if (!g_variant_lookup(results, "session_handle", "&s", &handle) || !handle) {
    Finish(false);
    return;
  }
  session_ = handle;
  const uint32_t cursor = (PortalProperty(bus_, "AvailableCursorModes") & kEmbeddedCursor) ? kEmbeddedCursor : 0;
  const std::string token = NextToken();
  GVariant* options = cursor
      ? Options(token, {{"types", g_variant_new_uint32(kWindowSource)},
                        {"multiple", g_variant_new_boolean(FALSE)},
                        {"cursor_mode", g_variant_new_uint32(cursor)}})
      : Options(token, {{"types", g_variant_new_uint32(kWindowSource)},
                        {"multiple", g_variant_new_boolean(FALSE)}});
  Call("SelectSources",
       g_variant_new("(o@a{sv})", session_.c_str(), options), token,
       [this](GVariant*) {
         const std::string start = NextToken();
         Call("Start",
              g_variant_new("(os@a{sv})", session_.c_str(), "", Options(start, {})),
              start, [this](GVariant* results) { OnStarted(results); });
       });
}

void PortalScreenCast::OnStarted(GVariant* results) {
  GVariant* streams = g_variant_lookup_value(results, "streams", G_VARIANT_TYPE("a(ua{sv})"));
  if (!streams || g_variant_n_children(streams) == 0) {
    if (streams) {
      g_variant_unref(streams);
    }
    Finish(false);
    return;
  }
  GVariant* properties = nullptr;
  g_variant_get_child(streams, 0, "(u@a{sv})", &node_, &properties);
  if (properties) {
    g_variant_unref(properties);
  }
  g_variant_unref(streams);
  GVariantBuilder empty;
  g_variant_builder_init(&empty, G_VARIANT_TYPE_VARDICT);
  g_dbus_connection_call_with_unix_fd_list(
      bus_, kPortal, kPortalPath, kScreenCast, "OpenPipeWireRemote",
      g_variant_new("(oa{sv})", session_.c_str(), &empty),
      G_VARIANT_TYPE("(h)"), G_DBUS_CALL_FLAGS_NONE, -1, nullptr, nullptr,
      [](GObject* bus, GAsyncResult* result, gpointer data) {
        auto* owner = static_cast<std::shared_ptr<PortalScreenCast>*>(data);
        GUnixFDList* fds = nullptr;
        GVariant* reply = g_dbus_connection_call_with_unix_fd_list_finish(
            G_DBUS_CONNECTION(bus), &fds, result, nullptr);
        int fd = -1;
        if (reply && fds) {
          gint32 index = 0;
          g_variant_get(reply, "(h)", &index);
          fd = g_unix_fd_list_get(fds, index, nullptr);
        }
        if (reply) {
          g_variant_unref(reply);
        }
        if (fds) {
          g_object_unref(fds);
        }
        (*owner)->OnRemote(fd);
        delete owner;
      },
      new std::shared_ptr<PortalScreenCast>(shared_from_this()));
}

void PortalScreenCast::OnRemote(int fd) {
  if (fd < 0 || stopped_) {
    if (fd >= 0) {
      close(fd);
    }
    Finish(false);
    return;
  }
  const PipeWire& pw = Library();
  pipe_ = std::make_unique<Pipe>();
  pipe_->owner = this;
  pipe_->loop = pw.loop_new("nullpeer-screencast", nullptr);
  pipe_->context = pw.context_new(pw.loop_get(pipe_->loop), nullptr, 0);
  if (!pipe_->context || pw.loop_start(pipe_->loop) < 0) {
    close(fd);
    Finish(false);
    return;
  }
  pw.lock(pipe_->loop);
  pipe_->core = pw.connect_fd(pipe_->context, fd, nullptr, 0);
  bool connected = false;
  if (pipe_->core) {
    pipe_->stream = pw.stream_new(pipe_->core, "nullpeer-screencast", nullptr);
  }
  if (pipe_->core) {
    pipe_->node = node_;
    pipe_->registry = pw_core_get_registry(pipe_->core, PW_VERSION_REGISTRY, 0);
    if (pipe_->registry) {
      pw_registry_add_listener(pipe_->registry, &pipe_->registry_listener, &kRegistryEvents, pipe_.get());
    }
  }
  if (pipe_->stream) {
    pw.stream_listen(pipe_->stream, &pipe_->listener, &kStreamEvents, pipe_.get());
    uint8_t storage[1024];
    spa_pod_builder builder = SPA_POD_BUILDER_INIT(storage, sizeof(storage));
    spa_rectangle size_default = SPA_RECTANGLE(1920, 1080);
    spa_rectangle size_min = SPA_RECTANGLE(1, 1);
    spa_rectangle size_max = SPA_RECTANGLE(8192, 8192);
    spa_fraction rate_default = SPA_FRACTION(30, 1);
    spa_fraction rate_min = SPA_FRACTION(0, 1);
    spa_fraction rate_max = SPA_FRACTION(144, 1);
    const spa_pod* params[1];
    params[0] = static_cast<const spa_pod*>(spa_pod_builder_add_object(
        &builder, SPA_TYPE_OBJECT_Format, SPA_PARAM_EnumFormat,
        SPA_FORMAT_mediaType, SPA_POD_Id(SPA_MEDIA_TYPE_video),
        SPA_FORMAT_mediaSubtype, SPA_POD_Id(SPA_MEDIA_SUBTYPE_raw),
        SPA_FORMAT_VIDEO_format,
        SPA_POD_CHOICE_ENUM_Id(5, SPA_VIDEO_FORMAT_BGRx, SPA_VIDEO_FORMAT_BGRx,
                               SPA_VIDEO_FORMAT_BGRA, SPA_VIDEO_FORMAT_RGBx,
                               SPA_VIDEO_FORMAT_RGBA),
        SPA_FORMAT_VIDEO_size,
        SPA_POD_CHOICE_RANGE_Rectangle(&size_default, &size_min, &size_max),
        SPA_FORMAT_VIDEO_framerate,
        SPA_POD_CHOICE_RANGE_Fraction(&rate_default, &rate_min, &rate_max)));
    connected = pw.stream_connect(
                    pipe_->stream, SPA_DIRECTION_INPUT, node_,
                    static_cast<pw_stream_flags>(PW_STREAM_FLAG_AUTOCONNECT |
                                                 PW_STREAM_FLAG_MAP_BUFFERS),
                    params, 1) == 0;
  }
  pw.unlock(pipe_->loop);
  if (connected) {
    repeat_thread_ = std::thread(&PortalScreenCast::Repeat, this);
  }
  Finish(connected);
}

void PortalScreenCast::Name(const std::string& application) {
  if (named_ && !stopped_) {
    named_(application);
  }
}

void PortalScreenCast::Finish(bool started) {
  Ready ready = std::move(ready_);
  ready_ = nullptr;
  if (!started) {
    Stop();
  }
  if (ready) {
    ready(started);
  }
}

void PortalScreenCast::Stop() {
  if (stopped_.exchange(true)) {
    return;
  }
  {
    std::lock_guard<std::mutex> lock(repeat_mutex_);
    repeat_wake_.notify_all();
  }
  if (repeat_thread_.joinable()) {
    repeat_thread_.join();
  }
  if (pipe_) {
    const PipeWire& pw = Library();
    if (pipe_->loop) {
      pw.loop_stop(pipe_->loop);
    }
    if (pipe_->registry) {
      spa_hook_remove(&pipe_->registry_listener);
      pw.proxy_destroy(reinterpret_cast<pw_proxy*>(pipe_->registry));
    }
    if (pipe_->stream) {
      pw.stream_destroy(pipe_->stream);
    }
    if (pipe_->core) {
      pw.core_disconnect(pipe_->core);
    }
    if (pipe_->context) {
      pw.context_destroy(pipe_->context);
    }
    if (pipe_->loop) {
      pw.loop_destroy(pipe_->loop);
    }
    pipe_.reset();
  }
  if (bus_) {
    if (request_signal_) {
      g_dbus_connection_signal_unsubscribe(bus_, request_signal_);
      request_signal_ = 0;
    }
    if (!session_.empty()) {
      g_dbus_connection_call(bus_, kPortal, session_.c_str(),
                             "org.freedesktop.portal.Session", "Close", nullptr,
                             nullptr, G_DBUS_CALL_FLAGS_NONE, -1, nullptr,
                             nullptr, nullptr);
      session_.clear();
    }
    g_object_unref(bus_);
    bus_ = nullptr;
  }
}

void PortalScreenCast::OnFrame(const uint8_t* data, int width, int height,
                               int stride, bool rgb) {
  if (stopped_) {
    return;
  }
  const auto now = std::chrono::steady_clock::now();
  if (last_frame_.time_since_epoch().count() != 0 && now - last_frame_ < frame_gap_) {
    return;
  }
  last_frame_ = now;
  const double scale = std::min({1.0, static_cast<double>(max_width_) / width,
                                 static_cast<double>(max_height_) / height});
  const int out_width = std::max(2, static_cast<int>(width * scale)) & ~1;
  const int out_height = std::max(2, static_cast<int>(height * scale)) & ~1;
  const int chroma_width = out_width / 2;
  const int chroma_height = out_height / 2;
  planes_.resize(static_cast<size_t>(out_width) * out_height +
                 2 * static_cast<size_t>(chroma_width) * chroma_height);
  uint8_t* luma = planes_.data();
  uint8_t* blue = luma + static_cast<size_t>(out_width) * out_height;
  uint8_t* red = blue + static_cast<size_t>(chroma_width) * chroma_height;
  columns_.resize(out_width);
  for (int x = 0; x < out_width; x++) {
    columns_[x] = std::min(width - 1, static_cast<int>((x + 0.5) * width / out_width)) * 4;
  }
  const int r_index = rgb ? 0 : 2;
  const int b_index = rgb ? 2 : 0;
  for (int y = 0; y < out_height; y++) {
    const int source_row = std::min(height - 1, static_cast<int>((y + 0.5) * height / out_height));
    const uint8_t* row = data + static_cast<size_t>(source_row) * stride;
    uint8_t* luma_row = luma + static_cast<size_t>(y) * out_width;
    const bool chroma_row = (y & 1) == 0;
    uint8_t* blue_row = blue + static_cast<size_t>(y / 2) * chroma_width;
    uint8_t* red_row = red + static_cast<size_t>(y / 2) * chroma_width;
    for (int x = 0; x < out_width; x++) {
      const uint8_t* pixel = row + columns_[x];
      const int r = pixel[r_index];
      const int g = pixel[1];
      const int b = pixel[b_index];
      luma_row[x] = static_cast<uint8_t>(((66 * r + 129 * g + 25 * b + 128) >> 8) + 16);
      if (chroma_row && (x & 1) == 0) {
        blue_row[x / 2] = static_cast<uint8_t>(((-38 * r - 74 * g + 112 * b + 128) >> 8) + 128);
        red_row[x / 2] = static_cast<uint8_t>(((112 * r - 94 * g - 18 * b + 128) >> 8) + 128);
      }
    }
  }
  scoped_refptr<RTCVideoFrame> frame = RTCVideoFrame::Create(
      out_width, out_height, luma, out_width, blue, chroma_width, red, chroma_width);
  if (frame.get()) {
    {
      std::lock_guard<std::mutex> lock(repeat_mutex_);
      last_ = frame;
      last_sent_ = now;
    }
    source_->OnCapturedFrame(frame);
  }
}

void PortalScreenCast::Repeat() {
  const auto gap = std::chrono::milliseconds(100);
  std::unique_lock<std::mutex> lock(repeat_mutex_);
  while (!stopped_) {
    repeat_wake_.wait_for(lock, gap);
    if (stopped_) {
      break;
    }
    const auto now = std::chrono::steady_clock::now();
    if (!last_.get() || now - last_sent_ < gap) {
      continue;
    }
    scoped_refptr<RTCVideoFrame> frame = last_;
    last_sent_ = now;
    lock.unlock();
    source_->OnCapturedFrame(frame);
    lock.lock();
  }
}

}  // namespace flutter_webrtc_plugin

#else

namespace flutter_webrtc_plugin {

struct PortalScreenCast::Pipe {};

PortalScreenCast::PortalScreenCast(scoped_refptr<RTCVideoSource> source, int, int, int)
    : source_(source), max_width_(0), max_height_(0), frame_gap_() {}

PortalScreenCast::~PortalScreenCast() {}

void PortalScreenCast::Start(Ready ready, Named) {
  ready(false);
}

void PortalScreenCast::Name(const std::string&) {}

void PortalScreenCast::Stop() {}

void PortalScreenCast::OnFrame(const uint8_t*, int, int, int, bool) {}

}  // namespace flutter_webrtc_plugin

#endif

#ifdef HAVE_X11
#include <X11/Xatom.h>
#include <X11/Xlib.h>
#endif

namespace flutter_webrtc_plugin {

long WindowProcessId(const std::string& window_id) {
#ifdef HAVE_X11
  char* end = nullptr;
  const unsigned long window = std::strtoul(window_id.c_str(), &end, 10);
  if (window == 0 || !end || *end != '\0') {
    return 0;
  }
  Display* display = XOpenDisplay(nullptr);
  if (!display) {
    return 0;
  }
  long pid = 0;
  Atom type = None;
  int format = 0;
  unsigned long items = 0;
  unsigned long remaining = 0;
  unsigned char* value = nullptr;
  const Atom property = XInternAtom(display, "_NET_WM_PID", True);
  if (property != None &&
      XGetWindowProperty(display, window, property, 0, 1, False, XA_CARDINAL, &type, &format, &items, &remaining, &value) == Success &&
      value && items == 1 && format == 32) {
    pid = static_cast<long>(*reinterpret_cast<unsigned long*>(value));
  }
  if (value) {
    XFree(value);
  }
  XCloseDisplay(display);
  return pid;
#else
  (void)window_id;
  return 0;
#endif
}

}  // namespace flutter_webrtc_plugin
