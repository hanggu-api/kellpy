import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:video_player/video_player.dart';

import 'package:flowai/theme/app_appearance.dart';
import '../../constants/api_config.dart';
import '../../modules/conversation/conversation_data_source.dart';
import '../../modules/media/in_app_camera_page.dart';
import '../../services/chat_moderation.dart';
import '../../services/gps_tracking_service.dart';
import '../../services/provider_api.dart';
import '../../services/ws_service.dart';
import '../../utils/perf_monitor.dart';
import '../../widgets/screen_layout_body.dart';
import 'conversation_avatar.dart';
import 'ride_chat_message_preview.dart';

typedef _ChatMessage = Map<String, dynamic>;

List<_ChatMessage> _chatMessages(dynamic value) => value is List
    ? value
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList()
    : <_ChatMessage>[];

String _chatError(Object error) =>
    error.toString().replaceFirst('Exception: ', '');

class RideChatMediaSelection {
  const RideChatMediaSelection({
    required this.kind,
    required this.contentType,
    required this.bytes,
  });

  final String kind;
  final String contentType;
  final Uint8List bytes;

  static Future<RideChatMediaSelection> fromFile(XFile file) async {
    final extension = file.name.split('.').last.toLowerCase();
    final mediaType = switch (extension) {
      'jpg' || 'jpeg' => ('IMAGE', 'image/jpeg'),
      'png' => ('IMAGE', 'image/png'),
      'webp' => ('IMAGE', 'image/webp'),
      'mp4' => ('VIDEO', 'video/mp4'),
      'mov' => ('VIDEO', 'video/quicktime'),
      'webm' => ('VIDEO', 'video/webm'),
      _ => switch (file.mimeType?.toLowerCase()) {
        'image/jpeg' || 'image/jpg' => ('IMAGE', 'image/jpeg'),
        'image/png' => ('IMAGE', 'image/png'),
        'image/webp' => ('IMAGE', 'image/webp'),
        'video/mp4' => ('VIDEO', 'video/mp4'),
        'video/quicktime' => ('VIDEO', 'video/quicktime'),
        'video/webm' => ('VIDEO', 'video/webm'),
        _ => null,
      },
    };
    if (mediaType == null) {
      throw const FormatException(
        'Escolha uma foto ou vídeo nos formatos aceitos.',
      );
    }

    return RideChatMediaSelection(
      kind: mediaType.$1,
      contentType: mediaType.$2,
      bytes: await file.readAsBytes(),
    );
  }
}

class ConversationScreen extends StatefulWidget {
  const ConversationScreen({
    super.key,
    this.api,
    this.dataSource,
    this.messagePath = '',
    this.mediaPath = '',
    required this.title,
    this.subtitle,
    this.avatarUrl,
    this.avatarSeed,
    this.isClient = false,
    this.isRideInProgress = false,
    this.rideServiceId,
    this.presencePath,
    this.presenceTargetId,
    this.showPresence = true,
    this.inlinePreview = false,
    this.compactInlinePreview = false,
    this.sharedWebSocket,
    this.onReply,
    this.embedded = false,
    this.onClose,
    this.textController,
    this.focusNode,
    this.layoutClient,
    this.conversationKeyPrefix = 'ride-chat',
    this.refreshInterval = const Duration(seconds: 15),
  }) : assert(api != null || dataSource != null);

  final ProviderApi? api;
  final ConversationDataSource? dataSource;
  final String messagePath;
  final String mediaPath;
  final String title;
  final String? subtitle;
  final Object? avatarUrl;
  final Object? avatarSeed;
  final bool isClient;
  final bool isRideInProgress;
  final String? rideServiceId;
  final String? presencePath;
  final String? presenceTargetId;
  final bool showPresence;
  final bool inlinePreview;
  final bool compactInlinePreview;
  final WsService? sharedWebSocket;
  final VoidCallback? onReply;
  final bool embedded;
  final VoidCallback? onClose;
  final TextEditingController? textController;
  final FocusNode? focusNode;
  final http.Client? layoutClient;
  final String conversationKeyPrefix;
  final Duration refreshInterval;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class ChatAudioUploadIndicator extends StatelessWidget {
  const ChatAudioUploadIndicator({
    super.key,
    required this.failed,
    this.onRetry,
    this.foregroundColor,
  });

  final bool failed;
  final VoidCallback? onRetry;
  final Color? foregroundColor;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: AppAppearance.layoutSize240,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          failed ? Icons.mic_off_outlined : Icons.mic_rounded,
          color: foregroundColor ?? ConversationAppearance.primary,
        ),
        const SizedBox(width: ConversationAppearance.space8),
        Expanded(
          child: Text(
            failed ? 'Falha ao enviar áudio' : 'Enviando áudio…',
            style: TextStyle(
              color: foregroundColor ?? ConversationAppearance.messageText,
              fontWeight: failed
                  ? ConversationAppearance.strongWeight
                  : AppAppearance.fontWeightNormal,
            ),
          ),
        ),
        if (failed)
          IconButton(
            tooltip: 'Tentar enviar áudio novamente',
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            color: foregroundColor ?? ConversationAppearance.primary,
            constraints: ConversationAppearance.chatMediaActionConstraints,
          )
        else
          SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(
              strokeWidth: ConversationAppearance.progressStrokeWidth,
              color: foregroundColor ?? ConversationAppearance.primary,
            ),
          ),
      ],
    ),
  );
}

class ChatAudioDraftPreview extends StatelessWidget {
  const ChatAudioDraftPreview({
    super.key,
    required this.playerStateStream,
    required this.positionStream,
    required this.durationStream,
    required this.onTogglePlayback,
    required this.onSeek,
    required this.duration,
    required this.onDelete,
    required this.onSend,
    this.sending = false,
  });

  final Stream<PlayerState> playerStateStream;
  final Stream<Duration> positionStream;
  final Stream<Duration?> durationStream;
  final VoidCallback onTogglePlayback;
  final ValueChanged<Duration> onSeek;
  final Duration duration;
  final VoidCallback onDelete;
  final VoidCallback onSend;
  final bool sending;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 48),
    padding: const EdgeInsets.symmetric(
      horizontal: AppAppearance.spacing4,
      vertical: AppAppearance.spacing2,
    ),
    decoration: BoxDecoration(
      color: ConversationAppearance.messageBackground,
      borderRadius: BorderRadius.circular(
        ConversationAppearance.defaultInputRadius,
      ),
      border: Border.all(color: ConversationAppearance.border),
    ),
    child: Row(
      children: [
        StreamBuilder<PlayerState>(
          stream: playerStateStream,
          builder: (context, snapshot) {
            final playing = snapshot.data?.playing ?? false;
            return IconButton(
              tooltip: playing
                  ? 'Pausar áudio gravado'
                  : 'Reproduzir áudio gravado',
              onPressed: sending ? null : onTogglePlayback,
              icon: Icon(
                playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                color: ConversationAppearance.primary,
              ),
              constraints: ConversationAppearance.chatActionConstraints,
            );
          },
        ),
        Expanded(
          child: StreamBuilder<Duration?>(
            stream: durationStream,
            builder: (context, durationSnapshot) {
              final total = durationSnapshot.data ?? duration;
              return StreamBuilder<Duration>(
                stream: positionStream,
                builder: (context, positionSnapshot) {
                  final position = positionSnapshot.data ?? Duration.zero;
                  final maximum = total.inMilliseconds.toDouble();
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        height: AppAppearance.layoutSize24,
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 2,
                            overlayShape: SliderComponentShape.noOverlay,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 5,
                            ),
                          ),
                          child: Slider(
                            semanticFormatterCallback: (value) => _durationText(
                              Duration(milliseconds: value.round()),
                            ),
                            value: maximum == 0
                                ? 0
                                : position.inMilliseconds.toDouble().clamp(
                                    0,
                                    maximum,
                                  ),
                            max: maximum > 0 ? maximum : 1,
                            onChanged: sending || maximum == 0
                                ? null
                                : (value) => onSeek(
                                    Duration(milliseconds: value.round()),
                                  ),
                          ),
                        ),
                      ),
                      StreamBuilder<PlayerState>(
                        stream: playerStateStream,
                        builder: (context, playerSnapshot) {
                          final isPlaying =
                              playerSnapshot.data?.playing ?? false;
                          final hasStarted = position > Duration.zero;
                          final elapsed = isPlaying || hasStarted
                              ? position
                              : total;
                          return Text(
                            _audioSecondsText(elapsed),
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.labelSmall,
                          );
                        },
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
        IconButton(
          tooltip: 'Excluir áudio gravado',
          onPressed: sending ? null : onDelete,
          icon: const Icon(Icons.delete_outline_rounded),
          color: ConversationAppearance.danger,
          constraints: ConversationAppearance.chatActionConstraints,
        ),
        IconButton.filled(
          key: const ValueKey('ride-chat-send-audio-button'),
          tooltip: 'Enviar áudio',
          onPressed: sending ? null : onSend,
          icon: sending
              ? const SizedBox.square(
                  dimension: ConversationAppearance.iconSmall,
                  child: CircularProgressIndicator(
                    strokeWidth: ConversationAppearance.progressStrokeWidth,
                    color: AppAppearance.paletteWhite,
                  ),
                )
              : const Icon(
                  Icons.send_rounded,
                  color: AppAppearance.paletteWhite,
                ),
          style: AppAppearance.iconButtonStyle(
            backgroundColor: AppAppearance.primary,
            foregroundColor: AppAppearance.paletteWhite,
            disabledBackgroundColor: AppAppearance.neutralGray,
            disabledForegroundColor: AppAppearance.paletteWhite,
          ),
          constraints: ConversationAppearance.chatActionConstraints,
        ),
      ],
    ),
  );
}

