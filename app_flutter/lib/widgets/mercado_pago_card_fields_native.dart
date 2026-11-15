import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'package:flowai/theme/app_appearance.dart';
import '../constants/api_config.dart';

class MercadoPagoCardFields extends StatefulWidget {
  const MercadoPagoCardFields({
    super.key,
    required this.html,
    required this.onMessage,
  });

  final String html;
  final Future<void> Function(String message) onMessage;

  @override
  State<MercadoPagoCardFields> createState() => _MercadoPagoCardFieldsState();
}

class _MercadoPagoCardFieldsState extends State<MercadoPagoCardFields> {
  late final WebViewController _controller;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(AppAppearance.paletteWhite)
      ..addJavaScriptChannel(
        'CardRegistration',
        onMessageReceived: (message) => widget.onMessage(message.message),
      )
      ..loadHtmlString(widget.html, baseUrl: '${ApiConfig.baseUrl}/');
  }

  @override
  Widget build(BuildContext context) => WebViewWidget(controller: _controller);
}
