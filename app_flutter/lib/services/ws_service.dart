import 'dart:async';
import 'dart:convert';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../constants/api_config.dart';
import '../utils/app_logger.dart';

class WsService {
  static const String _tag = 'WsService';
  static const Duration _reconnectDelay = Duration(seconds: 3);
  static const int _maxReconnectAttempts = 10;

  final String? Function()? _tokenProvider;
  final String? _serviceId;
  WebSocketChannel? _channel;
  final StreamController<Map<String, dynamic>> _eventController =
      StreamController.broadcast();
  StreamSubscription? _subscription;
  Timer? _reconnectTimer;
  Timer? _stableTimer;
  bool _connected = false;
  bool _connecting = false;
  bool _disposed = false;
  int _reconnectAttempts = 0;

  WsService({this._tokenProvider, this._serviceId});

  bool get connected => _connected;
  Stream<Map<String, dynamic>> get events => _eventController.stream;

  void connect() {
    if (_disposed) {
      AppLogger.warn(_tag, 'connect() chamado após dispose - ignorando');
      return;
    }
    if (_connected || _connecting) return;

    final token = _tokenProvider?.call();
    if (token == null) {
      AppLogger.warn(_tag, 'Sem token disponível - não é possível conectar');
      return;
    }

    final uri = Uri.parse(ApiConfig.wsUrl).replace(
      queryParameters: {
        'token': token,
        if (_serviceId != null) 'serviceId': _serviceId,
      },
    );
    AppLogger.info(
      _tag,
      'Conectando a $uri (tentativa ${_reconnectAttempts + 1})',
    );

    _connecting = true;
    try {
      _channel = WebSocketChannel.connect(uri);
      _connected = true;
      _connecting = false;
      _subscription?.cancel();
      AppLogger.info(_tag, '✓ WebSocket conectado');
      _stableTimer?.cancel();
      _stableTimer = Timer(const Duration(seconds: 10), resetReconnectAttempts);

      _subscription = _channel!.stream.listen(
        (data) {
          AppLogger.debug(_tag, '← Mensagem recebida: $data');
          try {
            final event = jsonDecode(data.toString());
            if (event is Map<String, dynamic>) {
              final type = event['type'] ?? event['event'] ?? 'unknown';
              AppLogger.debug(_tag, '← Evento parseado: $type');
              _eventController.add(event);
            } else {
              AppLogger.warn(
                _tag,
                '← Evento não é um Map: ${event.runtimeType}',
              );
            }
          } catch (e, stack) {
            AppLogger.error(
              _tag,
              'Erro ao parsear mensagem WS',
              error: e,
              stack: stack,
            );
          }
        },
        onError: (e, stack) {
          _connected = false;
          _connecting = false;
          AppLogger.error(_tag, 'Erro no stream WS', error: e, stack: stack);
          _scheduleReconnect();
        },
        onDone: () {
          _connected = false;
          _connecting = false;
          AppLogger.warn(_tag, 'WebSocket desconectado (onDone)');
          _scheduleReconnect();
        },
      );
    } catch (e, stack) {
      _connected = false;
      _connecting = false;
      AppLogger.error(_tag, 'Falha na conexão WS', error: e, stack: stack);
      _scheduleReconnect();
    }
  }

  /// Reconexão automática com backoff simples e limite de tentativas.
  void _scheduleReconnect() {
    if (_disposed) return;
    if (_reconnectAttempts >= _maxReconnectAttempts) {
      AppLogger.error(
        _tag,
        'Limite de $_maxReconnectAttempts tentativas de reconexão atingido - desistindo',
      );
      return;
    }
    _reconnectAttempts++;
    final delay = _reconnectDelay * (_reconnectAttempts > 3 ? 2 : 1);
    AppLogger.info(
      _tag,
      'Reconectando em ${delay.inSeconds}s (tentativa $_reconnectAttempts/$_maxReconnectAttempts)',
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
    _subscription?.cancel();
    _channel?.sink.close();
    _eventController.close();
  }

  void send(String type, Map<String, dynamic> data) {
    if (_channel != null && _connected) {
      final payload = jsonEncode({'type': type, ...data});
      AppLogger.debug(_tag, '→ Enviando: $payload');
      _channel!.sink.add(payload);
    } else {
      AppLogger.warn(
        _tag,
        'Não é possível enviar "$type" - WebSocket não conectado',
      );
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