class _ConversationScreenState extends State<ConversationScreen>
    with WidgetsBindingObserver {
  late final TextEditingController _textController;
  late final bool _ownsTextController;
  final _imagePicker = ImagePicker();
  final _recorder = AudioRecorder();
  final _messages = <_ChatMessage>[];
  final _newIncomingMessageIds = <String>{};
  final _prohibitedChatTerms = <String>{};
  late final WsService? _ws;
  late final bool _ownsWebSocket;
  StreamSubscription<Map<String, dynamic>>? _eventSubscription;
  Timer? _refreshTimer;
  Timer? _presenceTimer;
  Timer? _typingTimer;
  Timer? _typingStopTimer;
  Timer? _recordingTimer;
  Timer? _recordingLimit;
  String? _error;
  DateTime? _recordingStartedAt;
  String? _recordedAudioPath;
  String? _recordedAudioUploadId;
  AudioPlayer? _recordedAudioPlayer;
  Duration? _recordedAudioDuration;
  bool _loading = true;
  bool _loadingMessages = false;
  bool _sending = false;
  bool _online = false;
  bool _canSend = true;
  bool _typing = false;
  bool _presenceFailed = false;
  bool _recording = false;
  bool _rideChatClosed = false;
  bool _attachmentsExpanded = false;
  String? _passengerSentMessageServiceId;
  bool _loadingModerationTerms = true;
  String? _moderationTermsError;

  bool get _hasProhibitedText => ChatModeration.containsProhibitedText(
    _textController.text,
    _prohibitedChatTerms,
  );

  String get _mediaPath => widget.mediaPath;
  ProviderApi get _api =>
      widget.api ?? (throw StateError('Esta conversa não oferece mídia.'));
  String? get _presencePath =>
      widget.presencePath ??
      (widget.rideServiceId == null
          ? null
          : '/services/${widget.rideServiceId}/chat/presence');

  Map<String, String> get _authHeaders {
    final token = widget.api?.token();
    return token == null || token.isEmpty
        ? {}
        : {'Authorization': 'Bearer $token'};
  }

  @override
  void initState() {
    super.initState();
    _ownsTextController = widget.textController == null;
    _textController = widget.textController ?? TextEditingController();
    WidgetsBinding.instance.addObserver(this);
    _ownsWebSocket = widget.sharedWebSocket == null;
    _ws =
        widget.sharedWebSocket ??
        (widget.rideServiceId == null
            ? null
            : WsService(
                tokenProvider: _api.token,
                serviceId: widget.rideServiceId!,
              ));
    _eventSubscription = _ws?.events.listen(_handleRealtimeEvent);
    if (_ownsWebSocket) _ws?.connect();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final selection = TextSelection.collapsed(
        offset: _textController.text.length,
      );
      _textController.selection = selection;
      widget.focusNode?.requestFocus();
    });
    _refreshTimer = Timer.periodic(widget.refreshInterval, (_) {
      PerfMonitor.countEvent('timer.chat.refresh_tick');
      _load();
    });
    if (widget.api == null || widget.inlinePreview) {
      _loadingModerationTerms = false;
    } else {
      _loadModerationTerms();
    }
    _load();
    if (_presencePath != null && widget.showPresence) {
      _setPresence(online: true);
      _presenceTimer = Timer.periodic(const Duration(seconds: 25), (_) {
        PerfMonitor.countEvent('timer.chat.presence_tick');
        _setPresence(online: true);
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshTimer?.cancel();
    _presenceTimer?.cancel();
    _typingTimer?.cancel();
    _typingStopTimer?.cancel();
    _recordingTimer?.cancel();
    _recordingLimit?.cancel();
    _eventSubscription?.cancel();
    if (_ownsWebSocket) _ws?.dispose();
    if (_ownsTextController) _textController.dispose();
    if (_recording) unawaited(_stopRecording(keepDraft: false));
    final recordedAudioPath = _recordedAudioPath;
    final recordedAudioPlayer = _recordedAudioPlayer;
    if (recordedAudioPath != null || recordedAudioPlayer != null) {
      unawaited(
        _disposeAudioDraft(
          player: recordedAudioPlayer,
          filePath: recordedAudioPath,
        ),
      );
    }
    _recorder.dispose();
    if (_presencePath != null && widget.showPresence) {
      unawaited(_setPresence(online: false));
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _ws?.connect();
      if (_presencePath != null && widget.showPresence) {
        _setPresence(online: true);
      }
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _typingTimer?.cancel();
      _typingStopTimer?.cancel();
      if (_recording) unawaited(_stopRecording());
      unawaited(_recordedAudioPlayer?.pause());
      if (_presencePath != null && widget.showPresence) {
        _setPresence(online: false, isTyping: false);
      }
    }
  }

  void _handleRealtimeEvent(Map<String, dynamic> event) {
    final eventName = event['event'] ?? event['type'];
    final rawData = event['data'] ?? event['payload'];
    if (rawData is! Map) return;
    final data = Map<String, dynamic>.from(rawData);
    final rideServiceId = widget.rideServiceId;
    if (rideServiceId == null || data['serviceId'] != rideServiceId) return;
    if (eventName == 'service:requeued' ||
        (eventName == 'service:status' &&
            const ['COMPLETED', 'CANCELLED'].contains(data['status']))) {
      _closeRideChat();
      return;
    }
    if (const [
      'ride-chat:message',
      'ride-chat:read',
      'ride-chat:presence',
    ].contains(eventName)) {
      _load();
    }
  }

  bool _isRideChatClosed(Object error) => error
      .toString()
      .toLowerCase()
      .contains('chat desta corrida está encerrado');

  void _closeRideChat() {
    if (_rideChatClosed || !mounted) return;
    _rideChatClosed = true;
    _refreshTimer?.cancel();
    _typingTimer?.cancel();
    _typingStopTimer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (widget.embedded) {
        widget.onClose?.call();
      } else {
        Navigator.of(context).maybePop();
      }
    });
  }

  void _handleChatError(Object error) {
    if (_isRideChatClosed(error)) {
      _closeRideChat();
      return;
    }
    _showError(_chatError(error));
  }

  Future<void> _loadModerationTerms() async {
    if (widget.api == null) {
      if (mounted) {
        setState(() {
          _loadingModerationTerms = false;
          _moderationTermsError = null;
        });
      }
      return;
    }
    if (mounted) {
      setState(() {
        _loadingModerationTerms = true;
        _moderationTermsError = null;
      });
    }
    try {
      final response = await _api.request('GET', '/chat/moderation/terms');
      if (response is! Map || response['terms'] is! List) {
        throw const FormatException(
          'Resposta inválida ao carregar a moderação.',
        );
      }
      final terms = (response['terms'] as List)
          .whereType<String>()
          .map((term) => term.trim())
          .where((term) => term.isNotEmpty)
          .toSet();
      if (!mounted) return;
      setState(() {
        _prohibitedChatTerms
          ..clear()
          ..addAll(terms);
        _loadingModerationTerms = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingModerationTerms = false;
        _moderationTermsError =
            'Não foi possível carregar a verificação de mensagens. Tente novamente.';
      });
      debugPrint('Falha ao carregar termos de moderação do chat: $error');
    }
  }

  Future<void> _load() async {
    if (_loadingMessages || _rideChatClosed) return;
    _loadingMessages = true;
    try {
      final source = widget.dataSource;
      final response = source == null
          ? Map<String, dynamic>.from(
              await _api.request('GET', widget.messagePath) as Map,
            )
          : _snapshotAsResponse(await source.load());
      final presence = response['presence'] is Map
          ? Map<String, dynamic>.from(response['presence'] as Map)
          : <String, dynamic>{};
      if (!mounted) return;
      setState(() {
        final messages = _chatMessages(response['messages']);
        final currentMessageIds = messages
            .map((message) => message['id']?.toString())
            .whereType<String>()
            .toSet();
        _newIncomingMessageIds.removeWhere(
          (id) => !currentMessageIds.contains(id),
        );
        _newIncomingMessageIds.addAll(
          messages
              .where(
                (message) =>
                    message['mine'] != true &&
                    message.containsKey('readAt') &&
                    message['readAt'] == null,
              )
              .map((message) => message['id']?.toString())
              .whereType<String>()
              .where((id) => id.isNotEmpty),
        );
        final localAudioMessages = _messages.where((message) {
          final status = message['_uploadStatus'];
          if (message['_localUploadId'] == null ||
              !['uploading', 'failed', 'sent'].contains(status)) {
            return false;
          }
          return !messages.any(
            (serverMessage) =>
                (message['_serverMessageId'] != null &&
                    serverMessage['id'] == message['_serverMessageId']) ||
                (message['mediaId'] != null &&
                    serverMessage['mediaId'] == message['mediaId']),
          );
        });
        messages.addAll(localAudioMessages);
        _messages
          ..clear()
          ..addAll(messages);
        _online = widget.showPresence && presence['isOnline'] == true;
        _typing = widget.showPresence && presence['isTyping'] == true;
        _canSend = response['canSend'] != false;
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (_isRideChatClosed(error)) {
        _closeRideChat();
        return;
      }
      if (mounted) {
        setState(() {
          _loading = false;
          _error = _chatError(error);
        });
      }
    } finally {
      _loadingMessages = false;
    }
  }

  Map<String, dynamic> _snapshotAsResponse(ConversationSnapshot snapshot) => {
    'canSend': snapshot.canSend,
    'messages': snapshot.messages
        .map(
          (message) => <String, dynamic>{
            'id': message.id,
            'body': message.body,
            'createdAt': message.createdAt?.toIso8601String(),
            'mine': message.mine,
            if (message.senderName != null) 'senderName': message.senderName,
          },
        )
        .toList(growable: false),
  };

  Future<void> _setPresence({required bool online, bool? isTyping}) async {
    final path = _presencePath;
    if (path == null || widget.api == null) return;
    try {
      final body = <String, dynamic>{'online': online};
      if (isTyping != null) body['isTyping'] = isTyping;
      final targetId = widget.presenceTargetId;
      if (targetId != null && isTyping != null) {
        body['typingTargetId'] = targetId;
      }
      await _api.request('POST', path, body);
      if (mounted) setState(() => _presenceFailed = false);
    } catch (error) {
      if (_isRideChatClosed(error)) {
        _closeRideChat();
        return;
      }
      if (mounted && online) setState(() => _presenceFailed = true);
    }
  }

  void _handleTyping(String value) {
    if (mounted) setState(() {});
    _typingTimer?.cancel();
    _typingStopTimer?.cancel();
    if (value.trim().isEmpty) {
      _setPresence(online: true, isTyping: false);
      return;
    }
    _typingTimer = Timer(
      const Duration(milliseconds: 450),
      () => _setPresence(online: true, isTyping: true),
    );
    _typingStopTimer = Timer(
      const Duration(milliseconds: 1600),
      () => _setPresence(online: true, isTyping: false),
    );
  }

  Future<void> _sendText({String? textOverride}) async {
    final text = (textOverride ?? _textController.text).trim();
    if (text.isEmpty || _sending) return;
    if (_loadingModerationTerms || _moderationTermsError != null) {
      _showError(
        _moderationTermsError ??
            'Aguarde o carregamento da verificação antes de enviar.',
      );
      return;
    }
    if (ChatModeration.containsProhibitedText(text, _prohibitedChatTerms)) {
      setState(() {});
      return;
    }
    _typingTimer?.cancel();
    _typingStopTimer?.cancel();
    setState(() => _sending = true);
    try {
      final source = widget.dataSource;
      if (source == null) {
        await _api.request('POST', widget.messagePath, {
          'kind': 'TEXT',
          'body': text,
        });
      } else {
        await source.sendText(text);
      }
      _markPassengerMessageSent();
      if (textOverride == null) _textController.clear();
      if (_presencePath != null) {
        _setPresence(online: true, isTyping: false);
      }
      await _load();
    } catch (error) {
      if (mounted) _handleChatError(error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _markPassengerMessageSent() {
    final serviceId = widget.rideServiceId;
    if (!mounted ||
        !widget.isClient ||
        serviceId == null ||
        _passengerSentMessageServiceId == serviceId) {
      return;
    }
    setState(() => _passengerSentMessageServiceId = serviceId);
  }

  Future<bool> _sendMedia({
    required String kind,
    required String contentType,
    required Uint8List bytes,
    String? localUploadId,
  }) async {
    if (_sending) return false;
    final isAudio = kind == 'AUDIO';
    final uploadId =
        localUploadId ?? 'local-audio-${DateTime.now().microsecondsSinceEpoch}';
    if (isAudio) {
      setState(() {
        _sending = true;
        final existingIndex = _messages.indexWhere(
          (message) => message['_localUploadId'] == uploadId,
        );
        if (existingIndex >= 0) {
          _messages[existingIndex]
            ..['_uploadStatus'] = 'uploading'
            ..remove('_uploadError');
        } else {
          _messages.add({
            'id': uploadId,
            '_localUploadId': uploadId,
            '_uploadStatus': 'uploading',
            '_audioBytes': bytes,
            '_audioContentType': contentType,
            'kind': kind,
            'body': '',
            'createdAt': DateTime.now().toIso8601String(),
            'mine': true,
          });
        }
      });
    } else {
      setState(() => _sending = true);
    }
    String? mediaId;
    var attached = false;
    var succeeded = false;
    try {
      final reservation = Map<String, dynamic>.from(
        await _api.request('POST', _mediaPath, {
              'mediaType': kind,
              'contentType': contentType,
              'sizeBytes': bytes.length,
            })
            as Map,
      );
      mediaId = reservation['id'].toString();
      await _api.uploadBytes(
        reservation['uploadPath'].toString(),
        bytes,
        contentType: contentType,
      );
      final messageResponse = await _api.request('POST', widget.messagePath, {
        'kind': kind,
        'mediaId': mediaId,
      });
      attached = true;
      succeeded = true;
      _markPassengerMessageSent();
      if (isAudio && mounted) {
        setState(() {
          final pendingIndex = _messages.indexWhere(
            (message) => message['_localUploadId'] == uploadId,
          );
          if (pendingIndex >= 0) {
            _messages[pendingIndex]
              ..['mediaId'] = mediaId
              ..['_serverMessageId'] = messageResponse is Map
                  ? messageResponse['id']
                  : null
              ..['_uploadStatus'] = 'sent'
              ..remove('_audioBytes');
          }
        });
      }
      await _load();
    } catch (error) {
      if (isAudio && mounted) {
        setState(() {
          final pendingIndex = _messages.indexWhere(
            (message) => message['_localUploadId'] == uploadId,
          );
          if (pendingIndex >= 0) {
            _messages[pendingIndex]
              ..['_uploadStatus'] = 'failed'
              ..remove('_uploadError');
          }
        });
      }
      if (mounted) _handleChatError(error);
    } finally {
      if (!attached && mediaId != null) {
        try {
          await _api.request('DELETE', '$_mediaPath/$mediaId');
        } catch (cleanupError) {
          debugPrint(
            'Falha ao limpar upload temporário do chat: $cleanupError',
          );
        }
      }
      if (mounted) setState(() => _sending = false);
    }
    return succeeded;
  }

  Future<void> _pickChatMedia() async {
    try {
      final file = await _imagePicker.pickMedia(
        maxWidth: 1800,
        imageQuality: 82,
      );
      if (file == null || !mounted) return;
      final media = await RideChatMediaSelection.fromFile(file);
      await _sendMedia(
        kind: media.kind,
        contentType: media.contentType,
        bytes: media.bytes,
      );
    } catch (error) {
      if (mounted) _handleChatError(error);
    }
  }

  Future<void> _pickChatDocument() async {
    try {
      final picked = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'doc', 'docx'],
      );
      if (picked.isEmpty || !mounted) return;
      final file = picked.first;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        throw Exception('Não foi possível ler o documento selecionado.');
      }
      if (bytes.length > 20 * 1024 * 1024) {
        throw Exception('O documento deve ter no máximo 20 MB.');
      }
      await _sendMedia(
        kind: 'DOCUMENT',
        contentType: _documentContentType(file.extension),
        bytes: bytes,
      );
    } catch (error) {
      if (mounted) _handleChatError(error);
    }
  }

  String _documentContentType(String? extension) => switch (extension
      ?.toLowerCase()) {
    'pdf' => 'application/pdf',
    'doc' => 'application/msword',
    'docx' =>
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    _ => throw Exception('Use um documento PDF, DOC ou DOCX.'),
  };

  Future<void> _openChatCamera() async {
    try {
      final file = await InAppCameraPage.capture(
        context,
        allowedModes: const {CameraCaptureMode.photo, CameraCaptureMode.video},
        imageQuality: 82,
        maxWidth: 1800,
      );
      if (file == null || !mounted) return;
      final media = await RideChatMediaSelection.fromFile(file);
      await _sendMedia(
        kind: media.kind,
        contentType: media.contentType,
        bytes: media.bytes,
      );
    } catch (error) {
      if (mounted) _handleChatError(error);
    }
  }

  Future<void> _toggleRecording() async {
    if (_sending || _recordedAudioPath != null) return;
    if (_recording) {
      await _stopRecording();
      return;
    }
    try {
      if (!await _recorder.hasPermission()) {
        throw Exception('Permita o acesso ao microfone para gravar áudio.');
      }
      final directory = await getTemporaryDirectory();
      final filePath = path.join(
        directory.path,
        'driver-chat-${DateTime.now().millisecondsSinceEpoch}.m4a',
      );
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, numChannels: 1),
        path: filePath,
      );
      if (!mounted) return;
      setState(() {
        _recording = true;
        _recordingStartedAt = DateTime.now();
      });
      _recordingTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
      _recordingLimit = Timer(const Duration(minutes: 3), _stopRecording);
    } catch (error) {
      if (mounted) _handleChatError(error);
    }
  }

  Future<void> _stopRecording({bool keepDraft = true}) async {
    _recordingLimit?.cancel();
    _recordingTimer?.cancel();
    final elapsed = _recordingStartedAt == null
        ? Duration.zero
        : DateTime.now().difference(_recordingStartedAt!);
    String? filePath;
    try {
      filePath = await _recorder.stop();
    } catch (error) {
      if (mounted) {
        setState(() {
          _recording = false;
          _recordingStartedAt = null;
        });
        _handleChatError(error);
      }
      return;
    }
    if (mounted) {
      setState(() {
        _recording = false;
        _recordingStartedAt = null;
      });
    }
    if (!keepDraft || filePath == null) {
      if (filePath != null) await _deleteAudioFile(filePath);
      return;
    }

    final player = AudioPlayer();
    try {
      await player.setFilePath(filePath);
      if (!mounted) {
        await _disposeAudioDraft(player: player, filePath: filePath);
        return;
      }
      setState(() {
        _recordedAudioPath = filePath;
        _recordedAudioUploadId =
            'local-audio-${DateTime.now().microsecondsSinceEpoch}';
        _recordedAudioPlayer = player;
        _recordedAudioDuration = player.duration ?? elapsed;
      });
    } catch (error) {
      await _disposeAudioDraft(player: player, filePath: filePath);
      if (mounted) _handleChatError(error);
    }
  }

  Future<void> _sendRecordedAudio() async {
    final filePath = _recordedAudioPath;
    if (filePath == null || _sending) return;
    try {
      final sent = await _sendMedia(
        kind: 'AUDIO',
        contentType: 'audio/mp4',
        bytes: await File(filePath).readAsBytes(),
        localUploadId: _recordedAudioUploadId,
      );
      if (sent) await _discardRecordedAudio();
    } catch (error) {
      if (mounted) _handleChatError(error);
    }
  }

  Future<void> _toggleRecordedAudioPlayback() async {
    final player = _recordedAudioPlayer;
    if (player == null) return;
    try {
      if (player.playing) {
        await player.pause();
      } else {
        if (player.processingState == ProcessingState.completed) {
          await player.seek(Duration.zero);
        }
        await player.play();
      }
    } catch (error) {
      if (mounted) _handleChatError(error);
    }
  }

  Future<void> _seekRecordedAudio(Duration position) async {
    try {
      await _recordedAudioPlayer?.seek(position);
    } catch (error) {
      if (mounted) _handleChatError(error);
    }
  }

  Future<void> _discardRecordedAudio() async {
    final filePath = _recordedAudioPath;
    final player = _recordedAudioPlayer;
    if (mounted) {
      setState(() {
        _recordedAudioPath = null;
        _recordedAudioUploadId = null;
        _recordedAudioPlayer = null;
        _recordedAudioDuration = null;
      });
    }
    await _disposeAudioDraft(player: player, filePath: filePath);
  }

  Future<void> _disposeAudioDraft({
    required AudioPlayer? player,
    required String? filePath,
  }) async {
    if (player != null) await player.dispose();
    if (filePath != null) await _deleteAudioFile(filePath);
  }

  Future<void> _deleteAudioFile(String filePath) async {
    try {
      final file = File(filePath);
      if (await file.exists()) await file.delete();
    } on FileSystemException catch (error) {
      debugPrint('Falha ao excluir áudio temporário do chat: $error');
    }
  }

  Future<void> _sendLocation() async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      final gpsService = GpsTrackingService.shared;
      if (!await gpsService.isLocationServiceEnabled()) {
        throw Exception('Ative o serviço de localização para compartilhar.');
      }
      final permission = await gpsService.requestPermissionIfDenied();
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception('Permita o acesso à localização para compartilhar.');
      }
      final position = await gpsService.getCurrentPosition(
        settings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 15),
        ),
      );
      await _api.request('POST', widget.messagePath, {
        'kind': 'LOCATION',
        'locationLat': position.latitude,
        'locationLng': position.longitude,
      });
      await _load();
    } catch (error) {
      if (mounted) _handleChatError(error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _openLocation(_ChatMessage message) async {
    final lat = message['locationLat'];
    final lng = message['locationLng'];
    if (lat is! num || lng is! num) return;
    final uri = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': '$lat,$lng',
    });
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        mounted) {
      _showError('Não foi possível abrir o mapa.');
    }
  }

  Future<void> _shareMedia(_ChatMessage message) async {
    final mediaId = message['mediaId']?.toString();
    if (mediaId == null || mediaId.isEmpty) return;
    try {
      final bytes = await _api.downloadBytes('$_mediaPath/$mediaId');
      final contentType =
          message['mediaContentType']?.toString() ?? 'video/mp4';
      final extension = switch (contentType) {
        'video/webm' => 'webm',
        'video/quicktime' => 'mov',
        'application/pdf' => 'pdf',
        'application/msword' => 'doc',
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document' =>
          'docx',
        _ => 'mp4',
      };
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile.fromData(
              bytes,
              name: 'killpy-$mediaId.$extension',
              mimeType: contentType,
            ),
          ],
        ),
      );
    } catch (error) {
      if (mounted) _handleChatError(error);
    }
  }

  void _showError(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _toggleAttachments() {
    setState(() => _attachmentsExpanded = !_attachmentsExpanded);
  }

  void _closeAttachments() {
    if (_attachmentsExpanded) {
      setState(() => _attachmentsExpanded = false);
    }
  }

  Widget _attachmentsCard() => Align(
    alignment: Alignment.centerRight,
    child: Padding(
      padding: const EdgeInsets.only(
        right: AppAppearance.spacing8,
        bottom: AppAppearance.spacing8,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width - AppAppearance.spacing32,
        ),
        child: Card(
          key: const ValueKey('ride-chat-attachments-card'),
          margin: EdgeInsets.zero,
          color: AppAppearance.surface,
          elevation: 3,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
            side: const BorderSide(color: ConversationAppearance.border),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _attachmentOption(
                icon: Icons.camera_alt_outlined,
                label: 'Tirar foto',
                onTap: () {
                  _closeAttachments();
                  _openChatCamera();
                },
              ),
              _attachmentOption(
                icon: Icons.photo_library_outlined,
                label: 'Foto ou vídeo',
                onTap: () {
                  _closeAttachments();
                  _pickChatMedia();
                },
              ),
              _attachmentOption(
                icon: Icons.description_outlined,
                label: 'Documento',
                onTap: () {
                  _closeAttachments();
                  _pickChatDocument();
                },
              ),
              _attachmentOption(
                icon: Icons.location_on_outlined,
                label: 'Compartilhar localização',
                onTap: () {
                  _closeAttachments();
                  _sendLocation();
                },
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _attachmentOption({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) => ListTile(
    leading: Icon(icon, color: ConversationAppearance.primary),
    title: Text(label),
    minTileHeight: 48,
    onTap: onTap,
  );

  String get _statusText {
    if (_presenceFailed) return 'Presença indisponível';
    if (_typing) return 'digitando...';
    return _online ? 'online' : 'offline';
  }

  Widget _messageTile(_ChatMessage message, {bool fillAvailableWidth = false}) {
    final mine = message['mine'] == true;
    final kind = message['kind']?.toString() ?? 'TEXT';
    final fullWidthAudio = fillAvailableWidth && kind == 'AUDIO';
    final outgoingAudio = mine && kind == 'AUDIO';
    final uploadStatus = message['_uploadStatus']?.toString();
    final createdAt = DateTime.tryParse(message['createdAt']?.toString() ?? '');
    final time = createdAt == null ? '' : DateFormat('HH:mm').format(createdAt);
    final mediaId = message['mediaId']?.toString();
    final messageId = message['id']?.toString() ?? 'local';
    final isNewIncomingMessage =
        !mine && _newIncomingMessageIds.contains(messageId);
    final outgoingTextColor = AppAppearance.colorFF262626;
    final incomingBubbleColor = AppAppearance.colorFFF0F0F0;
    final outgoingMetaColor = AppAppearance.colorFF737373;
    final messageTextColor = isNewIncomingMessage
        ? AppAppearance.paletteWhite
        : AppAppearance.colorFF262626;
    final messageMetaColor = isNewIncomingMessage
        ? AppAppearance.paletteWhite70
        : AppAppearance.colorFF737373;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: fillAvailableWidth
              ? double.infinity
              : MediaQuery.sizeOf(context).width *
                    ConversationAppearance.chatImageMaxWidthFactor,
        ),
        child: Container(
          key: kind == 'AUDIO'
              ? const ValueKey('chat-audio-message-bubble')
              : ValueKey(
                  widget.conversationKeyPrefix == 'ride-chat'
                      ? 'ride-chat-bubble-$messageId'
                      : '${widget.conversationKeyPrefix}-message-$messageId',
                ),
          width: fillAvailableWidth ? double.infinity : null,
          margin: fillAvailableWidth
              ? const EdgeInsets.symmetric(vertical: AppAppearance.spacing4)
              : ConversationAppearance.chatBubbleMargin,
          padding: kind == 'AUDIO'
              ? const EdgeInsets.symmetric(horizontal: AppAppearance.spacing2)
              : const EdgeInsets.symmetric(
                  horizontal: AppAppearance.spacing14,
                  vertical: AppAppearance.spacing10,
                ),
          decoration: BoxDecoration(
            color: isNewIncomingMessage
                ? ConversationAppearance.unreadIncomingBubble
                : incomingBubbleColor,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(AppAppearance.radiusXLarge),
              topRight: const Radius.circular(AppAppearance.radiusXLarge),
              bottomLeft: Radius.circular(
                mine
                    ? AppAppearance.radiusXLarge
                    : AppAppearance.radiusTightest,
              ),
              bottomRight: Radius.circular(
                mine
                    ? AppAppearance.radiusTightest
                    : AppAppearance.radiusXLarge,
              ),
            ),
          ),
          child: Column(
            crossAxisAlignment: mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              if (kind == 'IMAGE' && mediaId != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(
                    ConversationAppearance.listItemRadius,
                  ),
                  child: _ChatImage(
                    api: _api,
                    mediaId: mediaId,
                    mediaPath: _mediaPath,
                  ),
                )
              else if (kind == 'AUDIO' &&
                  (uploadStatus == 'uploading' || uploadStatus == 'failed'))
                _audioUploadStatus(
                  message,
                  foregroundColor: outgoingAudio
                      ? AppAppearance.colorFF262626
                      : null,
                )
              else if (kind == 'AUDIO' && mediaId != null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _ChatAudioPlayer(
                      api: _api,
                      mediaPath: '$_mediaPath/$mediaId',
                      fillAvailableWidth: fullWidthAudio,
                      foregroundColor: outgoingAudio
                          ? AppAppearance.colorFF262626
                          : isNewIncomingMessage
                          ? messageTextColor
                          : null,
                      accentColor: outgoingAudio
                          ? AppAppearance.colorFF262626
                          : isNewIncomingMessage
                          ? messageTextColor
                          : null,
                    ),
                    if (!mine &&
                        (message['body']?.toString().trim().isNotEmpty ??
                            false) &&
                        message['body'] != 'Arquivo de audio') ...[
                      const SizedBox(height: AppAppearance.spacing8),
                      Text(
                        'Transcrição: ${message['body']}',
                        style: TextStyle(
                          color: messageTextColor,
                          fontSize: AppAppearance.fontSizeBodyCompact,
                        ),
                      ),
                    ],
                  ],
                )
              else if (kind == 'VIDEO' && mediaId != null)
                _ChatVideoPlayer(
                  url: '${ApiConfig.baseUrl}$_mediaPath/$mediaId',
                  headers: _authHeaders,
                )
              else if (kind == 'DOCUMENT' && mediaId != null)
                TextButton.icon(
                  onPressed: () => _shareMedia(message),
                  icon: const Icon(Icons.description_outlined),
                  label: const Text('Abrir ou compartilhar documento'),
                  style: AppAppearance.textButtonStyle(
                    foregroundColor: messageTextColor,
                  ),
                )
              else if (kind == 'LOCATION')
                TextButton.icon(
                  onPressed: () => _openLocation(message),
                  icon: const Icon(Icons.location_on_outlined),
                  label: const Text('Abrir localização'),
                  style: AppAppearance.textButtonStyle(
                    foregroundColor: messageTextColor,
                  ),
                )
              else
                Text(
                  message['body']?.toString() ?? '',
                  style: TextStyle(
                    color: mine ? outgoingTextColor : messageTextColor,
                    fontSize: AppAppearance.fontSizeBodyCompact,
                    height: 1.35,
                  ),
                ),
              if (isDriverArrivalAutomatedEvent(message['automatedEvent'])) ...[
                const SizedBox(height: ConversationAppearance.space4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.smartphone_rounded,
                      size: AppAppearance.layoutSize12,
                      color: isNewIncomingMessage
                          ? messageMetaColor
                          : ConversationAppearance.messageMeta,
                    ),
                    const SizedBox(width: ConversationAppearance.space4),
                    Text(
                      'Mensagem enviada automaticamente pelo app',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: mine ? outgoingMetaColor : messageMetaColor,
                      ),
                    ),
                  ],
                ),
              ],
              SizedBox(
                height: kind == 'AUDIO' ? 12 : null,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      time,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: isNewIncomingMessage
                            ? messageMetaColor
                            : AppAppearance.colorFF737373,
                        fontSize: kind == 'AUDIO'
                            ? AppAppearance.fontSizeMicro
                            : null,
                        height: kind == 'AUDIO' ? 1 : null,
                      ),
                    ),
                    if (mine && uploadStatus == 'uploading') ...[
                      const SizedBox(width: ConversationAppearance.space4),
                      Icon(
                        Icons.schedule_rounded,
                        size: kind == 'AUDIO'
                            ? 10
                            : ConversationAppearance.messageStatusIconSize,
                        color: AppAppearance.colorFF737373,
                      ),
                    ] else if (mine && uploadStatus == 'failed') ...[
                      const SizedBox(width: ConversationAppearance.space4),
                      Icon(
                        Icons.error_outline_rounded,
                        size: kind == 'AUDIO'
                            ? 10
                            : ConversationAppearance.messageStatusIconSize,
                        color: ConversationAppearance.danger,
                      ),
                    ] else if (mine) ...[
                      const SizedBox(width: ConversationAppearance.space4),
                      Icon(
                        message['readAt'] == null
                            ? Icons.check
                            : Icons.done_all,
                        size: kind == 'AUDIO'
                            ? 10
                            : ConversationAppearance.messageStatusIconSize,
                        color: message['readAt'] == null
                            ? AppAppearance.colorFF737373
                            : AppAppearance.colorFF0095F6,
                      ),
                    ],
                    if ((kind == 'VIDEO' || kind == 'DOCUMENT') &&
                        mediaId != null)
                      IconButton(
                        tooltip: 'Compartilhar arquivo',
                        onPressed: () => _shareMedia(message),
                        icon: const Icon(
                          Icons.share_outlined,
                          size: ConversationAppearance.actionIconSize,
                        ),
                        color: ConversationAppearance.messageMeta,
                        constraints:
                            ConversationAppearance.chatMediaActionConstraints,
                      ),
                  ],
                ),
              ),
              _arrivalQuickReplyActions(message),
            ],
          ),
        ),
      ),
    );
  }

  bool _shouldShowArrivalQuickReplies(_ChatMessage message) {
    if (!widget.isClient ||
        widget.isRideInProgress ||
        message['mine'] == true ||
        !isDriverArrivalAutomatedEvent(message['automatedEvent']) ||
        _hasPassengerRespondedAfterArrival(message)) {
      return false;
    }

    final messageId = message['id']?.toString();
    if (messageId == null || messageId.isEmpty) return false;

    final latestArrivalIndex = _messages.lastIndexWhere(
      (candidate) => isDriverArrivalAutomatedEvent(candidate['automatedEvent']),
    );
    if (latestArrivalIndex < 0 ||
        _messages[latestArrivalIndex]['id']?.toString() != messageId) {
      return false;
    }

    return true;
  }

  bool _hasPassengerRespondedAfterArrival(_ChatMessage message) {
    final messageId = message['id']?.toString();
    if (messageId == null || messageId.isEmpty) return false;

    final arrivalIndex = _messages.lastIndexWhere(
      (candidate) =>
          candidate['id']?.toString() == messageId &&
          isDriverArrivalAutomatedEvent(candidate['automatedEvent']),
    );
    if (arrivalIndex < 0) return false;

    return _messages
        .skip(arrivalIndex + 1)
        .any(
          (candidate) => candidate['mine'] == true && candidate['id'] != null,
        );
  }

  bool _shouldHideArrivalPrompt(_ChatMessage message) =>
      widget.isClient &&
      isDriverArrivalAutomatedEvent(message['automatedEvent']) &&
      (widget.isRideInProgress ||
          (widget.rideServiceId != null &&
              _passengerSentMessageServiceId == widget.rideServiceId) ||
          _hasPassengerRespondedAfterArrival(message));

  Widget _arrivalQuickReplyActions(_ChatMessage message) {
    if (!_shouldShowArrivalQuickReplies(message)) {
      return const SizedBox.shrink();
    }

    return Padding(
      key: const ValueKey('ride-chat-arrival-quick-replies'),
      padding: const EdgeInsets.only(top: AppAppearance.spacing8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Responda ao motorista:',
            style: TextStyle(
              color: AppAppearance.colorFF262626,
              fontSize: AppAppearance.fontSizeCaption,
              fontWeight: AppAppearance.fontWeightSemiBold,
            ),
          ),
          const SizedBox(height: AppAppearance.spacing4),
          OutlinedButton(
            key: const ValueKey('ride-chat-arrival-reply-going'),
            onPressed: _canSend && !_sending
                ? () => _sendText(textOverride: 'Já estou indo')
                : null,
            style: AppAppearance.outlinedButtonStyle(
              minimumSize: const Size.fromHeight(
                AppAppearance.controlTouchTarget,
              ),
              foregroundColor: AppAppearance.primary,
            ),
            child: const Text('Já estou indo'),
          ),
          const SizedBox(height: AppAppearance.spacing4),
          OutlinedButton(
            key: const ValueKey('ride-chat-arrival-reply-wait'),
            onPressed: _canSend && !_sending
                ? () => _sendText(textOverride: 'Ok, espere só um pouco')
                : null,
            style: AppAppearance.outlinedButtonStyle(
              minimumSize: const Size.fromHeight(
                AppAppearance.controlTouchTarget,
              ),
              foregroundColor: AppAppearance.primary,
            ),
            child: const Text('Ok, espere só um pouco'),
          ),
        ],
      ),
    );
  }

  Widget _audioUploadStatus(_ChatMessage message, {Color? foregroundColor}) {
    final failed = message['_uploadStatus'] == 'failed';
    final bytes = message['_audioBytes'];
    final contentType = message['_audioContentType']?.toString();
    return ChatAudioUploadIndicator(
      failed: failed,
      foregroundColor: foregroundColor,
      onRetry: _sending || bytes is! Uint8List || contentType == null
          ? null
          : () => _sendMedia(
              kind: 'AUDIO',
              contentType: contentType,
              bytes: bytes,
              localUploadId: message['_localUploadId']?.toString(),
            ),
    );
  }

  Widget _composer() =>
      widget.api == null ? _plainTextComposer() : _rideChatComposer();

  Widget _plainTextComposer() => SafeArea(
    top: false,
    child: Container(
      key: ValueKey('${widget.conversationKeyPrefix}-composer'),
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
                controller: _textController,
                enabled: _canSend && !_sending,
                maxLength: 2000,
                minLines: 1,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                onSubmitted: (_) => _sendText(),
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
            onPressed: !_canSend || _sending ? null : _sendText,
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

  Widget _rideChatComposer() => SafeArea(
    top: false,
    child: Container(
      key: ValueKey('${widget.conversationKeyPrefix}-composer'),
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
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_attachmentsExpanded) _attachmentsCard(),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (_recordedAudioPath != null && _recordedAudioPlayer != null)
                Expanded(
                  child: ChatAudioDraftPreview(
                    playerStateStream: _recordedAudioPlayer!.playerStateStream,
                    positionStream: _recordedAudioPlayer!.positionStream,
                    durationStream: _recordedAudioPlayer!.durationStream,
                    onTogglePlayback: _toggleRecordedAudioPlayback,
                    onSeek: _seekRecordedAudio,
                    duration: _recordedAudioDuration ?? Duration.zero,
                    sending: _sending,
                    onDelete: _discardRecordedAudio,
                    onSend: _sendRecordedAudio,
                  ),
                )
              else if (_recording) ...[
                Expanded(
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 48),
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppAppearance.spacing14,
                    ),
                    alignment: Alignment.centerLeft,
                    decoration: BoxDecoration(
                      color: AppAppearance.colorFFF3F3F3,
                      borderRadius: BorderRadius.circular(
                        AppAppearance.radiusLargePlus,
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.fiber_manual_record,
                          color: ConversationAppearance.danger,
                          size: AppAppearance.layoutSize14,
                        ),
                        const SizedBox(width: AppAppearance.layoutSize8),
                        Expanded(
                          child: Text(
                            'Gravando áudio  ${_durationText(DateTime.now().difference(_recordingStartedAt ?? DateTime.now()))}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppAppearance.colorFF262626,
                              fontWeight: AppAppearance.fontWeightMedium,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Finalizar gravação',
                  onPressed: _stopRecording,
                  icon: const Icon(Icons.stop_circle_outlined),
                  color: ConversationAppearance.danger,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                ),
              ] else ...[
                IconButton.filled(
                  tooltip: 'Tirar foto',
                  onPressed: _sending ? null : _openChatCamera,
                  icon: const Icon(Icons.camera_alt_rounded),
                  style: AppAppearance.iconButtonStyle(
                    backgroundColor: AppAppearance.foodPrimary,
                    foregroundColor: AppAppearance.paletteWhite,
                    disabledBackgroundColor: AppAppearance.colorFF9BB9E8,
                    shape: const CircleBorder(),
                  ),
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                ),
                const SizedBox(width: AppAppearance.layoutSize4),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        constraints: const BoxConstraints(minHeight: 48),
                        decoration: BoxDecoration(
                          color: AppAppearance.colorFFF3F3F3,
                          borderRadius: BorderRadius.circular(
                            AppAppearance.radiusLargePlus,
                          ),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _textController,
                                focusNode: widget.focusNode,
                                autofocus: true,
                                cursorColor: AppAppearance.foodPrimary,
                                minLines: 1,
                                maxLines: 5,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                onChanged: _handleTyping,
                                onSubmitted: (_) => _sendText(),
                                decoration: const InputDecoration(
                                  hintText: 'Mensagem...',
                                  border: InputBorder.none,
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: AppAppearance.spacing16,
                                    vertical: AppAppearance.spacing13,
                                  ),
                                ),
                              ),
                            ),
                            if (_textController.text.trim().isEmpty)
                              IconButton(
                                tooltip: 'Gravar mensagem de voz',
                                onPressed: _sending ? null : _toggleRecording,
                                icon: const Icon(Icons.mic_none_rounded),
                                color: AppAppearance.colorFF262626,
                                constraints: const BoxConstraints(
                                  minWidth: 48,
                                  minHeight: 48,
                                ),
                              )
                            else
                              IconButton.filled(
                                key: const ValueKey(
                                  'ride-chat-send-message-button',
                                ),
                                tooltip: 'Enviar mensagem',
                                onPressed:
                                    _sending ||
                                        _loadingModerationTerms ||
                                        _moderationTermsError != null ||
                                        _hasProhibitedText
                                    ? null
                                    : _sendText,
                                icon: _sending
                                    ? const SizedBox.square(
                                        dimension: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth:
                                              AppAppearance.layoutSize2,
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
                                  disabledBackgroundColor:
                                      AppAppearance.colorFF9BB9E8,
                                  shape: const CircleBorder(),
                                ),
                                constraints: const BoxConstraints(
                                  minWidth: 48,
                                  minHeight: 48,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (_loadingModerationTerms)
                        const Padding(
                          padding: EdgeInsets.only(
                            top: AppAppearance.spacing4,
                            left: AppAppearance.spacing8,
                          ),
                          child: Text(
                            'Carregando verificação de mensagens…',
                            style: TextStyle(
                              color: ConversationAppearance.muted,
                              fontSize: AppAppearance.fontSizeCaptionSmall,
                            ),
                          ),
                        )
                      else if (_moderationTermsError != null)
                        Padding(
                          padding: const EdgeInsets.only(
                            top: AppAppearance.spacing4,
                            left: AppAppearance.spacing8,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _moderationTermsError!,
                                  style: const TextStyle(
                                    color: ConversationAppearance.danger,
                                    fontSize:
                                        AppAppearance.fontSizeCaptionSmall,
                                  ),
                                ),
                              ),
                              TextButton(
                                onPressed: _loadModerationTerms,
                                child: const Text('Tentar'),
                              ),
                            ],
                          ),
                        )
                      else if (_hasProhibitedText)
                        const Padding(
                          padding: EdgeInsets.only(
                            top: AppAppearance.spacing4,
                            left: AppAppearance.spacing8,
                          ),
                          child: Text(
                            'Revise a mensagem antes de enviar.',
                            style: TextStyle(
                              color: ConversationAppearance.danger,
                              fontSize: AppAppearance.fontSizeCaptionSmall,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: _attachmentsExpanded
                      ? 'Fechar opções de anexo'
                      : 'Anexar foto, vídeo ou localização',
                  onPressed: _sending ? null : _toggleAttachments,
                  icon: Icon(
                    _attachmentsExpanded
                        ? Icons.close_rounded
                        : Icons.add_circle_outline_rounded,
                  ),
                  color: AppAppearance.colorFF262626,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    ),
  );

  Widget _chatMessagesArea() => Container(
    color: AppAppearance.surface,
    child: Column(
      children: [
        if (_error != null && _messages.isNotEmpty)
          MaterialBanner(
            content: Text(_error!),
            actions: [
              TextButton(onPressed: _load, child: const Text('Tentar')),
            ],
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _error != null && _messages.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(
                          ConversationAppearance.space24,
                        ),
                        child: Text(_error!, textAlign: TextAlign.center),
                      ),
                      TextButton.icon(
                        onPressed: _load,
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
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.symmetric(
                    vertical: AppAppearance.spacing10,
                    horizontal: AppAppearance.spacing4,
                  ),
                  itemCount: _messages.length,
                  itemBuilder: (_, index) {
                    final message = _messages[_messages.length - index - 1];
                    return KeyedSubtree(
                      key: ValueKey(message['id'] ?? index),
                      child: _messageTile(message),
                    );
                  },
                ),
        ),
      ],
    ),
  );

  Widget _chatComposerArea() =>
      Column(mainAxisSize: MainAxisSize.min, children: [_composer()]);

  _ChatMessage? get _latestIncomingRideMessage {
    for (final message in _messages.reversed) {
      if (message['mine'] != true) return message;
    }
    return null;
  }

  Widget _inlineRideChatPreview() {
    final message = _latestIncomingRideMessage;
    if (message != null && _shouldHideArrivalPrompt(message)) {
      return const SizedBox.shrink();
    }
    if (widget.compactInlinePreview) {
      return AnimatedSize(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeInOut,
        alignment: Alignment.topCenter,
        child: _compactInlineRideChatPreview(message),
      );
    }
    if (message == null) {
      return Material(
        color: AppAppearance.surface,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppAppearance.spacing8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _error!,
                          style: const TextStyle(color: AppAppearance.appRed),
                        ),
                      ),
                      TextButton(onPressed: _load, child: const Text('Tentar')),
                    ],
                  ),
                ),
              SizedBox(
                width: double.infinity,
                child: TextButton.icon(
                  key: const ValueKey('ride-chat-inline-open-button'),
                  onPressed: widget.onReply,
                  style: AppAppearance.textButtonStyle(
                    minimumSize: const Size.fromHeight(
                      AppAppearance.buttonHeight,
                    ),
                    foregroundColor: AppAppearance.primary,
                  ),
                  icon: const Icon(Icons.message_rounded),
                  label: Text(
                    widget.isClient
                        ? 'Conversa com motorista'
                        : 'Conversar com passageiro',
                    style: TextStyle(
                      color: AppAppearance.ink,
                      fontSize: AppAppearance.fontSizeBodyLarge,
                      fontWeight: AppAppearance.fontWeightBold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Material(
      color: AppAppearance.surface,
      child: Container(
        key: const ValueKey('ride-chat-inline-driver-message'),
        margin: const EdgeInsets.symmetric(vertical: AppAppearance.spacing8),
        padding: const EdgeInsets.only(top: AppAppearance.spacing10),
        decoration: BoxDecoration(
          color: AppAppearance.surface,
          borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppAppearance.spacing12,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.mark_chat_unread_rounded,
                    color: AppAppearance.appRed,
                    size: AppAppearance.layoutSize20,
                  ),
                  SizedBox(width: AppAppearance.spacing8),
                  Text(
                    widget.isClient
                        ? 'Mensagem do motorista'
                        : 'Mensagem do passageiro',
                    style: TextStyle(
                      color: AppAppearance.colorFF262626,
                      fontWeight: AppAppearance.fontWeightBold,
                    ),
                  ),
                ],
              ),
            ),
            _messageTile(message, fillAvailableWidth: true),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppAppearance.spacing12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        _error!,
                        style: const TextStyle(color: AppAppearance.appRed),
                      ),
                    ),
                    TextButton(onPressed: _load, child: const Text('Tentar')),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppAppearance.spacing12,
                vertical: AppAppearance.spacing8,
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('ride-chat-inline-reply-button'),
                  onPressed: widget.onReply,
                  style: AppAppearance.filledButtonStyle(
                    minimumSize: const Size.fromHeight(48),
                    backgroundColor: AppAppearance.primary,
                    foregroundColor: AppAppearance.paletteWhite,
                  ),
                  child: const Text('Responder'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _compactInlineRideChatPreview(_ChatMessage? message) {
    if (message == null) {
      if (_error == null) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(top: AppAppearance.spacing8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                _error!,
                style: const TextStyle(color: AppAppearance.appRed),
              ),
            ),
            TextButton(onPressed: _load, child: const Text('Tentar')),
          ],
        ),
      );
    }

    final previewText = rideChatMessagePreviewText(message);
    final showArrivalQuickReplies = _shouldShowArrivalQuickReplies(message);
    return Padding(
      key: const ValueKey('ride-chat-inline-compact-preview'),
      padding: const EdgeInsets.only(top: AppAppearance.spacing8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.mark_chat_unread_rounded,
                color: AppAppearance.primary,
                size: AppAppearance.layoutSize20,
              ),
              const SizedBox(width: AppAppearance.spacing8),
              Expanded(
                child: Text(
                  widget.isClient
                      ? 'Mensagem do motorista'
                      : 'Mensagem do passageiro',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppAppearance.colorFF262626,
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(
              left: AppAppearance.layoutSize28,
              top: AppAppearance.spacing4,
            ),
            child: Row(
              children: [
                Expanded(
                  child: Material(
                    color: AppAppearance.paletteTransparent,
                    child: InkWell(
                      key: const ValueKey(
                        'ride-chat-inline-compact-message-tap',
                      ),
                      onTap: widget.onReply,
                      borderRadius: BorderRadius.circular(
                        AppAppearance.radiusCardSmall,
                      ),
                      child: SizedBox(
                        height: AppAppearance.controlTouchTarget,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(
                            previewText.isEmpty ? 'Nova mensagem' : previewText,
                            key: const ValueKey(
                              'ride-chat-inline-compact-message-text',
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: AppAppearance.colorFF262626,
                              fontSize: AppAppearance.fontSizeBodyCompact,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (!showArrivalQuickReplies) ...[
                  SizedBox(width: AppAppearance.spacing4),
                  SizedBox(
                    width: 96,
                    height: AppAppearance.controlTouchTarget,
                    child: TextButton(
                      key: const ValueKey(
                        'ride-chat-inline-compact-reply-button',
                      ),
                      onPressed: widget.onReply,
                      style: AppAppearance.textButtonStyle(
                        minimumSize: Size.fromHeight(
                          AppAppearance.controlTouchTarget,
                        ),
                        padding: EdgeInsets.zero,
                        alignment: Alignment.centerRight,
                        foregroundColor: AppAppearance.primary,
                      ),
                      child: const Text('Responder'),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (showArrivalQuickReplies)
            Padding(
              padding: const EdgeInsets.only(left: AppAppearance.layoutSize28),
              child: _arrivalQuickReplyActions(message),
            ),
        ],
      ),
    );
  }

  Widget _chatBody() => Column(
    children: [
      Expanded(child: _chatMessagesArea()),
      if (!_canSend && !_loading)
        const Padding(
          padding: EdgeInsets.all(AppAppearance.spacing12),
          child: Text(
            'Esta conversa está disponível apenas para consulta.',
            style: TextStyle(color: AppAppearance.colorFF737373),
          ),
        ),
      _chatComposerArea(),
    ],
  );

  Widget _chatTitle() => Row(
    children: [
      if (widget.avatarUrl != null || widget.avatarSeed != null) ...[
        Stack(
          children: [
            ConversationAvatar(
              url: widget.avatarUrl,
              seed: widget.avatarSeed,
              radius: ConversationAppearance.conversationAvatarRadius,
            ),
            if (_online)
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: ConversationAppearance.onlineIndicatorSize,
                  height: ConversationAppearance.onlineIndicatorSize,
                  decoration: BoxDecoration(
                    color: ConversationAppearance.online,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Theme.of(context).scaffoldBackgroundColor,
                      width: ConversationAppearance.avatarOnlineBorderWidth,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(width: ConversationAppearance.space10),
      ],
      Expanded(
        child: Column(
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
            if (widget.subtitle != null || widget.showPresence)
              Text(
                widget.subtitle ?? _statusText,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: _online
                      ? ConversationAppearance.onlineStrong
                      : ConversationAppearance.muted,
                  fontSize: AppAppearance.fontSizeCaption,
                ),
              ),
          ],
        ),
      ),
    ],
  );

  Widget _embeddedHeader() => Material(
    color: AppAppearance.surface,
    child: Container(
      key: ValueKey('${widget.conversationKeyPrefix}-header'),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppAppearance.colorFFEFEFEF)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: ConversationAppearance.space12,
          vertical: ConversationAppearance.space6,
        ),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Recolher conversa',
              onPressed: widget.onClose,
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
              constraints: ConversationAppearance.chatActionConstraints,
            ),
            Expanded(child: _chatTitle()),
            IconButton(
              tooltip: 'Sair do chat',
              onPressed: widget.onClose,
              icon: const Icon(Icons.close_rounded),
              constraints: ConversationAppearance.chatActionConstraints,
            ),
          ],
        ),
      ),
    ),
  );

  Widget _sharedConversationHeader() => Material(
    color: AppAppearance.surface,
    child: Container(
      key: ValueKey('${widget.conversationKeyPrefix}-header'),
      height: kToolbarHeight,
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppAppearance.colorFFEFEFEF)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: widget.embedded ? 'Fechar conversa' : 'Voltar',
            onPressed: widget.onClose,
            icon: const Icon(Icons.arrow_back_rounded),
            constraints: ConversationAppearance.chatActionConstraints,
          ),
          Expanded(child: _chatTitle()),
          IconButton(
            tooltip: 'Atualizar conversa',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
            constraints: ConversationAppearance.chatActionConstraints,
          ),
        ],
      ),
    ),
  );

  Widget _rideChatHeader() => Material(
    color: AppAppearance.surface,
    child: Container(
      key: const ValueKey('ride-chat-header'),
      height: kToolbarHeight,
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: AppAppearance.colorFFEFEFEF)),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Voltar',
            onPressed: () => GoRouter.of(
              context,
            ).go(widget.isClient ? '/client/home' : '/provider/home'),
            icon: const Icon(Icons.arrow_back_rounded),
            constraints: ConversationAppearance.chatActionConstraints,
          ),
          Expanded(child: _chatTitle()),
          IconButton(
            tooltip: 'Atualizar conversa',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
            constraints: ConversationAppearance.chatActionConstraints,
          ),
        ],
      ),
    ),
  );

  Widget _databaseRideChatLayout() => SafeArea(
    top: !widget.embedded,
    child: ScreenLayoutBody(
      screenKey: widget.isClient ? 'client_ride_chat' : 'provider_ride_chat',
      tokenProvider: _api.token,
      client: widget.layoutClient,
      expandNativeContent: false,
      renderScreenTitle: false,
      useChildWhenUnconfigured: true,
      nativeSlots: {
        'ride_chat_header': (_, _) =>
            widget.embedded ? _embeddedHeader() : _rideChatHeader(),
        'ride_chat_messages': (_, _) => _chatMessagesArea(),
        'ride_chat_composer': (_, _) => _chatComposerArea(),
      },
      child: Column(
        children: [
          widget.embedded ? _embeddedHeader() : _rideChatHeader(),
          Expanded(child: _chatBody()),
        ],
      ),
    ),
  );

  Widget _sharedConversationLayout() => SafeArea(
    top: !widget.embedded,
    child: Column(
      children: [
        _sharedConversationHeader(),
        Expanded(child: _chatBody()),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (widget.inlinePreview) {
      return _inlineRideChatPreview();
    }
    if (widget.rideServiceId == null) {
      final layout = Material(
        color: AppAppearance.surface,
        child: _sharedConversationLayout(),
      );
      return widget.embedded
          ? layout
          : Scaffold(resizeToAvoidBottomInset: true, body: layout);
    }
    if (widget.embedded) {
      return Material(
        color: AppAppearance.surface,
        child: _databaseRideChatLayout(),
      );
    }
    return Scaffold(body: _databaseRideChatLayout());
  }
}

class _ChatAudioPlayer extends StatefulWidget {
  const _ChatAudioPlayer({
    required this.api,
    required this.mediaPath,
    this.fillAvailableWidth = false,
    this.foregroundColor,
    this.accentColor,
  });

  final ProviderApi api;
  final String mediaPath;
  final bool fillAvailableWidth;
  final Color? foregroundColor;
  final Color? accentColor;

  @override
  State<_ChatAudioPlayer> createState() => _ChatAudioPlayerState();
}

class _ChatAudioPlayerState extends State<_ChatAudioPlayer> {
  late final AudioPlayer _player;
  File? _audioFile;
  String? _error;
  bool _loading = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _player = AudioPlayer();
  }

  @override
  void dispose() {
    unawaited(_disposeAudio());
    super.dispose();
  }

  Future<void> _disposeAudio() async {
    await _player.dispose();
    final file = _audioFile;
    if (file != null && await file.exists()) await file.delete();
  }

  Future<void> _loadAudio({bool autoplay = false}) async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      await _player.stop();
      final previousFile = _audioFile;
      _audioFile = null;
      if (previousFile != null && await previousFile.exists()) {
        await previousFile.delete();
      }

      final bytes = await widget.api.downloadBytes(widget.mediaPath);
      if (!mounted) return;
      final directory = await getTemporaryDirectory();
      final file = File(
        path.join(
          directory.path,
          'ride-chat-audio-${DateTime.now().microsecondsSinceEpoch}.m4a',
        ),
      );
      await file.writeAsBytes(bytes, flush: true);
      if (!mounted) {
        await file.delete();
        return;
      }
      _audioFile = file;
      await _player.setFilePath(file.path);
      _loaded = true;
      if (mounted) {
        setState(() {
          _loading = false;
          _error = null;
        });
      }
      if (autoplay) unawaited(_playLoadedAudio());
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = _chatError(error);
        });
      }
    }
  }

  Future<void> _playLoadedAudio() async {
    try {
      final duration = _player.duration;
      if (_player.processingState == ProcessingState.completed ||
          (duration != null && _player.position >= duration)) {
        await _player.seek(Duration.zero);
      }
      await _player.play();
    } catch (error) {
      if (mounted) setState(() => _error = _chatError(error));
    }
  }

  Future<void> _togglePlayback(bool playing) async {
    try {
      if (playing) {
        await _player.pause();
      } else if (!_loaded) {
        await _loadAudio(autoplay: true);
      } else {
        await _playLoadedAudio();
      }
    } catch (error) {
      if (mounted) setState(() => _error = _chatError(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final playerWidth = widget.fillAvailableWidth
        ? double.infinity
        : ConversationAppearance.audioPlayerWidth;
    if (_error != null) {
      return SizedBox(
        width: playerWidth,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                'Não foi possível carregar o áudio.',
                style: TextStyle(color: widget.foregroundColor),
              ),
            ),
            IconButton(
              tooltip: 'Tentar carregar o áudio novamente',
              onPressed: _loading ? null : () => _loadAudio(autoplay: true),
              icon: const Icon(Icons.refresh_rounded),
            ),
          ],
        ),
      );
    }
    if (_loading) {
      return SizedBox(
        width: playerWidth,
        height: ConversationAppearance.touchTargetSize,
        child: Center(
          child: SizedBox.square(
            dimension: ConversationAppearance.iconSmall,
            child: CircularProgressIndicator(
              strokeWidth: ConversationAppearance.progressStrokeWidth,
              color: widget.accentColor,
            ),
          ),
        ),
      );
    }
    return SizedBox(
      key: const ValueKey('chat-audio-player-control'),
      width: playerWidth,
      height: ConversationAppearance.chatActionConstraints.minHeight,
      child: Row(
        children: [
          StreamBuilder<PlayerState>(
            stream: _player.playerStateStream,
            builder: (context, snapshot) {
              final playing = snapshot.data?.playing ?? false;
              return IconButton(
                tooltip: playing ? 'Pausar áudio' : 'Reproduzir áudio',
                onPressed: () => _togglePlayback(playing),
                icon: Icon(
                  playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  color: widget.accentColor ?? ConversationAppearance.primary,
                ),
                constraints: ConversationAppearance.chatActionConstraints,
              );
            },
          ),
          Expanded(
            child: StreamBuilder<Duration?>(
              stream: _player.durationStream,
              builder: (context, durationSnapshot) {
                final duration = durationSnapshot.data ?? Duration.zero;
                return StreamBuilder<Duration>(
                  stream: _player.positionStream,
                  builder: (context, positionSnapshot) {
                    final position = positionSnapshot.data ?? Duration.zero;
                    final max = duration.inMilliseconds.toDouble();
                    return StreamBuilder<PlayerState>(
                      stream: _player.playerStateStream,
                      builder: (context, playerSnapshot) {
                        final isPlaying = playerSnapshot.data?.playing == true;
                        final hasStarted = position > Duration.zero;
                        final elapsed = isPlaying || hasStarted
                            ? position
                            : duration;
                        return Row(
                          children: [
                            Expanded(
                              child: SizedBox(
                                height: AppAppearance.layoutSize32,
                                child: SliderTheme(
                                  data: SliderTheme.of(context).copyWith(
                                    trackHeight: 2,
                                    activeTrackColor: widget.accentColor,
                                    thumbColor: widget.accentColor,
                                    overlayShape:
                                        SliderComponentShape.noOverlay,
                                    thumbShape: const RoundSliderThumbShape(
                                      enabledThumbRadius: 5,
                                    ),
                                  ),
                                  child: Slider(
                                    value: max == 0
                                        ? 0
                                        : position.inMilliseconds
                                              .toDouble()
                                              .clamp(0, max),
                                    max: max > 0 ? max : 1,
                                    onChanged: max == 0
                                        ? null
                                        : (value) => _player.seek(
                                            Duration(
                                              milliseconds: value.round(),
                                            ),
                                          ),
                                  ),
                                ),
                              ),
                            ),
                            SizedBox(
                              width: AppAppearance.layoutSize68,
                              child: Text(
                                _audioSecondsText(elapsed),
                                textAlign: TextAlign.center,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(
                                      fontSize: AppAppearance.fontSizeMicro,
                                      color: widget.foregroundColor,
                                    ),
                              ),
                            ),
                          ],
                        );
                      },
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ChatVideoPlayer extends StatefulWidget {
  const _ChatVideoPlayer({required this.url, required this.headers});

  final String url;
  final Map<String, String> headers;

  @override
  State<_ChatVideoPlayer> createState() => _ChatVideoPlayerState();
}

class _ChatVideoPlayerState extends State<_ChatVideoPlayer> {
  late final VideoPlayerController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller =
        VideoPlayerController.networkUrl(
            Uri.parse(widget.url),
            httpHeaders: widget.headers,
          )
          ..initialize()
              .then((_) {
                if (mounted) setState(() {});
              })
              .catchError((error) {
                if (mounted) setState(() => _error = _chatError(error));
              });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_error != null) {
      return const Text('Não foi possível carregar o vídeo.');
    }
    if (!_controller.value.isInitialized) {
      return const SizedBox(
        width: ConversationAppearance.videoPlayerWidth,
        height: ConversationAppearance.mediaPlaceholderHeight,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return SizedBox(
      width: ConversationAppearance.videoPlayerWidth,
      child: AspectRatio(
        aspectRatio: _controller.value.aspectRatio,
        child: Stack(
          alignment: Alignment.center,
          children: [
            VideoPlayer(_controller),
            IconButton.filledTonal(
              tooltip: _controller.value.isPlaying
                  ? 'Pausar vídeo'
                  : 'Reproduzir vídeo',
              onPressed: () {
                setState(() {
                  if (_controller.value.isPlaying) {
                    _controller.pause();
                  } else {
                    _controller.play();
                  }
                });
              },
              icon: Icon(
                _controller.value.isPlaying
                    ? Icons.pause_rounded
                    : Icons.play_arrow_rounded,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ChatImage extends StatefulWidget {
  const _ChatImage({
    required this.api,
    required this.mediaId,
    required this.mediaPath,
  });

  final ProviderApi api;
  final String mediaId;
  final String mediaPath;

  @override
  State<_ChatImage> createState() => _ChatImageState();
}

class _ChatImageState extends State<_ChatImage> {
  late Future<Uint8List> _image;

  @override
  void initState() {
    super.initState();
    _image = widget.api.downloadBytes('${widget.mediaPath}/${widget.mediaId}');
  }

  @override
  void didUpdateWidget(covariant _ChatImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaId != widget.mediaId ||
        oldWidget.mediaPath != widget.mediaPath) {
      _image = widget.api.downloadBytes(
        '${widget.mediaPath}/${widget.mediaId}',
      );
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _image,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const SizedBox(
          width: ConversationAppearance.mediaPlaceholderWidth,
          height: ConversationAppearance.mediaPlaceholderHeight,
          child: Center(child: Icon(Icons.broken_image_outlined)),
        );
      }
      if (!snapshot.hasData) {
        return const SizedBox(
          width: ConversationAppearance.mediaPlaceholderWidth,
          height: ConversationAppearance.mediaPlaceholderHeight,
          child: Center(child: CircularProgressIndicator()),
        );
      }
      return Image.memory(
        snapshot.data!,
        width: ConversationAppearance.imagePreviewWidth,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const Icon(
          Icons.broken_image_outlined,
          size: ConversationAppearance.imagePlaceholderIconSize,
        ),
      );
    },
  );
}

String _durationText(Duration duration) =>
    '${duration.inMinutes.remainder(60).toString().padLeft(2, '0')}:${duration.inSeconds.remainder(60).toString().padLeft(2, '0')}';

String _audioSecondsText(Duration duration) {
  final seconds = duration.inSeconds == 0 && duration > Duration.zero
      ? 1
      : duration.inSeconds;
  return '$seconds ${seconds == 1 ? 'segundo' : 'segundos'}';
}
