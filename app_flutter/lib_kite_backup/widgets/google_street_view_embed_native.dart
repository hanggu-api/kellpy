import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../theme/app_appearance.dart';

Widget buildGoogleStreetViewEmbed({
  required Uri uri,
  required String unavailableMessage,
}) => _GoogleStreetViewEmbedNative(
  uri: uri,
  unavailableMessage: unavailableMessage,
);

class _GoogleStreetViewEmbedNative extends StatefulWidget {
  const _GoogleStreetViewEmbedNative({
    required this.uri,
    required this.unavailableMessage,
  });

  final Uri uri;
  final String unavailableMessage;

  @override
  State<_GoogleStreetViewEmbedNative> createState() =>
      _GoogleStreetViewEmbedNativeState();
}

class _GoogleStreetViewEmbedNativeState
    extends State<_GoogleStreetViewEmbedNative> {
  late final WebViewController _controller;
  Timer? _loadTimeout;
  bool _loading = true;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(AppAppearance.paletteWhite)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) => _finishLoading(),
          onWebResourceError: (error) {
            if (error.isForMainFrame == true) _showFailure();
          },
        ),
      );
    unawaited(_load());
  }

  @override
  void didUpdateWidget(covariant _GoogleStreetViewEmbedNative oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uri != widget.uri) unawaited(_load());
  }

  Future<void> _load() async {
    _loadTimeout?.cancel();
    if (mounted) {
      setState(() {
        _loading = true;
        _failed = false;
      });
    }
    _loadTimeout = Timer(const Duration(seconds: 20), _showFailure);
    try {
      await _controller.loadHtmlString(
        _iframeDocument(widget.uri),
        baseUrl: widget.uri.origin,
      );
    } on Exception {
      _showFailure();
    }
  }

  String _iframeDocument(Uri uri) {
    final escapedUrl = htmlEscape.convert(uri.toString());
    return '''
<!doctype html>
<html>
  <head>
    <meta name="viewport" content="width=device-width, initial-scale=1">
    <style>
      html, body { width: 100%; height: 100%; margin: 0; overflow: hidden; }
      iframe { display: block; width: 100%; height: 100%; border: 0; }
    </style>
  </head>
  <body>
    <iframe
      title="Street View do ponto de embarque"
      loading="lazy"
      allowfullscreen
      src="$escapedUrl">
    </iframe>
  </body>
</html>
''';
  }

  void _finishLoading() {
    _loadTimeout?.cancel();
    if (!mounted) return;
    setState(() => _loading = false);
  }

  void _showFailure() {
    _loadTimeout?.cancel();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _failed = true;
    });
  }

  @override
  void dispose() {
    _loadTimeout?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      _buildWebViewWidget(),
      if (_loading)
        const ColoredBox(
          color: AppAppearance.ridePickupPhotoFallback,
          child: Center(child: CircularProgressIndicator()),
        ),
      if (_failed)
        ColoredBox(
          color: AppAppearance.ridePickupPhotoFallback,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(widget.unavailableMessage, textAlign: TextAlign.center),
                  const SizedBox(height: 8),
                  TextButton.icon(
                    onPressed: () => unawaited(_load()),
                    icon: const Icon(Icons.refresh),
                    label: const Text('Tentar novamente'),
                  ),
                ],
              ),
            ),
          ),
        ),
    ],
  );

  Widget _buildWebViewWidget() {
    final params = PlatformWebViewWidgetCreationParams(
      controller: _controller.platform,
      layoutDirection: TextDirection.ltr,
    );
    final webViewPlatform = WebViewPlatform.instance;
    if (webViewPlatform is AndroidWebViewPlatform) {
      // Street View uses WebGL; hybrid composition avoids SurfaceTexture gaps.
      return WebViewWidget.fromPlatformCreationParams(
        params:
            AndroidWebViewWidgetCreationParams.fromPlatformWebViewWidgetCreationParams(
              params,
              displayWithHybridComposition: true,
            ),
      );
    }
    return WebViewWidget.fromPlatformCreationParams(params: params);
  }
}
