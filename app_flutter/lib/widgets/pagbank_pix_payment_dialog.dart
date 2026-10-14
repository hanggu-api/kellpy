import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PagBankPixPaymentDialog extends StatefulWidget {
  const PagBankPixPaymentDialog({
    super.key,
    required this.qrCode,
    required this.amount,
    required this.checkStatus,
    this.qrCodeImageUrl,
    this.expiresAt,
  });

  final String qrCode;
  final double amount;
  final Future<String> Function() checkStatus;
  final String? qrCodeImageUrl;
  final DateTime? expiresAt;

  @override
  State<PagBankPixPaymentDialog> createState() =>
      _PagBankPixPaymentDialogState();
}

class _PagBankPixPaymentDialogState extends State<PagBankPixPaymentDialog>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _checking = false;
  String _message = 'Aguardando confirmação do Pix…';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _timer = Timer.periodic(const Duration(seconds: 4), (_) => _checkPayment());
    _checkPayment();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkPayment();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _checkPayment() async {
    if (_checking) return;
    _checking = true;
    try {
      final status = await widget.checkStatus();
      if (!mounted) return;
      if (status == 'PAID') {
        _timer?.cancel();
        Navigator.of(context).pop(true);
      } else if (status == 'FAILED') {
        _timer?.cancel();
        setState(
          () => _message =
              'O pagamento não foi concluído. Feche para tentar novamente.',
        );
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _message =
              'Não foi possível consultar agora. Tentaremos novamente.',
        );
      }
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final expiresAt = widget.expiresAt;
    return AlertDialog(
      title: const Row(
        children: [
          Icon(Icons.pix_rounded, color: Color(0xFF32BCAD)),
          SizedBox(width: 8),
          Text('Pagamento Pix'),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Valor total: R\$ ${widget.amount.toStringAsFixed(2)}',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 12),
            if (widget.qrCodeImageUrl case final imageUrl?)
              Image.network(
                imageUrl,
                width: 200,
                height: 200,
                errorBuilder: (_, _, _) => const SizedBox(
                  width: 200,
                  height: 80,
                  child: Icon(Icons.qr_code_2_rounded, size: 64),
                ),
              )
            else
              const Icon(Icons.qr_code_2_rounded, size: 64),
            const SizedBox(height: 8),
            Text(_message, textAlign: TextAlign.center),
            if (expiresAt != null) ...[
              const SizedBox(height: 8),
              Text(
                'Válido até ${expiresAt.toLocal().toString().substring(0, 16)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            const SizedBox(height: 12),
            SelectableText(
              widget.qrCode,
              textAlign: TextAlign.center,
              maxLines: 4,
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: widget.qrCode));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Código Pix copiado.')),
                );
              },
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copiar código Pix'),
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(48),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Fechar'),
        ),
      ],
    );
  }
}
