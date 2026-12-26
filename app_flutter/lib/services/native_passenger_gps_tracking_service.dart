import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class NativePassengerGpsTrackingService {
  NativePassengerGpsTrackingService({
    MethodChannel? methodChannel,
    bool? isAndroid,
  }) : _methodChannel =
           methodChannel ??
           const MethodChannel('com.flowai.app/driver_location'),
       _isAndroid =
           isAndroid ??
           (!kIsWeb && defaultTargetPlatform == TargetPlatform.android);

  static final NativePassengerGpsTrackingService instance =
      NativePassengerGpsTrackingService();

  final MethodChannel _methodChannel;
  final bool _isAndroid;
  String? _serviceId;
  String? _apiBaseUrl;
  String? _accessToken;

  bool get isTracking => _serviceId != null;

  Future<void> start({
    required String serviceId,
    required String apiBaseUrl,
    required String accessToken,
  }) async {
    if (!_isAndroid) return;
    if (serviceId.trim().isEmpty) {
      throw ArgumentError.value(
        serviceId,
        'serviceId',
        'Não pode estar vazio.',
      );
    }
    if (accessToken.trim().isEmpty) {
      throw ArgumentError.value(
        accessToken,
        'accessToken',
        'Não pode estar vazio.',
      );
    }
    final apiUri = Uri.tryParse(apiBaseUrl);
    if (apiUri == null || apiUri.scheme != 'https' || apiUri.host.isEmpty) {
      throw ArgumentError.value(
        apiBaseUrl,
        'apiBaseUrl',
        'Deve ser uma URL HTTPS válida.',
      );
    }

    final normalizedApiBaseUrl = apiBaseUrl.trim().replaceFirst(
      RegExp(r'/+$'),
      '',
    );
    if (_serviceId == serviceId &&
        _apiBaseUrl == normalizedApiBaseUrl &&
        _accessToken == accessToken) {
      return;
    }

    await _methodChannel
        .invokeMethod<void>(_serviceId == null ? 'start' : 'updateMode', {
          'activeTrip': true,
          'intervalSeconds': 5,
          'apiBaseUrl': normalizedApiBaseUrl,
          'accessToken': accessToken,
          'role': 'CLIENT',
          'serviceId': serviceId,
        });
    _serviceId = serviceId;
    _apiBaseUrl = normalizedApiBaseUrl;
    _accessToken = accessToken;
  }

  Future<void> stop() async {
    if (!_isAndroid) return;
    await _methodChannel.invokeMethod<void>('stop');
    _serviceId = null;
    _apiBaseUrl = null;
    _accessToken = null;
  }
}

bool shouldTrackPassengerRideGps({
  required bool hasAssignedDriver,
  required String status,
}) =>
    hasAssignedDriver &&
    const {
      'ACCEPTED',
      'MISSED_PICKUP',
      'ARRIVED',
      'IN_PROGRESS',
    }.contains(status);
