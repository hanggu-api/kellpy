import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:web_socket_channel/web_socket_channel.dart';
import '../constants/api_config.dart';
import '../utils/app_logger.dart';
import '../utils/perf_monitor.dart';

class WsService {
  static const String _tag = 'WsService';
  static const Duration _reconnectDelay = Duration(seconds: 3);
  static const Duration _maxReconnectDelay = Duration(minutes: 1);

  final String? Function()? _tokenProvider;
  final String? _serviceId;
  final String? _scopeType;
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
  Map<String, dynamic>? _latestLocation;
  Map<String, dynamic>? _pendingLocation;

  WsService({
    String? Function()? tokenProvider,
    String? serviceId,
    String? scopeType,
    bool dispatchChannel = false,
    Uri? baseUri,
  }) : _tokenProvider = tokenProvider,
       _serviceId = serviceId,
       _scopeType = scopeType,
       _dispatchChannel = dispatchChannel,
       _baseUri = baseUri ?? Uri.parse(ApiConfig.wsUrl);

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
          if (_scopeType != null) 'scopeType': _scopeType,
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
            if (event is Map<String, dynamic>) {
              _logLocationEvent(event);
              _eventController.add(event);
            }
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
      _flushPendingLocation();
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
    _pendingLocation = _latestLocation;
    if (channel.closeCode == 1008) {
      final reason = channel.closeReason?.toLowerCase() ?? '';
      final sessionRejected =
          reason.contains('token') ||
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

  void _logLocationEvent(Map<String, dynamic> event) {
    final eventType = event['type'] ?? event['event'];
    final payload = event['payload'] ?? event['data'];
    if (eventType == 'location:update' && payload is Map) {
      PerfMonitor.countEvent('gps.websocket.location_update_received');
      AppLogger.debug(
        _tag,
        'GPS recebido via WebSocket role=${payload['role']} '
        'capturedAt=${payload['capturedAt']} '
        'receivedAt=${payload['receivedAt']} '
        'sequence=${payload['sequence']}',
      );
    } else if (eventType == 'location:snapshot' && payload is Map) {
      final locations = payload['locations'];
      final summary = locations is List
          ? locations
                .whereType<Map>()
                .map(
                  (location) => '${location['role']}@${location['capturedAt']}',
                )
                .join(',')
          : 'vazio';
      AppLogger.debug(_tag, 'Snapshot GPS recebido: $summary');
    } else if (eventType == 'location:ack' && payload is Map) {
      PerfMonitor.countEvent('gps.websocket.location_ack_received');
      AppLogger.debug(
        _tag,
        'Confirmação GPS recebida accepted=${payload['accepted']} '
        'duplicate=${payload['duplicate']} '
        'recommendedIntervalSeconds=${payload['recommendedIntervalSeconds']} '
        'historyPersisted=${payload['historyPersisted']} '
        'locationStatePersisted=${payload['locationStatePersisted']} '
        'sideEffectsQueued=${payload['sideEffectsQueued']}',
      );
    }
  }

  void dispose() {
    AppLogger.info(_tag, 'Dispose do WsService');
    _disposed = true;
    _reconnectTimer?.cancel();
    _stableTimer?.cancel();
    _heartbeatTimer?.cancel();
    _subscription?.cancel();
    _channel?.sink.close();
    _latestLocation = null;
    _pendingLocation = null;
    _eventController.close();
  }

  bool sendLocation(Map<String, dynamic> location) {
    if (_disposed || _serviceId == null || _dispatchChannel) {
      AppLogger.warn(
        _tag,
        'Posição GPS não enviada: socket sem corrida/pedido ativo',
      );
      return false;
    }

    final sample = Map<String, dynamic>.from(location);
    _latestLocation = sample;
    _pendingLocation = sample;
    if (_connected) {
      _flushPendingLocation();
    } else {
      AppLogger.debug(_tag, 'Posição GPS mais recente aguardando WebSocket');
    }
    return true;
  }

  Future<void> sendLocationAndWait(
    Map<String, dynamic> location, {
    Duration timeout = const Duration(seconds: 10),
  }) async {
    final sequence = location['sequence'];
    final streamId = location['streamId'];
    if (sequence is! num || streamId is! String) {
      throw ArgumentError(
        'A localização precisa de fluxo e sequência para confirmação.',
      );
    }

    final acknowledgement = _eventController.stream
        .firstWhere((event) {
          final eventType = event['event'] ?? event['type'];
          final payload = event['data'] ?? event['payload'];
          return eventType == 'location:ack' &&
              payload is Map &&
              payload['streamId'] == streamId &&
              payload['sequence'] == sequence &&
              payload['capturedAt'] is String;
        })
        .timeout(timeout);
    if (!sendLocation(location)) {
      throw StateError('WebSocket da corrida indisponível para enviar GPS.');
    }

    final event = await acknowledgement;
    final payload = event['data'] ?? event['payload'];
    if (payload is! Map ||
        payload['accepted'] != true ||
        payload['locationStatePersisted'] != true) {
      throw StateError(
        'O servidor não confirmou a gravação da última localização GPS.',
      );
    }
  }

  void _flushPendingLocation() {
    final channel = _channel;
    final sample = _pendingLocation;
    if (!_connected || _disposed || channel == null || sample == null) return;

    final rawCapturedAt = sample['capturedAt'];
    final capturedAt = rawCapturedAt is String
        ? DateTime.tryParse(rawCapturedAt)
        : null;
    final age = capturedAt == null
        ? null
        : DateTime.now().toUtc().difference(capturedAt.toUtc());
    if (age == null ||
        age > const Duration(seconds: 30) ||
        age < const Duration(seconds: -120)) {
      _pendingLocation = null;
      AppLogger.warn(
        _tag,
        'Posição GPS pendente descartada: amostra inválida ou expirada',
      );
      return;
    }

    _pendingLocation = null;
    try {
      channel.sink.add(
        jsonEncode({'event': 'location:update', 'data': sample}),
      );
      PerfMonitor.countEvent('gps.websocket.location_update_sent');
      AppLogger.debug(
        _tag,
        'Posição GPS enviada via WebSocket '
        'capturedAt=${sample['capturedAt']} sequence=${sample['sequence']}',
      );
    } catch (error) {
      _pendingLocation = sample;
      AppLogger.warn(
        _tag,
        'Falha ao enviar posição GPS pelo WebSocket (${error.runtimeType})',
      );
      _connectionClosed(channel);
    }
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
