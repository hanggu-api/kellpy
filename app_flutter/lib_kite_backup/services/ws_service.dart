import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:web_socket_channel/web_socket_channel.dart';
import '../constants/api_config.dart';
import '../utils/app_logger.dart';

class WsService {
  static const String _tag = 'WsService';
  static const Duration _reconnectDelay = Duration(seconds: 3);
  static const Duration _maxReconnectDelay = Duration(minutes: 1);

  final String? Function()? _tokenProvider;
  final String? _serviceId;
  final bool _dispatchChannel;
  final Uri _baseUri;
  WebSocketChannel? _channel;
  final StreamController<Map<String, dynamic>> _eventController =
      StreamController.broadcast();
  StreamSubscription? _subscription;
  Timer? _reconnectTimer;
  Timer? _stableTimer;
  Timer? _heartbeatTimer;
  bool _connected = false;
  bool _connecting = false;
  bool _disposed = false;
  int _reconnectAttempts = 0;

  WsService({
    this._tokenProvider,
    this._serviceId,
    this._dispatchChannel = false,
    Uri? baseUri,
  }) : _baseUri = baseUri ?? Uri.parse(ApiConfig.wsUrl);

  bool get connected => _connected;
  Stream<Map<String, dynamic>> get events => _eventController.stream;

  void connect() async {
    if (_disposed) {
      AppLogger.warn(_tag, 'connect() chamado após dispose - ignorando');
      return;
    }
    if (_connected || _connecting) return;

    final token = _tokenProvider?.call();
    if (token == null || token.isEmpty) {
      AppLogger.warn(_tag, 'Sem token disponível - não é possível conectar');
      return;
    }

    _connecting = true;
    try {
      final basePath = _baseUri.path.replaceFirst(RegExp(r'/+$'), '');
      final uri = _baseUri.replace(
        path: _dispatchChannel ? '$basePath/dispatch' : _baseUri.path,
        queryParameters: {
          'token': token,
          if (_serviceId != null) 'serviceId': _serviceId,
          if (_dispatchChannel) 'channel': 'dispatch',
        },
      );
      final channel = WebSocketChannel.connect(uri);
      _channel = channel;
      _subscription = channel.stream.listen(
        (raw) {
          if (_disposed) return;
          try {
            final event = jsonDecode(raw as String);
            if (event is Map<String, dynamic>) _eventController.add(event);
          } catch (_) {
            AppLogger.warn(_tag, 'Evento inválido recebido');
          }
        },
        onError: (_) => _connectionClosed(channel),
        onDone: () => _connectionClosed(channel),
      );
      await channel.ready;
      if (_disposed || _channel != channel || !_connecting) return;
      _connected = true;
      _connecting = false;
      AppLogger.info(_tag, 'Canal de corridas conectado');
      _heartbeatTimer?.cancel();
      _heartbeatTimer = Timer.periodic(const Duration(seconds: 20), (_) {
        send('ping', {'timestamp': DateTime.now().millisecondsSinceEpoch});
      });
      _stableTimer?.cancel();
      _stableTimer = Timer(const Duration(seconds: 10), resetReconnectAttempts);
    } catch (e) {
      _connected = false;
      _connecting = false;
      AppLogger.warn(
        _tag,
        'Falha temporária na conexão WS (${e.runtimeType}); nova tentativa agendada',
      );
      _scheduleReconnect();
    }
  }

  void _connectionClosed(WebSocketChannel channel) {
    if (_disposed || _channel != channel) return;
    _channel = null;
    _connected = false;
    _connecting = false;
    _heartbeatTimer?.cancel();
    if (channel.closeCode == 1008) {
      final reason = channel.closeReason?.toLowerCase() ?? '';
      final sessionRejected = reason.contains('token') ||
          reason.contains('sessão') ||
          reason.contains('sessao') ||
          reason.contains('session');
      if (sessionRejected) {
        _eventController.add({
          'event': 'session:invalid',
          'data': <String, dynamic>{},
        });
      } else if (reason.isNotEmpty) {
        AppLogger.warn(_tag, 'WebSocket rejeitado por política: $reason');
      }
      return;
    }
    _scheduleReconnect();
  }

  /// Reconexão automática com backoff exponencial limitado, sem desistência permanente.
  void _scheduleReconnect() {
    _stableTimer?.cancel();
    if (_disposed || (_reconnectTimer?.isActive ?? false)) return;
    _reconnectAttempts++;
    final backoffSeconds = math.min(
      _reconnectDelay.inSeconds * (1 << math.min(_reconnectAttempts - 1, 5)),
      _maxReconnectDelay.inSeconds,
    );
    final delay = Duration(seconds: backoffSeconds);
    AppLogger.info(
      _tag,
      'Reconectando em ${delay.inSeconds}s (tentativa $_reconnectAttempts)',
    );
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, connect);
  }

  /// Reseta o contador de tentativas (chamar após conexão bem-sucedida
  /// confirmada, ex: ao receber o primeiro evento).
  void resetReconnectAttempts() => _reconnectAttempts = 0;

  void dispose() {
    AppLogger.info(_tag, 'Dispose do WsService');
    _disposed = true;
    _reconnectTimer?.cancel();
    _stableTimer?.cancel();
    _heartbeatTimer?.cancel();
    _subscription?.cancel();
    _channel?.sink.close();
    _eventController.close();
  }

  void send(String type, Map<String, dynamic> data) {
    if (_connected && !_disposed) {
      _channel?.sink.add(jsonEncode({'event': type, 'data': data}));
    }
  }

  void listen(String event, void Function(Map<String, dynamic> data) handler) {
    AppLogger.debug(_tag, 'Registrando listener para evento: $event');
    _eventController.stream.listen((data) {
      final eventType = data['type'] ?? data['event'];
      if (eventType == event) {
        AppLogger.debug(_tag, '→ Disparando handler para "$event"');
        handler(data['payload'] ?? data['data'] ?? data);
      }
    });
  }
}
