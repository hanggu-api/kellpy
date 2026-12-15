import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';

import 'package:flowai/screens/provider/driver_story_image_editor.dart';

void main() {
  testWidgets('previews and composes a styled story image', (tester) async {
    final sourceBytes = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAYAAABytg0kAAAAEUlEQVR4nGMwTpv5'
      'H4QZYAwAScgIxZY+l5IAAAAASUVORK5CYII=',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: DriverStoryImageEditor(
          image: XFile.fromData(
            sourceBytes,
            name: 'source.png',
            mimeType: 'image/png',
          ),
          onPublish: (_) async {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Editar story'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('Clássica'), findsOneWidget);
    expect(find.text('Cor do texto'), findsOneWidget);
    expect(find.text('Sombra'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Boa viagem!');
    await tester.tap(find.text('Serifa'));
    await tester.tap(find.byTooltip('Cor do texto rosa'));
    await tester.tap(find.text('Fundo'));
    final publishedImage = await tester.runAsync(
      () => composeDriverStoryImage(
        imageBytes: sourceBytes,
        text: 'Boa viagem!',
        textStyle: const TextStyle(
          color: Color(0xFFFF4F8B),
          fontSize: 38,
          fontWeight: FontWeight.w700,
          height: 1.15,
          fontFamily: 'serif',
        ),
        textPosition: const Offset(0.5, 0.5),
        textHasBackground: true,
      ),
    );
    expect(publishedImage, isNotNull);
    final imageData = await tester.runAsync(() async {
      final codec = await ui.instantiateImageCodec(
        await publishedImage!.readAsBytes(),
      );
      final frame = await codec.getNextFrame();
      final pixels = await frame.image.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      final dimensions = (frame.image.width, frame.image.height, pixels);
      frame.image.dispose();
      codec.dispose();
      return dimensions;
    });
    expect(imageData, isNotNull);
    expect(imageData!.$1, 1080);
    expect(imageData.$2, 1920);
    final pixels = imageData.$3!;
    var changedPixelFound = false;
    for (var y = 880; y < 1040 && !changedPixelFound; y += 4) {
      for (var x = 440; x < 640; x += 4) {
        final offset = (y * imageData.$1 + x) * 4;
        if (pixels.getUint8(offset) != 0x33 ||
            pixels.getUint8(offset + 1) != 0x66 ||
            pixels.getUint8(offset + 2) != 0x99) {
          changedPixelFound = true;
          break;
        }
      }
    }
    expect(changedPixelFound, isTrue);
  });
}
