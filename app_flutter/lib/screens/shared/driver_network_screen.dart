import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/provider_api.dart';
import '../../theme/app_appearance.dart';
import '../../utils/avatar_image.dart';
import 'driver_social_chat_page.dart';
import 'driver_social_screens.dart';

class DriverNetworkScreen extends StatefulWidget {
  const DriverNetworkScreen({super.key, required this.isProvider, this.api});

  final bool isProvider;
  final ProviderApi? api;

  @override
  State<DriverNetworkScreen> createState() => _DriverNetworkScreenState();
}

class _DriverNetworkScreenState extends State<DriverNetworkScreen> {
  late final ProviderApi _api;
  final _searchController = TextEditingController();
  bool _loading = true;
  bool _hasLoaded = false;
  bool _showOwnProfile = true;
  int _selectedSection = 0;
  int _connectionSection = 0;
  bool _searching = false;
  String? _error;
  List<Map<String, dynamic>> _results = [];
  Map<String, dynamic>? _favorite;
  List<Map<String, dynamic>> _connections = [];
  List<Map<String, dynamic>> _incoming = [];
  List<Map<String, dynamic>> _outgoing = [];
  List<Map<String, dynamic>> _conversations = [];
  int _completedRidesCount = 0;
  Map<String, dynamic>? _referral;
  Map<String, dynamic>? _profile;

  @override
  void initState() {
    super.initState();
    _api =
        widget.api ??
        ProviderApi(token: () => context.read<AuthProvider>().token);
    _load();
  }

