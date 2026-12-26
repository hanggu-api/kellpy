import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../theme/app_appearance.dart';
import '../../services/driver_social_api.dart';
import '../../utils/avatar_image.dart';

Future<void> _openDriverNetworkChat(
  BuildContext context, {
  required String conversationId,
  required String title,
  String? counterpartProviderId,
  String? counterpartAvatarUrl,
  bool isGroup = false,
}) async {
  final path = isGroup ? 'group-chat' : 'chat';
  final extra = <String, Object?>{
    'returnToNetworkOnBack': false,
    'title': title,
  };
  if (counterpartProviderId != null) {
    extra['counterpartProviderId'] = counterpartProviderId;
  }
  if (counterpartAvatarUrl != null) {
    extra['counterpartAvatarUrl'] = counterpartAvatarUrl;
  }
  await context.push<void>(
    '/provider/network/$path/${Uri.encodeComponent(conversationId)}',
    extra: extra,
  );
}

class DriverSocialNetworkTab extends StatefulWidget {
  const DriverSocialNetworkTab({super.key, required this.api});
  final DriverSocialApi api;

  @override
  State<DriverSocialNetworkTab> createState() => _DriverSocialNetworkTabState();
}

class _DriverSocialNetworkTabState extends State<DriverSocialNetworkTab> {
  final TextEditingController _query = TextEditingController();
  DriverSocialJson _connections = const {};
  List<DriverSocialJson> _results = const [];
  Timer? _searchDebounce;
  int _searchRevision = 0;
  bool _loading = true;
  bool _searching = false;
  String? _error;
  String? _searchError;

