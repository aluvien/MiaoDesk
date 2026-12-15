#include "flutter_window.h"

#include <desktop_multi_window/desktop_multi_window_plugin.h>
#include <texture_rgba_renderer/texture_rgba_renderer_plugin_c_api.h>
#include <flutter_gpu_texture_renderer/flutter_gpu_texture_renderer_plugin_c_api.h>

#include "flutter/generated_plugin_registrant.h"

#include <flutter/event_channel.h>
#include <flutter/event_sink.h>
#include <flutter/event_stream_handler_functions.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <flutter_windows.h>
#include <windows.h>
#include <wincred.h>
#include <gdiplus.h>
#include <objidl.h>
#pragma comment(lib, "Gdiplus.lib")
#pragma comment(lib, "Ole32.lib")
#pragma comment(lib, "Advapi32.lib")

#include <algorithm>
#include <vector>
#include <optional>
#include <memory>

#include "win32_desktop.h"

namespace {

std::optional<std::vector<uint8_t>> ReadWallpaperThumbnail() {
  wchar_t path[MAX_PATH] = {};
  if (!SystemParametersInfoW(SPI_GETDESKWALLPAPER, MAX_PATH, path, 0) || !path[0])
    return std::nullopt;
  Gdiplus::GdiplusStartupInput input;
  ULONG_PTR token = 0;
  if (Gdiplus::GdiplusStartup(&token, &input, nullptr) != Gdiplus::Ok)
    return std::nullopt;
  auto bytes = [&]() -> std::optional<std::vector<uint8_t>> {
    Gdiplus::Image image(path);
    const UINT width = image.GetWidth(), height = image.GetHeight();
    if (image.GetLastStatus() != Gdiplus::Ok || !width || !height) return std::nullopt;
    const double scale = (std::min)(1.0, 320.0 / (std::max)(width, height));
    const int w = (std::max)(1, static_cast<int>(width * scale));
    const int h = (std::max)(1, static_cast<int>(height * scale));
    Gdiplus::Bitmap thumbnail(w, h, PixelFormat24bppRGB);
    {
      Gdiplus::Graphics graphics(&thumbnail);
      graphics.SetInterpolationMode(Gdiplus::InterpolationModeHighQualityBicubic);
      if (graphics.DrawImage(&image, 0, 0, w, h) != Gdiplus::Ok) return std::nullopt;
    }
    const CLSID jpeg = {0x557cf401, 0x1a04, 0x11d3, {0x9a, 0x73, 0, 0, 0xf8, 0x1e, 0xf3, 0x2e}};
    for (ULONG quality : {80UL, 60UL, 40UL, 20UL, 10UL}) {
      IStream* stream = nullptr;
      if (FAILED(CreateStreamOnHGlobal(nullptr, TRUE, &stream))) return std::nullopt;
      Gdiplus::EncoderParameters params{};
      params.Count = 1;
      params.Parameter[0].Guid = Gdiplus::EncoderQuality;
      params.Parameter[0].Type = Gdiplus::EncoderParameterValueTypeLong;
      params.Parameter[0].NumberOfValues = 1;
      params.Parameter[0].Value = &quality;
      const auto status = thumbnail.Save(stream, &jpeg, &params);
      STATSTG stat{};
      std::optional<std::vector<uint8_t>> output;
      if (status == Gdiplus::Ok && SUCCEEDED(stream->Stat(&stat, STATFLAG_NONAME)) &&
          stat.cbSize.QuadPart > 0 && stat.cbSize.QuadPart <= 32768) {
        LARGE_INTEGER start{};
        if (SUCCEEDED(stream->Seek(start, STREAM_SEEK_SET, nullptr))) {
          std::vector<uint8_t> data(static_cast<size_t>(stat.cbSize.QuadPart));
          ULONG read = 0;
          if (SUCCEEDED(stream->Read(data.data(), static_cast<ULONG>(data.size()), &read)) && read == data.size())
            output = std::move(data);
        }
      }
      stream->Release();
      if (output) return output;
    }
    return std::nullopt;
  }();
  Gdiplus::GdiplusShutdown(token);
  return bytes;
}

// If the window is resized between the creation of the Flutter surface and the
// present of the first frame - which is what the PowerToys FancyZones option
// "Move newly created windows to their last known zone" does - the embedder's
// resize synchronization enters kResizeStarted and from then on only presents
// frames that match the new size. A frame already generated for the old size
// is rejected, nothing schedules a matching one, and the window stays white
// until a real resize re-enters OnWindowSizeChanged, which resets the resize
// target and resends the window metrics. That is why minimize/restore heals
// it; ForceChildRefresh() below does the same programmatically.
// https://github.com/rustdesk/rustdesk/issues/6756
// https://github.com/flutter/flutter/issues/159630
//
// The timer below drives that recovery. Two subtleties, verified against the
// embedder sources (identical in 3.24.5 and 3.44.0):
// - FlutterViewController::ForceRedraw() only schedules a frame when NO resize
//   is pending (resize_status_ == kDone), so it cannot heal the wedge above.
//   It is kept as a cheap first kick for the case it was designed for: a
//   window created hidden and shown later, with nothing scheduling a frame.
// - The SetNextFrameCallback used to detect the first frame fires when a frame
//   is GENERATED (raster thread), even if the resize gate then rejects its
//   present. So it must not be the only stop condition: one final
//   ForceChildRefresh() is issued to guarantee a present at the current size.
//   Note this premise is not load-bearing, and the redundancy is deliberate:
//   if the callback in fact only fired on a successful present, then
//   first_frame_rendered_ would stay false and the timer below would keep
//   nudging until it healed.
// This also relies on HandleTopLevelWindowProc not consuming WM_TIMER (no
// plugin registers a delegate for it today).
constexpr UINT_PTR kForceRedrawTimerId = 0xFB15;
constexpr UINT kForceRedrawIntervalMs = 200;
// Give up eventually (with a log), so a genuinely stuck engine doesn't keep a
// timer alive forever. 25 * 200ms covers slow starts comfortably.
constexpr UINT kForceRedrawMaxTries = 25;
// The first ticks use the cheap ForceRedraw(); later ticks use
// ForceChildRefresh(), which may block the platform thread for up to 2x100ms
// per call (each nudge re-enters the 100ms resize wait).
constexpr UINT kForceRedrawCheapTries = 2;

// A nonzero intermediate width can time out before Flutter resizes its surface.
// Restoring the old width then leaves that intermediate resize pending. Zero
// width resends metrics without creating a new resize target, as in the plugin.
void ForceChildRefresh(HWND child) {
  if (!child) {
    return;
  }
  // FancyZones can queue a hide before the Flutter view is reparented.
  if ((GetWindowLongPtr(child, GWL_STYLE) & WS_VISIBLE) == 0) {
    ShowWindow(child, SW_SHOWNA);
  }
  RECT rect;
  GetWindowRect(child, &rect);
  LONG width = rect.right - rect.left;
  LONG height = rect.bottom - rect.top;
  SetWindowPos(child, nullptr, 0, 0, 0, height,
               SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_NOMOVE | SWP_FRAMECHANGED);
  SetWindowPos(child, nullptr, 0, 0, width, height,
               SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_NOMOVE | SWP_FRAMECHANGED);
}

bool SetSessionStyle(HWND window, LONG_PTR style) {
  SetLastError(ERROR_SUCCESS);
  return SetWindowLongPtr(window, GWL_EXSTYLE, style) != 0 ||
         GetLastError() == ERROR_SUCCESS;
}

std::optional<int> SessionWindowOpacity(HWND window, const flutter::EncodableValue* args,
                                        bool& added_layer) {
  SetLastError(ERROR_SUCCESS);
  const LONG_PTR style = GetWindowLongPtr(window, GWL_EXSTYLE);
  if (!style && GetLastError() != ERROR_SUCCESS) {
    return std::nullopt;
  }
  const bool layered = (style & WS_EX_LAYERED) != 0;
  COLORREF key = 0;
  BYTE alpha = 255;
  DWORD flags = 0;
  if (layered && !GetLayeredWindowAttributes(window, &key, &alpha, &flags)) {
    return std::nullopt;
  }
  if (!args || std::holds_alternative<std::monostate>(*args)) {
    return (flags & LWA_ALPHA) ? (alpha * 100 + 127) / 255 : 100;
  }
  const auto* percent = std::get_if<int>(args);
  if (!percent || *percent < 30 || *percent > 100) {
    return std::nullopt;
  }
  if (*percent == 100 && (!layered || (added_layer && !(flags & LWA_COLORKEY)))) {
    if (layered && !SetSessionStyle(window, style & ~WS_EX_LAYERED)) {
      return std::nullopt;
    }
    added_layer = false;
  } else {
    if (!layered) {
      if (!SetSessionStyle(window, style | WS_EX_LAYERED)) {
        return std::nullopt;
      }
      added_layer = true;
    }
    const BYTE value = static_cast<BYTE>((*percent * 255 + 50) / 100);
    if (!SetLayeredWindowAttributes(window, key, value, flags | LWA_ALPHA)) {
      if (!layered && SetSessionStyle(window, style)) {
        added_layer = false;
      }
      return std::nullopt;
    }
  }
  return SessionWindowOpacity(window, nullptr, added_layer);
}

struct SessionWindowFrame {
  RECT rect;
  bool topmost;
};

std::optional<bool> SessionMiniWindow(HWND window,
                                      const flutter::EncodableValue* args,
                                      std::optional<SessionWindowFrame>& saved) {
  if (!args || std::holds_alternative<std::monostate>(*args)) {
    return saved.has_value();
  }
  const auto* height = std::get_if<int>(args);
  if (!height) {
    return std::nullopt;
  }
  constexpr UINT flags = SWP_NOACTIVATE | SWP_NOOWNERZORDER;
  if (*height == 0) {
    if (saved) {
      const RECT& rect = saved->rect;
      if (!SetWindowPos(window, saved->topmost ? HWND_TOPMOST : HWND_NOTOPMOST,
                        rect.left, rect.top, rect.right - rect.left,
                        rect.bottom - rect.top, flags)) {
        return std::nullopt;
      }
      saved.reset();
    }
    return false;
  }
  if (*height < 200 || *height > 550 || IsIconic(window) || IsZoomed(window)) {
    return std::nullopt;
  }
  const HMONITOR monitor = MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST);
  MONITORINFO info{};
  info.cbSize = sizeof(info);
  if (!monitor || !GetMonitorInfo(monitor, &info)) {
    return std::nullopt;
  }
  const int dpi = static_cast<int>(FlutterDesktopGetDpiForMonitor(monitor));
  if (dpi <= 0) {
    return std::nullopt;
  }
  SessionWindowFrame original{};
  if (!saved) {
    SetLastError(ERROR_SUCCESS);
    const LONG_PTR style = GetWindowLongPtr(window, GWL_EXSTYLE);
    if ((!style && GetLastError() != ERROR_SUCCESS) ||
        !GetWindowRect(window, &original.rect)) {
      return std::nullopt;
    }
    original.topmost = (style & WS_EX_TOPMOST) != 0;
  }
  const int width = MulDiv(480, dpi, 96);
  const int inset = MulDiv(16, dpi, 96);
  if (!SetWindowPos(window, HWND_TOPMOST, info.rcWork.right - width - inset,
                    info.rcWork.top + inset, width, MulDiv(*height, dpi, 96),
                    flags)) {
    return std::nullopt;
  }
  if (!saved) {
    saved = original;
  }
  return true;
}

