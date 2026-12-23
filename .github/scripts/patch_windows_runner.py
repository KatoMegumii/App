#!/usr/bin/env python3
"""Patch generated Flutter Windows runner files to provide:
1. Seamless frameless Windows 11/10 window (hidden native white title bar by
   default, DWM rounded corners & dynamic dark/border/caption sync, top-edge
   resize hit-testing, and minimize/maximize/close/drag MethodChannel controls).
2. Automatic persistence & zero-flicker restoration of window size, position,
   and maximized state via HKCU\\Software\\KatoMegumii\\QingRead\\Window
   (multi-monitor safe, survives portable EXE upgrades)."""

import pathlib
import re
import sys


def patch_flutter_window_h(path: pathlib.Path) -> None:
    text = path.read_text(encoding="utf-8")

    inc_anchor = "#include <flutter/flutter_view_controller.h>"
    if inc_anchor not in text:
        raise RuntimeError(f"Anchor not found in {path}: {inc_anchor}")
    if "#include <flutter/method_channel.h>" not in text:
        text = text.replace(
            inc_anchor,
            inc_anchor
            + "\n#include <flutter/encodable_value.h>\n#include <flutter/method_channel.h>",
            1,
        )

    member_anchor = (
        "std::unique_ptr<flutter::FlutterViewController> flutter_controller_;"
    )
    if member_anchor not in text:
        raise RuntimeError(f"Anchor not found in {path}: {member_anchor}")
    if "hide_title_bar_" not in text:
        text = text.replace(
            member_anchor,
            member_anchor
            + "\n\n  void SetTitleBarHidden(bool hidden);\n"
            + "  void ApplyDwmAppearance(bool is_dark, uint32_t bg_colorref, uint32_t border_colorref);\n"
            + "  void RestoreWindowPlacement();\n"
            + "  void SaveWindowPlacement();\n"
            + "  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>\n"
            + "      window_channel_;\n"
            + "  bool hide_title_bar_ = true;\n"
            + "  bool pending_restore_maximized_ = false;\n"
            + "  bool placement_restored_ = false;\n"
            + "  RECT last_normal_rect_{0, 0, 0, 0};",
            1,
        )

    path.write_text(text, encoding="utf-8")