  @override
  void initState() {
    super.initState();
    unawaited(_loadConnections());
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  Future<void> _loadConnections() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final connections = await widget.api.connections();
      if (!mounted) return;
      setState(() {
        _connections = connections;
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

  void _onQueryChanged(String query) {
    _searchDebounce?.cancel();
    final value = query.trim();
    final revision = ++_searchRevision;
    setState(() {
      _results = const [];
      _searchError = null;
      _searching = value.length >= 2;
    });
    if (value.length < 2) return;

    _searchDebounce = Timer(const Duration(milliseconds: 300), () {
      unawaited(_search(query: value, revision: revision));
    });
  }

  Future<void> _search({String? query, int? revision}) async {
    _searchDebounce?.cancel();
    final value = (query ?? _query.text).trim();
    if (value.length < 2) {
      ++_searchRevision;
      setState(() {
        _results = const [];
        _searching = false;
        _searchError = 'Digite pelo menos 2 letras para pesquisar.';
      });
      return;
    }
    final requestRevision = revision ?? ++_searchRevision;
    if (requestRevision != _searchRevision || value != _query.text.trim()) {
      return;
    }
    setState(() {
      _searching = true;
      _searchError = null;
    });
    try {
      final results = await widget.api.searchDrivers(value);
      if (!mounted || requestRevision != _searchRevision) return;
      setState(() => _results = results);
    } catch (error) {
      if (mounted && requestRevision == _searchRevision) {
        setState(() => _searchError = _message(error));
      }
    } finally {
      if (mounted && requestRevision == _searchRevision) {
        setState(() => _searching = false);
      }
    }
  }

  Future<void> _invite(String providerId) async {
    try {
      await widget.api.inviteDriver(providerId);
      await _loadConnections();
      await _search();
    } catch (error) {
      if (mounted) _showMessage(_message(error));
    }
  }

  Future<void> _respond(String connectionId, bool accept) async {
    try {
      await widget.api.respondConnection(connectionId, accept: accept);
      await _loadConnections();
    } catch (error) {
      if (mounted) _showMessage(_message(error));
    }
  }

  Future<void> _openChat(DriverSocialJson driver) async {
    try {
      final conversationId = await widget.api.createConversation(
        driver['id'].toString(),
      );
      if (!mounted) return;
      await _openDriverNetworkChat(
        context,
        conversationId: conversationId,
        title: driver['name']?.toString() ?? 'Conversa',
        counterpartProviderId: driver['id']?.toString(),
        counterpartAvatarUrl: driver['avatarUrl']?.toString(),
      );
    } catch (error) {
      if (mounted) _showMessage(_message(error));
    }
  }

  Future<void> _disconnectDriver(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Desconectar motorista?'),
        content: const Text(
          'A conversa direta com esse motorista também será encerrada.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Desconectar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.api.removeConnection(id);
      await _loadConnections();
    } catch (error) {
      if (mounted) _showMessage(_message(error));
    }
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  List<DriverSocialJson> _list(String key) {
    final value = _connections[key];
    if (value is! List) return const [];
    return value.whereType<Map>().map(_record).toList(growable: false);
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _loadConnections,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          key: const ValueKey('driver-social-network-search-field'),
          controller: _query,
          textInputAction: TextInputAction.search,
          onChanged: _onQueryChanged,
          onSubmitted: (_) => _search(),
          decoration: InputDecoration(
            labelText: 'Encontrar motoristas',
            hintText: 'Nome do motorista',
            prefixIcon: const Icon(Icons.search),
            suffixIcon: IconButton(
              tooltip: 'Pesquisar',
              onPressed: _searching ? null : _search,
              icon: _searching
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.arrow_forward),
            ),
            border: const OutlineInputBorder(),
          ),
        ),
        if (_error != null)
          _ErrorCard(message: _error!, onRetry: _loadConnections),
        if (_searchError != null)
          _ErrorCard(
            message: _searchError!,
            onRetry: () => unawaited(_search()),
          ),
        if (_query.text.trim().length == 1)
          const Padding(
            padding: EdgeInsets.only(top: 8),
            child: Text('Digite pelo menos 2 letras para ver sugestões.'),
          ),
        if (_results.isNotEmpty) ...[
          const SizedBox(height: 20),
          _sectionHeading(
            context,
            'Resultados',
            Icon(
              Icons.search_rounded,
              color: Theme.of(context).colorScheme.primary,
              size: 20,
            ),
          ),
          ..._results.map(_searchResult),
        ] else if (_query.text.trim().length >= 2 &&
            !_searching &&
            _searchError == null)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('Nenhum motorista encontrado.'),
          ),
        if (_loading && _connections.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else ...[
          const SizedBox(height: 20),
          if (_list('incoming').isNotEmpty) ...[
            _sectionHeading(
              context,
              'Convites recebidos',
              Icon(
                Icons.mail_outline_rounded,
                color: Theme.of(context).colorScheme.primary,
                size: 20,
              ),
            ),
            ..._list('incoming').map(_incomingInvite),
            const SizedBox(height: 12),
          ],
          _sectionHeading(
            context,
            'Minha rede',
            Icon(
              Icons.groups_rounded,
              color: Theme.of(context).colorScheme.primary,
              size: 21,
            ),
          ),
          if (_list('connections').isEmpty)
            _emptyNotice(
              context,
              icon: Icon(
                Icons.person_add_alt_1_rounded,
                color: Theme.of(context).colorScheme.primary,
                size: 23,
              ),
              title: 'Sua rede começa aqui',
              message: 'Encontre motoristas e conecte-se para conversar.',
            )
          else
            ..._list('connections').map(_activeConnection),
          if (_list('outgoing').isNotEmpty) ...[
            const SizedBox(height: 12),
            _sectionHeading(
              context,
              'Convites enviados',
              Icon(
                Icons.send_rounded,
                color: Theme.of(context).colorScheme.primary,
                size: 20,
              ),
            ),
            ..._list('outgoing').map(
              (entry) => ListTile(
                leading: _avatar(_record(entry['counterpart'])['avatarUrl']),
                title: Text(
                  _record(entry['counterpart'])['name']?.toString() ??
                      'Motorista',
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _driverSummary(_record(entry['counterpart'])),
                    const Text('Aguardando resposta'),
                  ],
                ),
                trailing: const Icon(Icons.schedule),
              ),
            ),
          ],
        ],
      ],
    ),
  );

  Widget _searchResult(DriverSocialJson driver) {
    final id = driver['id']?.toString();
    final active = _list(
      'connections',
    ).any((entry) => _record(entry['counterpart'])['id']?.toString() == id);
    final outgoing = _list(
      'outgoing',
    ).any((entry) => _record(entry['counterpart'])['id']?.toString() == id);
    return ListTile(
      leading: _avatar(driver['avatarUrl']),
      title: Text(driver['name']?.toString() ?? 'Motorista'),
      subtitle: _driverSummary(driver),
      trailing: active
          ? const Chip(label: Text('Conectado'))
          : outgoing
          ? const Chip(label: Text('Pendente'))
          : IconButton(
              tooltip: 'Conectar com motorista',
              onPressed: id == null ? null : () => _invite(id),
              icon: const Icon(Icons.person_add_alt_1),
            ),
    );
  }

  Widget _incomingInvite(DriverSocialJson invitation) {
    final driver = _record(invitation['counterpart']);
    return Card(
      child: ListTile(
        leading: _avatar(driver['avatarUrl']),
        title: Text(driver['name']?.toString() ?? 'Motorista'),
        subtitle: _driverSummary(driver),
        trailing: Wrap(
          spacing: 4,
          children: [
            IconButton(
              tooltip: 'Aceitar convite',
              onPressed: () => _respond(invitation['id'].toString(), true),
              icon: const Icon(Icons.check_circle_outline),
            ),
            IconButton(
              tooltip: 'Recusar convite',
              onPressed: () => _respond(invitation['id'].toString(), false),
              icon: const Icon(Icons.cancel_outlined),
            ),
          ],
        ),
      ),
    );
  }

  Widget _activeConnection(DriverSocialJson connection) {
    final driver = _record(connection['counterpart']);
    return Card(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: _avatar(driver['avatarUrl']),
            title: Text(driver['name']?.toString() ?? 'Motorista'),
            subtitle: _driverSummary(driver),
            trailing: IconButton.filled(
              tooltip: 'Enviar mensagem',
              onPressed: () => _openChat(driver),
              icon: const Icon(Icons.chat_bubble_outline),
              style: AppAppearance.providerSocialNetworkPrimaryIconButtonStyle(
                context,
              ),
              constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
            ),
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Padding(
              padding: const EdgeInsets.only(right: 8, bottom: 4),
              child: TextButton.icon(
                onPressed: () => _disconnectDriver(connection['id'].toString()),
                style: AppAppearance.providerSocialNetworkErrorTextButtonStyle(
                  context,
                ),
                icon: const Icon(Icons.person_remove_alt_1_outlined),
                label: const Text('Desconectar motorista'),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Widget _sectionHeading(BuildContext context, String title, Widget icon) =>
    Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primaryContainer,
              borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
            ),
            child: icon,
          ),
          const SizedBox(width: 10),
          Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: AppAppearance.fontWeightBold,
            ),
          ),
        ],
      ),
    );