void RegisterSessionOpacity(flutter::FlutterViewController* controller) {
  const HWND view = controller->view()->GetNativeWindow();
  const HWND window = GetAncestor(view, GA_ROOT);
  flutter::MethodChannel<> channel(controller->engine()->messenger(),
                                   "org.rustdesk.rustdesk/host",
                                   &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler(
      [view, window, added_layer = std::make_shared<bool>(false),
       saved = std::make_shared<std::optional<SessionWindowFrame>>()](
          const flutter::MethodCall<>& call,
          std::unique_ptr<flutter::MethodResult<>> result) {
        if (call.method_name() == "sessionMiniWindow") {
          if (window && window != view && GetAncestor(view, GA_ROOT) == window) {
            auto value = SessionMiniWindow(window, call.arguments(), *saved);
            if (value.has_value()) {
              result->Success(flutter::EncodableValue(*value));
              return;
            }
          }
          result->Error("mini_window", "Cannot read or change mini window");
          return;
        }
        if (call.method_name() != "sessionWindowOpacity") {
          result->NotImplemented();
          return;
        }
        if (window && window != view && GetAncestor(view, GA_ROOT) == window) {
          auto value = SessionWindowOpacity(window, call.arguments(), *added_layer);
          if (value) {
            result->Success(flutter::EncodableValue(*value));
            return;
          }
        }
        result->Error("window_opacity", "Cannot read or change window opacity");
      });
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());

  flutter::MethodChannel<> channel(
    flutter_controller_->engine()->messenger(),
    "org.rustdesk.rustdesk/host",
    &flutter::StandardMethodCodec::GetInstance());

  channel.SetMethodCallHandler(
    [](const flutter::MethodCall<>& call, std::unique_ptr<flutter::MethodResult<>> result) {
      if (call.method_name() == "readWallpaperThumbnail") {
        auto bytes = ReadWallpaperThumbnail();
        if (bytes) result->Success(flutter::EncodableValue(std::move(*bytes)));
        else result->Success();
        return;
      }
      if (call.method_name() == "readAccountSession" ||
          call.method_name() == "saveAccountSession") {
        wchar_t target[] = L"MiaoDesk/DesktopAccount";
        if (call.method_name() == "readAccountSession") {
          PCREDENTIALW entry = nullptr;
          if (CredReadW(target, CRED_TYPE_GENERIC, 0, &entry)) {
            std::string value(reinterpret_cast<const char*>(entry->CredentialBlob),
                              entry->CredentialBlobSize);
            CredFree(entry);
            result->Success(flutter::EncodableValue(value));
            return;
          }
        } else if (call.arguments() && std::holds_alternative<std::string>(*call.arguments())) {
          auto value = std::get<std::string>(*call.arguments());
          CREDENTIALW entry{};
          entry.Type = CRED_TYPE_GENERIC;
          entry.TargetName = target;
          entry.Persist = CRED_PERSIST_LOCAL_MACHINE;
          entry.CredentialBlob = reinterpret_cast<BYTE*>(value.data());
          entry.CredentialBlobSize = static_cast<DWORD>(value.size());
          if (CredWriteW(&entry, 0)) {
            result->Success();
            return;
          }
          result->Error("credential", "Cannot save session");
          return;
        } else if (CredDeleteW(target, CRED_TYPE_GENERIC, 0)) {
          result->Success();
          return;
        }
        if (GetLastError() == ERROR_NOT_FOUND) result->Success();
        else result->Error("credential", "Credential store unavailable");
        return;
      }
      if (call.method_name() == "bumpMouse") {
        auto arguments = call.arguments();

        int dx = 0, dy = 0;

        if (std::holds_alternative<flutter::EncodableMap>(*arguments)) {
          auto argsMap = std::get<flutter::EncodableMap>(*arguments);

          auto dxIt = argsMap.find(flutter::EncodableValue("dx"));
          auto dyIt = argsMap.find(flutter::EncodableValue("dy"));

          if ((dxIt != argsMap.end()) && std::holds_alternative<int>(dxIt->second)) {
            dx = std::get<int>(dxIt->second);
          }
          if ((dyIt != argsMap.end()) && std::holds_alternative<int>(dyIt->second)) {
            dy = std::get<int>(dyIt->second);
          }
        } else if (std::holds_alternative<flutter::EncodableList>(*arguments)) {
          auto argsList = std::get<flutter::EncodableList>(*arguments);

          if ((argsList.size() >= 1) && std::holds_alternative<int>(argsList[0])) {
            dx = std::get<int>(argsList[0]);
          }
          if ((argsList.size() >= 2) && std::holds_alternative<int>(argsList[1])) {
            dy = std::get<int>(argsList[1]);
          }
        }

        bool succeeded = Win32Desktop::BumpMouse(dx, dy);

        result->Success(succeeded);
      }
    });

  DesktopMultiWindowSetWindowCreatedCallback([](void *controller) {
    auto *flutter_view_controller =
        reinterpret_cast<flutter::FlutterViewController *>(controller);
    auto *registry = flutter_view_controller->engine();
    RegisterSessionOpacity(flutter_view_controller);
    TextureRgbaRendererPluginCApiRegisterWithRegistrar(
        registry->GetRegistrarForPlugin("TextureRgbaRendererPlugin"));
    FlutterGpuTextureRendererPluginCApiRegisterWithRegistrar(
        registry->GetRegistrarForPlugin("FlutterGpuTextureRendererPluginCApi"));
  });
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  // See the comment on kForceRedrawTimerId above.
  flutter_controller_->engine()->SetNextFrameCallback(
      [this]() { first_frame_rendered_ = true; });
  SetTimer(GetHandle(), kForceRedrawTimerId, kForceRedrawIntervalMs, nullptr);

  return true;
}

