import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:flowai/modules/media/captured_photo_processor.dart';

void main() {
  test(
    'resizes captured photos within bounds and preserves aspect ratio',
    () async {
      final source = img.Image(width: 1200, height: 600);
      final file = XFile.fromData(
        Uint8List.fromList(img.encodeJpg(source)),
        mimeType: 'image/jpeg',
        name: 'camera.jpg',
      );

      final processed = await CapturedPhotoProcessor.process(
        file,
        quality: 80,
        maxWidth: 512,
        maxHeight: 512,
      );
      final decoded = img.decodeImage(await processed.readAsBytes());

      expect(processed.mimeType, 'image/jpeg');
      expect(decoded?.width, 512);
      expect(decoded?.height, 256);
    },
  );

  test('returns the original file when no processing is requested', () async {
    final file = XFile.fromData(
      Uint8List.fromList([1, 2, 3]),
      mimeType: 'image/jpeg',
      name: 'camera.jpg',
    );

    expect(await CapturedPhotoProcessor.process(file), same(file));
  });
}