Widget _emptyNotice(
  BuildContext context, {
  required Widget icon,
  required String title,
  required String message,
}) => Card(
  child: Padding(
    padding: const EdgeInsets.all(14),
    child: Row(
      children: [
        Container(
          width: 46,
          height: 46,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(
              AppAppearance.driverSocialNetworkStatusIconRadius,
            ),
          ),
          child: icon,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                message,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  ),
);

class DriverSocialConversationsTab extends StatefulWidget {
  const DriverSocialConversationsTab({super.key, required this.api});
  final DriverSocialApi api;

  @override
  State<DriverSocialConversationsTab> createState() =>
      _DriverSocialConversationsTabState();
}

class _DriverSocialConversationsTabState
    extends State<DriverSocialConversationsTab> {
  List<DriverSocialJson> _conversations = const [];
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final conversations = await widget.api.conversations();
      if (mounted) {
        setState(() {
          _conversations = conversations;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = _message(error);
          _loading = false;
        });
      }
    }
  }

  Future<void> _open(DriverSocialJson conversation) async {
    final counterpart = _record(conversation['counterpart']);
    await _openDriverNetworkChat(
      context,
      conversationId: conversation['id'].toString(),
      title: counterpart['name']?.toString() ?? 'Conversa',
      counterpartProviderId: counterpart['id']?.toString(),
      counterpartAvatarUrl: counterpart['avatarUrl']?.toString(),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) => RefreshIndicator(
    onRefresh: _load,
    child: _loading && _conversations.isEmpty
        ? ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              SizedBox(height: 120),
              Center(child: CircularProgressIndicator()),
            ],
          )
        : _error != null && _conversations.isEmpty
        ? ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [_ErrorCard(message: _error!, onRetry: _load)],
          )
        : _conversations.isEmpty
        ? ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            children: [
              const SizedBox(height: 70),
              _socialEmptyState(
                context,
                icon: Icon(
                  Icons.forum_rounded,
                  color: Theme.of(context).colorScheme.primary,
                  size: 36,
                ),
                title: 'Converse com sua rede',
                message:
                    'Suas conversas com outros motoristas aparecerão aqui.',
              ),
            ],
          )
        : ListView.builder(
            physics: const AlwaysScrollableScrollPhysics(),
            itemCount: _conversations.length,
            itemBuilder: (context, index) {
              final conversation = _conversations[index];
              final counterpart = _record(conversation['counterpart']);
              final lastMessage = _record(conversation['lastMessage']);
              return ListTile(
                leading: _avatar(counterpart['avatarUrl']),
                title: Text(counterpart['name']?.toString() ?? 'Motorista'),
                subtitle: Text(
                  lastMessage['body']?.toString() ?? 'Conversa iniciada',
                ),
                trailing: _number(conversation['unreadCount']) > 0
                    ? CircleAvatar(
                        radius: 12,
                        child: Text('${_number(conversation['unreadCount'])}'),
                      )
                    : const Icon(Icons.chevron_right),
                onTap: () => _open(conversation),
              );
            },
          ),
  );
}

