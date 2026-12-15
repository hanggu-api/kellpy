import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

enum DriverGuidedNavigationStage { pickup, destination }

class DriverGuidedNavigationMapView extends StatelessWidget {
  const DriverGuidedNavigationMapView({super.key});

  static const viewType = 'com.flowai.app/driver_guided_navigation';

  @override
  Widget build(BuildContext context) {
    return switch (defaultTargetPlatform) {
      TargetPlatform.android => AndroidView(
        viewType: viewType,
        creationParams: const <String, Object>{},
        creationParamsCodec: const StandardMessageCodec(),
      ),
      TargetPlatform.iOS => UiKitView(
        viewType: viewType,
        creationParams: const <String, Object>{},
        creationParamsCodec: const StandardMessageCodec(),
      ),
      _ => const SizedBox.shrink(),
    };
  }
}

class DriverGuidedNavigationService {
  static const methodChannelName = 'com.flowai.app/guided_navigation';
  static const eventChannelName = 'com.flowai.app/guided_navigation/events';

  DriverGuidedNavigationService({
    MethodChannel? methodChannel,
    EventChannel? eventChannel,
  }) : _methodChannel = methodChannel ?? const MethodChannel(methodChannelName),
       _eventChannel = eventChannel ?? const EventChannel(eventChannelName);

  final MethodChannel _methodChannel;
  final EventChannel _eventChannel;

  Stream<Map<String, dynamic>> get events =>
      _eventChannel.receiveBroadcastStream().map((event) {
        if (event is! Map || event.keys.any((key) => key is! String)) {
          throw const FormatException(
            'Evento de navegação guiada em formato inválido.',
          );
        }
        return event.map((key, value) => MapEntry(key as String, value));
      });

  Future<void> start({
    required String tripId,
    required DriverGuidedNavigationStage stage,
    required double originLatitude,
    required double originLongitude,
    required double destinationLatitude,
    required double destinationLongitude,
    required String accessToken,
  }) async {
    if (tripId.trim().isEmpty) {
      throw ArgumentError.value(tripId, 'tripId', 'Não pode estar vazio.');
    }
    if (!accessToken.startsWith('pk.')) {
      throw ArgumentError.value(
        accessToken,
        'accessToken',
        'É necessário um token público Mapbox.',
      );
    }
    _validateCoordinate(originLatitude, originLongitude, 'origem');
    _validateCoordinate(destinationLatitude, destinationLongitude, 'destino');

    final started = await _methodChannel.invokeMethod<bool>('start', {
      'tripId': tripId,
      'stage': stage.name,
      'originLatitude': originLatitude,
      'originLongitude': originLongitude,
      'destinationLatitude': destinationLatitude,
      'destinationLongitude': destinationLongitude,
      'accessToken': accessToken,
    });
    if (started != true) {
      throw PlatformException(
        code: 'navigation_not_started',
        message: 'A navegação guiada não foi iniciada.',
      );
    }
  }

  Future<void> startSimulation({required double speedKmh}) async {
    if (!speedKmh.isFinite || speedKmh <= 0 || speedKmh > 300) {
      throw ArgumentError.value(
        speedKmh,
        'speedKmh',
        'A velocidade da simulação deve estar entre 0 e 300 km/h.',
      );
    }

    final started = await _methodChannel.invokeMethod<bool>('startSimulation', {
      'speedKmh': speedKmh,
    });
    if (started != true) {
      throw PlatformException(
        code: 'simulation_not_started',
        message: 'A simulação da rota Mapbox não foi iniciada.',
      );
    }
  }

  Future<void> stopSimulation() =>
      _methodChannel.invokeMethod<void>('stopSimulation');

  Future<void> stop() => _methodChannel.invokeMethod<void>('stop');

  void _validateCoordinate(double latitude, double longitude, String label) {
    if (!latitude.isFinite ||
        latitude < -90 ||
        latitude > 90 ||
        !longitude.isFinite ||
        longitude < -180 ||
        longitude > 180) {
      throw ArgumentError(
        'Coordenadas de $label inválidas: ($latitude, $longitude).',
      );
    }
  }
}
