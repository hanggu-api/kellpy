import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart'
    show
        ChangeNotifier,
        ErrorDescription,
        FlutterError,
        FlutterErrorDetails,
        kIsWeb;
import 'package:flutter/services.dart' show PlatformException;
import 'package:proximity_sensor/proximity_sensor.dart';
import 'package:sensors_plus/sensors_plus.dart';

class DriverInteractionGuard extends ChangeNotifier {
  DriverInteractionGuard({
    this.motionEvents,
    this.proximityEvents,
    this.proximityAvailable,
    this.motionLockDuration = const Duration(milliseconds: 1100),
    this.proximityLockDuration = const Duration(seconds: 4),
  });

  final Stream<AccelerometerEvent>? motionEvents;
  final Stream<int>? proximityEvents;
  final Future<bool> Function()? proximityAvailable;
  final Duration motionLockDuration;
  final Duration proximityLockDuration;

  StreamSubscription<AccelerometerEvent>? _motionSubscription;
  StreamSubscription<int>? _proximitySubscription;
  Timer? _motionTimer;
  Timer? _proximityTimer;
  AccelerometerEvent? _previousAcceleration;
  DateTime? _previousAccelerationAt;
  bool _started = false;
  bool _disposed = false;
  bool _motionLocked = false;
  bool _proximityNear = false;
  int _generation = 0;

  bool get isLocked => _motionLocked || _proximityNear;

  String get lockHint => _proximityNear
      ? 'Afaste o celular do sensor para liberar'
      : 'Aguarde o celular estabilizar';

  static bool isAbruptMovement(
    double deltaX,
    double deltaY,
    double deltaZ, {
    double threshold = 14,
  }) =>
      math.sqrt(deltaX * deltaX + deltaY * deltaY + deltaZ * deltaZ) >=
      threshold;

  Future<void> start() async {
    if (_started || _disposed || kIsWeb) return;
    _started = true;
    final generation = ++_generation;
    _previousAcceleration = null;
    _previousAccelerationAt = null;

    try {
      _motionSubscription = (motionEvents ?? accelerometerEventStream()).listen(
        _handleAcceleration,
        onError: (Object _) {},
      );
    } catch (_) {}

    try {
      final available =
          await (proximityAvailable?.call() ??
              ProximitySensor.isProximitySensorAvailable());
      if (!_started || _disposed || generation != _generation || !available) {
        return;
      }
      _proximitySubscription = (proximityEvents ?? ProximitySensor.events)
          .listen(_handleProximity, onError: (Object _) {});
    } catch (_) {}
  }

  void _handleAcceleration(AccelerometerEvent event) {
    if (!_started || _disposed) return;
    final now = DateTime.now();
    final previous = _previousAcceleration;
    final previousAt = _previousAccelerationAt;
    _previousAcceleration = event;
    _previousAccelerationAt = now;
    if (previous == null ||
        previousAt == null ||
        now.difference(previousAt) > const Duration(seconds: 1)) {
      return;
    }

    if (isAbruptMovement(
      event.x - previous.x,
      event.y - previous.y,
      event.z - previous.z,
    )) {
      _lockForMotion();
    }
  }

  void _lockForMotion() {
    if (_motionLocked || _disposed) return;
    _motionLocked = true;
    _motionTimer?.cancel();
    _motionTimer = Timer(motionLockDuration, () {
      if (_disposed) return;
      _motionLocked = false;
      notifyListeners();
    });
    notifyListeners();
  }

  void _handleProximity(int event) {
    if (!_started || _disposed) return;
    _proximityTimer?.cancel();
    _proximityNear = event > 0;
    if (_proximityNear) {
      _proximityTimer = Timer(proximityLockDuration, () {
        if (_disposed) return;
        _proximityNear = false;
        notifyListeners();
      });
    }
    notifyListeners();
  }

  Future<void> stop() async {
    _started = false;
    _generation++;
    _motionTimer?.cancel();
    _proximityTimer?.cancel();
    final wasLocked = isLocked;
    _motionLocked = false;
    _proximityNear = false;
    _previousAcceleration = null;
    _previousAccelerationAt = null;
    final motionSubscription = _motionSubscription;
    final proximitySubscription = _proximitySubscription;
    _motionSubscription = null;
    _proximitySubscription = null;
    await Future.wait([
      _cancelSubscription(motionSubscription),
      _cancelSubscription(proximitySubscription),
    ]);
    if (wasLocked && !_disposed) notifyListeners();
  }

  Future<void> _cancelSubscription(
    StreamSubscription<dynamic>? subscription,
  ) async {
    if (subscription == null) return;
    try {
      await subscription.cancel();
    } on PlatformException catch (error, stackTrace) {
      if (error.message == 'No active stream to cancel') return;
      _reportCancellationError(error, stackTrace);
    } catch (error, stackTrace) {
      _reportCancellationError(error, stackTrace);
    }
  }

  void _reportCancellationError(Object error, StackTrace stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'driver interaction guard',
        context: ErrorDescription('while cancelling a device sensor stream'),
      ),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _motionTimer?.cancel();
    _proximityTimer?.cancel();
    final motionSubscription = _motionSubscription;
    final proximitySubscription = _proximitySubscription;
    _motionSubscription = null;
    _proximitySubscription = null;
    unawaited(_cancelSubscription(motionSubscription));
    unawaited(_cancelSubscription(proximitySubscription));
    super.dispose();
  }
}
