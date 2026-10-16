import 'package:flutter/material.dart';

import '../services/maps_service.dart';
import 'group_place_page.dart';
import 'place_detail_scaffold.dart';
import 'place_group_config.dart';
import 'storefront_pages.dart';

/// Pagina de FARMACIA (Parte 2), no estilo do app do Drogasil: o catalogo
/// e agrupado por conteudo e cada categoria vira um CARROSSEL horizontal
/// com os destaques (Higiene e Beleza, Mamae e Bebe, Cuidados com a
/// Pele...). "Ver todos" abre a grade completa (2 cards por linha) da
/// categoria; atalhos no topo pulam ate a secao. So a farmacia usa esse
/// layout; Cardapio/Posto/Hotel continuam 1 por linha.
class PharmacyPlacePage extends StatefulWidget {
  final PlacePrediction prediction;
  final TokenProvider? tokenProvider;
  final void Function(double lat, double lng)? onRideHere;

  const PharmacyPlacePage({
    super.key,
    required this.prediction,
    this.tokenProvider,
    this.onRideHere,
  });

  @override
  State<PharmacyPlacePage> createState() => _PharmacyPlacePageState();
}

class _PharmacyPlacePageState extends State<PharmacyPlacePage> {
  /// Destaques por carrossel. Nao temos ranking de vendas; usamos a
  /// ordem de extracao da pagina como ordem de destaque.
  static const int _carouselLimit = 12;

  /// Rotulo curto no card do carrossel.
  static const String _shortAction = 'Adicionar';

  /// Categorias abertas na grade completa ("Ver todos").
  final Set<String> _expanded = <String>{};

  /// Ancora de rolagem por categoria (atalhos do topo).
  final Map<String, GlobalKey> _sectionKeys = <String, GlobalKey>{};
  String _searchQuery = '';

  @override
  Widget build(BuildContext context) {
    return GroupPlacePage(
      prediction: widget.prediction,
      group: PlaceGroup.pharmacy,
      tokenProvider: widget.tokenProvider,
      onRideHere: widget.onRideHere,
      sectionBuilder: (profile, catalog, loading, catalogLoadFailed) =>
          _productsSection(profile, catalog, loading, catalogLoadFailed),
    );
  }

