import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/services/maps_service.dart';
import 'package:flowai/widgets/demo_store_data.dart';

void main() {
  test('provides one clearly marked demo for every planned store type', () {
    expect(demoStores, hasLength(7));
    expect(findDemoStorePredictions('demonstração'), hasLength(7));

    final pharmacy = demoStoreById('demo-pharmacy');
    expect(pharmacy, isNotNull);
    expect(pharmacy!.toPrediction().group, PlaceGroup.pharmacy);
    expect(pharmacy.toPrediction().location, isNull);
    expect(pharmacy.toPrediction().meta?['demoStoreId'], pharmacy.id);
  });

  test('matches categories regardless of Portuguese accents', () {
    final construction = findDemoStorePredictions('material de construcao');
    expect(construction, hasLength(1));
    expect(construction.single.mainText, 'Constrular Materiais');

    final psychology = findDemoStorePredictions('psicologa');
    expect(psychology, hasLength(1));
    expect(psychology.single.mainText, 'Clínica Horizonte');
  });

  test('formats fractional construction quantities for WhatsApp orders', () {
    expect(formatDemoQuantity(2), '2');
    expect(formatDemoQuantity(1.5), '1,5');
  });
}
