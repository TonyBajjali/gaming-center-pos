#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>

#include "flutter/generated_plugin_registrant.h"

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
  RegisterWindowChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  window_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT FlutterWindow::MessageHandler(
    HWND hwnd,
    UINT const message,
    WPARAM const wparam,
    LPARAM const lparam) noexcept {

  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(
            hwnd, message, wparam, lparam);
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

void FlutterWindow::RegisterWindowChannel() {
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "gaming_center_pos/window",
          &flutter::StandardMethodCodec::GetInstance());

  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "minimize") {
          ShowWindow(GetHandle(), SW_MINIMIZE);
          result->Success();
        } else if (call.method_name() == "close") {
          PostMessage(GetHandle(), WM_CLOSE, 0, 0);
          result->Success();
        } else if (call.method_name() == "setFullScreen") {
          const bool* value =
              call.arguments() ? std::get_if<bool>(call.arguments()) : nullptr;
          if (!value) {
            result->Error("bad_argument", "setFullScreen expects a bool");
            return;
          }
          MakeBorderless(*value);
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
}

void FlutterWindow::MakeBorderless(bool cover_taskbar) {
  HWND hwnd = GetHandle();
  if (!hwnd) return;

  // WS_MINIMIZEBOX stays, so the taskbar button can still minimize.
  LONG style = GetWindowLong(hwnd, GWL_STYLE);
  style &= ~(WS_CAPTION | WS_THICKFRAME | WS_MAXIMIZEBOX);
  style |= WS_POPUP;
  SetWindowLong(hwnd, GWL_STYLE, style);

  MONITORINFO monitor = {};
  monitor.cbSize = sizeof(MONITORINFO);
  GetMonitorInfo(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST), &monitor);

  const RECT& area = cover_taskbar ? monitor.rcMonitor : monitor.rcWork;
  SetWindowPos(hwnd, HWND_TOP, area.left, area.top, area.right - area.left,
               area.bottom - area.top, SWP_FRAMECHANGED | SWP_NOOWNERZORDER);
}
