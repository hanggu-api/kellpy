import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/maps_service.dart';
import 'group_place_page.dart';
import 'place_detail_scaffold.dart';
import 'place_group_config.dart';

/// Pagina de FARMACIA (Parte 2): mesmo layout para Farmacia A e B,
/// mudando so o banco (PlaceMenu por placeKey). Exibe o catalogo
/// agrupado por categoria com 2 cards por linha (so a farmacia usa
/// essa grade; Cardapio/Posto/Hotel continuam 1 por linha) e consulta
/// de disponibilidade no WhatsApp.
class PharmacyPlacePage extends StatelessWidget {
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
  Widget build(BuildContext context) {
    return GroupPlacePage(
      prediction: prediction,
      group: PlaceGroup.pharmacy,
      tokenProvider: tokenProvider,
      onRideHere: onRideHere,
      sectionBuilder: (profile, catalog, loading) =>
          _productsSection(profile, catalog, loading),
    );
  }

  Widget _productsSection(
      PlaceProfileData? profile, List<PlaceCatalogItem> catalog, bool loading) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final config = PlaceGroupConfig.of(PlaceGroup.pharmacy);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(config.catalogTitle,
            style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: PlaceDetailColors.ink)),
        const SizedBox(height: 8),
        const Text(
          'Consulte remedios e produtos direto com a farmacia no WhatsApp.',
          style:
              TextStyle(fontSize: 13, color: PlaceDetailColors.muted),
        ),
        if (catalog.isNotEmpty) ...[
          const SizedBox(height: 14),
          for (final group in _byCategory(catalog)) ...[
            Text(group.key,
                style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: PlaceDetailColors.ink)),
            const SizedBox(height: 10),
            // 2 cards por linha. IntrinsicHeight estica os dois lados para
            // a altura da linha, alinhando a base dos cards e o botao.
            for (final row in _pairs(group.value)) ...[
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final (j, item) in row.indexed)
                      Expanded(
                        child: Padding(
                          padding: EdgeInsets.only(
                              left: j == 0 ? 0 : 5, right: j == 0 ? 5 : 0),
                          child: _productCard(item, config, profile?.phone),
                        ),
                      ),
                    // Linha com card impar: vaga mantem o card na metade.
                    if (row.length == 1) const Expanded(child: SizedBox()),
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ],
      ],
    );
  }

  /// Mantem a ordem das categorias do cardapio agrupando os itens.
  static List<MapEntry<String, List<PlaceCatalogItem>>> _byCategory(
      List<PlaceCatalogItem> catalog) {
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
      PlaceCatalogItem item, PlaceGroupConfig config, String? phone) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: [
          BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 14,
              offset: const Offset(0, 4))
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ClipRRect(
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(18)),
            child: AspectRatio(
              aspectRatio: config.imageAspectRatio,
              child: item.image.isNotEmpty
                  ? Image.network(item.image,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => _noImage(config))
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
                    Text(item.name,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                            height: 1.25)),
                    if (item.description.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(item.description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12, color: PlaceDetailColors.muted)),
                    ],
                    const SizedBox(height: 6),
                    if (item.price.isNotEmpty)
                      Text(item.price,
                          style: const TextStyle(
                              fontSize: 17, fontWeight: FontWeight.w900)),
                  ],
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: phone?.isNotEmpty == true
                        ? () => launchUrl(
                            Uri.parse(
                                'https://wa.me/${phone!.replaceAll(RegExp(r'[^0-9]'), '')}?text=${Uri.encodeComponent('Ola! Quero consultar disponibilidade de ${item.name}')}'),
                            mode: LaunchMode.externalApplication)
                        : null,
                    style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 8)),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const FaIcon(FontAwesomeIcons.whatsapp, size: 14),
                        const SizedBox(width: 6),
                        // Flexible: em card estreito o rotulo quebra em
                        // 2 linhas em vez de estourar o botao.
                        Flexible(
                          child: Text(config.itemAction,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700)),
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
        child: Icon(config.itemIcon,
            size: 44, color: PlaceDetailColors.greenDark),
      );
}

