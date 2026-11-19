import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:flowai/theme/app_appearance.dart';
import '../../services/provider_api.dart';
import '../../utils/avatar_image.dart';
import '../../widgets/app_ui/app_button.dart';
import '../../widgets/app_ui/app_dialog.dart';

typedef JsonMap = Map<String, dynamic>;

List<JsonMap> _mapList(dynamic value) => value is List
    ? value.whereType<Map>().map((item) => JsonMap.from(item)).toList()
    : <JsonMap>[];

String _errorText(Object error) =>
    error.toString().replaceFirst('Exception: ', '');

Uri? driverSocialAvatarUri(Object? rawSeed) {
  final seed = rawSeed?.toString().trim();
  if (seed == null || seed.isEmpty) return null;
  final anonymousSeed = sha256.convert(utf8.encode(seed)).toString();
  return Uri.https('api.dicebear.com', '/10.x/notionists/png', {
    'seed': anonymousSeed,
    'size': '128',
    'backgroundColor': 'f2e9fc',
  });
}

void _showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

class DriverSocialProfilePage extends StatelessWidget {
  const DriverSocialProfilePage({
    super.key,
    required this.profile,
    this.connectedAt,
    this.onDisconnect,
    this.connectionsCount = 0,
    this.conversationsCount = 0,
    this.completedRidesCount = 0,
    this.onOpenConnections,
    this.onOpenMessages,
    this.onOpenRideHistory,
  });

  final JsonMap profile;
  final DateTime? connectedAt;
  final Future<bool> Function()? onDisconnect;
  final int connectionsCount;
  final int conversationsCount;
  final int completedRidesCount;
  final VoidCallback? onOpenConnections;
  final VoidCallback? onOpenMessages;
  final VoidCallback? onOpenRideHistory;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Perfil na rede')),
    body: DriverSocialProfileContent(
      profile: profile,
      connectedAt: connectedAt,
      onDisconnect: onDisconnect,
      connectionsCount: connectionsCount,
      conversationsCount: conversationsCount,
      completedRidesCount: completedRidesCount,
      onOpenConnections: onOpenConnections,
      onOpenMessages: onOpenMessages,
      onOpenRideHistory: onOpenRideHistory,
    ),
  );
}

class DriverSocialProfileContent extends StatelessWidget {
  const DriverSocialProfileContent({
    super.key,
    required this.profile,
    this.connectedAt,
    this.onDisconnect,
    this.connectionsCount = 0,
    this.conversationsCount = 0,
    this.completedRidesCount = 0,
    this.onOpenConnections,
    this.onOpenMessages,
    this.onOpenRideHistory,
  });

  final JsonMap profile;
  final DateTime? connectedAt;
  final Future<bool> Function()? onDisconnect;
  final int connectionsCount;
  final int conversationsCount;
  final int completedRidesCount;
  final VoidCallback? onOpenConnections;
  final VoidCallback? onOpenMessages;
  final VoidCallback? onOpenRideHistory;