void FlutterWindow::OnDestroy() {
  KillTimer(GetHandle(), kForceRedrawTimerId);
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Give Flutter, including plugins, an opportunity to handle window messages.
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
    case WM_TIMER:
      if (wparam == kForceRedrawTimerId) {
        if (!flutter_controller_) {
          KillTimer(hwnd, kForceRedrawTimerId);
        } else if (first_frame_rendered_) {
          // A frame was generated, which does not mean it was presented: if a
          // resize was pending, the gate rejected it (see the comment on
          // kForceRedrawTimerId). One child refresh guarantees a present at the
          // current size. Unconditional because gating it bought nothing: the
          // WM_SIZE that CreateWindow() sends already arrives before the first
          // frame, so the flag this used to check was always set by the time we
          // got here. Doing it unconditionally is safe either way - at worst it
          // is one extra nudge, and it is cheap once the engine is running.
          ForceChildRefresh(flutter_controller_->view()->GetNativeWindow());
          KillTimer(hwnd, kForceRedrawTimerId);
        } else if (++force_redraw_tries_ > kForceRedrawMaxTries) {
          // Not std::cerr: the runner only attaches a console when started from
          // one or under a debugger (see main.cpp), and this fires on end-user
          // machines. OutputDebugString is readable with DebugView there.
          OutputDebugStringA(
              "rustdesk: Flutter window did not render its first frame, "
              "giving up.\n");
          KillTimer(hwnd, kForceRedrawTimerId);
        } else if (force_redraw_tries_ <= kForceRedrawCheapTries) {
          flutter_controller_->ForceRedraw();
        } else {
          ForceChildRefresh(flutter_controller_->view()->GetNativeWindow());
        }
        return 0;
      }
      break;
    case WM_SHOWWINDOW:
      // A window created hidden (e.g. the connection manager) may be shown
      // long after the creation-time force-redraw timer has given up, and
      // FancyZones moves windows exactly when they are shown. Re-arm the
      // protection if the first frame still hasn't been rendered by now (see
      // kForceRedrawTimerId).
      if (wparam == TRUE && !first_frame_rendered_ && flutter_controller_) {
        force_redraw_tries_ = 0;
        SetTimer(hwnd, kForceRedrawTimerId, kForceRedrawIntervalMs, nullptr);
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
