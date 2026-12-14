import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Controls the native Win32 title bar and caption actions on Windows.
///
/// On non-Windows platforms every method is a safe no-op.
class WinWindowService {
  WinWindowService._();

  static const MethodChannel _channel =
      MethodChannel('com.katomegumii.qingread/window');

  /// Tracks whether the Windows host window is currently maximized.
  static final ValueNotifier<bool> isMaximized = ValueNotifier<bool>(false);

  static bool _handlerInstalled = false;

  static void _ensureHandler() {
    if (_handlerInstalled || !Platform.isWindows) return;
    _handlerInstalled = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'windowStateChanged' && call.arguments is bool) {
        isMaximized.value = call.arguments as bool;
      }
    });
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
