import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../providers/service_provider.dart';

Future<void> showRideDebtPixPaymentDialog({
  required BuildContext context,
  required ServiceProvider service,
  required Map<String, dynamic> initialPayment,
}) async {
  final rootMessenger = ScaffoldMessenger.of(context);
  var payment = initialPayment;
  var refreshing = false;

  await showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) {
        final paymentId = payment['id'] as String?;
        final qrCode = payment['qrCode'] as String?;
        final encodedQr = payment['qrCodeBase64'] as String?;
        Widget qrImage = const Icon(Icons.qr_code_2_rounded, size: 180);
        if (encodedQr != null && encodedQr.isNotEmpty) {
          try {
            final base64Data = encodedQr.contains(',')
                ? encodedQr.substring(encodedQr.indexOf(',') + 1)
                : encodedQr;
            qrImage = Image.memory(
              base64Decode(base64Data),
              width: 200,
              height: 200,
              fit: BoxFit.contain,
              errorBuilder: (_, _, _) =>
                  const Icon(Icons.qr_code_2_rounded, size: 180),
            );
          } on FormatException {
            qrImage = const Icon(Icons.qr_code_2_rounded, size: 180);
          }
        }

        Future<void> refreshPayment() async {
          if (paymentId == null) return;
          setDialogState(() => refreshing = true);
          try {
            final response = await service.getRideDebtPayment(paymentId);
            final updated = response['payment'];
            if (updated is! Map) {
              throw const FormatException(
                'Resposta inválida ao consultar o pagamento Pix.',
              );
            }
            if (!dialogContext.mounted) return;
            payment = Map<String, dynamic>.from(updated);
            setDialogState(() => refreshing = false);
            if (payment['status'] == 'PAID') {
              Navigator.pop(dialogContext);
              if (rootMessenger.mounted) {
                rootMessenger.showSnackBar(
                  const SnackBar(content: Text('Pagamento Pix confirmado.')),
                );
              }
            }
          } catch (error) {
            if (!dialogContext.mounted) return;
            setDialogState(() => refreshing = false);
            if (rootMessenger.mounted) {
              rootMessenger.showSnackBar(
                SnackBar(
                  content: Text(
                    error.toString().replaceFirst('Exception: ', ''),
                  ),
                ),
              );
            }
          }
        }

        final status = payment['status'] as String? ?? 'PROCESSING';
        return AlertDialog(
          title: Text(
            status == 'PAID' ? 'Pagamento confirmado' : 'Pague com Pix',
          ),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'Valor: R\$ ${formatRideDebtAmount(payment['amountCents'])}',
                  style: Theme.of(dialogContext).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                qrImage,
                if (qrCode == null || qrCode.isEmpty)
                  const Text('O código Pix ainda está sendo preparado.'),
                if (qrCode != null && qrCode.isNotEmpty)
                  SelectableText(
                    qrCode,
                    maxLines: 3,
                    textAlign: TextAlign.center,
                  ),
                const SizedBox(height: 8),
                Text('Status: ${rideDebtPaymentStatusLabel(status)}'),
              ],
            ),
          ),
          actions: [
            if (qrCode != null && qrCode.isNotEmpty)
              TextButton(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: qrCode));
                  if (dialogContext.mounted && rootMessenger.mounted) {
                    rootMessenger.showSnackBar(
                      const SnackBar(content: Text('Código Pix copiado.')),
                    );
                  }
                },
                child: const Text('Copiar Pix'),
              ),
            TextButton(
              onPressed: refreshing ? null : () => unawaited(refreshPayment()),
              child: Text(refreshing ? 'Consultando...' : 'Atualizar status'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Fechar'),
            ),
          ],
        );
      },
    ),
  );
}

String formatRideDebtAmount(dynamic amountCents) {
  final cents = amountCents is num
      ? amountCents.toInt()
      : int.tryParse(amountCents?.toString() ?? '') ?? 0;
  return (cents / 100).toStringAsFixed(2).replaceAll('.', ',');
}

String rideDebtPaymentStatusLabel(String status) => switch (status) {
  'PAID' => 'Pago',
  'FAILED' => 'Falhou',
  'REFUNDED' => 'Estornado',
  'PENDING' => 'Aguardando pagamento',
  _ => 'Em processamento',
};
