import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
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
import '../../services/chat_moderation.dart';
import '../../services/provider_api.dart';
import '../../services/ws_service.dart';
import '../../widgets/app_ui/app_button.dart';
import '../../widgets/app_ui/app_dialog.dart';
import '../../widgets/screen_layout_body.dart';
import 'driver_social_screens.dart';
import 'ride_chat_camera_page.dart';

typedef _ChatMessage = Map<String, dynamic>;

List<_ChatMessage> _chatMessages(dynamic value) => value is List
    ? value
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList()
    : <_ChatMessage>[];

String _chatError(Object error) =>
    error.toString().replaceFirst('Exception: ', '');

class DriverSocialChatPage extends StatefulWidget {
  const DriverSocialChatPage({
    super.key,
    required this.api,
    required this.messagePath,
    required this.title,
    this.avatarUrl,
    this.avatarSeed,
    this.counterpartId,
    this.isGroup = false,
    this.rideServiceId,
    this.useRideChatLayout = false,
    this.inlinePreview = false,
    this.mediaPath,
    this.sharedWebSocket,
    this.onReply,
    this.embedded = false,
    this.onClose,
    this.textController,
    this.focusNode,
    this.layoutClient,
  });

  final ProviderApi api;
  final String messagePath;
  final String title;
  final Object? avatarUrl;
  final Object? avatarSeed;
  final String? counterpartId;
  final bool isGroup;
  final String? rideServiceId;
  final bool useRideChatLayout;
  final bool inlinePreview;
  final String? mediaPath;
  final WsService? sharedWebSocket;
  final VoidCallback? onReply;
  final bool embedded;
  final VoidCallback? onClose;
  final TextEditingController? textController;
  final FocusNode? focusNode;
  final http.Client? layoutClient;

  @override
  State<DriverSocialChatPage> createState() => _DriverSocialChatPageState();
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
          color: foregroundColor ?? DriverSocialAppearance.primary,
        ),
        const SizedBox(width: DriverSocialAppearance.space8),
        Expanded(
          child: Text(
            failed ? 'Falha ao enviar áudio' : 'Enviando áudio…',
            style: TextStyle(
              color: foregroundColor ?? DriverSocialAppearance.messageText,
              fontWeight: failed
                  ? DriverSocialAppearance.strongWeight
                  : AppAppearance.fontWeightNormal,
            ),
          ),
        ),
        if (failed)
          IconButton(
            tooltip: 'Tentar enviar áudio novamente',
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            color: foregroundColor ?? DriverSocialAppearance.primary,
            constraints: DriverSocialAppearance.chatMediaActionConstraints,
          )
        else
          SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(
              strokeWidth: DriverSocialAppearance.progressStrokeWidth,
              color: foregroundColor ?? DriverSocialAppearance.primary,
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
      color: DriverSocialAppearance.messageBackground,
      borderRadius: BorderRadius.circular(
        DriverSocialAppearance.defaultInputRadius,
      ),
      border: Border.all(color: DriverSocialAppearance.border),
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
                color: DriverSocialAppearance.primary,
              ),
              constraints: DriverSocialAppearance.chatActionConstraints,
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
          color: DriverSocialAppearance.danger,
          constraints: DriverSocialAppearance.chatActionConstraints,
        ),
        IconButton.filled(
          key: const ValueKey('ride-chat-send-audio-button'),
          tooltip: 'Enviar áudio',
          onPressed: sending ? null : onSend,
          icon: sending
              ? const SizedBox.square(
                  dimension: DriverSocialAppearance.iconSmall,
                  child: CircularProgressIndicator(
                    strokeWidth: DriverSocialAppearance.progressStrokeWidth,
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
          constraints: DriverSocialAppearance.chatActionConstraints,
        ),
      ],
    ),
  );
}

