import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/maps_service.dart';
import 'group_place_page.dart';
import 'place_detail_scaffold.dart';
import 'place_group_config.dart';

/// Pagina de FARMACIA (Parte 2): mesmo layout para Farmacia A e B,
/// mudando so o banco (PlaceMenu por placeKey). Exibe o catalogo
/// agrupado por categoria, com consulta de disponibilidade no WhatsApp.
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
            for (final item in group.value) ...[
              _productCard(item, config, profile?.phone),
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
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(item.name,
                    style: const TextStyle(
                        fontSize: 16, fontWeight: FontWeight.w800)),
                if (item.description.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(item.description,
                      style: const TextStyle(
                          fontSize: 13, color: PlaceDetailColors.muted)),
                ],
                const SizedBox(height: 8),
                if (item.price.isNotEmpty)
                  Text(item.price,
                      style: const TextStyle(
                          fontSize: 18, fontWeight: FontWeight.w900)),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: phone?.isNotEmpty == true
                        ? () => launchUrl(
                            Uri.parse(
                                'https://wa.me/${phone!.replaceAll(RegExp(r'[^0-9]'), '')}?text=${Uri.encodeComponent('Ola! Quero consultar disponibilidade de ${item.name}')}'),
                            mode: LaunchMode.externalApplication)
                        : null,
                    icon: const FaIcon(FontAwesomeIcons.whatsapp, size: 16),
                    label: Text(config.itemAction),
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

