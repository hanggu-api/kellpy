import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/utils/compass_heading.dart';

void main() {
  test('tilt-compensated compass heading changes with device orientation', () {
    final northAtTop = tiltCompensatedCompassHeading(
      magneticX: 0,
      magneticY: 1,
      magneticZ: 0,
      gravityX: 0,
      gravityY: 0,
      gravityZ: 9.8,
    );
    final northAtRight = tiltCompensatedCompassHeading(
      magneticX: 1,
      magneticY: 0,
      magneticZ: 0,
      gravityX: 0,
      gravityY: 0,
      gravityZ: 9.8,
    );

    expect(northAtTop, closeTo(0, 0.01));
    expect(northAtRight, closeTo(270, 0.01));
  });

  test(
    'compass heading rejects an unusable field and smooths across north',
    () {
      expect(
        tiltCompensatedCompassHeading(
          magneticX: 0,
          magneticY: 0,
          magneticZ: 10,
          gravityX: 0,
          gravityY: 0,
          gravityZ: 9.8,
        ),
        isNull,
      );
      expect(smoothCompassHeading(359, 1), closeTo(359.4, 0.01));
    },
  );
}