  @override
  void dispose() {
    if (widget.api == null) _api.dispose();
    _searchController.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> _mapList(dynamic value) {
    if (value is! List) return [];
    return value
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (widget.isProvider) {
        final responses = await Future.wait([
          _api.request('GET', '/driver-network/connections'),
          _api.request('GET', '/driver-network/conversations'),
          _api.request('GET', '/driver-network/referral/dashboard'),
          _api.request('GET', '/driver-network/profile'),
          _api.request('GET', '/providers/earnings'),
        ]);
        if (!mounted) return;
        final data = Map<String, dynamic>.from(responses[0] as Map);
        final conversations = Map<String, dynamic>.from(responses[1] as Map);
        final referral = Map<String, dynamic>.from(responses[2] as Map);
        final profile = Map<String, dynamic>.from(responses[3] as Map);
        final earnings = Map<String, dynamic>.from(responses[4] as Map);
        setState(() {
          _connections = _mapList(data['connections']);
          _incoming = _mapList(data['incoming']);
          _outgoing = _mapList(data['outgoing']);
          _conversations = _mapList(conversations['conversations']);
          _completedRidesCount =
              (earnings['completedTrips'] as num?)?.toInt() ?? 0;
          _referral = referral;
          _profile = profile;
          _loading = false;
          _hasLoaded = true;
        });
      } else {
        final response = await _api.request('GET', '/driver-network/favorite');
        if (!mounted) return;
        final data = Map<String, dynamic>.from(response as Map);
        setState(() {
          _favorite = data['favorite'] is Map
              ? Map<String, dynamic>.from(data['favorite'] as Map)
              : null;
          _loading = false;
          _hasLoaded = true;
        });
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _loading = false;
        _hasLoaded = true;
      });
    }
  }

  Future<void> _searchDrivers() async {
    final query = _searchController.text.trim();
    if (query.length < 2) {
      setState(() => _results = []);
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final response = await _api.request(
        'GET',
        '/driver-network/drivers/search?q=${Uri.encodeQueryComponent(query)}',
      );
      if (!mounted) return;
      setState(() {
        _results = _mapList(response);
        _searching = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _searching = false;
      });
    }
  }

  Future<void> _setFavorite(String? providerId) async {
    try {
      await _api.request('PUT', '/driver-network/favorite', {
        'providerId': providerId,
      });
      if (!mounted) return;
      setState(() => _results = []);
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              providerId == null
                  ? 'Motorista favorito removido.'
                  : 'Motorista favorito atualizado.',
            ),
          ),
        );
      }
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _sendInvitation(String providerId) async {
    try {
      await _api.request('POST', '/driver-network/connections', {
        'providerId': providerId,
      });
      if (!mounted) return;
      setState(() => _results = []);
      await _load();
      _showMessage('Convite enviado.');
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _respond(String connectionId, bool accept) async {
    try {
      await _api.request(
        'POST',
        '/driver-network/connections/$connectionId/respond',
        {'accept': accept},
      );
      await _load();
      _showMessage(
        accept ? 'Motorista adicionado à rede.' : 'Convite recusado.',
      );
    } catch (error) {
      _showError(error);
    }
  }

  Future<bool> _removeConnection(String connectionId) async {
    try {
      await _api.request('DELETE', '/driver-network/connections/$connectionId');
      await _load();
      _showMessage('Conexão removida.');
      return true;
    } catch (error) {
      _showError(error);
      return false;
    }
  }

  Future<void> _openConversation(Map<String, dynamic> connection) async {
    final counterpart = connection['counterpart'] is Map
        ? Map<String, dynamic>.from(connection['counterpart'] as Map)
        : <String, dynamic>{};
    try {
      final result = await _api.request(
        'POST',
        '/driver-network/conversations',
        {'providerId': counterpart['id']},
      );
      if (!mounted) return;
      await Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => Theme(
            data: DriverSocialAppearance.apply(Theme.of(context)),
            child: DriverSocialChatPage(
              api: _api,
              messagePath:
                  '/driver-network/conversations/${(result as Map)['id']}/messages',
              title: counterpart['name']?.toString() ?? 'Motorista',
              avatarUrl: counterpart['avatarUrl'],
              avatarSeed: counterpart['id'],
              counterpartId: counterpart['id']?.toString(),
            ),
          ),
        ),
      );
      await _load();
    } catch (error) {
      _showError(error);
    }
  }

  Future<void> _openGroupConversation(Map<String, dynamic> group) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => Theme(
          data: DriverSocialAppearance.apply(Theme.of(context)),
          child: DriverSocialChatPage(
            api: _api,
            messagePath: '/driver-network/groups/${group['id']}/messages',
            title: group['name']?.toString() ?? 'Grupo',
            isGroup: true,
          ),
        ),
      ),
    );
  }

  Future<void> _showConnectionProfile(Map<String, dynamic> connection) async {
    final counterpart = connection['counterpart'] is Map
        ? Map<String, dynamic>.from(connection['counterpart'] as Map)
        : <String, dynamic>{};
    final connectedAt = DateTime.tryParse(
      connection['createdAt']?.toString() ?? '',
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Theme(
          data: DriverSocialAppearance.apply(Theme.of(context)),
          child: DriverSocialProfilePage(
            profile: counterpart,
            connectedAt: connectedAt,
            onDisconnect: () => _removeConnection(connection['id'].toString()),
          ),
        ),
      ),
    );
  }

  Future<void> _confirmRemoveConnection(String connectionId) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => Theme(
        data: DriverSocialAppearance.apply(Theme.of(context)),
        child: AlertDialog(
          title: const Text('Desconectar motorista?'),
          content: const Text(
            'A conversa direta será encerrada e vocês precisarão se conectar novamente para trocar mensagens.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Manter conexão'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Desconectar'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) await _removeConnection(connectionId);
  }

  Future<void> _copyReferralLink() async {
    final link = _referral?['link']?.toString();
    if (link == null || link.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: link));
    _showMessage('Link de indicação copiado.');
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  void _showError(Object error) {
    _showMessage(error.toString().replaceFirst('Exception: ', ''));
  }

  void _openSection(int section) {
    setState(() {
      _showOwnProfile = false;
      _selectedSection = section;
    });
  }

  void _openOwnProfile() {
    setState(() => _showOwnProfile = true);
  }

  void _openRideHistory() {
    context.push('/provider/activity').then((_) {
      if (mounted) _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.isProvider
        ? 'Rede de motoristas'
        : 'Motorista favorito';
    if (widget.isProvider) {
      const sectionTitles = ['Feed', 'Conexões', 'Grupos', 'Mensagens'];
      return Theme(
        data: DriverSocialAppearance.apply(Theme.of(context)),
        child: Scaffold(
          appBar: AppBar(
            title: Text(
              _showOwnProfile
                  ? 'Perfil na rede'
                  : sectionTitles[_selectedSection],
            ),
            actions: [
              if (!_showOwnProfile)
                IconButton(
                  tooltip: 'Meu perfil',
                  onPressed: _openOwnProfile,
                  icon: const Icon(Icons.person_outline_rounded),
                ),
              IconButton(
                tooltip: 'Atualizar',
                onPressed: _loading ? null : _load,
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: _loading && !_hasLoaded
              ? const Center(child: CircularProgressIndicator())
              : Column(
                  children: [
                    if (_error != null &&
                        (!_showOwnProfile || _profile != null))
                      MaterialBanner(
                        content: Text(_error!),
                        actions: [
                          TextButton(
                            onPressed: _load,
                            child: const Text('Tentar novamente'),
                          ),
                        ],
                      ),
                    Expanded(
                      child: _showOwnProfile
                          ? _profile == null
                                ? Center(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          _error ??
                                              'Não foi possível carregar seu perfil.',
                                          textAlign: TextAlign.center,
                                        ),
                                        const SizedBox(
                                          height: DriverSocialAppearance.space8,
                                        ),
                                        TextButton.icon(
                                          onPressed: _load,
                                          icon: const Icon(
                                            Icons.refresh_rounded,
                                          ),
                                          label: const Text('Tentar novamente'),
                                        ),
                                      ],
                                    ),
                                  )
                                : DriverSocialProfileContent(
                                    profile: _profile!,
                                    connectionsCount: _connections.length,
                                    conversationsCount: _conversations.length,
                                    completedRidesCount: _completedRidesCount,
                                    onOpenConnections: () => _openSection(1),
                                    onOpenMessages: () => _openSection(3),
                                    onOpenRideHistory: _openRideHistory,
                                  )
                          : IndexedStack(
                              index: _selectedSection,
                              children: [
                                DriverSocialFeedTab(
                                  api: _api,
                                  profile: _profile,
                                  connections: _connections,
                                  onViewConnections: () => _openSection(1),
                                  onOpenProfile: (profile) {
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => Theme(
                                          data: DriverSocialAppearance.apply(
                                            Theme.of(context),
                                          ),
                                          child: DriverSocialProfilePage(
                                            profile: profile,
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                RefreshIndicator(
                                  onRefresh: _load,
                                  child: ListView(
                                    padding: EdgeInsets.fromLTRB(
                                      AppAppearance.pageGutter(context),
                                      DriverSocialAppearance.panelPadding.top,
                                      AppAppearance.pageGutter(context),
                                      DriverSocialAppearance
                                          .panelPadding
                                          .bottom,
                                    ),
                                    children: _networkContent(),
                                  ),
                                ),
                                DriverSocialGroupsTab(
                                  api: _api,
                                  connections: _connections,
                                  onOpenGroup: _openGroupConversation,
                                ),
                                DriverSocialInboxTab(
                                  api: _api,
                                  conversations: _conversations,
                                  onRefresh: _load,
                                  onOpenDirect: _openConversation,
                                  onOpenGroup: _openGroupConversation,
                                ),
                              ],
                            ),
                    ),
                  ],
                ),
          bottomNavigationBar: SafeArea(
            top: false,
            minimum: DriverSocialAppearance.bottomNavigationInset,
            child: Container(
              height: DriverSocialAppearance.navigationBarHeight,
              decoration: BoxDecoration(
                color: DriverSocialAppearance.surface,
                borderRadius: BorderRadius.circular(
                  DriverSocialAppearance.bottomNavigationRadius,
                ),
                border: Border.all(color: DriverSocialAppearance.border),
                boxShadow: const [DriverSocialAppearance.cardShadow],
              ),
              child: Row(
                children: [
                  _SocialNavigationItem(
                    label: 'Feed',
                    icon: Icons.home_outlined,
                    selectedIcon: Icons.home_rounded,
                    selected: !_showOwnProfile && _selectedSection == 0,
                    onTap: () => _openSection(0),
                  ),
                  _SocialNavigationItem(
                    label: 'Conexões',
                    icon: Icons.people_outline_rounded,
                    selectedIcon: Icons.people_rounded,
                    selected: !_showOwnProfile && _selectedSection == 1,
                    onTap: () => _openSection(1),
                  ),
                  _SocialNavigationItem(
                    label: 'Grupos',
                    icon: Icons.groups_outlined,
                    selectedIcon: Icons.groups_rounded,
                    selected: !_showOwnProfile && _selectedSection == 2,
                    onTap: () => _openSection(2),
                  ),
                  _SocialNavigationItem(
                    label: 'Mensagens',
                    icon: Icons.chat_bubble_outline_rounded,
                    selectedIcon: Icons.chat_bubble_rounded,
                    selected: !_showOwnProfile && _selectedSection == 3,
                    onTap: () => _openSection(3),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(title),
        actions: [
          IconButton(
            tooltip: 'Atualizar',
            onPressed: _loading ? null : _load,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  AppAppearance.pageGutter(context),
                  DriverSocialAppearance.panelPadding.top,
                  AppAppearance.pageGutter(context),
                  DriverSocialAppearance.panelPadding.bottom,
                ),
                children: [
                  if (_error != null) ...[
                    _MessageCard(message: _error!, isError: true),
                    const SizedBox(height: DriverSocialAppearance.space12),
                  ],
                  if (!widget.isProvider) ..._favoriteContent(),
                ],
              ),
            ),
    );
  }

  List<Widget> _favoriteContent() => [
    const Text(
      'Escolha um motorista aprovado para receber suas solicitações primeiro.',
      style: TextStyle(fontSize: DriverSocialAppearance.bodyFontSize),
    ),
    const SizedBox(height: DriverSocialAppearance.space14),
    if (_favorite != null) ...[
      _DriverCard(
        driver: _favorite!,
        trailing: TextButton(
          onPressed: () => _setFavorite(null),
          child: const Text('Remover'),
        ),
      ),
      const SizedBox(height: DriverSocialAppearance.space12),
    ],
    _searchField(),
    const SizedBox(height: DriverSocialAppearance.space8),
    if (_searching) const LinearProgressIndicator(),
    ..._results.map(
      (driver) => _DriverCard(
        driver: driver,
        trailing: FilledButton(
          onPressed: () => _setFavorite(driver['id']?.toString()),
          style: AppAppearance.filledButtonStyle(
            minimumSize: const Size(
              AppAppearance.layoutSize0,
              AppAppearance.buttonHeight,
            ),
            padding: const EdgeInsets.symmetric(
              horizontal: DriverSocialAppearance.space12,
            ),
          ),
          child: Text(
            _favorite?['id'] == driver['id'] ? 'Selecionado' : 'Favoritar',
          ),
        ),
      ),
    ),
  ];

  List<Widget> _networkContent() => [
    if (_profile != null) ...[
      _CommunityProfileCard(
        profile: _profile!,
        onView: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => DriverSocialProfilePage(profile: _profile!),
          ),
        ),
        onEdit: () => context.push('/provider/profile'),
      ),
    ],
    const SizedBox(height: DriverSocialAppearance.space12),
    SegmentedButton<int>(
      showSelectedIcon: false,
      segments: [
        ButtonSegment(value: 0, label: const Text('Rede')),
        ButtonSegment(value: 1, label: const Text('Convites')),
        const ButtonSegment(value: 2, label: Text('Buscar')),
      ],
      selected: {_connectionSection},
      onSelectionChanged: (selection) {
        setState(() => _connectionSection = selection.first);
      },
    ),
    const SizedBox(height: DriverSocialAppearance.space12),
    if (_connectionSection == 0) ...[
      const _SectionHeading('Motoristas conectados'),
      if (_connections.isEmpty)
        const _MessageCard(message: 'Você ainda não tem conexões ativas.')
      else
        ..._connections.map(
          (connection) => _ConnectionCard(
            connection: connection,
            onTap: () => _showConnectionProfile(connection),
            actions: [
              TextButton.icon(
                onPressed: () => _openConversation(connection),
                icon: const Icon(Icons.chat_bubble_outline_rounded),
                label: const Text('Mensagem'),
              ),
              TextButton.icon(
                onPressed: () =>
                    _confirmRemoveConnection(connection['id'].toString()),
                icon: const Icon(Icons.person_remove_outlined),
                label: const Text('Desconectar'),
                style: AppAppearance.textButtonStyle(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
              ),
            ],
          ),
        ),
    ] else if (_connectionSection == 1) ...[
      const _SectionHeading('Convites recebidos'),
      if (_incoming.isEmpty)
        const _MessageCard(message: 'Não há convites recebidos.')
      else
        ..._incoming.map(
          (connection) => _ConnectionCard(
            connection: connection,
            actions: [
              TextButton(
                onPressed: () => _respond(connection['id'].toString(), false),
                style: AppAppearance.textButtonStyle(
                  foregroundColor: Theme.of(context).colorScheme.error,
                ),
                child: const Text('Recusar'),
              ),
              FilledButton(
                onPressed: () => _respond(connection['id'].toString(), true),
                style: AppAppearance.filledButtonStyle(
                  minimumSize: const Size(
                    AppAppearance.layoutSize0,
                    AppAppearance.buttonHeight,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing12,
                  ),
                ),
                child: const Text('Aceitar'),
              ),
            ],
          ),
        ),
      const _SectionHeading('Convites enviados'),
      if (_outgoing.isEmpty)
        const _MessageCard(message: 'Não há convites enviados.')
      else
        ..._outgoing.map((item) => _ConnectionCard(connection: item)),
    ] else ...[
      const _SectionHeading('Encontrar motoristas'),
      const Text(
        'Conecte-se com motoristas aprovados para conversar e participar de grupos.',
      ),
      const SizedBox(height: DriverSocialAppearance.space12),
      _searchField(),
      const SizedBox(height: DriverSocialAppearance.space8),
      if (_searching) const LinearProgressIndicator(),
      ..._results.map(
        (driver) => _DriverCard(
          driver: driver,
          socialList: true,
          trailing: FilledButton.icon(
            onPressed: () => _sendInvitation(driver['id'].toString()),
            icon: const Icon(Icons.person_add_alt_1_rounded),
            label: const Text('Convidar'),
            style: AppAppearance.filledButtonStyle(
              minimumSize: const Size(
                AppAppearance.layoutSize0,
                AppAppearance.buttonHeight,
              ),
              padding: const EdgeInsets.symmetric(
                horizontal: DriverSocialAppearance.space12,
              ),
            ),
          ),
        ),
      ),
      if (_results.isEmpty && !_searching)
        const Padding(
          padding: EdgeInsets.symmetric(
            vertical: DriverSocialAppearance.space12,
          ),
          child: Text('Pesquise pelo nome para encontrar um motorista.'),
        ),
      if (_referral != null) ...[
        const _SectionHeading('Indique o Killpy'),
        _ReferralCard(referral: _referral!, onCopy: _copyReferralLink),
      ],
    ],
  ];

  Widget _searchField() => TextField(
    controller: _searchController,
    textInputAction: TextInputAction.search,
    onSubmitted: (_) => _searchDrivers(),
    decoration: InputDecoration(
      labelText: 'Buscar motorista pelo nome',
      prefixIcon: const Icon(Icons.search_rounded),
      suffixIcon: IconButton(
        tooltip: 'Buscar',
        onPressed: _searching ? null : _searchDrivers,
        icon: const Icon(Icons.arrow_forward_rounded),
      ),
      border: const OutlineInputBorder(),
    ),
  );
}

class _DriverCard extends StatelessWidget {
  const _DriverCard({
    required this.driver,
    this.trailing,
    this.onTap,
    this.socialList = false,
  });

  final Map<String, dynamic> driver;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool socialList;

  @override
  Widget build(BuildContext context) {
    final name = driver['name']?.toString() ?? 'Motorista';
    final model = [
      driver['vehicleType'],
      driver['vehicleModel'],
    ].whereType<String>().where((value) => value.trim().isNotEmpty).join(' • ');
    final rating = driver['ratingAvg'];
    final tile = ListTile(
      contentPadding: socialList
          ? const EdgeInsets.symmetric(
              horizontal: DriverSocialAppearance.space8,
              vertical: DriverSocialAppearance.space4,
            )
          : null,
      leading: socialList
          ? DriverSocialAvatar(url: driver['avatarUrl'], seed: driver['id'])
          : CircleAvatar(
              backgroundImage: avatarImageProvider(
                driver['avatarUrl']?.toString(),
              ),
              child: driver['avatarUrl'] == null
                  ? const Icon(Icons.person_outline_rounded)
                  : null,
            ),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      onTap: onTap,
      subtitle: Text(
        [
          if (model.isNotEmpty) model,
          if (rating is num) '★ ${rating.toStringAsFixed(1)}',
          if ((driver['bio']?.toString().trim() ?? '').isNotEmpty)
            driver['bio'].toString().trim(),
        ].join(' • '),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: trailing,
    );
    if (!socialList) return Card(child: tile);
    return Column(
      children: [
        tile,
        const Divider(
          height: DriverSocialAppearance.socialDividerHeight,
          indent: DriverSocialAppearance.socialDividerIndent,
        ),
      ],
    );
  }
}

class _ReferralCard extends StatelessWidget {
  const _ReferralCard({required this.referral, required this.onCopy});

  final Map<String, dynamic> referral;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: DriverSocialAppearance.panelPadding,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Meu link de indicação',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                fontWeight: DriverSocialAppearance.strongWeight,
              ),
            ),
            const SizedBox(height: DriverSocialAppearance.space6),
            const Text(
              'Divulgue o app pelo seu link. Não há comissão ou ganhos: apenas acompanhamento dos resultados.',
            ),
            const SizedBox(height: DriverSocialAppearance.space12),
            SelectableText(referral['link']?.toString() ?? '', maxLines: 2),
            const SizedBox(height: DriverSocialAppearance.space10),
            Row(
              children: [
                FilledButton.icon(
                  onPressed: onCopy,
                  icon: const Icon(Icons.copy_rounded),
                  label: const Text('Copiar link'),
                  style: AppAppearance.filledButtonStyle(
                    minimumSize: const Size(
                      AppAppearance.layoutSize0,
                      AppAppearance.buttonHeight,
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: DriverSocialAppearance.space12,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  '${referral['signups'] ?? 0} cadastros',
                  style: const TextStyle(
                    fontWeight: DriverSocialAppearance.strongWeight,
                  ),
                ),
              ],
            ),
            const SizedBox(height: DriverSocialAppearance.space8),
            Text(
              '${referral['clicks'] ?? 0} cliques • ${referral['activeUsers'] ?? 0} usuários ativos',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

class _CommunityProfileCard extends StatelessWidget {
  const _CommunityProfileCard({
    required this.profile,
    required this.onView,
    required this.onEdit,
  });

  final Map<String, dynamic> profile;
  final VoidCallback onView;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final avatar = avatarImageProvider(profile['avatarUrl']?.toString());
    final bio = profile['bio']?.toString().trim() ?? '';
    final vehicle = [
      profile['vehicleType'],
      profile['vehicleModel'],
    ].whereType<String>().where((value) => value.trim().isNotEmpty).join(' • ');
    return Card(
      child: ListTile(
        onTap: onView,
        leading: CircleAvatar(
          backgroundImage: avatar,
          child: avatar == null
              ? const Icon(Icons.person_outline_rounded)
              : null,
        ),
        title: Text(profile['name']?.toString() ?? 'Meu perfil'),
        subtitle: Text(
          [if (vehicle.isNotEmpty) vehicle, if (bio.isNotEmpty) bio].join('\n'),
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: IconButton(
          tooltip: 'Editar perfil',
          onPressed: onEdit,
          icon: const Icon(Icons.edit_outlined),
        ),
      ),
    );
  }
}

class _ConnectionCard extends StatelessWidget {
  const _ConnectionCard({
    required this.connection,
    this.actions = const [],
    this.onTap,
  });

  final Map<String, dynamic> connection;
  final List<Widget> actions;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final counterpart = connection['counterpart'] is Map
        ? Map<String, dynamic>.from(connection['counterpart'] as Map)
        : <String, dynamic>{};
    return Column(
      children: [
        _DriverCard(driver: counterpart, onTap: onTap, socialList: true),
        if (actions.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(
              left: DriverSocialAppearance.space64,
              bottom: DriverSocialAppearance.space8,
            ),
            child: Align(
              alignment: Alignment.centerRight,
              child: Wrap(spacing: 4, children: actions),
            ),
          ),
      ],
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(
      top: DriverSocialAppearance.space20,
      bottom: DriverSocialAppearance.space8,
    ),
    child: Text(
      title,
      style: Theme.of(context).textTheme.titleMedium?.copyWith(
        fontWeight: DriverSocialAppearance.strongWeight,
      ),
    ),
  );
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({required this.message, this.isError = false});
  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: DriverSocialAppearance.panelPadding,
      child: Text(
        message,
        style: TextStyle(
          color: isError ? Theme.of(context).colorScheme.error : null,
        ),
      ),
    ),
  );
}

class _SocialNavigationItem extends StatelessWidget {
  const _SocialNavigationItem({
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Semantics(
      button: true,
      selected: selected,
      label: label,
      child: InkWell(
        borderRadius: BorderRadius.circular(
          DriverSocialAppearance.defaultInputRadius,
        ),
        onTap: onTap,
        child: SizedBox(
          height: DriverSocialAppearance.navigationBarHeight,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                selected ? selectedIcon : icon,
                size: DriverSocialAppearance.quickLinkIconSize,
                color: selected
                    ? DriverSocialAppearance.primary
                    : DriverSocialAppearance.muted,
              ),
              const SizedBox(height: DriverSocialAppearance.space2),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: selected
                      ? DriverSocialAppearance.primary
                      : DriverSocialAppearance.muted,
                  fontWeight: selected
                      ? DriverSocialAppearance.strongWeight
                      : DriverSocialAppearance.mediumWeight,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
