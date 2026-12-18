#ifndef PORTAL_SCREENCAST_H_
#define PORTAL_SCREENCAST_H_

#include <atomic>
#include <chrono>
#include <condition_variable>
#include <functional>
#include <memory>
#include <mutex>
#include <string>
#include <thread>
#include <vector>

#include "rtc_types.h"
#include "rtc_video_frame.h"
#include "rtc_video_source.h"

typedef struct _GDBusConnection GDBusConnection;
typedef struct _GVariant GVariant;

namespace flutter_webrtc_plugin {

using namespace libwebrtc;

long WindowProcessId(const std::string& window_id);

class PortalScreenCast : public std::enable_shared_from_this<PortalScreenCast> {
 public:
  using Ready = std::function<void(bool started)>;
  using Named = std::function<void(const std::string& application)>;

  PortalScreenCast(scoped_refptr<RTCVideoSource> source, int max_width,
                   int max_height, int fps);
  ~PortalScreenCast();

  void Start(Ready ready, Named named);
  void Stop();

  void OnFrame(const uint8_t* data, int width, int height, int stride,
               bool rgb);
  void Name(const std::string& application);

  struct Pipe;

 private:
  void Call(const char* method, GVariant* parameters, const std::string& token,
            std::function<void(GVariant* results)> next);
  void Finish(bool started);
  void OnSession(GVariant* results);
  void OnStarted(GVariant* results);
  void OnRemote(int fd);
  std::string NextToken();
  void Repeat();

  scoped_refptr<RTCVideoSource> source_;
  int max_width_;
  int max_height_;
  std::chrono::steady_clock::duration frame_gap_;
  std::chrono::steady_clock::time_point last_frame_{};

  Ready ready_;
  Named named_;
  std::atomic<bool> stopped_{false};

  GDBusConnection* bus_ = nullptr;
  std::string sender_;
  std::string session_;
  unsigned int request_signal_ = 0;
  uint32_t node_ = 0;
  int token_ = 0;

  std::unique_ptr<Pipe> pipe_;
  std::vector<uint8_t> planes_;
  std::vector<int> columns_;

  std::mutex repeat_mutex_;
  std::condition_variable repeat_wake_;
  scoped_refptr<RTCVideoFrame> last_;
  std::chrono::steady_clock::time_point last_sent_{};
  std::thread repeat_thread_;
};

}  // namespace flutter_webrtc_plugin

#endif  // PORTAL_SCREENCAST_H_
