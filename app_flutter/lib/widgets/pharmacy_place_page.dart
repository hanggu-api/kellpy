import 'package:flutter/material.dart';

import '../services/maps_service.dart';
import 'group_place_page.dart';
import 'place_detail_scaffold.dart';
import 'place_group_config.dart';

/// Pagina de FARMACIA (Parte 2): mesmo layout para Farmacia A e B,
/// mudando so o banco (Pharmacy + PharmacyStock).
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
      sectionBuilder: (profile, catalog, loading) {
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
          ],
        );
      },
    );
  }
}
