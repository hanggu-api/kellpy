import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';
import 'google_street_view_embed_native.dart'
    if (dart.library.js_interop) 'google_street_view_embed_web.dart'
    as platform;
import 'google_street_view_embed_url.dart';

class GoogleStreetViewEmbed extends StatelessWidget {
  const GoogleStreetViewEmbed({
    super.key,
    required this.latitude,
    required this.longitude,
    required this.unavailableMessage,
  });

  final double latitude;
  final double longitude;
  final String unavailableMessage;

  @override
  Widget build(BuildContext context) {
    late final Uri uri;
    try {
      uri = googleStreetViewEmbedUri(latitude, longitude);
    } on ArgumentError {
      return ColoredBox(
        color: AppAppearance.ridePickupPhotoFallback,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Text(unavailableMessage, textAlign: TextAlign.center),
          ),
        ),
      );
    }

    return platform.buildGoogleStreetViewEmbed(
      uri: uri,
      unavailableMessage: unavailableMessage,
    );
  }
}
