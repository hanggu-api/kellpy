import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

Widget buildGoogleStreetViewEmbed({
  required Uri uri,
  required String unavailableMessage,
}) => _GoogleStreetViewEmbedWeb(uri: uri);

class _GoogleStreetViewEmbedWeb extends StatefulWidget {
  const _GoogleStreetViewEmbedWeb({required this.uri});

  final Uri uri;

  @override
  State<_GoogleStreetViewEmbedWeb> createState() =>
      _GoogleStreetViewEmbedWebState();
}

class _GoogleStreetViewEmbedWebState extends State<_GoogleStreetViewEmbedWeb> {
  static int _nextViewId = 0;

  late final String _viewType;
  late final web.HTMLIFrameElement _frame;

  @override
  void initState() {
    super.initState();
    _viewType = 'google-street-view-${_nextViewId++}';
    _frame = web.HTMLIFrameElement()
      ..src = widget.uri.toString()
      ..title = 'Street View do ponto de embarque'
      ..setAttribute('loading', 'lazy')
      ..setAttribute('allowfullscreen', 'true')
      ..style.border = '0'
      ..style.display = 'block'
      ..style.height = '100%'
      ..style.width = '100%';
    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int viewId) => _frame,
    );
  }

  @override
  void didUpdateWidget(covariant _GoogleStreetViewEmbedWeb oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.uri != widget.uri) _frame.src = widget.uri.toString();
  }

  @override
  void dispose() {
    _frame.remove();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView(viewType: _viewType);
}
