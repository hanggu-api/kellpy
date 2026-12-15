class StoreCategoryImage {
  const StoreCategoryImage({
    required this.category,
    required this.assetPath,
    this.attributionLabel,
    this.attributionUrl,
  });

  final String category;
  final String assetPath;
  final String? attributionLabel;
  final String? attributionUrl;
}

class StoreCategoryImages {
  static const _pharmacyIllustration = StoreCategoryImage(
    category: 'Farmácia',
    assetPath: 'assets/store_categories/pharmacy.webp',
    attributionLabel: 'Ilustração: Magnific',
    attributionUrl:
        'https://img.magnific.com/vetores-gratis/ilustracao-do-conceito-de-farmacia_1284-11599.jpg?semt=ais_hybrid&w=740&q=80',
  );

  static const _establishmentIllustration = StoreCategoryImage(
    category: 'Estabelecimento',
    assetPath: 'assets/capa/estabelecimento.webp',
  );

  static const _academiaIllustration = StoreCategoryImage(
    category: 'Academia',
    assetPath: 'assets/capa/academia.webp',
  );

  static const _lawyerIllustration = StoreCategoryImage(
    category: 'Advocacia',
    assetPath: 'assets/capa/advogado.webp',
  );

  static const _beautyIllustration = StoreCategoryImage(
    category: 'Beleza e estética',
    assetPath: 'assets/capa/sala_beleza.webp',
  );

  static const _parkingIllustration = StoreCategoryImage(
    category: 'Estacionamento',
    assetPath: 'assets/capa/estacionamento.webp',
  );

  static const _hotelIllustration = StoreCategoryImage(
    category: 'Hotel',
    assetPath: 'assets/capa/hotel.webp',
  );

  static const _bakeryIllustration = StoreCategoryImage(
    category: 'Padaria',
    assetPath: 'assets/capa/padaria.webp',
  );

  static const _restaurantIllustration = StoreCategoryImage(
    category: 'Restaurante',
    assetPath: 'assets/capa/restaurante.webp',
  );

  static const _iceCreamIllustration = StoreCategoryImage(
    category: 'Sorveteria',
    assetPath: 'assets/capa/sorveteria.webp',
  );

  static const _lanchoneteIllustration = StoreCategoryImage(
    category: 'Lanchonete',
    assetPath: 'assets/capa/lanchonete.webp',
  );

  static const _petShopIllustration = StoreCategoryImage(
    category: 'Pet Shop',
    assetPath: 'assets/capa/petshop.webp',
  );

  static const _healthIllustration = StoreCategoryImage(
    category: 'Saúde',
    assetPath: 'assets/capa/saude.webp',
  );

  static const _carRepairIllustration = StoreCategoryImage(
    category: 'Oficina mecânica',
    assetPath: 'assets/capa/oficina_mecanica.webp',
  );

  static const defaultStore = _establishmentIllustration;

  static const Set<String> _establishmentAliases = {
    'generic',
    'imported',
    'estabelecimento',
    'store',
    'loja',
  };

  static const Set<String> _pharmacyAliases = {
    'farmácia',
    'farmacia',
    'pharmacy',
    'drugstore',
    'drug store',
  };

  static const Set<String> _academiaAliases = {
    'academia',
    'gym',
    'fitness',
    'fitness center',
  };

  static const Set<String> _lawyerAliases = {
    'advogado',
    'advocacia',
    'lawyer',
    'attorney',
    'law firm',
    'legal services',
  };

  static const Set<String> _beautyAliases = {
    'beleza',
    'beleza e estética',
    'beleza e estetica',
    'beauty',
    'beauty salon',
    'salon',
    'salão',
    'salao',
    'salão de beleza',
    'salao de beleza',
    'hair care',
    'hair salon',
    'nail salon',
    'barber',
    'barbershop',
    'barber shop',
    'esthetician',
    'esthetics',
    'aesthetician',
    'aesthetics',
    'spa',
    'day spa',
    'laser hair removal',
    'laser hair removal service',
    'depilação a laser',
    'depilacao a laser',
    'serviço de depilação a laser',
    'servico de depilacao a laser',
  };

  static const Set<String> _parkingAliases = {
    'estacionamento',
    'parking',
    'parking lot',
    'parking garage',
    'car park',
  };

  static const Set<String> _hotelAliases = {
    'hotel',
    'lodging',
    'hospedagem',
    'hostel',
  };

  static const Set<String> _bakeryAliases = {'padaria', 'bakery'};

  static const Set<String> _restaurantAliases = {
    'restaurant',
    'restaurante',
    'cafe',
    'cafeteria',
    'coffee shop',
  };

  static const Set<String> _lanchoneteAliases = {
    'lanchonete',
    'fast food',
    'fast food restaurant',
    'hamburger restaurant',
    'pizza restaurant',
  };

  static const Set<String> _iceCreamAliases = {
    'sorveteria',
    'ice cream shop',
    'ice cream',
    'gelateria',
  };

  static const Set<String> _petShopAliases = {
    'pet',
    'pet shop',
    'pet shops',
    'pet store',
    'pet supplies',
  };

  static const Set<String> _healthAliases = {
    'saúde',
    'saude',
    'health',
    'hospital',
    'doctor',
    'dentist',
    'medical clinic',
    'clinic',
    'health care',
  };

  static const Set<String> _carRepairAliases = {
    'car repair',
    'car repair shop',
    'auto repair shop',
    'auto mechanic',
    'mechanic',
    'oficina mecânica',
    'oficina mecanica',
    'oficina mecânica de motos',
  };

  static StoreCategoryImage? forCategory(String rawCategory) {
    final normalized = rawCategory
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ');
    if (_establishmentAliases.contains(normalized)) {
      return _establishmentIllustration;
    }
    if (_pharmacyAliases.contains(normalized)) return _pharmacyIllustration;
    if (_academiaAliases.contains(normalized)) return _academiaIllustration;
    if (_lawyerAliases.contains(normalized)) return _lawyerIllustration;
    if (_beautyAliases.contains(normalized)) return _beautyIllustration;
    if (_parkingAliases.contains(normalized)) return _parkingIllustration;
    if (_hotelAliases.contains(normalized)) return _hotelIllustration;
    if (_bakeryAliases.contains(normalized)) return _bakeryIllustration;
    if (_restaurantAliases.contains(normalized)) return _restaurantIllustration;
    if (_iceCreamAliases.contains(normalized)) return _iceCreamIllustration;
    if (_lanchoneteAliases.contains(normalized)) {
      return _lanchoneteIllustration;
    }
    if (_petShopAliases.contains(normalized)) return _petShopIllustration;
    if (_healthAliases.contains(normalized)) return _healthIllustration;
    if (_carRepairAliases.contains(normalized)) return _carRepairIllustration;
    return null;
  }
}
