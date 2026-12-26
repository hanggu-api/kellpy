import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';

class EarlyDropoffConfirmationCard extends StatelessWidget {
  const EarlyDropoffConfirmationCard({
    super.key,
    required this.fare,
    required this.busy,
    required this.onContinue,
    required this.onConfirm,
    this.errorMessage,
  });

  final double fare;
  final bool busy;
  final VoidCallback onContinue;
  final VoidCallback onConfirm;
  final String? errorMessage;

  @override
  Widget build(BuildContext context) {
    final formattedFare = 'R\$ ${fare.toStringAsFixed(2).replaceAll('.', ',')}';

    return Container(
      key: const ValueKey('early-dropoff-confirmation-card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppAppearance.surface,
        border: Border.all(color: AppAppearance.appearanceColorFFDCE5F4),
        borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Confirmar desembarque antecipado?',
            style: const TextStyle(
              color: AppAppearance.paletteBlack,
              fontSize: AppAppearance.fontSizeTitle,
              fontWeight: AppAppearance.fontWeightBold,
            ),
          ),
          const SizedBox(height: 8),
          Container(
            key: const ValueKey('early-dropoff-fare-notice'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppAppearance.positiveSurface,
              border: Border.all(color: AppAppearance.positive),
              borderRadius: BorderRadius.circular(
                AppAppearance.radiusCardSmall,
              ),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.check_circle_outline_rounded,
                  color: AppAppearance.positive,
                  size: 20,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        const TextSpan(
                          text: 'Ao confirmar, o valor integral de ',
                        ),
                        TextSpan(
                          text: formattedFare,
                          style: const TextStyle(
                            fontWeight: AppAppearance.fontWeightExtraBold,
                          ),
                        ),
                        const TextSpan(text: ' será pago ao motorista.'),
                      ],
                    ),
                    style: const TextStyle(
                      color: AppAppearance.positive,
                      fontSize: AppAppearance.fontSizeBody,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (errorMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              errorMessage!,
              style: const TextStyle(
                color: AppAppearance.appRed,
                fontSize: AppAppearance.fontSizeBody,
              ),
            ),
          ],
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: busy ? null : onContinue,
                  style: AppAppearance.earlyDropoffCancelButtonStyle(),
                  child: const Text(
                    'Continuar viajando',
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FilledButton(
                  onPressed: busy ? null : onConfirm,
                  style: AppAppearance.filledButtonStyle(
                    minimumSize: const Size(0, 56),
                  ),
                  child: busy
                      ? const Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                            SizedBox(width: 8),
                            Flexible(child: Text('Enviando...')),
                          ],
                        )
                      : const Text(
                          'Solicitar desembarque',
                          textAlign: TextAlign.center,
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class EarlyDropoffWaitingCard extends StatelessWidget {
  const EarlyDropoffWaitingCard({super.key});

  @override
  Widget build(BuildContext context) => Container(
    key: const ValueKey('early-dropoff-waiting-card'),
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: AppAppearance.paletteBlack,
      borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
      border: Border.all(color: AppAppearance.paletteBlack),
    ),
    child: const Row(
      children: [
        Icon(Icons.hourglass_top_rounded, color: AppAppearance.paletteWhite),
        SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Aguardando confirmação do motorista',
                style: TextStyle(
                  color: AppAppearance.paletteWhite,
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
              SizedBox(height: 4),
              Text(
                'Você verá a próxima etapa aqui quando ele responder.',
                style: TextStyle(color: AppAppearance.paletteWhite),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
