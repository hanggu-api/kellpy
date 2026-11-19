import 'package:flutter/material.dart';

import '../utils/app_logger.dart';

const String _remoteAssetHost = 'velodireto-passageiro.pages.dev';
const Set<String> _extensionlessAssetPaths = {
  'assets/icon/smille',
  'assets/icon/vittafarma',
};

String remoteAppAssetUrl(String assetPath) {
  if (!assetPath.startsWith('assets/')) {
    throw ArgumentError.value(
      assetPath,
      'assetPath',
      'Expected an assets/ path',
    );
  }

  final segments = assetPath.substring('assets/'.length).split('/');
  if (segments.any(
    (segment) => segment.isEmpty || segment == '.' || segment == '..',
  )) {
    throw ArgumentError.value(assetPath, 'assetPath', 'Invalid asset path');
  }

  final filename = segments.removeLast();
  final extensionIndex = filename.lastIndexOf('.');
  if (extensionIndex >= 0) {
    final extension = filename.substring(extensionIndex).toLowerCase();
    if (!const {'.png', '.jpg', '.jpeg', '.webp'}.contains(extension)) {
      throw ArgumentError.value(
        assetPath,
        'assetPath',
        'Only raster image paths can be served remotely',
      );
    }
    segments.add(
      extension == '.webp'
          ? filename
          : '${filename.substring(0, extensionIndex)}.webp',
    );
  } else {
    if (!_extensionlessAssetPaths.contains(assetPath)) {
      throw ArgumentError.value(
        assetPath,
        'assetPath',
        'An extensionless image must be explicitly registered',
      );
    }
    segments.add('$filename.webp');
  }

  return Uri.https(
    _remoteAssetHost,
    '/app-assets/v1/${segments.join('/')}',
  ).toString();
}

String _localWebpAssetPath(String assetPath) {
  final pathSegments = Uri.parse(remoteAppAssetUrl(assetPath)).pathSegments;
  return 'assets/${pathSegments.skip(2).join('/')}';
}

class RemoteAssetImage extends StatelessWidget {
  const RemoteAssetImage({
    super.key,
    required this.assetPath,
    this.width,
    this.height,
    this.fit,
    this.alignment = Alignment.center,
    this.color,
    this.colorBlendMode,
    this.excludeFromSemantics = false,
    this.semanticLabel,
    this.errorBuilder,
    this.fallbackToLocal = true,
  });

  final String assetPath;
  final double? width;
  final double? height;
  final BoxFit? fit;
  final AlignmentGeometry alignment;
  final Color? color;
  final BlendMode? colorBlendMode;
  final bool excludeFromSemantics;
  final String? semanticLabel;
  final ImageErrorWidgetBuilder? errorBuilder;
  final bool fallbackToLocal;

  @override
  Widget build(BuildContext context) {
    final remoteUrl = remoteAppAssetUrl(assetPath);
    return Image.network(
      remoteUrl,
      width: width,
      height: height,
      fit: fit,
      alignment: alignment,
      color: color,
      colorBlendMode: colorBlendMode,
      excludeFromSemantics: excludeFromSemantics,
      semanticLabel: semanticLabel,
      errorBuilder: (context, error, stackTrace) {
        AppLogger.warn(
          'RemoteAssetImage',
          'Falha ao carregar $remoteUrl',
          error: error,
          stack: stackTrace,
        );
        if (!fallbackToLocal) {
          return errorBuilder?.call(context, error, stackTrace) ??
              const Icon(Icons.broken_image_outlined);
        }
        return Image.asset(
          _localWebpAssetPath(assetPath),
          width: width,
          height: height,
          fit: fit,
          alignment: alignment,
          color: color,
          colorBlendMode: colorBlendMode,
          excludeFromSemantics: excludeFromSemantics,
          semanticLabel: semanticLabel,
          errorBuilder: (context, localError, localStackTrace) =>
              errorBuilder?.call(context, localError, localStackTrace) ??
              const Icon(Icons.broken_image_outlined),
        );
      },
    );
  }
}
