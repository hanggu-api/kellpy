import 'package:flutter/material.dart';

import 'payment_method_info.dart';

class RidePaymentMethodSelector extends StatelessWidget {
  const RidePaymentMethodSelector({
    super.key,
    required this.selectedMethod,
    required this.onChanged,
    this.busy = false,
    this.includePagBankMethods = false,
  });

  final String selectedMethod;
  final ValueChanged<String> onChanged;
  final bool busy;
  final bool includePagBankMethods;

  @override
  Widget build(BuildContext context) {
    const methods = [
      ('CARD', 'Maquininha'),
      ('PIX', 'Pix'),
      ('CASH', 'Dinheiro'),
    ];
    final availableMethods = includePagBankMethods
        ? const [
            ...methods,
            ('PAGBANK_PIX', 'Pix PagBank'),
            ('PAGBANK_CARD', 'Cartão PagBank'),
          ]
        : methods;
    Widget methodButton(String method, String label) {
      final selected = selectedMethod == method;
      final colorScheme = Theme.of(context).colorScheme;
      return Semantics(
        button: true,
        selected: selected,
        enabled: !busy && !selected,
        label: label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey('payment-method-$method'),
            borderRadius: BorderRadius.circular(8),
            onTap: busy || selected ? null : () => onChanged(method),
            child: Container(
              width: double.infinity,
              height: 48,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: selected ? colorScheme.primary : colorScheme.surface,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(
                  color: selected
                      ? colorScheme.primary
                      : colorScheme.outlineVariant,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (method == 'CARD')
                    PaymentMachineIcon(
                      size: 18,
                      color: selected
                          ? colorScheme.onPrimary
                          : colorScheme.onSurface,
                    )
                  else
                    Icon(
                      method.contains('PIX')
                          ? Icons.pix_rounded
                          : Icons.payments_rounded,
                      size: 18,
                      color: selected
                          ? colorScheme.onPrimary
                          : colorScheme.onSurface,
                    ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label,
                        maxLines: 1,
                        style: TextStyle(
                          color: selected
                              ? colorScheme.onPrimary
                              : colorScheme.onSurface,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Forma de pagamento',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            if (busy)
              const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (includePagBankMethods)
          LayoutBuilder(
            builder: (context, constraints) {
              final width = (constraints.maxWidth - 8) / 2;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final (method, label) in availableMethods)
                    SizedBox(width: width, child: methodButton(method, label)),
                ],
              );
            },
          )
        else
          Row(
            children: [
              for (final (method, label) in availableMethods)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: methodButton(method, label),
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