class DriverSocialGroupsTab extends StatefulWidget {
  const DriverSocialGroupsTab({super.key, required this.api});
  final DriverSocialApi api;

  @override
  State<DriverSocialGroupsTab> createState() => _DriverSocialGroupsTabState();
}

class _DriverSocialGroupsTabState extends State<DriverSocialGroupsTab> {
  List<DriverSocialJson> _groups = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final groups = await widget.api.groups();
      if (mounted) {
        setState(() {
          _groups = groups;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = _message(error);
          _loading = false;
        });
      }
    }
  }

  Future<void> _createGroup() async {
    final result = await context.push<Map<String, dynamic>?>(
      '/provider/network/create-group',
    );
    if (result == null) return;
    try {
      await widget.api.createGroup(
        name: result['name'] as String,
        description: result['description'] as String,
        isPrivate: result['isPrivate'] as bool,
      );
      await _load();
    } catch (error) {
      if (mounted) _showMessage(_message(error));
    }
  }

  Future<void> _join(DriverSocialJson group) async {
    try {
      await widget.api.joinGroup(group['id'].toString());
      await _load();
    } catch (error) {
      if (mounted) _showMessage(_message(error));
    }
  }

  Future<void> _respondInvite(
    DriverSocialJson group, {
    required bool accept,
  }) async {
    try {
      await widget.api.respondGroupInvite(
        group['id'].toString(),
        group['inviteId'].toString(),
        accept: accept,
      );
      await _load();
    } catch (error) {
      if (mounted) _showMessage(_message(error));
    }
  }

  Future<void> _inviteDriver(DriverSocialJson group) async {
    final driver = await showDialog<DriverSocialJson>(
      context: context,
      builder: (context) => _InviteDriverDialog(api: widget.api),
    );
    if (driver == null) return;
    final providerId = driver['id'];
    if (providerId is! String || providerId.isEmpty) {
      _showMessage('Não foi possível identificar o motorista selecionado.');
      return;
    }
    try {
      await widget.api.inviteToGroup(group['id'].toString(), providerId);
      if (mounted) {
        _showMessage(
          'Convite enviado para ${driver['name'] ?? 'o motorista'}.',
        );
        await _load();
      }
    } catch (error) {
      if (mounted) _showMessage(_message(error));
    }
  }

  Future<void> _leaveGroup(DriverSocialJson group) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Sair do grupo?'),
        content: const Text(
          'Você deixará de receber as mensagens deste grupo.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sair'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.api.leaveGroup(group['id'].toString());
      if (mounted) {
        _showMessage('Você saiu do grupo.');
        await _load();
      }
    } catch (error) {
      if (mounted) _showMessage(_message(error));
    }
  }

  Future<void> _openGroup(DriverSocialJson group) async {
    await _openDriverNetworkChat(
      context,
      conversationId: group['id'].toString(),
      title: group['name']?.toString() ?? 'Grupo',
      isGroup: true,
    );
    if (mounted) await _load();
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _createGroup,
      icon: const Icon(Icons.group_add_outlined),
      label: const Text('Criar grupo'),
    ),
    body: RefreshIndicator(
      onRefresh: _load,
      child: _loading && _groups.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                SizedBox(height: 120),
                Center(child: CircularProgressIndicator()),
              ],
            )
          : _error != null && _groups.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              children: [_ErrorCard(message: _error!, onRetry: _load)],
            )
          : _groups.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(24),
              children: [
                SizedBox(height: 90),
                _socialEmptyState(
                  context,
                  icon: Icon(
                    Icons.groups_rounded,
                    color: Theme.of(context).colorScheme.primary,
                    size: 36,
                  ),
                  title: 'Encontre seu grupo',
                  message: 'Crie um grupo ou participe de uma comunidade.',
                ),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
              itemCount: _groups.length,
              itemBuilder: (context, index) => _groupCard(_groups[index]),
            ),
    ),
  );

  Widget _groupCard(DriverSocialJson group) {
    final isMember = _bool(group['isMember']) || group['myRole'] != null;
    final isPrivate = _bool(group['isPrivate']);
    final inviteId = group['inviteId'];
    final isOwner = group['myRole'] == 'OWNER';
    final canInvite = isMember && isPrivate;
    final canLeave = isMember && !isOwner;
    final unreadCount = _number(group['unreadCount']);
    return Card(
      child: ListTile(
        leading: SizedBox(
          width: 40,
          height: 40,
          child: Icon(isPrivate ? Icons.lock_outline : Icons.groups_outlined),
        ),
        title: Text(group['name']?.toString() ?? 'Grupo'),
        subtitle: Text(
          group['description']?.toString().isNotEmpty == true
              ? group['description'].toString()
              : '${_number(group['memberCount'])} membros',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: isMember
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (canInvite || canLeave)
                    PopupMenuButton<String>(
                      tooltip: 'Mais opções do grupo',
                      onSelected: (action) {
                        if (action == 'invite') {
                          unawaited(_inviteDriver(group));
                        } else if (action == 'leave') {
                          unawaited(_leaveGroup(group));
                        }
                      },
                      itemBuilder: (context) => [
                        if (canInvite)
                          const PopupMenuItem(
                            value: 'invite',
                            child: Text('Convidar motorista'),
                          ),
                        if (canLeave)
                          const PopupMenuItem(
                            value: 'leave',
                            child: Text('Sair do grupo'),
                          ),
                      ],
                    ),
                  if (unreadCount > 0) ...[
                    CircleAvatar(
                      radius: 11,
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      child: Text(
                        unreadCount > 99 ? '99+' : '$unreadCount',
                        style: const TextStyle(
                          color: AppAppearance.paletteWhite,
                          fontSize: AppAppearance.fontSizeMicro,
                          fontWeight: AppAppearance.fontWeightBold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                  ],
                  IconButton(
                    tooltip: 'Abrir grupo',
                    onPressed: () => _openGroup(group),
                    icon: const Icon(Icons.chat_outlined),
                  ),
                ],
              )
            : inviteId != null
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Aceitar convite para o grupo',
                    onPressed: () => _respondInvite(group, accept: true),
                    icon: const Icon(Icons.check_circle_outline),
                  ),
                  IconButton(
                    tooltip: 'Recusar convite para o grupo',
                    onPressed: () => _respondInvite(group, accept: false),
                    icon: const Icon(Icons.cancel_outlined),
                  ),
                ],
              )
            : !isPrivate
            ? TextButton(
                onPressed: () => _join(group),
                child: const Text('Participar'),
              )
            : const Icon(Icons.lock_outline),
        onTap: isMember ? () => _openGroup(group) : null,
      ),
    );
  }
}

