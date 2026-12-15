import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/utils/store_category_images.dart';

void main() {
  test('maps store category aliases to bundled illustrations', () {
    expect(
      StoreCategoryImages.forCategory('generic')?.assetPath,
      'assets/capa/estabelecimento.webp',
    );
    expect(
      StoreCategoryImages.forCategory('law firm')?.assetPath,
      'assets/capa/advogado.webp',
    );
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
      'assets/capa/academia.webp',
    );
    expect(
      StoreCategoryImages.forCategory('Fitness Center')?.assetPath,
      'assets/capa/academia.webp',
    );
    expect(
      StoreCategoryImages.forCategory('beauty_salon')?.assetPath,
      'assets/capa/sala_beleza.webp',
    );
    expect(
      StoreCategoryImages.forCategory(
        'Serviço de depilação a laser',
      )?.assetPath,
      'assets/capa/sala_beleza.webp',
    );
    expect(
      StoreCategoryImages.forCategory('Lodging')?.assetPath,
      'assets/capa/hotel.webp',
    );
    expect(
      StoreCategoryImages.forCategory('bakery')?.assetPath,
      'assets/capa/padaria.webp',
    );
    expect(
      StoreCategoryImages.forCategory('parking')?.assetPath,
      'assets/capa/estacionamento.webp',
    );
    expect(
      StoreCategoryImages.forCategory('restaurant')?.assetPath,
      'assets/capa/restaurante.webp',
    );
    expect(
      StoreCategoryImages.forCategory('ice cream shop')?.assetPath,
      'assets/capa/sorveteria.webp',
    );
    expect(
      StoreCategoryImages.forCategory('fast_food')?.assetPath,
      'assets/capa/lanchonete.webp',
    );
    expect(
      StoreCategoryImages.forCategory('pet_store')?.assetPath,
      'assets/capa/petshop.webp',
    );
    expect(
      StoreCategoryImages.forCategory('health')?.assetPath,
      'assets/capa/saude.webp',
    );
    expect(
      StoreCategoryImages.forCategory('car_repair')?.assetPath,
      'assets/capa/oficina_mecanica.webp',
    );
    expect(StoreCategoryImages.forCategory('Florist'), isNull);
    expect(
      StoreCategoryImages.defaultStore.assetPath,
      'assets/capa/estabelecimento.webp',
    );
  });
}
