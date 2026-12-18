#ifndef PULSE_LOOPBACK_CAPTURER_H_
#define PULSE_LOOPBACK_CAPTURER_H_

#ifdef __linux__

#include <atomic>
#include <cstdint>
#include <deque>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <utility>
#include <vector>

#include "loopback_capturer.h"

struct pa_threaded_mainloop;
struct pa_context;
struct pa_sink_input_info;
struct pa_stream;

namespace flutter_webrtc_plugin {

class PulseLoopbackCapturer : public LoopbackCapturer {
 public:
  explicit PulseLoopbackCapturer(const std::string& source_id);
  ~PulseLoopbackCapturer() override;

  bool Start(scoped_refptr<RTCAudioSource> source) override;
  void Stop() override;

  struct Input {
    PulseLoopbackCapturer* owner = nullptr;
    uint32_t index = 0;
    pa_stream* stream = nullptr;
  };

  struct Buffer {
    std::deque<int16_t> samples;
    bool primed = false;
  };

  void Track(uint32_t sink_input, const char* monitor);
  void Forget(uint32_t sink_input);
  void Append(uint32_t sink_input, const void* data, size_t bytes);
  void Refresh(uint32_t sink_input);
  void ListAll();
  bool Wanted(const pa_sink_input_info* info) const;
  void FollowWindow(long pid, const std::string& name) override;

  pa_context* context() const { return context_; }

 private:
  void MixThread();
  void Teardown();

  std::string source_id_;
  mutable std::mutex window_mutex_;
  long window_pid_ = 0;
  std::string window_binary_;
  std::vector<std::string> window_keys_;
  scoped_refptr<RTCAudioSource> source_;
  std::atomic<bool> running_{false};
  std::thread mix_thread_;

  pa_threaded_mainloop* mainloop_ = nullptr;
  pa_context* context_ = nullptr;
  std::map<uint32_t, std::unique_ptr<Input>> inputs_;

  std::mutex buffers_mutex_;
  std::map<uint32_t, std::shared_ptr<Buffer>> buffers_;
};

}  // namespace flutter_webrtc_plugin

#endif  // __linux__
#endif  // PULSE_LOOPBACK_CAPTURER_H_
