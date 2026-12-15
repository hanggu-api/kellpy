import 'dart:math' as math;

import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../services/app_image_cache_manager.dart';
import '../services/image_network_profile.dart';
import '../utils/image_variant_url.dart';

ImageProvider<Object> optimizedImageProvider(
  String source, {
  required ImageDecodeSize size,
  required BoxFit? fit,
  Map<String, String>? headers,
  double scale = 1,
  int? quality,
}) {
  final imageUrl = imageVariantUrl(
    source,
    size: size,
    fit: fit,
    quality: quality ?? ImageNetworkProfile.instance.imageQuality,
  );
  if (kIsWeb) {
    return ResizeImage.resizeIfNeeded(
      size.width,
      size.height,
      NetworkImage(imageUrl, scale: scale, headers: headers),
    );
  }
  return CachedNetworkImageProvider(
    imageUrl,
    cacheManager: AppImageCacheManager.instance,
    maxWidth: size.width,
    maxHeight: size.height,
    scale: scale,
    headers: headers,
  );
}

class OptimizedNetworkImage extends StatefulWidget {
  const OptimizedNetworkImage.network(
    this.src, {
    super.key,
    this.scale = 1,
    this.headers,
    this.loadingBuilder,
    this.errorBuilder,
    this.semanticLabel,
    this.excludeFromSemantics = false,
    this.width,
    this.height,
    this.color,
    this.opacity,
    this.colorBlendMode,
    this.fit,
    this.alignment = Alignment.center,
    this.repeat = ImageRepeat.noRepeat,
    this.centerSlice,
    this.matchTextDirection = false,
    this.gaplessPlayback = false,
    this.filterQuality = FilterQuality.medium,
    this.cacheWidth,
    this.cacheHeight,
    this.isAntiAlias = false,
  });

  final String src;
  final double scale;
  final Map<String, String>? headers;
  final ImageLoadingBuilder? loadingBuilder;
  final ImageErrorWidgetBuilder? errorBuilder;
  final String? semanticLabel;
  final bool excludeFromSemantics;
  final double? width;
  final double? height;
  final Color? color;
  final Animation<double>? opacity;
  final BlendMode? colorBlendMode;
  final BoxFit? fit;
  final AlignmentGeometry alignment;
  final ImageRepeat repeat;
  final Rect? centerSlice;
  final bool matchTextDirection;
  final bool gaplessPlayback;
  final FilterQuality filterQuality;
  final int? cacheWidth;
  final int? cacheHeight;
  final bool isAntiAlias;

  @override
  State<OptimizedNetworkImage> createState() => _OptimizedNetworkImageState();
}

class _OptimizedNetworkImageState extends State<OptimizedNetworkImage> {
  DateTime? _transferStartedAt;
  int _transferBytes = 0;

  @override
  void didUpdateWidget(covariant OptimizedNetworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.src != widget.src || oldWidget.headers != widget.headers) {
      _transferStartedAt = null;
      _transferBytes = 0;
    }
  }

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
      return Image(
        image: optimizedImageProvider(
          widget.src,
          size: size,
          fit: widget.fit,
          headers: widget.headers,
          scale: widget.scale,
        ),
        width: widget.width,
        height: widget.height,
        color: widget.color,
        opacity: widget.opacity,
        colorBlendMode: widget.colorBlendMode,
        fit: widget.fit,
        alignment: widget.alignment,
        repeat: widget.repeat,
        centerSlice: widget.centerSlice,
        matchTextDirection: widget.matchTextDirection,
        gaplessPlayback: widget.gaplessPlayback,
        filterQuality: widget.filterQuality,
        isAntiAlias: widget.isAntiAlias,
        semanticLabel: widget.semanticLabel,
        excludeFromSemantics: widget.excludeFromSemantics,
        loadingBuilder: _buildLoading,
        errorBuilder: widget.errorBuilder,
      );
    },
  );

  Widget _buildLoading(
    BuildContext context,
    Widget child,
    ImageChunkEvent? progress,
  ) {
    if (progress != null) {
      _transferStartedAt ??= DateTime.now();
      _transferBytes = math
          .max(_transferBytes, progress.cumulativeBytesLoaded)
          .toInt();
    } else if (_transferStartedAt case final startedAt?) {
      ImageNetworkProfile.instance.recordTransfer(
        bytes: _transferBytes,
        elapsed: DateTime.now().difference(startedAt),
      );
      _transferStartedAt = null;
      _transferBytes = 0;
    }
    return widget.loadingBuilder?.call(context, child, progress) ?? child;
  }
}
