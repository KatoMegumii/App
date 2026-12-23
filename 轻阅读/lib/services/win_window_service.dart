import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Controls the native Win32 frameless window, DWM appearance (rounded corners,
/// dark mode, border/caption color sync), and caption actions on Windows.
///
/// On non-Windows platforms every method is a safe no-op.
class WinWindowService {
  WinWindowService._();

  static const MethodChannel _channel =
      MethodChannel('com.katomegumii.qingread/window');

  /// Tracks whether the Windows host window is currently maximized.
  static final ValueNotifier<bool> isMaximized = ValueNotifier<bool>(false);

  /// When true (e.g. inside ReaderPage), the global integrated top title bar
  /// collapses so the reader can span 100% edge-to-edge with its own
  /// hover-to-reveal controls.
  static final ValueNotifier<bool> readerImmersiveMode =
      ValueNotifier<bool>(false);

  static bool _handlerInstalled = false;
  static int? _lastBgArgb;
  static int? _lastBorderArgb;
  static bool? _lastIsDark;

  static void _ensureHandler() {
    if (_handlerInstalled || !Platform.isWindows) return;
    _handlerInstalled = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'windowStateChanged' && call.arguments is bool) {
        isMaximized.value = call.arguments as bool;
      }
    });
  }

  /// Syncs Windows 11 DWM immersive dark mode, window border color, and caption
  /// color with the active StudioPalette so the outer window frame blends
  /// seamlessly into the UI.
  static Future<void> syncAppearance({
    required bool isDark,
    required Color bgColor,
    required Color borderColor,
  }) async {
    if (!Platform.isWindows) return;
    _ensureHandler();
    final bgArgb = bgColor.toARGB32();
    final borderArgb = borderColor.toARGB32();
    if (_lastIsDark == isDark &&
        _lastBgArgb == bgArgb &&
        _lastBorderArgb == borderArgb) {
      return;
    }
    _lastIsDark = isDark;
    _lastBgArgb = bgArgb;
    _lastBorderArgb = borderArgb;
    try {
      await _channel.invokeMethod<void>('setWindowAppearance', {
        'isDark': isDark,
        'bgColor': bgArgb,
        'borderColor': borderArgb,
      });
    } catch (_) {}
  }

  /// Hides or restores the native Windows title bar via WM_NCCALCSIZE.
  static Future<void> setTitleBarHidden(bool hidden) async {
    if (!Platform.isWindows) return;
    _ensureHandler();
    try {
      final res = await _channel.invokeMethod<dynamic>(
        'setTitleBarHidden',
        hidden,
      );
      if (res is bool) {
        isMaximized.value = res;
      }
    } catch (_) {}
  }

  /// Refreshes [isMaximized] from the Win32 host window.
  static Future<void> syncWindowState() async {
    if (!Platform.isWindows) return;
    _ensureHandler();
    try {
      final res = await _channel.invokeMethod<dynamic>('isMaximized');
      if (res is bool) {
        isMaximized.value = res;
      }
    } catch (_) {}
  }

  static Future<void> minimize() async {
    if (!Platform.isWindows) return;
    _ensureHandler();
    try {
      await _channel.invokeMethod<void>('minimize');
    } catch (_) {}
  }

  static Future<void> toggleMaximize() async {
    if (!Platform.isWindows) return;
    _ensureHandler();
    try {
      final res = await _channel.invokeMethod<dynamic>('toggleMaximize');
      if (res is bool) {
        isMaximized.value = res;
      }
    } catch (_) {}
  }

  static Future<void> close() async {
    if (!Platform.isWindows) return;
    _ensureHandler();
    try {
      await _channel.invokeMethod<void>('close');
    } catch (_) {}
  }

  static Future<void> startDragging() async {
    if (!Platform.isWindows) return;
    _ensureHandler();
    try {
      await _channel.invokeMethod<void>('startDragging');
    } catch (_) {}
  }
}
