import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('native ride radar marker assets decode and convert to PNG', () async {
    const assets = [
      'assets/icon/icone2/ride_radar_car.webp',
      'assets/icon/icone2/ride_radar_car_yellow.webp',
      'assets/icon/icone2/ride_radar_car_green.webp',
      'assets/icon/icone2/ride_radar_pedestrian.webp',
      'assets/icon/icone2/motorcycle.webp',
      'assets/icon/ride_radar_car.png',
    ];

    for (final asset in assets) {
      final assetData = await rootBundle.load(asset);
      final assetBytes = assetData.buffer.asUint8List(
        assetData.offsetInBytes,
        assetData.lengthInBytes,
      );
      final codec = await ui.instantiateImageCodec(
        assetBytes,
        targetWidth: 224,
        targetHeight: 448,
      );

      try {
        final image = (await codec.getNextFrame()).image;
        try {
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          expect(png, isNotNull, reason: asset);

          final pngBytes = png!.buffer.asUint8List(
            png.offsetInBytes,
            png.lengthInBytes,
          );
          final decodedPng = await ui.instantiateImageCodec(pngBytes);
          decodedPng.dispose();
        } finally {
          image.dispose();
        }
      } finally {
        codec.dispose();
      }
    }
  });
}
