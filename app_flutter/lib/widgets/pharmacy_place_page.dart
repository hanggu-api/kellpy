import 'package:flutter/material.dart';

import '../services/maps_service.dart';
import '../theme/app_appearance.dart';
import '../theme/brand_theme.dart';
import 'group_place_page.dart';
import 'place_detail_scaffold.dart';
import 'place_group_config.dart';
import 'storefront_pages.dart';
import 'fresh_buyer_storefront_widgets.dart';
import 'skeleton.dart';
import 'app_ui/app_button.dart';

abstract final class _PharmacyColors {
  static const primary = BrandColors.primary;
  static const secondary = BrandColors.secondary;
  static const ink = BrandColors.ink;
  static const muted = BrandColors.muted;
}

/// Pagina de FARMACIA (Parte 2), no estilo do app do Drogasil: o catalogo
/// e agrupado por conteudo e cada categoria vira um CARROSSEL horizontal
/// com os destaques (Higiene e Beleza, Mamae e Bebe, Cuidados com a
/// Pele...). "Ver todos" abre a grade completa da categoria; atalhos no topo
/// atalhos no topo pulam ate a secao. So a farmacia usa esse
/// layout; Cardapio/Posto/Hotel continuam 1 por linha.
class PharmacyPlacePage extends StatefulWidget {
  final PlacePrediction prediction;
  final TokenProvider? tokenProvider;
  final String? publicSlug;
  final void Function(double lat, double lng)? onRideHere;

  const PharmacyPlacePage({
    super.key,
    required this.prediction,
    this.tokenProvider,
    this.publicSlug,
    this.onRideHere,
  });

  @override
  State<PharmacyPlacePage> createState() => _PharmacyPlacePageState();
}

class _PharmacyPlacePageState extends State<PharmacyPlacePage> {
  static const double _categoryGridItemExtent = 390;

  /// Destaques por carrossel. Nao temos ranking de vendas; usamos a
  /// ordem de extracao da pagina como ordem de destaque.
  static const int _carouselLimit = 12;

  /// Rotulo curto no card do carrossel.
  static const String _shortAction = 'Adicionar';

  /// Ancora de rolagem por categoria (atalhos do topo).
  final Map<String, GlobalKey> _sectionKeys = <String, GlobalKey>{};
  String _searchQuery = '';

  @override
  Widget build(BuildContext context) {
    return GroupPlacePage(
      prediction: widget.prediction,
      group: PlaceGroup.pharmacy,
      tokenProvider: widget.tokenProvider,
      publicSlug: widget.publicSlug,
      onRideHere: widget.onRideHere,
      pinnedHeaderBuilder: (catalog, loading, catalogLoadFailed) =>
          loading || catalogLoadFailed || catalog.isEmpty
          ? null
          : _searchField(),
      sectionBuilder: (profile, catalog, loading, catalogLoadFailed) =>
          _productsSection(profile, catalog, loading, catalogLoadFailed),
    );
  }

