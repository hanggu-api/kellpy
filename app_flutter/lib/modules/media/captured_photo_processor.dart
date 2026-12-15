import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';

class CapturedPhotoProcessor {
  const CapturedPhotoProcessor._();

  static Future<XFile> process(
    XFile file, {
    int? quality,
    double? maxWidth,
    double? maxHeight,
  }) async {
    if (quality == null && maxWidth == null && maxHeight == null) return file;
    if (quality != null && (quality < 0 || quality > 100)) {
      throw ArgumentError.value(
        quality,
        'quality',
        'Must be between 0 and 100.',
      );
    }
    if (maxWidth != null && maxWidth <= 0) {
      throw ArgumentError.value(maxWidth, 'maxWidth', 'Must be positive.');
    }
    if (maxHeight != null && maxHeight <= 0) {
      throw ArgumentError.value(maxHeight, 'maxHeight', 'Must be positive.');
    }

    final bytes = await file.readAsBytes();
    final maxImageWidth = maxWidth;
    final maxImageHeight = maxHeight;
    final processedBytes = await Isolate.run(
      () => _encodeCapturedPhoto(
        bytes: bytes,
        quality: quality,
        maxWidth: maxImageWidth,
        maxHeight: maxImageHeight,
      ),
    );
    return XFile.fromData(
      processedBytes,
      mimeType: 'image/jpeg',
      name: 'capture.jpg',
      length: processedBytes.length,
    );
  }
}

Uint8List _encodeCapturedPhoto({
  required Uint8List bytes,
  int? quality,
  double? maxWidth,
  double? maxHeight,
}) {
  final image = img.decodeImage(bytes);
  if (image == null) {
    throw const FormatException('Não foi possível processar a foto capturada.');
  }
  final decoded = img.bakeOrientation(image);

  var scale = 1.0;
  if (maxWidth != null) {
    scale = math.min(scale, maxWidth / decoded.width);
  }
  if (maxHeight != null) {
    scale = math.min(scale, maxHeight / decoded.height);
  }
  final width = (decoded.width * scale).round().clamp(1, decoded.width).toInt();
  final height = (decoded.height * scale)
      .round()
      .clamp(1, decoded.height)
      .toInt();
  final resized = scale < 1
      ? img.copyResize(
          decoded,
          width: width,
          height: height,
          interpolation: img.Interpolation.average,
        )
      : decoded;
  final encoded = img.encodeJpg(resized, quality: quality ?? 90);
  if (encoded.isEmpty) {
    throw const FormatException('Não foi possível processar a foto capturada.');
  }
  return Uint8List.fromList(encoded);
}
