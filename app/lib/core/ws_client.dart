import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'package:gorev_akis/core/api_client.dart';

typedef WsChannelFactory = WebSocketChannel Function(Uri uri);

class ProjectRealtimeClient {
  ProjectRealtimeClient({
    required this.api,
    this.channelFactory,
    this.pingInterval = const Duration(seconds: 30),
    this.initialBackoff = const Duration(seconds: 1),
  });

  final ApiClient api;
  final WsChannelFactory? channelFactory;
  final Duration pingInterval;
  final Duration initialBackoff;

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  Timer? _pingTimer;
  Timer? _reconnectTimer;

  String? _projectId;
  void Function(Map<String, dynamic> event)? _onEvent;
  VoidCallback? _onReconnected;

  bool _disposed = true;
  bool _hasConnectedOnce = false;
  bool _needsReconnectedNotify = false;
  int _attempt = 0;

  Uri _wsUri(String projectId, String ticket) {
    if (kIsWeb && api.baseUrl.startsWith('/')) {
      final loc = Uri.base;
      final scheme = loc.scheme == 'https' ? 'wss' : 'ws';
      return Uri(
        scheme: scheme,
        host: loc.host,
        port: loc.port,
        path: '${api.baseUrl}/ws/projects/$projectId',
        queryParameters: {'ticket': ticket},
      );
    }
    final parsed = Uri.parse(api.baseUrl);
    final scheme = parsed.scheme == 'https' ? 'wss' : 'ws';
    return parsed.replace(
      scheme: scheme,
      path: '${parsed.path}/ws/projects/$projectId',
      queryParameters: {'ticket': ticket},
    );
  }

  Future<void> connect(
    String projectId,
    void Function(Map<String, dynamic> event) onEvent, {
    VoidCallback? onReconnected,
  }) async {
    await disconnect();
    _disposed = false;
    _projectId = projectId;
    _onEvent = onEvent;
    _onReconnected = onReconnected;
    _hasConnectedOnce = false;
    _needsReconnectedNotify = false;
    _attempt = 0;
    await _openConnection();
  }

  Future<void> _openConnection() async {
    if (_disposed || _projectId == null || _onEvent == null) return;
    if (api.token == null || api.token!.isEmpty) return;

    final projectId = _projectId!;
    try {
      final ticket = await api.createWsTicket();
      if (_disposed || _projectId != projectId) return;

      final uri = _wsUri(projectId, ticket);
      final factory = channelFactory ?? WebSocketChannel.connect;
      _channel = factory(uri);
      _attempt = 0;

      _pingTimer?.cancel();
      _pingTimer = Timer.periodic(pingInterval, (_) {
        try {
          _channel?.sink.add('ping');
        } catch (_) {}
      });

      _sub = _channel!.stream.listen(
        (raw) {
          if (raw is String) {
            if (raw == 'pong') return;
            try {
              final decoded = jsonDecode(raw);
              if (decoded is Map<String, dynamic>) {
                if (decoded['type'] == 'connected') {
                  if (_hasConnectedOnce && _needsReconnectedNotify) {
                    _needsReconnectedNotify = false;
                    _onReconnected?.call();
                  }
                  _hasConnectedOnce = true;
                }
                _onEvent?.call(decoded);
              }
            } catch (_) {}
          }
        },
        onError: (_) {
          _handleConnectionLoss();
        },
        onDone: () {
          final code = _channel?.closeCode;
          if (code == 4001 || code == 4003 || code == 4004) {
            _disposed = true;
            _cleanupConnectionOnly();
            return;
          }
          _handleConnectionLoss();
        },
        cancelOnError: false,
      );
    } on ApiException catch (e) {
      if (e.statusCode == 401 || e.statusCode == 403 || e.statusCode == 404) {
        _disposed = true;
        return;
      }
      _handleConnectionLoss();
    } catch (_) {
      _handleConnectionLoss();
    }
  }

  void _handleConnectionLoss() {
    if (_disposed) return;
    if (_hasConnectedOnce) {
      _needsReconnectedNotify = true;
    }
    _cleanupConnectionOnly();
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_disposed || _reconnectTimer?.isActive == true) return;
    if (api.token == null || api.token!.isEmpty) return;

    final factor = math.min(1 << _attempt, 30);
    final delayMs = math.min(initialBackoff.inMilliseconds * factor, 30000);
    _attempt = math.min(_attempt + 1, 6);

    _reconnectTimer = Timer(Duration(milliseconds: delayMs), () {
      _reconnectTimer = null;
      if (!_disposed) {
        _openConnection();
      }
    });
  }

  void _cleanupConnectionOnly() {
    _pingTimer?.cancel();
    _pingTimer = null;
    final sub = _sub;
    _sub = null;
    sub?.cancel();
    final ch = _channel;
    _channel = null;
    ch?.sink.close();
  }

  Future<void> disconnect() async {
    _disposed = true;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    await _sub?.cancel();
    _sub = null;
    await _channel?.sink.close();
    _channel = null;
    _projectId = null;
    _onEvent = null;
    _onReconnected = null;
  }
}
