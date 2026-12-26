import 'package:flutter/material.dart';

import '../models/service_model.dart';
import '../theme/app_appearance.dart';
import 'app_ui/app_dialog.dart';

enum RideCancellationChoice { payNow, payLater, cancelWithoutFee }

class RideCancellationQuote {
  const RideCancellationQuote(this.amountCents);

  final int? amountCents;

  bool get isKnown => amountCents != null;

  String get label {
    final cents = amountCents;
    if (cents == null) {
      return 'Não foi possível confirmar a taxa de cancelamento. '
          'Aguarde a atualização da viagem antes de cancelar.';
    }
    return 'Taxa de cancelamento: R\$ '
        '${(cents ~/ 100).toString()},${(cents % 100).toString().padLeft(2, '0')}';
  }
}

RideCancellationQuote rideCancellationQuoteFor(
  ServiceRequest? request, {
  String? status,
}) {
  const feeStatuses = {'ACCEPTED', 'MISSED_PICKUP', 'ARRIVED'};
  final currentStatus = request?.status ?? status;
  if (request == null) {
    return RideCancellationQuote(
      feeStatuses.contains(currentStatus) ? null : 0,
    );
  }
  if (request.paymentStatus == 'PAID') return const RideCancellationQuote(0);

  final feeLabel = request.cancellationFeeLabel;
  if (feeLabel == 'Cancelamento grátis') {
    return const RideCancellationQuote(0);
  }
  if (feeLabel == 'Taxa de cancelamento') {
    final fee = request.cancellationFeePreview;
    if (fee != null) {
      return RideCancellationQuote((fee * 100).round());
    }
  }
  if (feeStatuses.contains(currentStatus)) {
    return const RideCancellationQuote(null);
  }
  return const RideCancellationQuote(0);
}

Future<RideCancellationChoice?> showRideCancellationDialog({
  required BuildContext context,
  required ServiceRequest? request,
  String? status,
}) {
  final quote = rideCancellationQuoteFor(request, status: status);
  return showAppFullscreenModal<RideCancellationChoice>(
    context: context,
    builder: (context) => _RideCancellationDialog(quote: quote),
  );
}

class _RideCancellationDialog extends StatelessWidget {
  const _RideCancellationDialog({required this.quote});

  final RideCancellationQuote quote;

  @override
  Widget build(BuildContext context) {
    final amountCents = quote.amountCents;
    final isUnknown = amountCents == null;
    final hasFee = amountCents != null && amountCents > 0;

    return AlertDialog(
      backgroundColor: AppAppearance.surface,
      insetPadding: const EdgeInsets.symmetric(vertical: 24),
      title: const Text('Cancelar corrida?'),
      content: Text(quote.label),
      actionsPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      actions: [
        SizedBox(
          width: double.infinity,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hasFee)
                Row(
                  children: [
                    Expanded(
                      child: _actionButton(
                        context,
                        label: 'Pagar taxa agora',
                        key: const ValueKey('ride-cancellation-pay-now'),
                        color: AppAppearance.ridePaymentGreen,
                        choice: RideCancellationChoice.payNow,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _actionButton(
                        context,
                        label: 'Cancelar e pagar depois',
                        key: const ValueKey('ride-cancellation-pay-later'),
                        color: AppAppearance.foodPrimary,
                        choice: RideCancellationChoice.payLater,
                      ),
                    ),
                  ],
                )
              else if (!isUnknown)
                _actionButton(
                  context,
                  label: 'Cancelar corrida',
                  key: const ValueKey('ride-cancellation-cancel-free'),
                  color: AppAppearance.foodPrimary,
                  choice: RideCancellationChoice.cancelWithoutFee,
                ),
              const SizedBox(height: 8),
              _backButton(context),
            ],
          ),
        ),
      ],
    );
  }

  Widget _actionButton(
    BuildContext context, {
    required String label,
    required Key key,
    required Color color,
    required RideCancellationChoice choice,
  }) => SizedBox(
    height: 64,
    child: FilledButton(
      key: key,
      onPressed: () => Navigator.of(context).pop(choice),
      style: AppAppearance.rideCancellationConfirmButtonStyle(
        backgroundColor: color,
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: const TextStyle(
          fontSize: AppAppearance.fontSizeBodyLarge,
          fontWeight: AppAppearance.fontWeightBold,
        ),
      ),
    ),
  );

  Widget _backButton(BuildContext context) {
    return TextButton(
      key: const ValueKey('ride-cancellation-back'),
      onPressed: () => Navigator.of(context).pop(),
      style: AppAppearance.rideCancellationDismissButtonStyle(),
      child: const Text(
        'Voltar sem cancelar',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: AppAppearance.fontSizeBodyLarge,
          fontWeight: AppAppearance.fontWeightBold,
        ),
      ),
    );
  }
}
