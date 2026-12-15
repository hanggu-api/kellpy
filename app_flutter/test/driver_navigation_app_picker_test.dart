import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/services/navigation_service.dart';
import 'package:flowai/widgets/driver_navigation_app_picker.dart';

void main() {
  testWidgets('shows brand icons and keeps picker controls above safe area', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1;
    tester.view.viewPadding = const FakeViewPadding(bottom: 24);
    addTearDown(tester.view.resetViewPadding);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showDriverNavigationAppPicker(
                  context: context,
                  apps: const [
                    NavigationApp.inApp,
                    NavigationApp.googleMaps,
                    NavigationApp.waze,
                    NavigationApp.appleMaps,
                  ],
                  showSaveAsDefault: true,
                  allowAskEveryTime: true,
                ),
                child: const Text('Abrir seletor'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir seletor'));
    await tester.pumpAndSettle();

    final imageAssets = tester.widgetList<Image>(find.byType(Image)).map((
      image,
    ) {
      expect(image.image, isA<AssetImage>());
      return (image.image as AssetImage).assetName;
    }).toSet();
    expect(
      imageAssets,
      containsAll([
        'assets/icon/icone2/rota.webp',
        'assets/icon/icone2/google-maps.webp',
        'assets/icon/icone2/waze.webp',
        'assets/icon/icone2/maps.webp',
      ]),
    );
    expect(find.byType(SvgPicture), findsNothing);
    expect(find.text('Salvar como padrão neste perfil'), findsOneWidget);
    expect(find.text('Perguntar a cada navegação'), findsOneWidget);
    expect(tester.takeException(), isNull);
    expect(
      tester.getRect(find.text('Salvar como padrão neste perfil')).bottom,
      lessThanOrEqualTo(676),
    );
  });
}
