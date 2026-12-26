import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:record/record.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../constants/api_config.dart';
import '../../providers/auth_provider.dart';
import '../../services/driver_social_api.dart';
import '../../services/gps_tracking_service.dart';
import '../../services/provider_api.dart';
import '../../services/verification_service.dart';
import '../../theme/app_appearance.dart';
import '../../utils/avatar_image.dart';
import '../../widgets/provider_document_completion_card.dart';
import 'driver_story_image_editor.dart';
import 'driver_social_feed_visuals.dart';
import 'driver_social_network_screen.dart';
import 'provider_home_bottom_nav.dart';

class DriverSocialScreen extends StatefulWidget {
  const DriverSocialScreen({super.key, this.api, this.initialTabIndex = 0});

  final ProviderApi? api;
  final int initialTabIndex;

  @override
  State<DriverSocialScreen> createState() => _DriverSocialScreenState();
}

class _DriverSocialScreenState extends State<DriverSocialScreen>
    with SingleTickerProviderStateMixin {
  late final ProviderApi _providerApi;
  late final DriverSocialApi _socialApi;
  late final bool _ownsApi;
  late final TabController _tabs;
  VerificationStatusInfo? _verificationStatus;
  bool _verificationStatusLoading = true;
  String? _verificationStatusError;

  bool get _hasNetworkAccess =>
      !_verificationStatusLoading &&
      _verificationStatusError == null &&
      _verificationStatus?.isApproved == true;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    _providerApi = widget.api ?? ProviderApi(token: () => auth.token);
    _ownsApi = widget.api == null;
    _socialApi = DriverSocialApi(_providerApi);
    _tabs = TabController(
      length: 4,
      initialIndex: widget.initialTabIndex,
      vsync: this,
    );
    unawaited(_loadVerificationStatus());
  }

  @override
  void dispose() {
    _tabs.dispose();
    if (_ownsApi) _providerApi.dispose();
    super.dispose();
  }

  Future<void> _loadVerificationStatus() async {
    if (mounted) {
      setState(() {
        _verificationStatusLoading = true;
        _verificationStatusError = null;
      });
    }
    try {
      final response = await _providerApi.request('GET', '/verification/me');
      if (response is! Map) {
        throw StateError('Resposta inválida ao verificar a documentação.');
      }
      final status = VerificationStatusInfo.fromJson(
        Map<String, dynamic>.from(response),
      );
      if (mounted) {
        setState(() {
          _verificationStatus = status;
          _verificationStatusError = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _verificationStatus = null;
          _verificationStatusError = _errorMessage(error);
        });
      }
    } finally {
      if (mounted) setState(() => _verificationStatusLoading = false);
    }
  }

  Future<void> _continueVerification() async {
    await context.push('/provider/verification');
    if (mounted) await _loadVerificationStatus();
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        toolbarHeight: 82,
        titleSpacing: 12,
        title: _DriverSocialHeader(
          name: user?.name ?? 'Motorista',
          avatarUrl: user?.avatarUrl,
          onSectionSelected: _tabs.animateTo,
        ),
        actions: _hasNetworkAccess
            ? [
                IconButton(
                  tooltip: 'Notificações',
                  onPressed: () => context.push('/provider/notifications'),
                  icon: const DriverSocialIcon(
                    glyph: DriverSocialGlyph.bell,
                    color: AppAppearance.driverSocialHeaderInk,
                  ),
                ),
                IconButton(
                  tooltip: 'Encontrar motoristas',
                  onPressed: () => _tabs.animateTo(1),
                  icon: const DriverSocialIcon(
                    glyph: DriverSocialGlyph.search,
                    color: AppAppearance.driverSocialHeaderInk,
                    size: 25,
                  ),
                ),
                const SizedBox(width: 6),
              ]
            : const [],
        bottom: _hasNetworkAccess
            ? PreferredSize(
                preferredSize: const Size.fromHeight(52),
                child: TabBar(
                  controller: _tabs,
                  labelColor: AppAppearance.paletteWhite,
                  unselectedLabelColor: AppAppearance.driverSocialUnselectedTab,
                  labelStyle: const TextStyle(
                    fontSize: AppAppearance.fontSizeBodyCompact,
                    fontWeight: AppAppearance.fontWeightSemiBold,
                  ),
                  unselectedLabelStyle: const TextStyle(
                    fontSize: AppAppearance.fontSizeBodyCompact,
                    fontWeight: AppAppearance.fontWeightMedium,
                  ),
                  labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                  indicatorSize: TabBarIndicatorSize.tab,
                  indicatorPadding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 4,
                  ),
                  indicator: BoxDecoration(
                    color: AppAppearance.driverSocialAccent,
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusMedium,
                    ),
                  ),
                  dividerColor: AppAppearance.paletteTransparent,
                  tabs: const [
                    Tab(height: 52, text: 'Feed'),
                    Tab(height: 52, text: 'Motoristas'),
                    Tab(height: 52, text: 'Conversas'),
                    Tab(height: 52, text: 'Grupos'),
                  ],
                ),
              )
            : null,
      ),
      body: _verificationStatusLoading
          ? const Center(child: CircularProgressIndicator())
          : _hasNetworkAccess
          ? TabBarView(
              controller: _tabs,
              children: [
                _DriverSocialFeedTab(
                  api: _socialApi,
                  providerApi: _providerApi,
                ),
                DriverSocialNetworkTab(api: _socialApi),
                DriverSocialConversationsTab(api: _socialApi),
                DriverSocialGroupsTab(api: _socialApi),
              ],
            )
          : SafeArea(
              child: Center(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 560,
                    maxHeight: MediaQuery.sizeOf(context).height * 0.78,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: ProviderDocumentCompletionCard(
                      status: _verificationStatus,
                      errorMessage: _verificationStatusError,
                      showInReview: true,
                      accessRestricted: true,
                      onContinue: _continueVerification,
                      onRetry: _loadVerificationStatus,
                    ),
                  ),
                ),
              ),
            ),
      bottomNavigationBar: ProviderHomeBottomNav(
        selectedTab: 4,
        pointReady: false,
        onHomeTap: () => context.go('/provider/home'),
        onSocialTap: () => context.go('/provider/social'),
        onChargeTap: () => context.push('/provider/point-charge'),
        onProfileTap: () => context.go('/provider/settings'),
      ),
    );
  }
}

class _DriverSocialHeader extends StatelessWidget {
  const _DriverSocialHeader({
    required this.name,
    required this.avatarUrl,
    required this.onSectionSelected,
  });

  final String name;
  final String? avatarUrl;
  final ValueChanged<int> onSectionSelected;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      PopupMenuButton<int>(
        tooltip: 'Abrir seções da rede',
        onSelected: onSectionSelected,
        itemBuilder: (context) => const [
          PopupMenuItem(value: 0, child: Text('Feed')),
          PopupMenuItem(value: 1, child: Text('Motoristas')),
          PopupMenuItem(value: 2, child: Text('Conversas')),
          PopupMenuItem(value: 3, child: Text('Grupos')),
        ],
        child: _DriverAvatar(url: avatarUrl, name: name, size: 52),
      ),
      const SizedBox(width: 10),
      Expanded(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Comunidade dos Motoristas',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                color: AppAppearance.driverSocialScreenBackground,
                fontWeight: AppAppearance.fontWeightBold,
                height: 1.05,
              ),
            ),
            const SizedBox(height: 3),
            const Text(
              'Conectando quem move a cidade',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: AppAppearance.driverSocialIconMuted,
                fontSize: AppAppearance.fontSizeCaptionSmall,
                fontWeight: AppAppearance.fontWeightMedium,
              ),
            ),
          ],
        ),
      ),
    ],
  );
}

