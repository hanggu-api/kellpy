import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

class PagBankCardEntryDialog extends StatefulWidget {
  final String publicKey;

  const PagBankCardEntryDialog({super.key, required this.publicKey});

  @override
  State<PagBankCardEntryDialog> createState() => _PagBankCardEntryDialogState();
}

class _PagBankCardEntryDialogState extends State<PagBankCardEntryDialog> {
  late final WebViewController _controller;
  String? _error;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'PagBankCard',
        onMessageReceived: (message) {
          final decoded = jsonDecode(message.message);
          if (decoded is! Map<String, dynamic>) {
            setState(() => _error = 'Resposta de criptografia inválida.');
            return;
          }
          if (decoded['error'] is String) {
            setState(() => _error = decoded['error'] as String);
            return;
          }
          if (decoded['encryptedCard'] is! String ||
              decoded['holderName'] is! String ||
              decoded['taxId'] is! String) {
            setState(() => _error = 'Não foi possível proteger os dados.');
            return;
          }
          Navigator.of(context).pop(decoded);
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (_) => NavigationDecision.prevent,
          onWebResourceError: (error) {
            if (mounted) {
              setState(
                () => _error =
                    'Não foi possível carregar a criptografia segura do PagBank.',
              );
            }
          },
        ),
      )
      ..loadHtmlString(_cardFormHtml(widget.publicKey));
  }

  String _cardFormHtml(String publicKey) {
    final encodedPublicKey = jsonEncode(publicKey);
    return '''
<!doctype html>
<html lang="pt-BR">
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta charset="utf-8">
  <style>
    body { font: 16px sans-serif; color: #172033; margin: 16px; }
    label { display: block; font-weight: 600; margin: 12px 0 5px; }
    input { box-sizing: border-box; width: 100%; padding: 12px; border: 1px solid #cbd2df; border-radius: 8px; font-size: 16px; }
    button { margin-top: 18px; width: 100%; padding: 14px; border: 0; border-radius: 8px; background: #1769aa; color: white; font-weight: 700; font-size: 16px; }
    #error { color: #b42318; min-height: 20px; }
  </style>
  <script src="https://assets.pagseguro.com.br/checkout-sdk-js/rc/dist/browser/pagseguro.min.js"></script>
</head>
<body>
  <form id="card-form">
    <label for="holder">Nome no cartão</label>
    <input id="holder" autocomplete="cc-name" maxlength="100" required>
    <label for="number">Número do cartão</label>
    <input id="number" inputmode="numeric" autocomplete="cc-number" maxlength="23" required>
    <label for="tax-id">CPF do titular</label>
    <input id="tax-id" inputmode="numeric" autocomplete="off" maxlength="14" required>
    <label for="expiry">Validade (MM/AAAA)</label>
    <input id="expiry" inputmode="numeric" autocomplete="cc-exp" maxlength="7" placeholder="MM/AAAA" required>
    <label for="security-code">Código de segurança</label>
    <input id="security-code" inputmode="numeric" autocomplete="cc-csc" maxlength="4" required>
    <div id="error" role="alert"></div>
    <button type="submit">Proteger e salvar cartão</button>
  </form>
  <script>
    const publicKey = $encodedPublicKey;
    document.getElementById('card-form').addEventListener('submit', (event) => {
      event.preventDefault();
      const holderName = document.getElementById('holder').value.trim();
      const taxId = document.getElementById('tax-id').value.replace(/\\D/g, '');
      const expiry = document.getElementById('expiry').value.trim().split('/');
      const number = document.getElementById('number').value.replace(/\\D/g, '');
      const securityCode = document.getElementById('security-code').value.trim();
      if (typeof PagSeguro === 'undefined') {
        PagBankCard.postMessage(JSON.stringify({error: 'SDK PagBank indisponível. Verifique a conexão.'}));
        return;
      }
      const result = PagSeguro.encryptCard({
        publicKey,
        holder: holderName,
        number,
        expMonth: expiry[0] || '',
        expYear: expiry[1] || '',
        securityCode
      });
      if (result.hasErrors) {
        const messages = (result.errors || []).map((item) => item.message).join('; ');
        PagBankCard.postMessage(JSON.stringify({error: messages || 'Confira os dados do cartão.'}));
        return;
      }
      if (taxId.length !== 11) {
        PagBankCard.postMessage(JSON.stringify({error: 'Informe um CPF válido.'}));
        return;
      }
      PagBankCard.postMessage(JSON.stringify({
        encryptedCard: result.encryptedCard,
        holderName,
        taxId
      }));
      document.getElementById('number').value = '';
      document.getElementById('security-code').value = '';
    });
  </script>
</body>
</html>
''';
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Adicionar cartão PagBank'),
      content: SizedBox(
        width: 460,
        height: 520,
        child: Column(
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  _error!,
                  style: const TextStyle(color: Colors.red),
                ),
              ),
            Expanded(child: WebViewWidget(controller: _controller)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
      ],
    );
  }
}