def patch_flutter_window_cpp(path: pathlib.Path) -> None:
    text = path.read_text(encoding="utf-8")

    inc_anchor = '#include "flutter_window.h"'
    if inc_anchor not in text:
        raise RuntimeError(f"Anchor not found in {path}: {inc_anchor}")
    if "#include <flutter/standard_method_codec.h>" not in text:
        text = text.replace(
            inc_anchor,
            inc_anchor
            + "\n\n#include <flutter/standard_method_codec.h>\n#include <windowsx.h>\n#include <algorithm>\n#include <cstdint>\n#include <variant>",
            1,
        )

    reg_anchor = "RegisterPlugins(flutter_controller_->engine());"
    if reg_anchor not in text:
        raise RuntimeError(f"Anchor not found in {path}: {reg_anchor}")
    if "com.katomegumii.qingread/window" not in text:
        channel_setup = """RegisterPlugins(flutter_controller_->engine());

  // Restore last window size/position BEFORE first frame is shown (zero jump).
  RestoreWindowPlacement();

  // Start frameless immediately with Windows 11 rounded corners & theme sync.
  ApplyDwmAppearance(false, 0x00FAFAFA, 0x00E4E4E7);
  if (HWND init_hwnd = GetHandle()) {
    SetWindowPos(init_hwnd, nullptr, 0, 0, 0, 0,
                 SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE |
                     SWP_NOZORDER | SWP_NOACTIVATE);
  }

  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.katomegumii.qingread/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HWND hwnd = GetHandle();
        if (!hwnd) {
          result->Success();
          return;
        }
        const auto& method = call.method_name();
        if (method == "setTitleBarHidden") {
          bool hidden = true;
          if (call.arguments()) {
            if (const auto* val = std::get_if<bool>(call.arguments())) {
              hidden = *val;
            }
          }
          SetTitleBarHidden(hidden);
          result->Success(flutter::EncodableValue(IsZoomed(hwnd) != FALSE));
        } else if (method == "setWindowAppearance") {
          bool is_dark = false;
          uint32_t bg_rgb = 0x00FAFAFA;
          uint32_t border_rgb = 0x00E4E4E7;
          if (call.arguments()) {
            if (const auto* args =
                    std::get_if<flutter::EncodableMap>(call.arguments())) {
              auto dark_it = args->find(flutter::EncodableValue("isDark"));
              if (dark_it != args->end()) {
                if (const auto* b = std::get_if<bool>(&dark_it->second)) {
                  is_dark = *b;
                }
              }
              auto extract_colorref = [&](const char* key, uint32_t fallback) {
                auto it = args->find(flutter::EncodableValue(key));
                if (it == args->end()) return fallback;
                int64_t argb = 0;
                if (const auto* v32 = std::get_if<int32_t>(&it->second)) {
                  argb = static_cast<uint32_t>(*v32);
                } else if (const auto* v64 = std::get_if<int64_t>(&it->second)) {
                  argb = *v64;
                } else {
                  return fallback;
                }
                uint32_t r = static_cast<uint32_t>((argb >> 16) & 0xFF);
                uint32_t g = static_cast<uint32_t>((argb >> 8) & 0xFF);
                uint32_t b = static_cast<uint32_t>(argb & 0xFF);
                return (b << 16) | (g << 8) | r;  // Win32 COLORREF (0x00BBGGRR)
              };
              bg_rgb = extract_colorref("bgColor", bg_rgb);
              border_rgb = extract_colorref("borderColor", border_rgb);
            }
          }
          ApplyDwmAppearance(is_dark, bg_rgb, border_rgb);
          result->Success();
        } else if (method == "isMaximized") {
          result->Success(flutter::EncodableValue(IsZoomed(hwnd) != FALSE));
        } else if (method == "minimize") {
          ShowWindow(hwnd, SW_MINIMIZE);
          result->Success();
        } else if (method == "toggleMaximize") {
          const bool currently_max = IsZoomed(hwnd) != FALSE;
          ShowWindow(hwnd, currently_max ? SW_RESTORE : SW_MAXIMIZE);
          SaveWindowPlacement();
          result->Success(flutter::EncodableValue(!currently_max));
        } else if (method == "close") {
          SaveWindowPlacement();
          PostMessage(hwnd, WM_CLOSE, 0, 0);
          result->Success();
        } else if (method == "startDragging") {
          result->Success();
          ReleaseCapture();
          PostMessage(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
        } else {
          result->NotImplemented();
        }
      });"""
        text = text.replace(reg_anchor, channel_setup, 1)

    destroy_pattern = re.compile(r"(void\s+FlutterWindow::OnDestroy\s*\(\s*\)\s*\{)")
    if not destroy_pattern.search(text):
        raise RuntimeError(f"OnDestroy anchor not found in {path}")
    if "window_channel_.reset();" not in text:
        text = destroy_pattern.sub(
            r"\1\n  SaveWindowPlacement();\n  window_channel_.reset();",
            text,
            count=1,
        )

    msg_pattern = re.compile(
        r"(LRESULT\s+FlutterWindow::MessageHandler\s*\([^)]*\)\s*noexcept\s*\{)",
        re.DOTALL,
    )
    if not msg_pattern.search(text):
        raise RuntimeError(f"MessageHandler anchor not found in {path}")
    if "void FlutterWindow::SetTitleBarHidden" not in text:
        helper_and_handler = r"""namespace {
constexpr wchar_t kWindowRegPath[] = L"Software\\KatoMegumii\\QingRead\\Window";

bool ReadRegDword(HKEY key, const wchar_t* name, DWORD* out) {
  DWORD type = 0;
  DWORD size = sizeof(DWORD);
  return RegQueryValueExW(key, name, nullptr, &type,
                          reinterpret_cast<LPBYTE>(out), &size) ==
             ERROR_SUCCESS &&
         type == REG_DWORD && size == sizeof(DWORD);
}

void WriteRegDword(HKEY key, const wchar_t* name, DWORD val) {
  RegSetValueExW(key, name, 0, REG_DWORD,
                 reinterpret_cast<const BYTE*>(&val), sizeof(DWORD));
}
}  // namespace

void FlutterWindow::RestoreWindowPlacement() {
  HWND hwnd = GetHandle();
  if (!hwnd) return;
  placement_restored_ = true;

  HKEY key = nullptr;
  if (RegOpenKeyExW(HKEY_CURRENT_USER, kWindowRegPath, 0, KEY_READ, &key) !=
      ERROR_SUCCESS) {
    return;
  }

  DWORD raw_left = 0, raw_top = 0, raw_w = 0, raw_h = 0, raw_max = 0;
  const bool ok_pos =
      ReadRegDword(key, L"Left", &raw_left) &&
      ReadRegDword(key, L"Top", &raw_top);
  const bool ok_size =
      ReadRegDword(key, L"Width", &raw_w) &&
      ReadRegDword(key, L"Height", &raw_h);
  ReadRegDword(key, L"Maximized", &raw_max);
  RegCloseKey(key);

  if (!ok_size) return;

  LONG width = static_cast<LONG>(raw_w);
  LONG height = static_cast<LONG>(raw_h);
  if (width < 480 || height < 500 || width > 8000 || height > 5000) {
    return;
  }

  LONG left = ok_pos ? static_cast<LONG>(static_cast<int32_t>(raw_left)) : 100;
  LONG top = ok_pos ? static_cast<LONG>(static_cast<int32_t>(raw_top)) : 80;
  RECT target{left, top, left + width, top + height};

  // Ensure the restored window lands on a currently connected monitor.
  HMONITOR mon = MonitorFromRect(&target, MONITOR_DEFAULTTONULL);
  if (!mon) {
    mon = MonitorFromWindow(hwnd, MONITOR_DEFAULTTOPRIMARY);
  }
  MONITORINFO mi{};
  mi.cbSize = sizeof(mi);
  if (mon && GetMonitorInfoW(mon, &mi)) {
    const RECT& work = mi.rcWork;
    const LONG max_w = work.right - work.left;
    const LONG max_h = work.bottom - work.top;
    width = (std::min)(width, max_w);
    height = (std::min)(height, max_h);
    if (!ok_pos || target.right <= work.left + 80 ||
        target.left >= work.right - 80 || target.bottom <= work.top + 60 ||
        target.top >= work.bottom - 60) {
      left = work.left + (max_w - width) / 2;
      top = work.top + (max_h - height) / 2;
    } else {
      left = (std::max)(work.left - width + 120,
                        (std::min)(left, work.right - 120));
      top = (std::max)(work.top, (std::min)(top, work.bottom - 80));
    }
  }

  last_normal_rect_ = RECT{left, top, left + width, top + height};
  SetWindowPos(hwnd, nullptr, left, top, width, height,
               SWP_NOZORDER | SWP_NOACTIVATE);
  pending_restore_maximized_ = (raw_max != 0);
}

void FlutterWindow::SaveWindowPlacement() {
  if (!placement_restored_) return;
  HWND hwnd = GetHandle();
  if (!hwnd || !IsWindow(hwnd)) return;

  const bool zoomed = IsZoomed(hwnd) != FALSE;
  const bool iconic = IsIconic(hwnd) != FALSE;

  if (!zoomed && !iconic) {
    RECT cur{};
    if (GetWindowRect(hwnd, &cur) &&
        (cur.right - cur.left) >= 480 && (cur.bottom - cur.top) >= 500) {
      last_normal_rect_ = cur;
    }
  }

  RECT rc = last_normal_rect_;
  if ((rc.right - rc.left) < 480 || (rc.bottom - rc.top) < 500) {
    WINDOWPLACEMENT wp{};
    wp.length = sizeof(wp);
    if (GetWindowPlacement(hwnd, &wp)) {
      rc = wp.rcNormalPosition;
    }
  }

  const LONG w = rc.right - rc.left;
  const LONG h = rc.bottom - rc.top;
  if (w < 480 || h < 500) return;

  bool is_max = zoomed;
  if (iconic) {
    WINDOWPLACEMENT wp{};
    wp.length = sizeof(wp);
    if (GetWindowPlacement(hwnd, &wp)) {
      is_max = (wp.flags & WPF_RESTORETOMAXIMIZED) != 0;
    }
  }

  HKEY key = nullptr;
  if (RegCreateKeyExW(HKEY_CURRENT_USER, kWindowRegPath, 0, nullptr, 0,
                      KEY_WRITE, nullptr, &key, nullptr) != ERROR_SUCCESS) {
    return;
  }
  WriteRegDword(key, L"Left", static_cast<DWORD>(static_cast<int32_t>(rc.left)));
  WriteRegDword(key, L"Top", static_cast<DWORD>(static_cast<int32_t>(rc.top)));
  WriteRegDword(key, L"Width", static_cast<DWORD>(w));
  WriteRegDword(key, L"Height", static_cast<DWORD>(h));
  WriteRegDword(key, L"Maximized", is_max ? 1 : 0);
  RegCloseKey(key);
}

void FlutterWindow::ApplyDwmAppearance(bool is_dark,
                                       uint32_t bg_colorref,
                                       uint32_t border_colorref) {
  HWND hwnd = GetHandle();
  if (!hwnd) return;
  using DwmSetWindowAttributeFn = HRESULT(WINAPI*)(HWND, DWORD, LPCVOID, DWORD);
  static HMODULE dwm_mod = LoadLibraryW(L"dwmapi.dll");
  static auto set_attr = dwm_mod
      ? reinterpret_cast<DwmSetWindowAttributeFn>(
            GetProcAddress(dwm_mod, "DwmSetWindowAttribute"))
      : nullptr;
  if (!set_attr) return;

  BOOL dark_val = is_dark ? TRUE : FALSE;
  // DWMWA_USE_IMMERSIVE_DARK_MODE (20 on Win10 2004+ / Win11, 19 on older Win10)
  set_attr(hwnd, 20, &dark_val, sizeof(dark_val));
  set_attr(hwnd, 19, &dark_val, sizeof(dark_val));

  // DWMWA_WINDOW_CORNER_PREFERENCE (33): DWMWCP_ROUND = 2 (Windows 11)
  DWORD corner_pref = 2;
  set_attr(hwnd, 33, &corner_pref, sizeof(corner_pref));

  // DWMWA_BORDER_COLOR (34) & DWMWA_CAPTION_COLOR (35) (Windows 11)
  DWORD border_val = static_cast<DWORD>(border_colorref);
  DWORD caption_val = static_cast<DWORD>(bg_colorref);
  set_attr(hwnd, 34, &border_val, sizeof(border_val));
  set_attr(hwnd, 35, &caption_val, sizeof(caption_val));
}

void FlutterWindow::SetTitleBarHidden(bool hidden) {
  if (hide_title_bar_ == hidden) {
    return;
  }
  hide_title_bar_ = hidden;
  HWND hwnd = GetHandle();
  if (!hwnd) {
    return;
  }
  SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
               SWP_FRAMECHANGED | SWP_NOMOVE | SWP_NOSIZE |
                   SWP_NOZORDER | SWP_NOACTIVATE);
  RedrawWindow(hwnd, nullptr, nullptr,
               RDW_FRAME | RDW_INVALIDATE | RDW_UPDATENOW);
}

__MSG_ANCHOR__
  if (message == WM_GETMINMAXINFO && lparam != 0) {
    auto* mmi = reinterpret_cast<MINMAXINFO*>(lparam);
    mmi->ptMinTrackSize.x = 480;
    mmi->ptMinTrackSize.y = 520;
  }
  if (message == WM_SHOWWINDOW && wparam == TRUE && pending_restore_maximized_) {
    pending_restore_maximized_ = false;
    PostMessage(hwnd, WM_SYSCOMMAND, SC_MAXIMIZE, 0);
  }
  if (message == WM_EXITSIZEMOVE || message == WM_CLOSE) {
    SaveWindowPlacement();
  }
  if (hide_title_bar_) {
    if (message == WM_NCCALCSIZE && wparam != 0) {
      auto* params = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam);
      const LONG original_top = params->rgrc[0].top;
      const LONG original_left = params->rgrc[0].left;
      const LRESULT def_result = DefWindowProc(hwnd, message, wparam, lparam);
      if (def_result != 0) {
        return def_result;
      }
      if (IsZoomed(hwnd) != FALSE) {
        const LONG frame_inset = params->rgrc[0].left - original_left;
        params->rgrc[0].top =
            original_top + (frame_inset > 0 ? frame_inset : 0);
      } else {
        params->rgrc[0].top = original_top;
      }
      return 0;
    }
    if (message == WM_NCHITTEST && IsZoomed(hwnd) == FALSE) {
      RECT win_rect{};
      if (GetWindowRect(hwnd, &win_rect)) {
        const int x = GET_X_LPARAM(lparam);
        const int y = GET_Y_LPARAM(lparam);
        constexpr int kResizeBorder = 6;
        if (y >= win_rect.top && y < win_rect.top + kResizeBorder) {
          if (x >= win_rect.left && x < win_rect.left + kResizeBorder * 2) {
            return HTTOPLEFT;
          }
          if (x <= win_rect.right && x > win_rect.right - kResizeBorder * 2) {
            return HTTOPRIGHT;
          }
          return HTTOP;
        }
      }
    }
    if (message == WM_NCACTIVATE && IsIconic(hwnd) == FALSE) {
      return DefWindowProc(hwnd, message, wparam, static_cast<LPARAM>(-1));
    }
  }
  if (message == WM_SIZE &&
      (wparam == static_cast<WPARAM>(SIZE_MAXIMIZED) ||
       wparam == static_cast<WPARAM>(SIZE_RESTORED))) {
    if (IsWindowVisible(hwnd)) {
      SaveWindowPlacement();
    }
    if (hide_title_bar_ && window_channel_) {
      window_channel_->InvokeMethod(
          "windowStateChanged",
          std::make_unique<flutter::EncodableValue>(
              wparam == static_cast<WPARAM>(SIZE_MAXIMIZED)));
    }
  }"""
        text = msg_pattern.sub(
            lambda m: helper_and_handler.replace("__MSG_ANCHOR__", m.group(1), 1),
            text,
            count=1,
        )

    path.write_text(text, encoding="utf-8")


def main() -> None:
    if len(sys.argv) != 2:
        print(f"Usage: {sys.argv[0]} <flutter_build_dir>", file=sys.stderr)
        sys.exit(1)

    build_dir = pathlib.Path(sys.argv[1])
    runner_dir = build_dir / "windows" / "runner"
    patch_flutter_window_h(runner_dir / "flutter_window.h")
    patch_flutter_window_cpp(runner_dir / "flutter_window.cpp")
    print("Successfully patched Windows runner for frameless DWM & window persistence.")


if __name__ == "__main__":
    main()
