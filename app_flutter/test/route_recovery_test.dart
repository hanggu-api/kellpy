import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flowai/services/route_recovery.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  SharedPreferences.setMockInitialValues({});

  test('persists and restores the last payment route across app resume', () async {
    const route = '/client/card-payment/service-123';

    await RouteRecoveryStorage.clear();
    await RouteRecoveryStorage.save(route);

    expect(await RouteRecoveryStorage.read(), route);

    await RouteRecoveryStorage.clear();
    expect(await RouteRecoveryStorage.read(), isNull);
  });
}
