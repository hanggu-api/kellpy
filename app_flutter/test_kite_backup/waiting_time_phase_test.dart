import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/utils/waiting_time_phase.dart';

void main() {
  test('free phase remains white until the final 30 seconds', () {
    expect(
      waitingTimePhase(const Duration(seconds: 31)),
      WaitingTimePhase.free,
    );
  });

  test('final 30 seconds use the warning phase', () {
    expect(
      waitingTimePhase(const Duration(seconds: 30)),
      WaitingTimePhase.finalThirtySeconds,
    );
    expect(
      waitingTimePhase(const Duration(seconds: 1)),
      WaitingTimePhase.finalThirtySeconds,
    );
  });

  test('zero or negative remaining time is expired', () {
    expect(waitingTimePhase(Duration.zero), WaitingTimePhase.expired);
    expect(
      waitingTimePhase(const Duration(seconds: -1)),
      WaitingTimePhase.expired,
    );
  });
}
