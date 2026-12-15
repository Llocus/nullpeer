#if defined(__linux__) && defined(HAVE_LIBPULSE)

#include "pulse_loopback_capturer.h"

#include <pulse/context.h>
#include <pulse/error.h>
#include <pulse/introspect.h>
#include <pulse/proplist.h>
#include <pulse/stream.h>
#include <pulse/subscribe.h>
#include <pulse/thread-mainloop.h>
#include <unistd.h>

#include <algorithm>
#include <chrono>
#include <cstdlib>
#include <cstring>
#include <vector>

namespace flutter_webrtc_plugin {

namespace {

constexpr int kBitsPerSample = 16;
constexpr int kSampleRate = 48000;
constexpr size_t kChannels = 2;
constexpr size_t kFramesPer10ms = kSampleRate / 100;
constexpr size_t kSamplesPerFrame = kFramesPer10ms * kChannels;
constexpr size_t kFrameBytes = kSamplesPerFrame * sizeof(int16_t);
constexpr size_t kPrimeSamples = kSamplesPerFrame * 2;
constexpr size_t kMaxSamples = kSamplesPerFrame * 12;

struct Lookup {
  PulseLoopbackCapturer* owner;
  uint32_t sink_input;
};

bool IsOwn(const pa_sink_input_info* info) {
  if (!info->proplist) return false;
  const char* pid = pa_proplist_gets(info->proplist, PA_PROP_APPLICATION_PROCESS_ID);
  if (!pid) return false;
  return std::strtol(pid, nullptr, 10) == static_cast<long>(getpid());
}

void OnSink(pa_context*, const pa_sink_info* info, int eol, void* userdata) {
  auto* lookup = static_cast<Lookup*>(userdata);
  if (eol != 0) {
    delete lookup;
    return;
  }
  if (info && info->monitor_source_name) {
    lookup->owner->Track(lookup->sink_input, info->monitor_source_name);
  }
}

void OnSinkInput(pa_context* c, const pa_sink_input_info* info, int eol, void* userdata) {
  auto* owner = static_cast<PulseLoopbackCapturer*>(userdata);
  if (eol != 0 || !info) return;
  if (IsOwn(info) || info->sink == PA_INVALID_INDEX) return;
  auto* lookup = new Lookup{owner, info->index};
  pa_operation* op = pa_context_get_sink_info_by_index(c, info->sink, OnSink, lookup);
  if (op) {
    pa_operation_unref(op);
  } else {
    delete lookup;
  }
}

void OnEvent(pa_context*, pa_subscription_event_type_t type, uint32_t index, void* userdata) {
  auto* owner = static_cast<PulseLoopbackCapturer*>(userdata);
  if ((type & PA_SUBSCRIPTION_EVENT_FACILITY_MASK) != PA_SUBSCRIPTION_EVENT_SINK_INPUT) return;
  if ((type & PA_SUBSCRIPTION_EVENT_TYPE_MASK) == PA_SUBSCRIPTION_EVENT_REMOVE) {
    owner->Forget(index);
  } else {
    owner->Refresh(index);
  }
}

void OnContextState(pa_context*, void* userdata) {
  pa_threaded_mainloop_signal(static_cast<pa_threaded_mainloop*>(userdata), 0);
}

void OnRead(pa_stream* stream, size_t, void* userdata) {
  auto* input = static_cast<PulseLoopbackCapturer::Input*>(userdata);
  const void* data = nullptr;
  size_t bytes = 0;
  while (pa_stream_readable_size(stream) > 0) {
    if (pa_stream_peek(stream, &data, &bytes) < 0) return;
    if (bytes == 0) return;
    input->owner->Append(input->index, data, bytes);
    pa_stream_drop(stream);
  }
}

void OnStreamState(pa_stream* stream, void* userdata) {
  auto* input = static_cast<PulseLoopbackCapturer::Input*>(userdata);
  const pa_stream_state_t state = pa_stream_get_state(stream);
  if (state == PA_STREAM_FAILED || state == PA_STREAM_TERMINATED) {
    input->owner->Forget(input->index);
  }
}

}  // namespace

PulseLoopbackCapturer::PulseLoopbackCapturer(const std::string& source_id) : source_id_(source_id) {}

PulseLoopbackCapturer::~PulseLoopbackCapturer() {
  Stop();
}

bool PulseLoopbackCapturer::Start(scoped_refptr<RTCAudioSource> source) {
  if (running_) return true;
  source_ = source;
  mainloop_ = pa_threaded_mainloop_new();
  if (!mainloop_) {
    source_ = nullptr;
    return false;
  }
  context_ = pa_context_new(pa_threaded_mainloop_get_api(mainloop_), "NullPeer screen audio");
  if (!context_) {
    Teardown();
    return false;
  }
  pa_context_set_state_callback(context_, OnContextState, mainloop_);
  if (pa_context_connect(context_, nullptr, PA_CONTEXT_NOFLAGS, nullptr) < 0 || pa_threaded_mainloop_start(mainloop_) < 0) {
    Teardown();
    return false;
  }
  pa_threaded_mainloop_lock(mainloop_);
  const auto deadline = std::chrono::steady_clock::now() + std::chrono::seconds(3);
  pa_context_state_t state = pa_context_get_state(context_);
  while (state != PA_CONTEXT_READY && PA_CONTEXT_IS_GOOD(state) && std::chrono::steady_clock::now() < deadline) {
    pa_threaded_mainloop_wait(mainloop_);
    state = pa_context_get_state(context_);
  }
  if (state != PA_CONTEXT_READY) {
    pa_threaded_mainloop_unlock(mainloop_);
    Teardown();
    return false;
  }
  pa_context_set_subscribe_callback(context_, OnEvent, this);
  pa_operation* op = pa_context_subscribe(context_, PA_SUBSCRIPTION_MASK_SINK_INPUT, nullptr, nullptr);
  if (op) pa_operation_unref(op);
  ListAll();
  pa_threaded_mainloop_unlock(mainloop_);
  running_ = true;
  mix_thread_ = std::thread(&PulseLoopbackCapturer::MixThread, this);
  return true;
}

void PulseLoopbackCapturer::ListAll() {
  pa_operation* op = pa_context_get_sink_input_info_list(context_, OnSinkInput, this);
  if (op) pa_operation_unref(op);
}

void PulseLoopbackCapturer::Refresh(uint32_t sink_input) {
  if (inputs_.count(sink_input)) return;
  pa_operation* op = pa_context_get_sink_input_info(context_, sink_input, OnSinkInput, this);
  if (op) pa_operation_unref(op);
}

void PulseLoopbackCapturer::Track(uint32_t sink_input, const char* monitor) {
  if (inputs_.count(sink_input)) return;
  const pa_sample_spec spec = {PA_SAMPLE_S16LE, kSampleRate, static_cast<uint8_t>(kChannels)};
  pa_stream* stream = pa_stream_new(context_, "NullPeer screen audio", &spec, nullptr);
  if (!stream) return;
  auto input = std::make_unique<Input>();
  input->owner = this;
  input->index = sink_input;
  input->stream = stream;
  pa_stream_set_monitor_stream(stream, sink_input);
  pa_stream_set_read_callback(stream, OnRead, input.get());
  pa_stream_set_state_callback(stream, OnStreamState, input.get());
  pa_buffer_attr attr;
  attr.maxlength = static_cast<uint32_t>(-1);
  attr.tlength = static_cast<uint32_t>(-1);
  attr.prebuf = static_cast<uint32_t>(-1);
  attr.minreq = static_cast<uint32_t>(-1);
  attr.fragsize = static_cast<uint32_t>(kFrameBytes);
  const auto flags = static_cast<pa_stream_flags_t>(PA_STREAM_DONT_MOVE | PA_STREAM_ADJUST_LATENCY);
  if (pa_stream_connect_record(stream, monitor, &attr, flags) < 0) {
    pa_stream_set_read_callback(stream, nullptr, nullptr);
    pa_stream_set_state_callback(stream, nullptr, nullptr);
    pa_stream_unref(stream);
    return;
  }
  {
    std::lock_guard<std::mutex> lock(buffers_mutex_);
    buffers_[sink_input] = std::make_shared<Buffer>();
  }
  inputs_[sink_input] = std::move(input);
}

void PulseLoopbackCapturer::Forget(uint32_t sink_input) {
  auto it = inputs_.find(sink_input);
  if (it == inputs_.end()) return;
  pa_stream* stream = it->second->stream;
  pa_stream_set_read_callback(stream, nullptr, nullptr);
  pa_stream_set_state_callback(stream, nullptr, nullptr);
  if (PA_STREAM_IS_GOOD(pa_stream_get_state(stream))) pa_stream_disconnect(stream);
  pa_stream_unref(stream);
  inputs_.erase(it);
  std::lock_guard<std::mutex> lock(buffers_mutex_);
  buffers_.erase(sink_input);
}

void PulseLoopbackCapturer::Append(uint32_t sink_input, const void* data, size_t bytes) {
  std::lock_guard<std::mutex> lock(buffers_mutex_);
  auto it = buffers_.find(sink_input);
  if (it == buffers_.end()) return;
  auto& samples = it->second->samples;
  const size_t count = bytes / sizeof(int16_t);
  if (data) {
    const auto* pcm = static_cast<const int16_t*>(data);
    samples.insert(samples.end(), pcm, pcm + count);
  } else {
    samples.insert(samples.end(), count, int16_t{0});
  }
  if (samples.size() > kMaxSamples) {
    samples.erase(samples.begin(), samples.begin() + (samples.size() - kPrimeSamples));
  }
}

void PulseLoopbackCapturer::MixThread() {
  std::vector<int32_t> sum(kSamplesPerFrame, 0);
  std::vector<int16_t> frame(kSamplesPerFrame, 0);
  auto next = std::chrono::steady_clock::now();
  while (running_) {
    next += std::chrono::milliseconds(10);
    std::fill(sum.begin(), sum.end(), 0);
    {
      std::lock_guard<std::mutex> lock(buffers_mutex_);
      for (auto& entry : buffers_) {
        auto& buffer = *entry.second;
        if (!buffer.primed) {
          if (buffer.samples.size() < kPrimeSamples) continue;
          buffer.primed = true;
        }
        const size_t take = std::min(buffer.samples.size(), kSamplesPerFrame);
        for (size_t i = 0; i < take; ++i) sum[i] += buffer.samples[i];
        buffer.samples.erase(buffer.samples.begin(), buffer.samples.begin() + take);
        if (take < kSamplesPerFrame) buffer.primed = false;
      }
    }
    for (size_t i = 0; i < kSamplesPerFrame; ++i) {
      frame[i] = static_cast<int16_t>(std::clamp<int32_t>(sum[i], INT16_MIN, INT16_MAX));
    }
    if (source_) source_->CaptureFrame(frame.data(), kBitsPerSample, kSampleRate, kChannels, kFramesPer10ms);
    const auto now = std::chrono::steady_clock::now();
    if (next < now - std::chrono::milliseconds(50)) next = now;
    std::this_thread::sleep_until(next);
  }
}

void PulseLoopbackCapturer::Teardown() {
  if (mainloop_) {
    pa_threaded_mainloop_lock(mainloop_);
    while (!inputs_.empty()) Forget(inputs_.begin()->first);
    if (context_) {
      pa_context_set_subscribe_callback(context_, nullptr, nullptr);
      pa_context_set_state_callback(context_, nullptr, nullptr);
      pa_context_disconnect(context_);
    }
    pa_threaded_mainloop_unlock(mainloop_);
    pa_threaded_mainloop_stop(mainloop_);
  }
  if (context_) {
    pa_context_unref(context_);
    context_ = nullptr;
  }
  if (mainloop_) {
    pa_threaded_mainloop_free(mainloop_);
    mainloop_ = nullptr;
  }
  std::lock_guard<std::mutex> lock(buffers_mutex_);
  buffers_.clear();
  source_ = nullptr;
}

void PulseLoopbackCapturer::Stop() {
  const bool was_running = running_.exchange(false);
  if (mix_thread_.joinable()) mix_thread_.join();
  if (was_running || mainloop_) Teardown();
}

}  // namespace flutter_webrtc_plugin

#endif  // __linux__ && HAVE_LIBPULSE
