import 'package:flutter/material.dart';

import '../services/maps_service.dart';
import 'group_place_page.dart';
import 'place_detail_scaffold.dart';
import 'place_group_config.dart';
import 'storefront_pages.dart';

/// Página de COMIDA (Parte 2): restaurante, lanchonete, padaria e outros
/// que vendem comida. Mesmo layout para todos, mudando só o banco
/// (PlaceMenu por placeKey).
class FoodPlacePage extends StatelessWidget {
  final PlacePrediction prediction;
  final TokenProvider? tokenProvider;
  final String? publicSlug;
  final void Function(double lat, double lng)? onRideHere;

  const FoodPlacePage({
    super.key,
    required this.prediction,
    this.tokenProvider,
    this.publicSlug,
    this.onRideHere,
  });

  @override
  Widget build(BuildContext context) {
    return GroupPlacePage(
      prediction: prediction,
      group: PlaceGroup.food,
      tokenProvider: tokenProvider,
      publicSlug: publicSlug,
      onRideHere: onRideHere,
      sectionBuilder: (profile, catalog, loading, catalogLoadFailed) =>
          _menuSection(context, profile, catalog, loading, catalogLoadFailed),
    );
  }

  Widget _menuSection(
    BuildContext context,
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
        title: 'Não foi possível carregar o cardápio',
        message: 'Verifique sua conexão e tente novamente mais tarde.',
      );
    }
    if (catalog.isEmpty) {
      return const PlaceCatalogEmptyState(
        icon: Icons.restaurant_menu_rounded,
        title: 'Cardápio ainda não disponível',
        message:
            'Este estabelecimento ainda não cadastrou produtos para consulta pelo app.',
      );
    }
    final storeKey = profile?.placeId.isNotEmpty == true
        ? profile!.placeId
        : prediction.placeId;
    final storeName = profile?.name.isNotEmpty == true
        ? profile!.name
        : (prediction.mainText ?? prediction.description);
    final storePhone = profile?.social.whatsapp ?? profile?.phone;
    final config = PlaceGroupConfig.of(PlaceGroup.food);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          config.catalogTitle,
          style: const TextStyle(
            fontSize: 18,
            fontWeight: FontWeight.w900,
            color: PlaceDetailColors.ink,
          ),
        ),
        const SizedBox(height: 12),
        for (final item in catalog) ...[
          _dishCard(context, item, storeKey, storeName, storePhone),
          const SizedBox(height: 10),
        ],
      ],
    );
  }

  Widget _dishCard(
    BuildContext context,
    PlaceCatalogItem item,
    String storeKey,
    String storeName,
    String? storePhone,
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
          if (item.image.isNotEmpty)
            ClipRRect(
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(18),
              ),
              child: AspectRatio(
                aspectRatio: 1.2,
                child: Image.network(
                  item.image,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      const Icon(Icons.restaurant_menu_rounded, size: 48),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.name,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                if (item.description.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    item.description,
                    style: const TextStyle(
                      fontSize: 13,
                      color: PlaceDetailColors.muted,
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  item.price,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w900,
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => StoreProductPage(
                          product: item,
                          storeKey: storeKey,
                          storeName: storeName,
                          storePhone: storePhone,
                        ),
                      ),
                    ),
                    child: const Text('Adicionar à sacola'),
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
