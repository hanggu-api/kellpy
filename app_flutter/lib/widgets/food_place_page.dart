import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../services/maps_service.dart';
import 'group_place_page.dart';
import 'place_detail_scaffold.dart';
import 'place_group_config.dart';

/// Página de COMIDA (Parte 2): restaurante, lanchonete, padaria e outros
/// que vendem comida. Mesmo layout para todos, mudando só o banco
/// (PlaceMenu por placeKey).
class FoodPlacePage extends StatelessWidget {
  final PlacePrediction prediction;
  final TokenProvider? tokenProvider;
  final void Function(double lat, double lng)? onRideHere;

  const FoodPlacePage({
    super.key,
    required this.prediction,
    this.tokenProvider,
    this.onRideHere,
  });

  @override
  Widget build(BuildContext context) {
    return GroupPlacePage(
      prediction: prediction,
      group: PlaceGroup.food,
      tokenProvider: tokenProvider,
      onRideHere: onRideHere,
      sectionBuilder: (profile, catalog, loading) =>
          _menuSection(profile, catalog, loading),
    );
  }

  Widget _menuSection(
      PlaceProfileData? profile, List<PlaceCatalogItem> catalog, bool loading) {
    if (loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (catalog.isEmpty) return const SizedBox.shrink();
    final config = PlaceGroupConfig.of(PlaceGroup.food);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(config.catalogTitle,
            style: const TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w900,
                color: PlaceDetailColors.ink)),
        const SizedBox(height: 12),
        for (final item in catalog) ...[
          _dishCard(item, profile?.phone),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _dishCard(PlaceCatalogItem item, String? phone) {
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
          if (item.image.isNotEmpty)
            ClipRRect(
              borderRadius:
                  const BorderRadius.vertical(top: Radius.circular(18)),
              child: AspectRatio(
                aspectRatio: 1.2,
                child: Image.network(item.image,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const Icon(
                        Icons.restaurant_menu_rounded,
                        size: 48)),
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
                                'https://wa.me/${phone!.replaceAll(RegExp(r'[^0-9]'), '')}?text=${Uri.encodeComponent('Ola! Quero pedir ${item.name}')}'),
                            mode: LaunchMode.externalApplication)
                        : null,
                    icon:
                        const FaIcon(FontAwesomeIcons.whatsapp, size: 16),
                    label: const Text('Pedir'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
