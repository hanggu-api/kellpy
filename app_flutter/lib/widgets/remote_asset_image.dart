import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;

import '../constants/api_config.dart';
import '../services/app_image_cache_manager.dart';
import '../services/image_network_profile.dart';
import '../utils/app_logger.dart';
import '../utils/image_variant_url.dart';
import 'optimized_network_image.dart';

const Set<String> _extensionlessAssetPaths = {
  'assets/icon/icone2/smille',
  'assets/icon/icone2/vittafarma',
};

final http.Client _remoteSvgClient = _SvgStatusCheckingClient();

class _SvgStatusCheckingClient extends http.BaseClient {
  final http.Client _client = http.Client();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final response = await _client.send(request);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      await response.stream.drain<void>();
      throw http.ClientException(
        'SVG request failed with HTTP ${response.statusCode}',
        request.url,
      );
    }
    return response;
  }

  @override
  void close() => _client.close();
}

String _remoteAppAssetKey(String assetPath) {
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
    if (!const {
      '.png',
      '.jpg',
      '.jpeg',
      '.webp',
      '.svg',
      '.gif',
      '.avif',
    }.contains(extension)) {
      throw ArgumentError.value(
        assetPath,
        'assetPath',
        'Unsupported image format',
      );
    }
    segments.add(filename);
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

  return segments.join('/');
}

String remoteAppAssetUrl(String assetPath) {
  final key = _remoteAppAssetKey(assetPath);
  final encodedKey = key.split('/').map(Uri.encodeComponent).join('/');
  return '${ApiConfig.baseUrl}/app-assets/v1/$encodedKey';
}

String _localRemoteAssetPath(String assetPath) =>
    'assets/${_remoteAppAssetKey(assetPath)}';

Widget _localSvgFallback({
  required String assetPath,
  required double? width,
  required double? height,
  required BoxFit fit,
  required AlignmentGeometry alignment,
  required ColorFilter? colorFilter,
  required String? semanticsLabel,
}) => SvgPicture.asset(
  assetPath,
  width: width,
  height: height,
  fit: fit,
  alignment: alignment,
  colorFilter: colorFilter,
  semanticsLabel: semanticsLabel,
  errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
);

class RemoteSvgImage extends StatefulWidget {
  const RemoteSvgImage({
    super.key,
    required this.assetPath,
    this.width,
    this.height,
    this.fit = BoxFit.contain,
    this.alignment = Alignment.center,
    this.colorFilter,
    this.semanticsLabel,
    this.fallbackToLocal = true,
  });

  final String assetPath;
  final double? width;
  final double? height;
  final BoxFit fit;
  final AlignmentGeometry alignment;
  final ColorFilter? colorFilter;
  final String? semanticsLabel;
  final bool fallbackToLocal;

  @override
  State<RemoteSvgImage> createState() => _RemoteSvgImageState();
}

class _RemoteSvgImageState extends State<RemoteSvgImage> {
  String? _svg;
  Object? _error;
  bool _loading = true;
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    _loadRemoteSvg();
  }

  @override
  void didUpdateWidget(covariant RemoteSvgImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.assetPath != widget.assetPath) _loadRemoteSvg();
  }

  Future<void> _loadRemoteSvg() async {
    final generation = ++_loadGeneration;
    final remoteUrl = remoteAppAssetUrl(widget.assetPath);
    _svg = null;
    _error = null;
    _loading = true;

    try {
      late final String svg;
      if (kIsWeb) {
        final response = await _remoteSvgClient.get(Uri.parse(remoteUrl));
        final contentType = response.headers['content-type']
            ?.split(';')
            .first
            .trim()
            .toLowerCase();
        if (contentType != 'image/svg+xml') {
          throw FormatException('Unexpected SVG content type: $contentType');
        }
        svg = utf8.decode(response.bodyBytes);
      } else {
        final file = await AppImageCacheManager.instance.getSingleFile(
          remoteUrl,
        );
        svg = await file.readAsString();
        if (!RegExp(r'<svg(?:\s|>)', caseSensitive: false).hasMatch(svg)) {
          throw const FormatException('SVG response has no root element');
        }
      }
      if (svg.trim().isEmpty) {
        throw const FormatException('SVG response is empty');
      }
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _svg = svg;
        _loading = false;
      });
    } catch (error, stackTrace) {
      if (!mounted || generation != _loadGeneration) return;
      AppLogger.warn(
        'RemoteSvgImage',
        'Falha ao carregar $remoteUrl',
        error: error,
        stack: stackTrace,
      );
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Widget _errorFallback() => widget.fallbackToLocal
      ? _localSvgFallback(
          assetPath: widget.assetPath,
          width: widget.width,
          height: widget.height,
          fit: widget.fit,
          alignment: widget.alignment,
          colorFilter: widget.colorFilter,
          semanticsLabel: widget.semanticsLabel,
        )
      : const Icon(Icons.broken_image_outlined);

  @override
  Widget build(BuildContext context) {
    if (!widget.assetPath.toLowerCase().endsWith('.svg')) {
      throw ArgumentError.value(
        widget.assetPath,
        'assetPath',
        'Expected an SVG path',
      );
    }
    if (_error != null) return _errorFallback();
    if (_loading) {
      return widget.fallbackToLocal
          ? _localSvgFallback(
              assetPath: widget.assetPath,
              width: widget.width,
              height: widget.height,
              fit: widget.fit,
              alignment: widget.alignment,
              colorFilter: widget.colorFilter,
              semanticsLabel: widget.semanticsLabel,
            )
          : SizedBox(width: widget.width, height: widget.height);
    }
    return SvgPicture.string(
      _svg!,
      width: widget.width,
      height: widget.height,
      fit: widget.fit,
      alignment: widget.alignment,
      colorFilter: widget.colorFilter,
      semanticsLabel: widget.semanticsLabel,
      errorBuilder: (context, error, stackTrace) {
        AppLogger.warn(
          'RemoteSvgImage',
          'Falha ao interpretar o SVG remoto de ${widget.assetPath}',
          error: error,
          stack: stackTrace,
        );
        return _errorFallback();
      },
    );
  }
}