  Widget _productsSection(
    PlaceProfileData? profile,
    List<PlaceCatalogItem> catalog,
    bool loading,
    bool catalogLoadFailed,
  ) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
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
        TextField(
          onChanged: (value) => setState(() => _searchQuery = value),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: 'Buscar produtos',
            prefixIcon: const Icon(Icons.search_rounded),
            filled: true,
            fillColor: Colors.white,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: Color(0xFFDDDEE2)),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: Color(0xFFDDDEE2)),
            ),
          ),
        ),
        if (query.isNotEmpty) ...[
          const SizedBox(height: 14),
          if (matches.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 18),
              child: Text(
                'Nenhum produto encontrado.',
                style: TextStyle(color: PlaceDetailColors.muted),
              ),
            )
          else
            _grid(matches, config, storeKey, storeName, storePhone),
        ] else if (catalog.isNotEmpty) ...[
          const SizedBox(height: 14),
          _categoryShortcuts(categories),
          const SizedBox(height: 18),
          for (final (i, group) in categories.indexed) ...[
            _categorySection(
              group.key,
              group.value,
              config,
              storeKey,
              storeName,
              storePhone,
            ),
            if (i < categories.length - 1) const SizedBox(height: 22),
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

  /// Atalhos de categoria com miniatura circular e rótulo.
  Widget _categoryShortcuts(
    List<MapEntry<String, List<PlaceCatalogItem>>> categories,
  ) {
    return SizedBox(
      height: 90,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: categories.length,
        separatorBuilder: (_, _) => const SizedBox(width: 12),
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
            borderRadius: BorderRadius.circular(12),
            child: SizedBox(
              width: 88,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  CircleAvatar(
                    radius: 25,
                    backgroundColor: PlaceDetailColors.greenLight,
                    child: ClipOval(
                      child: image.isEmpty
                          ? Icon(
                              PlaceGroupConfig.of(PlaceGroup.pharmacy).itemIcon,
                              color: PlaceDetailColors.greenDark,
                            )
                          : Image.network(
                              image,
                              width: 50,
                              height: 50,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Icon(
                                PlaceGroupConfig.of(
                                  PlaceGroup.pharmacy,
                                ).itemIcon,
                                color: PlaceDetailColors.greenDark,
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: PlaceDetailColors.ink,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  /// Uma secao de categoria: titulo + carrossel de destaques (padrao
  /// Drogasil) ou, apos "Ver todos", a grade completa de 2 por linha.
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
    final expanded = _expanded.contains(name);
    return Column(
      key: key,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                name,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: PlaceDetailColors.ink,
                ),
              ),
            ),
            if (items.length > _carouselLimit)
              TextButton(
                onPressed: () => setState(() {
                  if (expanded) {
                    _expanded.remove(name);
                  } else {
                    _expanded.add(name);
                  }
                }),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 32),
                ),
                child: Text(
                  expanded ? 'Ver menos' : 'Ver todos (${items.length})',
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: PlaceDetailColors.ink,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (expanded)
          _grid(items, config, storeKey, storeName, phone)
        else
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
      height: 270,
      child: ListView.builder(
        scrollDirection: Axis.horizontal,
        itemCount: count,
        itemBuilder: (context, i) => Padding(
          padding: EdgeInsets.only(left: i == 0 ? 0 : 10),
          child: SizedBox(
            width: 152,
            child: _carouselCard(items[i], config, storeKey, storeName, phone),
          ),
        ),
      ),
    );
  }

  /// Grade completa da categoria (2 cards por linha), so no "Ver todos".
  /// ListView preguicosa: categorias com centenas de itens constroem so
  /// as linhas visiveis.
  Widget _grid(
    List<PlaceCatalogItem> items,
    PlaceGroupConfig config,
    String storeKey,
    String storeName,
    String? phone,
  ) {
    final rows = _pairs(items);
    return ListView.builder(
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemCount: rows.length,
      itemBuilder: (context, i) {
        final row = rows[i];
        // 2 cards por linha. IntrinsicHeight estica os dois lados para
        // a altura da linha, alinhando a base dos cards e o botao.
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (j, item) in row.indexed)
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(
                        left: j == 0 ? 0 : 5,
                        right: j == 0 ? 5 : 0,
                      ),
                      child: _productCard(
                        item,
                        config,
                        storeKey,
                        storeName,
                        phone,
                      ),
                    ),
                  ),
                // Linha com card impar: vaga mantem o card na metade.
                if (row.length == 1) const Expanded(child: SizedBox()),
              ],
            ),
          ),
        );
      },
    );
  }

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

  /// Fatia os itens em linhas de 2 cards (a ultima linha pode ter 1).
  static List<List<PlaceCatalogItem>> _pairs(List<PlaceCatalogItem> items) => [
    for (var i = 0; i < items.length; i += 2)
      items.sublist(i, i + 2 < items.length ? i + 2 : items.length),
  ];

  Widget _productCard(
    PlaceCatalogItem item,
    PlaceGroupConfig config,
    String storeKey,
    String storeName,
    String? phone,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            child: AspectRatio(
              aspectRatio: config.imageAspectRatio,
              child: item.image.isNotEmpty
                  ? Image.network(
                      item.image,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _noImage(config),
                    )
                  : _noImage(config),
            ),
          ),
          Padding(
            // Card de meia tela: padding e fontes menores que na coluna
            // unica, sem esconder nome, preco ou botao.
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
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
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        height: 1.25,
                      ),
                    ),
                    if (item.description.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        item.description,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: PlaceDetailColors.muted,
                        ),
                      ),
                    ],
                    const SizedBox(height: 6),
                    if (item.price.isNotEmpty)
                      Text(
                        item.price,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () =>
                        _openProduct(context, item, storeKey, storeName, phone),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.add_shopping_cart_rounded, size: 16),
                        const SizedBox(width: 6),
                        // Flexible: em card estreito o rotulo quebra em
                        // 2 linhas em vez de estourar o botao.
                        Flexible(
                          child: Text(
                            config.itemAction,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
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
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.05),
            blurRadius: 14,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
            child: AspectRatio(
              aspectRatio: config.imageAspectRatio,
              child: item.image.isNotEmpty
                  ? Image.network(
                      item.image,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _noImage(config),
                    )
                  : _noImage(config),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                  ),
                ),
                if (item.description.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    item.description,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      color: PlaceDetailColors.muted,
                    ),
                  ),
                ],
                const SizedBox(height: 6),
                if (item.price.isNotEmpty)
                  Text(
                    item.price,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () =>
                        _openProduct(context, item, storeKey, storeName, phone),
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 7,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.add_shopping_cart_rounded, size: 14),
                        const SizedBox(width: 4),
                        const Flexible(
                          child: Text(
                            _shortAction,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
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

  Widget _noImage(PlaceGroupConfig config) => Container(
    color: PlaceDetailColors.greenLight,
    alignment: Alignment.center,
    child: Icon(config.itemIcon, size: 44, color: PlaceDetailColors.greenDark),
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
        ),
      ),
    );
  }
}