  Widget _searchField() => TextField(
    onChanged: (value) => setState(() => _searchQuery = value),
    textInputAction: TextInputAction.search,
    decoration: InputDecoration(
      hintText: 'Buscar produtos, marcas e categorias',
      prefixIcon: const Icon(Icons.search_rounded),
      prefixIconColor: _PharmacyColors.primary,
      filled: true,
      fillColor: BrandColors.surfaceLow,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: AppAppearance.spacing16,
        vertical: AppAppearance.spacing14,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusPill),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusPill),
        borderSide: const BorderSide(color: AppAppearance.borderSoft),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusPill),
        borderSide: const BorderSide(
          color: _PharmacyColors.primary,
          width: AppAppearance.layoutSize1,
        ),
      ),
    ),
  );

  Widget _productsSection(
    PlaceProfileData? profile,
    List<PlaceCatalogItem> catalog,
    bool loading,
    bool catalogLoadFailed,
  ) {
    if (loading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppAppearance.spacing12),
        child: ClientListCardSkeletonList(itemCount: 3),
      );
    }
    if (catalogLoadFailed) {
      return const PlaceCatalogEmptyState(
        icon: Icons.cloud_off_rounded,
        title: 'Não foi possível carregar os produtos',
        message: 'Verifique sua conexão e tente novamente mais tarde.',
      );
    }
    if (catalog.isEmpty) {
      return const PlaceCatalogEmptyState(
        icon: Icons.medication_rounded,
        title: 'Produtos ainda não disponíveis',
        message:
            'Esta farmácia ainda não cadastrou produtos para consulta pelo app.',
      );
    }
    final config = PlaceGroupConfig.of(PlaceGroup.pharmacy);
    final storeKey = profile?.placeId.isNotEmpty == true
        ? profile!.placeId
        : widget.prediction.placeId;
    final storeName = profile?.name.isNotEmpty == true
        ? profile!.name
        : (widget.prediction.mainText ?? widget.prediction.description);
    final storePhone = profile?.social.whatsapp ?? profile?.phone;
    final categories = _byCategory(catalog);
    final query = _normalizeSearchText(_searchQuery.trim());
    final matches = query.isEmpty
        ? const <PlaceCatalogItem>[]
        : catalog.where((item) {
            final searchable = _normalizeSearchText(
              '${item.name} ${item.description}',
            );
            return searchable.contains(query);
          }).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (query.isNotEmpty) ...[
          const SizedBox(height: AppAppearance.layoutSize14),
          if (matches.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: AppAppearance.spacing18),
              child: Text(
                'Nenhum produto encontrado.',
                style: TextStyle(color: PlaceDetailColors.muted),
              ),
            )
          else
            _grid(matches, config, storeKey, storeName, storePhone),
        ] else if (catalog.isNotEmpty) ...[
          const SizedBox(height: AppAppearance.layoutSize14),
          _categoryShortcuts(categories),
          const SizedBox(height: AppAppearance.layoutSize14),
          _storeHighlights(),
          const SizedBox(height: AppAppearance.layoutSize20),
          for (final (i, group) in categories.indexed) ...[
            _categorySection(
              group.key,
              group.value,
              config,
              storeKey,
              storeName,
              storePhone,
            ),
            if (i < categories.length - 1)
              const SizedBox(height: AppAppearance.layoutSize22),
          ],
        ],
      ],
    );
  }

  String _normalizeSearchText(String value) => value
      .toLowerCase()
      .replaceAll(RegExp('[áàâãä]'), 'a')
      .replaceAll(RegExp('[éèêë]'), 'e')
      .replaceAll(RegExp('[íìîï]'), 'i')
      .replaceAll(RegExp('[óòôõö]'), 'o')
      .replaceAll(RegExp('[úùûü]'), 'u')
      .replaceAll('ç', 'c');

  Widget _storeHighlights() => Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(
      horizontal: AppAppearance.spacing16,
      vertical: AppAppearance.spacing14,
    ),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [BrandColors.surfaceLow, BrandColors.surface],
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
      ),
      borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
      border: Border.all(color: BrandColors.inputBorder),
    ),
    child: Row(
      children: [
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'SAÚDE E BEM-ESTAR',
                style: TextStyle(
                  color: _PharmacyColors.primary,
                  fontSize: AppAppearance.fontSizeMicro,
                  fontWeight: AppAppearance.fontWeightBlack,
                  letterSpacing: AppAppearance.letterSpacing1,
                ),
              ),
              SizedBox(height: AppAppearance.layoutSize5),
              Text(
                'Tudo para cuidar de você',
                style: TextStyle(
                  color: _PharmacyColors.ink,
                  fontSize: AppAppearance.fontSizeLarge,
                  fontWeight: AppAppearance.fontWeightBlack,
                  height: AppAppearance.layoutSize1_15,
                ),
              ),
              SizedBox(height: AppAppearance.layoutSize4),
              Text(
                'Explore os produtos por categoria.',
                style: TextStyle(
                  color: _PharmacyColors.muted,
                  fontSize: AppAppearance.fontSizeCaption,
                  height: AppAppearance.layoutSize1_3,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppAppearance.layoutSize12),
        Container(
          width: AppAppearance.layoutSize58,
          height: AppAppearance.layoutSize58,
          decoration: BoxDecoration(
            color: AppAppearance.paletteWhite.withValues(alpha: 0.8),
            shape: BoxShape.circle,
          ),
          child: const Icon(
            Icons.health_and_safety_rounded,
            color: _PharmacyColors.primary,
            size: AppAppearance.layoutSize34,
          ),
        ),
      ],
    ),
  );

  /// Atalhos de categoria com miniatura circular e rótulo.
  Widget _categoryShortcuts(
    List<MapEntry<String, List<PlaceCatalogItem>>> categories,
  ) {
    return SizedBox(
      height: AppAppearance.layoutSize112,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: categories.length,
        separatorBuilder: (_, _) =>
            const SizedBox(width: AppAppearance.layoutSize10),
        itemBuilder: (context, i) {
          final name = categories[i].key;
          final image = categories[i].value.first.image;
          final key = _sectionKeys.putIfAbsent(
            name,
            () => GlobalKey(debugLabel: name),
          );
          return InkWell(
            onTap: () {
              final ctx = key.currentContext;
              if (ctx != null) {
                Scrollable.ensureVisible(
                  ctx,
                  duration: const Duration(milliseconds: 350),
                  curve: Curves.easeOut,
                );
              }
            },
            borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
            child: SizedBox(
              width: AppAppearance.layoutSize160,
              child: AppButtonContent(
                leading: Container(
                  width: AppAppearance.layoutSize58,
                  height: AppAppearance.layoutSize58,
                  padding: const EdgeInsets.all(AppAppearance.spacing4),
                  decoration: BoxDecoration(
                    color: AppAppearance.paletteWhite,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppAppearance.borderSoft),
                  ),
                  child: ClipOval(
                    child: image.isEmpty
                        ? Icon(_categoryIcon(name), color: _categoryColor(name))
                        : Image.network(
                            image,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => Icon(
                              _categoryIcon(name),
                              color: _categoryColor(name),
                            ),
                          ),
                  ),
                ),
                label: Text(
                  name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeCaptionCompact,
                    fontWeight: AppAppearance.fontWeightBold,
                    color: PlaceDetailColors.ink,
                  ),
                ),
                gap: AppAppearance.spacing8,
                expandLabel: true,
              ),
            ),
          );
        },
      ),
    );
  }

  IconData _categoryIcon(String name) {
    final category = name.toLowerCase();
    if (category.contains('pele')) return Icons.spa_rounded;
    if (category.contains('beb')) return Icons.child_care_rounded;
    if (category.contains('higiene') || category.contains('beleza')) {
      return Icons.auto_awesome_rounded;
    }
    if (category.contains('medic')) return Icons.medication_rounded;
    if (category.contains('pet')) return Icons.pets_rounded;
    return Icons.health_and_safety_rounded;
  }

  Color _categoryColor(String name) {
    final category = name.toLowerCase();
    if (category.contains('pele') || category.contains('beleza')) {
      return _PharmacyColors.secondary;
    }
    if (category.contains('beb')) return _PharmacyColors.primary;
    return _PharmacyColors.primary;
  }

  Color _categoryTint(String name) =>
      _categoryColor(name).withValues(alpha: 0.1);

  /// Uma secao de categoria com carrossel de destaques e acesso ao catálogo
  /// completo, exibido em uma tela própria com rolagem virtualizada.
  Widget _categorySection(
    String name,
    List<PlaceCatalogItem> items,
    PlaceGroupConfig config,
    String storeKey,
    String storeName,
    String? phone,
  ) {
    final key = _sectionKeys.putIfAbsent(
      name,
      () => GlobalKey(debugLabel: name),
    );
    return Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Row(
                children: [
                  Container(
                    width: AppAppearance.layoutSize34,
                    height: AppAppearance.layoutSize34,
                    decoration: BoxDecoration(
                      color: _categoryTint(name),
                      borderRadius: BorderRadius.circular(
                        AppAppearance.radiusSmallPlusFour,
                      ),
                    ),
                    child: Icon(
                      _categoryIcon(name),
                      color: _categoryColor(name),
                      size: AppAppearance.layoutSize19,
                    ),
                  ),
                  const SizedBox(width: AppAppearance.layoutSize9),
                  Expanded(
                    child: Text(
                      name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeBodyLarge,
                        fontWeight: AppAppearance.fontWeightBlack,
                        color: _PharmacyColors.ink,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            if (items.length > _carouselLimit)
              TextButton(
                onPressed: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => _PharmacyCategoryCatalogPage(
                      category: name,
                      items: items,
                      itemBuilder: (context, item) => _productCard(
                        context,
                        item,
                        config,
                        storeKey,
                        storeName,
                        phone,
                      ),
                    ),
                  ),
                ),
                style: AppAppearance.textButtonStyle(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing8,
                  ),
                  minimumSize: const Size(
                    AppAppearance.layoutSize0,
                    AppAppearance.layoutSize48,
                  ),
                ),
                child: Text(
                  'Ver todos (${items.length})',
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeBodyHalf,
                    fontWeight: AppAppearance.fontWeightExtraBold,
                    color: _PharmacyColors.primary,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppAppearance.layoutSize8),
        _carousel(items, config, storeKey, storeName, phone),
      ],
    );
  }

  /// Carrossel horizontal com os destaques da categoria (padrao Drogasil).
  Widget _carousel(
    List<PlaceCatalogItem> items,
    PlaceGroupConfig config,
    String storeKey,
    String storeName,
    String? phone,
  ) {
    final count = items.length > _carouselLimit ? _carouselLimit : items.length;
    return SizedBox(
      // Altura fixa: a lista horizontal precisa de limite vertical.
      height: AppAppearance.layoutSize270,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: count,
        itemBuilder: (context, i) => Padding(
          padding: EdgeInsets.only(
            left: i == AppAppearance.spacing0
                ? AppAppearance.spacing0
                : AppAppearance.spacing10,
          ),
          child: SizedBox(
            width: AppAppearance.layoutSize152,
            child: _carouselCard(items[i], config, storeKey, storeName, phone),
          ),
        ),
      ),
    );
  }

  Widget _grid(
    List<PlaceCatalogItem> items,
    PlaceGroupConfig config,
    String storeKey,
    String storeName,
    String? phone,
  ) => GridView.builder(
    shrinkWrap: true,
    physics: const NeverScrollableScrollPhysics(),
    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
      maxCrossAxisExtent: 240,
      mainAxisExtent: _categoryGridItemExtent,
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
    ),
    itemCount: items.length,
    itemBuilder: (context, index) =>
        _productCard(context, items[index], config, storeKey, storeName, phone),
  );

  /// Mantem a ordem das categorias do cardapio agrupando os itens.
  static List<MapEntry<String, List<PlaceCatalogItem>>> _byCategory(
    List<PlaceCatalogItem> catalog,
  ) {
    final groups = <String, List<PlaceCatalogItem>>{};
    for (final item in catalog) {
      groups.putIfAbsent(item.category, () => []).add(item);
    }
    return groups.entries.toList();
  }

  Widget _productCard(
    BuildContext context,
    PlaceCatalogItem item,
    PlaceGroupConfig config,
    String storeKey,
    String storeName,
    String? phone,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: AppAppearance.paletteWhite,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        border: Border.all(color: AppAppearance.borderSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _productImage(item, config),
          Padding(
            // Card de meia tela: padding e fontes menores que na coluna
            // unica, sem esconder nome, preco ou botao.
            padding: const EdgeInsets.fromLTRB(
              AppAppearance.spacing12,
              AppAppearance.spacing10,
              AppAppearance.spacing12,
              AppAppearance.spacing12,
            ),
            // spaceBetween: quando a linha estica o card para a altura do
            // par, os textos colam na foto e o botao vai para a base.
            // Sem Spacer/flex aqui: o passe intrinsico do IntrinsicHeight
            // mede o card com altura ilimitada e um flex quebraria o layout.
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.name,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeBody,
                        fontWeight: AppAppearance.fontWeightExtraBold,
                        height: AppAppearance.layoutSize1_25,
                      ),
                    ),
                    if (item.description.isNotEmpty) ...[
                      const SizedBox(height: AppAppearance.layoutSize3),
                      Text(
                        item.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: AppAppearance.fontSizeCaption,
                          color: PlaceDetailColors.muted,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppAppearance.layoutSize6),
                    if (item.price.isNotEmpty)
                      Text(
                        item.price,
                        style: const TextStyle(
                          fontSize: AppAppearance.fontSizeLarge,
                          fontWeight: AppAppearance.fontWeightBlack,
                          color: _PharmacyColors.primary,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: AppAppearance.layoutSize8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () =>
                        _openProduct(context, item, storeKey, storeName, phone),
                    style: AppAppearance.elevatedButtonStyle(
                      backgroundColor: _PharmacyColors.primary,
                      foregroundColor: AppAppearance.paletteWhite,
                      minimumSize: const Size.fromHeight(
                        AppAppearance.layoutSize48,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppAppearance.spacing8,
                        vertical: AppAppearance.spacing8,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.add_shopping_cart_rounded,
                          size: AppAppearance.layoutSize16,
                        ),
                        const SizedBox(width: AppAppearance.layoutSize6),
                        // Flexible: em card estreito o rotulo quebra em
                        // 2 linhas em vez de estourar o botao.
                        Flexible(
                          child: Text(
                            config.itemAction,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: AppAppearance.fontSizeCaption,
                              fontWeight: AppAppearance.fontWeightBold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Card estreito do carrossel: foto, nome em 2 linhas, preco e botao
  /// compacto ("Consultar") — 152px nao comporta o rotulo completo.
  Widget _carouselCard(
    PlaceCatalogItem item,
    PlaceGroupConfig config,
    String storeKey,
    String storeName,
    String? phone,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: AppAppearance.paletteWhite,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        border: Border.all(color: AppAppearance.borderSoft),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _productImage(item, config),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppAppearance.spacing10,
              AppAppearance.spacing8,
              AppAppearance.spacing10,
              AppAppearance.spacing10,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeBodyHalf,
                    fontWeight: AppAppearance.fontWeightExtraBold,
                    height: AppAppearance.layoutSize1_2,
                  ),
                ),
                if (item.description.isNotEmpty) ...[
                  const SizedBox(height: AppAppearance.layoutSize3),
                  Text(
                    item.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeCaptionSmall,
                      color: PlaceDetailColors.muted,
                    ),
                  ),
                ],
                const SizedBox(height: AppAppearance.layoutSize6),
                if (item.price.isNotEmpty)
                  Text(
                    item.price,
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeBodyCompact,
                      fontWeight: AppAppearance.fontWeightBlack,
                      color: _PharmacyColors.primary,
                    ),
                  ),
                const SizedBox(height: AppAppearance.layoutSize8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () =>
                        _openProduct(context, item, storeKey, storeName, phone),
                    style: AppAppearance.elevatedButtonStyle(
                      backgroundColor: _PharmacyColors.primary,
                      foregroundColor: AppAppearance.paletteWhite,
                      minimumSize: const Size.fromHeight(
                        AppAppearance.layoutSize48,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: AppAppearance.spacing6,
                        vertical: AppAppearance.spacing7,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.add_shopping_cart_rounded,
                          size: AppAppearance.layoutSize14,
                        ),
                        const SizedBox(width: AppAppearance.layoutSize4),
                        const Flexible(
                          child: Text(
                            _shortAction,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: AppAppearance.fontSizeCaptionSmall,
                              fontWeight: AppAppearance.fontWeightBold,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _productImage(PlaceCatalogItem item, PlaceGroupConfig config) =>
      ClipRRect(
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppAppearance.radiusLarge),
        ),
        child: AspectRatio(
          aspectRatio: config.imageAspectRatio,
          child: ColoredBox(
            color: BrandColors.surfaceLow,
            child: Padding(
              padding: const EdgeInsets.all(AppAppearance.spacing12),
              child: StorefrontProductImage(
                productName: item.name,
                category: item.category.isEmpty
                    ? config.catalogTitle
                    : item.category,
                imageUrl: item.image,
                fit: BoxFit.contain,
              ),
            ),
          ),
        ),
      );

  void _openProduct(
    BuildContext context,
    PlaceCatalogItem item,
    String storeKey,
    String storeName,
    String? storePhone,
  ) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => StoreProductPage(
          product: item,
          storeKey: storeKey,
          storeName: storeName,
          storePhone: storePhone,
          storeType: 'pharmacy',
        ),
      ),
    );
  }
}

class _PharmacyCategoryCatalogPage extends StatelessWidget {
  const _PharmacyCategoryCatalogPage({
    required this.category,
    required this.items,
    required this.itemBuilder,
  });

  final String category;
  final List<PlaceCatalogItem> items;
  final Widget Function(BuildContext context, PlaceCatalogItem item)
  itemBuilder;

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: BrandColors.background,
    appBar: AppBar(
      backgroundColor: BrandColors.surface,
      foregroundColor: PlaceDetailColors.ink,
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(category, maxLines: 1, overflow: TextOverflow.ellipsis),
          Text(
            '${items.length} produtos',
            style: const TextStyle(
              fontSize: AppAppearance.fontSizeSmall,
              fontWeight: AppAppearance.fontWeightMedium,
              color: PlaceDetailColors.muted,
            ),
          ),
        ],
      ),
    ),
    body: SafeArea(
      top: false,
      child: GridView.builder(
        padding: const EdgeInsets.all(AppAppearance.spacing16),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 240,
          mainAxisExtent: _PharmacyPlacePageState._categoryGridItemExtent,
          crossAxisSpacing: 12,
          mainAxisSpacing: 12,
        ),
        itemCount: items.length,
        itemBuilder: (context, index) => itemBuilder(context, items[index]),
      ),
    ),
  );
}
