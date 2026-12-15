import 'package:flutter/material.dart';

import '../../theme/app_appearance.dart';

bool isDriverArrivalAutomatedEvent(Object? event) =>
    event == 'DRIVER_ARRIVED' ||
    (event is String && event.startsWith('DRIVER_ARRIVED:'));

String rideChatMessagePreviewText(Map<String, dynamic> message) {
  final kind = (message['kind']?.toString() ?? 'TEXT').toUpperCase();
  return switch (kind) {
    'IMAGE' => 'Enviou uma foto',
    'AUDIO' => 'Enviou um áudio',
    'VIDEO' => 'Enviou um vídeo',
    'LOCATION' => 'Compartilhou uma localização',
    _ => message['body']?.toString().trim() ?? '',
  };
}

enum RideChatVoiceAssistantState {
  idle,
  readingMessage,
  waitingForReply,
  listeningForReply,
  preparingToListen,
  listeningToReply,
}

class RideChatMessagePreview extends StatelessWidget {
  const RideChatMessagePreview({
    super.key,
    required this.message,
    required this.senderLabel,
    required this.onTap,
    this.emphasized = false,
    this.replyController,
    this.replySending = false,
    this.onSendReply,
    this.voiceAssistantState,
    this.voiceDiagnostics = const [],
    this.onCopyVoiceDiagnostics,
  });

  final Map<String, dynamic> message;
  final String senderLabel;
  final VoidCallback onTap;
  final bool emphasized;
  final TextEditingController? replyController;
  final bool replySending;
  final VoidCallback? onSendReply;
  final RideChatVoiceAssistantState? voiceAssistantState;
  final List<String> voiceDiagnostics;
  final VoidCallback? onCopyVoiceDiagnostics;

  bool get _isAutomatedArrival =>
      isDriverArrivalAutomatedEvent(message['automatedEvent']);

