import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../constants/api_config.dart';
import '../../providers/service_provider.dart';
import '../../services/card_flow_navigation.dart';
import '../../services/route_recovery.dart';
import '../../theme/brand_theme.dart';
import '../../utils/app_logger.dart';
import '../../widgets/card_fields_web_view.dart';

class CardRegistrationScreen extends StatefulWidget {
  const CardRegistrationScreen({
    super.key,
    this.layoutClient,
    this.operationTimeout = const Duration(seconds: 30),
    this.serviceId,
    this.forRidePreauthorization = false,
    this.quotedAmount,
  });

  final http.Client? layoutClient;
  final Duration operationTimeout;
  final String? serviceId;
  final bool forRidePreauthorization;
  final double? quotedAmount;

  @override
  State<CardRegistrationScreen> createState() => _CardRegistrationScreenState();
}

class _CardRegistrationScreenState extends State<CardRegistrationScreen>
    with WidgetsBindingObserver {
  WebViewController? _controller;
  String? _webHtml;
  String? _webBridgeId;
  Timer? _watchdog;
  int _attempt = 0;
  String? _error;
  String _screenTitle = 'Cadastrar cartão';
  bool _saving = false;
  bool _missingSavedCard = false;

  @override
  void initState() {
    super.initState();
    if (widget.forRidePreauthorization) {
      _screenTitle = 'Pré-autorizar cartão';
    } else if (widget.serviceId != null) {
      _screenTitle = 'Pagar corrida';
    }
    unawaited(RouteRecoveryStorage.save(_pendingRoute));
    WidgetsBinding.instance.addObserver(this);
    _initializeCardFields();
  }

  String get _pendingRoute => widget.forRidePreauthorization
      ? '/client/card-preauthorization'
      : widget.serviceId == null
      ? '/client/card-registration'
      : '/client/card-payment/${widget.serviceId}';

  String get _backRoute =>
      widget.serviceId == null && !widget.forRidePreauthorization
      ? '/client/wallet'
      : '/client/home';

  void _startWatchdog(int attempt, String message) {
    _watchdog?.cancel();
    _watchdog = Timer(widget.operationTimeout, () {
      if (!mounted || attempt != _attempt) return;
      AppLogger.error('PaymentCard', 'Timeout nos campos seguros do cartão');
      _attempt++;
      setState(() {
        _controller = null;
        _error = message;
      });
    });
  }

  Future<void> _initializeCardFields() async {
    if (!mounted) return;
    final attempt = ++_attempt;
    AppLogger.info(
      'PaymentCard',
      'Inicializando campos seguros; checkout=${widget.serviceId != null}, serviceId=${widget.serviceId ?? 'card-registration'}',
    );
    _watchdog?.cancel();
    setState(() {
      _controller = null;
      _webHtml = null;
      _webBridgeId = null;
      _error = null;
      _saving = false;
      _missingSavedCard = false;
    });
    _startWatchdog(
      attempt,
      'O carregamento dos campos seguros demorou demais. Tente novamente.',
    );
    try {
      final service = context.read<ServiceProvider>();
      final publicKey = await service.getMercadoPagoPublicKey().timeout(
        widget.operationTimeout,
      );
      if (!mounted || attempt != _attempt) return;
      final checkoutConfig = widget.serviceId != null
          ? await service
                .getPaymentCheckoutConfig(widget.serviceId!)
                .timeout(widget.operationTimeout)
          : widget.forRidePreauthorization
          ? {
              'cards': await service.getSavedPaymentCards().timeout(
                widget.operationTimeout,
              ),
            }
          : null;
      if (!mounted || attempt != _attempt) return;
      if (checkoutConfig != null) {
        final cards = checkoutConfig['cards'] as List? ?? const [];
        AppLogger.info(
          'PaymentCard',
          'Checkout config carregada; savedCards=${cards.length}, platform=${kIsWeb ? 'web' : 'native'}',
        );
        if (widget.forRidePreauthorization &&
            !cards.whereType<Map>().any(
              (card) =>
                  card['paymentMethodType'] == 'credit_card' &&
                  card['id'] is String &&
                  (card['id'] as String).isNotEmpty,
            )) {
          _watchdog?.cancel();
          setState(() {
            _missingSavedCard = true;
            _error =
                'Não há cartão de crédito salvo na carteira. Cadastre um cartão antes de pedir a corrida.';
          });
          return;
        }
      }
      if (kIsWeb) {
        final bridgeId = const Uuid().v4();
        setState(() {
          _webBridgeId = bridgeId;
          _webHtml = _cardFieldsHtml(
            publicKey,
            checkout: widget.serviceId != null,
            preauthorization: widget.forRidePreauthorization,
            bridgeId: bridgeId,
            checkoutConfig: checkoutConfig,
            parentOrigin: Uri.base.origin,
          );
        });
        _startWatchdog(
          attempt,
          'O carregamento dos campos seguros demorou demais. Tente novamente.',
        );
        return;
      }
      final controller = WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted)
        ..setBackgroundColor(Colors.white)
        ..setNavigationDelegate(
          NavigationDelegate(
            onWebResourceError: (error) {
              AppLogger.error(
                'PaymentCard',
                'Falha ao carregar recurso do checkout; code=${error.errorCode}, mainFrame=${error.isForMainFrame}',
              );
            },
          ),
        )
        ..addJavaScriptChannel(
          'CardRegistration',
          onMessageReceived: (message) =>
              unawaited(_handleCardMessage(message.message, attempt)),
        );
      await controller
          .loadHtmlString(
            _cardFieldsHtml(
              publicKey,
              checkout: widget.serviceId != null,
              preauthorization: widget.forRidePreauthorization,
              bridgeId: null,
              checkoutConfig: checkoutConfig,
              parentOrigin: null,
            ),
            baseUrl: '${ApiConfig.baseUrl}/',
          )
          .timeout(widget.operationTimeout);
      if (mounted && attempt == _attempt) {
        setState(() => _controller = controller);
        AppLogger.info('PaymentCard', 'Campos seguros carregados no WebView');
      }
    } on TimeoutException {
      if (mounted && attempt == _attempt) {
        _watchdog?.cancel();
        setState(() {
          _controller = null;
          _error =
              'O carregamento dos campos seguros demorou demais. Tente novamente.';
        });
      }
    } catch (error) {
      AppLogger.error(
        'PaymentCard',
        'Falha ao inicializar campos seguros',
        error: error,
      );
      if (mounted && attempt == _attempt) {
        _watchdog?.cancel();
        setState(
          () => _error = error.toString().replaceFirst('Exception: ', ''),
        );
      }
    }
  }

  Future<bool> _handleCardMessage(String rawMessage, int attempt) async {
    if (_saving || !mounted || attempt != _attempt) return false;
    String? requestId;
    try {
      final message = jsonDecode(rawMessage) as Map<String, dynamic>;
      final messageType = message['type'];
      if (messageType == 'sdk_initialized') {
        AppLogger.info('PaymentCard', 'SDK Mercado Pago inicializado');
        return true;
      }
      if (messageType == 'payment_methods') {
        final methods = (message['methods'] as List? ?? const [])
            .whereType<Map>()
            .map((method) => '${method['id']}:${method['type']}')
            .join(',');
        AppLogger.info('PaymentCard', 'Meios de cartão detectados: $methods');
        return true;
      }
      if (message['type'] == 'ready') {
        _watchdog?.cancel();
        AppLogger.info('PaymentCard', 'Campos seguros prontos para entrada');
        if (mounted) setState(() => _error = null);
        return true;
      }
      if (message['type'] == 'processing') {
        AppLogger.info('PaymentCard', 'Tokenização do cartão iniciada');
        _startWatchdog(
          attempt,
          'A validação do cartão demorou demais. Tente novamente.',
        );
        return true;
      }
      if (message['type'] == 'error') {
        _watchdog?.cancel();
        AppLogger.warn(
          'PaymentCard',
          'Erro durante a tokenização: ${_safePaymentDiagnostic(message['message'] as String? ?? 'erro sem detalhe')}',
        );
        if (mounted) {
          setState(
            () => _error =
                message['message'] as String? ?? 'Confira os dados do cartão.',
          );
        }
        return false;
      }
      final token = message['token'];
      if (message['type'] != 'token' || token is! String || token.isEmpty) {
        AppLogger.warn(
          'PaymentCard',
          'Evento inválido recebido dos campos seguros: ${messageType ?? 'sem tipo'}',
        );
        return false;
      }

      _watchdog?.cancel();
      requestId = const Uuid().v4();
      AppLogger.info(
        'PaymentCard',
        'Tokenização concluída; token omitido dos logs, serviceId=${widget.serviceId ?? 'card-registration'}, paymentMethodId=${message['paymentMethodId']}, paymentMethodType=${message['paymentMethodType']}, installments=${message['installments'] ?? 1}, requestId=$requestId',
      );
      setState(() {
        _saving = true;
        _error = null;
      });
      if (widget.forRidePreauthorization) {
        if (message['paymentMethodType'] != 'credit_card' ||
            message['paymentMethodId'] is! String) {
          throw StateError('Corridas aceitam somente cartão de crédito.');
        }
        await RouteRecoveryStorage.clear();
        if (mounted) {
          completeCardFlowRoute(
            context: context,
            result: {
              'cardToken': token,
              'paymentMethodId': message['paymentMethodId'],
              'paymentMethodType': 'credit_card',
              'identificationNumber': message['identificationNumber'],
            },
            fallbackRoute: _backRoute,
          );
        }
        return true;
      }
      final serviceId = widget.serviceId;
      final response = serviceId == null
          ? await context
                .read<ServiceProvider>()
                .saveTokenizedPaymentCard(token, requestId: requestId)
                .timeout(widget.operationTimeout)
          : await context
                .read<ServiceProvider>()
                .createPaymentCheckout(
                  serviceId,
                  cardToken: token,
                  paymentMethodId: message['paymentMethodId'] as String?,
                  paymentMethodType: message['paymentMethodType'] as String?,
                  identificationNumber:
                      message['identificationNumber'] as String?,
                  installments: message['installments'] as int? ?? 1,
                  idempotencyKey:
                      'ride:$serviceId:checkout:${const Uuid().v4()}',
                  requestId: requestId,
                )
                .timeout(widget.operationTimeout);
      if (!mounted || attempt != _attempt) return false;
      _watchdog?.cancel();
      await RouteRecoveryStorage.clear();
      if (mounted) {
        completeCardFlowRoute(
          context: context,
          result: response,
          fallbackRoute: _backRoute,
        );
      }
      return true;
    } on TimeoutException {
      AppLogger.error(
        'PaymentCard',
        'Operação de cartão excedeu ${widget.operationTimeout.inSeconds}s; requestId=${requestId ?? 'not-created'}',
      );
      if (mounted && attempt == _attempt) {
        setState(
          () => _error =
              'O salvamento demorou demais. Confira a conexão e tente novamente.',
        );
      }
      return false;
    } catch (error) {
      AppLogger.error(
        'PaymentCard',
        'Falha ao concluir fluxo de cartão; requestId=${requestId ?? 'not-created'}',
        error: error,
      );
      if (mounted && attempt == _attempt) {
        _watchdog?.cancel();
        setState(
          () => _error = error.toString().replaceFirst('Exception: ', ''),
        );
      }
      return false;
    } finally {
      if (mounted && attempt == _attempt) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      unawaited(RouteRecoveryStorage.save(_pendingRoute));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _attempt++;
    _watchdog?.cancel();
    unawaited(RouteRecoveryStorage.clear());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final webHtml = _webHtml;
    final webBridgeId = _webBridgeId;
    final description = widget.forRidePreauthorization
        ? 'O Mercado Pago vai reservar o valor estimado antes de enviar a corrida aos motoristas. Adicionais serão cobrados na próxima corrida.'
        : widget.serviceId == null
        ? 'Os dados do cartão são digitados em campos seguros do Mercado Pago.'
        : 'O Mercado Pago processa os dados do cartão em campos seguros. Se houver cartão salvo, informe o CVV; caso contrário, preencha os dados do cartão.';

    return Scaffold(
      backgroundColor: BrandColors.background,
      appBar: AppBar(
        leading: IconButton(
          tooltip: widget.serviceId == null && !widget.forRidePreauthorization
              ? 'Voltar à carteira'
              : 'Voltar ao início',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.go(_backRoute),
        ),
        title: Text(_screenTitle),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            width: 44,
                            height: 44,
                            decoration: BoxDecoration(
                              color: BrandColors.inputBackground,
                              borderRadius: BorderRadius.circular(14),
                            ),
                            child: const Icon(
                              Icons.lock_outline_rounded,
                              color: BrandColors.primary,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Pagamento protegido',
                                  style: Theme.of(context).textTheme.titleMedium
                                      ?.copyWith(fontWeight: FontWeight.w700),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  description,
                                  style: TextStyle(
                                    color: BrandColors.muted,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      if (widget.forRidePreauthorization &&
                          widget.quotedAmount != null) ...[
                        const Divider(height: 24),
                        Row(
                          children: [
                            const Icon(
                              Icons.payments_outlined,
                              size: 20,
                              color: BrandColors.muted,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                'Estimativa a pré-autorizar',
                                style: TextStyle(color: BrandColors.muted),
                              ),
                            ),
                            Text(
                              'R\$ ${widget.quotedAmount!.toStringAsFixed(2).replaceAll('.', ',')}',
                              style: const TextStyle(
                                color: BrandColors.ink,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Expanded(
                child: Card(
                  clipBehavior: Clip.antiAlias,
                  child: _error != null
                      ? SingleChildScrollView(
                          padding: const EdgeInsets.all(24),
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 420),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.credit_card_off_outlined,
                                    size: 32,
                                    color: BrandColors.error,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    _error!,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                      color: BrandColors.error,
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  OutlinedButton.icon(
                                    onPressed: _missingSavedCard
                                        ? () => context.go('/client/wallet')
                                        : _initializeCardFields,
                                    icon: Icon(
                                      _missingSavedCard
                                          ? Icons
                                                .account_balance_wallet_outlined
                                          : Icons.refresh_rounded,
                                    ),
                                    label: Text(
                                      _missingSavedCard
                                          ? 'Abrir carteira'
                                          : 'Tentar novamente',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        )
                      : kIsWeb && webHtml != null && webBridgeId != null
                      ? CardFieldsWebView(
                          html: webHtml,
                          bridgeId: webBridgeId,
                          onMessage: (message) =>
                              _handleCardMessage(message, _attempt),
                        )
                      : controller == null
                      ? const Center(child: CircularProgressIndicator())
                      : WebViewWidget(controller: controller),
                ),
              ),
              if (_saving) const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
    );
  }
}

String _safePaymentDiagnostic(String value) => value
    .replaceAll(RegExp(r'\b(?:\d[ -]?){12,18}\d\b'), '[redacted-card-number]')
    .replaceAll(
      RegExp(r'[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}', caseSensitive: false),
      '[redacted-email]',
    )
    .replaceAll(RegExp(r'\b[A-Za-z0-9_-]{40,}\b'), '[redacted-long-token]')
    .substring(0, value.length > 300 ? 300 : value.length);

String _cardFieldsHtml(
  String publicKey, {
  required bool checkout,
  required bool preauthorization,
  required String? bridgeId,
  required Map<String, dynamic>? checkoutConfig,
  required String? parentOrigin,
}) {
  final encodedKey = jsonEncode(publicKey);
  final encodedCheckout = jsonEncode(checkout);
  final encodedPreauthorization = jsonEncode(preauthorization);
  final encodedBridgeId = jsonEncode(bridgeId);
  final encodedCheckoutConfig = jsonEncode(checkoutConfig);
  final encodedParentOrigin = jsonEncode(parentOrigin);
  return '''
<!doctype html>
<html lang="pt-BR">
<head>
  <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
  <meta charset="utf-8">
  <script src="https://sdk.mercadopago.com/js/v2"></script>
  <style>
    * { box-sizing: border-box; }
    html, body { min-height: 100%; background: #fff; }
    body { margin: 0; padding: 16px; color: #1D2433; font-family: Roboto, Arial, sans-serif; }
    form { display: flex; flex-direction: column; gap: 12px; }
    form[hidden] { display: none; }
    label { color: #1D2433; font-size: 13px; font-weight: 600; line-height: 18px; margin-bottom: -4px; }
    .secure-field, input, select { width: 100%; min-height: 48px; padding: 0 12px; border: 1px solid #D5D9E2; border-radius: 12px; background: #F7F7FA; color: #1D2433; font-family: Roboto, Arial, sans-serif; font-size: 16px; }
    .secure-field { display: flex; align-items: center; height: 52px; min-height: 52px; flex: 0 0 52px; padding: 0 12px; overflow: hidden; }
    input::placeholder { color: #7A8499; opacity: 1; }
    input:focus-visible, select:focus-visible { outline: 2px solid #000; outline-offset: 2px; }
    button { min-height: 52px; margin-top: 4px; border: 0; border-radius: 14px; color: #fff; background: #000; font-family: Roboto, Arial, sans-serif; font-size: 16px; font-weight: 700; }
    button:focus-visible { outline: 3px solid #7A8499; outline-offset: 2px; }
    button:disabled { opacity: .55; }
    #message, #saved-card-message { margin: 0; color: #9B1C1C; font-size: 14px; line-height: 20px; }
    #message:empty, #saved-card-message:empty { display: none; }
    #saved-card-summary { padding: 14px; border: 1px solid #E8EAF1; border-radius: 14px; background: #F7F7FA; color: #1D2433; font-weight: 600; }
    @media (max-width: 380px) { body { padding: 12px; } form { gap: 10px; } }
  </style>
</head>
<body>
  <form id="saved-card-form" autocomplete="off" hidden>
    <div id="saved-card-summary"></div>
    <label for="saved-identification-number">CPF do titular</label>
    <input id="saved-identification-number" inputmode="numeric" autocomplete="off" maxlength="14" required>
    <label for="saved-security-code">Código de segurança</label>
    <div id="saved-security-code" class="secure-field"></div>
    <button id="saved-card-submit" type="submit" disabled>Carregando segurança...</button>
    <div id="saved-card-message" role="alert"></div>
  </form>
  <form id="card-form" autocomplete="off">
    <label for="card-number">Número do cartão</label>
    <div id="card-number" class="secure-field"></div>
    <label for="expiration-date">Validade</label>
    <div id="expiration-date" class="secure-field"></div>
    <label for="security-code">Código de segurança</label>
    <div id="security-code" class="secure-field"></div>
    <label for="cardholder-name">Nome impresso no cartão</label>
    <input id="cardholder-name" autocomplete="off" required>
    <label for="identification-number">CPF do titular</label>
    <input id="identification-number" inputmode="numeric" autocomplete="off" maxlength="14" required>
    <label id="payment-method-label" for="payment-method" hidden>Tipo do cartão</label>
    <select id="payment-method" hidden></select>
    <button id="submit-card" type="submit" disabled>Carregando segurança...</button>
    <div id="message" role="alert"></div>
  </form>
  <script>
    const mp = new MercadoPago($encodedKey, { locale: 'pt-BR' });
    const checkout = $encodedCheckout;
    const preauthorization = $encodedPreauthorization;
    const requiresPaymentMethod = checkout || preauthorization;
    const bridgeId = $encodedBridgeId;
    const checkoutConfig = $encodedCheckoutConfig;
    const parentOrigin = $encodedParentOrigin;
    const secureFieldStyle = {
      'font-family': 'Roboto, Arial, sans-serif',
      'font-size': '16px',
      height: '24px',
      color: '#1D2433',
      'placeholder-color': '#7A8499',
    };
    const cardForm = document.getElementById('card-form');
    const savedCardForm = document.getElementById('saved-card-form');
    const savedCardButton = document.getElementById('saved-card-submit');
    let pendingSavedSubmission = null;
    function showError(message) {
      document.getElementById(checkout ? 'saved-card-message' : 'message').textContent = message;
      postToFlutter({ type: 'error', message });
    }
    function postToFlutter(message) {
      const payload = JSON.stringify(message);
      if (window.CardRegistration && typeof CardRegistration.postMessage === 'function') {
        CardRegistration.postMessage(payload);
      } else if (bridgeId && parentOrigin) {
        window.parent.postMessage(JSON.stringify({ bridgeId, message: payload }), parentOrigin);
      }
    }
    postToFlutter({ type: 'sdk_initialized' });
    let readySent = false;
    function markReady() {
      if (readySent) return;
      readySent = true;
      postToFlutter({ type: 'ready' });
    }
    const savedCards = Array.isArray(checkoutConfig && checkoutConfig.cards)
      ? checkoutConfig.cards.filter((card) =>
          typeof card.id === 'string' && card.id.length > 0 &&
          (!requiresPaymentMethod || card.paymentMethodType === 'credit_card')
        )
      : [];
    const savedCard = savedCards.find((card) =>
      typeof card.paymentMethodId === 'string' && card.paymentMethodId.length > 0 &&
      typeof card.paymentMethodType === 'string' && card.paymentMethodType.length > 0
    );
    if (requiresPaymentMethod && savedCard) {
      cardForm.hidden = true;
      savedCardForm.hidden = false;
      window.addEventListener('message', (event) => {
        if (event.origin !== parentOrigin || event.source !== window.parent || typeof event.data !== 'string') return;
        let result;
        try { result = JSON.parse(event.data); } catch (_) { return; }
        if (result.bridgeId !== bridgeId || typeof result.success !== 'boolean' || !pendingSavedSubmission) return;
        const pending = pendingSavedSubmission;
        pendingSavedSubmission = null;
        if (result.success) pending.resolve();
        else {
          savedCardButton.disabled = false;
          pending.reject(new Error(result.message || 'Não foi possível concluir o pagamento.'));
        }
      });
      document.getElementById('saved-card-summary').textContent =
        savedCard.brand + ' •••• ' + savedCard.last4;
      const securityCode = mp.fields.create('securityCode', {
        placeholder: 'CVV',
        style: secureFieldStyle,
        settings: {
          length: Number(savedCard.securityCodeLength) === 4 ? 4 : 3,
          mode: 'mandatory',
        },
      });
      securityCode.on('ready', () => {
        savedCardButton.disabled = false;
        savedCardButton.textContent = preauthorization
          ? 'Pré-autorizar e solicitar corrida'
          : 'Pagar corrida';
        markReady();
      });
      securityCode.on('error', () => showError('Não foi possível carregar o campo seguro do CVV.'));
      securityCode.mount('saved-security-code');
      savedCardForm.addEventListener('submit', async (event) => {
        event.preventDefault();
        savedCardButton.disabled = true;
        postToFlutter({ type: 'processing' });
        try {
          const identificationNumber = document.getElementById('saved-identification-number').value.replace(/[^0-9]/g, '');
          if (identificationNumber.length !== 11) throw new Error('Informe um CPF válido.');
          const token = await mp.fields.createCardToken({ cardId: savedCard.id });
          if (!token || !token.id) throw new Error('Não foi possível validar o cartão salvo.');
          const payment = {
            type: 'token',
            token: token.id,
            paymentMethodId: savedCard.paymentMethodId,
            paymentMethodType: savedCard.paymentMethodType,
            installments: 1,
            identificationNumber,
          };
          if (!bridgeId) {
            postToFlutter(payment);
            return;
          }
          await new Promise((resolve, reject) => {
            pendingSavedSubmission = { resolve, reject };
            postToFlutter(payment);
          });
        } catch (error) {
          showError(error && error.message ? error.message : 'Não foi possível concluir o pagamento.');
          savedCardButton.disabled = false;
        }
      });
    } else {
    cardForm.hidden = false;
    savedCardForm.hidden = true;
    const fields = [
      mp.fields.create('cardNumber', { placeholder: '0000 0000 0000 0000', style: secureFieldStyle }),
      mp.fields.create('expirationDate', { placeholder: 'MM/AA', style: secureFieldStyle }),
      mp.fields.create('securityCode', { placeholder: 'CVV', style: secureFieldStyle }),
    ];
    let readyFields = 0;
    let paymentMethods = [];
    let selectedPaymentMethod = null;
    const paymentMethodSelect = document.getElementById('payment-method');
    const paymentMethodLabel = document.getElementById('payment-method-label');
    const submitButton = document.getElementById('submit-card');
    const cardLabel = checkout
      ? 'Pagar corrida'
      : preauthorization
        ? 'Pré-autorizar e solicitar corrida'
        : 'Salvar cartão';
    fields[0].on('binChange', async ({ bin }) => {
      if (!requiresPaymentMethod) return;
      selectedPaymentMethod = null;
      submitButton.disabled = true;
      if (!bin) return;
      try {
        const response = await mp.getPaymentMethods({ bin });
        paymentMethods = (response.results || []).filter((method) =>
          method.payment_type_id === 'credit_card'
        );
        if (paymentMethods.length === 0) throw new Error('Este cartão não é aceito.');
        paymentMethodSelect.innerHTML = '';
        paymentMethods.forEach((method) => {
          const option = document.createElement('option');
          option.value = method.id;
          option.textContent = method.name + ' — crédito';
          paymentMethodSelect.appendChild(option);
        });
        selectedPaymentMethod = paymentMethods[0];
        postToFlutter({
          type: 'payment_methods',
          methods: paymentMethods.map((method) => ({
            id: method.id,
            type: method.payment_type_id,
          })),
        });
        paymentMethodSelect.hidden = paymentMethods.length < 2;
        paymentMethodLabel.hidden = paymentMethods.length < 2;
        submitButton.disabled = readyFields !== fields.length;
      } catch (error) {
        showError(error && error.message ? error.message : 'Não foi possível identificar o cartão.');
      }
    });
    paymentMethodSelect.addEventListener('change', () => {
      selectedPaymentMethod = paymentMethods.find((method) => method.id === paymentMethodSelect.value);
    });
    fields.forEach((field, index) => {
      field.on('ready', () => {
        readyFields += 1;
        if (readyFields === fields.length) {
          submitButton.disabled = requiresPaymentMethod && !selectedPaymentMethod;
          submitButton.textContent = cardLabel;
          postToFlutter({ type: 'ready' });
        }
      });
      field.on('error', () => showError('Não foi possível carregar o campo seguro.'));
      field.mount(['card-number', 'expiration-date', 'security-code'][index]);
    });
    document.getElementById('card-form').addEventListener('submit', async (event) => {
      event.preventDefault();
      const button = document.getElementById('submit-card');
      button.disabled = true;
      document.getElementById('message').textContent = '';
      postToFlutter({ type: 'processing' });
      try {
        if (requiresPaymentMethod && !selectedPaymentMethod) throw new Error('Informe um cartão de crédito válido.');
        const token = await mp.fields.createCardToken({
          cardholderName: document.getElementById('cardholder-name').value.trim(),
          identificationType: 'CPF',
          identificationNumber: document.getElementById('identification-number').value.replace(/[^0-9]/g, ''),
          ...(requiresPaymentMethod ? { paymentMethodId: selectedPaymentMethod.id } : {}),
        });
        if (!token || !token.id) throw new Error('Confira os dados do cartão e do CPF.');
        postToFlutter({
          type: 'token',
          token: token.id,
          paymentMethodId: selectedPaymentMethod && selectedPaymentMethod.id,
          paymentMethodType: selectedPaymentMethod && selectedPaymentMethod.payment_type_id,
          installments: 1,
          identificationNumber: document.getElementById('identification-number').value.replace(/\\D/g, ''),
        });
      } catch (error) {
        showError(error && error.message ? error.message : 'Não foi possível validar o cartão.');
        button.disabled = false;
      }
    });
    }
  </script>
</body>
</html>
''';
}