class _DriverSocialFeedTab extends StatefulWidget {
  const _DriverSocialFeedTab({required this.api, required this.providerApi});

  final DriverSocialApi api;
  final ProviderApi providerApi;

  @override
  State<_DriverSocialFeedTab> createState() => _DriverSocialFeedTabState();
}

class _DriverSocialFeedTabState extends State<_DriverSocialFeedTab> {
  final ImagePicker _picker = ImagePicker();
  final ScrollController _scrollController = ScrollController();
  List<DriverSocialJson> _posts = const [];
  List<DriverSocialJson> _stories = const [];
  String? _error;
  String? _storiesError;
  bool _loading = true;
  bool _composerExpanded = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _storiesError = null;
    });
    final results = await Future.wait([
      _capture(widget.api.feed()),
      _capture(widget.api.stories()),
    ]);
    if (!mounted) return;
    setState(() {
      final feedResult = results[0];
      final storiesResult = results[1];
      if (feedResult.error case final error?) {
        _error = _errorMessage(error);
      } else {
        _posts = feedResult.value!;
      }
      if (storiesResult.error case final error?) {
        _storiesError = _errorMessage(error);
      } else {
        _stories = storiesResult.value!;
      }
      _loading = false;
    });
  }

  Future<void> _showCreateStory() async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (context) => SafeArea(
        child: Wrap(
          children: [
            ListTile(
              leading: const Icon(Icons.text_fields_rounded),
              title: const Text('Story de texto'),
              onTap: () => Navigator.pop(context, 'text'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Story com foto'),
              onTap: () => Navigator.pop(context, 'image'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;
    if (choice == 'text') {
      final result = await showDialog<bool>(
        context: context,
        builder: (context) => _CreateTextStoryDialog(api: widget.api),
      );
      if (result == true) await _load();
      return;
    }
    try {
      final image = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (image == null || !mounted) return;
      final result = await showDialog<bool>(
        context: context,
        builder: (context) => DriverStoryImageEditor(
          image: image,
          onPublish: (composedImage) => widget.api.createImageStory(
            content: '',
            bgColor: '0xFF4B67CA',
            image: composedImage,
          ),
        ),
      );
      if (result == true && mounted) {
        _showMessage('Story publicado.');
        await _load();
      }
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    }
  }

  Future<void> _openStory(DriverSocialJson story) async {
    final authorId = story['authorId']?.toString();
    if (authorId == null || authorId.isEmpty) return;
    try {
      final stories = await widget.api.stories(providerId: authorId);
      if (!mounted || stories.isEmpty) return;
      await showDialog<void>(
        context: context,
        builder: (context) => _DriverStoryViewer(
          stories: stories,
          providerApi: widget.providerApi,
        ),
      );
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    }
  }

  Future<void> _toggleLike(int index) async {
    final previous = _posts[index];
    final liked = _asBool(previous['likedByMe']);
    final optimistic = Map<String, dynamic>.from(previous)
      ..['likedByMe'] = !liked
      ..['likeCount'] = _asInt(previous['likeCount']) + (liked ? -1 : 1);
    setState(() => _posts[index] = optimistic);
    try {
      final result = await widget.api.like(previous['id'].toString());
      if (!mounted) return;
      setState(() {
        _posts[index] = {
          ..._posts[index],
          'likedByMe': result['liked'],
          'likeCount': result['likeCount'],
        };
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _posts[index] = previous);
      _showMessage(_errorMessage(error));
    }
  }

  Future<void> _openComments(DriverSocialJson post) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => DriverSocialCommentsSheet(
        api: widget.api,
        postId: post['id'].toString(),
      ),
    );
    if (mounted) await _load();
  }

  Future<void> _sharePost(DriverSocialJson post) async {
    final author = _map(post['author']);
    final text = post['text']?.toString().trim() ?? '';
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: [
            'Publicação de ${author['name'] ?? 'motorista'} na rede de motoristas.',
            if (text.isNotEmpty) text,
          ].join('\n\n'),
        ),
      );
    } catch (error) {
      if (mounted) _showMessage(_errorMessage(error));
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _load,
    child: CustomScrollView(
      controller: _scrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.only(top: 18.75, bottom: 12.5),
            child: SizedBox(
              key: const ValueKey('driver-social-stories-rail'),
              height: 165.625,
              child: _loading && _stories.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : _StoryRail(
                      stories: _latestStories(_stories),
                      onAdd: _showCreateStory,
                      onTap: _openStory,
                      providerApi: widget.providerApi,
                    ),
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (_storiesError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6.25),
                    child: Row(
                      children: [
                        Expanded(
                          child: _InlineError('Stories: $_storiesError'),
                        ),
                        TextButton(
                          onPressed: _load,
                          child: const Text('Tentar novamente'),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 14),
                _PostComposer(
                  api: widget.api,
                  expanded: _composerExpanded,
                  onToggle: () =>
                      setState(() => _composerExpanded = !_composerExpanded),
                  onPublished: _load,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 14),
                  _RetryCard(message: _error!, onRetry: _load),
                ],
                const SizedBox(height: 10),
              ],
            ),
          ),
        ),
        if (_loading && _posts.isEmpty)
          const SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_posts.isEmpty && _error == null)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.dynamic_feed_outlined, size: 44),
                    const SizedBox(height: 12),
                    const Text('Ainda não há publicações.'),
                  ],
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            sliver: SliverList.builder(
              itemCount: _posts.length,
              itemBuilder: (context, index) {
                final post = _posts[index];
                return _DriverPostCard(
                  post: post,
                  providerApi: widget.providerApi,
                  onLike: () => _toggleLike(index),
                  onComments: () => _openComments(post),
                  onShare: () => _sharePost(post),
                );
              },
            ),
          ),
      ],
    ),
  );
}

Future<({T? value, Object? error})> _capture<T>(Future<T> request) async {
  try {
    return (value: await request, error: null);
  } catch (error) {
    return (value: null, error: error);
  }
}

class _PostComposer extends StatefulWidget {
  const _PostComposer({
    required this.api,
    required this.expanded,
    required this.onToggle,
    required this.onPublished,
  });

  final DriverSocialApi api;
  final bool expanded;
  final VoidCallback onToggle;
  final Future<void> Function() onPublished;

  @override
  State<_PostComposer> createState() => _PostComposerState();
}

class _PostComposerState extends State<_PostComposer> {
  static const _stickers = [
    '😊',
    '😂',
    '❤️',
    '🚗',
    '🚕',
    '🚙',
    '🛣️',
    '🚦',
    '⛽',
    '🛞',
    '🧰',
    '📍',
  ];

