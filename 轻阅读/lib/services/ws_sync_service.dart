import 'dart:async';
import 'dart:convert';
import 'dart:io';

class WsSyncService {
  WebSocket? _socket;
  Timer? _reconnectTimer;

  String _baseUrl = '';
  String _accessToken = '';
  bool _disposed = false;
  bool _paused = false;
  bool _connected = false;
  int _retryAttempt = 0;

  String _lastBookMd5 = '';
  String _lastSourceMd5 = '';

  final void Function(bool connected)? onConnectionChanged;
  final VoidCallback? onBookshelfChanged;
  final VoidCallback? onSourcesChanged;
  final void Function(String? bookUrl)? onReadProgressChanged;
  final VoidCallback? onForceLogout;

  WsSyncService({
    this.onConnectionChanged,
    this.onBookshelfChanged,
    this.onSourcesChanged,
    this.onReadProgressChanged,
    this.onForceLogout,
  });

  bool get isConnected => _connected;

  void connect({required String baseUrl, required String accessToken}) {
    if (baseUrl.isEmpty || accessToken.isEmpty) {
      disconnect();
      return;
    }
    if (_baseUrl == baseUrl &&
        _accessToken == accessToken &&
        _socket != null &&
        _connected) {
      return;
    }
    _disposed = false;
    _paused = false;
    _baseUrl = baseUrl;
    _accessToken = accessToken;
    _retryAttempt = 0;
    _openSocket();
  }

  /// Pause WebSocket while app is in background to save mobile battery & radio wakeups.
  void pause() {
    if (_paused) return;
    _paused = true;
    _reconnectTimer?.cancel();
    try {
      _socket?.close();
    } catch (_) {}
    _socket = null;
    _setConnected(false);
  }

  /// Resume WebSocket when app returns to foreground.
  void resume() {
    if (!_paused) return;
    _paused = false;
    if (!_disposed && _baseUrl.isNotEmpty && _accessToken.isNotEmpty) {
      _retryAttempt = 0;
      _openSocket();
    }
  }

  void disconnect() {
    _disposed = true;
    _paused = false;
    _reconnectTimer?.cancel();
    try {
      _socket?.close();
    } catch (_) {}
    _socket = null;
    _setConnected(false);
  }

  void _setConnected(bool val) {
    if (_connected == val) return;
    _connected = val;
    onConnectionChanged?.call(val);
  }

  String _buildWsUrl() {
    var url = _baseUrl.trim();
    if (url.startsWith('https://')) {
      url = 'wss://${url.substring('https://'.length)}';
    } else if (url.startsWith('http://')) {
      url = 'ws://${url.substring('http://'.length)}';
    } else {
      url = 'ws://$url';
    }
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return '$url/api/5/ws?id=${Uri.encodeQueryComponent(_accessToken)}';
  }

  Future<void> _openSocket() async {
    if (_disposed || _paused || _baseUrl.isEmpty || _accessToken.isEmpty) return;
    _reconnectTimer?.cancel();
    try {
      await _socket?.close();
    } catch (_) {}
    _socket = null;

    try {
      final wsUrl = _buildWsUrl();
      final socket = await WebSocket.connect(wsUrl)
          .timeout(const Duration(seconds: 12));
      if (_disposed || _paused) {
        await socket.close();
        return;
      }
      _socket = socket;
      _retryAttempt = 0;
      _setConnected(true);

      // Keepalive ping every 60s to reduce mobile radio wakeups.
      socket.pingInterval = const Duration(seconds: 60);

      socket.listen(
        _handleMessage,
        onError: (_) => _scheduleReconnect(),
        onDone: () => _scheduleReconnect(),
        cancelOnError: true,
      );
    } catch (_) {
      _setConnected(false);
      _scheduleReconnect();
    }
  }

  void _handleMessage(dynamic raw) {
    if (raw is! String || raw.trim().isEmpty) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return;
      final msg = (decoded['msg'] ?? '').toString().toLowerCase();
      final md5 = (decoded['md5'] ?? '').toString();
      final bookUrl = decoded['bookurl']?.toString();

      switch (msg) {
        case 'logout':
          disconnect();
          onForceLogout?.call();
        case 'bookmd5':
          if (_lastBookMd5.isNotEmpty && md5.isNotEmpty && md5 != _lastBookMd5) {
            onBookshelfChanged?.call();
          }
          if (md5.isNotEmpty) _lastBookMd5 = md5;
        case 'sourcemd5':
          if (_lastSourceMd5.isNotEmpty &&
              md5.isNotEmpty &&
              md5 != _lastSourceMd5) {
            onSourcesChanged?.call();
          }
          if (md5.isNotEmpty) _lastSourceMd5 = md5;
        case 'book':
          onBookshelfChanged?.call();
        case 'source':
          if (md5 != '0' && md5 != '1') {
            onSourcesChanged?.call();
          }
        case 'read':
          onReadProgressChanged?.call(bookUrl);
          onBookshelfChanged?.call();
      }
    } catch (_) {}
  }

  void _scheduleReconnect() {
    _setConnected(false);
    if (_disposed || _paused) return;
    _retryAttempt++;
    // Exponential backoff (5s, 10s, 20s, 40s, 80s, capped at 120s) to avoid
    // draining mobile battery when off-LAN or server is unreachable.
    final shift = (_retryAttempt - 1).clamp(0, 5);
    final delaySec = (5 * (1 << shift)).clamp(5, 120);
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: delaySec), _openSocket);
  }
}

typedef VoidCallback = void Function();
