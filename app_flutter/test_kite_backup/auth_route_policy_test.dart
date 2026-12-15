import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/utils/auth_route_policy.dart';

void main() {
  test('keeps registration open while provider registration is processing', () {
    expect(
      shouldKeepRegistrationOpen(
        location: '/register',
        loading: true,
        hasError: false,
      ),
      isTrue,
    );
  });

  test('keeps registration open to show a provider onboarding error', () {
    expect(
      shouldKeepRegistrationOpen(
        location: '/register',
        loading: false,
        hasError: true,
      ),
      isTrue,
    );
  });

  test('does not keep a completed registration route open', () {
    expect(
      shouldKeepRegistrationOpen(
        location: '/register',
        loading: false,
        hasError: false,
      ),
      isFalse,
    );
  });
}
