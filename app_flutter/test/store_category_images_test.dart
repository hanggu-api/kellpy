import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/utils/store_category_images.dart';

void main() {
  test('maps pharmacy aliases to its bundled illustration only', () {
    expect(
      StoreCategoryImages.forCategory('pharmacy')?.assetPath,
      'assets/store_categories/pharmacy.webp',
    );
    expect(
      StoreCategoryImages.forCategory('Farmácia')?.assetPath,
      'assets/store_categories/pharmacy.webp',
    );
    expect(
      StoreCategoryImages.forCategory('drug_store')?.assetPath,
      'assets/store_categories/pharmacy.webp',
    );
    expect(
      StoreCategoryImages.forCategory('gym')?.assetPath,
      'assets/capa/academia.jpg',
    );
    expect(
      StoreCategoryImages.forCategory('Fitness Center')?.assetPath,
      'assets/capa/academia.jpg',
    );
    expect(StoreCategoryImages.forCategory('beauty_salon'), isNull);
    expect(StoreCategoryImages.forCategory('car_repair'), isNull);
    expect(StoreCategoryImages.forCategory('Florist'), isNull);
  });
}
