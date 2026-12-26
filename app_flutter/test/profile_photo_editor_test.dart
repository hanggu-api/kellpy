import 'dart:typed_data';

import 'package:flowai/modules/media/profile_photo_editor.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;

void main() {
  testWidgets('confirms a square JPEG avatar crop', (tester) async {
    final input = Uint8List.fromList(
      img.encodeJpg(img.Image(width: 640, height: 480)),
    );
    final result = <Uint8List?>[null];

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result[0] = await Navigator.of(context).push<Uint8List>(
                    MaterialPageRoute(
                      builder: (_) => ProfilePhotoCropPage(imageBytes: input),
                    ),
                  );
                },
                child: const Text('Abrir editor'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir editor'));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ajustar foto'), findsOneWidget);
    await tester.tap(find.text('Usar foto'));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();

    expect(
      find.text('Não foi possível preparar a foto. Tente novamente.'),
      findsNothing,
    );
    expect(result.single, isNotNull);
    final decoded = img.decodeImage(result.single!);
    expect(decoded?.width, 512);
    expect(decoded?.height, 512);
  });

  testWidgets('dragging the crop changes the selected part of the photo', (
    tester,
  ) async {
    final source = img.Image(width: 640, height: 480);
    img.fillRect(
      source,
      x1: 0,
      y1: 0,
      x2: 299,
      y2: 479,
      color: img.ColorRgb8(255, 0, 0),
    );
    img.fillRect(
      source,
      x1: 300,
      y1: 0,
      x2: 339,
      y2: 479,
      color: img.ColorRgb8(0, 255, 0),
    );
    img.fillRect(
      source,
      x1: 340,
      y1: 0,
      x2: 639,
      y2: 479,
      color: img.ColorRgb8(0, 0, 255),
    );
    final input = Uint8List.fromList(img.encodeJpg(source, quality: 100));
    final result = <Uint8List?>[null];

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () async {
                  result[0] = await Navigator.of(context).push<Uint8List>(
                    MaterialPageRoute(
                      builder: (_) => ProfilePhotoCropPage(imageBytes: input),
                    ),
                  );
                },
                child: const Text('Abrir editor'),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Abrir editor'));
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();
    await tester.drag(find.byType(InteractiveViewer), const Offset(80, 0));
    await tester.pump(const Duration(milliseconds: 16));
    await tester.tap(find.text('Usar foto'));
    await tester.pump();
    for (var attempt = 0; result.single == null && attempt < 50; attempt++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }

    expect(result.single, isNotNull);
    final center = img.decodeImage(result.single!)!.getPixel(256, 256);
    expect(center.r, greaterThan(150));
    expect(center.b, lessThan(100));
  });
}
