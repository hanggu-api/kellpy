import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';
import 'remote_asset_image.dart';

class PaymentMethodInfo extends StatelessWidget {
  const PaymentMethodInfo({
    super.key,
    required this.method,
    this.pointTender = 'PIX',
  });

  final String method;
  final String pointTender;

  static String labelFor(String method, {String pointTender = 'PIX'}) =>
      switch (method) {
        'CARD' => 'Cartão',
        'MERCADOPAGO_CARD' => 'Cartão',
        'CASH' => 'Dinheiro direto com motorista',
        'MERCADOPAGO_POINT' => switch (pointTender) {
          'PIX' => 'Pix na maquininha Point',
          'DEBIT' => 'Débito na maquininha Point',
          'CREDIT' => 'Crédito na maquininha Point',
          _ => 'Pagamento na maquininha Point',
        },
        'PIX' => 'Pix',
        'DIRECT' => 'Pagamento direto',
        _ => method,
      };

  static String compactLabelFor(String method, {String pointTender = 'PIX'}) =>
      switch (method) {
        'CARD' || 'MERCADOPAGO_CARD' => 'Cartão',
        'CASH' || 'DIRECT' => 'Dinheiro',
        'MERCADOPAGO_POINT' => pointTender == 'PIX' ? 'Pix' : 'Cartão',
        'PIX' => 'Pix',
        _ => method,
      };

  static String iconAssetPathFor(String method) => method == 'CASH'
      ? 'assets/icon/icone2/016-dinheiro.webp'
      : 'assets/icon/icone2/017-pagamento.webp';

  String get _label => labelFor(method, pointTender: pointTender);

  Widget _buildIcon() {
    if (method == 'MERCADOPAGO_POINT') {
      return const PaymentMachineIcon(color: AppAppearance.primary);
    }
    final icon = switch (method) {
      'CARD' || 'MERCADOPAGO_CARD' => Icons.credit_card_rounded,
      'CASH' => Icons.payments_rounded,
      'PIX' => Icons.pix_rounded,
      _ => Icons.account_balance_wallet_rounded,
    };
    return Icon(icon, color: AppAppearance.primary);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: AppAppearance.surface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
      ),
      child: Row(
        children: [
          _buildIcon(),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _label,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeBody,
                    fontWeight: AppAppearance.fontWeightExtraBold,
                    color: AppAppearance.paletteBlack,
                  ),
                ),
                if (method == 'MERCADOPAGO_POINT')
                  const Text(
                    'R\$ 0,50 da corrida vão para a plataforma, sem cobrança extra ao passageiro.',
                    style: TextStyle(
                      fontSize: AppAppearance.fontSizeCaption,
                      color: AppAppearance.paletteBlack54,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class PaymentMachineIcon extends StatelessWidget {
  const PaymentMachineIcon({
    super.key,
    required this.color,
    this.size = 24,
    this.imageKey,
  });

  final Color color;
  final double size;
  final Key? imageKey;

  @override
  Widget build(BuildContext context) => RemoteAssetImage(
    assetPath: 'assets/icon/icone2/maquina.webp',
    key: imageKey ?? const ValueKey('payment-machine-icon'),
    width: size,
    height: size,
    fit: BoxFit.contain,
    color: color,
    colorBlendMode: BlendMode.srcIn,
    semanticLabel: 'Maquininha de cartão',
  );
}
