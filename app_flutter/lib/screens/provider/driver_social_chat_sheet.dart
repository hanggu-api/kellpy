import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../screens/shared/conversation_screen.dart';
import '../../services/provider_api.dart';

class DriverSocialChatRoutePage extends StatefulWidget {
  const DriverSocialChatRoutePage({
    super.key,
    required this.conversationId,
    required this.isGroup,
    this.title,
    this.counterpartProviderId,
    this.counterpartAvatarUrl,
    this.returnToNetworkOnBack = true,
  });

  final String conversationId;
  final bool isGroup;
  final String? title;
  final String? counterpartProviderId;
  final String? counterpartAvatarUrl;
  final bool returnToNetworkOnBack;

  @override
  State<DriverSocialChatRoutePage> createState() =>
      _DriverSocialChatRoutePageState();
}

class _DriverSocialChatRoutePageState extends State<DriverSocialChatRoutePage> {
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

  void _close() {
    if (widget.returnToNetworkOnBack || !context.canPop()) {
      context.go('/provider/network');
    } else {
      context.pop();
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !widget.returnToNetworkOnBack && context.canPop(),
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && mounted) context.go('/provider/network');
    },
    child: ConversationScreen(
      api: _api,
      messagePath: widget.isGroup
          ? '/driver-network/groups/${widget.conversationId}/messages'
          : '/driver-network/conversations/${widget.conversationId}/messages',
      mediaPath: '/driver-network/media',
      title:
          widget.title ?? (widget.isGroup ? 'Grupo de motoristas' : 'Conversa'),
      avatarUrl: widget.counterpartAvatarUrl,
      avatarSeed: widget.counterpartProviderId,
      rideServiceId: null,
      presencePath: widget.isGroup ? null : '/driver-network/presence',
      presenceTargetId: widget.counterpartProviderId,
      showPresence: !widget.isGroup,
      onClose: _close,
      conversationKeyPrefix: widget.isGroup
          ? 'driver-social-group-chat'
          : 'driver-social-chat',
    ),
  );
}
