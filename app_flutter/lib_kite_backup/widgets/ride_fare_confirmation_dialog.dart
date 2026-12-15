import 'package:flutter/material.dart';
import '../theme/app_appearance.dart';

class RideFareConfirmationDialog extends StatelessWidget {
  const RideFareConfirmationDialog({
    super.key,
    required this.baseFare,
    required this.amount,
    required this.cancellationFee,
    required this.cardBalance,
    required this.balancesIncluded,
  });

  final String baseFare;
  final String amount;
  final String? cancellationFee;
  final String? cardBalance;
  final bool balancesIncluded;

  @override
  Widget build(BuildContext context) {
    return Dialog.fullscreen(
      backgroundColor: AppAppearance.background,
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppAppearance.spacing24,
                AppAppearance.spacing24,
                AppAppearance.spacing24,
                AppAppearance.spacing12,
              ),
              child: Text(
                'Confirme o valor da corrida',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  AppAppearance.spacing24,
                  AppAppearance.spacing8,
                  AppAppearance.spacing24,
                  AppAppearance.spacing16,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _FareLine('Tarifa fixa da viagem', baseFare),
                    if (cancellationFee != null)
                      _FareLine(
                        'Saldo anterior de cancelamento',
                        cancellationFee!,
                      ),
                    if (cardBalance != null)
                      _FareLine(
                        'Saldo anterior de corrida no cartão',
                        cardBalance!,
                      ),
                    if ((cancellationFee != null || cardBalance != null) &&
                        !balancesIncluded)
                      const Padding(
                        padding: EdgeInsets.only(top: AppAppearance.spacing6),
                        child: Text(
                          'Os saldos anteriores não estão incluídos neste total.',
                          style: TextStyle(
                            fontSize: AppAppearance.fontSizeCaption,
                          ),
                        ),
                      ),
                    const Divider(height: AppAppearance.spacing24),
                    _FareLine('Total desta solicitação', amount),
                    const SizedBox(height: AppAppearance.spacing16),
                    const Text(
                      'Depois de confirmar, desvios, paradas, mudanças de '
                      'destino e tempo de espera não aumentam a tarifa.',
                      style: TextStyle(fontSize: AppAppearance.fontSizeBody),
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppAppearance.spacing24,
                AppAppearance.spacing8,
                AppAppearance.spacing24,
                AppAppearance.spacing20,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => Navigator.of(context).pop(false),
                      child: const Text('Voltar'),
                    ),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.of(context).pop(true),
                    style: AppAppearance.rideFareConfirmButtonStyle(),
                    child: const Text('Confirmar valor'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _FareLine extends StatelessWidget {
  const _FareLine(this.label, this.amount);

  final String label;
  final String amount;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: AppAppearance.rideFareLineVerticalPadding,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(label)),
          const SizedBox(width: AppAppearance.spacing12),
          Text(
            amount,
            style: const TextStyle(fontWeight: AppAppearance.fontWeightBold),
          ),
        ],
      ),
    );
  }
}