class _InviteDriverDialog extends StatefulWidget {
  const _InviteDriverDialog({required this.api});

  final DriverSocialApi api;

  @override
  State<_InviteDriverDialog> createState() => _InviteDriverDialogState();
}

class _InviteDriverDialogState extends State<_InviteDriverDialog> {
  late Future<List<DriverSocialJson>> _connections;

  @override
  void initState() {
    super.initState();
    _connections = _loadConnections();
  }

  Future<List<DriverSocialJson>> _loadConnections() async {
    final response = await widget.api.connections();
    final values = response['connections'];
    if (values is! List) {
      throw const FormatException('Não foi possível carregar suas conexões.');
    }
    final drivers = <DriverSocialJson>[];
    for (final value in values) {
      final driver = _record(_record(value)['counterpart']);
      if (driver['id'] is String) drivers.add(driver);
    }
    return drivers;
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Convidar motorista'),
    content: SizedBox(
      width: 360,
      height: 300,
      child: FutureBuilder<List<DriverSocialJson>>(
        future: _connections,
        builder: (context, snapshot) {
          if (snapshot.hasError) {
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Não foi possível carregar as conexões: ${_message(snapshot.error!)}',
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _connections = _loadConnections();
                  }),
                  child: const Text('Tentar novamente'),
                ),
              ],
            );
          }
          if (!snapshot.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final drivers = snapshot.data!;
          if (drivers.isEmpty) {
            return const Center(
              child: Text('Você ainda não tem conexões para convidar.'),
            );
          }
          return ListView.builder(
            itemCount: drivers.length,
            itemBuilder: (context, index) {
              final driver = drivers[index];
              final vehicle = [
                driver['vehicleType']?.toString(),
                driver['vehicleModel']?.toString(),
              ].where((part) => part != null && part.isNotEmpty).join(' · ');
              return ListTile(
                leading: _avatar(driver['avatarUrl']),
                title: Text(driver['name']?.toString() ?? 'Motorista'),
                subtitle: vehicle.isEmpty ? null : Text(vehicle),
                onTap: () => Navigator.pop(context, driver),
              );
            },
          );
        },
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
    ],
  );
}

