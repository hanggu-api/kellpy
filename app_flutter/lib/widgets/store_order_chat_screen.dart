import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../modules/conversation/conversation_data_source.dart';
import '../providers/auth_provider.dart';
import '../screens/shared/conversation_screen.dart';
import '../services/store_service.dart';

class StoreOrderChatScreen extends StatelessWidget {
  const StoreOrderChatScreen({
    super.key,
    required this.service,
    required this.orderId,
    required this.channel,
    required this.title,
    this.subtitle = 'Conversa do pedido',
  });

  final StoreService service;
  final String orderId;
  final String channel;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => ConversationScreen(
    dataSource: StoreOrderConversationDataSource(
      service: service,
      orderId: orderId,
      channel: channel,
    ),
    title: title,
    subtitle: subtitle,
    showPresence: false,
    rideServiceId: null,
    conversationKeyPrefix: 'store-order-chat',
    refreshInterval: const Duration(seconds: 5),
    onClose: () => Navigator.of(context).maybePop(),
  );
}

class StoreOrderChatRoutePage extends StatefulWidget {
  const StoreOrderChatRoutePage({
    super.key,
    required this.orderId,
    required this.channel,
  });

  final String orderId;
  final String channel;

  @override
  State<StoreOrderChatRoutePage> createState() =>
      _StoreOrderChatRoutePageState();
}

class _StoreOrderChatRoutePageState extends State<StoreOrderChatRoutePage> {
  late final StoreService _service;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    _service = StoreService(tokenProvider: () => auth.token);
  }

  @override
  void dispose() {
    _service.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => StoreOrderChatScreen(
    service: _service,
    orderId: widget.orderId,
    channel: widget.channel,
    title: widget.channel.toUpperCase() == 'COURIER'
        ? 'Conversa com o entregador'
        : 'Conversa com a loja',
  );
}
