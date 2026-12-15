import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/services/live_location_session.dart';

void main() {
  test('creates ordered samples with shared stream metadata', () {
    final session = LiveLocationSession(streamId: 'stream-1');
    final capturedAt = DateTime.utc(2026, 12, 8, 18);

    final first = session.createSample(
      lat: -5.5,
      lng: -47.4,
      capturedAt: capturedAt,
      accuracyM: 8,
      speedMps: 3,
      headingDeg: 90,
    );
    final second = session.createSample(
      lat: -5.6,
      lng: -47.5,
      capturedAt: capturedAt.add(const Duration(seconds: 1)),
    );

    expect(first['streamId'], 'stream-1');
    expect(first['sequence'], 1);
    expect(first['capturedAt'], capturedAt.toIso8601String());
    expect(first['accuracyM'], 8);
    expect(first['speedMps'], 3);
    expect(first['headingDeg'], 90);
    expect(second['streamId'], 'stream-1');
    expect(second['sequence'], 2);
  });

  test('ignores stationary GPS noise but accepts meaningful movement', () {
    expect(
      hasMeaningfulLocationMovement(
        previousLat: -5.5,
        previousLng: -47.4,
        currentLat: -5.49998,
        currentLng: -47.4,
        accuracyM: 4,
      ),
      isFalse,
    );
    expect(
      hasMeaningfulLocationMovement(
        previousLat: -5.5,
        previousLng: -47.4,
        currentLat: -5.49994,
        currentLng: -47.4,
        accuracyM: 4,
      ),
      isTrue,
    );
  });

  test('raises movement threshold when GPS accuracy is lower', () {
    expect(
      hasMeaningfulLocationMovement(
        previousLat: -5.5,
        previousLng: -47.4,
        currentLat: -5.49993,
        currentLng: -47.4,
        accuracyM: 10,
      ),
      isFalse,
    );
  });
}