class CreateGroupPage extends StatefulWidget {
  const CreateGroupPage({super.key});

  @override
  State<CreateGroupPage> createState() => _CreateGroupPageState();
}

class _CreateGroupPageState extends State<CreateGroupPage> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _description = TextEditingController();
  bool _private = false;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.length < 2) return;
    setState(() => _saving = true);
    if (!mounted) return;
    Navigator.pop(context, {
      'name': name,
      'description': _description.text.trim(),
      'isPrivate': _private,
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: IconButton(
        icon: const Icon(Icons.arrow_back),
        onPressed: () => Navigator.pop(context),
      ),
      title: const Text('Criar grupo'),
    ),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _name,
            maxLength: 80,
            decoration: const InputDecoration(labelText: 'Nome'),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _description,
            maxLength: 500,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Descrição'),
          ),
          const SizedBox(height: 16),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Grupo privado'),
            value: _private,
            onChanged: (value) => setState(() => _private = value),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: _saving ? null : _save,
            child: Text(_saving ? 'Criando…' : 'Criar'),
          ),
        ],
      ),
    ),
  );
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Card(
    color: Theme.of(context).colorScheme.errorContainer,
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(message),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: onRetry,
              child: const Text('Tentar novamente'),
            ),
          ),
        ],
      ),
    ),
  );
}

