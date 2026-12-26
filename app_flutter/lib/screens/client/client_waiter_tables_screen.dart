import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/store_cart.dart';
import '../../services/store_service.dart';
import '../../theme/app_appearance.dart';
import '../../widgets/screen_layout_body.dart';

class ClientWaiterTablesScreen extends StatefulWidget {
  const ClientWaiterTablesScreen({
    super.key,
    required this.storeId,
    this.service,
  });

  final String storeId;
  final StoreService? service;

  @override
  State<ClientWaiterTablesScreen> createState() =>
      _ClientWaiterTablesScreenState();
}

class _ClientWaiterTablesScreenState extends State<ClientWaiterTablesScreen> {
  late final StoreService _service;
  late final bool _ownsService;
  StoreWaiterStore? _store;
  List<StoreDiningTableData> _tables = const [];
  bool _loading = true;
  String? _busyTableId;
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
    unawaited(_load());
  }

  @override
  void dispose() {
    if (_ownsService) _service.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final stores = await _service.getWaiterStores();
      StoreWaiterStore? store;
      for (final candidate in stores) {
        if (candidate.storeId == widget.storeId) {
          store = candidate;
          break;
        }
      }
      if (store == null) {
        throw StateError('Seu acesso a esta loja não está mais ativo.');
      }
      final tables = await _service.getWaiterDiningTables(widget.storeId);
      if (mounted) {
        setState(() {
          _store = store;
          _tables = tables;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleSession(StoreDiningTableData table) async {
    if (_busyTableId != null) return;
    setState(() {
      _busyTableId = table.id;
      _error = null;
    });
    try {
      final sessionId = table.sessionId;
      if (table.sessionOpen && sessionId != null) {
        await _service.closeDiningSession(
          storeId: widget.storeId,
          sessionId: sessionId,
          asWaiter: true,
        );
      } else {
        await _service.openDiningSession(
          storeId: widget.storeId,
          tableId: table.id,
          asWaiter: true,
        );
      }
      await _load();
    } catch (error) {
      if (mounted) {
        setState(() => _error = _errorMessage(error));
      }
    } finally {
      if (mounted) setState(() => _busyTableId = null);
    }
  }

  Future<void> _openMenu(StoreDiningTableData table) async {
    final store = _store;
    if (store == null || !table.sessionOpen) return;
    final cart = context.read<StoreCart?>();
    if (cart == null ||
        !cart.attachDiningTable(
          storeKey: store.storeId,
          storeSlug: store.slug,
          storeName: store.name,
          tablePublicId: table.publicId,
          tableLabel: table.label,
          orderChannel: 'WAITER',
        )) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Finalize ou esvazie a sacola atual antes de atender outra mesa.',
          ),
        ),
      );
      return;
    }
    context.go(Uri(path: '/${store.slug}').toString());
  }

  String _errorMessage(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  String _expiryLabel(DateTime? expiresAt) {
    if (expiresAt == null) return 'Sessão ativa';
    return 'Sessão até ${DateFormat('HH:mm').format(expiresAt.toLocal())}';
  }

  Widget _buildBody() {
    if (_loading && _store == null) {
      return const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          if (_store != null) ...[
            Text(_store!.name, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 4),
            Text(
              'Abra uma sessão para a mesa e encaminhe o cliente ao cardápio.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
          ],
          if (_error != null) ...[
            _InlineWaiterError(message: _error!, onRetry: _load),
            const SizedBox(height: 12),
          ],
          if (_tables.isEmpty && _error == null)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(child: Text('Esta loja ainda não tem mesas ativas.')),
            ),
          for (final table in _tables)
            Card(
              margin: const EdgeInsets.only(bottom: 12),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.table_restaurant_outlined),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            table.label,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                        ),
                        Text(
                          table.sessionOpen ? 'Aberta' : 'Fechada',
                          style: TextStyle(
                            color: table.sessionOpen
                                ? AppAppearance.positive
                                : AppAppearance.muted,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    if (table.sessionOpen) ...[
                      const SizedBox(height: 8),
                      Text(_expiryLabel(table.expiresAt)),
                    ],
                    const SizedBox(height: 12),
                    if (table.sessionOpen)
                      SizedBox(
                        width: double.infinity,
                        height: 48,
                        child: FilledButton.icon(
                          onPressed: () => _openMenu(table),
                          icon: const Icon(Icons.restaurant_menu_rounded),
                          label: const Text('Atender esta mesa'),
                        ),
                      ),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: OutlinedButton.icon(
                        onPressed: !table.active || _busyTableId != null
                            ? null
                            : () => _toggleSession(table),
                        icon: _busyTableId == table.id
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                ),
                              )
                            : Icon(
                                table.sessionOpen
                                    ? Icons.lock_outline_rounded
                                    : Icons.lock_open_rounded,
                              ),
                        label: Text(
                          table.sessionOpen ? 'Encerrar sessão' : 'Abrir mesa',
                        ),
                      ),
                    ),
                  ],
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
    appBar: AppBar(
      title: Text(_store?.name ?? 'Mesas para atender'),
      actions: [
        IconButton(
          tooltip: 'Atualizar mesas',
          onPressed: _load,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    body: ScreenLayoutBody(
      screenKey: 'client_waiter_tables',
      tokenProvider: () => context.read<AuthProvider>().token,
      requireDatabaseLayout: false,
      useChildWhenUnconfigured: true,
      renderScreenTitle: false,
      child: _buildBody(),
    ),
  );
}

class _InlineWaiterError extends StatelessWidget {
  const _InlineWaiterError({required this.message, required this.onRetry});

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
