import 'package:flutter/material.dart';

import 'package:flowai/theme/app_appearance.dart';
import '../../widgets/optimized_network_image.dart';

// -----------------------------------------------------------------------------
// 1. MODELO DE DADOS (IDs e propriedades do produto — dados locais)
// -----------------------------------------------------------------------------
///
/// Modelo de dados do produto. Edite os valores de [mockProducts] no final
/// deste arquivo para mudar o catálogo da loja, sem precisar de backend.
class ProductModel {
  final String id;
  final String title;
  final String category;
  final double price;
  final double rating;
  final String imageUrl;
  final bool active;

  const ProductModel({
    required this.id,
    required this.title,
    required this.category,
    required this.price,
    required this.rating,
    required this.imageUrl,
    this.active = true,
  });

  ProductModel copyWith({
    String? id,
    String? title,
    String? category,
    double? price,
    double? rating,
    String? imageUrl,
    bool? active,
  }) {
    return ProductModel(
      id: id ?? this.id,
      title: title ?? this.title,
      category: category ?? this.category,
      price: price ?? this.price,
      rating: rating ?? this.rating,
      imageUrl: imageUrl ?? this.imageUrl,
      active: active ?? this.active,
    );
  }
}

// -----------------------------------------------------------------------------
// 2. PÁGINA PRINCIPAL (LAYOUT DO FIGMA KUTUKU)
// -----------------------------------------------------------------------------
/// Tela de catálogo/home baseada no estilo Kutuku.
///
/// Funciona 100% com dados locais: basta editar a lista [mockProducts] no
/// final deste arquivo (ou conectar a um backend no futuro). Não depende do
/// Firebase nem de qualquer serviço externo para exibir a loja.
class KutukuHomePage extends StatefulWidget {
  const KutukuHomePage({super.key});

  @override
  State<KutukuHomePage> createState() => _KutukuHomePageState();
}

class _KutukuHomePageState extends State<KutukuHomePage> {
  int _selectedCategoryIndex = 0;

  final List<String> _categories = [
    'Todos',
    'Roupas',
    'Calçados',
    'Acessórios',
    'Eletrônicos',
  ];

