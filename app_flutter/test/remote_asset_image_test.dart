import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/widgets/remote_asset_image.dart';

void main() {
  test('bundles the map marker WebPs for local image fallback', () async {
    final car = await rootBundle.load('assets/map_markers/car.webp');
    final motorcycle = await rootBundle.load(
      'assets/map_markers/motorcycle.webp',
    );

    expect(car.lengthInBytes, greaterThan(0));
    expect(motorcycle.lengthInBytes, greaterThan(0));
  });

  testWidgets('uses the bundled WebP when the remote asset is unavailable', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RemoteAssetImage(assetPath: 'assets/icon/remedio.png'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is AssetImage &&
            (widget.image as AssetImage).assetName ==
                'assets/icon/remedio.webp',
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('can show remote-only images without loading a local asset', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RemoteAssetImage(
            assetPath: 'assets/icon/carro.webp',
            fallbackToLocal: false,
            errorBuilder: (_, _, _) => const Icon(
              Icons.broken_image_outlined,
              key: Key('remote-asset-error'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('remote-asset-error')), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is Image && widget.image is AssetImage,
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  group('remoteAppAssetUrl', () {
    test('maps raster assets to versioned WebP URLs', () {
      expect(
        remoteAppAssetUrl('assets/map_markers/car.png'),
        'https://velodireto-passageiro.pages.dev/app-assets/v1/map_markers/car.webp',
      );
      expect(
        remoteAppAssetUrl('assets/icon/apartamento.webp'),
        'https://velodireto-passageiro.pages.dev/app-assets/v1/icon/apartamento.webp',
      );
    });

    test('encodes filenames containing spaces and maps extensionless images', () {
      expect(
        remoteAppAssetUrl('assets/icon/entrega-de-alimentos (1).png'),
        'https://velodireto-passageiro.pages.dev/app-assets/v1/icon/entrega-de-alimentos%20(1).webp',
      );
      expect(
        remoteAppAssetUrl('assets/icon/smille'),
        'https://velodireto-passageiro.pages.dev/app-assets/v1/icon/smille.webp',
      );
    });

    test('rejects vector or non-assets paths', () {
      expect(
        () => remoteAppAssetUrl('assets/icon/vehicle_car_front.svg'),
        throwsArgumentError,
      );
      expect(() => remoteAppAssetUrl('../icon/car.png'), throwsArgumentError);
      expect(
        () => remoteAppAssetUrl('assets/icon/../car.png'),
        throwsArgumentError,
      );
      expect(
        () => remoteAppAssetUrl('assets/icon/unknown'),
        throwsArgumentError,
      );
    });
  });
}
