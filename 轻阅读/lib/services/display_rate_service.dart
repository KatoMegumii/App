import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// 可变刷新率模式（LTPO / ProMotion / 高刷屏省电与顺滑平衡）
enum RefreshRateMode {
  /// 智能可变：滑动/翻页/触摸瞬间拉满最高刷新率（120Hz+），阅读静止自动降档省电
  adaptive,

  /// 全局高刷：始终锁定屏幕最高刷新率
  alwaysHigh,

  /// 跟随系统默认策略
  system,
}

extension RefreshRateModeExt on RefreshRateMode {
  String get label {
    switch (this) {
      case RefreshRateMode.adaptive:
        return '智能可变 (推荐)';
      case RefreshRateMode.alwaysHigh:
        return '始终高刷';
      case RefreshRateMode.system:
        return '跟随系统';
    }
  }

  String get description {
    switch (this) {
      case RefreshRateMode.adaptive:
        return '滑动/翻页瞬间 120Hz+ 高刷，阅读静止约 1 秒后自动降档省电';
      case RefreshRateMode.alwaysHigh:
        return '全程锁定设备最高支持刷新率（120Hz/144Hz）';
      case RefreshRateMode.system:
        return '完全交由操作系统自动调度刷新率';
    }
  }
}

/// 跨平台可变刷新率调度服务
/// - Android: 通过 MainActivity 原生通道切换同分辨率最高/低档 Display.Mode + preferredRefreshRate
/// - iOS: 解锁 CADisableMinimumFrameRateOnPhone + CADisplayLink preferredFrameRateRange (ProMotion)
/// - Windows: 自动同步原生 DWM 高刷，静止零帧重绘
class DisplayRateService extends ChangeNotifier {
  DisplayRateService._();
  static final DisplayRateService instance = DisplayRateService._();

  static const _channel = MethodChannel('com.katomegumii.qingread/display_rate');
  static const _kPrefKey = 'display_refresh_rate_mode_v1';

  RefreshRateMode _mode = RefreshRateMode.adaptive;
  RefreshRateMode get mode => _mode;

  bool _inReadingScene = false;
  bool get inReadingScene => _inReadingScene;

  String _currentTier = 'system'; // high | low | system
  String get currentTier => _currentTier;

  double maxHz = 60;
  double lowHz = 60;
  List<double> supportedRates = const [];
  bool nativeSupported = false;

  Timer? _idleTimer;

  Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final idx = prefs.getInt(_kPrefKey);
      if (idx != null && idx >= 0 && idx < RefreshRateMode.values.length) {
        _mode = RefreshRateMode.values[idx];
      }
    } catch (_) {}

    await refreshCapabilities();
    await _applyCurrentModeInitial();
  }

  Future<void> refreshCapabilities() async {
    if (kIsWeb || Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      nativeSupported = false;
      return;
    }
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('getCapabilities');
      if (res != null) {
        nativeSupported = res['supported'] == true;
        maxHz = (res['maxHz'] as num?)?.toDouble() ?? 60;
        lowHz = (res['lowHz'] as num?)?.toDouble() ?? 60;
        final rawRates = res['rates'];
        if (rawRates is List) {
          supportedRates = rawRates
              .whereType<num>()
              .map((e) => e.toDouble())
              .toList()
            ..sort();
        }
        notifyListeners();
      }
    } catch (_) {
      nativeSupported = false;
    }
  }

  Future<void> setMode(RefreshRateMode newMode) async {
    if (_mode == newMode) return;
    _mode = newMode;
    notifyListeners();
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kPrefKey, newMode.index);
    } catch (_) {}
    await _applyCurrentModeInitial();
  }

  Future<void> _applyCurrentModeInitial() async {
    _idleTimer?.cancel();
    switch (_mode) {
      case RefreshRateMode.alwaysHigh:
        await _sendTier('high');
        break;
      case RefreshRateMode.system:
        await _sendTier('system');
        break;
      case RefreshRateMode.adaptive:
        await _sendTier(_inReadingScene ? 'low' : 'high');
        if (!_inReadingScene) {
          _scheduleIdleRelax(const Duration(milliseconds: 1400));
        }
        break;
    }
  }

  /// 进入 / 离开阅读器时通知调度器
  void setReadingScene(bool reading) {
    if (_inReadingScene == reading) return;
    _inReadingScene = reading;
    if (_mode != RefreshRateMode.adaptive) return;
    if (reading) {
      // 进入阅读先短暂高刷保证过渡动画丝滑，随后自动降档
      _sendTier('high');
      _scheduleIdleRelax(const Duration(milliseconds: 900));
    } else {
      _sendTier('high');
      _scheduleIdleRelax(const Duration(milliseconds: 1400));
    }
  }

  /// 任何触摸、滑动、滚轮、翻页动画开始时瞬间拉满高刷（120Hz+）
  void notifyUserInteraction({Duration? holdDuration}) {
    if (_mode == RefreshRateMode.system) return;
    if (_mode == RefreshRateMode.alwaysHigh) {
      if (_currentTier != 'high') _sendTier('high');
      return;
    }
    // adaptive mode
    if (_currentTier != 'high') {
      _sendTier('high');
    }
    final wait = holdDuration ??
        (_inReadingScene
            ? const Duration(milliseconds: 900)
            : const Duration(milliseconds: 1300));
    _scheduleIdleRelax(wait);
  }

  void _scheduleIdleRelax(Duration delay) {
    _idleTimer?.cancel();
    _idleTimer = Timer(delay, () {
      if (_mode == RefreshRateMode.adaptive) {
        _sendTier('low');
      }
    });
  }

  Future<void> _sendTier(String tier) async {
    if (_currentTier == tier) return;
    _currentTier = tier;
    notifyListeners();
    if (kIsWeb || Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      return;
    }
    try {
      await _channel.invokeMethod('setRefreshMode', {'mode': tier});
    } catch (_) {}
  }

  String get capabilitySummary {
    if (Platform.isWindows) {
      return 'Windows 桌面端自动同步显示器原生高刷，阅读静止零帧重绘';
    }
    if (!nativeSupported || supportedRates.isEmpty) {
      return '当前设备刷新率：${maxHz.round()}Hz（由系统管理）';
    }
    final ratesText = supportedRates.map((e) => '${e.round()}Hz').join(' / ');
    final activeText = _currentTier == 'high'
        ? '当前高刷 ${maxHz.round()}Hz'
        : (_currentTier == 'low'
            ? '当前阅读节能 ${lowHz.round()}Hz'
            : '跟随系统');
    return '屏幕支持：$ratesText · $activeText';
  }
}
