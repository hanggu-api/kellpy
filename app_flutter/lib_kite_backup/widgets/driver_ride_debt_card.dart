import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../providers/service_provider.dart';
import '../theme/app_appearance.dart';
import 'ride_debt_pix_payment_dialog.dart';

class DriverRideDebtCard extends StatefulWidget {
  const DriverRideDebtCard({super.key, required this.service});

  final ServiceProvider service;

  @override
  State<DriverRideDebtCard> createState() => _DriverRideDebtCardState();
}

class _DriverRideDebtCardState extends State<DriverRideDebtCard> {
  bool _loading = true;
  bool _paying = false;
  String? _error;
  int _outstandingCents = 0;
  int _availableCreditCents = 0;
  Map<String, dynamic>? _pendingPayment;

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
      final response = await widget.service.getRideDebts();
      final debts = response['debts'];
      final availableCredit = response['availableCreditCents'];
      final pendingPayments = response['pendingPayments'];
      if (debts is! List ||
          availableCredit is! num ||
          pendingPayments is! List) {
        throw const FormatException(
          'Resposta inválida ao consultar as taxas do motorista.',
        );
      }

      var outstandingCents = 0;
      for (final rawDebt in debts) {
        if (rawDebt is! Map || rawDebt['amountCents'] is! num) {
          throw const FormatException(
            'Resposta inválida ao consultar as taxas do motorista.',
          );
        }
        outstandingCents += (rawDebt['amountCents'] as num).toInt();
      }
      final pendingPayment = pendingPayments
          .whereType<Map>()
          .map(Map<String, dynamic>.from)
          .where((payment) => payment['paymentType'] == 'DRIVER_PLATFORM_FEE')
          .firstOrNull;

      if (!mounted) return;
      setState(() {
        _outstandingCents = outstandingCents;
        _availableCreditCents = availableCredit.toInt();
        _pendingPayment = pendingPayment;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<int?> _requestPaymentAmount() async {
    var amountText = formatRideDebtAmount(_outstandingCents);
    String? errorText;
    var amountCents = _outstandingCents;
    return showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) {
          final isCredit = amountCents > _outstandingCents;
          return AlertDialog(
            title: const Text('Pagar taxa da plataforma'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextFormField(
                    key: const ValueKey('driver-ride-debt-amount'),
                    initialValue: amountText,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9,]')),
                      LengthLimitingTextInputFormatter(12),
                    ],
                    decoration: InputDecoration(
                      labelText: 'Valor em reais',
                      hintText: '0,00',
                      prefixText: 'R\$ ',
                      errorText: errorText,
                    ),
                    onChanged: (value) {
                      amountText = value;
                      amountCents = _parseAmountCents(value) ?? 0;
                      setDialogState(() => errorText = null);
                    },
                  ),
                  const SizedBox(height: AppAppearance.spacing8),
                  Text(
                    isCredit
                        ? 'O valor acima da taxa ficará como crédito para suas próximas taxas.'
                        : 'Você pode pagar uma parte ou o total da taxa pendente.',
                    style: Theme.of(dialogContext).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                key: const ValueKey('driver-ride-debt-confirm-amount'),
                onPressed: () {
                  final parsedAmount = _parseAmountCents(amountText);
                  if (parsedAmount == null ||
                      parsedAmount <= 0 ||
                      parsedAmount > 100000000) {
                    setDialogState(
                      () => errorText = 'Informe um valor válido em reais.',
                    );
                    return;
                  }
                  Navigator.pop(dialogContext, parsedAmount);
                },
                child: const Text('Gerar Pix'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _payOrResume() async {
    final existingPayment = _pendingPayment;
    if (existingPayment != null) {
      await _showPayment(existingPayment);
      return;
    }
    if (_outstandingCents <= 0) return;

    final amountCents = await _requestPaymentAmount();
    if (!mounted || amountCents == null) return;
    setState(() => _paying = true);
    try {
      final response = await widget.service.createRideDebtPixPayment(
        amountCents: amountCents,
        idempotencyKey:
            'ride-debt-driver:${DateTime.now().microsecondsSinceEpoch}',
      );
      final payment = response['payment'];
      if (payment is! Map) {
        throw const FormatException('Resposta inválida ao gerar o Pix.');
      }
      final paymentData = Map<String, dynamic>.from(payment);
      if (mounted) setState(() => _pendingPayment = paymentData);
      await _showPayment(paymentData);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(error.toString().replaceFirst('Exception: ', '')),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _paying = false);
    }
  }

  Future<void> _showPayment(Map<String, dynamic> payment) async {
    await showRideDebtPixPaymentDialog(
      context: context,
      service: widget.service,
      initialPayment: payment,
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(AppAppearance.spacing16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.receipt_long_rounded),
                const SizedBox(width: AppAppearance.spacing8),
                Expanded(
                  child: Text(
                    'Taxas da plataforma',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: AppAppearance.fontWeightBold,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Atualizar taxas',
                  onPressed: _loading ? null : _load,
                  icon: const Icon(Icons.refresh),
                ),
              ],
            ),
            if (_loading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(AppAppearance.spacing12),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_error != null)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(_error!),
                  TextButton(
                    onPressed: _load,
                    child: const Text('Tentar novamente'),
                  ),
                ],
              )
            else ...[
              if (_outstandingCents > 0) ...[
                Text(
                  'Pendente: R\$ ${formatRideDebtAmount(_outstandingCents)}',
                  style: theme.textTheme.titleMedium,
                ),
                const SizedBox(height: AppAppearance.spacing4),
                Text(
                  'Pague uma parte ou o total via Pix. Qualquer excedente ficará como crédito.',
                  style: theme.textTheme.bodySmall,
                ),
              ] else
                const Text('Você não tem taxas pendentes.'),
              if (_availableCreditCents > 0) ...[
                const SizedBox(height: AppAppearance.spacing8),
                Text(
                  'Crédito disponível: R\$ ${formatRideDebtAmount(_availableCreditCents)}',
                ),
              ],
              if (_pendingPayment != null) ...[
                const SizedBox(height: AppAppearance.spacing8),
                const Text('Você tem um Pix pendente para esta taxa.'),
              ],
              if (_pendingPayment != null || _outstandingCents > 0) ...[
                const SizedBox(height: AppAppearance.spacing12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _paying || _loading ? null : _payOrResume,
                    icon: _paying
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.pix_rounded),
                    label: Text(
                      _pendingPayment != null
                          ? 'Continuar Pix pendente'
                          : 'Pagar com Pix',
                    ),
                    style: AppAppearance.filledButtonStyle(
                      minimumSize: const Size.fromHeight(
                        AppAppearance.buttonHeight,
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

int? _parseAmountCents(String input) {
  final parts = input.trim().split(',');
  if (parts.length > 2 || parts.first.isEmpty) return null;
  if (parts.length == 2 && parts[1].length > 2) return null;
  final wholeReais = int.tryParse(parts.first);
  final cents = parts.length == 2 ? int.tryParse(parts[1].padRight(2, '0')) : 0;
  if (wholeReais == null || cents == null) return null;
  return wholeReais * 100 + cents;
}