class RemoteAssetImage extends StatefulWidget {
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
    this.cacheWidth,
    this.cacheHeight,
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
  final int? cacheWidth;
  final int? cacheHeight;

  @override
  State<RemoteAssetImage> createState() => _RemoteAssetImageState();
}

class _RemoteAssetImageState extends State<RemoteAssetImage> {
  ImageProvider<Object>? _remoteImage;
  String? _remoteUrl;
  String? _loadKey;
  Object? _remoteError;
  StackTrace? _remoteStackTrace;
  bool _remoteReady = false;
  int _loadGeneration = 0;

  @override
  void didUpdateWidget(covariant RemoteAssetImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.assetPath != widget.assetPath ||
        oldWidget.cacheWidth != widget.cacheWidth ||
        oldWidget.cacheHeight != widget.cacheHeight ||
        oldWidget.width != widget.width ||
        oldWidget.height != widget.height ||
        oldWidget.fit != widget.fit) {
      _loadKey = null;
    }
  }

  void _loadRemoteImage(BuildContext context, ImageDecodeSize size) {
    final quality = ImageNetworkProfile.instance.imageQuality;
    final key =
        '${widget.assetPath}:${size.width}x${size.height}:${widget.fit}:$quality';
    if (_loadKey == key) return;

    _loadKey = key;
    final generation = ++_loadGeneration;
    _remoteUrl = remoteAppAssetUrl(widget.assetPath);
    final remoteImage = optimizedImageProvider(
      _remoteUrl!,
      size: size,
      fit: widget.fit,
      quality: quality,
    );
    _remoteImage = remoteImage;
    _remoteError = null;
    _remoteStackTrace = null;
    _remoteReady = false;
    unawaited(_precacheRemoteImage(remoteImage, context, generation));
  }

  Future<void> _precacheRemoteImage(
    ImageProvider<Object> remoteImage,
    BuildContext context,
    int generation,
  ) async {
    try {
      await precacheImage(
        remoteImage,
        context,
        onError: (error, stackTrace) {
          if (generation != _loadGeneration) return;
          _logRemoteFailure(_remoteUrl!, error, stackTrace);
          if (mounted) {
            setState(() {
              _remoteError = error;
              _remoteStackTrace = stackTrace;
            });
          }
        },
      );
    } catch (error, stackTrace) {
      if (generation != _loadGeneration) return;
      _logRemoteFailure(_remoteUrl!, error, stackTrace);
      if (mounted) {
        setState(() {
          _remoteError = error;
          _remoteStackTrace = stackTrace;
        });
      }
    }

    if (!mounted || generation != _loadGeneration || _remoteError != null) {
      return;
    }
    setState(() => _remoteReady = true);
  }

  void _logRemoteFailure(String url, Object error, StackTrace? stackTrace) {
    AppLogger.warn(
      'RemoteAssetImage',
      'Falha ao carregar $url',
      error: error,
      stack: stackTrace,
    );
  }

  Widget _localFallback(ImageDecodeSize size) => Image.asset(
    _localRemoteAssetPath(widget.assetPath),
    width: widget.width,
    height: widget.height,
    fit: widget.fit,
    alignment: widget.alignment,
    color: widget.color,
    colorBlendMode: widget.colorBlendMode,
    excludeFromSemantics: widget.excludeFromSemantics,
    semanticLabel: widget.semanticLabel,
    cacheWidth: size.width,
    cacheHeight: size.height,
    errorBuilder: (context, error, stackTrace) =>
        widget.errorBuilder?.call(context, error, stackTrace) ??
        const Icon(Icons.broken_image_outlined),
  );

  Widget _errorFallback(
    BuildContext context,
    Object error,
    StackTrace? stackTrace,
  ) =>
      widget.errorBuilder?.call(context, error, stackTrace) ??
      const Icon(Icons.broken_image_outlined);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final size = imageDecodeSize(
        constraints: constraints,
        devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
        width: widget.width,
        height: widget.height,
        cacheWidth: widget.cacheWidth,
        cacheHeight: widget.cacheHeight,
      );
      _loadRemoteImage(context, size);

      if (_remoteError case final error?) {
        return widget.fallbackToLocal
            ? _localFallback(size)
            : _errorFallback(context, error, _remoteStackTrace);
      }
      final image = _remoteImage;
      if (image == null || (!_remoteReady && widget.fallbackToLocal)) {
        if (widget.fallbackToLocal) return _localFallback(size);
        return SizedBox(width: widget.width, height: widget.height);
      }
      return Image(
        image: image,
        width: widget.width,
        height: widget.height,
        fit: widget.fit,
        alignment: widget.alignment,
        color: widget.color,
        colorBlendMode: widget.colorBlendMode,
        excludeFromSemantics: widget.excludeFromSemantics,
        semanticLabel: widget.semanticLabel,
        errorBuilder: (context, error, stackTrace) {
          _logRemoteFailure(_remoteUrl!, error, stackTrace);
          return widget.fallbackToLocal
              ? _localFallback(size)
              : _errorFallback(context, error, stackTrace);
        },
      );
    },
  );
}
