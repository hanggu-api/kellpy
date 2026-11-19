import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../services/provider_api.dart';
import 'driver_social_chat_page.dart';

class RideChatPushScreen extends StatefulWidget {
  const RideChatPushScreen({
    super.key,
    required this.serviceId,
    this.isClient = false,
    this.embedded = false,
    this.inlinePreview = false,
    this.onReply,
    this.onClose,
  });

  final String serviceId;
  final bool isClient;
  final bool embedded;
  final bool inlinePreview;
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
    return DriverSocialChatPage(
      api: _api,
      messagePath: '/services/$serviceId/chat/messages',
      mediaPath: '/services/$serviceId/chat/media',
      rideServiceId: serviceId,
      useRideChatLayout: widget.isClient,
      title: 'Chat da corrida',
      embedded: widget.embedded,
      inlinePreview: widget.inlinePreview,
      onReply: widget.onReply,
      onClose: widget.onClose,
    );
  }
}
