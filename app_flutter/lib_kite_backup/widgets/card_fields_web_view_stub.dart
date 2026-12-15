import 'package:flutter/widgets.dart';

class CardFieldsWebView extends StatelessWidget {
  const CardFieldsWebView({
    super.key,
    required this.html,
    required this.bridgeId,
    required this.onMessage,
  });

  final String html;
  final String bridgeId;
  final Future<bool> Function(String message) onMessage;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