class _DriverSocialChatPageState extends State<DriverSocialChatPage>
    with WidgetsBindingObserver {
  late final TextEditingController _textController;
  late final bool _ownsTextController;
  final _imagePicker = ImagePicker();
  final _recorder = AudioRecorder();
  final _messages = <_ChatMessage>[];
  final _prohibitedChatTerms = <String>{};
  late final WsService _ws;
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
  bool _typing = false;
  bool _presenceFailed = false;
  bool _recording = false;
  bool _rideChatClosed = false;
  bool _loadingModerationTerms = true;
  String? _moderationTermsError;
  int _onlineCount = 0;

  bool get _hasProhibitedText => ChatModeration.containsProhibitedText(
    _textController.text,
    _prohibitedChatTerms,
  );

  String? get _threadId =>
      RegExp(
        r'/driver-network/(?:conversations|groups)/([0-9a-f-]+)/messages',
        caseSensitive: false,
      ).firstMatch(widget.messagePath)?.group(1) ??
      RegExp(
        r'/services/([0-9a-f-]+)/chat/messages',
        caseSensitive: false,
      ).firstMatch(widget.messagePath)?.group(1);

  String get _mediaPath => widget.mediaPath ?? '/driver-network/media';

  bool get _isPassengerRideChat =>
      widget.useRideChatLayout && widget.rideServiceId != null;

  Map<String, String> get _authHeaders {
    final token = widget.api.token();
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
        WsService(
          tokenProvider: widget.api.token,
          dispatchChannel: widget.rideServiceId == null,
          serviceId: widget.rideServiceId,
        );
    _eventSubscription = _ws.events.listen(_handleRealtimeEvent);
    if (_ownsWebSocket) _ws.connect();
    if (widget.rideServiceId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final selection = TextSelection.collapsed(
          offset: _textController.text.length,
        );
        _textController.selection = selection;
        widget.focusNode?.requestFocus();
      });
    }
    _refreshTimer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
    _loadModerationTerms();
    _load();
    if (!widget.isGroup) {
      _setPresence(online: true);
      _presenceTimer = Timer.periodic(
        const Duration(seconds: 25),
        (_) => _setPresence(online: true),
      );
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
    if (_ownsWebSocket) _ws.dispose();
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
    if (!widget.isGroup) unawaited(_setPresence(online: false));
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (widget.isGroup) return;
    if (state == AppLifecycleState.resumed) {
      _ws.connect();
      _setPresence(online: true);
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _typingTimer?.cancel();
      _typingStopTimer?.cancel();
      if (_recording) unawaited(_stopRecording());
      unawaited(_recordedAudioPlayer?.pause());
      _setPresence(online: false, isTyping: false);
    }
  }

  void _handleRealtimeEvent(Map<String, dynamic> event) {
    final eventName = event['event'] ?? event['type'];
    final rawData = event['data'] ?? event['payload'];
    if (rawData is! Map) return;
    final data = Map<String, dynamic>.from(rawData);
    if (widget.rideServiceId != null) {
      if (data['serviceId'] != widget.rideServiceId) return;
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
      return;
    }
    if (eventName == 'driver-network:updated' &&
        data['connectionId'] == _threadId) {
      _load();
      return;
    }
    if (eventName != 'driver-network:presence') return;
    if (widget.isGroup) {
      _load();
      return;
    }
    if (data['providerId'] != widget.counterpartId || !mounted) return;
    setState(() {
      _online = data['online'] == true;
      _typing =
          data['typingTargetId'] == _threadId && data['typingUntil'] != null;
    });
  }

  bool _isRideChatClosed(Object error) =>
      widget.rideServiceId != null &&
      error.toString().toLowerCase().contains(
        'chat desta corrida está encerrado',
      );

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
    if (mounted) {
      setState(() {
        _loadingModerationTerms = true;
        _moderationTermsError = null;
      });
    }
    try {
      final response = await widget.api.request(
        'GET',
        '/chat/moderation/terms',
      );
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
      final response = Map<String, dynamic>.from(
        await widget.api.request('GET', widget.messagePath) as Map,
      );
      final presence = response['presence'] is Map
          ? Map<String, dynamic>.from(response['presence'] as Map)
          : <String, dynamic>{};
      if (!mounted) return;
      setState(() {
        final messages = _chatMessages(response['messages']);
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
        _online = presence['isOnline'] == true;
        _typing = presence['isTyping'] == true;
        _onlineCount = (presence['onlineCount'] as num?)?.toInt() ?? 0;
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

  Future<void> _setPresence({required bool online, bool? isTyping}) async {
    if (widget.isGroup || _threadId == null) return;
    try {
      final path = widget.rideServiceId == null
          ? '/driver-network/presence'
          : '/services/${widget.rideServiceId}/chat/presence';
      final body = <String, dynamic>{'online': online};
      if (isTyping != null) {
        body['isTyping'] = isTyping;
        if (widget.rideServiceId == null) body['typingTargetId'] = _threadId;
      }
      await widget.api.request('POST', path, body);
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
    if (widget.isGroup) return;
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

  Future<void> _sendText() async {
    final text = _textController.text.trim();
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
      await widget.api.request('POST', widget.messagePath, {
        'kind': 'TEXT',
        'body': text,
      });
      _textController.clear();
      if (!widget.isGroup) _setPresence(online: true, isTyping: false);
      await _load();
    } catch (error) {
      if (mounted) _handleChatError(error);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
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
        await widget.api.request('POST', _mediaPath, {
              'mediaType': kind,
              'contentType': contentType,
              'sizeBytes': bytes.length,
            })
            as Map,
      );
      mediaId = reservation['id'].toString();
      await widget.api.uploadBytes(
        reservation['uploadPath'].toString(),
        bytes,
        contentType: contentType,
      );
      final messageResponse = await widget.api.request(
        'POST',
        widget.messagePath,
        {'kind': kind, 'mediaId': mediaId},
      );
      attached = true;
      succeeded = true;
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
          await widget.api.request('DELETE', '$_mediaPath/$mediaId');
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

  Future<void> _openChatCamera() async {
    try {
      final media = await Navigator.of(context).push<RideChatMediaSelection>(
        MaterialPageRoute<RideChatMediaSelection>(
          builder: (_) => const RideChatCameraPage(),
        ),
      );
      if (media == null || !mounted) return;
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
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw Exception('Ative o serviço de localização para compartilhar.');
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception('Permita o acesso à localização para compartilhar.');
      }
      final position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.medium,
          timeLimit: Duration(seconds: 15),
        ),
      );
      await widget.api.request('POST', widget.messagePath, {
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
      final bytes = await widget.api.downloadBytes('$_mediaPath/$mediaId');
      final contentType =
          message['mediaContentType']?.toString() ?? 'video/mp4';
      final extension = switch (contentType) {
        'video/webm' => 'webm',
        'video/quicktime' => 'mov',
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

  Future<void> _showAttachments() async {
    await showAppFullScreenBottomSheet<void>(
      context: context,
      backgroundColor: AppAppearance.surface,
      barrierColor: AppAppearance.paletteBlack54,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            DriverSocialAppearance.space12,
            DriverSocialAppearance.space4,
            DriverSocialAppearance.space12,
            DriverSocialAppearance.space12,
          ),
          child: GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: DriverSocialAppearance.space10,
            crossAxisSpacing: DriverSocialAppearance.space10,
            childAspectRatio: 1,
            children: [
              _attachmentOption(
                icon: Icons.camera_alt_outlined,
                label: 'Tirar foto',
                onTap: () {
                  Navigator.pop(context);
                  _openChatCamera();
                },
              ),
              _attachmentOption(
                icon: Icons.photo_library_outlined,
                label: 'Foto ou vídeo',
                onTap: () {
                  Navigator.pop(context);
                  _pickChatMedia();
                },
              ),
              _attachmentOption(
                icon: Icons.location_on_outlined,
                label: 'Compartilhar localização',
                onTap: () {
                  Navigator.pop(context);
                  _sendLocation();
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _attachmentOption({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) => Material(
    color: AppAppearance.surface,
    borderRadius: BorderRadius.circular(DriverSocialAppearance.listItemRadius),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(
        DriverSocialAppearance.listItemRadius,
      ),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(
            DriverSocialAppearance.listItemRadius,
          ),
          border: Border.all(color: DriverSocialAppearance.border),
        ),
        padding: const EdgeInsets.all(DriverSocialAppearance.space8),
        child: AppButtonContent(
          leading: Container(
            width: AppAppearance.layoutSize44,
            height: AppAppearance.layoutSize44,
            decoration: const BoxDecoration(
              color: AppAppearance.surface,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: DriverSocialAppearance.primary),
          ),
          label: Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: DriverSocialAppearance.ink,
              fontSize: AppAppearance.fontSizeCaption,
              fontWeight: AppAppearance.fontWeightMedium,
            ),
          ),
          gap: DriverSocialAppearance.space8,
          expandLabel: true,
        ),
      ),
    ),
  );

  String get _statusText {
    if (_presenceFailed) return 'Presença indisponível';
    if (widget.isGroup) return '$_onlineCount online';
    if (_typing) return 'digitando...';
    return _online ? 'online' : 'offline';
  }

  Widget _messageTile(_ChatMessage message, {bool expandAudioMessage = false}) {
    final mine = message['mine'] == true;
    final passengerChat = _isPassengerRideChat;
    final kind = message['kind']?.toString() ?? 'TEXT';
    final fullWidthAudio = expandAudioMessage && kind == 'AUDIO';
    final outgoingAudio = passengerChat && mine && kind == 'AUDIO';
    final uploadStatus = message['_uploadStatus']?.toString();
    final createdAt = DateTime.tryParse(message['createdAt']?.toString() ?? '');
    final time = createdAt == null ? '' : DateFormat('HH:mm').format(createdAt);
    final mediaId = message['mediaId']?.toString();
    final messageId = message['id']?.toString() ?? 'local';
    final outgoingTextColor = passengerChat
        ? AppAppearance.colorFF262626
        : DriverSocialAppearance.messageText;
    final incomingBubbleColor = passengerChat
        ? AppAppearance.colorFFF0F0F0
        : DriverSocialAppearance.messageBackground;
    final outgoingMetaColor = passengerChat
        ? AppAppearance.colorFF737373
        : DriverSocialAppearance.messageMeta;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: fullWidthAudio
              ? double.infinity
              : MediaQuery.sizeOf(context).width *
                    DriverSocialAppearance.chatImageMaxWidthFactor,
        ),
        child: Container(
          key: kind == 'AUDIO'
              ? const ValueKey('chat-audio-message-bubble')
              : passengerChat
              ? ValueKey('ride-chat-instagram-bubble-$messageId')
              : null,
          width: fullWidthAudio ? double.infinity : null,
          margin: fullWidthAudio
              ? const EdgeInsets.symmetric(vertical: AppAppearance.spacing4)
              : DriverSocialAppearance.chatBubbleMargin,
          padding: kind == 'AUDIO'
              ? const EdgeInsets.symmetric(horizontal: AppAppearance.spacing2)
              : passengerChat
              ? const EdgeInsets.symmetric(
                  horizontal: AppAppearance.spacing14,
                  vertical: AppAppearance.spacing10,
                )
              : DriverSocialAppearance.chatBubblePadding,
          decoration: BoxDecoration(
            color: passengerChat
                ? incomingBubbleColor
                : DriverSocialAppearance.messageBackground,
            border: !passengerChat && mine
                ? Border.all(
                    color: DriverSocialAppearance.outgoingMessageBorder,
                    width: DriverSocialAppearance.bubbleBorderWidth,
                  )
                : null,
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(
                passengerChat
                    ? AppAppearance.radiusXLarge
                    : DriverSocialAppearance.messageCornerRadius,
              ),
              topRight: Radius.circular(
                passengerChat
                    ? AppAppearance.radiusXLarge
                    : DriverSocialAppearance.messageCornerRadius,
              ),
              bottomLeft: Radius.circular(
                passengerChat
                    ? (mine
                          ? AppAppearance.radiusXLarge
                          : AppAppearance.radiusTightest)
                    : (mine
                          ? DriverSocialAppearance.messageCornerRadius
                          : DriverSocialAppearance.messageTailRadius),
              ),
              bottomRight: Radius.circular(
                passengerChat
                    ? (mine
                          ? AppAppearance.radiusTightest
                          : AppAppearance.radiusXLarge)
                    : (mine
                          ? DriverSocialAppearance.messageTailRadius
                          : DriverSocialAppearance.messageCornerRadius),
              ),
            ),
            boxShadow: passengerChat
                ? null
                : const [DriverSocialAppearance.bubbleShadow],
          ),
          child: Column(
            crossAxisAlignment: mine
                ? CrossAxisAlignment.end
                : CrossAxisAlignment.start,
            children: [
              if (!mine && widget.isGroup && message['name'] != null)
                Padding(
                  padding: const EdgeInsets.only(
                    bottom: DriverSocialAppearance.space4,
                  ),
                  child: Text(
                    message['name'].toString(),
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: DriverSocialAppearance.ink,
                      fontWeight: DriverSocialAppearance.strongWeight,
                    ),
                  ),
                ),
              if (kind == 'IMAGE' && mediaId != null)
                ClipRRect(
                  borderRadius: BorderRadius.circular(
                    DriverSocialAppearance.listItemRadius,
                  ),
                  child: _ChatImage(
                    api: widget.api,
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
                      api: widget.api,
                      mediaPath: '$_mediaPath/$mediaId',
                      fillAvailableWidth: fullWidthAudio,
                      foregroundColor: outgoingAudio
                          ? AppAppearance.colorFF262626
                          : null,
                      accentColor: outgoingAudio
                          ? AppAppearance.colorFF262626
                          : null,
                    ),
                    if (!mine &&
                        (message['body']?.toString().trim().isNotEmpty ??
                            false) &&
                        message['body'] != 'Arquivo de audio') ...[
                      const SizedBox(height: AppAppearance.spacing8),
                      Text(
                        'Transcrição: ${message['body']}',
                        style: const TextStyle(
                          color: AppAppearance.colorFF262626,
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
              else if (kind == 'LOCATION')
                TextButton.icon(
                  onPressed: () => _openLocation(message),
                  icon: const Icon(Icons.location_on_outlined),
                  label: const Text('Abrir localização'),
                  style: passengerChat && mine
                      ? AppAppearance.textButtonStyle(
                          foregroundColor: AppAppearance.colorFF262626,
                        )
                      : null,
                )
              else
                Text(
                  message['body']?.toString() ?? '',
                  style: TextStyle(
                    color: mine && passengerChat
                        ? outgoingTextColor
                        : passengerChat
                        ? AppAppearance.colorFF262626
                        : DriverSocialAppearance.messageText,
                    fontSize: passengerChat ? 15 : null,
                    height: passengerChat ? 1.35 : null,
                  ),
                ),
              if (message['automatedEvent'] == 'DRIVER_ARRIVED') ...[
                const SizedBox(height: DriverSocialAppearance.space4),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.smartphone_rounded,
                      size: AppAppearance.layoutSize12,
                      color: DriverSocialAppearance.messageMeta,
                    ),
                    const SizedBox(width: DriverSocialAppearance.space4),
                    Text(
                      'Mensagem enviada automaticamente pelo app',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: passengerChat && mine
                            ? outgoingMetaColor
                            : DriverSocialAppearance.messageMeta,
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
                        color: passengerChat && !outgoingAudio
                            ? (mine
                                  ? outgoingMetaColor
                                  : AppAppearance.colorFF737373)
                            : outgoingAudio
                            ? AppAppearance.colorFF737373
                            : DriverSocialAppearance.messageMeta,
                        fontSize: kind == 'AUDIO' ? 10 : null,
                        height: kind == 'AUDIO' ? 1 : null,
                      ),
                    ),
                    if (mine && uploadStatus == 'uploading') ...[
                      const SizedBox(width: DriverSocialAppearance.space4),
                      Icon(
                        Icons.schedule_rounded,
                        size: kind == 'AUDIO'
                            ? 10
                            : DriverSocialAppearance.messageStatusIconSize,
                        color: passengerChat && !outgoingAudio
                            ? outgoingMetaColor
                            : outgoingAudio
                            ? AppAppearance.colorFF737373
                            : DriverSocialAppearance.messageMeta,
                      ),
                    ] else if (mine && uploadStatus == 'failed') ...[
                      const SizedBox(width: DriverSocialAppearance.space4),
                      Icon(
                        Icons.error_outline_rounded,
                        size: kind == 'AUDIO'
                            ? 10
                            : DriverSocialAppearance.messageStatusIconSize,
                        color: DriverSocialAppearance.danger,
                      ),
                    ] else if (mine) ...[
                      const SizedBox(width: DriverSocialAppearance.space4),
                      Icon(
                        message['readAt'] == null
                            ? Icons.check
                            : Icons.done_all,
                        size: kind == 'AUDIO'
                            ? 10
                            : DriverSocialAppearance.messageStatusIconSize,
                        color: outgoingAudio
                            ? AppAppearance.colorFF737373
                            : passengerChat && message['readAt'] != null
                            ? AppAppearance.colorFF0095F6
                            : passengerChat
                            ? AppAppearance.colorFF737373
                            : DriverSocialAppearance.secondary,
                      ),
                    ],
                    if (kind == 'VIDEO' && mediaId != null)
                      IconButton(
                        tooltip: 'Compartilhar arquivo',
                        onPressed: () => _shareMedia(message),
                        icon: const Icon(
                          Icons.share_outlined,
                          size: DriverSocialAppearance.actionIconSize,
                        ),
                        color: DriverSocialAppearance.messageMeta,
                        constraints:
                            DriverSocialAppearance.chatMediaActionConstraints,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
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
      _isPassengerRideChat ? _instagramComposer() : _legacyComposer();

  Widget _instagramComposer() => SafeArea(
    top: false,
    child: Container(
      key: const ValueKey('ride-chat-instagram-composer'),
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
                      color: DriverSocialAppearance.danger,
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
              color: DriverSocialAppearance.danger,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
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
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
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
                            autofocus: widget.rideServiceId != null,
                            cursorColor: AppAppearance.foodPrimary,
                            minLines: 1,
                            maxLines: 5,
                            textCapitalization: TextCapitalization.sentences,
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
                          color: DriverSocialAppearance.muted,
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
                                color: DriverSocialAppearance.danger,
                                fontSize: AppAppearance.fontSizeCaptionSmall,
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
                          color: DriverSocialAppearance.danger,
                          fontSize: AppAppearance.fontSizeCaptionSmall,
                        ),
                      ),
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Anexar foto, vídeo ou localização',
              onPressed: _sending ? null : _showAttachments,
              icon: const Icon(Icons.add_circle_outline_rounded),
              color: AppAppearance.colorFF262626,
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            ),
          ],
        ],
      ),
    ),
  );

  Widget _legacyComposer() => SafeArea(
    top: false,
    child: Padding(
      padding: DriverSocialAppearance.chatComposerPadding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          if (_recordedAudioPath == null)
            IconButton(
              tooltip: 'Anexar foto, vídeo ou localização',
              onPressed: _sending || _recording ? null : _showAttachments,
              icon: const Icon(Icons.add_circle_outline_rounded),
              constraints: DriverSocialAppearance.chatActionConstraints,
            ),
          Expanded(
            child: _recordedAudioPath != null && _recordedAudioPlayer != null
                ? ChatAudioDraftPreview(
                    playerStateStream: _recordedAudioPlayer!.playerStateStream,
                    positionStream: _recordedAudioPlayer!.positionStream,
                    durationStream: _recordedAudioPlayer!.durationStream,
                    onTogglePlayback: _toggleRecordedAudioPlayback,
                    onSeek: _seekRecordedAudio,
                    duration: _recordedAudioDuration ?? Duration.zero,
                    sending: _sending,
                    onDelete: _discardRecordedAudio,
                    onSend: _sendRecordedAudio,
                  )
                : _recording
                ? Container(
                    constraints: const BoxConstraints(minHeight: 56),
                    padding: const EdgeInsets.symmetric(
                      horizontal: DriverSocialAppearance.space12,
                    ),
                    decoration: BoxDecoration(
                      color: DriverSocialAppearance.messageBackground,
                      borderRadius: BorderRadius.circular(
                        DriverSocialAppearance.defaultInputRadius,
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.fiber_manual_record,
                          color: DriverSocialAppearance.danger,
                          size: DriverSocialAppearance.actionIconSize,
                        ),
                        const SizedBox(width: DriverSocialAppearance.space8),
                        Expanded(
                          child: Text(
                            'Gravando áudio  ${_durationText(DateTime.now().difference(_recordingStartedAt ?? DateTime.now()))}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: DriverSocialAppearance.messageText,
                              fontWeight: DriverSocialAppearance.mediumWeight,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _textController,
                        focusNode: widget.focusNode,
                        autofocus: widget.rideServiceId != null,
                        cursorColor: DriverSocialAppearance.primary,
                        cursorWidth: 2,
                        minLines: 1,
                        maxLines: 5,
                        textCapitalization: TextCapitalization.sentences,
                        onChanged: _handleTyping,
                        onSubmitted: (_) => _sendText(),
                        decoration: InputDecoration(
                          hintText: 'Mensagem',
                          filled: true,
                          fillColor: DriverSocialAppearance.messageBackground,
                          contentPadding:
                              DriverSocialAppearance.chatInputPadding,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              DriverSocialAppearance.defaultInputRadius,
                            ),
                            borderSide: BorderSide.none,
                          ),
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
                              color: DriverSocialAppearance.muted,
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
                                    color: DriverSocialAppearance.danger,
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
                              color: DriverSocialAppearance.danger,
                              fontSize: AppAppearance.fontSizeCaptionSmall,
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
          if (_recording)
            IconButton(
              tooltip: 'Finalizar gravação',
              onPressed: _stopRecording,
              icon: const Icon(Icons.stop_circle_outlined),
              color: DriverSocialAppearance.danger,
              constraints: DriverSocialAppearance.chatActionConstraints,
            )
          else if (_recordedAudioPath != null)
            const SizedBox(width: DriverSocialAppearance.space4)
          else if (_textController.text.trim().isEmpty)
            IconButton(
              tooltip: 'Gravar mensagem de voz',
              onPressed: _sending ? null : _toggleRecording,
              icon: const Icon(Icons.mic_none_rounded),
              constraints: DriverSocialAppearance.chatActionConstraints,
            )
          else
            IconButton.filled(
              key: const ValueKey('ride-chat-send-message-button'),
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
                      dimension: DriverSocialAppearance.iconSmall,
                      child: CircularProgressIndicator(
                        strokeWidth: DriverSocialAppearance.progressStrokeWidth,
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
              constraints: DriverSocialAppearance.chatActionConstraints,
            ),
        ],
      ),
    ),
  );

  Widget _chatMessagesArea() => Container(
    color: _isPassengerRideChat ? AppAppearance.surface : null,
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
                          DriverSocialAppearance.space24,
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
                  padding: _isPassengerRideChat
                      ? const EdgeInsets.symmetric(
                          vertical: AppAppearance.spacing10,
                          horizontal: AppAppearance.spacing4,
                        )
                      : const EdgeInsets.symmetric(
                          vertical: DriverSocialAppearance.space12,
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

  _ChatMessage? get _latestIncomingDriverMessage {
    if (!_isPassengerRideChat) return null;
    for (final message in _messages.reversed) {
      if (message['mine'] != true) return message;
    }
    return null;
  }

  Widget _inlineRideChatPreview() {
    final message = _latestIncomingDriverMessage;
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
                    message == null
                        ? 'Conversa com motorista'
                        : 'Mensagem do motorista',
                    style: TextStyle(
                      color: AppAppearance.colorFF262626,
                      fontWeight: AppAppearance.fontWeightBold,
                    ),
                  ),
                ],
              ),
            ),
            if (message != null)
              _messageTile(message, expandAudioMessage: true),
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
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    backgroundColor: AppAppearance.primary,
                    foregroundColor: Colors.white,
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

  Widget _chatBody() => Column(
    children: [
      Expanded(child: _chatMessagesArea()),
      _chatComposerArea(),
    ],
  );

  Widget _chatTitle() => Row(
    children: [
      if (widget.avatarUrl != null || widget.avatarSeed != null) ...[
        Stack(
          children: [
            DriverSocialAvatar(
              url: widget.avatarUrl,
              seed: widget.avatarSeed,
              radius: DriverSocialAppearance.conversationAvatarRadius,
            ),
            if (!widget.isGroup && _online)
              Positioned(
                right: 0,
                bottom: 0,
                child: Container(
                  width: DriverSocialAppearance.onlineIndicatorSize,
                  height: DriverSocialAppearance.onlineIndicatorSize,
                  decoration: BoxDecoration(
                    color: DriverSocialAppearance.online,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Theme.of(context).scaffoldBackgroundColor,
                      width: DriverSocialAppearance.avatarOnlineBorderWidth,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(width: DriverSocialAppearance.space10),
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
                fontSize: _isPassengerRideChat ? 16 : null,
                fontWeight: _isPassengerRideChat
                    ? AppAppearance.fontWeightSemiBold
                    : null,
                color: _isPassengerRideChat
                    ? AppAppearance.colorFF262626
                    : null,
              ),
            ),
            Text(
              _statusText,
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                color: _online
                    ? DriverSocialAppearance.onlineStrong
                    : DriverSocialAppearance.muted,
                fontSize: _isPassengerRideChat ? 12 : null,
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
      key: _isPassengerRideChat
          ? const ValueKey('ride-chat-instagram-header')
          : null,
      decoration: _isPassengerRideChat
          ? const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: AppAppearance.colorFFEFEFEF),
              ),
            )
          : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: DriverSocialAppearance.space12,
          vertical: DriverSocialAppearance.space6,
        ),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Recolher conversa',
              onPressed: widget.onClose,
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
              constraints: DriverSocialAppearance.chatActionConstraints,
            ),
            Expanded(child: _chatTitle()),
            IconButton(
              tooltip: 'Sair do chat',
              onPressed: widget.onClose,
              icon: const Icon(Icons.close_rounded),
              constraints: DriverSocialAppearance.chatActionConstraints,
            ),
          ],
        ),
      ),
    ),
  );

  Widget _rideChatHeader() => Material(
    color: AppAppearance.surface,
    child: Container(
      key: _isPassengerRideChat
          ? const ValueKey('ride-chat-instagram-header')
          : null,
      height: kToolbarHeight,
      decoration: _isPassengerRideChat
          ? const BoxDecoration(
              border: Border(
                bottom: BorderSide(color: AppAppearance.colorFFEFEFEF),
              ),
            )
          : null,
      child: Row(
        children: [
          IconButton(
            tooltip: 'Voltar',
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.arrow_back_rounded),
            constraints: DriverSocialAppearance.chatActionConstraints,
          ),
          Expanded(child: _chatTitle()),
          IconButton(
            tooltip: 'Atualizar conversa',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
            constraints: DriverSocialAppearance.chatActionConstraints,
          ),
        ],
      ),
    ),
  );

  Widget _databaseRideChatLayout() => SafeArea(
    top: !widget.embedded,
    child: ScreenLayoutBody(
      screenKey: 'client_ride_chat',
      tokenProvider: widget.api.token,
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

  @override
  Widget build(BuildContext context) {
    if (widget.inlinePreview && _isPassengerRideChat) {
      return _inlineRideChatPreview();
    }
    if (widget.useRideChatLayout && widget.rideServiceId != null) {
      if (widget.embedded) {
        return Material(
          color: AppAppearance.surface,
          child: _databaseRideChatLayout(),
        );
      }

      return Scaffold(body: _databaseRideChatLayout());
    }

    if (widget.embedded) {
      return Material(
        color: AppAppearance.surface,
        child: SafeArea(
          top: false,
          child: Column(
            children: [
              _embeddedHeader(),
              Expanded(child: _chatBody()),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: _chatTitle(),
        actions: [
          IconButton(
            tooltip: 'Atualizar conversa',
            onPressed: _load,
            icon: const Icon(Icons.refresh_rounded),
            constraints: DriverSocialAppearance.chatActionConstraints,
          ),
        ],
      ),
      body: _chatBody(),
    );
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
        : DriverSocialAppearance.audioPlayerWidth;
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
        height: DriverSocialAppearance.touchTargetSize,
        child: Center(
          child: SizedBox.square(
            dimension: DriverSocialAppearance.iconSmall,
            child: CircularProgressIndicator(
              strokeWidth: DriverSocialAppearance.progressStrokeWidth,
              color: widget.accentColor,
            ),
          ),
        ),
      );
    }
    return SizedBox(
      key: const ValueKey('chat-audio-player-control'),
      width: playerWidth,
      height: DriverSocialAppearance.chatActionConstraints.minHeight,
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
                  color: widget.accentColor ?? DriverSocialAppearance.primary,
                ),
                constraints: DriverSocialAppearance.chatActionConstraints,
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
        width: DriverSocialAppearance.videoPlayerWidth,
        height: DriverSocialAppearance.mediaPlaceholderHeight,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    return SizedBox(
      width: DriverSocialAppearance.videoPlayerWidth,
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
          width: DriverSocialAppearance.mediaPlaceholderWidth,
          height: DriverSocialAppearance.mediaPlaceholderHeight,
          child: Center(child: Icon(Icons.broken_image_outlined)),
        );
      }
      if (!snapshot.hasData) {
        return const SizedBox(
          width: DriverSocialAppearance.mediaPlaceholderWidth,
          height: DriverSocialAppearance.mediaPlaceholderHeight,
          child: Center(child: CircularProgressIndicator()),
        );
      }
      return Image.memory(
        snapshot.data!,
        width: DriverSocialAppearance.imagePreviewWidth,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => const Icon(
          Icons.broken_image_outlined,
          size: DriverSocialAppearance.imagePlaceholderIconSize,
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
