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

  static const _academiaIllustration = StoreCategoryImage(
    category: 'Academia',
    assetPath: 'assets/capa/academia.jpg',
  );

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

  static StoreCategoryImage? forCategory(String rawCategory) {
    final normalized = rawCategory
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ');
    if (_pharmacyAliases.contains(normalized)) return _pharmacyIllustration;
    if (_academiaAliases.contains(normalized)) return _academiaIllustration;
    return null;
  }
}
