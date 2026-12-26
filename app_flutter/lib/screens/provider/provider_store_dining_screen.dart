import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../providers/auth_provider.dart';
import '../../services/store_service.dart';
import '../../theme/app_appearance.dart';
import '../../widgets/screen_layout_body.dart';

class ProviderStoreDiningScreen extends StatefulWidget {
  const ProviderStoreDiningScreen({
    super.key,
    required this.storeId,
    required this.storeName,
    this.service,
  });

  final String storeId;
  final String storeName;
  final StoreService? service;

  @override
  State<ProviderStoreDiningScreen> createState() =>
      _ProviderStoreDiningScreenState();
}

class _ProviderStoreDiningScreenState extends State<ProviderStoreDiningScreen> {
  late final StoreService _service;
  late final bool _ownsService;
  List<StoreDiningTableData> _tables = const [];
  List<StoreStaffMember> _staff = const [];
  bool _loading = true;
  bool _saving = false;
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
      final results = await Future.wait<Object>([
        _service.getStoreDiningTables(widget.storeId),
        _service.getStoreStaff(widget.storeId),
      ]);
      if (mounted) {
        setState(() {
          _tables = results[0] as List<StoreDiningTableData>;
          _staff = results[1] as List<StoreStaffMember>;
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _createTable() async {
    final controller = TextEditingController();
    final label = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Adicionar mesa'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: 40,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Nome da mesa',
            hintText: 'Ex.: Mesa 8',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (value) {
            if (value.trim().isNotEmpty) {
              Navigator.of(dialogContext).pop(value.trim());
            }
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              final value = controller.text.trim();
              if (value.isNotEmpty) Navigator.of(dialogContext).pop(value);
            },
            child: const Text('Criar mesa'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (label == null || label.trim().isEmpty || !mounted) return;
    setState(() => _saving = true);
    try {
      await _service.createStoreDiningTable(
        storeId: widget.storeId,
        label: label.trim(),
      );
      await _load();
      if (mounted) _showMessage('Mesa criada com QR fixo.');
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _createInvite() async {
    setState(() => _saving = true);
    try {
      final invite = await _service.createWaiterInvite(widget.storeId);
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Convite de garçom'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Compartilhe este código com a pessoa convidada. '
                'Ele só pode ser usado uma vez.',
              ),
              const SizedBox(height: 16),
              SelectableText(
                invite.code,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontFamily: 'monospace',
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Válido até ${DateFormat('dd/MM HH:mm').format(invite.expiresAt.toLocal())}.',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Fechar'),
            ),
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: invite.code));
                if (dialogContext.mounted) {
                  Navigator.of(dialogContext).pop();
                }
                if (mounted) _showMessage('Código copiado para compartilhar.');
              },
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copiar código'),
            ),
          ],
        ),
      );
      await _load();
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _showTableQr(StoreDiningTableData table) => showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final qrValue = 'flowai://dine-in/${table.publicId}';
      return AlertDialog(
        title: Text(table.label),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            QrImageView(
              data: qrValue,
              size: 248,
              backgroundColor: Colors.white,
              semanticsLabel: 'QR fixo da ${table.label}',
            ),
            const SizedBox(height: 8),
            const Text(
              'Este QR identifica a mesa. A loja controla quando a sessão '
              'fica disponível.',
              textAlign: TextAlign.center,
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Fechar'),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: qrValue));
              if (dialogContext.mounted) Navigator.of(dialogContext).pop();
              if (mounted) _showMessage('Link do QR copiado.');
            },
            icon: const Icon(Icons.link_rounded),
            label: const Text('Copiar link'),
          ),
        ],
      );
    },
  );

  Future<void> _toggleSession(StoreDiningTableData table) async {
    final sessionId = table.sessionId;
    if (table.sessionOpen && sessionId == null) {
      setState(() => _error = 'A sessão da mesa não retornou um identificador.');
      return;
    }
    final closeSession = table.sessionOpen;
    if (closeSession) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Encerrar sessão da mesa?'),
          content: Text(
            'Clientes não poderão iniciar novos pedidos por este QR '
            'até a próxima sessão.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('Manter aberta'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Encerrar'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      if (closeSession) {
        await _service.closeDiningSession(
          storeId: widget.storeId,
          sessionId: sessionId!,
        );
      } else {
        await _service.openDiningSession(
          storeId: widget.storeId,
          tableId: table.id,
        );
      }
      await _load();
      if (mounted) {
        _showMessage(closeSession ? 'Sessão encerrada.' : 'Mesa aberta por até 6 horas.');
      }
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _revokeWaiter(StoreStaffMember member) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Remover acesso?'),
        content: Text('${member.name} não poderá mais atender mesas desta loja.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Remover'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await _service.revokeStoreStaff(
        storeId: widget.storeId,
        userId: member.userId,
      );
      await _load();
      if (mounted) _showMessage('Acesso removido.');
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _errorMessage(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  void _showMessage(String message) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message)),
    );
  }

  String _sessionStatus(StoreDiningTableData table) {
    if (!table.sessionOpen) return 'Sem sessão ativa';
    final expiresAt = table.expiresAt;
    if (expiresAt == null) return 'Sessão ativa';
    return 'Aberta até ${DateFormat('HH:mm').format(expiresAt.toLocal())}';
  }

  Widget _buildBody() {
    if (_loading && _tables.isEmpty && _staff.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Gerencie o QR fixo de cada mesa, as sessões de até 6 horas '
            'e os acessos de garçons.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _saving ? null : _createTable,
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Adicionar mesa'),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _saving ? null : _createInvite,
                  icon: const Icon(Icons.person_add_alt_1_rounded),
                  label: const Text('Convidar garçom'),
                ),
              ),
            ],
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            _DiningError(message: _error!, onRetry: _load),
          ],
          const SizedBox(height: 24),
          Text(
            'Mesas (${_tables.length})',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 8),
          if (_tables.isEmpty && _error == null)
            const _DiningEmptyState(
              icon: Icons.table_restaurant_outlined,
              text: 'Nenhuma mesa cadastrada.',
            ),
          for (final table in _tables)
            Card(
              margin: const EdgeInsets.only(bottom: 10),
              child: Padding(
                padding: const EdgeInsets.all(14),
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
                        IconButton(
                          tooltip: 'Exibir QR da mesa',
                          onPressed: () => _showTableQr(table),
                          icon: const Icon(Icons.qr_code_2_rounded),
                        ),
                      ],
                    ),
                    Text(_sessionStatus(table)),
                    const SizedBox(height: 10),
                    SizedBox(
                      height: 48,
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: _saving || !table.active
                            ? null
                            : () => _toggleSession(table),
                        icon: Icon(
                          table.sessionOpen
                              ? Icons.lock_outline_rounded
                              : Icons.lock_open_rounded,
                        ),
                        label: Text(
                          table.sessionOpen ? 'Encerrar sessão' : 'Abrir por 6 horas',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 24),
          Text('Garçons (${_staff.length})', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          if (_staff.isEmpty && _error == null)
            const _DiningEmptyState(
              icon: Icons.groups_outlined,
              text: 'Nenhum garçom vinculado.',
            ),
          for (final member in _staff)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                minTileHeight: 64,
                leading: const CircleAvatar(
                  child: Icon(Icons.person_outline_rounded),
                ),
                title: Text(member.name),
                subtitle: Text(
                  member.role == 'WAITER' ? 'Garçom ativo' : member.role,
                ),
                trailing: IconButton(
                  tooltip: 'Remover acesso de ${member.name}',
                  onPressed: _saving ? null : () => _revokeWaiter(member),
                  icon: const Icon(
                    Icons.person_remove_alt_1_outlined,
                    color: AppAppearance.error,
                  ),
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
      title: Text(widget.storeName),
      actions: [
        IconButton(
          tooltip: 'Atualizar mesas e garçons',
          onPressed: _load,
          icon: const Icon(Icons.refresh_rounded),
        ),
      ],
    ),
    body: ScreenLayoutBody(
      screenKey: 'provider_store_dining',
      tokenProvider: () => context.read<AuthProvider>().token,
      requireDatabaseLayout: false,
      useChildWhenUnconfigured: true,
      renderScreenTitle: false,
      child: _buildBody(),
    ),
  );
}

class _DiningEmptyState extends StatelessWidget {
  const _DiningEmptyState({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 18),
    child: Column(
      children: [
        Icon(icon, size: 36, color: AppAppearance.muted),
        const SizedBox(height: 8),
        Text(text),
      ],
    ),
  );
}

class _DiningError extends StatelessWidget {
  const _DiningError({required this.message, required this.onRetry});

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
