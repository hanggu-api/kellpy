import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flowai/services/pending_pix_ride_storage.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'restores the pending ride and its Mercado Pago idempotency data',
    () async {
      const draft = PendingPixRideDraft(
        title: 'Corrida VeloDireto',
        category: 'carro',
        originAddress: 'Origem',
        originLat: -7.1,
        originLng: -48.2,
        destAddress: 'Destino',
        destLat: -7.2,
        destLng: -48.3,
        idempotencyKey: 'ride:123',
        prepaymentId: 'prepayment-1',
      );

      await PendingPixRideStorage.save(draft);

      final restored = await PendingPixRideStorage.read();
      expect(restored?.toJson(), draft.toJson());

      await PendingPixRideStorage.clear();
      expect(await PendingPixRideStorage.read(), isNull);
    },
  );

  test('discards a malformed saved draft', () async {
    SharedPreferences.setMockInitialValues({
      'pending_pix_ride_draft': '{"title": "incomplete"}',
    });

    expect(await PendingPixRideStorage.read(), isNull);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.containsKey('pending_pix_ride_draft'), isFalse);
  });
}
