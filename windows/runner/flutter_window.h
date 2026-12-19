#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <shellapi.h>

#include <atomic>
#include <functional>
#include <map>
#include <memory>
#include <mutex>
#include <string>
#include <vector>

#include "win32_window.h"

class FlutterWindow : public Win32Window {
 public:
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void HandleWindowCall(const flutter::MethodCall<flutter::EncodableValue>& call,
                        std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  bool AddTrayIcon();
  void RemoveTrayIcon();
  void ShowTrayMenu();
  void ShowFromTray();
  void HideToTray();
  void NotifyVisibility(bool visible);
  void SetFullscreen(bool enabled);
  void Quit();
  void HandleMediaCall(const flutter::MethodCall<flutter::EncodableValue>& call,
                       std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void RunLater(std::function<void()> task);

  struct MediaJob {
    std::atomic<bool> cancelled{false};
    std::atomic<double> progress{0};
  };

  flutter::DartProject project_;
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> window_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> media_channel_;
  std::map<std::string, std::shared_ptr<MediaJob>> media_jobs_;
  std::mutex later_mutex_;
  std::vector<std::function<void()>> later_;
  NOTIFYICONDATAW tray_icon_{};
  bool tray_ok_ = false;
  bool quitting_ = false;
  bool fullscreen_ = false;
  WINDOWPLACEMENT placement_{sizeof(WINDOWPLACEMENT)};
  LONG_PTR saved_style_ = 0;
};

#endif