Widget _avatar(dynamic rawUrl) {
  final image = avatarImageProvider(rawUrl?.toString());
  return CircleAvatar(
    backgroundImage: image,
    child: image == null ? const Icon(Icons.person_outline) : null,
  );
}

Widget _socialEmptyState(
  BuildContext context, {
  required Widget icon,
  required String title,
  required String message,
}) => Center(
  child: Padding(
    padding: const EdgeInsets.symmetric(horizontal: 20),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 76,
          height: 76,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(AppAppearance.radiusLargePlus),
          ),
          child: icon,
        ),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: AppAppearance.fontWeightBold,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          message,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    ),
  ),
);

DriverSocialJson _record(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) {
    return value.map((key, item) => MapEntry(key.toString(), item));
  }
  return <String, dynamic>{};
}

Widget _driverSummary(DriverSocialJson driver) {
  final vehicle =
      [driver['vehicleBrand'], driver['vehicleModel'], driver['vehicleYear']]
          .map((value) => value?.toString().trim() ?? '')
          .where((value) => value.isNotEmpty)
          .join(' ');
  final city = driver['operatingCity']?.toString().trim() ?? '';
  final counts = [
    _driverCountLabel(driver['completedTrips'], 'viagem', 'viagens'),
    _driverCountLabel(driver['passengerCount'], 'passageiro', 'passageiros'),
  ].whereType<String>().toList(growable: false);
  final activity = [
    if (city.isNotEmpty) 'Atuação: $city',
    _registrationAgeLabel(driver['registeredAt']),
  ].whereType<String>().toList(growable: false);

  return Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisSize: MainAxisSize.min,
    children: [
      if (vehicle.isNotEmpty) Text(vehicle),
      if (counts.isNotEmpty) Text(counts.join(' · ')),
      if (activity.isNotEmpty) Text(activity.join(' · ')),
    ],
  );
}

String? _driverCountLabel(dynamic value, String singular, String plural) {
  if (value is! num) return null;
  final count = value.toInt();
  return '$count ${count == 1 ? singular : plural}';
}

String? _registrationAgeLabel(dynamic value) {
  if (value is! String || value.trim().isEmpty) {
    return null;
  }
  final parsed = DateTime.tryParse(value);
  if (parsed == null) return null;

  final registeredAt = parsed.toLocal();
  final now = DateTime.now();
  if (registeredAt.isAfter(now)) return null;

  var months =
      (now.year - registeredAt.year) * 12 + now.month - registeredAt.month;
  if (now.isBefore(_dateAfterMonths(registeredAt, months))) months--;
  if (months >= 12) {
    final years = months ~/ 12;
    return 'Cadastrado há $years ${years == 1 ? 'ano' : 'anos'}';
  }
  if (months >= 1) {
    return 'Cadastrado há $months ${months == 1 ? 'mês' : 'meses'}';
  }

  final days = now.difference(registeredAt).inDays;
  if (days < 1) return 'Cadastrado hoje';
  return 'Cadastrado há $days ${days == 1 ? 'dia' : 'dias'}';
}

DateTime _dateAfterMonths(DateTime date, int months) {
  final monthIndex = date.month - 1 + months;
  final year = date.year + monthIndex ~/ 12;
  final month = monthIndex % 12 + 1;
  final lastDayOfMonth = DateTime(year, month + 1, 0).day;
  final day = date.day > lastDayOfMonth ? lastDayOfMonth : date.day;
  return DateTime(
    year,
    month,
    day,
    date.hour,
    date.minute,
    date.second,
    date.millisecond,
    date.microsecond,
  );
}

int _number(dynamic value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;

bool _bool(dynamic value) => value == true || value == 1 || value == '1';

String _message(Object error) =>
    error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
