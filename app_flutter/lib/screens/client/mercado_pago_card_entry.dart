import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../utils/app_logger.dart';

const _cardFormBaseUrl = 'https://velodireto-passageiro.pages.dev/';

typedef MercadoPagoDiagnosticCallback =
    void Function(String stage, {int? status, String? code});

class MercadoPagoCardEntryDialog extends StatefulWidget {
  final String publicKey;
  final bool forPayment;
  final String? diagnosticRequestId;
  final MercadoPagoDiagnosticCallback? onDiagnostic;

  const MercadoPagoCardEntryDialog({
    super.key,
    required this.publicKey,
    this.forPayment = false,
    this.diagnosticRequestId,
    this.onDiagnostic,
  });

  @override
  State<MercadoPagoCardEntryDialog> createState() =>
      _MercadoPagoCardEntryDialogState();
}

class _MercadoPagoCardEntryDialogState
    extends State<MercadoPagoCardEntryDialog> {
  late final WebViewController _controller;
  String? _error;

  void _logDiagnostic(String stage, {int? status, String? code}) {
    final line =
        'etapa=$stage'
        '${status == null ? '' : ' | HTTP=$status'}'
        '${code == null ? '' : ' | código=$code'}';
    AppLogger.info(
      'MercadoPagoCard',
      '$line'
          '${widget.diagnosticRequestId == null ? '' : ' | referência=${widget.diagnosticRequestId}'}',
    );
    widget.onDiagnostic?.call(stage, status: status, code: code);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _logDiagnostic('formulario_webview_iniciado');
    });
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'MercadoPagoCard',
        onMessageReceived: (message) {
          final dynamic decoded;
          try {
            decoded = jsonDecode(message.message);
          } on FormatException {
            _logDiagnostic('resposta_sdk_invalida');
            if (mounted) {
              setState(() => _error = 'Resposta de tokenização inválida.');
            }
            return;
          }
          if (decoded is! Map<String, dynamic>) {
            _logDiagnostic('resposta_sdk_invalida');
            setState(() => _error = 'Resposta de tokenização inválida.');
            return;
          }
          if (decoded['diagnosticEvent'] is String) {
            _logDiagnostic(
              decoded['diagnosticEvent'] as String,
              code: decoded['code'] is String
                  ? decoded['code'] as String
                  : null,
            );
            if (decoded['diagnosticEvent'] == 'tokenizacao_falhou' &&
                decoded['message'] is String &&
                mounted) {
              setState(() => _error = decoded['message'] as String);
            }
            return;
          }
          if (decoded['error'] is String) {
            _logDiagnostic('tokenizacao_falhou');
            setState(() => _error = decoded['error'] as String);
            return;
          }
          if (decoded['token'] is! String ||
              (decoded['token'] as String).isEmpty) {
            _logDiagnostic('token_nao_retornado');
            setState(() => _error = 'O Mercado Pago não retornou o token.');
            return;
          }
          _logDiagnostic('token_recebido_do_sdk; valor_omitido');
          Navigator.of(context).pop(decoded);
        },
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (_) => NavigationDecision.prevent,
          onPageFinished: (_) {
            _logDiagnostic('formulario_webview_carregado');
          },
          onWebResourceError: (error) {
            _logDiagnostic(
              'webview_recurso_falhou',
              code: 'webview_${error.errorCode}',
            );
            if (mounted) {
              setState(
                () => _error =
                    'Não foi possível carregar a tokenização do Mercado Pago.',
              );
            }
          },
        ),
      )
      ..loadHtmlString(
        _cardFormHtml(widget.publicKey),
        baseUrl: _cardFormBaseUrl,
      );
  }

  String _cardFormHtml(String publicKey) {
    final encodedPublicKey = jsonEncode(publicKey);
    final encodedForPayment = jsonEncode(widget.forPayment);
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
    button:disabled { opacity: .6; }
    #error { color: #b42318; min-height: 20px; }
  </style>
  <script src="https://sdk.mercadopago.com/js/v2"></script>
</head>
<body>
  <form id="card-form">
    <label for="holder">Nome no cartão</label>
    <input id="holder" autocomplete="cc-name" maxlength="100" required>
    <label for="number">Número do cartão</label>
    <input id="number" inputmode="numeric" autocomplete="cc-number" maxlength="23" required>
    <label for="expiry">Validade (MM/AAAA)</label>
    <input id="expiry" inputmode="numeric" autocomplete="cc-exp" maxlength="7" placeholder="MM/AAAA" required>
    <label for="security-code">Código de segurança</label>
    <input id="security-code" inputmode="numeric" autocomplete="cc-csc" maxlength="4" required>
    ${widget.forPayment ? '''
    <label for="tax-id">CPF do titular</label>
    <input id="tax-id" inputmode="numeric" autocomplete="off" maxlength="14" required>
    ''' : ''}
    <div id="error" role="alert"></div>
    <button id="submit" type="submit">${widget.forPayment ? 'Tokenizar e pagar corrida' : 'Proteger e salvar cartão'}</button>
  </form>
  <script>
    const mp = new MercadoPago($encodedPublicKey, { locale: 'pt-BR' });
    const forPayment = $encodedForPayment;
    const form = document.getElementById('card-form');
    function getTokenizationErrorMessage(error) {
      const fallback = 'Não foi possível tokenizar o cartão. Confira os dados e tente novamente.';
      function diagnosticCode(error) {
        if (error && typeof error === 'object') {
          if (typeof error.status === 'number') return 'http_' + error.status;
          if (Array.isArray(error.cause)) {
            const item = error.cause.find(
              (entry) => entry && (typeof entry.code === 'string' || typeof entry.code === 'number')
            );
            if (item) return String(item.code).replace(/[^A-Za-z0-9_.-]/g, '').slice(0, 64);
          }
        }
        return 'sdk_error';
      }
      if (error instanceof Error && error.message) {
        return error.message.slice(0, 240);
      }
      if (typeof error === 'string' && error.trim()) {
        return error.trim().slice(0, 240);
      }
      if (error && typeof error === 'object') {
        if (typeof error.message === 'string' && error.message.trim()) {
          return error.message.trim().slice(0, 240);
        }
        if (Array.isArray(error.cause)) {
          const cause = error.cause.find(
            (item) => item && typeof item.description === 'string' && item.description.trim()
          );
          if (cause) return cause.description.trim().slice(0, 240);
        }
      }
      return fallback;
    }
    form.addEventListener('submit', async (event) => {
      event.preventDefault();
      if (!window.isSecureContext) {
        MercadoPagoCard.postMessage(JSON.stringify({
          diagnosticEvent: 'tokenizacao_bloqueada',
          code: 'insecure_context'
        }));
        document.getElementById('error').textContent =
          'A conexão segura não está disponível. Verifique a internet e tente novamente.';
        return;
      }
      const button = document.getElementById('submit');
      const number = document.getElementById('number');
      const securityCode = document.getElementById('security-code');
      const expiry = document.getElementById('expiry').value.trim().split('/');
      button.disabled = true;
      MercadoPagoCard.postMessage(JSON.stringify({
        diagnosticEvent: 'tokenizacao_iniciada'
      }));
      try {
        const cardTokenParams = {
          cardNumber: number.value.replace(/\\D/g, ''),
          cardholderName: document.getElementById('holder').value.trim(),
          cardExpirationMonth: (expiry[0] || '').trim(),
          cardExpirationYear: (expiry[1] || '').trim(),
          securityCode: securityCode.value.trim()
        };
        let taxId;
        if (forPayment) {
          taxId = document.getElementById('tax-id').value.replace(/\\D/g, '');
          if (taxId.length !== 11) {
            throw new Error('Informe um CPF válido para pagar a corrida.');
          }
          cardTokenParams.identificationType = 'CPF';
          cardTokenParams.identificationNumber = taxId;
        }
        const token = await mp.createCardToken(cardTokenParams);
        if (!token || typeof token.id !== 'string') {
          throw new Error('Confira os dados informados e tente novamente.');
        }
        const result = { token: token.id };
        if (forPayment) {
          if (typeof token.payment_method_id !== 'string') {
            throw new Error('Não foi possível identificar o cartão. Confira os dados e tente novamente.');
          }
          result.paymentMethodId = token.payment_method_id;
          if (token.issuer_id != null) result.issuerId = token.issuer_id;
          result.taxId = taxId;
        }
        MercadoPagoCard.postMessage(JSON.stringify({
          diagnosticEvent: 'tokenizacao_concluida'
        }));
        MercadoPagoCard.postMessage(JSON.stringify(result));
        number.value = '';
        securityCode.value = '';
      } catch (error) {
        MercadoPagoCard.postMessage(JSON.stringify({
          diagnosticEvent: 'tokenizacao_falhou',
          code: diagnosticCode(error),
          message: getTokenizationErrorMessage(error)
        }));
        document.getElementById('error').textContent = getTokenizationErrorMessage(error);
        button.disabled = false;
      }
    });
  </script>
</body>
</html>
''';
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(
        widget.forPayment
            ? 'Pagar corrida com cartão'
            : 'Adicionar cartão Mercado Pago',
      ),
      content: SizedBox(
        width: 460,
        height: 520,
        child: Column(
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_error!, style: const TextStyle(color: Colors.red)),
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
