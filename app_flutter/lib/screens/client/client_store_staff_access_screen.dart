import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/store_service.dart';
import '../../theme/app_appearance.dart';
import '../../widgets/screen_layout_body.dart';

class ClientStoreStaffAccessScreen extends StatefulWidget {
  const ClientStoreStaffAccessScreen({super.key, this.service});

  final StoreService? service;

  @override
  State<ClientStoreStaffAccessScreen> createState() =>
      _ClientStoreStaffAccessScreenState();
}

class _ClientStoreStaffAccessScreenState
    extends State<ClientStoreStaffAccessScreen> {
  final _inviteController = TextEditingController();
  late final StoreService _service;
  late final bool _ownsService;
  List<StoreWaiterStore> _stores = const [];
  bool _loading = true;
  bool _acceptingInvite = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _ownsService = widget.service == null;
    _service =
        widget.service ??
        StoreService(
          tokenProvider: () => context.read<AuthProvider>().token,
        );
    unawaited(_loadStores());
  }

  @override
  void dispose() {
    _inviteController.dispose();
    if (_ownsService) _service.dispose();
    super.dispose();
  }

  Future<void> _loadStores() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final stores = await _service.getWaiterStores();
      if (mounted) setState(() => _stores = stores);
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _acceptInvite() async {
    final code = _inviteController.text.trim().toLowerCase();
    if (!RegExp(r'^[0-9a-f]{32}$').hasMatch(code)) {
      setState(() => _error = 'Informe o código de convite completo.');
      return;
    }
    setState(() {
      _acceptingInvite = true;
      _error = null;
    });
    try {
      await _service.acceptWaiterInvite(code);
      _inviteController.clear();
      await _loadStores();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Convite aceito. A loja foi vinculada.')),
        );
      }
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _acceptingInvite = false);
    }
  }

  String _errorMessage(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  Widget _buildBody() {
    if (_loading && _stores.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      onRefresh: _loadStores,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Entre com o código fornecido pelo responsável da loja. '
            'O acesso fica limitado às mesas dessa loja.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _inviteController,
            enabled: !_acceptingInvite,
            maxLength: 32,
            autocorrect: false,
            enableSuggestions: false,
            textCapitalization: TextCapitalization.none,
            keyboardType: TextInputType.visiblePassword,
            decoration: const InputDecoration(
              labelText: 'Código do convite',
              hintText: '32 caracteres',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 8),
          SizedBox(
            height: 52,
            child: FilledButton.icon(
              onPressed: _acceptingInvite ? null : _acceptInvite,
              icon: _acceptingInvite
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.group_add_outlined),
              label: Text(
                _acceptingInvite ? 'Validando convite…' : 'Ativar convite',
              ),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            _InlineError(message: _error!, onRetry: _loadStores),
          ],
          const SizedBox(height: 24),
          Text('Lojas vinculadas', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          if (_stores.isEmpty && _error == null)
            const _EmptyWaiterStores()
          else
            for (final store in _stores)
              Card(
                child: ListTile(
                  minTileHeight: 64,
                  leading: const CircleAvatar(
                    child: Icon(Icons.storefront_outlined),
                  ),
                  title: Text(store.name),
                  subtitle: const Text('Acesso de garçom ativo'),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => context.push(
                    '/client/waiter/${Uri.encodeComponent(store.storeId)}',
                  ),
                ),
              ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppAppearance.background,
    appBar: AppBar(title: const Text('Acesso de garçom')),
    body: ScreenLayoutBody(
      screenKey: 'client_store_staff',
      tokenProvider: () => context.read<AuthProvider>().token,
      requireDatabaseLayout: false,
      useChildWhenUnconfigured: true,
      renderScreenTitle: false,
      child: _buildBody(),
    ),
  );
}

class _EmptyWaiterStores extends StatelessWidget {
  const _EmptyWaiterStores();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 20),
    child: Column(
      children: [
        Icon(Icons.store_outlined, size: 38),
        SizedBox(height: 8),
        Text('Nenhuma loja vinculada.'),
        Text('Depois de aceitar um convite, ela aparecerá aqui.'),
      ],
    ),
  );
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Material(
    color: AppAppearance.errorSurface,
    borderRadius: BorderRadius.circular(AppAppearance.radiusCard),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        children: [
          const Icon(Icons.error_outline, color: AppAppearance.error),
          const SizedBox(width: 8),
          Expanded(child: Text(message)),
          IconButton(
            tooltip: 'Tentar novamente',
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
    ),
  );
}
