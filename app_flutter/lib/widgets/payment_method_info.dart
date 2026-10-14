import 'package:flutter/material.dart';

class PaymentMethodInfo extends StatelessWidget {
  const PaymentMethodInfo({super.key, required this.method});

  final String method;

  String get _label => switch (method) {
    'CARD' => 'Cartão de crédito com motorista',
    'CASH' => 'Dinheiro direto com motorista',
    'PIX' => 'Pix',
    'MP_CHECKOUT' => 'Cartão online',
    'PAGBANK_PIX' => 'Pix online pelo PagBank',
    'PAGBANK_CARD' => 'Cartão online pelo PagBank',
    'DIRECT' => 'Pagamento direto',
    _ => method,
  };

  Widget _buildIcon() {
    if (method == 'CARD') {
      return const PaymentMachineIcon(color: Color(0xFF1565C0));
    }
    final icon = switch (method) {
      'MP_CHECKOUT' => Icons.credit_card_rounded,
      'PAGBANK_CARD' => Icons.credit_card_rounded,
      'CASH' => Icons.payments_rounded,
      'PAGBANK_PIX' => Icons.pix_rounded,
      'PIX' => Icons.pix_rounded,
      _ => Icons.account_balance_wallet_rounded,
    };
    return Icon(icon, color: const Color(0xFF1565C0));
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F4FA),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          _buildIcon(),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Forma de pagamento',
                  style: TextStyle(fontSize: 11, color: Colors.black54),
                ),
                Text(
                  _label,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                    color: Colors.black,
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
  const PaymentMachineIcon({super.key, required this.color, this.size = 24});

  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/icon/maquina.png',
    key: const ValueKey('payment-machine-icon'),
    width: size,
    height: size,
    fit: BoxFit.contain,
    color: color,
    semanticLabel: 'Maquininha de cartão',
  );
}
