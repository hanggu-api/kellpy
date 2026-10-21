import 'package:flutter/material.dart';

import '../services/maps_service.dart';
import 'group_place_page.dart';
import 'place_detail_scaffold.dart';
import 'place_group_config.dart';

/// Pagina de HOTEL (Parte 2): mesmo layout para todos os hoteis,
/// mudando so o banco.
class HotelPlacePage extends StatelessWidget {
  final PlacePrediction prediction;
  final TokenProvider? tokenProvider;
  final String? publicSlug;
  final void Function(double lat, double lng)? onRideHere;

  const HotelPlacePage({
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
      group: PlaceGroup.hotel,
      tokenProvider: tokenProvider,
      publicSlug: publicSlug,
      onRideHere: onRideHere,
      sectionBuilder: (profile, catalog, loading, catalogLoadFailed) {
        final config = PlaceGroupConfig.of(PlaceGroup.hotel);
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
            const SizedBox(height: 8),
            const Text(
              'Consulte quartos, valores e disponibilidade direto com o hotel.',
              style: TextStyle(fontSize: 13, color: PlaceDetailColors.muted),
            ),
          ],
        );
      },
    );
  }
}
