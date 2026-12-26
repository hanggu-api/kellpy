import 'package:flutter/material.dart';

import '../utils/image_variant_url.dart';
import 'optimized_network_image.dart';

class ProgressiveNetworkImage extends StatefulWidget {
  const ProgressiveNetworkImage({
    super.key,
    required this.imageUrl,
    required this.placeholder,
    this.errorPlaceholder,
    this.width,
    this.height,
    this.fit = BoxFit.cover,
    this.cacheWidth,
    this.duration = const Duration(milliseconds: 220),
    this.semanticLabel,
  });

  final String imageUrl;
  final Widget placeholder;
  final Widget? errorPlaceholder;
  final double? width;
  final double? height;
  final BoxFit fit;
  final int? cacheWidth;
  final Duration duration;
  final String? semanticLabel;

  @override
  State<ProgressiveNetworkImage> createState() =>
      _ProgressiveNetworkImageState();
}

class _ProgressiveNetworkImageState extends State<ProgressiveNetworkImage> {
  bool _loaded = false;
  bool _loadTransitionScheduled = false;
  int _imageVersion = 0;

  @override
  void didUpdateWidget(covariant ProgressiveNetworkImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) {
      _imageVersion++;
      _loaded = false;
      _loadTransitionScheduled = false;
    }
  }

  void _showImage(int imageVersion) {
    if (imageVersion != _imageVersion || _loaded || _loadTransitionScheduled) {
      return;
    }
    _loadTransitionScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || imageVersion != _imageVersion) return;
      _loadTransitionScheduled = false;
      if (!_loaded) setState(() => _loaded = true);
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = imageDecodeSize(
          constraints: constraints,
          devicePixelRatio: MediaQuery.devicePixelRatioOf(context),
          width: widget.width,
          height: widget.height,
          cacheWidth: widget.cacheWidth,
        );
        final imageVersion = _imageVersion;
        return Stack(
          fit: StackFit.expand,
          children: [
            widget.placeholder,
            IgnorePointer(
              child: AnimatedOpacity(
                opacity: _loaded ? 1 : 0,
                duration: widget.duration,
                child: Image(
                  image: optimizedImageProvider(
                    widget.imageUrl,
                    size: size,
                    fit: widget.fit,
                  ),
                  fit: widget.fit,
                  width: widget.width,
                  height: widget.height,
                  semanticLabel: widget.semanticLabel,
                  frameBuilder: (context, child, frame, _) {
                    if (frame != null) _showImage(imageVersion);
                    return child;
                  },
                  errorBuilder: (_, _, _) {
                    _showImage(imageVersion);
                    return widget.errorPlaceholder ?? widget.placeholder;
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}
