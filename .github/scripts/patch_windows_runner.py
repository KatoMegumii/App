#!/usr/bin/env python3
"""Patch generated Flutter Windows runner files to support toggling the native
Win32 title bar and controlling window minimize/maximize/close/drag from Dart."""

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
            + "  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>\n"
            + "      window_channel_;\n"
            + "  bool hide_title_bar_ = false;",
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
            + "\n\n#include <flutter/standard_method_codec.h>\n#include <variant>",
            1,
        )

    reg_anchor = "RegisterPlugins(flutter_controller_->engine());"
    if reg_anchor not in text:
        raise RuntimeError(f"Anchor not found in {path}: {reg_anchor}")
    if "com.katomegumii.qingread/window" not in text:
        channel_setup = """RegisterPlugins(flutter_controller_->engine());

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
          bool hidden = false;
          if (call.arguments()) {
            if (const auto* val = std::get_if<bool>(call.arguments())) {
              hidden = *val;
            }
          }
          SetTitleBarHidden(hidden);
          result->Success(flutter::EncodableValue(IsZoomed(hwnd) != FALSE));
        } else if (method == "isMaximized") {
          result->Success(flutter::EncodableValue(IsZoomed(hwnd) != FALSE));
        } else if (method == "minimize") {
          ShowWindow(hwnd, SW_MINIMIZE);
          result->Success();
        } else if (method == "toggleMaximize") {
          const bool currently_max = IsZoomed(hwnd) != FALSE;
          ShowWindow(hwnd, currently_max ? SW_RESTORE : SW_MAXIMIZE);
          result->Success(flutter::EncodableValue(!currently_max));
        } else if (method == "close") {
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
        text = destroy_pattern.sub(r"\1\n  window_channel_.reset();", text, count=1)

    msg_pattern = re.compile(
        r"(LRESULT\s+FlutterWindow::MessageHandler\s*\([^)]*\)\s*noexcept\s*\{)",
        re.DOTALL,
    )
    if not msg_pattern.search(text):
        raise RuntimeError(f"MessageHandler anchor not found in {path}")
    if "void FlutterWindow::SetTitleBarHidden" not in text:
        helper_and_handler = r"""void FlutterWindow::SetTitleBarHidden(bool hidden) {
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

\1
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
    if (message == WM_NCACTIVATE && IsIconic(hwnd) == FALSE) {
      return DefWindowProc(hwnd, message, wparam, static_cast<LPARAM>(-1));
    }
  }
  if (hide_title_bar_ && message == WM_SIZE && window_channel_ &&
      (wparam == static_cast<WPARAM>(SIZE_MAXIMIZED) ||
       wparam == static_cast<WPARAM>(SIZE_RESTORED))) {
    window_channel_->InvokeMethod(
        "windowStateChanged",
        std::make_unique<flutter::EncodableValue>(
            wparam == static_cast<WPARAM>(SIZE_MAXIMIZED)));
  }"""
        text = msg_pattern.sub(helper_and_handler, text, count=1)

    path.write_text(text, encoding="utf-8")


def main() -> None:
    if len(sys.argv) != 2:
        print(f"Usage: {sys.argv[0]} <flutter_build_dir>", file=sys.stderr)
        sys.exit(1)

    build_dir = pathlib.Path(sys.argv[1])
    runner_dir = build_dir / "windows" / "runner"
    patch_flutter_window_h(runner_dir / "flutter_window.h")
    patch_flutter_window_cpp(runner_dir / "flutter_window.cpp")
    print("Successfully patched Windows runner for dynamic reader title bar.")


if __name__ == "__main__":
    main()
