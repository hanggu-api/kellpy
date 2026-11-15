import 'package:flutter/material.dart';

import '../theme/app_appearance.dart';
import '../utils/brazilian_currency_input_formatter.dart';
import 'app_ui/app_button.dart';
import 'app_ui/app_text_field.dart';

class CashTenderedDialog extends StatefulWidget {
  const CashTenderedDialog({super.key, required this.fareLabel});

  final String fareLabel;

  @override
  State<CashTenderedDialog> createState() => _CashTenderedDialogState();
}

class _CashTenderedDialogState extends State<CashTenderedDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _confirm() {
    final amount = double.tryParse(
      _controller.text.trim().replaceAll('.', '').replaceAll(',', '.'),
    );
    if (amount == null || !amount.isFinite || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Informe um valor de nota válido.')),
      );
      return;
    }
    Navigator.pop(context, amount);
  }

  @override
  Widget build(BuildContext context) => Dialog.fullscreen(
    backgroundColor: AppAppearance.paletteWhite,
    child: Scaffold(
      backgroundColor: AppAppearance.paletteWhite,
      resizeToAvoidBottomInset: true,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(
            AppAppearance.spacing24,
            AppAppearance.spacing16,
            AppAppearance.spacing24,
            AppAppearance.spacing12,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Receber pagamento em dinheiro',
                      style: TextStyle(
                        fontSize: AppAppearance.fontSizeDisplay,
                        fontWeight: AppAppearance.fontWeightBold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Fechar',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              Expanded(
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const SizedBox(height: AppAppearance.layoutSize24),
                      Text(
                        'Valor da corrida: ${widget.fareLabel}',
                        style: const TextStyle(
                          fontSize: AppAppearance.fontSizeBodyLarge,
                        ),
                      ),
                      const SizedBox(height: AppAppearance.layoutSize16),
                      AppTextField(
                        controller: _controller,
                        autofocus: true,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: const [
                          BrazilianCurrencyInputFormatter(),
                        ],
                        style: const TextStyle(
                          fontSize: AppAppearance.fontSizeDisplaySmall,
                        ),
                        labelText: 'Valor da nota recebida',
                        prefixText: 'R\$ ',
                      ),
                      const SizedBox(height: AppAppearance.layoutSize12),
                      const Text(
                        'Se houver troco, o app calcula o valor. Devolva o troco ao passageiro por Pix.',
                        style: TextStyle(fontSize: AppAppearance.fontSizeBody),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  AppButton(
                    label: 'Voltar',
                    variant: AppButtonVariant.text,
                    onPressed: () => Navigator.pop(context),
                  ),
                  const SizedBox(width: AppAppearance.layoutSize8),
                  Expanded(
                    child: AppButton(
                      label: 'Confirmar recebimento',
                      expand: true,
                      onPressed: _confirm,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