  /// Lista local de produtos — sua "engine de dados".
  /// Troque os itens aqui ou substitua por dados vindos de uma API/Provider.
  final List<ProductModel> _products = List.of(mockProducts);

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppAppearance.colorFFFAFAFA,
      appBar: _buildAppBar(),
      body: SingleChildScrollView(
        padding: EdgeInsets.symmetric(
          horizontal: AppAppearance.pageGutter(context),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(height: AppAppearance.layoutSize16),
            _buildSearchBar(),
            const SizedBox(height: AppAppearance.layoutSize24),
            _buildPromoBanner(),
            const SizedBox(height: AppAppearance.layoutSize24),
            _buildCategoryList(),
            const SizedBox(height: AppAppearance.layoutSize24),
            _buildSectionHeader('Produtos em Destaque'),
            const SizedBox(height: AppAppearance.layoutSize16),
            _buildProductGrid(),
            const SizedBox(height: AppAppearance.layoutSize24),
          ],
        ),
      ),
      bottomNavigationBar: _buildBottomNavigationBar(),
    );
  }

  PreferredSizeWidget _buildAppBar() {
    return AppBar(
      backgroundColor: AppAppearance.paletteTransparent,
      elevation: AppAppearance.layoutSize0,
      titleSpacing: 20,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          Text(
            'Localização',
            style: TextStyle(
              fontSize: AppAppearance.fontSizeCaption,
              color: AppAppearance.paletteGrey,
            ),
          ),
          SizedBox(height: AppAppearance.layoutSize2),
          Row(
            children: [
              Text(
                'Imperatriz, MA',
                style: TextStyle(
                  fontSize: AppAppearance.fontSizeBody,
                  fontWeight: AppAppearance.fontWeightBold,
                  color: AppAppearance.paletteBlack,
                ),
              ),
              Icon(
                Icons.keyboard_arrow_down,
                color: AppAppearance.paletteBlack,
                size: AppAppearance.layoutSize18,
              ),
            ],
          ),
        ],
      ),
      actions: [
        IconButton(
          icon: const Icon(
            Icons.notifications_none_outlined,
            color: AppAppearance.paletteBlack,
          ),
          onPressed: () {},
        ),
        const SizedBox(width: AppAppearance.layoutSize8),
      ],
    );
  }

  Widget _buildSearchBar() {
    return Row(
      children: [
        Expanded(
          child: Container(
            height: AppAppearance.layoutSize48,
            decoration: BoxDecoration(
              color: AppAppearance.paletteGrey[200],
              borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
            ),
            child: const TextField(
              decoration: InputDecoration(
                hintText: 'Buscar produtos...',
                hintStyle: TextStyle(
                  color: AppAppearance.paletteGrey,
                  fontSize: AppAppearance.fontSizeBody,
                ),
                prefixIcon: Icon(
                  Icons.search,
                  color: AppAppearance.paletteGrey,
                ),
                border: InputBorder.none,
                contentPadding: EdgeInsets.symmetric(
                  vertical: AppAppearance.spacing14,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: AppAppearance.layoutSize12),
        Container(
          height: AppAppearance.layoutSize48,
          width: AppAppearance.layoutSize48,
          decoration: BoxDecoration(
            color: AppAppearance.ink,
            borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
          ),
          child: const Icon(
            Icons.tune_outlined,
            color: AppAppearance.paletteWhite,
          ),
        ),
      ],
    );
  }

  Widget _buildPromoBanner() {
    return Container(
      width: double.infinity,
      height: AppAppearance.layoutSize140,
      padding: const EdgeInsets.all(AppAppearance.spacing20),
      decoration: BoxDecoration(
        color: AppAppearance.ink,
        borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const Text(
            'Ofertas de Verão',
            style: TextStyle(
              color: AppAppearance.paletteWhite70,
              fontSize: AppAppearance.fontSizeCaption,
            ),
          ),
          const SizedBox(height: AppAppearance.layoutSize6),
          const Text(
            'Até 50% de Desconto',
            style: TextStyle(
              color: AppAppearance.paletteWhite,
              fontSize: AppAppearance.fontSizeHeading,
              fontWeight: AppAppearance.fontWeightBold,
            ),
          ),
          const SizedBox(height: AppAppearance.layoutSize12),
          ElevatedButton(
            onPressed: () {},
            style: AppAppearance.elevatedButtonStyle(
              backgroundColor: AppAppearance.surface,
              foregroundColor: AppAppearance.paletteBlack,
              elevation: AppAppearance.layoutSize0,
              padding: const EdgeInsets.symmetric(
                horizontal: AppAppearance.spacing16,
                vertical: AppAppearance.spacing8,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppAppearance.radiusSmall),
              ),
            ),
            child: const Text(
              'Aproveitar',
              style: TextStyle(
                fontSize: AppAppearance.fontSizeCaption,
                fontWeight: AppAppearance.fontWeightBold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCategoryList() {
    return SizedBox(
      height: AppAppearance.layoutSize38,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _categories.length,
        separatorBuilder: (context, index) =>
            const SizedBox(width: AppAppearance.layoutSize8),
        itemBuilder: (context, index) {
          final isSelected = _selectedCategoryIndex == index;
          return GestureDetector(
            onTap: () => setState(() => _selectedCategoryIndex = index),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              padding: const EdgeInsets.symmetric(
                horizontal: AppAppearance.spacing16,
                vertical: AppAppearance.spacing8,
              ),
              decoration: BoxDecoration(
                color: isSelected
                    ? AppAppearance.ink
                    : AppAppearance.paletteGrey[200],
                borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
              ),
              child: Text(
                _categories[index],
                style: TextStyle(
                  color: isSelected
                      ? AppAppearance.paletteWhite
                      : AppAppearance.paletteBlack,
                  fontSize: AppAppearance.fontSizeSmall,
                  fontWeight: isSelected
                      ? AppAppearance.fontWeightSemiBold
                      : AppAppearance.fontWeightNormal,
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSectionHeader(String title) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          title,
          style: const TextStyle(
            fontSize: AppAppearance.fontSizeBodyLarge,
            fontWeight: AppAppearance.fontWeightBold,
          ),
        ),
        TextButton(
          onPressed: () {},
          child: const Text(
            'Ver todos',
            style: TextStyle(
              color: AppAppearance.paletteGrey,
              fontSize: AppAppearance.fontSizeSmall,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildProductGrid() {
    final products = _products;

    if (products.isEmpty) {
      return _buildEmptyState();
    }

    return GridView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: products.length,
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 2,
        childAspectRatio: 0.72,
        crossAxisSpacing: 12,
        mainAxisSpacing: 16,
      ),
      itemBuilder: (context, index) {
        final product = products[index];
        return _buildProductCard(product);
      },
    );
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.store_outlined,
            size: AppAppearance.layoutSize48,
            color: AppAppearance.paletteGrey[400],
          ),
          const SizedBox(height: AppAppearance.layoutSize12),
          Text(
            'Nenhum produto encontrado',
            style: TextStyle(
              fontSize: AppAppearance.fontSizeBody,
              color: AppAppearance.paletteGrey[600],
            ),
          ),
          const SizedBox(height: AppAppearance.layoutSize8),
          Text(
            'Adicione itens na coleção \'products\' deste arquivo',
            style: TextStyle(
              fontSize: AppAppearance.fontSizeCaption,
              color: AppAppearance.paletteGrey[400],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProductCard(ProductModel product) {
    return Container(
      decoration: BoxDecoration(
        color: AppAppearance.paletteWhite,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        border: Border.all(color: AppAppearance.paletteGrey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              children: [
                ClipRRect(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(AppAppearance.radiusCardSmall),
                  ),
                  child: OptimizedNetworkImage.network(
                    product.imageUrl,
                    width: double.infinity,
                    height: double.infinity,
                    fit: BoxFit.cover,
                    errorBuilder: (context, url, error) => Container(
                      color: AppAppearance.paletteGrey[300],
                      child: const Icon(
                        Icons.image,
                        color: AppAppearance.paletteGrey,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 8,
                  right: 8,
                  child: CircleAvatar(
                    radius: 14,
                    backgroundColor: AppAppearance.surface.withValues(
                      alpha: 0.8,
                    ),
                    child: const Icon(
                      Icons.favorite_border,
                      size: AppAppearance.layoutSize16,
                      color: AppAppearance.paletteBlack,
                    ),
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppAppearance.spacing10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  product.category,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeMicro,
                    color: AppAppearance.paletteGrey,
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize2),
                Text(
                  product.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeSmall,
                    fontWeight: AppAppearance.fontWeightSemiBold,
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'R\$ ${product.price.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeBody,
                        fontWeight: AppAppearance.fontWeightBold,
                      ),
                    ),
                    Row(
                      children: [
                        const Icon(
                          Icons.star,
                          color: AppAppearance.paletteAmber,
                          size: AppAppearance.layoutSize12,
                        ),
                        const SizedBox(width: AppAppearance.layoutSize2),
                        Text(
                          '${product.rating}',
                          style: const TextStyle(
                            fontSize: AppAppearance.fontSizeCaptionSmall,
                            fontWeight: AppAppearance.fontWeightBold,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomNavigationBar() {
    return BottomNavigationBar(
      currentIndex: 0,
      selectedItemColor: AppAppearance.ink,
      unselectedItemColor: AppAppearance.paletteGrey,
      showSelectedLabels: false,
      showUnselectedLabels: false,
      type: BottomNavigationBarType.fixed,
      items: const [
        BottomNavigationBarItem(icon: Icon(Icons.home_filled), label: 'Home'),
        BottomNavigationBarItem(icon: Icon(Icons.search), label: 'Busca'),
        BottomNavigationBarItem(
          icon: Icon(Icons.shopping_bag_outlined),
          label: 'Carrinho',
        ),
        BottomNavigationBarItem(
          icon: Icon(Icons.person_outline),
          label: 'Perfil',
        ),
      ],
    );
  }
}

// -----------------------------------------------------------------------------
// 3. DADOS DE EXEMPLO (edite aqui para mudar o catálogo da loja)
// -----------------------------------------------------------------------------
/// Troque estes dados pelos que quiser exibir na loja.
final List<ProductModel> mockProducts = [
  const ProductModel(
    id: 'prod_001',
    title: 'Jaqueta Casual Oversized',
    category: 'Roupas',
    price: 189.90,
    rating: 4.8,
    imageUrl: 'https://images.unsplash.com/photo-1551028719-00167b16eac5?w=500',
  ),
  const ProductModel(
    id: 'prod_002',
    title: 'Tênis Running Minimal',
    category: 'Calçados',
    price: 299.00,
    rating: 4.9,
    imageUrl: 'https://images.unsplash.com/photo-1542291026-7eec264c27ff?w=500',
  ),
  const ProductModel(
    id: 'prod_003',
    title: 'Relógio Minimalista Preto',
    category: 'Acessórios',
    price: 149.50,
    rating: 4.6,
    imageUrl:
        'https://images.unsplash.com/photo-1523275335684-37898b6baf30?w=500',
  ),
  const ProductModel(
    id: 'prod_004',
    title: 'Mochila Urbana Couro',
    category: 'Acessórios',
    price: 210.00,
    rating: 4.7,
    imageUrl: 'https://images.unsplash.com/photo-1553062407-98eeb64c6a62?w=500',
  ),
];