  @override
  Widget build(BuildContext context) {
    final preview = rideChatMessagePreviewText(message);
    const highlight = AppAppearance.primary;
    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeInOut,
      alignment: Alignment.topCenter,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Material(
            color: AppAppearance.surface,
            borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
            child: InkWell(
              onTap: onTap,
              borderRadius: BorderRadius.circular(
                AppAppearance.radiusCardSmall,
              ),
              child: Container(
                key: emphasized
                    ? const ValueKey('ride-chat-message-preview-highlighted')
                    : null,
                constraints: const BoxConstraints(minHeight: 56),
                padding: const EdgeInsets.symmetric(
                  horizontal: AppAppearance.spacing12,
                  vertical: AppAppearance.spacing9,
                ),
                decoration: BoxDecoration(
                  color: emphasized
                      ? AppAppearance.neutralSurface
                      : AppAppearance.paletteWhite,
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusCardSmall,
                  ),
                  border: Border.all(
                    color: emphasized
                        ? highlight
                        : AppAppearance.storefrontBorder,
                    width: emphasized ? 2 : 1,
                  ),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.chat_bubble_rounded,
                      color: emphasized
                          ? highlight
                          : AppAppearance.paletteBlack,
                    ),
                    const SizedBox(width: AppAppearance.layoutSize10),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'NOVA MENSAGEM · ${senderLabel.toUpperCase()}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: emphasized
                                  ? highlight
                                  : AppAppearance.storefrontMuted,
                              fontSize: AppAppearance.fontSizeCaptionSmall,
                              fontWeight: AppAppearance.fontWeightBold,
                            ),
                          ),
                          const SizedBox(height: AppAppearance.layoutSize2),
                          Text(
                            preview.isEmpty ? 'Nova mensagem' : preview,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: emphasized
                                  ? highlight
                                  : AppAppearance.paletteBlack,
                              fontSize: emphasized
                                  ? AppAppearance.fontSizeBodyCompact + 1
                                  : AppAppearance.fontSizeBodyCompact,
                              fontWeight: emphasized
                                  ? AppAppearance.fontWeightExtraBold
                                  : AppAppearance.fontWeightSemiBold,
                            ),
                          ),
                          if (_isAutomatedArrival) ...[
                            const SizedBox(height: AppAppearance.layoutSize3),
                            const Text(
                              'Mensagem enviada automaticamente pelo app',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: AppAppearance.colorFF777777,
                                fontSize: AppAppearance.fontSizeCaptionSmall,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: AppAppearance.layoutSize8),
                    Icon(
                      Icons.chevron_right_rounded,
                      color: emphasized
                          ? highlight
                          : AppAppearance.paletteBlack,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (voiceAssistantState != null) ...[
            const SizedBox(height: AppAppearance.spacing8),
            RideChatVoiceAssistantCard(
              state: voiceAssistantState!,
              diagnostics: voiceDiagnostics,
              onCopyDiagnostics: onCopyVoiceDiagnostics,
            ),
          ],
          if (replyController != null && onSendReply != null) ...[
            const SizedBox(height: AppAppearance.spacing8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('ride-chat-quick-reply-input'),
                    controller: replyController,
                    minLines: 1,
                    maxLines: 3,
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.send,
                    onSubmitted: (_) => onSendReply!(),
                    decoration: InputDecoration(
                      hintText: 'Responder ao passageiro',
                      filled: true,
                      fillColor: AppAppearance.paletteWhite,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: AppAppearance.spacing14,
                        vertical: AppAppearance.spacing12,
                      ),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusCardSmall,
                        ),
                        borderSide: const BorderSide(
                          color: AppAppearance.storefrontBorder,
                        ),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusCardSmall,
                        ),
                        borderSide: const BorderSide(
                          color: AppAppearance.storefrontBorder,
                        ),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusCardSmall,
                        ),
                        borderSide: const BorderSide(
                          color: AppAppearance.paletteBlack,
                          width: AppAppearance.layoutSize2,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppAppearance.spacing8),
                SizedBox(
                  width: AppAppearance.layoutSize48,
                  height: AppAppearance.layoutSize48,
                  child: IconButton.filled(
                    key: const ValueKey('ride-chat-quick-reply-send'),
                    tooltip: 'Enviar resposta',
                    onPressed: replySending ? null : onSendReply,
                    style: AppAppearance.iconButtonStyle(
                      backgroundColor: AppAppearance.paletteBlack,
                      foregroundColor: AppAppearance.paletteWhite,
                    ),
                    icon: replySending
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: AppAppearance.layoutSize2,
                              color: AppAppearance.paletteWhite,
                            ),
                          )
                        : const Icon(Icons.send_rounded),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class RideChatVoiceAssistantCard extends StatelessWidget {
  const RideChatVoiceAssistantCard({
    super.key,
    required this.state,
    this.diagnostics = const [],
    this.onCopyDiagnostics,
  });

  final RideChatVoiceAssistantState state;
  final List<String> diagnostics;
  final VoidCallback? onCopyDiagnostics;

  String get _status => switch (state) {
    RideChatVoiceAssistantState.idle => 'Assistente de voz inativo',
    RideChatVoiceAssistantState.readingMessage =>
      'Lendo a mensagem do passageiro…',
    RideChatVoiceAssistantState.waitingForReply => 'Aguardando comando de voz',
    RideChatVoiceAssistantState.listeningForReply =>
      'Ouvindo comando: diga “responder”',
    RideChatVoiceAssistantState.preparingToListen => 'Preparando para ouvir…',
    RideChatVoiceAssistantState.listeningToReply => 'Ouvindo sua resposta…',
  };

  String get _instructions => switch (state) {
    RideChatVoiceAssistantState.idle =>
      'O registro temporário ajuda a identificar o que aconteceu.',
    RideChatVoiceAssistantState.readingMessage =>
      'Depois da leitura, diga “responder” para ditar. Faça uma pausa ou diga '
          '“enviar” para concluir.',
    RideChatVoiceAssistantState.waitingForReply =>
      'Diga “responder” para começar a ditar. Faça uma pausa ou diga “enviar” '
          'para concluir.',
    RideChatVoiceAssistantState.listeningForReply =>
      'Diga “responder” para começar a ditar sua resposta.',
    RideChatVoiceAssistantState.preparingToListen ||
    RideChatVoiceAssistantState.listeningToReply =>
      'Fale sua resposta. Ela será enviada após uma pausa ou quando você '
          'disser “enviar”.',
  };

  IconData get _icon => state == RideChatVoiceAssistantState.readingMessage
      ? Icons.volume_up_rounded
      : Icons.mic_rounded;

  Widget _buildDiagnostics() {
    if (diagnostics.isEmpty) return const SizedBox.shrink();
    return ExpansionTile(
      key: const ValueKey('ride-chat-voice-diagnostics-expansion'),
      tilePadding: EdgeInsets.zero,
      childrenPadding: EdgeInsets.zero,
      title: Text(
        'Diagnóstico da voz (${diagnostics.length})',
        style: const TextStyle(
          color: AppAppearance.colorFF333333,
          fontSize: AppAppearance.fontSizeCaption,
          fontWeight: AppAppearance.fontWeightSemiBold,
        ),
      ),
      children: [
        SizedBox(
          height: AppAppearance.layoutSize200,
          child: ListView.builder(
            key: const ValueKey('ride-chat-voice-diagnostics-list'),
            itemCount: diagnostics.length,
            itemBuilder: (context, index) => Padding(
              padding: const EdgeInsets.symmetric(
                vertical: AppAppearance.spacing3,
              ),
              child: SelectableText(
                diagnostics[index],
                style: const TextStyle(
                  color: AppAppearance.colorFF444444,
                  fontSize: AppAppearance.fontSizeCaptionSmall,
                ),
              ),
            ),
          ),
        ),
        const Align(
          alignment: Alignment.centerLeft,
          child: Text(
            'Temporário e mantido apenas nesta tela. A cópia inclui o texto '
            'reconhecido.',
            style: TextStyle(
              color: AppAppearance.storefrontMuted,
              fontSize: AppAppearance.fontSizeCaptionSmall,
            ),
          ),
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('ride-chat-voice-diagnostics-copy'),
            onPressed: onCopyDiagnostics,
            icon: const Icon(
              Icons.copy_rounded,
              size: AppAppearance.layoutSize18,
            ),
            label: const Text('Copiar diagnóstico'),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final accentColor = Theme.of(context).colorScheme.primary;
    return Material(
      key: const ValueKey('ride-chat-voice-assistant-card'),
      color: AppAppearance.colorFFF5F5F5,
      borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
      child: Container(
        padding: const EdgeInsets.all(AppAppearance.spacing12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
          border: Border.all(color: AppAppearance.storefrontBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(_icon, color: accentColor),
                const SizedBox(width: AppAppearance.layoutSize10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Text(
                        'Assistente de voz',
                        style: TextStyle(
                          color: AppAppearance.paletteBlack,
                          fontSize: AppAppearance.fontSizeBodyCompact,
                          fontWeight: AppAppearance.fontWeightBold,
                        ),
                      ),
                      const SizedBox(height: AppAppearance.layoutSize2),
                      Text(
                        _status,
                        key: const ValueKey('ride-chat-voice-status'),
                        style: TextStyle(
                          color: accentColor,
                          fontSize: AppAppearance.fontSizeCaption,
                          fontWeight: AppAppearance.fontWeightSemiBold,
                        ),
                      ),
                      const SizedBox(height: AppAppearance.layoutSize4),
                      Text(
                        _instructions,
                        style: const TextStyle(
                          color: AppAppearance.colorFF555555,
                          fontSize: AppAppearance.fontSizeCaptionSmall,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            _buildDiagnostics(),
          ],
        ),
      ),
    );
  }
}
