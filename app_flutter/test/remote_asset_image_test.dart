import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/constants/api_config.dart';
import 'package:flowai/widgets/remote_asset_image.dart';

void main() {
  test('bundles migrated WebPs for local image fallback', () async {
    final car = await rootBundle.load('assets/map_markers/car.webp');
    final motorcycle = await rootBundle.load(
      'assets/map_markers/motorcycle.webp',
    );
    final mapsIcon = await rootBundle.load('assets/icon/icone2/maps.webp');
    final vehicleIcon = await rootBundle.load(
      'assets/icon/icone2/vehicle_car_front.webp',
    );
    final foodIcon = await rootBundle.load(
      'assets/icon/icone2/comida-rapida.webp',
    );

    expect(car.lengthInBytes, greaterThan(0));
    expect(motorcycle.lengthInBytes, greaterThan(0));
    expect(mapsIcon.lengthInBytes, greaterThan(0));
    expect(vehicleIcon.lengthInBytes, greaterThan(0));
    expect(foodIcon.lengthInBytes, greaterThan(0));
  });

  testWidgets(
    'uses the bundled raster asset when the remote asset is unavailable',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: RemoteAssetImage(
              assetPath: 'assets/icon/icone2/remedio.webp',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is Image &&
              widget.image is ResizeImage &&
              (widget.image as ResizeImage).imageProvider is AssetImage &&
              ((widget.image as ResizeImage).imageProvider as AssetImage)
                      .assetName ==
                  'assets/icon/icone2/remedio.webp',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('can show remote-only images without loading a local asset', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RemoteAssetImage(
            assetPath: 'assets/icon/icone2/carro.webp',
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

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Image &&
            widget.image is! AssetImage &&
            (widget.image is! ResizeImage ||
                (widget.image as ResizeImage).imageProvider is! AssetImage),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('falls back to the bundled SVG when the remote asset fails', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: RemoteSvgImage(
          assetPath: 'assets/fresh_buyer/category_fallbacks/burger.svg',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is SvgPicture && widget.bytesLoader is SvgAssetLoader,
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  group('remoteAppAssetUrl', () {
    test('preserves image extensions in public asset URLs', () {
      expect(
        remoteAppAssetUrl('assets/map_markers/car.png'),
        '${ApiConfig.baseUrl}/app-assets/v1/map_markers/car.png',
      );
      expect(
        remoteAppAssetUrl('assets/example/logo.jpg'),
        '${ApiConfig.baseUrl}/app-assets/v1/example/logo.jpg',
      );
      expect(
        remoteAppAssetUrl('assets/icon/icone2/apartamento.webp'),
        '${ApiConfig.baseUrl}/app-assets/v1/icon/icone2/apartamento.webp',
      );
      expect(
        remoteAppAssetUrl('assets/icon/icone2/vehicle_car_front.webp'),
        '${ApiConfig.baseUrl}/app-assets/v1/icon/icone2/vehicle_car_front.webp',
      );
      expect(
        remoteAppAssetUrl('assets/fresh_buyer/category_fallbacks/burger.svg'),
        '${ApiConfig.baseUrl}/app-assets/v1/fresh_buyer/category_fallbacks/burger.svg',
      );
      expect(
        remoteAppAssetUrl('assets/example/loading.gif'),
        '${ApiConfig.baseUrl}/app-assets/v1/example/loading.gif',
      );
    });

    test('encodes filenames and maps registered extensionless images', () {
      expect(
        remoteAppAssetUrl('assets/icon/icone2/entrega-de-alimentos (1).webp'),
        '${ApiConfig.baseUrl}/app-assets/v1/icon/icone2/entrega-de-alimentos%20(1).webp',
      );
      expect(
        remoteAppAssetUrl('assets/icon/icone2/smille'),
        '${ApiConfig.baseUrl}/app-assets/v1/icon/icone2/smille.webp',
      );
    });

    test('rejects unknown formats and non-assets paths', () {
      expect(
        () => remoteAppAssetUrl('assets/example/movie.mp4'),
        throwsArgumentError,
      );
      expect(() => remoteAppAssetUrl('../icon/car.png'), throwsArgumentError);
      expect(
        () => remoteAppAssetUrl('assets/icon/../car.png'),
        throwsArgumentError,
      );
      expect(
        () => remoteAppAssetUrl('assets/example/unknown'),
        throwsArgumentError,
      );
    });
  });
}
