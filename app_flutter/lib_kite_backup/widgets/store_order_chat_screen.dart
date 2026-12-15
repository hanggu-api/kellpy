import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../modules/conversation/conversation_data_source.dart';
import '../services/store_service.dart';
import '../theme/app_appearance.dart';

class StoreOrderChatScreen extends StatefulWidget {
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
  State<StoreOrderChatScreen> createState() => _StoreOrderChatScreenState();
}

class _StoreOrderChatScreenState extends State<StoreOrderChatScreen> {
  final _messageController = TextEditingController();
  late final ConversationDataSource _conversation;
  Timer? _refreshTimer;
  List<ConversationMessage> _messages = const [];
  bool _loading = true;
  bool _fetching = false;
  bool _sending = false;
  bool _canSend = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _conversation = StoreOrderConversationDataSource(
      service: widget.service,
      orderId: widget.orderId,
      channel: widget.channel,
    );
    unawaited(_load());
    _refreshTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(_load(quiet: true)),
    );
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _messageController.dispose();
    super.dispose();
  }

  Future<void> _load({bool quiet = false}) async {
    if (_fetching) return;
    _fetching = true;
    try {
      final conversation = await _conversation.load();
      if (!mounted) return;
      setState(() {
        _messages = conversation.messages;
        _canSend = conversation.canSend;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || quiet) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    } finally {
      _fetching = false;
    }
  }

  Future<void> _send() async {
    final body = _messageController.text.trim();
    if (!_canSend || _sending || body.isEmpty) return;
    setState(() => _sending = true);
    try {
      final message = await _conversation.sendText(body);
      if (!mounted) return;
      _messageController.clear();
      setState(() {
        if (!_messages.any((item) => item.id == message.id)) {
          _messages = [..._messages, message];
        }
      });
      await _load(quiet: true);
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível enviar a mensagem: $error')),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Widget _messageBubble(ConversationMessage message) {
    final time = message.createdAt == null
        ? null
        : DateFormat('HH:mm').format(message.createdAt!.toLocal());
    return Align(
      alignment: message.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth:
              MediaQuery.sizeOf(context).width *
              ConversationAppearance.chatImageMaxWidthFactor,
        ),
        child: Container(
          key: ValueKey('store-order-chat-message-${message.id}'),
          margin: ConversationAppearance.chatBubbleMargin,
          padding: const EdgeInsets.symmetric(
            horizontal: AppAppearance.spacing14,
            vertical: AppAppearance.spacing10,
          ),
          decoration: BoxDecoration(
            color: AppAppearance.colorFFF0F0F0,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(AppAppearance.radiusXLarge),
              topRight: const Radius.circular(AppAppearance.radiusXLarge),
              bottomLeft: Radius.circular(
                message.mine
                    ? AppAppearance.radiusXLarge
                    : AppAppearance.radiusTightest,
              ),
              bottomRight: Radius.circular(
                message.mine
                    ? AppAppearance.radiusTightest
                    : AppAppearance.radiusXLarge,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: message.mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              Text(
                message.body,
                style: const TextStyle(
                  color: AppAppearance.colorFF262626,
                  fontSize: AppAppearance.fontSizeBodyCompact,
                  height: 1.35,
                ),
              ),
              if (time != null) ...[
                const SizedBox(height: AppAppearance.spacing4),
                Text(
                  time,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: AppAppearance.colorFF737373,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _header() => Material(
    color: AppAppearance.surface,
    child: Container(
      key: const ValueKey('store-order-chat-header'),
      height: kToolbarHeight,
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppAppearance.colorFFEFEFEF)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Voltar',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back_rounded),
            constraints: ConversationAppearance.chatActionConstraints,
          ),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontSize: AppAppearance.fontSizeBodyLarge,
                    fontWeight: AppAppearance.fontWeightSemiBold,
                    color: AppAppearance.colorFF262626,
                  ),
                ),
                Text(
                  widget.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    fontSize: AppAppearance.fontSizeCaption,
                    color: AppAppearance.colorFF737373,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Atualizar conversa',
            onPressed: () => unawaited(_load()),
            icon: const Icon(Icons.refresh_rounded),
            constraints: ConversationAppearance.chatActionConstraints,
          ),
        ],
      ),
    ),
  );

  Widget _messagesArea() => Container(
    color: AppAppearance.surface,
    child: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null && _messages.isEmpty
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Padding(
                  padding: const EdgeInsets.all(AppAppearance.spacing24),
                  child: Text(_error!, textAlign: TextAlign.center),
                ),
                TextButton.icon(
                  onPressed: () => unawaited(_load()),
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Tentar novamente'),
                ),
              ],
            ),
          )
        : _messages.isEmpty
        ? const Center(child: Text('Envie a primeira mensagem.'))
        : ListView.builder(
            reverse: true,
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.symmetric(
              vertical: AppAppearance.spacing10,
              horizontal: AppAppearance.spacing4,
            ),
            itemCount: _messages.length,
            itemBuilder: (context, index) =>
                _messageBubble(_messages[_messages.length - index - 1]),
          ),
  );

  Widget _composer() => SafeArea(
    top: false,
    child: Container(
      key: const ValueKey('store-order-chat-composer'),
      decoration: const BoxDecoration(
        color: AppAppearance.surface,
        border: Border(top: BorderSide(color: AppAppearance.colorFFEFEFEF)),
      ),
      padding: const EdgeInsets.fromLTRB(
        AppAppearance.spacing8,
        AppAppearance.spacing6,
        AppAppearance.spacing8,
        AppAppearance.spacing6,
      ),
      child: Row(
        children: [
          Expanded(
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              decoration: BoxDecoration(
                color: AppAppearance.colorFFF3F3F3,
                borderRadius: BorderRadius.circular(
                  AppAppearance.radiusLargePlus,
                ),
              ),
              child: TextField(
                controller: _messageController,
                enabled: _canSend && !_sending,
                maxLength: 2000,
                minLines: 1,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                cursorColor: AppAppearance.foodPrimary,
                onSubmitted: (_) => unawaited(_send()),
                decoration: const InputDecoration(
                  hintText: 'Mensagem...',
                  border: InputBorder.none,
                  counterText: '',
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing16,
                    vertical: AppAppearance.spacing13,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: AppAppearance.spacing4),
          IconButton.filled(
            tooltip: 'Enviar mensagem',
            onPressed: _canSend && !_sending ? () => unawaited(_send()) : null,
            icon: _sending
                ? const SizedBox(
                    width: AppAppearance.layoutSize18,
                    height: AppAppearance.layoutSize18,
                    child: CircularProgressIndicator(
                      strokeWidth: AppAppearance.layoutSize2,
                      color: AppAppearance.paletteWhite,
                    ),
                  )
                : const Icon(
                    Icons.send_rounded,
                    size: AppAppearance.layoutSize19,
                  ),
            style: AppAppearance.iconButtonStyle(
              backgroundColor: AppAppearance.foodPrimary,
              foregroundColor: AppAppearance.paletteWhite,
              disabledBackgroundColor: AppAppearance.colorFF9BB9E8,
              shape: const CircleBorder(),
            ),
            constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppAppearance.surface,
    body: Column(
      children: [
        SafeArea(top: true, bottom: false, child: _header()),
        Expanded(child: _messagesArea()),
        if (!_canSend && !_loading)
          const Padding(
            padding: EdgeInsets.all(AppAppearance.spacing12),
            child: Text(
              'Esta conversa está disponível apenas para consulta.',
              style: TextStyle(color: AppAppearance.colorFF737373),
            ),
          ),
        _composer(),
      ],
    ),
  );
}
