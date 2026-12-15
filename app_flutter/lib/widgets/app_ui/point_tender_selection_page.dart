import 'package:flutter/material.dart';

import 'app_dialog.dart';
import 'package:flowai/theme/app_appearance.dart';

Future<String?> showPointTenderSelectionPage({required BuildContext context}) =>
    showAppFullscreenModal<String>(
      context: context,
      builder: (_) => const PointTenderSelectionPage(),
    );

class PointTenderSelectionPage extends StatelessWidget {
  const PointTenderSelectionPage({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AppBar(
          title: const Text('Como o cliente vai pagar?'),
          leading: IconButton(
            tooltip: 'Voltar',
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.arrow_back),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Confirme com o cliente e escolha a forma de pagamento '
                  'antes de enviar a cobrança para a maquininha.',
                  style: theme.textTheme.bodyLarge,
                ),
                const SizedBox(height: 24),
                _TenderOption(
                  tender: 'PIX',
                  title: 'Pix',
                  description: 'O cliente paga pelo QR Code na maquininha.',
                  icon: Icons.qr_code_2_rounded,
                ),
                const SizedBox(height: 12),
                _TenderOption(
                  tender: 'DEBIT',
                  title: 'Cartão de débito',
                  description: 'O cliente aproxima ou insere o cartão.',
                  icon: Icons.credit_card_rounded,
                ),
                const SizedBox(height: 12),
                _TenderOption(
                  tender: 'CREDIT',
                  title: 'Cartão de crédito',
                  description: 'O cliente aproxima ou insere o cartão.',
                  icon: Icons.credit_card_rounded,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _TenderOption extends StatelessWidget {
  const _TenderOption({
    required this.tender,
    required this.title,
    required this.description,
    required this.icon,
  });

  final String tender;
  final String title;
  final String description;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      onTap: () => Navigator.of(context).pop(tender),
      borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 18),
        child: Row(
          children: [
            Icon(icon, size: 28),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 4),
                  Text(
                    description,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded),
          ],
        ),
      ),
    ),
  );
}