  final TextEditingController _text = TextEditingController();
  final ImagePicker _picker = ImagePicker();
  final AudioRecorder _recorder = AudioRecorder();
  final List<XFile> _images = [];
  AudioPlayer? _audioPlayer;
  String? _audioPath;
  String? _error;
  double? _locationLat;
  double? _locationLng;
  bool _recording = false;
  bool _locating = false;
  bool _saving = false;
  Timer? _recordingTimer;
  Timer? _recordingLimit;
  DateTime? _recordingStartedAt;
  Duration _recordedDuration = Duration.zero;

  @override
  void initState() {
    super.initState();
    _text.addListener(_onTextChanged);
  }

  @override
  void dispose() {
    _text.removeListener(_onTextChanged);
    _recordingTimer?.cancel();
    _recordingLimit?.cancel();
    if (_recording) unawaited(_recorder.stop());
    unawaited(_recorder.dispose());
    final player = _audioPlayer;
    if (player != null) unawaited(player.dispose());
    final audioPath = _audioPath;
    if (audioPath != null) unawaited(_deleteAudioFile(audioPath));
    _text.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  void _insertSticker(String sticker) {
    final selection = _text.selection;
    final start = selection.isValid ? selection.start : _text.text.length;
    final end = selection.isValid ? selection.end : start;
    final value = _text.text.replaceRange(start, end, sticker);
    _text.value = TextEditingValue(
      text: value,
      selection: TextSelection.collapsed(offset: start + sticker.length),
    );
  }

  Future<void> _showStickerPicker() async {
    final sticker = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Emojis e figurinhas',
                style: TextStyle(
                  fontSize: AppAppearance.fontSizeTitle,
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final sticker in _stickers)
                    IconButton(
                      tooltip: 'Inserir $sticker',
                      onPressed: () => Navigator.pop(context, sticker),
                      style:
                          AppAppearance.driverSocialStickerActionButtonStyle(),
                      icon: Text(
                        sticker,
                        style: const TextStyle(
                          fontSize: AppAppearance.fontSizeDisplaySmall,
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (sticker != null && mounted) _insertSticker(sticker);
  }

  Future<void> _pickImages() async {
    try {
      final images = await _picker.pickMultiImage(
        maxWidth: 1600,
        imageQuality: 85,
      );
      if (!mounted || images.isEmpty) return;
      if (_images.length + images.length > 10) {
        setState(() => _error = 'Escolha no máximo 10 fotos por publicação.');
        return;
      }
      setState(() {
        _images.addAll(images);
        _error = null;
      });
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    }
  }

  Future<void> _toggleRecording() async {
    if (_saving) return;
    if (_recording) {
      await _stopRecording();
      return;
    }
    if (_audioPath != null) await _discardAudio();
    try {
      if (!await _recorder.hasPermission()) {
        throw Exception('Permita o acesso ao microfone para gravar áudio.');
      }
      final directory = await getTemporaryDirectory();
      final filePath = path.join(
        directory.path,
        'driver-post-${DateTime.now().millisecondsSinceEpoch}.m4a',
      );
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc, numChannels: 1),
        path: filePath,
      );
      if (!mounted) return;
      setState(() {
        _recording = true;
        _recordingStartedAt = DateTime.now();
        _error = null;
      });
      _recordingTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _updateRecordingDuration(),
      );
      _recordingLimit = Timer(const Duration(minutes: 3), _stopRecording);
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    }
  }

  Future<void> _toggleLocation() async {
    if (_saving || _locating) return;
    if (_locationLat != null && _locationLng != null) {
      setState(() {
        _locationLat = null;
        _locationLng = null;
      });
      return;
    }
    setState(() {
      _locating = true;
      _error = null;
    });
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
      if (!mounted) return;
      setState(() {
        _locationLat = position.latitude;
        _locationLng = position.longitude;
      });
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _updateRecordingDuration() {
    final startedAt = _recordingStartedAt;
    if (!mounted || startedAt == null) return;
    setState(() => _recordedDuration = DateTime.now().difference(startedAt));
  }

  Future<void> _stopRecording() async {
    _recordingLimit?.cancel();
    _recordingTimer?.cancel();
    String? filePath;
    try {
      filePath = await _recorder.stop();
    } catch (error) {
      if (mounted) {
        setState(() {
          _recording = false;
          _recordingStartedAt = null;
          _error = _errorMessage(error);
        });
      }
      return;
    }
    if (mounted) {
      setState(() {
        _recording = false;
        _recordingStartedAt = null;
      });
    }
    if (filePath == null) {
      if (mounted) {
        setState(() => _error = 'Não foi possível salvar a gravação de áudio.');
      }
      return;
    }
    final player = AudioPlayer();
    try {
      await player.setFilePath(filePath);
      if (!mounted) {
        await player.dispose();
        await _deleteAudioFile(filePath);
        return;
      }
      setState(() {
        _audioPath = filePath;
        _audioPlayer = player;
        _recordedDuration = player.duration ?? _recordedDuration;
      });
    } catch (error) {
      await player.dispose();
      await _deleteAudioFile(filePath);
      if (mounted) setState(() => _error = _errorMessage(error));
    }
  }

  Future<void> _toggleAudioPlayback() async {
    final player = _audioPlayer;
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
      if (mounted) setState(() => _error = _errorMessage(error));
    }
  }

  Future<void> _discardAudio() async {
    final player = _audioPlayer;
    final audioPath = _audioPath;
    setState(() {
      _audioPlayer = null;
      _audioPath = null;
      _recordedDuration = Duration.zero;
    });
    if (player != null) await player.dispose();
    if (audioPath != null) await _deleteAudioFile(audioPath);
  }

  Future<void> _deleteAudioFile(String filePath) async {
    final file = File(filePath);
    if (await file.exists()) await file.delete();
  }

  Future<void> _submit() async {
    if (_text.text.trim().isEmpty &&
        _images.isEmpty &&
        _audioPath == null &&
        _locationLat == null) {
      setState(() => _error = 'Escreva algo ou adicione mídia à publicação.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.api.createPost(
        text: _text.text.trim(),
        images: _images,
        audioPath: _audioPath,
        locationLat: _locationLat,
        locationLng: _locationLng,
      );
      if (!mounted) return;
      _text.clear();
      _images.clear();
      _locationLat = null;
      _locationLng = null;
      await _discardAudio();
      if (mounted) setState(() => _saving = false);
      await widget.onPublished();
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _errorMessage(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = context.watch<AuthProvider>().user;
    return Column(
      children: [
        Container(
          key: const ValueKey('post-composer-card'),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppAppearance.driverSocialMediaPlaceholder,
            border: Border.all(
              color: AppAppearance.driverSocialMediaBorder,
              width: AppAppearance.storefrontFocusBorderWidth,
            ),
            borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
          ),
          child: AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeInOut,
            alignment: Alignment.topCenter,
            child: widget.expanded
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          _DriverAvatar(
                            key: const ValueKey('post-composer-avatar'),
                            url: user?.avatarUrl,
                            name: user?.name ?? 'Motorista',
                            size: 42,
                          ),
                          const Spacer(),
                          FilledButton(
                            onPressed: _saving || _recording ? null : _submit,
                            style:
                                AppAppearance.driverSocialAccentActionButtonStyle(
                                  backgroundColor:
                                      AppAppearance.driverSocialAccent,
                                ),
                            child: _saving
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: AppAppearance.paletteWhite,
                                    ),
                                  )
                                : const Text('Publicar'),
                          ),
                          IconButton(
                            tooltip: 'Recolher',
                            onPressed: _saving || _recording
                                ? null
                                : widget.onToggle,
                            icon: const Icon(
                              Icons.keyboard_arrow_up_rounded,
                              color: AppAppearance.driverSocialAccent,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _text,
                        minLines: 3,
                        maxLines: 6,
                        maxLength: 2000,
                        decoration: InputDecoration(
                          hintText: 'O que está rolando na pista hoje?',
                          hintStyle: const TextStyle(
                            color: AppAppearance.driverSocialTextMuted,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              AppAppearance.radiusInput,
                            ),
                            borderSide: BorderSide.none,
                          ),
                          filled: true,
                          fillColor: AppAppearance.paletteWhite,
                          contentPadding: const EdgeInsets.all(14),
                          counterText: '${_text.text.length}/2000',
                          counterStyle: const TextStyle(
                            color: AppAppearance.driverSocialTextMuted,
                            fontSize: AppAppearance.fontSizeCaptionSmall,
                          ),
                        ),
                      ),
                      Row(
                        children: [
                          _ComposerTool(
                            tooltip: 'Adicionar fotos',
                            icon: Icons.photo_outlined,
                            color: AppAppearance.driverSocialStatusPositive,
                            onPressed:
                                _saving || _recording || _images.length == 10
                                ? null
                                : _pickImages,
                          ),
                          _ComposerTool(
                            tooltip: _recording
                                ? 'Parar gravação'
                                : 'Gravar áudio',
                            icon: _recording
                                ? Icons.stop_rounded
                                : Icons.mic_none,
                            color: _recording
                                ? AppAppearance.nativeDriverGpsSyncFailureColor
                                : AppAppearance.driverSocialStatusWarning,
                            onPressed: _saving ? null : _toggleRecording,
                          ),
                          _ComposerTool(
                            tooltip: _locationLat == null
                                ? 'Compartilhar localização'
                                : 'Remover localização',
                            icon: _locating
                                ? Icons.hourglass_top_rounded
                                : Icons.location_on_outlined,
                            color: AppAppearance.socialGoogle,
                            onPressed: _saving || _recording || _locating
                                ? null
                                : _toggleLocation,
                          ),
                          _ComposerTool(
                            tooltip: 'Emojis e figurinhas',
                            icon: Icons.emoji_emotions_outlined,
                            color: AppAppearance.driverSocialAccent,
                            onPressed: _saving ? null : _showStickerPicker,
                          ),
                          const Spacer(),
                          Text(
                            'Fotos ${_images.length}/10',
                            style: const TextStyle(
                              color: AppAppearance.driverSocialSecondaryInk,
                              fontSize: AppAppearance.fontSizeCaption,
                            ),
                          ),
                        ],
                      ),
                      if (_recording)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Text(
                            'Gravando ${_formatDuration(_recordedDuration)} / 03:00',
                            style: const TextStyle(
                              color:
                                  AppAppearance.nativeDriverGpsSyncFailureColor,
                              fontWeight: AppAppearance.fontWeightSemiBold,
                            ),
                          ),
                        ),
                      if (_images.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        SizedBox(
                          height: 76,
                          child: ListView.separated(
                            scrollDirection: Axis.horizontal,
                            itemCount: _images.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(width: 8),
                            itemBuilder: (context, index) => Stack(
                              children: [
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(
                                    AppAppearance.radiusSmall,
                                  ),
                                  child: Image.file(
                                    File(_images[index].path),
                                    width: 76,
                                    height: 76,
                                    fit: BoxFit.cover,
                                  ),
                                ),
                                Positioned(
                                  top: 2,
                                  right: 2,
                                  child: InkWell(
                                    onTap: _saving
                                        ? null
                                        : () => setState(
                                            () => _images.removeAt(index),
                                          ),
                                    child: const CircleAvatar(
                                      radius: 11,
                                      backgroundColor:
                                          AppAppearance.paletteBlack54,
                                      child: Icon(
                                        Icons.close,
                                        size: 14,
                                        color: AppAppearance.paletteWhite,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                      if (_audioPath != null && _audioPlayer != null)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: IconButton(
                            onPressed: _toggleAudioPlayback,
                            icon: StreamBuilder<PlayerState>(
                              stream: _audioPlayer!.playerStateStream,
                              builder: (context, snapshot) => Icon(
                                snapshot.data?.playing == true
                                    ? Icons.pause_circle_filled
                                    : Icons.play_circle_fill,
                                color: AppAppearance.driverSocialAccent,
                                size: 32,
                              ),
                            ),
                          ),
                          title: Text(
                            'Áudio • ${_formatDuration(_recordedDuration)}',
                          ),
                          trailing: IconButton(
                            tooltip: 'Remover áudio',
                            onPressed: _saving ? null : _discardAudio,
                            icon: const Icon(Icons.close),
                          ),
                        ),
                      if (_locationLat != null && _locationLng != null)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(
                            Icons.location_on,
                            color: AppAppearance.socialGoogle,
                          ),
                          title: const Text('Localização anexada'),
                          subtitle: Text(
                            '${_locationLat!.toStringAsFixed(5)}, '
                            '${_locationLng!.toStringAsFixed(5)}',
                          ),
                          trailing: IconButton(
                            tooltip: 'Remover localização',
                            onPressed: _saving ? null : _toggleLocation,
                            icon: const Icon(Icons.close),
                          ),
                        ),
                      if (_error != null) ...[
                        const SizedBox(height: 8),
                        _InlineError(_error!),
                      ],
                    ],
                  )
                : InkWell(
                    onTap: _recording || _saving ? null : widget.onToggle,
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusInput,
                    ),
                    child: Row(
                      children: [
                        _DriverAvatar(
                          key: const ValueKey('post-composer-avatar'),
                          url: user?.avatarUrl,
                          name: user?.name ?? 'Motorista',
                          size: 42,
                        ),
                        const SizedBox(width: 12),
                        const Expanded(
                          child: Text(
                            'Compartilhe sua experiência...',
                            style: TextStyle(
                              color: AppAppearance.driverSocialIconMuted,
                              fontSize: AppAppearance.fontSizeBody,
                              fontWeight: AppAppearance.fontWeightMedium,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Criar publicação',
                          onPressed: _recording || _saving
                              ? null
                              : widget.onToggle,
                          icon: const Icon(
                            Icons.edit_outlined,
                            color: AppAppearance.driverSocialAccent,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}

class _ComposerTool extends StatelessWidget {
  const _ComposerTool({
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.onPressed,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: tooltip,
    onPressed: onPressed,
    visualDensity: VisualDensity.compact,
    icon: Icon(icon, color: color),
  );
}

String _formatDuration(Duration duration) {
  final minutes = duration.inMinutes.toString().padLeft(2, '0');
  final seconds = (duration.inSeconds % 60).toString().padLeft(2, '0');
  return '$minutes:$seconds';
}

Future<void> _openPostLocation(
  BuildContext context,
  double latitude,
  double longitude,
) async {
  final uri = Uri.https('www.google.com', '/maps/search/', {
    'api': '1',
    'query': '$latitude,$longitude',
  });
  try {
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível abrir o mapa.')),
      );
    }
  } catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível abrir o mapa: $error')),
      );
    }
  }
}

class _StoryRail extends StatelessWidget {
  const _StoryRail({
    required this.stories,
    required this.onAdd,
    required this.onTap,
    required this.providerApi,
  });

  final List<DriverSocialJson> stories;
  final VoidCallback onAdd;
  final ValueChanged<DriverSocialJson> onTap;
  final ProviderApi providerApi;

  @override
  Widget build(BuildContext context) {
    final currentUser = context.watch<AuthProvider>().user;
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.only(left: 12.5, right: 18.75),
      itemCount: stories.length + 1,
      separatorBuilder: (_, _) => const SizedBox(width: 12.5),
      itemBuilder: (context, index) {
        if (index == 0) {
          return _StoryBubble(
            label: 'Seu story',
            imageName: currentUser?.name ?? 'Motorista',
            imageUrl: currentUser?.avatarUrl,
            onTap: onAdd,
            isAdd: true,
          );
        }
        final story = stories[index - 1];
        final author = _map(story['author']);
        final mediaUrl = story['mediaUrl']?.toString();
        return _StoryBubble(
          label: author['name']?.toString() ?? 'Motorista',
          onTap: () => onTap(story),
          imageUrl: mediaUrl,
          textStory: story['type'] == 'text',
          textContent: story['content']?.toString(),
          variant: index,
          providerApi: providerApi,
        );
      },
    );
  }
}

class _StoryBubble extends StatelessWidget {
  const _StoryBubble({
    required this.label,
    required this.onTap,
    this.isAdd = false,
    this.imageName,
    this.imageUrl,
    this.textStory = false,
    this.textContent,
    this.variant = 0,
    this.providerApi,
  });

  final String label;
  final VoidCallback onTap;
  final bool isAdd;
  final String? imageName;
  final String? imageUrl;
  final bool textStory;
  final String? textContent;
  final int variant;
  final ProviderApi? providerApi;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 118.75,
    child: Semantics(
      button: true,
      label: isAdd ? 'Adicionar ao seu story' : label,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(
          AppAppearance.driverSocialStoryAvatarTapRadius,
        ),
        child: Column(
          children: [
            Container(
              key: ValueKey(
                isAdd ? 'story-circle-own' : 'story-circle-$variant',
              ),
              width: 106.25,
              height: 106.25,
              padding: isAdd ? EdgeInsets.zero : const EdgeInsets.all(3.90625),
              decoration: isAdd
                  ? const BoxDecoration(
                      shape: BoxShape.circle,
                      color: AppAppearance.paletteWhite,
                    )
                  : BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const SweepGradient(
                        colors: [
                          AppAppearance.driverSocialStoryGradientPurple,
                          AppAppearance.driverSocialStoryGradientPink,
                          AppAppearance.driverSocialStoryGradientGold,
                          AppAppearance.driverSocialStoryGradientPurple,
                        ],
                      ),
                    ),
              child: isAdd
                  ? Stack(
                      children: [
                        Center(
                          child: _DriverAvatar(
                            url: imageUrl,
                            name: imageName ?? label,
                            size: 93.75,
                            showRing: false,
                          ),
                        ),
                        Positioned(
                          right: 3.125,
                          bottom: 3.125,
                          child: ExcludeSemantics(
                            child: Container(
                              key: const ValueKey('story-add-badge'),
                              width: 34.375,
                              height: 34.375,
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.primary,
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: AppAppearance.paletteWhite,
                                  width: 3.125,
                                ),
                              ),
                              alignment: Alignment.center,
                              child: const Icon(
                                Icons.add,
                                size: 23.4375,
                                color: AppAppearance.paletteWhite,
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Container(
                      padding: const EdgeInsets.all(3.90625),
                      decoration: const BoxDecoration(
                        color: AppAppearance.paletteWhite,
                        shape: BoxShape.circle,
                      ),
                      child: ClipOval(
                        child: SizedBox.expand(
                          child: textStory
                              ? ColoredBox(
                                  color: _storyColor(null),
                                  child: Center(
                                    child: Padding(
                                      padding: const EdgeInsets.all(9.375),
                                      child: Text(
                                        textContent?.isNotEmpty == true
                                            ? textContent!
                                            : label,
                                        maxLines: 3,
                                        textAlign: TextAlign.center,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: AppAppearance.paletteWhite,
                                          fontSize: AppAppearance
                                              .driverSocialStoryTextFontSize,
                                          fontWeight:
                                              AppAppearance.fontWeightSemiBold,
                                        ),
                                      ),
                                    ),
                                  ),
                                )
                              : imageUrl != null &&
                                    imageUrl!.isNotEmpty &&
                                    providerApi != null
                              ? _socialImage(
                                  imageUrl!,
                                  providerApi!,
                                  fit: BoxFit.cover,
                                )
                              : DriverSocialPhotoPlaceholder(variant: variant),
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 7.8125),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: AppAppearance.driverSocialStoryTitleFontSize,
                color: AppAppearance.driverSocialStoryTitleInk,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _DriverPostCard extends StatelessWidget {
  const _DriverPostCard({
    required this.post,
    required this.providerApi,
    required this.onLike,
    required this.onComments,
    required this.onShare,
  });

  final DriverSocialJson post;
  final ProviderApi providerApi;
  final VoidCallback onLike;
  final VoidCallback onComments;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) {
    final author = _map(post['author']);
    final text = post['text']?.toString() ?? '';
    final photos = post['photos'] is List
        ? (post['photos'] as List).whereType<Map>().map(_map).toList()
        : const <DriverSocialJson>[];
    final audio = _map(post['audio']);
    final location = _map(post['location']);
    final latitude = location['latitude'];
    final longitude = location['longitude'];
    final liked = _asBool(post['likedByMe']);
    final authorName = author['name']?.toString() ?? 'Motorista';
    final verified = author['isVerified'] == true || author['verified'] == true;
    final shareCount = post['shareCount'];
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
        side: const BorderSide(color: AppAppearance.driverSocialOutline),
      ),
      elevation: AppAppearance.layoutSize2,
      shadowColor: AppAppearance.driverSocialShadowColor,
      color: AppAppearance.paletteWhite,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 10),
            child: Row(
              children: [
                _DriverAvatar(
                  url: author['avatarUrl']?.toString(),
                  name: authorName,
                  size: 44,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              authorName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: Theme.of(context).textTheme.titleSmall
                                  ?.copyWith(
                                    color: AppAppearance
                                        .driverSocialScreenBackground,
                                    fontWeight: AppAppearance.fontWeightBold,
                                  ),
                            ),
                          ),
                          if (verified) ...[
                            const SizedBox(width: 5),
                            const DriverSocialIcon(
                              key: ValueKey('driver-social-verified-author'),
                              glyph: DriverSocialGlyph.verified,
                              color: AppAppearance.driverSocialBlueAccent,
                              size: 17,
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Text(
                            _relativeTime(post['createdAt']?.toString()),
                            style: const TextStyle(
                              color: AppAppearance.driverSocialTextSubtle,
                              fontSize: AppAppearance.fontSizeCaption,
                            ),
                          ),
                          const SizedBox(width: 5),
                          const Text(
                            '·',
                            style: TextStyle(
                              color: AppAppearance.driverSocialTextSubtle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          const DriverSocialIcon(
                            glyph: DriverSocialGlyph.globe,
                            color: AppAppearance.driverSocialTextSubtle,
                            size: 13,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Mais opções da publicação',
                  onSelected: (action) {
                    if (action == 'share') onShare();
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(
                      value: 'share',
                      child: Text('Compartilhar publicação'),
                    ),
                  ],
                  child: const Padding(
                    padding: EdgeInsets.all(8),
                    child: DriverSocialIcon(
                      glyph: DriverSocialGlyph.more,
                      color: AppAppearance.driverSocialIconSubtle,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Text.rich(
                _postTextSpan(
                  text,
                  Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppAppearance.driverSocialScreenBackground,
                    height: 1.35,
                  ),
                ),
              ),
            ),
          if (latitude is num && longitude is num)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: InkWell(
                onTap: () => _openPostLocation(
                  context,
                  latitude.toDouble(),
                  longitude.toDouble(),
                ),
                borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: AppAppearance.driverSocialInfoSurface,
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusMedium,
                    ),
                  ),
                  child: const Row(
                    children: [
                      Icon(
                        Icons.location_on_outlined,
                        color: AppAppearance.socialGoogle,
                        size: 20,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Localização compartilhada',
                          style: TextStyle(
                            color: AppAppearance.driverSocialInfoInk,
                            fontWeight: AppAppearance.fontWeightSemiBold,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.open_in_new_rounded,
                        color: AppAppearance.socialGoogle,
                        size: 17,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          if (photos.isNotEmpty)
            _DriverPostPhotoGallery(photos: photos, providerApi: providerApi),
          if (audio['url'] is String)
            _DriverPostAudio(
              api: providerApi,
              mediaPath: audio['url'] as String,
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Row(
              children: [
                _PostAction(
                  glyph: DriverSocialGlyph.heart,
                  label: '${_asInt(post['likeCount'])}',
                  semanticLabel: liked
                      ? 'Remover curtida'
                      : 'Curtir publicação',
                  color: liked
                      ? AppAppearance.driverSocialStoryAccent
                      : AppAppearance.driverSocialDeepInk,
                  filled: liked,
                  onTap: onLike,
                ),
                _PostAction(
                  glyph: DriverSocialGlyph.comment,
                  label: '${_asInt(post['commentCount'])}',
                  semanticLabel: 'Comentar publicação',
                  color: AppAppearance.driverSocialDeepInk,
                  onTap: onComments,
                ),
                _PostAction(
                  glyph: DriverSocialGlyph.share,
                  label: shareCount is num && shareCount > 0
                      ? '$shareCount'
                      : '',
                  semanticLabel: 'Compartilhar publicação',
                  color: AppAppearance.driverSocialDeepInk,
                  onTap: onShare,
                ),
                const Spacer(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DriverPostAudio extends StatefulWidget {
  const _DriverPostAudio({required this.api, required this.mediaPath});

  final ProviderApi api;
  final String mediaPath;

  @override
  State<_DriverPostAudio> createState() => _DriverPostAudioState();
}

class _DriverPostAudioState extends State<_DriverPostAudio> {
  final AudioPlayer _player = AudioPlayer();
  String? _localPath;
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    unawaited(_player.dispose());
    final localPath = _localPath;
    if (localPath != null) unawaited(_deleteAudioFile(localPath));
    super.dispose();
  }

  Future<void> _togglePlayback() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (_localPath == null) {
        final bytes = await widget.api.downloadBytes(widget.mediaPath);
        final directory = await getTemporaryDirectory();
        final file = File(
          path.join(
            directory.path,
            'driver-post-audio-${DateTime.now().microsecondsSinceEpoch}.m4a',
          ),
        );
        await file.writeAsBytes(bytes, flush: true);
        await _player.setFilePath(file.path);
        _localPath = file.path;
      }
      if (_player.playing) {
        await _player.pause();
      } else {
        if (_player.processingState == ProcessingState.completed) {
          await _player.seek(Duration.zero);
        }
        unawaited(_player.play());
      }
    } catch (error) {
      _error = _errorMessage(error);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _deleteAudioFile(String filePath) async {
    final file = File(filePath);
    if (await file.exists()) await file.delete();
  }

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.fromLTRB(14, 0, 14, 12),
    padding: const EdgeInsets.symmetric(horizontal: 8),
    decoration: BoxDecoration(
      color: AppAppearance.driverSocialPurpleSurface,
      borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
    ),
    child: Row(
      children: [
        IconButton(
          tooltip: 'Reproduzir áudio da publicação',
          onPressed: _loading ? null : _togglePlayback,
          icon: _loading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : StreamBuilder<PlayerState>(
                  stream: _player.playerStateStream,
                  builder: (context, snapshot) => Icon(
                    snapshot.data?.playing == true
                        ? Icons.pause_circle_filled
                        : Icons.play_circle_fill,
                    color: AppAppearance.driverSocialAccent,
                    size: 30,
                  ),
                ),
        ),
        const Icon(
          Icons.graphic_eq_rounded,
          color: AppAppearance.driverSocialAccent,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: StreamBuilder<Duration?>(
            stream: _player.durationStream,
            builder: (context, snapshot) {
              final duration = snapshot.data ?? Duration.zero;
              return StreamBuilder<Duration>(
                stream: _player.positionStream,
                builder: (context, positionSnapshot) {
                  final position = positionSnapshot.data ?? Duration.zero;
                  return Text(
                    _localPath == null
                        ? 'Áudio da publicação'
                        : '${_formatDuration(position)} / ${_formatDuration(duration)}',
                    style: const TextStyle(
                      color: AppAppearance.driverSocialDeepInk,
                      fontWeight: AppAppearance.fontWeightSemiBold,
                    ),
                  );
                },
              );
            },
          ),
        ),
        if (_error != null)
          Tooltip(
            message: _error!,
            child: const Icon(
              Icons.error_outline,
              color: AppAppearance.nativeDriverGpsSyncFailureColor,
            ),
          ),
      ],
    ),
  );
}

class _DriverPostPhotoGallery extends StatefulWidget {
  const _DriverPostPhotoGallery({
    required this.photos,
    required this.providerApi,
  });

  final List<DriverSocialJson> photos;
  final ProviderApi providerApi;

  @override
  State<_DriverPostPhotoGallery> createState() =>
      _DriverPostPhotoGalleryState();
}

class _DriverPostPhotoGalleryState extends State<_DriverPostPhotoGallery> {
  int _currentPage = 0;
  double _aspectRatio = 1;
  ImageStream? _imageStream;
  ImageStreamListener? _imageStreamListener;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _watchCurrentPhoto();
  }

  @override
  void didUpdateWidget(covariant _DriverPostPhotoGallery oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.photos.isEmpty || widget.photos.isEmpty) return;
    final oldPage = _currentPage.clamp(0, oldWidget.photos.length - 1).toInt();
    final oldPhoto = oldWidget.photos[oldPage];
    final newPage = _currentPage.clamp(0, widget.photos.length - 1).toInt();
    final newPhoto = widget.photos[newPage];
    if (oldPage != newPage ||
        oldPhoto['url'] != newPhoto['url'] ||
        oldPhoto['width'] != newPhoto['width'] ||
        oldPhoto['height'] != newPhoto['height'] ||
        oldWidget.providerApi != widget.providerApi) {
      _currentPage = newPage;
      _watchCurrentPhoto();
    }
  }

  @override
  void dispose() {
    _removeImageListener();
    super.dispose();
  }

  void _onPageChanged(int page) {
    setState(() {
      _currentPage = page;
      _aspectRatio = _aspectRatioFromPhoto(widget.photos[page]) ?? 1;
    });
    _watchCurrentPhoto();
  }

  void _watchCurrentPhoto() {
    _removeImageListener();
    final photo = widget.photos[_currentPage];
    _aspectRatio = _aspectRatioFromPhoto(photo) ?? 1;
    final path = photo['url']?.toString();
    if (path == null || path.isEmpty) return;

    final stream = _socialImageProvider(
      path,
      widget.providerApi,
    ).resolve(createLocalImageConfiguration(context));
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (imageInfo, _) {
        final aspectRatio = driverSocialInstagramAspectRatio(
          imageInfo.image.width,
          imageInfo.image.height,
        );
        imageInfo.dispose();
        if (!mounted || !identical(_imageStream, stream)) return;
        _removeImageListener();
        if (_aspectRatio != aspectRatio) {
          setState(() => _aspectRatio = aspectRatio);
        }
      },
      onError: (Object _, StackTrace? _) {
        if (identical(_imageStream, stream)) _removeImageListener();
      },
    );
    _imageStream = stream;
    _imageStreamListener = listener;
    stream.addListener(listener);
  }

  void _removeImageListener() {
    final stream = _imageStream;
    final listener = _imageStreamListener;
    if (stream != null && listener != null) {
      stream.removeListener(listener);
    }
    _imageStream = null;
    _imageStreamListener = null;
  }

  double? _aspectRatioFromPhoto(DriverSocialJson photo) {
    final width = photo['width'];
    final height = photo['height'];
    if (width is! num || height is! num || width <= 0 || height <= 0) {
      return null;
    }
    return driverSocialInstagramAspectRatio(width.round(), height.round());
  }

  @override
  Widget build(BuildContext context) => AspectRatio(
    key: const ValueKey('driver-social-post-photo-gallery'),
    aspectRatio: _aspectRatio,
    child: Stack(
      fit: StackFit.expand,
      children: [
        PageView.builder(
          itemCount: widget.photos.length,
          onPageChanged: _onPageChanged,
          itemBuilder: (context, index) {
            final path = widget.photos[index]['url']?.toString();
            return path == null || path.isEmpty
                ? DriverSocialPhotoPlaceholder(variant: index)
                : _socialImage(path, widget.providerApi, fit: BoxFit.cover);
          },
        ),
        if (widget.photos.length > 1)
          Positioned(
            top: 10,
            right: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppAppearance.driverSocialScrim,
                borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
              ),
              child: Text(
                '${_currentPage + 1}/${widget.photos.length}',
                style: const TextStyle(
                  color: AppAppearance.paletteWhite,
                  fontSize: AppAppearance.fontSizeCaption,
                  fontWeight: AppAppearance.fontWeightSemiBold,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _PostAction extends StatelessWidget {
  const _PostAction({
    required this.glyph,
    required this.label,
    required this.semanticLabel,
    required this.color,
    required this.onTap,
    this.filled = false,
  });

  final DriverSocialGlyph glyph;
  final String label;
  final String semanticLabel;
  final Color color;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '$semanticLabel${label.isEmpty ? '' : ', $label'}',
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            DriverSocialIcon(
              glyph: glyph,
              color: color,
              filled: filled,
              size: 22,
            ),
            if (label.isNotEmpty) ...[
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: color,
                  fontSize: AppAppearance.fontSizeSmall,
                  fontWeight: AppAppearance.fontWeightSemiBold,
                ),
              ),
            ],
          ],
        ),
      ),
    ),
  );
}

class _DriverAvatar extends StatelessWidget {
  const _DriverAvatar({
    super.key,
    required this.url,
    this.name = '',
    this.size = 40,
    this.showRing = true,
  });
  final String? url;
  final String name;
  final double size;
  final bool showRing;

  @override
  Widget build(BuildContext context) {
    final image = avatarImageProvider(url);
    final fallback = ColoredBox(
      color: AppAppearance.driverSocialCardSurface,
      child: Center(
        child: Text(
          _initial(name),
          style: TextStyle(
            color: AppAppearance.foodPrimary,
            fontSize: size * 0.38,
            fontWeight: AppAppearance.fontWeightBold,
          ),
        ),
      ),
    );
    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all(showRing ? 2 : 1),
      decoration: showRing
          ? const BoxDecoration(
              shape: BoxShape.circle,
              gradient: SweepGradient(
                colors: [
                  AppAppearance.driverSocialPostGradientPurple,
                  AppAppearance.driverSocialPostGradientPink,
                  AppAppearance.driverSocialPostGradientGold,
                  AppAppearance.driverSocialPostGradientPurple,
                ],
              ),
            )
          : BoxDecoration(
              shape: BoxShape.circle,
              color: AppAppearance.paletteWhite,
              border: Border.all(color: AppAppearance.driverSocialDivider),
            ),
      child: ClipOval(
        child: image == null
            ? fallback
            : Image(
                image: image,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stackTrace) => fallback,
              ),
      ),
    );
  }
}

class _CreateTextStoryDialog extends StatefulWidget {
  const _CreateTextStoryDialog({required this.api});
  final DriverSocialApi api;

  @override
  State<_CreateTextStoryDialog> createState() => _CreateTextStoryDialogState();
}

class _CreateTextStoryDialogState extends State<_CreateTextStoryDialog> {
  final TextEditingController _text = TextEditingController();
  Color _color = AppAppearance.foodPrimary;
  bool _saving = false;
  String? _error;
  static const _colors = [
    AppAppearance.foodPrimary,
    AppAppearance.driverSocialConnectionGreen,
    AppAppearance.driverSocialConnectionRed,
    AppAppearance.driverSocialConnectionPurple,
  ];

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_text.text.trim().isEmpty) {
      setState(() => _error = 'Digite o texto do story.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.api.createTextStory(
        content: _text.text.trim(),
        bgColor: '0x${_color.toARGB32().toRadixString(16).padLeft(8, '0')}',
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _errorMessage(error);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Story de texto'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          controller: _text,
          maxLength: 280,
          maxLines: 5,
          textAlign: TextAlign.center,
          decoration: const InputDecoration(hintText: 'Compartilhe uma ideia'),
        ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: _colors
              .map(
                (color) => IconButton(
                  tooltip: 'Selecionar cor de fundo',
                  onPressed: _saving
                      ? null
                      : () => setState(() => _color = color),
                  icon: Icon(Icons.circle, color: color, size: 30),
                ),
              )
              .toList(),
        ),
        if (_error != null) _InlineError(_error!),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _saving ? null : () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: _saving ? null : _submit,
        child: _saving
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : const Text('Publicar'),
      ),
    ],
  );
}

class _DriverStoryViewer extends StatelessWidget {
  const _DriverStoryViewer({required this.stories, required this.providerApi});

  final List<DriverSocialJson> stories;
  final ProviderApi providerApi;

  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    backgroundColor: AppAppearance.paletteBlack,
    child: Stack(
      children: [
        PageView.builder(
          itemCount: stories.length,
          itemBuilder: (context, index) {
            final story = stories[index];
            final isText = story['type'] == 'text';
            return ColoredBox(
              color: isText
                  ? _storyColor(story['bgColor'])
                  : AppAppearance.paletteBlack,
              child: Center(
                child: isText
                    ? Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text(
                          story['content']?.toString() ?? '',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppAppearance.paletteWhite,
                            fontSize: AppAppearance.fontSizeDisplayHeading,
                            fontWeight: AppAppearance.fontWeightSemiBold,
                          ),
                        ),
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (story['mediaUrl'] is String)
                            Expanded(
                              child: _socialImage(
                                story['mediaUrl'] as String,
                                providerApi,
                                fit: BoxFit.contain,
                              ),
                            ),
                          if ((story['content']?.toString() ?? '').isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.all(20),
                              child: Text(
                                story['content'].toString(),
                                style: const TextStyle(
                                  color: AppAppearance.paletteWhite,
                                  fontSize: AppAppearance.fontSizeTitle,
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
            );
          },
        ),
        Positioned(
          top: MediaQuery.paddingOf(context).top + 8,
          right: 8,
          child: IconButton(
            tooltip: 'Fechar stories',
            onPressed: () => Navigator.pop(context),
            color: AppAppearance.paletteWhite,
            icon: const Icon(Icons.close),
          ),
        ),
      ],
    ),
  );
}

class DriverSocialCommentsSheet extends StatefulWidget {
  const DriverSocialCommentsSheet({
    super.key,
    required this.api,
    required this.postId,
  });

  final DriverSocialApi api;
  final String postId;

  @override
  State<DriverSocialCommentsSheet> createState() =>
      _DriverSocialCommentsSheetState();
}

class _DriverSocialCommentsSheetState extends State<DriverSocialCommentsSheet> {
  final TextEditingController _text = TextEditingController();
  List<DriverSocialJson> _comments = const [];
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
      final comments = await widget.api.comments(widget.postId);
      if (mounted) {
        setState(() {
          _comments = comments;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = _errorMessage(error);
          _loading = false;
        });
      }
    }
  }

  Future<void> _send() async {
    if (_text.text.trim().isEmpty) return;
    setState(() => _sending = true);
    try {
      await widget.api.addComment(widget.postId, _text.text.trim());
      _text.clear();
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => SizedBox(
    height: MediaQuery.sizeOf(context).height * 0.75,
    child: Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            'Comentários',
            style: Theme.of(context).textTheme.titleLarge,
          ),
        ),
        if (_error != null) _RetryCard(message: _error!, onRetry: _load),
        Expanded(
          child: _loading && _comments.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : _comments.isEmpty
              ? const Center(child: Text('Seja a primeira pessoa a comentar.'))
              : ListView.builder(
                  itemCount: _comments.length,
                  itemBuilder: (context, index) {
                    final comment = _comments[index];
                    return ListTile(
                      leading: const CircleAvatar(
                        child: Icon(Icons.person_outline),
                      ),
                      title: Text(comment['name']?.toString() ?? 'Motorista'),
                      subtitle: Text(comment['body']?.toString() ?? ''),
                    );
                  },
                ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _text,
                    maxLength: 1000,
                    decoration: const InputDecoration(
                      hintText: 'Escreva um comentário',
                      counterText: '',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  tooltip: 'Enviar comentário',
                  onPressed: _sending ? null : _send,
                  icon: _sending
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

class _RetryCard extends StatelessWidget {
  const _RetryCard({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          Expanded(child: Text(message)),
          TextButton(onPressed: onRetry, child: const Text('Tentar novamente')),
        ],
      ),
    ),
  );
}

class _InlineError extends StatelessWidget {
  const _InlineError(this.message);
  final String message;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Text(
      message,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}

double driverSocialInstagramAspectRatio(int width, int height) {
  if (width <= 0 || height <= 0) return 1;
  return (width / height).clamp(0.8, 1.91).toDouble();
}

ResizeImage _socialImageProvider(String path, ProviderApi api) {
  final url = path.startsWith('http') ? path : '${ApiConfig.baseUrl}$path';
  final token = api.token();
  return ResizeImage(
    NetworkImage(
      url,
      headers: token == null ? const {} : {'Authorization': 'Bearer $token'},
    ),
    width: 1200,
  );
}

Widget _socialImage(String path, ProviderApi api, {required BoxFit fit}) {
  if (path.trim().isEmpty) {
    return Semantics(
      label: 'Ilustração original exibida porque não há foto nesta publicação',
      child: DriverSocialPhotoPlaceholder(),
    );
  }
  return Image(
    image: _socialImageProvider(path, api),
    fit: fit,
    errorBuilder: (context, error, stackTrace) => Semantics(
      label: 'Ilustração original exibida porque a foto não pôde ser carregada',
      child: DriverSocialPhotoPlaceholder(),
    ),
    loadingBuilder: (context, child, progress) => progress == null
        ? child
        : Stack(
            fit: StackFit.expand,
            children: [
              const DriverSocialPhotoPlaceholder(),
              const Center(child: CircularProgressIndicator()),
            ],
          ),
  );
}

TextSpan _postTextSpan(String text, TextStyle? normalStyle) {
  final spans = <TextSpan>[];
  final hashtag = RegExp(r'#[A-Za-z0-9_À-ÿ]+');
  var cursor = 0;
  for (final match in hashtag.allMatches(text)) {
    if (match.start > cursor) {
      spans.add(
        TextSpan(text: text.substring(cursor, match.start), style: normalStyle),
      );
    }
    spans.add(
      TextSpan(
        text: match.group(0),
        style: normalStyle?.copyWith(
          color: AppAppearance.driverSocialActionAccent,
          fontWeight: AppAppearance.fontWeightSemiBold,
        ),
      ),
    );
    cursor = match.end;
  }
  if (cursor < text.length || spans.isEmpty) {
    spans.add(TextSpan(text: text.substring(cursor), style: normalStyle));
  }
  return TextSpan(children: spans);
}

String _initial(String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return 'M';
  return String.fromCharCode(trimmed.runes.first).toUpperCase();
}

List<DriverSocialJson> _latestStories(List<DriverSocialJson> stories) {
  final latest = <String, DriverSocialJson>{};
  for (final story in stories) {
    final authorId = story['authorId']?.toString();
    if (authorId != null) latest[authorId] = story;
  }
  return latest.values.toList(growable: false);
}

DriverSocialJson _map(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return <String, dynamic>{};
}

int _asInt(dynamic value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;

bool _asBool(dynamic value) => value == true || value == 1 || value == '1';

Color _storyColor(dynamic raw) {
  var value = raw?.toString().trim() ?? '';
  value = value.replaceFirst(RegExp(r'^(0x|#)', caseSensitive: false), '');
  if (value.length == 6) value = 'FF$value';
  return Color(
    int.tryParse(value, radix: 16) ?? AppAppearance.foodPrimary.toARGB32(),
  );
}

String _relativeTime(String? raw) {
  final date = DateTime.tryParse(raw ?? '')?.toLocal();
  if (date == null) return '';
  final age = DateTime.now().difference(date);
  if (age.inMinutes < 1) return 'agora';
  if (age.inHours < 1) return 'há ${age.inMinutes} min';
  if (age.inDays < 1) return 'há ${age.inHours} h';
  return 'há ${age.inDays} d';
}

String _errorMessage(Object error) =>
    error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
