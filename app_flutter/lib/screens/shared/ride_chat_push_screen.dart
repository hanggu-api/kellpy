import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import 'conversation_screen.dart';
import '../../services/provider_api.dart';

class RideChatPushScreen extends StatefulWidget {
  const RideChatPushScreen({
    super.key,
    required this.serviceId,
    this.isClient = false,
    this.isRideInProgress = false,
    this.embedded = false,
    this.inlinePreview = false,
    this.compactInlinePreview = false,
    this.onReply,
    this.onClose,
  });

  final String serviceId;
  final bool isClient;
  final bool isRideInProgress;
  final bool embedded;
  final bool inlinePreview;
  final bool compactInlinePreview;
  final VoidCallback? onReply;
  final VoidCallback? onClose;

  @override
  State<RideChatPushScreen> createState() => _RideChatPushScreenState();
}

class _RideChatPushScreenState extends State<RideChatPushScreen> {
  late final ProviderApi _api;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    _api = ProviderApi(token: () => auth.token);
  }

  @override
  void dispose() {
    _api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final serviceId = widget.serviceId;
    return ConversationScreen(
      api: _api,
      messagePath: '/services/$serviceId/chat/messages',
      mediaPath: '/services/$serviceId/chat/media',
      rideServiceId: serviceId,
      isClient: widget.isClient,
      isRideInProgress: widget.isRideInProgress,
      title: 'Chat da corrida',
      embedded: widget.embedded,
      inlinePreview: widget.inlinePreview,
      compactInlinePreview: widget.compactInlinePreview,
      showPresence: !widget.inlinePreview,
      onReply: widget.onReply,
      onClose: widget.onClose,
    );
  }
}
