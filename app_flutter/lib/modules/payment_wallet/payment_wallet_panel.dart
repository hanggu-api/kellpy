import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'payment_wallet_models.dart';
import 'payment_wallet_service.dart';
import 'package:flowai/theme/app_appearance.dart';

class PaymentWalletPanel extends StatefulWidget {
  const PaymentWalletPanel({
    super.key,
    required this.service,
    required this.contextKey,
    this.storeId,
    this.onPointChargeTap,
  });

  final PaymentWalletService service;
  final String contextKey;
  final String? storeId;
  final Future<void> Function(String id)? onPointChargeTap;

  @override
  State<PaymentWalletPanel> createState() => _PaymentWalletPanelState();
}

class _PaymentWalletPanelState extends State<PaymentWalletPanel> {
  static final _money = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  static final _date = DateFormat('dd/MM/yyyy · HH:mm');

  bool _loading = true;
  bool _loadingMore = false;
  bool _loadingPayouts = true;
  bool _loadingMorePayouts = false;
  String? _error;
  String? _payoutError;
  PaymentAccountCollection? _accounts;
  WalletSnapshot? _snapshot;
  WalletPayoutPage? _payouts;
  List<WalletEntry> _entries = const [];
  String? _nextEntryCursor;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant PaymentWalletPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.contextKey != widget.contextKey ||
        oldWidget.storeId != widget.storeId ||
        oldWidget.service != widget.service) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _payoutError = null;
      _loadingPayouts = true;
    });
    try {
      final result = await Future.wait<Object>([
        widget.service.getAccounts(
          context: widget.contextKey,
          storeId: widget.storeId,
        ),
        widget.service.getSnapshot(
          context: widget.contextKey,
          storeId: widget.storeId,
        ),
        widget.service.getEntries(
          context: widget.contextKey,
          storeId: widget.storeId,
        ),
      ]);
      if (!mounted) return;
      final entryPage = result[2] as WalletEntryPage;
      setState(() {
        _accounts = result[0] as PaymentAccountCollection;
        _snapshot = result[1] as WalletSnapshot;
        _entries = entryPage.entries;
        _nextEntryCursor = entryPage.nextCursor;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString();
      });
    }
    await _loadPayouts();
  }

  Future<void> _loadPayouts() async {
    setState(() {
      _loadingPayouts = true;
      _payoutError = null;
    });
    try {
      final payouts = await widget.service.getPayouts(
        context: widget.contextKey,
        storeId: widget.storeId,
      );
      if (!mounted) return;
      setState(() {
        _payouts = payouts;
        _loadingPayouts = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingPayouts = false;
        _payoutError = error.toString();
      });
    }
  }

  Future<void> _loadMoreEntries() async {
    final cursor = _nextEntryCursor;
    if (cursor == null || _loadingMore) return;
    setState(() => _loadingMore = true);
    try {
      final page = await widget.service.getEntries(
        context: widget.contextKey,
        storeId: widget.storeId,
        cursor: cursor,
      );
      if (!mounted) return;
      setState(() {
        _entries = [..._entries, ...page.entries];
        _nextEntryCursor = page.nextCursor;
        _loadingMore = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> _loadMorePayouts() async {
    final current = _payouts;
    final cursor = current?.nextCursor;
    if (current == null || cursor == null || _loadingMorePayouts) return;
    setState(() => _loadingMorePayouts = true);
    try {
      final page = await widget.service.getPayouts(
        context: widget.contextKey,
        storeId: widget.storeId,
        cursor: cursor,
      );
      if (!mounted) return;
      setState(() {
        _payouts = WalletPayoutPage(
          trackingAvailable: page.trackingAvailable,
          trackingSource: page.trackingSource,
          message: page.message ?? current.message,
          payouts: [...current.payouts, ...page.payouts],
          hasMore: page.hasMore,
          nextCursor: page.nextCursor,
          stale: current.stale || page.stale,
          syncWarning: page.syncWarning ?? current.syncWarning,
          updatedAt: page.updatedAt ?? current.updatedAt,
        );
        _loadingMorePayouts = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() => _loadingMorePayouts = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(20),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return _PanelCard(
        child: _ErrorContent(message: _error!, onRetry: _load),
      );
    }

    final snapshot = _snapshot!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'Financeiro integrado',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Atualizar dados financeiros',
              onPressed: _load,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        _accountSection(),
        const SizedBox(height: 12),
        _snapshotSection(snapshot),
        const SizedBox(height: 12),
        _entriesSection(),
        const SizedBox(height: 12),
        _payoutSection(),
      ],
    );
  }

  Widget _accountSection() {
    final accounts = _accounts!.accounts;
    return _PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionTitle(
            icon: Icons.account_balance_outlined,
            title: 'Contas conectadas',
          ),
          const SizedBox(height: 10),
          if (accounts.isEmpty)
            const Text('Nenhuma conta de pagamento conectada.')
          else
            for (final account in accounts) _accountTile(account),
        ],
      ),
    );
  }

  Widget _accountTile(PaymentAccount account) {
    final statusColor = switch (account.status) {
      'READY' => AppAppearance.paletteGreen.shade700,
      'ACTION_REQUIRED' ||
      'PENDING_VERIFICATION' => AppAppearance.paletteOrange.shade800,
      'RESTRICTED' || 'ERROR' => AppAppearance.materialRed.shade700,
      _ => AppAppearance.paletteGrey.shade700,
    };
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.credit_card_rounded, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _providerLabel(account),
                  style: const TextStyle(
                    fontWeight: AppAppearance.fontWeightSemiBold,
                  ),
                ),
                Text(
                  _accountStatusLabel(account.status),
                  style: TextStyle(
                    color: statusColor,
                    fontSize: AppAppearance.fontSizeSmall,
                  ),
                ),
                for (final requirement in account.requirements)
                  Text(
                    requirement.label,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
          ),
          if (account.status == 'READY')
            Icon(Icons.check_circle, color: statusColor, size: 20),
        ],
      ),
    );
  }

  Widget _snapshotSection(WalletSnapshot snapshot) {
    return _PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionTitle(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Resumo de recebimentos',
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _BalanceValue(
                title: 'Confirmados',
                value: _money.format(snapshot.availableCents / 100),
              ),
              _BalanceValue(
                title: 'Pendentes',
                value: _money.format(snapshot.pendingCents / 100),
              ),
              _BalanceValue(
                title: 'Bloqueados',
                value: _money.format(snapshot.blockedCents / 100),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Recebimentos confirmados pelos domínios. Este resumo não '
            'representa saldo liberado para saque.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 6),
          Text(
            'Atualizado em ${_date.format(snapshot.updatedAt.toLocal())}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _entriesSection() {
    return _PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionTitle(
            icon: Icons.receipt_long_outlined,
            title: 'Movimentações',
          ),
          const SizedBox(height: 6),
          if (_entries.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 8),
              child: Text('As movimentações aparecerão aqui.'),
            )
          else
            for (final entry in _entries) _entryTile(entry),
          if (_nextEntryCursor != null)
            Align(
              alignment: Alignment.center,
              child: TextButton(
                onPressed: _loadingMore ? null : _loadMoreEntries,
                child: _loadingMore
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Carregar mais movimentações'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _entryTile(WalletEntry entry) {
    final isPositive =
        entry.status == 'AVAILABLE' || entry.status == 'PAID_OUT';
    final iconColor = isPositive
        ? AppAppearance.paletteGreen.shade700
        : entry.status == 'FAILED' || entry.status == 'REVERSED'
        ? AppAppearance.materialRed.shade700
        : AppAppearance.paletteOrange.shade800;
    final tile = ListTile(
      contentPadding: EdgeInsets.zero,
      dense: true,
      leading: Icon(
        isPositive ? Icons.check_circle_outline : Icons.pending_outlined,
        color: iconColor,
      ),
      title: Text(_entryKindLabel(entry.kind)),
      subtitle: Text(
        '${_entryStatusLabel(entry.status)} · '
        '${_date.format(entry.occurredAt.toLocal())}',
      ),
      trailing: Text(
        _money.format(entry.netCents / 100),
        style: const TextStyle(fontWeight: AppAppearance.fontWeightSemiBold),
      ),
    );
    if (!entry.id.startsWith('provider-point:') ||
        widget.onPointChargeTap == null) {
      return tile;
    }
    return InkWell(
      onTap: () async {
        await widget.onPointChargeTap!(entry.referenceId);
        if (mounted) await _load();
      },
      child: tile,
    );
  }

  Widget _payoutSection() {
    if (_loadingPayouts) {
      return const _PanelCard(child: LinearProgressIndicator());
    }
    if (_payoutError != null) {
      return _PanelCard(
        child: _ErrorContent(message: _payoutError!, onRetry: _loadPayouts),
      );
    }
    final payouts = _payouts!;
    return _PanelCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _SectionTitle(
            icon: Icons.swap_horiz_rounded,
            title: 'Repasses existentes',
          ),
          const SizedBox(height: 8),
          if (payouts.stale)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    payouts.syncWarning ??
                        'Os repasses exibidos podem estar desatualizados.',
                    style: TextStyle(
                      color: AppAppearance.paletteOrange.shade900,
                    ),
                  ),
                  if (payouts.updatedAt != null)
                    Text(
                      'Última sincronização: '
                      '${_date.format(payouts.updatedAt!.toLocal())}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
          if (!payouts.trackingAvailable)
            Text(
              payouts.message ?? 'O acompanhamento ainda não está disponível.',
            )
          else if (payouts.payouts.isEmpty)
            const Text('Nenhum repasse existente encontrado.')
          else
            for (final payout in payouts.payouts)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: const Icon(Icons.account_balance_outlined),
                title: Text(_money.format(payout.amountCents / 100)),
                subtitle: Text(
                  '${_payoutStatusLabel(payout.status)} · '
                  '${_date.format(payout.createdAt.toLocal())}',
                ),
                trailing: payout.arrivalDate == null
                    ? null
                    : Text(
                        DateFormat(
                          'dd/MM',
                        ).format(payout.arrivalDate!.toLocal()),
                      ),
              ),
          if (payouts.hasMore)
            Align(
              alignment: Alignment.center,
              child: TextButton(
                onPressed: _loadingMorePayouts ? null : _loadMorePayouts,
                child: _loadingMorePayouts
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Carregar mais repasses'),
              ),
            ),
        ],
      ),
    );
  }

  String _providerLabel(PaymentAccount account) {
    final provider = switch (account.provider) {
      'mercadopago' => 'Mercado Pago',
      'stripe' => 'Stripe',
      _ => account.provider,
    };
    if (account.accountId.endsWith('-point')) return '$provider Point';
    return provider;
  }

  String _accountStatusLabel(String status) => switch (status) {
    'NOT_CONNECTED' => 'Não conectada',
    'CONNECTING' => 'Conectando',
    'PENDING_VERIFICATION' => 'Verificação pendente',
    'ACTION_REQUIRED' => 'Ação necessária',
    'READY' => 'Pronta',
    'RESTRICTED' => 'Restrita',
    'ERROR' => 'Erro na conexão',
    _ => status,
  };

  String _entryKindLabel(String kind) => switch (kind) {
    'RIDE_EARNING' => 'Recebimento de corrida',
    'DELIVERY_EARNING' => 'Recebimento de entrega',
    'STORE_SALE' => 'Venda da loja',
    'SERVICE_EARNING' => 'Recebimento de serviço',
    'POINT_CHARGE' => 'Cobrança Point',
    'TIP' => 'Gorjeta',
    'PLATFORM_FEE' => 'Taxa da plataforma',
    'PAYMENT_FEE' => 'Taxa de pagamento',
    'REFUND' => 'Estorno',
    'CHARGEBACK' => 'Contestação',
    'PAYOUT' => 'Repasse',
    'ADJUSTMENT' => 'Ajuste',
    _ => kind,
  };

  String _entryStatusLabel(String status) => switch (status) {
    'PENDING' => 'Pendente',
    'AVAILABLE' => 'Confirmado',
    'BLOCKED' => 'Bloqueado',
    'PAID_OUT' => 'Repassado',
    'REVERSED' => 'Estornado',
    'FAILED' => 'Falhou',
    _ => status,
  };

  String _payoutStatusLabel(String status) => switch (status) {
    'PENDING' => 'Pendente',
    'IN_TRANSIT' => 'Em trânsito',
    'PAID_OUT' => 'Pago',
    'FAILED' => 'Falhou',
    'CANCELED' => 'Cancelado',
    _ => status,
  };
}

class _PanelCard extends StatelessWidget {
  const _PanelCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(padding: const EdgeInsets.all(16), child: child),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Icon(icon, size: 20),
      const SizedBox(width: 8),
      Expanded(
        child: Text(
          title,
          style: Theme.of(context).textTheme.titleMedium?.copyWith(
            fontWeight: AppAppearance.fontWeightBold,
          ),
        ),
      ),
    ],
  );
}

class _BalanceValue extends StatelessWidget {
  const _BalanceValue({required this.title, required this.value});

  final String title;
  final String value;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: AppAppearance.fontWeightBold,
          ),
        ),
      ],
    ),
  );
}

class _ErrorContent extends StatelessWidget {
  const _ErrorContent({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const Icon(Icons.cloud_off_outlined),
      const SizedBox(width: 10),
      Expanded(child: Text(message)),
      IconButton(
        tooltip: 'Tentar novamente',
        onPressed: onRetry,
        icon: const Icon(Icons.refresh),
      ),
    ],
  );
}
