import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/driver_social_api.dart';

class DriverSocialChatSheet extends StatefulWidget {
  const DriverSocialChatSheet({
    super.key,
    required this.api,
    required this.conversationId,
    required this.title,
  });

  final DriverSocialApi api;
  final String conversationId;
  final String title;

  @override
  State<DriverSocialChatSheet> createState() => _DriverSocialChatSheetState();
}

class _DriverSocialChatSheetState extends State<DriverSocialChatSheet> {
  final TextEditingController _text = TextEditingController();
  List<DriverSocialJson> _messages = const [];
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final messages = await widget.api.directMessages(widget.conversationId);
      if (!mounted) return;
      setState(() {
        _messages = messages;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _message(error);
        _loading = false;
      });
    }
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.api.sendDirectMessage(widget.conversationId, body);
      _text.clear();
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => _ChatSheetLayout(
    title: widget.title,
    messages: _messages,
    loading: _loading,
    sending: _sending,
    error: _error,
    text: _text,
    onRefresh: _load,
    onSend: _send,
  );
}

class DriverSocialGroupChatSheet extends StatefulWidget {
  const DriverSocialGroupChatSheet({
    super.key,
    required this.api,
    required this.groupId,
    required this.title,
  });

  final DriverSocialApi api;
  final String groupId;
  final String title;

  @override
  State<DriverSocialGroupChatSheet> createState() =>
      _DriverSocialGroupChatSheetState();
}

class _DriverSocialGroupChatSheetState
    extends State<DriverSocialGroupChatSheet> {
  final TextEditingController _text = TextEditingController();
  List<DriverSocialJson> _messages = const [];
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final messages = await widget.api.groupMessages(widget.groupId);
      if (!mounted) return;
      setState(() {
        _messages = messages;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _message(error);
        _loading = false;
      });
    }
  }

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.api.sendGroupMessage(widget.groupId, body);
      _text.clear();
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => _ChatSheetLayout(
    title: widget.title,
    messages: _messages,
    loading: _loading,
    sending: _sending,
    error: _error,
    text: _text,
    onRefresh: _load,
    onSend: _send,
  );
}

class _ChatSheetLayout extends StatelessWidget {
  const _ChatSheetLayout({
    required this.title,
    required this.messages,
    required this.loading,
    required this.sending,
    required this.error,
    required this.text,
    required this.onRefresh,
    required this.onSend,
  });

  final String title;
  final List<DriverSocialJson> messages;
  final bool loading;
  final bool sending;
  final String? error;
  final TextEditingController text;
  final Future<void> Function() onRefresh;
  final Future<void> Function() onSend;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * 0.78,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: 'Atualizar mensagens',
                onPressed: onRefresh,
                icon: const Icon(Icons.refresh),
              ),
            ],
          ),
        ),
        if (error != null)
          MaterialBanner(
            content: Text(error!),
            actions: [
              TextButton(onPressed: onRefresh, child: const Text('Tentar')),
            ],
          ),
        Expanded(
          child: loading && messages.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : messages.isEmpty
              ? const Center(child: Text('Envie a primeira mensagem.'))
              : ListView.builder(
                  reverse: false,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: messages.length,
                  itemBuilder: (context, index) {
                    final message = messages[index];
                    final mine = _bool(message['mine']);
                    final body = message['body']?.toString() ?? '';
                    return Align(
                      alignment: mine
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.sizeOf(context).width * 0.75,
                        ),
                        margin: const EdgeInsets.symmetric(vertical: 4),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: mine
                              ? Theme.of(context).colorScheme.primaryContainer
                              : Theme.of(
                                  context,
                                ).colorScheme.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!mine && message['name'] is String)
                              Text(
                                message['name'] as String,
                                style: Theme.of(context).textTheme.labelSmall,
                              ),
                            Text(body),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    controller: text,
                    maxLength: 2000,
                    minLines: 1,
                    maxLines: 4,
                    decoration: const InputDecoration(
                      hintText: 'Mensagem',
                      counterText: '',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => onSend(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Enviar mensagem',
                  onPressed: sending ? null : onSend,
                  icon: sending
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.send),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
  );
}

bool _bool(dynamic value) => value == true || value == 1 || value == '1';

String _message(Object error) =>
    error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
