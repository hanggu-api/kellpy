import 'package:flutter/material.dart';

class PagBankCardPaymentDialog extends StatefulWidget {
  const PagBankCardPaymentDialog({super.key, required this.cards});

  final List<Map<String, dynamic>> cards;

  @override
  State<PagBankCardPaymentDialog> createState() =>
      _PagBankCardPaymentDialogState();
}

class _PagBankCardPaymentDialogState extends State<PagBankCardPaymentDialog> {
  final _formKey = GlobalKey<FormState>();
  final _securityCodeController = TextEditingController();
  late String _selectedCardId;

  @override
  void initState() {
    super.initState();
    final defaultCard = widget.cards.where((card) => card['isDefault'] == true);
    _selectedCardId = defaultCard.isNotEmpty
        ? defaultCard.first['id'] as String
        : widget.cards.first['id'] as String;
  }

  @override
  void dispose() {
    _securityCodeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Pagar com cartão salvo'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _selectedCardId,
              decoration: const InputDecoration(labelText: 'Cartão'),
              items: widget.cards.map((card) {
                final brand = '${card['brand'] ?? 'Cartão'}';
                final last4 = '${card['last4'] ?? ''}';
                return DropdownMenuItem(
                  value: card['id'] as String,
                  child: Text('$brand •••• $last4'),
                );
              }).toList(),
              onChanged: (value) {
                if (value != null) setState(() => _selectedCardId = value);
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _securityCodeController,
              keyboardType: TextInputType.number,
              obscureText: true,
              maxLength: 4,
              decoration: const InputDecoration(
                labelText: 'Código de segurança',
                counterText: '',
              ),
              validator: (value) {
                if (value == null || !RegExp(r'^\d{3,4}$').hasMatch(value)) {
                  return 'Informe o código de 3 ou 4 dígitos';
                }
                return null;
              },
            ),
            const SizedBox(height: 8),
            Text(
              'O código de segurança é enviado apenas nesta cobrança e não fica salvo.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            if (!_formKey.currentState!.validate()) return;
            Navigator.of(context).pop({
              'savedCardId': _selectedCardId,
              'securityCode': _securityCodeController.text,
            });
          },
          child: const Text('Pagar'),
        ),
      ],
    );
  }
}
