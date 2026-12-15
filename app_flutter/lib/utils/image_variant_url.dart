import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../constants/api_config.dart';

const _imageVariantWidths = [96, 128, 160, 240, 320, 480, 640, 960, 1280, 1600];

class ImageDecodeSize {
  const ImageDecodeSize({required this.width, this.height});

  final int width;
  final int? height;
}

ImageDecodeSize imageDecodeSize({
  required BoxConstraints constraints,
  required double devicePixelRatio,
  double? width,
  double? height,
  int? cacheWidth,
  int? cacheHeight,
}) {
  final logicalWidth =
      _finiteDimension(width) ?? _finiteDimension(constraints.maxWidth) ?? 320;
  final logicalHeight =
      _finiteDimension(height) ?? _finiteDimension(constraints.maxHeight);
  final resolvedWidth = _bucketImageWidth(
    _boundedPixelDimension(logicalWidth, devicePixelRatio, cacheWidth),
  );
  final resolvedHeight = logicalHeight == null
      ? null
      : _bucketImageWidth(
          _boundedPixelDimension(logicalHeight, devicePixelRatio, cacheHeight),
        );

  return ImageDecodeSize(width: resolvedWidth, height: resolvedHeight);
}

String imageVariantFit(BoxFit? fit) => switch (fit) {
  BoxFit.cover => 'cover',
  BoxFit.contain => 'contain',
  _ => 'scale-down',
};

String imageVariantUrl(
  String source, {
  required ImageDecodeSize size,
  required BoxFit? fit,
  required int quality,
}) {
  final parsed = Uri.tryParse(source.trim());
  if (parsed == null) return source;

  final apiBase = Uri.parse(ApiConfig.baseUrl);
  final uri = parsed.hasScheme ? parsed : apiBase.resolveUri(parsed);
  if ((uri.scheme != 'https' && uri.scheme != 'http') ||
      uri.host.isEmpty ||
      uri.origin != apiBase.origin ||
      !_isWorkerImagePath(uri.path, apiBase.path)) {
    return uri.toString();
  }

  final parameters = Map<String, String>.from(uri.queryParameters)
    ..['w'] = '${size.width}'
    ..['q'] = '$quality'
    ..['fit'] = imageVariantFit(fit);
  if (size.height == null) {
    parameters.remove('h');
  } else {
    parameters['h'] = '${size.height}';
  }
  return uri.replace(queryParameters: parameters).toString();
}

int _bucketImageWidth(int pixels) {
  final safePixels = pixels.clamp(1, _imageVariantWidths.last);
  return _imageVariantWidths.firstWhere(
    (width) => width >= safePixels,
    orElse: () => _imageVariantWidths.last,
  );
}

int _boundedPixelDimension(
  double logicalPixels,
  double devicePixelRatio,
  int? cachePixels,
) {
  final target = (logicalPixels * devicePixelRatio * 1.25).ceil();
  return cachePixels == null ? target : math.min(target, cachePixels).toInt();
}

double? _finiteDimension(double? value) =>
    value != null && value.isFinite && value > 0 ? value : null;

bool _isWorkerImagePath(String path, String apiPath) {
  final normalizedApiPath = apiPath.replaceFirst(RegExp(r'/+$'), '');
  final routePath =
      normalizedApiPath.isNotEmpty && path.startsWith('$normalizedApiPath/')
      ? path.substring(normalizedApiPath.length)
      : path;
  return RegExp(
    r'^/(?:app-assets/v1/(?:[A-Za-z0-9._-]+/)*[A-Za-z0-9._-]+|store-images/[0-9a-f-]{36}|store-category-images/[0-9a-f-]{36}|store-media/[0-9a-f-]{36})$',
    caseSensitive: false,
  ).hasMatch(routePath);
}