  Future<void> _disconnect(BuildContext context) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Desconectar motorista?'),
        content: const Text(
          'A conversa direta será encerrada e vocês precisarão se conectar novamente para trocar mensagens.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Manter conexão'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Desconectar'),
          ),
        ],
      ),
    );
    if (confirmed != true || onDisconnect == null) return;
    if (await onDisconnect!() && context.mounted) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final rating = double.tryParse(profile['ratingAvg']?.toString() ?? '');
    final favoriteCount = int.tryParse(
      profile['passengerFavoriteCount']?.toString() ?? '',
    );
    final vehicle = [
      profile['vehicleType'],
      profile['vehicleModel'],
    ].whereType<String>().where((value) => value.trim().isNotEmpty).join(' • ');
    final hasQuickAccess =
        onOpenConnections != null &&
        onOpenMessages != null &&
        onOpenRideHistory != null;

    return ListView(
      padding: EdgeInsets.fromLTRB(
        AppAppearance.pageGutter(context),
        DriverSocialAppearance.pagePadding.top,
        AppAppearance.pageGutter(context),
        DriverSocialAppearance.pagePadding.bottom,
      ),
      children: [
        Container(
          key: const ValueKey('driver-profile-header'),
          padding: DriverSocialAppearance.profileHeaderPadding,
          decoration: BoxDecoration(
            color: DriverSocialAppearance.surface,
            borderRadius: BorderRadius.circular(
              DriverSocialAppearance.profileHeaderRadius,
            ),
            border: Border.all(color: DriverSocialAppearance.border),
          ),
          child: Column(
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  DriverSocialAvatar(
                    key: const ValueKey('driver-profile-avatar'),
                    url: profile['avatarUrl'],
                    seed: profile['id'],
                    radius: DriverSocialAppearance.profileAvatarRadius,
                    ring: true,
                  ),
                  const SizedBox(width: DriverSocialAppearance.space20),
                  Expanded(
                    child: Column(
                      key: const ValueKey('driver-profile-identity'),
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          profile['name']?.toString() ?? 'Motorista',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.titleLarge
                              ?.copyWith(
                                color: DriverSocialAppearance.ink,
                                fontWeight: DriverSocialAppearance.strongWeight,
                              ),
                        ),
                        if (vehicle.isNotEmpty) ...[
                          const SizedBox(height: DriverSocialAppearance.space4),
                          Text(
                            vehicle,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.bodyLarge
                                ?.copyWith(color: DriverSocialAppearance.muted),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: DriverSocialAppearance.space1),
              Row(
                key: const ValueKey('driver-profile-stats'),
                children: [
                  Expanded(
                    child: _DriverProfileStat(
                      key: const ValueKey('driver-profile-rating'),
                      icon: Icons.star_rounded,
                      value: rating == null ? '—' : rating.toStringAsFixed(1),
                      semanticLabel: 'Avaliação',
                    ),
                  ),
                  Expanded(
                    child: _DriverProfileStat(
                      key: const ValueKey('driver-profile-favorites'),
                      icon: Icons.favorite_border_rounded,
                      value: (favoriteCount ?? 0).toString(),
                      semanticLabel: 'Passageiros que favoritaram',
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        if (hasQuickAccess) ...[
          const SizedBox(height: DriverSocialAppearance.space16),
          Container(
            key: const ValueKey('driver-profile-quick-access'),
            padding: DriverSocialAppearance.quickAccessPadding,
            decoration: BoxDecoration(
              color: DriverSocialAppearance.surface,
              borderRadius: BorderRadius.circular(
                DriverSocialAppearance.radius,
              ),
              border: Border.all(color: DriverSocialAppearance.border),
            ),
            child: Row(
              children: [
                Expanded(
                  child: _DriverProfileLink(
                    key: const ValueKey('driver-profile-connections'),
                    icon: Icons.people_outline_rounded,
                    title: 'Conexões',
                    count: connectionsCount,
                    countKey: const ValueKey(
                      'driver-profile-connections-count',
                    ),
                    onTap: onOpenConnections!,
                  ),
                ),
                Expanded(
                  child: _DriverProfileLink(
                    key: const ValueKey('driver-profile-chat'),
                    icon: Icons.chat_bubble_outline_rounded,
                    title: 'Chat',
                    count: conversationsCount,
                    countKey: const ValueKey('driver-profile-chat-count'),
                    onTap: onOpenMessages!,
                  ),
                ),
                Expanded(
                  child: _DriverProfileLink(
                    key: const ValueKey('driver-profile-rides'),
                    icon: Icons.route_outlined,
                    title: 'Corridas feitas',
                    count: completedRidesCount,
                    countKey: const ValueKey('driver-profile-rides-count'),
                    onTap: onOpenRideHistory!,
                  ),
                ),
              ],
            ),
          ),
        ],
        if (connectedAt != null) ...[
          const SizedBox(height: DriverSocialAppearance.space12),
          _DriverProfileSection(
            title: 'Na sua rede',
            child: Text(
              'Conectado desde ${DateFormat('dd/MM/yyyy').format(connectedAt!)}',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                color: DriverSocialAppearance.ink,
              ),
            ),
          ),
        ],
        if (onDisconnect != null) ...[
          const SizedBox(height: DriverSocialAppearance.space24),
          SizedBox(
            height: DriverSocialAppearance.profileActionHeight,
            child: OutlinedButton.icon(
              onPressed: () => _disconnect(context),
              icon: const Icon(Icons.person_remove_outlined),
              label: const Text('Desconectar'),
              style: AppAppearance.outlinedButtonStyle(
                foregroundColor: DriverSocialAppearance.danger,
                side: const BorderSide(color: DriverSocialAppearance.danger),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _DriverProfileLink extends StatelessWidget {
  const _DriverProfileLink({
    super.key,
    required this.icon,
    required this.title,
    required this.count,
    required this.countKey,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final int count;
  final Key countKey;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: '$title: $count',
    child: Material(
      color: DriverSocialAppearance.surface,
      borderRadius: BorderRadius.circular(
        DriverSocialAppearance.listItemRadius,
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(
          DriverSocialAppearance.listItemRadius,
        ),
        onTap: onTap,
        child: Padding(
          padding: DriverSocialAppearance.quickLinkPadding,
          child: AppButtonContent(
            leading: Row(
              key: countKey,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  icon,
                  color: DriverSocialAppearance.primary,
                  size: DriverSocialAppearance.quickLinkIconSize,
                ),
                const SizedBox(width: DriverSocialAppearance.space4),
                Text(
                  '$count',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelLarge?.copyWith(
                    color: DriverSocialAppearance.ink,
                    fontWeight: DriverSocialAppearance.strongWeight,
                  ),
                ),
              ],
            ),
            label: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: DriverSocialAppearance.ink,
                fontWeight: DriverSocialAppearance.strongWeight,
              ),
            ),
            gap: DriverSocialAppearance.space4,
            expandLabel: true,
          ),
        ),
      ),
    ),
  );
}

class _DriverProfileStat extends StatelessWidget {
  const _DriverProfileStat({
    super.key,
    required this.icon,
    required this.value,
    required this.semanticLabel,
  });

  final IconData icon;
  final String value;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) => Semantics(
    label: '$semanticLabel: $value',
    child: ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: DriverSocialAppearance.space4,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              icon,
              color: DriverSocialAppearance.primary,
              size: DriverSocialAppearance.statIconSize,
            ),
            const SizedBox(width: DriverSocialAppearance.space6),
            Text(
              value,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: DriverSocialAppearance.ink,
                fontWeight: DriverSocialAppearance.strongWeight,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _DriverProfileSection extends StatelessWidget {
  const _DriverProfileSection({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: DriverSocialAppearance.panelPadding,
    decoration: BoxDecoration(
      color: DriverSocialAppearance.surface,
      borderRadius: BorderRadius.circular(DriverSocialAppearance.radius),
      border: Border.all(color: DriverSocialAppearance.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            color: DriverSocialAppearance.ink,
            fontWeight: DriverSocialAppearance.strongWeight,
          ),
        ),
        const SizedBox(height: DriverSocialAppearance.space8),
        child,
      ],
    ),
  );
}

class DriverSocialFeedTab extends StatefulWidget {
  const DriverSocialFeedTab({
    super.key,
    required this.api,
    required this.profile,
    required this.connections,
    required this.onViewConnections,
    required this.onOpenProfile,
  });

  final ProviderApi api;
  final JsonMap? profile;
  final List<JsonMap> connections;
  final VoidCallback onViewConnections;
  final ValueChanged<JsonMap> onOpenProfile;

  @override
  State<DriverSocialFeedTab> createState() => _DriverSocialFeedTabState();
}

class _DriverSocialFeedTabState extends State<DriverSocialFeedTab> {
  List<JsonMap> _posts = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await widget.api.request('GET', '/driver-network/feed');
      if (!mounted) return;
      setState(() {
        _posts = _mapList((response as Map)['posts']);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _errorText(error);
        _loading = false;
      });
    }
  }

  Future<void> _createPost() async {
    final draft = await showDialog<_PostDraft>(
      context: context,
      builder: (_) => const _CreatePostDialog(),
    );
    if (draft == null || !mounted) return;

    final uploadedIds = <String>[];
    try {
      for (final image in draft.images) {
        final bytes = await image.readAsBytes();
        final contentType = _imageContentType(image.name);
        if (contentType == null) {
          throw Exception('Use imagens JPEG, PNG ou WebP.');
        }
        final reservation =
            await widget.api.request('POST', '/driver-network/media', {
                  'mediaType': 'IMAGE',
                  'contentType': contentType,
                  'sizeBytes': bytes.length,
                })
                as Map;
        final id = reservation['id'].toString();
        uploadedIds.add(id);
        await widget.api.uploadBytes(
          reservation['uploadPath'].toString(),
          bytes,
          contentType: contentType,
        );
      }
      await widget.api.request('POST', '/driver-network/feed', {
        'text': draft.text,
        'photoIds': uploadedIds,
      });
      if (!mounted) return;
      await _load();
      if (mounted) _showMessage(context, 'Publicação compartilhada.');
    } catch (error) {
      for (final id in uploadedIds) {
        try {
          await widget.api.request('DELETE', '/driver-network/media/$id');
        } catch (_) {
          // Keep the original publishing error visible.
        }
      }
      if (mounted) _showMessage(context, _errorText(error));
    }
  }

  String? _imageContentType(String name) {
    switch (name.split('.').last.toLowerCase()) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      default:
        return null;
    }
  }

  Future<void> _toggleLike(JsonMap post) async {
    try {
      final result =
          await widget.api.request(
                'POST',
                '/driver-network/feed/${post['id']}/like',
              )
              as Map;
      if (!mounted) return;
      setState(() {
        post['likedByMe'] = result['liked'] == true;
        post['likeCount'] = result['likeCount'] ?? post['likeCount'];
      });
    } catch (error) {
      if (mounted) _showMessage(context, _errorText(error));
    }
  }

  Future<void> _showComments(JsonMap post) async {
    await showAppFullScreenBottomSheet<void>(
      context: context,
      builder: (_) => _PostCommentsSheet(api: widget.api, post: post),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _posts.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: _error != null && _posts.isEmpty
          ? ListView(
              children: [
                const SizedBox(
                  height: DriverSocialAppearance.profilePlaceholderHeight,
                ),
                Center(child: Text(_error!)),
                Center(
                  child: TextButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Tentar novamente'),
                  ),
                ),
              ],
            )
          : CustomScrollView(
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                SliverToBoxAdapter(
                  child: _DriverConnectionStrip(
                    profile: widget.profile,
                    connections: widget.connections,
                    onViewConnections: widget.onViewConnections,
                    onOpenProfile: widget.onOpenProfile,
                  ),
                ),
                SliverToBoxAdapter(
                  child: Card(
                    margin: const EdgeInsets.fromLTRB(
                      DriverSocialAppearance.space12,
                      DriverSocialAppearance.space8,
                      DriverSocialAppearance.space12,
                      DriverSocialAppearance.space12,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: DriverSocialAppearance.space12,
                        vertical: DriverSocialAppearance.space10,
                      ),
                      child: Row(
                        children: [
                          DriverSocialAvatar(
                            url: widget.profile?['avatarUrl'],
                            seed: widget.profile?['id'],
                          ),
                          const SizedBox(width: DriverSocialAppearance.space10),
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _createPost,
                              style: AppAppearance.outlinedButtonStyle(
                                alignment: Alignment.centerLeft,
                                foregroundColor: DriverSocialAppearance.muted,
                                side: const BorderSide(
                                  color: DriverSocialAppearance.border,
                                ),
                                minimumSize: const Size(
                                  AppAppearance.layoutSize0,
                                  DriverSocialAppearance
                                      .feedComposerButtonHeight,
                                ),
                                backgroundColor:
                                    DriverSocialAppearance.background,
                              ),
                              child: const Text('Compartilhe com a rede'),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Adicionar fotos à publicação',
                            onPressed: _createPost,
                            icon: const Icon(Icons.photo_camera_outlined),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                if (_error != null)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(
                        DriverSocialAppearance.space16,
                      ),
                      child: Text(
                        _error!,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
                if (_posts.isEmpty)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: Center(
                      child: Text('Ainda não há publicações na rede.'),
                    ),
                  )
                else
                  SliverList.builder(
                    itemCount: _posts.length,
                    itemBuilder: (context, index) {
                      final post = _posts[index];
                      final author = post['author'] is Map
                          ? JsonMap.from(post['author'] as Map)
                          : <String, dynamic>{};
                      final photos = _mapList(post['photos']);
                      final timestamp = DateTime.tryParse(
                        post['createdAt']?.toString() ?? '',
                      );
                      return Card(
                        margin: const EdgeInsets.fromLTRB(
                          DriverSocialAppearance.space12,
                          DriverSocialAppearance.space2,
                          DriverSocialAppearance.space12,
                          DriverSocialAppearance.space12,
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ListTile(
                              contentPadding: const EdgeInsets.fromLTRB(
                                DriverSocialAppearance.space14,
                                DriverSocialAppearance.space4,
                                DriverSocialAppearance.space8,
                                DriverSocialAppearance.space0,
                              ),
                              onTap: () => widget.onOpenProfile(author),
                              leading: DriverSocialAvatar(
                                url: author['avatarUrl'],
                                seed: author['id'],
                                radius: DriverSocialAppearance
                                    .feedAuthorAvatarRadius,
                                ring: true,
                              ),
                              title: Text(
                                author['name']?.toString() ?? 'Motorista',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight:
                                      DriverSocialAppearance.strongWeight,
                                ),
                              ),
                              subtitle: timestamp == null
                                  ? null
                                  : Text(
                                      DateFormat(
                                        'dd MMM · HH:mm',
                                      ).format(timestamp),
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: DriverSocialAppearance.muted,
                                          ),
                                    ),
                              trailing: IconButton(
                                tooltip: 'Mais opções',
                                onPressed: () {},
                                icon: const Icon(Icons.more_horiz_rounded),
                              ),
                            ),
                            if ((post['text']?.toString() ?? '').isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  DriverSocialAppearance.space16,
                                  DriverSocialAppearance.space8,
                                  DriverSocialAppearance.space16,
                                  DriverSocialAppearance.space14,
                                ),
                                child: Text(
                                  post['text'].toString(),
                                  style: Theme.of(context).textTheme.bodyLarge
                                      ?.copyWith(
                                        height: DriverSocialAppearance
                                            .feedBodyLineHeight,
                                      ),
                                ),
                              ),
                            if (photos.isNotEmpty)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: DriverSocialAppearance.space10,
                                ),
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(
                                    DriverSocialAppearance.feedImageRadius,
                                  ),
                                  child: SizedBox(
                                    height:
                                        DriverSocialAppearance.feedPhotoHeight,
                                    child: PageView.builder(
                                      itemCount: photos.length,
                                      itemBuilder: (_, photoIndex) =>
                                          _SocialImage(
                                            api: widget.api,
                                            mediaId: photos[photoIndex]['id']
                                                .toString(),
                                          ),
                                    ),
                                  ),
                                ),
                              ),
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                DriverSocialAppearance.space8,
                                DriverSocialAppearance.space4,
                                DriverSocialAppearance.space12,
                                DriverSocialAppearance.space4,
                              ),
                              child: Row(
                                children: [
                                  IconButton(
                                    tooltip: post['likedByMe'] == true
                                        ? 'Descurtir'
                                        : 'Curtir',
                                    onPressed: () => _toggleLike(post),
                                    icon: Icon(
                                      post['likedByMe'] == true
                                          ? Icons.favorite_rounded
                                          : Icons.favorite_border_rounded,
                                      color: post['likedByMe'] == true
                                          ? DriverSocialAppearance.primary
                                          : null,
                                    ),
                                  ),
                                  Text('${post['likeCount'] ?? 0}'),
                                  const SizedBox(
                                    width: DriverSocialAppearance.space12,
                                  ),
                                  IconButton(
                                    tooltip: 'Comentários',
                                    onPressed: () => _showComments(post),
                                    icon: const Icon(
                                      Icons.mode_comment_outlined,
                                    ),
                                  ),
                                  Text('${post['commentCount'] ?? 0}'),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                const SliverToBoxAdapter(
                  child: SizedBox(height: DriverSocialAppearance.space16),
                ),
              ],
            ),
    );
  }
}

class _DriverConnectionStrip extends StatelessWidget {
  const _DriverConnectionStrip({
    required this.profile,
    required this.connections,
    required this.onViewConnections,
    required this.onOpenProfile,
  });

  final JsonMap? profile;
  final List<JsonMap> connections;
  final VoidCallback onViewConnections;
  final ValueChanged<JsonMap> onOpenProfile;

  @override
  Widget build(BuildContext context) {
    final people = <(JsonMap, String)>[
      if (profile != null) (profile!, 'Você'),
      ...connections.map((connection) {
        final counterpart = connection['counterpart'] is Map
            ? JsonMap.from(connection['counterpart'] as Map)
            : <String, dynamic>{};
        return (counterpart, counterpart['name']?.toString() ?? 'Motorista');
      }),
    ];
    if (people.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        DriverSocialAppearance.space16,
        DriverSocialAppearance.space8,
        DriverSocialAppearance.space8,
        DriverSocialAppearance.space4,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Motoristas conectados',
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: DriverSocialAppearance.ink,
                    fontWeight: DriverSocialAppearance.strongWeight,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: onViewConnections,
                icon: const Icon(
                  Icons.arrow_forward_rounded,
                  size: DriverSocialAppearance.connectionActionIconSize,
                ),
                label: const Text('Ver todos'),
              ),
            ],
          ),
          SizedBox(
            height: DriverSocialAppearance.connectionStripHeight,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: people.length,
              separatorBuilder: (_, _) =>
                  const SizedBox(width: DriverSocialAppearance.space8),
              itemBuilder: (context, index) {
                final (person, label) = people[index];
                return SizedBox(
                  width: DriverSocialAppearance.connectionItemWidth,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(
                      DriverSocialAppearance.listItemRadius,
                    ),
                    onTap: () => onOpenProfile(person),
                    child: Column(
                      children: [
                        Container(
                          width:
                              DriverSocialAppearance.connectionAvatarOuterSize,
                          height:
                              DriverSocialAppearance.connectionAvatarOuterSize,
                          padding: const EdgeInsets.all(
                            DriverSocialAppearance.avatarRingInset,
                          ),
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: const LinearGradient(
                              colors: [
                                DriverSocialAppearance.primary,
                                DriverSocialAppearance.secondary,
                              ],
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                            boxShadow: const [
                              DriverSocialAppearance.avatarShadow,
                            ],
                          ),
                          child: DriverSocialAvatar(
                            url: person['avatarUrl'],
                            seed: person['id'],
                            radius:
                                DriverSocialAppearance.connectionAvatarRadius,
                          ),
                        ),
                        const SizedBox(height: DriverSocialAppearance.space4),
                        Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(color: DriverSocialAppearance.ink),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _PostDraft {
  const _PostDraft({required this.text, required this.images});

  final String text;
  final List<XFile> images;
}

class _CreatePostDialog extends StatefulWidget {
  const _CreatePostDialog();

  @override
  State<_CreatePostDialog> createState() => _CreatePostDialogState();
}

class _CreatePostDialogState extends State<_CreatePostDialog> {
  final _controller = TextEditingController();
  final _picker = ImagePicker();
  List<XFile> _images = [];

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _pickImages() async {
    final selected = await _picker.pickMultiImage(limit: 5, imageQuality: 88);
    if (mounted) setState(() => _images = selected.take(5).toList());
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty && _images.isEmpty) return;
    Navigator.pop(context, _PostDraft(text: text, images: _images));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Nova publicação'),
    content: SizedBox(
      width: DriverSocialAppearance.postDialogWidth,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            minLines: 3,
            maxLines: 6,
            maxLength: 2000,
            decoration: const InputDecoration(
              hintText: 'O que você quer compartilhar com os motoristas?',
              border: OutlineInputBorder(),
            ),
          ),
          OutlinedButton.icon(
            onPressed: _pickImages,
            icon: const Icon(Icons.photo_library_outlined),
            label: Text(
              _images.isEmpty
                  ? 'Adicionar fotos'
                  : '${_images.length} foto(s) selecionada(s)',
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Publicar')),
    ],
  );
}

class _PostCommentsSheet extends StatefulWidget {
  const _PostCommentsSheet({required this.api, required this.post});

  final ProviderApi api;
  final JsonMap post;

  @override
  State<_PostCommentsSheet> createState() => _PostCommentsSheetState();
}

class _PostCommentsSheetState extends State<_PostCommentsSheet> {
  final _controller = TextEditingController();
  List<JsonMap> _comments = [];
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final response =
          await widget.api.request(
                'GET',
                '/driver-network/feed/${widget.post['id']}/comments',
              )
              as Map;
      if (!mounted) return;
      setState(() {
        _comments = _mapList(response['comments']);
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _errorText(error);
        _loading = false;
      });
    }
  }

  Future<void> _send() async {
    final body = _controller.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.api.request(
        'POST',
        '/driver-network/feed/${widget.post['id']}/comments',
        {'body': body},
      );
      _controller.clear();
      await _load();
    } catch (error) {
      if (mounted) _showMessage(context, _errorText(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) => SafeArea(
    child: SizedBox(
      height:
          MediaQuery.sizeOf(context).height *
          DriverSocialAppearance.commentsSheetHeightFactor,
      child: Column(
        children: [
          Padding(
            padding: DriverSocialAppearance.panelPadding,
            child: Text(
              'Comentários',
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
          if (_error != null)
            ListTile(
              title: Text(_error!),
              trailing: IconButton(
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _comments.isEmpty
                ? const Center(child: Text('Seja o primeiro a comentar.'))
                : ListView.builder(
                    itemCount: _comments.length,
                    itemBuilder: (_, index) {
                      final item = _comments[index];
                      return ListTile(
                        leading: DriverSocialAvatar(
                          url: item['avatarUrl'],
                          seed: item['providerId'],
                        ),
                        title: Text(item['name']?.toString() ?? 'Motorista'),
                        subtitle: Text(item['body']?.toString() ?? ''),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              DriverSocialAppearance.space12,
              DriverSocialAppearance.space8,
              DriverSocialAppearance.space12,
              DriverSocialAppearance.space12,
            ),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _controller,
                    maxLength: 1000,
                    decoration: const InputDecoration(
                      hintText: 'Escreva um comentário',
                      counterText: '',
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
                IconButton(
                  tooltip: 'Enviar comentário',
                  onPressed: _sending ? null : _send,
                  icon: _sending
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(
                            strokeWidth:
                                DriverSocialAppearance.progressStrokeWidth,
                          ),
                        )
                      : const Icon(Icons.send_rounded),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class DriverSocialGroupsTab extends StatefulWidget {
  const DriverSocialGroupsTab({
    super.key,
    required this.api,
    required this.connections,
    required this.onOpenGroup,
  });

  final ProviderApi api;
  final List<JsonMap> connections;
  final ValueChanged<JsonMap> onOpenGroup;

  @override
  State<DriverSocialGroupsTab> createState() => _DriverSocialGroupsTabState();
}

class _DriverSocialGroupsTabState extends State<DriverSocialGroupsTab> {
  List<JsonMap> _groups = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await widget.api.request(
        'GET',
        '/driver-network/groups',
      );
      if (!mounted) return;
      setState(() {
        _groups = _mapList((response as Map)['groups']);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _errorText(error);
        _loading = false;
      });
    }
  }

  Future<void> _createGroup() async {
    if (widget.connections.isEmpty) {
      _showMessage(
        context,
        'Conecte-se a outro motorista para criar um grupo.',
      );
      return;
    }
    final draft = await showDialog<JsonMap>(
      context: context,
      builder: (_) => const _CreateGroupDialog(),
    );
    if (draft == null) return;
    try {
      await widget.api.request('POST', '/driver-network/groups', draft);
      await _load();
      if (mounted) _showMessage(context, 'Grupo criado.');
    } catch (error) {
      if (mounted) _showMessage(context, _errorText(error));
    }
  }

  Future<void> _join(JsonMap group) async {
    try {
      await widget.api.request(
        'POST',
        '/driver-network/groups/${group['id']}/join',
      );
      await _load();
    } catch (error) {
      if (mounted) _showMessage(context, _errorText(error));
    }
  }

  Future<void> _respondInvite(JsonMap group, bool accept) async {
    try {
      await widget.api.request(
        'POST',
        '/driver-network/groups/${group['id']}/invites/${group['inviteId']}/respond',
        {'accept': accept},
      );
      await _load();
      if (mounted && accept) {
        _showMessage(context, 'Você entrou no grupo.');
      }
    } catch (error) {
      if (mounted) _showMessage(context, _errorText(error));
    }
  }

  Future<void> _inviteConnection(JsonMap group) async {
    final connection = await showDialog<JsonMap>(
      context: context,
      builder: (_) => _InviteDriverDialog(connections: widget.connections),
    );
    if (connection == null) return;
    final counterpart = connection['counterpart'] is Map
        ? JsonMap.from(connection['counterpart'] as Map)
        : <String, dynamic>{};
    try {
      await widget.api.request(
        'POST',
        '/driver-network/groups/${group['id']}/invites',
        {'providerId': counterpart['id']},
      );
      if (mounted) _showMessage(context, 'Convite para o grupo enviado.');
    } catch (error) {
      if (mounted) _showMessage(context, _errorText(error));
    }
  }

  Future<void> _leave(JsonMap group) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sair do grupo?'),
        content: Text('Você deixará de receber mensagens de ${group['name']}.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sair'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.api.request(
        'DELETE',
        '/driver-network/groups/${group['id']}/members/me',
      );
      await _load();
    } catch (error) {
      if (mounted) _showMessage(context, _errorText(error));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading && _groups.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            DriverSocialAppearance.space16,
            DriverSocialAppearance.space12,
            DriverSocialAppearance.space16,
            DriverSocialAppearance.space8,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Grupos de motoristas',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              FilledButton.icon(
                onPressed: _createGroup,
                icon: const Icon(Icons.group_add_outlined),
                label: const Text('Criar'),
              ),
              const SizedBox(width: DriverSocialAppearance.space8),
              IconButton(
                tooltip: 'Atualizar grupos',
                onPressed: _load,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
        ),
        if (_error != null)
          ListTile(
            title: Text(_error!),
            trailing: IconButton(
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded),
            ),
          ),
        Expanded(
          child: _groups.isEmpty
              ? ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  children: const [
                    SizedBox(height: DriverSocialAppearance.placeholderHeight),
                    Center(child: Text('Nenhum grupo disponível ainda.')),
                  ],
                )
              : RefreshIndicator(
                  onRefresh: _load,
                  child: ListView.separated(
                    padding: EdgeInsets.fromLTRB(
                      AppAppearance.pageGutter(context),
                      DriverSocialAppearance.inboxListPadding.top,
                      AppAppearance.pageGutter(context),
                      DriverSocialAppearance.inboxListPadding.bottom,
                    ),
                    physics: const AlwaysScrollableScrollPhysics(),
                    itemCount: _groups.length,
                    separatorBuilder: (_, _) =>
                        const SizedBox(height: DriverSocialAppearance.space8),
                    itemBuilder: (context, index) {
                      final group = _groups[index];
                      final isPrivate =
                          group['isPrivate'] == true || group['isPrivate'] == 1;
                      final isMember =
                          group['isMember'] == true || group['isMember'] == 1;
                      final hasInvite = group['inviteId'] != null;
                      return Card(
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: DriverSocialAppearance.space14,
                            vertical: DriverSocialAppearance.space6,
                          ),
                          leading: CircleAvatar(
                            backgroundColor: DriverSocialAppearance.primarySoft,
                            child: Icon(
                              isPrivate
                                  ? Icons.lock_outline_rounded
                                  : Icons.groups_2_outlined,
                              color: DriverSocialAppearance.primary,
                            ),
                          ),
                          title: Text(
                            group['name']?.toString() ?? 'Grupo',
                            style: const TextStyle(
                              fontWeight: DriverSocialAppearance.strongWeight,
                            ),
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(
                              top: DriverSocialAppearance.space4,
                            ),
                            child: Text(
                              [
                                if ((group['description']?.toString() ?? '')
                                    .isNotEmpty)
                                  group['description'].toString(),
                                '${group['memberCount'] ?? 0} motoristas',
                                if (group['ownerName'] != null)
                                  'Criado por ${group['ownerName']}',
                              ].join(' • '),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          trailing: _groupAction(
                            group,
                            isPrivate: isPrivate,
                            isMember: isMember,
                            hasInvite: hasInvite,
                          ),
                        ),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  Widget _groupAction(
    JsonMap group, {
    required bool isPrivate,
    required bool isMember,
    required bool hasInvite,
  }) {
    if (isMember) {
      return PopupMenuButton<String>(
        tooltip: 'Ações do grupo',
        onSelected: (action) {
          if (action == 'chat') widget.onOpenGroup(group);
          if (action == 'invite') _inviteConnection(group);
          if (action == 'leave') _leave(group);
        },
        itemBuilder: (_) => [
          const PopupMenuItem(value: 'chat', child: Text('Abrir mensagens')),
          if (isPrivate)
            const PopupMenuItem(
              value: 'invite',
              child: Text('Convidar conexão'),
            ),
          if (group['myRole'] != 'OWNER')
            const PopupMenuItem(value: 'leave', child: Text('Sair do grupo')),
        ],
      );
    }
    if (hasInvite) {
      return PopupMenuButton<String>(
        tooltip: 'Responder convite',
        onSelected: (action) => _respondInvite(group, action == 'accept'),
        itemBuilder: (_) => const [
          PopupMenuItem(value: 'accept', child: Text('Aceitar convite')),
          PopupMenuItem(value: 'decline', child: Text('Recusar convite')),
        ],
        icon: const Icon(Icons.mark_email_unread_outlined),
      );
    }
    if (!isPrivate) {
      return TextButton(
        onPressed: () => _join(group),
        child: const Text('Entrar'),
      );
    }
    return const Icon(Icons.lock_outline_rounded);
  }
}

class _CreateGroupDialog extends StatefulWidget {
  const _CreateGroupDialog();

  @override
  State<_CreateGroupDialog> createState() => _CreateGroupDialogState();
}

class _CreateGroupDialogState extends State<_CreateGroupDialog> {
  final _name = TextEditingController();
  final _description = TextEditingController();
  bool _private = false;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.length < 2) return;
    Navigator.pop(context, {
      'name': name,
      'description': _description.text.trim(),
      'isPrivate': _private,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Criar grupo'),
    content: SizedBox(
      width: DriverSocialAppearance.postDialogWidth,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            maxLength: 80,
            decoration: const InputDecoration(labelText: 'Nome do grupo'),
          ),
          TextField(
            controller: _description,
            maxLength: 500,
            decoration: const InputDecoration(labelText: 'Descrição'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Grupo privado'),
            subtitle: const Text('Somente membros e convidados podem ver'),
            value: _private,
            onChanged: (value) => setState(() => _private = value),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(onPressed: _submit, child: const Text('Criar')),
    ],
  );
}

class _InviteDriverDialog extends StatefulWidget {
  const _InviteDriverDialog({required this.connections});

  final List<JsonMap> connections;

  @override
  State<_InviteDriverDialog> createState() => _InviteDriverDialogState();
}

class _InviteDriverDialogState extends State<_InviteDriverDialog> {
  String? _selected;

  @override
  Widget build(BuildContext context) {
    final available = widget.connections.where((connection) {
      final counterpart = connection['counterpart'];
      return counterpart is Map && counterpart['id'] != null;
    }).toList();
    return AlertDialog(
      title: const Text('Convidar conexão'),
      content: DropdownButtonFormField<String>(
        initialValue: _selected,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Motorista'),
        items: available.map((connection) {
          final counterpart = JsonMap.from(connection['counterpart'] as Map);
          return DropdownMenuItem(
            value: counterpart['id'].toString(),
            child: Text(counterpart['name']?.toString() ?? 'Motorista'),
          );
        }).toList(),
        onChanged: (value) => setState(() => _selected = value),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _selected == null
              ? null
              : () => Navigator.pop(
                  context,
                  available.firstWhere(
                    (connection) =>
                        (connection['counterpart'] as Map)['id'].toString() ==
                        _selected,
                  ),
                ),
          child: const Text('Convidar'),
        ),
      ],
    );
  }
}

class DriverSocialInboxTab extends StatefulWidget {
  const DriverSocialInboxTab({
    super.key,
    required this.api,
    required this.conversations,
    required this.onRefresh,
    required this.onOpenDirect,
    required this.onOpenGroup,
  });

  final ProviderApi api;
  final List<JsonMap> conversations;
  final Future<void> Function() onRefresh;
  final ValueChanged<JsonMap> onOpenDirect;
  final ValueChanged<JsonMap> onOpenGroup;

  @override
  State<DriverSocialInboxTab> createState() => _DriverSocialInboxTabState();
}

class _DriverSocialInboxTabState extends State<DriverSocialInboxTab>
    with SingleTickerProviderStateMixin {
  List<JsonMap> _groups = [];
  bool _loading = true;
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
    _loadGroups();
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadGroups() async {
    try {
      final response = await widget.api.request(
        'GET',
        '/driver-network/groups',
      );
      if (!mounted) return;
      setState(() {
        _groups = _mapList((response as Map)['groups']).where((group) {
          return group['isMember'] == true || group['isMember'] == 1;
        }).toList();
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loading = false);
      _showMessage(context, _errorText(error));
    }
  }

  Future<void> _refresh() async {
    await Future.wait([widget.onRefresh(), _loadGroups()]);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Container(
          margin: DriverSocialAppearance.inboxTabMargin,
          padding: DriverSocialAppearance.inboxTabPadding,
          decoration: BoxDecoration(
            color: DriverSocialAppearance.surface,
            borderRadius: BorderRadius.circular(
              DriverSocialAppearance.inboxTabRadius,
            ),
            border: Border.all(color: DriverSocialAppearance.border),
            boxShadow: const [DriverSocialAppearance.inboxTabShadow],
          ),
          child: TabBar(
            controller: _tabController,
            dividerColor: DriverSocialAppearance.divider,
            indicatorSize: TabBarIndicatorSize.tab,
            indicator: BoxDecoration(
              color: DriverSocialAppearance.primary,
              borderRadius: BorderRadius.circular(
                DriverSocialAppearance.inboxTabIndicatorRadius,
              ),
            ),
            labelColor: DriverSocialAppearance.surface,
            unselectedLabelColor: DriverSocialAppearance.muted,
            labelStyle: const TextStyle(
              fontWeight: DriverSocialAppearance.strongWeight,
            ),
            tabs: [
              Tab(text: 'Diretas (${widget.conversations.length})'),
              Tab(text: 'Grupos (${_groups.length})'),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabController,
            children: [_directConversationList(), _groupConversationList()],
          ),
        ),
      ],
    );
  }

  Widget _directConversationList() {
    if (widget.conversations.isEmpty) {
      return _emptyConversationList('Suas conversas diretas aparecerão aqui.');
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.separated(
        padding: EdgeInsets.fromLTRB(
          AppAppearance.pageGutter(context),
          DriverSocialAppearance.inboxListPadding.top,
          AppAppearance.pageGutter(context),
          DriverSocialAppearance.inboxListPadding.bottom,
        ),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: widget.conversations.length,
        separatorBuilder: (_, _) =>
            const SizedBox(height: DriverSocialAppearance.space8),
        itemBuilder: (context, index) {
          final conversation = widget.conversations[index];
          final counterpart = conversation['counterpart'] is Map
              ? JsonMap.from(conversation['counterpart'] as Map)
              : <String, dynamic>{};
          final lastMessage = conversation['lastMessage'] is Map
              ? JsonMap.from(conversation['lastMessage'] as Map)
              : <String, dynamic>{};
          final timestamp = DateTime.tryParse(
            lastMessage['createdAt']?.toString() ?? '',
          );
          final unreadCount =
              (conversation['unreadCount'] as num?)?.toInt() ?? 0;
          final preview = switch (lastMessage['kind']) {
            'IMAGE' => 'Foto',
            'VIDEO' => 'Vídeo',
            'AUDIO' => 'Mensagem de voz',
            'LOCATION' => 'Localização',
            _ => lastMessage['body']?.toString() ?? 'Iniciar conversa',
          };
          final isTyping = counterpart['isTyping'] == true;
          return Card(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: DriverSocialAppearance.space14,
                vertical: DriverSocialAppearance.space5,
              ),
              leading: DriverSocialAvatar(
                url: counterpart['avatarUrl'],
                seed: counterpart['id'],
                isOnline: counterpart['isOnline'] == true,
              ),
              title: Text(
                counterpart['name']?.toString() ?? 'Motorista',
                style: const TextStyle(
                  fontWeight: DriverSocialAppearance.strongWeight,
                ),
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(
                  top: DriverSocialAppearance.space2,
                ),
                child: Text(
                  isTyping
                      ? 'digitando...'
                      : '${lastMessage['mine'] == true ? 'Você: ' : ''}$preview',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: isTyping
                        ? DriverSocialAppearance.primary
                        : DriverSocialAppearance.muted,
                    fontWeight: unreadCount > 0 || isTyping
                        ? DriverSocialAppearance.strongWeight
                        : AppAppearance.fontWeightNormal,
                  ),
                ),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (timestamp != null)
                    Text(
                      DateFormat('HH:mm').format(timestamp),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: DriverSocialAppearance.primary,
                        fontWeight: DriverSocialAppearance.strongWeight,
                      ),
                    ),
                  if (unreadCount > 0) ...[
                    const SizedBox(width: DriverSocialAppearance.space8),
                    Container(
                      constraints: const BoxConstraints(
                        minWidth: DriverSocialAppearance.unreadBadgeSize,
                        minHeight: DriverSocialAppearance.unreadBadgeSize,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: DriverSocialAppearance.space6,
                      ),
                      alignment: Alignment.center,
                      decoration: const BoxDecoration(
                        color: DriverSocialAppearance.primary,
                        shape: BoxShape.circle,
                      ),
                      child: Text(
                        unreadCount > 99 ? '99+' : '$unreadCount',
                        style: const TextStyle(
                          color: DriverSocialAppearance.messageBackground,
                          fontSize: DriverSocialAppearance.socialLabelFontSize,
                          fontWeight: DriverSocialAppearance.strongWeight,
                        ),
                      ),
                    ),
                  ],
                  if (timestamp == null && unreadCount == 0)
                    const Icon(Icons.chevron_right_rounded),
                ],
              ),
              onTap: () => widget.onOpenDirect(conversation),
            ),
          );
        },
      ),
    );
  }

  Widget _groupConversationList() {
    if (_loading && _groups.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_groups.isEmpty) {
      return _emptyConversationList(
        'As conversas dos grupos dos quais você participa aparecerão aqui.',
      );
    }
    return RefreshIndicator(
      onRefresh: _refresh,
      child: ListView.separated(
        padding: EdgeInsets.fromLTRB(
          AppAppearance.pageGutter(context),
          DriverSocialAppearance.inboxListPadding.top,
          AppAppearance.pageGutter(context),
          DriverSocialAppearance.inboxListPadding.bottom,
        ),
        physics: const AlwaysScrollableScrollPhysics(),
        itemCount: _groups.length,
        separatorBuilder: (_, _) =>
            const SizedBox(height: DriverSocialAppearance.space8),
        itemBuilder: (context, index) {
          final group = _groups[index];
          return Card(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: DriverSocialAppearance.space14,
                vertical: DriverSocialAppearance.space5,
              ),
              leading: const CircleAvatar(
                backgroundColor: DriverSocialAppearance.primarySoft,
                child: Icon(
                  Icons.groups_2_outlined,
                  color: DriverSocialAppearance.primary,
                ),
              ),
              title: Text(
                group['name']?.toString() ?? 'Grupo',
                style: const TextStyle(
                  fontWeight: DriverSocialAppearance.strongWeight,
                ),
              ),
              subtitle: Text('${group['memberCount'] ?? 0} motoristas'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => widget.onOpenGroup(group),
            ),
          );
        },
      ),
    );
  }

  Widget _emptyConversationList(String message) => RefreshIndicator(
    onRefresh: _refresh,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        const SizedBox(height: DriverSocialAppearance.placeholderHeight),
        Center(child: Text(message, textAlign: TextAlign.center)),
      ],
    ),
  );
}

class DriverSocialChatDialog extends StatefulWidget {
  const DriverSocialChatDialog({
    super.key,
    required this.api,
    required this.messagePath,
    required this.title,
    this.avatarUrl,
    this.avatarSeed,
  });

  final ProviderApi api;
  final String messagePath;
  final String title;
  final Object? avatarUrl;
  final Object? avatarSeed;

  @override
  State<DriverSocialChatDialog> createState() => _DriverSocialChatDialogState();
}

class _DriverSocialChatDialogState extends State<DriverSocialChatDialog> {
  final _controller = TextEditingController();
  List<JsonMap> _messages = [];
  bool _loading = true;
  bool _sending = false;
  bool _loadingMessages = false;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 6), (_) => _load());
  }

  @override
  void dispose() {
    _controller.dispose();
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (_loadingMessages) return;
    _loadingMessages = true;
    try {
      final response = await widget.api.request('GET', widget.messagePath);
      if (!mounted) return;
      setState(() {
        _messages = _mapList((response as Map)['messages']);
        _loading = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _errorText(error);
      });
    } finally {
      _loadingMessages = false;
    }
  }

  Future<void> _sendText() async {
    final body = _controller.text.trim();
    if (body.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      await widget.api.request('POST', widget.messagePath, {
        'kind': 'TEXT',
        'body': body,
      });
      _controller.clear();
      await _load();
    } catch (error) {
      if (mounted) _showMessage(context, _errorText(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _sendAttachment() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['aac', 'm4a', 'mp3', 'ogg', 'wav', 'webm', 'mp4'],
    );
    if (file == null || !mounted) return;
    final details = _mediaDetails(file.name);
    if (details == null) {
      _showMessage(
        context,
        'Não foi possível ler esse arquivo de áudio/vídeo.',
      );
      return;
    }
    late final Uint8List bytes;
    try {
      bytes = await file.readAsBytes();
    } catch (error) {
      if (mounted) _showMessage(context, _errorText(error));
      return;
    }
    setState(() => _sending = true);
    String? mediaId;
    var attached = false;
    try {
      final reservation =
          await widget.api.request('POST', '/driver-network/media', {
                'mediaType': details.$1,
                'contentType': details.$2,
                'sizeBytes': bytes.length,
              })
              as Map;
      mediaId = reservation['id'].toString();
      await widget.api.uploadBytes(
        reservation['uploadPath'].toString(),
        bytes,
        contentType: details.$2,
      );
      await widget.api.request('POST', widget.messagePath, {
        'kind': details.$1,
        'mediaId': mediaId,
      });
      attached = true;
      await _load();
    } catch (error) {
      if (mounted) _showMessage(context, _errorText(error));
    } finally {
      if (!attached && mediaId != null) {
        try {
          await widget.api.request('DELETE', '/driver-network/media/$mediaId');
        } catch (_) {
          // Preserve the original attachment error.
        }
      }
      if (mounted) setState(() => _sending = false);
    }
  }

  (String, String)? _mediaDetails(String name) {
    switch (name.split('.').last.toLowerCase()) {
      case 'aac':
        return ('AUDIO', 'audio/aac');
      case 'm4a':
        return ('AUDIO', 'audio/mp4');
      case 'mp3':
        return ('AUDIO', 'audio/mpeg');
      case 'ogg':
        return ('AUDIO', 'audio/ogg');
      case 'wav':
        return ('AUDIO', 'audio/wav');
      case 'webm':
        return ('VIDEO', 'video/webm');
      case 'mp4':
        return ('VIDEO', 'video/mp4');
      default:
        return null;
    }
  }

  Future<void> _sendLocation() async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      if (!await Geolocator.isLocationServiceEnabled()) {
        throw Exception(
          'Ative o serviço de localização para compartilhar o ponto.',
        );
      }
      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw Exception(
          'Permita o acesso à localização para compartilhar o ponto.',
        );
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
      if (mounted) _showMessage(context, _errorText(error));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _shareMedia(JsonMap message) async {
    final mediaId = message['mediaId']?.toString();
    if (mediaId == null || mediaId.isEmpty) return;
    try {
      final bytes = await widget.api.downloadBytes(
        '/driver-network/media/$mediaId',
      );
      final isAudio = message['kind'] == 'AUDIO';
      final contentType =
          message['mediaContentType']?.toString() ??
          (isAudio ? 'audio/mpeg' : 'video/mp4');
      final extension = switch (contentType) {
        'audio/aac' => 'aac',
        'audio/mp4' => 'm4a',
        'audio/ogg' => 'ogg',
        'audio/wav' => 'wav',
        'audio/webm' => 'webm',
        'video/webm' => 'webm',
        _ => isAudio ? 'mp3' : 'mp4',
      };
      final name = 'killpy-${isAudio ? 'audio' : 'video'}-$mediaId.$extension';
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, name: name, mimeType: contentType)],
        ),
      );
    } catch (error) {
      if (mounted) _showMessage(context, _errorText(error));
    }
  }

  Future<void> _openLocation(JsonMap message) async {
    final lat = message['locationLat'];
    final lng = message['locationLng'];
    if (lat is! num || lng is! num) return;
    final uri = Uri.https('www.google.com', '/maps/search/', {
      'api': '1',
      'query': '$lat,$lng',
    });
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        mounted) {
      _showMessage(context, 'Não foi possível abrir o mapa.');
    }
  }

  Widget _messageTile(JsonMap message) {
    final mine = message['mine'] == true;
    final kind = message['kind']?.toString() ?? 'TEXT';
    final body = message['body']?.toString() ?? '';
    final background = mine
        ? Theme.of(context).colorScheme.primaryContainer
        : Theme.of(context).colorScheme.surfaceContainerHighest;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: DriverSocialAppearance.embeddedMessageMaxWidth,
        ),
        child: Card(
          color: background,
          child: Padding(
            padding: DriverSocialAppearance.chatBubblePadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!mine && message['name'] != null)
                  Padding(
                    padding: const EdgeInsets.only(
                      bottom: DriverSocialAppearance.space4,
                    ),
                    child: Text(
                      message['name'].toString(),
                      style: Theme.of(context).textTheme.labelMedium,
                    ),
                  ),
                Text(body),
                if (kind == 'AUDIO' || kind == 'VIDEO')
                  TextButton.icon(
                    onPressed: () => _shareMedia(message),
                    icon: Icon(
                      kind == 'AUDIO'
                          ? Icons.audio_file_outlined
                          : Icons.video_file_outlined,
                    ),
                    label: Text('Compartilhar ${kind.toLowerCase()}'),
                  ),
                if (kind == 'LOCATION')
                  TextButton.icon(
                    onPressed: () => _openLocation(message),
                    icon: const Icon(Icons.map_outlined),
                    label: const Text('Abrir localização'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Row(
      children: [
        if (widget.avatarUrl != null || widget.avatarSeed != null) ...[
          DriverSocialAvatar(
            url: widget.avatarUrl,
            seed: widget.avatarSeed,
            radius: DriverSocialAppearance.embeddedAvatarRadius,
          ),
          const SizedBox(width: DriverSocialAppearance.space10),
        ],
        Expanded(
          child: Text(
            widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        IconButton(
          tooltip: 'Fechar',
          onPressed: () => Navigator.pop(context),
          icon: const Icon(
            Icons.close_rounded,
            size: DriverSocialAppearance.closeIconSize,
          ),
        ),
      ],
    ),
    content: SizedBox(
      width: DriverSocialAppearance.chatDialogWidth,
      height:
          MediaQuery.sizeOf(context).height *
          DriverSocialAppearance.chatDialogHeightFactor,
      child: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null && _messages.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        TextButton.icon(
                          onPressed: _load,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Tentar novamente'),
                        ),
                      ],
                    ),
                  )
                : _messages.isEmpty
                ? const Center(child: Text('Nenhuma mensagem ainda.'))
                : ListView.builder(
                    itemCount: _messages.length,
                    itemBuilder: (_, index) => _messageTile(_messages[index]),
                  ),
          ),
          Row(
            children: [
              IconButton(
                tooltip: 'Anexar áudio ou vídeo',
                onPressed: _sending ? null : _sendAttachment,
                icon: const Icon(Icons.attach_file_rounded),
              ),
              IconButton(
                tooltip: 'Compartilhar localização atual',
                onPressed: _sending ? null : _sendLocation,
                icon: const Icon(Icons.location_on_outlined),
              ),
              Expanded(
                child: TextField(
                  controller: _controller,
                  minLines: 1,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    hintText: 'Escreva uma mensagem',
                  ),
                  onSubmitted: (_) => _sendText(),
                ),
              ),
              IconButton(
                tooltip: 'Enviar mensagem',
                onPressed: _sending ? null : _sendText,
                icon: _sending
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(
                          strokeWidth:
                              DriverSocialAppearance.progressStrokeWidth,
                        ),
                      )
                    : const Icon(Icons.send_rounded),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

class _SocialImage extends StatefulWidget {
  const _SocialImage({required this.api, required this.mediaId});

  final ProviderApi api;
  final String mediaId;

  @override
  State<_SocialImage> createState() => _SocialImageState();
}

class _SocialImageState extends State<_SocialImage> {
  late Future<Uint8List> _bytes;

  @override
  void initState() {
    super.initState();
    _bytes = widget.api.downloadBytes(
      '/driver-network/media/${widget.mediaId}',
    );
  }

  @override
  void didUpdateWidget(covariant _SocialImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mediaId != widget.mediaId) {
      _bytes = widget.api.downloadBytes(
        '/driver-network/media/${widget.mediaId}',
      );
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Uint8List>(
    future: _bytes,
    builder: (context, snapshot) {
      if (snapshot.hasError) {
        return const Center(
          child: Icon(
            Icons.broken_image_outlined,
            size: DriverSocialAppearance.imagePlaceholderIconSize,
          ),
        );
      }
      if (!snapshot.hasData) {
        return const Center(child: CircularProgressIndicator());
      }
      return Image.memory(
        snapshot.data!,
        fit: BoxFit.cover,
        width: double.infinity,
        errorBuilder: (_, _, _) => const Center(
          child: Icon(
            Icons.broken_image_outlined,
            size: DriverSocialAppearance.imagePlaceholderIconSize,
          ),
        ),
      );
    },
  );
}

class DriverSocialAvatar extends StatelessWidget {
  const DriverSocialAvatar({
    super.key,
    required this.url,
    this.seed,
    this.radius = DriverSocialAppearance.defaultAvatarRadius,
    this.ring = false,
    this.isOnline = false,
  });

  final Object? url;
  final Object? seed;
  final double radius;
  final bool ring;
  final bool isOnline;

  @override
  Widget build(BuildContext context) {
    final generatedUri = driverSocialAvatarUri(seed);
    final image =
        avatarImageProvider(url?.toString()) ??
        (generatedUri == null ? null : NetworkImage(generatedUri.toString()));
    final fallback = ColoredBox(
      color: DriverSocialAppearance.primarySoft,
      child: Center(
        child: Icon(
          Icons.person_outline_rounded,
          color: DriverSocialAppearance.primary,
          size: radius * 0.9,
        ),
      ),
    );
    return Container(
      padding: EdgeInsets.all(
        ring
            ? DriverSocialAppearance.avatarRingInset
            : DriverSocialAppearance.avatarPlainInset,
      ),
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: ring
            ? const LinearGradient(
                colors: [
                  DriverSocialAppearance.primary,
                  DriverSocialAppearance.secondary,
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
        color: ring ? null : DriverSocialAppearance.border,
        boxShadow: const [DriverSocialAppearance.avatarShadow],
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          ClipOval(
            child: SizedBox.square(
              dimension: radius * 2,
              child: image == null
                  ? fallback
                  : Image(
                      image: image,
                      fit: BoxFit.cover,
                      frameBuilder: (context, child, frame, synchronousLoad) =>
                          frame != null || synchronousLoad ? child : fallback,
                      errorBuilder: (_, _, _) => fallback,
                    ),
            ),
          ),
          if (isOnline)
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                width: DriverSocialAppearance.avatarOnlineSize,
                height: DriverSocialAppearance.avatarOnlineSize,
                decoration: BoxDecoration(
                  color: DriverSocialAppearance.socialOnlineAccent,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: DriverSocialAppearance.surface,
                    width: DriverSocialAppearance.avatarOnlineBorderWidth,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
