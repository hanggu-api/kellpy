import 'dart:convert';
import 'dart:js_interop';
import 'dart:ui_web' as ui_web;

import 'package:flutter/widgets.dart';
import 'package:web/web.dart' as web;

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
  late final web.HTMLIFrameElement _frame;
  late final String _viewType;
  late final JSFunction _messageListener;

  @override
  void initState() {
    super.initState();
    _viewType = 'mercado-pago-card-${identityHashCode(this)}';
    _frame = web.HTMLIFrameElement()
      ..srcdoc = widget.html.toJS
      ..title = 'Campos seguros do cartão Mercado Pago'
      ..style.border = '0'
      ..style.display = 'block'
      ..style.height = '100%'
      ..style.width = '100%';
    _messageListener = _handleMessage.toJS;
    web.window.addEventListener('message', _messageListener);
    ui_web.platformViewRegistry.registerViewFactory(
      _viewType,
      (int viewId) => _frame,
    );
  }

  void _handleMessage(web.Event event) async {
    final messageEvent = event as web.MessageEvent;
    if (messageEvent.origin != web.window.location.origin) return;
    if (messageEvent.source != _frame.contentWindow) return;
    final payload = messageEvent.data.dartify();
    if (payload is! String) return;
    final decoded = jsonDecode(payload);
    if (decoded is! Map) return;
    final message = decoded['message'];
    if (message is! String) return;
    await widget.onMessage(message);
  }

  @override
  void dispose() {
    web.window.removeEventListener('message', _messageListener);
    _frame.remove();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => HtmlElementView(viewType: _viewType);
}
