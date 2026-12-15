import 'dart:async';

import 'package:flutter/material.dart';

import '../../services/driver_social_api.dart';
import '../../utils/avatar_image.dart';
import 'driver_social_chat_sheet.dart';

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
  bool _loading = true;
  bool _searching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_loadConnections());
  }

  @override
  void dispose() {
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

  Future<void> _search() async {
    final value = _query.text.trim();
    if (value.length < 2) {
      setState(() => _error = 'Digite pelo menos 2 letras para pesquisar.');
      return;
    }
    setState(() {
      _searching = true;
      _error = null;
    });
    try {
      final results = await widget.api.searchDrivers(value);
      if (!mounted) return;
      setState(() => _results = results);
    } catch (error) {
      if (mounted) setState(() => _error = _message(error));
    } finally {
      if (mounted) setState(() => _searching = false);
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
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (context) => DriverSocialChatSheet(
          api: widget.api,
          conversationId: conversationId,
          title: driver['name']?.toString() ?? 'Conversa',
        ),
      );
    } catch (error) {
      if (mounted) _showMessage(_message(error));
    }
  }

  Future<void> _removeConnection(String id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remover conexão?'),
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
            child: const Text('Remover'),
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
          controller: _query,
          textInputAction: TextInputAction.search,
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
        ],
        const SizedBox(height: 20),
        _sectionHeading(
          context,
          'Convites recebidos',
          Icon(
            Icons.mail_outline_rounded,
            color: Theme.of(context).colorScheme.primary,
            size: 20,
          ),
        ),
        if (_loading && _connections.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (_list('incoming').isEmpty)
          _emptyNotice(
            context,
            icon: Icon(
              Icons.mark_email_read_outlined,
              color: Theme.of(context).colorScheme.primary,
              size: 23,
            ),
            title: 'Nenhum convite pendente',
            message: 'Novos convites de motoristas aparecerão aqui.',
          )
        else
          ..._list('incoming').map(_incomingInvite),
        const SizedBox(height: 12),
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
              subtitle: const Text('Aguardando resposta'),
              trailing: const Icon(Icons.schedule),
            ),
          ),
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
      subtitle: Text(_driverDescription(driver)),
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
        subtitle: Text(_driverDescription(driver)),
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
    return ListTile(
      leading: _avatar(driver['avatarUrl']),
      title: Text(driver['name']?.toString() ?? 'Motorista'),
      subtitle: Text(_driverDescription(driver)),
      trailing: Wrap(
        spacing: 4,
        children: [
          IconButton(
            tooltip: 'Enviar mensagem',
            onPressed: () => _openChat(driver),
            icon: const Icon(Icons.chat_bubble_outline),
          ),
          IconButton(
            tooltip: 'Remover conexão',
            onPressed: () => _removeConnection(connection['id'].toString()),
            icon: const Icon(Icons.person_remove_alt_1_outlined),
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
              borderRadius: BorderRadius.circular(12),
            ),
            child: icon,
          ),
          const SizedBox(width: 10),
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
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
            borderRadius: BorderRadius.circular(15),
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
                style: Theme.of(
                  context,
                ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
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
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => DriverSocialChatSheet(
        api: widget.api,
        conversationId: conversation['id'].toString(),
        title: counterpart['name']?.toString() ?? 'Conversa',
      ),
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
    final result = await showDialog<DriverSocialJson>(
      context: context,
      builder: (context) => _CreateGroupDialog(),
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

  Future<void> _openGroup(DriverSocialJson group) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => DriverSocialGroupChatSheet(
        api: widget.api,
        groupId: group['id'].toString(),
        title: group['name']?.toString() ?? 'Grupo',
      ),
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
            ? IconButton(
                tooltip: 'Abrir grupo',
                onPressed: () => _openGroup(group),
                icon: const Icon(Icons.chat_outlined),
              )
            : inviteId != null
            ? IconButton(
                tooltip: 'Aceitar convite para o grupo',
                onPressed: () => _respondInvite(group, accept: true),
                icon: const Icon(Icons.mark_email_read_outlined),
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

class _CreateGroupDialog extends StatefulWidget {
  const _CreateGroupDialog();

  @override
  State<_CreateGroupDialog> createState() => _CreateGroupDialogState();
}

class _CreateGroupDialogState extends State<_CreateGroupDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _description = TextEditingController();
  bool _private = false;

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Criar grupo'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: _name,
            maxLength: 80,
            decoration: const InputDecoration(labelText: 'Nome'),
          ),
          TextField(
            controller: _description,
            maxLength: 500,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Descrição'),
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Grupo privado'),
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
      FilledButton(
        onPressed: () {
          final name = _name.text.trim();
          if (name.length < 2) return;
          Navigator.pop(context, {
            'name': name,
            'description': _description.text.trim(),
            'isPrivate': _private,
          });
        },
        child: const Text('Criar'),
      ),
    ],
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
            borderRadius: BorderRadius.circular(26),
          ),
          child: icon,
        ),
        const SizedBox(height: 16),
        Text(
          title,
          textAlign: TextAlign.center,
          style: Theme.of(
            context,
          ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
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

String _driverDescription(DriverSocialJson driver) {
  final vehicle = [
    driver['vehicleType']?.toString(),
    driver['vehicleModel']?.toString(),
  ].where((part) => part != null && part.isNotEmpty).join(' · ');
  final bio = driver['bio']?.toString() ?? '';
  return [vehicle, bio].where((part) => part.isNotEmpty).join(' — ');
}

int _number(dynamic value) =>
    value is num ? value.toInt() : int.tryParse('$value') ?? 0;

bool _bool(dynamic value) => value == true || value == 1 || value == '1';

String _message(Object error) =>
    error.toString().replaceFirst(RegExp(r'^Exception:\s*'), '').trim();
