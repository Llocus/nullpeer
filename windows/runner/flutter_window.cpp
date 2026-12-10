#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <cwchar>
#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"
#include "resource.h"

namespace {

constexpr UINT kTrayMessage = WM_APP + 1;
constexpr UINT kTrayId = 1;
constexpr UINT kMenuOpen = 1001;
constexpr UINT kMenuQuit = 1002;

struct TrayLabels {
  const wchar_t* open;
  const wchar_t* quit;
};

TrayLabels LabelsForSystem() {
  switch (PRIMARYLANGID(GetUserDefaultUILanguage())) {
    case LANG_PORTUGUESE:
      return {L"Abrir NullPeer", L"Sair"};
    case LANG_SPANISH:
      return {L"Abrir NullPeer", L"Salir"};
    default:
      return {L"Open NullPeer", L"Quit"};
  }
}

}

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  window_channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      flutter_controller_->engine()->messenger(), "nullpeer/window",
      &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) { HandleWindowCall(call, std::move(result)); });

  tray_ok_ = AddTrayIcon();

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (tray_ok_ && std::wcsstr(GetCommandLineW(), L"--hidden") != nullptr) {
      NotifyVisibility(false);
      return;
    }
    this->Show();
  });

  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  RemoveTrayIcon();
  window_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

bool FlutterWindow::AddTrayIcon() {
  tray_icon_ = {};
  tray_icon_.cbSize = sizeof(NOTIFYICONDATAW);
  tray_icon_.hWnd = GetHandle();
  tray_icon_.uID = kTrayId;
  tray_icon_.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  tray_icon_.uCallbackMessage = kTrayMessage;
  tray_icon_.hIcon = static_cast<HICON>(LoadImageW(GetModuleHandle(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON), IMAGE_ICON,
                                                    GetSystemMetrics(SM_CXSMICON), GetSystemMetrics(SM_CYSMICON), 0));
  wcscpy_s(tray_icon_.szTip, L"NullPeer");
  return Shell_NotifyIconW(NIM_ADD, &tray_icon_) == TRUE;
}

void FlutterWindow::RemoveTrayIcon() {
  if (!tray_ok_) return;
  Shell_NotifyIconW(NIM_DELETE, &tray_icon_);
  if (tray_icon_.hIcon != nullptr) DestroyIcon(tray_icon_.hIcon);
  tray_icon_.hIcon = nullptr;
  tray_ok_ = false;
}

void FlutterWindow::ShowTrayMenu() {
  HMENU menu = CreatePopupMenu();
  if (menu == nullptr) return;
  const TrayLabels labels = LabelsForSystem();
  AppendMenuW(menu, MF_STRING, kMenuOpen, labels.open);
  AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
  AppendMenuW(menu, MF_STRING, kMenuQuit, labels.quit);
  POINT cursor;
  GetCursorPos(&cursor);
  SetForegroundWindow(GetHandle());
  const UINT command = TrackPopupMenu(menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON, cursor.x, cursor.y, 0, GetHandle(), nullptr);
  DestroyMenu(menu);
  if (command == kMenuOpen) ShowFromTray();
  if (command == kMenuQuit) Quit();
}

void FlutterWindow::ShowFromTray() {
  HWND window = GetHandle();
  ShowWindow(window, IsIconic(window) ? SW_RESTORE : SW_SHOW);
  SetForegroundWindow(window);
  NotifyVisibility(true);
}

void FlutterWindow::HideToTray() {
  ShowWindow(GetHandle(), SW_HIDE);
  NotifyVisibility(false);
}

void FlutterWindow::NotifyVisibility(bool visible) {
  if (window_channel_) {
    window_channel_->InvokeMethod("visibilityChanged", std::make_unique<flutter::EncodableValue>(visible));
  }
}

void FlutterWindow::SetFullscreen(bool enabled) {
  HWND window = GetHandle();
  if (enabled == fullscreen_) return;
  if (enabled) {
    saved_style_ = GetWindowLongPtr(window, GWL_STYLE);
    GetWindowPlacement(window, &placement_);
    MONITORINFO monitor{sizeof(MONITORINFO)};
    GetMonitorInfo(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST), &monitor);
    SetWindowLongPtr(window, GWL_STYLE, saved_style_ & ~WS_OVERLAPPEDWINDOW);
    SetWindowPos(window, HWND_TOP, monitor.rcMonitor.left, monitor.rcMonitor.top, monitor.rcMonitor.right - monitor.rcMonitor.left,
                 monitor.rcMonitor.bottom - monitor.rcMonitor.top, SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  } else {
    SetWindowLongPtr(window, GWL_STYLE, saved_style_);
    SetWindowPlacement(window, &placement_);
    SetWindowPos(window, nullptr, 0, 0, 0, 0, SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_FRAMECHANGED);
  }
  fullscreen_ = enabled;
}

void FlutterWindow::Quit() {
  quitting_ = true;
  RemoveTrayIcon();
  PostMessage(GetHandle(), WM_CLOSE, 0, 0);
}

void FlutterWindow::HandleWindowCall(const flutter::MethodCall<flutter::EncodableValue>& call,
                                     std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  HWND window = GetHandle();
  const std::string& method = call.method_name();
  if (method == "isVisible") {
    result->Success(flutter::EncodableValue(IsWindowVisible(window) == TRUE));
  } else if (method == "hasTray") {
    result->Success(flutter::EncodableValue(tray_ok_));
  } else if (method == "isMinimized") {
    result->Success(flutter::EncodableValue(IsIconic(window) == TRUE));
  } else if (method == "geometry") {
    WINDOWPLACEMENT placement{sizeof(WINDOWPLACEMENT)};
    GetWindowPlacement(window, &placement);
    const RECT& rect = placement.rcNormalPosition;
    const bool maximized = placement.showCmd == SW_SHOWMAXIMIZED;
    result->Success(flutter::EncodableValue(std::to_string(rect.left) + "," + std::to_string(rect.top) + "," +
                                            std::to_string(rect.right - rect.left) + "," + std::to_string(rect.bottom - rect.top) +
                                            "," + (maximized ? "1" : "0")));
  } else if (method == "show") {
    ShowFromTray();
    result->Success();
  } else if (method == "attention") {
    ShowFromTray();
    FLASHWINFO flash{sizeof(FLASHWINFO), window, FLASHW_ALL | FLASHW_TIMERNOFG, 0, 0};
    FlashWindowEx(&flash);
    result->Success();
  } else if (method == "setFullscreen") {
    const auto* enabled = std::get_if<bool>(call.arguments());
    SetFullscreen(enabled != nullptr && *enabled);
    result->Success();
  } else if (method == "quit") {
    result->Success();
    Quit();
  } else {
    result->NotImplemented();
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == kTrayMessage) {
    switch (LOWORD(lparam)) {
      case WM_LBUTTONUP:
      case WM_LBUTTONDBLCLK:
        ShowFromTray();
        return 0;
      case WM_RBUTTONUP:
      case WM_CONTEXTMENU:
        ShowTrayMenu();
        return 0;
    }
    return 0;
  }
  static const UINT taskbar_created = RegisterWindowMessageW(L"TaskbarCreated");
  if (message == taskbar_created && taskbar_created != 0) {
    tray_ok_ = AddTrayIcon();
    return 0;
  }
  if (message == WM_CLOSE && tray_ok_ && !quitting_) {
    HideToTray();
    return 0;
  }

  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
