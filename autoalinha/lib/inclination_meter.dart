import 'dart:math';

/// Demonstration values only; not manufacturer alignment specifications.
class VehicleModel {
  const VehicleModel(this.name, this.targetCamber);
  final String name;
  final double targetCamber;
}

const vehicles = [
  VehicleModel('Chevrolet Onix 1.4', -0.5),
  VehicleModel('Volkswagen Gol 1.0', -0.3),
  VehicleModel('Fiat Uno 1.0', 0),
  VehicleModel('Hyundai HB20 1.6', -0.8),
  VehicleModel('Ford Ka 1.0', -0.4),
];

/// Relative inclination in a fixed device orientation, not a camber certificate.
class InclinationMeter {
  final List<double> _samples = [];
  double? rawAngle;
  double offset = 0;
  bool calibrated = false;
  double? _previousError;
  bool movingAway = false;

  double? get angle => rawAngle == null ? null : rawAngle! - offset;
  bool get stable =>
      _samples.length == 15 &&
      _samples.reduce(max) - _samples.reduce(min) <= 0.25;

  bool add(double x, double y, double z, double target) {
    final magnitude = sqrt(x * x + y * y + z * z);
    if (!magnitude.isFinite || (magnitude - 9.81).abs() > 1.2) {
      resetReading();
      return false;
    }
    final measured = atan2(x, sqrt(y * y + z * z)) * 180 / pi;
    rawAngle = rawAngle == null ? measured : rawAngle! * 0.8 + measured * 0.2;
    _samples.add(measured);
    if (_samples.length > 15) _samples.removeAt(0);
    final error = (angle! - target).abs();
    movingAway =
        _previousError != null && error > 0.5 && error - _previousError! > 0.03;
    _previousError = error;
    return true;
  }

  bool aligned(double target) =>
      calibrated && stable && angle != null && (angle! - target).abs() <= 0.5;

  bool calibrate() {
    if (!stable || rawAngle == null) return false;
    offset = rawAngle!;
    calibrated = true;
    _previousError = null;
    movingAway = false;
    return true;
  }

  void resetReading({bool resetCalibration = false}) {
    _samples.clear();
    rawAngle = null;
    _previousError = null;
    movingAway = false;
    if (resetCalibration) {
      calibrated = false;
      offset = 0;
    }
  }
}
