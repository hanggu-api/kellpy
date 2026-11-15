import 'package:flutter/material.dart';

import '../services/maps_service.dart';
import '../theme/app_appearance.dart';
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
                fontSize: AppAppearance.fontSizeTitle,
                fontWeight: AppAppearance.fontWeightBlack,
                color: PlaceDetailColors.ink,
              ),
            ),
            const SizedBox(height: AppAppearance.layoutSize8),
            const Text(
              'Consulte quartos, valores e disponibilidade direto com o hotel.',
              style: TextStyle(
                fontSize: AppAppearance.fontSizeSmall,
                color: PlaceDetailColors.muted,
              ),
            ),
          ],
        );
      },
    );
  }
}
