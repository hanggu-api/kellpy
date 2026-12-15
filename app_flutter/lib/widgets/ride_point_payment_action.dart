import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';
import 'payment_method_info.dart';

enum RidePointPaymentChoice { debit, cash }

class RidePointPaymentAction extends StatelessWidget {
  const RidePointPaymentAction({
    super.key,
    required this.status,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.pointTender,
    required this.chargeSent,
    required this.pointCashFallbackStatus,
    required this.busy,
    required this.onActivate,
    required this.onChangePaymentMethod,
  });

  final String status;
  final String paymentMethod;
  final String paymentStatus;
  final String pointTender;
  final bool chargeSent;
  final String? pointCashFallbackStatus;
  final bool busy;
  final VoidCallback onActivate;
  final ValueChanged<RidePointPaymentChoice> onChangePaymentMethod;

  Future<void> _showPaymentMethodOptions(BuildContext context) async {
    final choice = await showModalBottomSheet<RidePointPaymentChoice>(
      context: context,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppAppearance.spacing16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Trocar meio de pagamento',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: AppAppearance.spacing8),
              const Text(
                'O motorista escolhe o novo meio. Se houver uma cobrança Point pendente, ela será cancelada antes da troca. Uma cobrança já aprovada não pode ser trocada.',
                style: TextStyle(
                  color: AppAppearance.ink,
                  fontSize: AppAppearance.fontSizeSmall,
                ),
              ),
              const SizedBox(height: AppAppearance.spacing16),
              OutlinedButton.icon(
                key: const ValueKey('ride-point-change-to-debit'),
                onPressed: () =>
                    Navigator.of(context).pop(RidePointPaymentChoice.debit),
                style: AppAppearance.outlinedButtonStyle(
                  minimumSize: const Size.fromHeight(
                    AppAppearance.controlTouchTarget,
                  ),
                ),
                icon: const Icon(Icons.credit_card_rounded),
                label: const Text('Débito na maquininha Point'),
              ),
              const SizedBox(height: AppAppearance.spacing8),
              OutlinedButton.icon(
                key: const ValueKey('ride-point-change-to-cash'),
                onPressed: () =>
                    Navigator.of(context).pop(RidePointPaymentChoice.cash),
                style: AppAppearance.outlinedButtonStyle(
                  minimumSize: const Size.fromHeight(
                    AppAppearance.controlTouchTarget,
                  ),
                ),
                icon: const Icon(Icons.payments_outlined),
                label: const Text('Dinheiro'),
              ),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Voltar'),
              ),
            ],
          ),
        ),
      ),
    );
    if (choice != null) onChangePaymentMethod(choice);
  }

  @override
  Widget build(BuildContext context) {
    if (status != 'IN_PROGRESS' ||
        paymentMethod != 'MERCADOPAGO_POINT' ||
        paymentStatus == 'PAID' ||
        paymentStatus == 'REFUNDED') {
      return const SizedBox.shrink();
    }

    final switchingPayment = pointCashFallbackStatus == 'PROCESSING';
    final previousFallbackFailed = pointCashFallbackStatus == 'DECLINED';
    final tenderLabel = switch (pointTender) {
      'DEBIT' => 'Débito',
      'CREDIT' => 'Crédito',
      _ => 'Pix',
    };
    final paymentMessage = switchingPayment
        ? 'Confirmando a cobrança Point antes de trocar o meio de pagamento.'
        : previousFallbackFailed
        ? 'A troca não foi concluída. O pagamento continua pela Point.'
        : paymentStatus == 'FAILED'
        ? 'Não foi possível concluir a cobrança Point. Verifique a maquininha e tente novamente.'
        : chargeSent
        ? 'Cobrança enviada à maquininha. Aguarde o pagamento do passageiro.'
        : '$tenderLabel selecionado. Enviando automaticamente para a maquininha Point.';

    return Container(
      key: const ValueKey('ride-point-payment-action'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: AppAppearance.spacing12),
      padding: const EdgeInsets.all(AppAppearance.spacing12),
      decoration: BoxDecoration(
        color: AppAppearance.surfaceHigh,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        border: Border.all(color: AppAppearance.inputBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            paymentMessage,
            style: const TextStyle(
              color: AppAppearance.ink,
              fontSize: AppAppearance.fontSizeSmall,
            ),
          ),
          if (!switchingPayment && paymentStatus == 'FAILED') ...[
            const SizedBox(height: AppAppearance.spacing8),
            FilledButton.icon(
              onPressed: busy ? null : onActivate,
              style: AppAppearance.filledButtonStyle(
                minimumSize: const Size.fromHeight(
                  AppAppearance.controlTouchTarget,
                ),
              ),
              icon: PaymentMachineIcon(
                color: Theme.of(context).colorScheme.onPrimary,
              ),
              label: Text(
                busy
                    ? 'Enviando cobrança...'
                    : paymentStatus == 'FAILED'
                    ? 'Tentar $tenderLabel novamente'
                    : 'Ativar $tenderLabel na maquininha',
              ),
            ),
          ],
          if (!switchingPayment &&
              pointCashFallbackStatus != 'BLOCKED' &&
              pointCashFallbackStatus != 'ACCEPTED') ...[
            const SizedBox(height: AppAppearance.spacing8),
            OutlinedButton.icon(
              key: const ValueKey('ride-point-change-payment-method'),
              onPressed: busy
                  ? null
                  : () => _showPaymentMethodOptions(context),
              style: AppAppearance.outlinedButtonStyle(
                minimumSize: const Size.fromHeight(
                  AppAppearance.controlTouchTarget,
                ),
              ),
              icon: const Icon(Icons.swap_horiz_rounded),
              label: const Text('Trocar meio de pagamento'),
            ),
          ],
        ],
      ),
    );
  }
}
