import 'dart:math' as math;

double normalizeCompassHeading(double heading) {
  var normalized = heading % 360;
  if (normalized < 0) normalized += 360;
  return normalized;
}

double? tiltCompensatedCompassHeading({
  required double magneticX,
  required double magneticY,
  required double magneticZ,
  double? gravityX,
  double? gravityY,
  double? gravityZ,
}) {
  var upX = 0.0;
  var upY = 0.0;
  var upZ = 1.0;
  if (gravityX != null && gravityY != null && gravityZ != null) {
    final gravityNorm = math.sqrt(
      gravityX * gravityX + gravityY * gravityY + gravityZ * gravityZ,
    );
    if (gravityNorm > 1) {
      upX = gravityX / gravityNorm;
      upY = gravityY / gravityNorm;
      upZ = gravityZ / gravityNorm;
    }
  }

  final vertical = magneticX * upX + magneticY * upY + magneticZ * upZ;
  var northX = magneticX - vertical * upX;
  var northY = magneticY - vertical * upY;
  var northZ = magneticZ - vertical * upZ;
  final northNorm = math.sqrt(
    northX * northX + northY * northY + northZ * northZ,
  );
  if (northNorm < 1e-6) return null;
  northX /= northNorm;
  northY /= northNorm;
  northZ /= northNorm;

  final eastX = northY * upZ - northZ * upY;
  final eastY = northZ * upX - northX * upZ;
  final eastZ = northX * upY - northY * upX;

  final double frontX, frontY, frontZ;
  if (1 - upY * upY >= 1 - upZ * upZ) {
    frontX = -upX * upY;
    frontY = 1 - upY * upY;
    frontZ = -upZ * upY;
  } else {
    frontX = upZ * upX;
    frontY = upZ * upY;
    frontZ = upZ * upZ - 1;
  }

  return normalizeCompassHeading(
    math.atan2(
          frontX * eastX + frontY * eastY + frontZ * eastZ,
          frontX * northX + frontY * northY + frontZ * northZ,
        ) *
        180 /
        math.pi,
  );
}

double smoothCompassHeading(double current, double target) {
  var delta = target - current;
  if (delta > 180) delta -= 360;
  if (delta < -180) delta += 360;
  return normalizeCompassHeading(current + delta * 0.2);
}
