import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import '../../theme/app_appearance.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../providers/service_provider.dart';
import '../../services/card_flow_navigation.dart';
import '../../services/mercado_pago_card_service.dart';
import '../../services/ws_service.dart';
import '../../theme/brand_theme.dart';
import '../../utils/perf_monitor.dart';
import '../../widgets/app_ui/app_dialog.dart';
import '../../widgets/mercado_pago_card_fields.dart';
import '../../widgets/mercado_pago_card_form_html.dart';
import '../../widgets/screen_layout_body.dart';
import '../../widgets/skeleton.dart';

class MercadoPagoCardManagementScreen extends StatefulWidget {
  const MercadoPagoCardManagementScreen({
    super.key,
    this.returnAfterSave = false,
  });

  final bool returnAfterSave;

  @override
  State<MercadoPagoCardManagementScreen> createState() =>
      _MercadoPagoCardManagementScreenState();
}

class _MercadoPagoCardManagementScreenState
    extends State<MercadoPagoCardManagementScreen> {
  late final MercadoPagoCardService _cards;
  bool _loading = true;
  bool _saving = false;
  bool _formProcessing = false;
  bool _ready = false;
  bool _removing = false;
  int _formGeneration = 0;
  int _saveAttempt = 0;
  String? _publicKey;
  Map<String, dynamic>? _card;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cards = MercadoPagoCardService(() => context.read<AuthProvider>().token);
    unawaited(_load());
  }

  @override
  void dispose() {
    _cards.close();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final data = await _cards.getCard();
      if (!mounted) return;
      final card = data['card'];
      setState(() {
        _publicKey = data['publicKey'] as String?;
        _card = card is Map<String, dynamic> ? card : null;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _handleFormMessage(String rawMessage) async {
    final decoded = jsonDecode(rawMessage);
    if (decoded is! Map<String, dynamic>) return;
    switch (decoded['type']) {
      case 'ready':
        if (mounted) setState(() => _ready = true);
        break;
      case 'processing':
        if (mounted) setState(() => _formProcessing = true);
        break;
      case 'error':
        if (mounted) {
          setState(() {
            _saving = false;
            _formProcessing = false;
            _error =
                decoded['message'] as String? ?? 'Confira os dados do cartão.';
          });
        }
        break;
      case 'save_card':
        final token = decoded['token'];
        final methodId = decoded['paymentMethodId'];
        final cardholderName = decoded['cardholderName'];
        final identificationNumber = decoded['identificationNumber'];
        if (token is! String ||
            methodId is! String ||
            cardholderName is! String ||
            identificationNumber is! String ||
            _saving) {
          return;
        }
        final idempotencyKey =
            'mp-card-${DateTime.now().microsecondsSinceEpoch}-${_saveAttempt++}';
        setState(() {
          _saving = true;
          _error = null;
        });
        try {
          final result = await _cards.saveCard(
            token: token,
            paymentMethodId: methodId,
            cardholderName: cardholderName,
            identificationNumber: identificationNumber,
            idempotencyKey: idempotencyKey,
          );
          if (!mounted) return;
          final card = result['card'];
          setState(() {
            _card = card is Map<String, dynamic> ? card : null;
            _saving = false;
            _formProcessing = false;
            _error = null;
          });
          if (widget.returnAfterSave) {
            completeCardFlowRoute(
              context: context,
              result: true,
              fallbackRoute: '/client/home',
            );
            return;
          }
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Cartão salvo com segurança.')),
          );
        } catch (error) {
          if (!mounted) return;
          setState(() {
            _saving = false;
            _formProcessing = false;
            _error = error.toString().replaceFirst('Exception: ', '');
            _formGeneration++;
          });
        }
        break;
    }
  }

  Future<void> _removeCard() async {
    final confirmed = await showAppFullscreenModal<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remover cartão?'),
        content: const Text(
          'O cartão será removido da carteira Mercado Pago deste passageiro.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Manter cartão'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remover'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() {
      _removing = true;
      _error = null;
    });
    try {
      await _cards.removeCard();
      if (!mounted) return;
      setState(() {
        _card = null;
        _ready = false;
        _removing = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _removing = false;
        _error = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: BrandColors.background,
      appBar: AppBar(
        title: const Text('Cartão Mercado Pago'),
        leading: IconButton(
          tooltip: 'Voltar',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.pop(),
        ),
      ),
      body: ScreenLayoutBody(
        screenKey: 'client_payment_methods',
        tokenProvider: () => context.read<AuthProvider>().token,
        loadingWidget: const ClientScreenSkeleton(itemCount: 1),
        renderScreenTitle: false,
        useChildWhenUnconfigured: true,
        child: _loading
            ? const Center(child: ClientListCardSkeletonList(itemCount: 1))
            : ListView(
                padding: EdgeInsets.fromLTRB(
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing16,
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing32,
                ),
                children: [
                  if (_error != null) _errorCard(_error!),
                  if (_card case final card?) ...[
                    Card(
                      child: ListTile(
                        leading: const Icon(
                          Icons.credit_card_rounded,
                          color: BrandColors.primary,
                        ),
                        title: Text('Cartão •••• ${card['last4'] ?? '----'}'),
                        subtitle: const Text(
                          'Salvo na carteira segura do Mercado Pago',
                        ),
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize12),
                    OutlinedButton.icon(
                      onPressed: _removing ? null : _removeCard,
                      icon: _removing
                          ? const SizedBox(
                              width: AppAppearance.layoutSize18,
                              height: AppAppearance.layoutSize18,
                              child: CircularProgressIndicator(
                                strokeWidth: AppAppearance.layoutSize2,
                              ),
                            )
                          : const Icon(Icons.delete_outline_rounded),
                      label: Text(
                        _removing ? 'Removendo...' : 'Remover cartão',
                      ),
                      style: AppAppearance.outlinedButtonStyle(
                        minimumSize: const Size.fromHeight(
                          AppAppearance.layoutSize52,
                        ),
                        foregroundColor: BrandColors.primary,
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize12),
                    const Text(
                      'Para cadastrar outro cartão, remova primeiro o atual.',
                      style: TextStyle(color: BrandColors.muted),
                    ),
                  ] else if (_publicKey == null) ...[
                    _errorCard(
                      _error ??
                          'O pagamento por cartão Mercado Pago não está configurado.',
                    ),
                  ] else ...[
                    const Text(
                      'Os dados do cartão são capturados diretamente pelos campos seguros do Mercado Pago.',
                      style: TextStyle(color: BrandColors.muted),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize12),
                    SizedBox(
                      height: AppAppearance.layoutSize500,
                      child: MercadoPagoCardFields(
                        key: ValueKey(_formGeneration),
                        html: mercadoPagoCardFormHtml(
                          publicKey: _publicKey!,
                          mode: 'save',
                        ),
                        onMessage: _handleFormMessage,
                      ),
                    ),
                    if (_saving || _formProcessing) ...[
                      const SizedBox(height: AppAppearance.layoutSize8),
                      const LinearProgressIndicator(),
                    ],
                    if (!_ready && !_saving) ...[
                      const SizedBox(height: AppAppearance.layoutSize8),
                      const Text(
                        'Carregando campos seguros...',
                        style: TextStyle(color: BrandColors.muted),
                      ),
                    ],
                  ],
                ],
              ),
      ),
    );
  }
}

class MercadoPagoRidePaymentScreen extends StatefulWidget {
  const MercadoPagoRidePaymentScreen({super.key, required this.serviceId});

  final String serviceId;

  @override
  State<MercadoPagoRidePaymentScreen> createState() =>
      _MercadoPagoRidePaymentScreenState();
}

class _MercadoPagoRidePaymentScreenState
    extends State<MercadoPagoRidePaymentScreen>
    with WidgetsBindingObserver {
  static const _fallbackPollInterval = Duration(seconds: 8);
  late final MercadoPagoCardService _cards;
  late final WsService _ws;
  Timer? _statusTimer;
  bool _loading = true;
  bool _paying = false;
  bool _formProcessing = false;
  bool _waitingForStatus = false;
  bool _cashFallbackAvailable = false;
  int _statusPollCount = 0;
  int _formGeneration = 0;
  Map<String, dynamic>? _card;
  String? _publicKey;
  String? _error;
  String? _statusMessage;
  String? _serviceStatus;
  double? _amount;
  String? _idempotencyKey;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cards = MercadoPagoCardService(() => context.read<AuthProvider>().token);
    _ws = WsService(
      tokenProvider: () => context.read<AuthProvider>().token,
      serviceId: widget.serviceId,
    )..connect();
    _ws.listen('service:payment', (data) {
      if (data['serviceId'] == widget.serviceId) {
        unawaited(_checkPaymentStatus());
      }
    });
    _ws.listen('service:status', (data) {
      if (data['serviceId'] == widget.serviceId) {
        unawaited(_checkPaymentStatus());
      }
    });
    unawaited(_load());
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _ws.dispose();
    _cards.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startStatusPolling();
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _statusTimer?.cancel();
      _statusTimer = null;
    }
  }

  Future<void> _load() async {
    try {
      final serviceProvider = context.read<ServiceProvider>();
      final cardData = await _cards.getCard();
      if (!mounted) return;
      final request = await serviceProvider.refreshService(widget.serviceId);
      if (!mounted) return;
      final paymentResult =
          request?.paymentMethod == 'MERCADOPAGO_CARD' &&
              request?.paymentStatus != 'PAID'
          ? await _cards.ridePaymentStatus(widget.serviceId)
          : const <String, dynamic>{};
      if (!mounted) return;
      setState(() {
        _publicKey = cardData['publicKey'] as String?;
        final savedCard = cardData['card'];
        _card = savedCard is Map<String, dynamic> ? savedCard : null;
        _amount = request?.finalAmount;
        _serviceStatus = request?.status;
        _cashFallbackAvailable =
            request?.paymentStatus == 'FAILED' ||
            paymentResult['paymentStatus'] == 'FAILED';
        _loading = false;
      });
      if (request?.paymentStatus == 'PAID') {
        _returnAfterPayment();
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  bool _isPaymentOutcomeUncertain(Object error) {
    if (error is MercadoPagoCardApiException) {
      return error.code == 'MERCADOPAGO_CARD_PAYMENT_PROCESSING' ||
          error.code == 'MERCADOPAGO_PAYMENT_OUTCOME_UNCERTAIN' ||
          error.statusCode == 408 ||
          error.statusCode >= 500;
    }
    final message = error.toString().toLowerCase();
    return message.contains('resultado') ||
        message.contains('aguardando confirmação') ||
        message.contains('aguarde a confirmação') ||
        message.contains('em processamento') ||
        message.contains('confirmando') ||
        message.contains('timeout') ||
        message.contains('clientexception') ||
        message.contains('socketexception') ||
        message.contains('connection');
  }

  Future<void> _manageCard() async {
    await context.push('/client/mercadopago-card');
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    await _load();
  }

  Future<void> _handleFormMessage(String rawMessage) async {
    final decoded = jsonDecode(rawMessage);
    if (decoded is! Map<String, dynamic>) return;
    switch (decoded['type']) {
      case 'processing':
        if (mounted) setState(() => _formProcessing = true);
        break;
      case 'error':
        if (mounted) {
          setState(() {
            _paying = false;
            _formProcessing = false;
            _error =
                decoded['message'] as String? ?? 'Confira os dados do cartão.';
          });
        }
        break;
      case 'payment_token':
        final token = decoded['token'];
        final cardId = decoded['cardId'];
        final methodId = decoded['paymentMethodId'];
        if ((_paying && !_formProcessing) ||
            token is! String ||
            cardId is! String ||
            methodId is! String) {
          return;
        }
        setState(() {
          _paying = true;
          _formProcessing = false;
          _waitingForStatus = false;
          _cashFallbackAvailable = false;
          _error = null;
          _statusMessage = null;
          _idempotencyKey =
              'ride-${widget.serviceId}-${DateTime.now().microsecondsSinceEpoch}';
        });
        try {
          final result = await _cards.payRide(
            serviceId: widget.serviceId,
            cardId: cardId,
            cardToken: token,
            paymentMethodId: methodId,
            idempotencyKey: _idempotencyKey!,
          );
          if (!mounted) return;
          final status = result['paymentStatus'] as String? ?? 'PENDING';
          setState(() {
            _paying = false;
            _formProcessing = false;
            _waitingForStatus = status == 'PENDING';
            _statusMessage = status == 'PENDING'
                ? 'Aguardando confirmação do Mercado Pago...'
                : null;
            if (status != 'PAID' && status != 'PENDING') {
              _error =
                  'O pagamento não foi aprovado. Confira o cartão e tente novamente.';
              _cashFallbackAvailable = status == 'FAILED';
              _formGeneration++;
            }
          });
          if (status == 'PAID') {
            await context.read<ServiceProvider>().refreshService(
              widget.serviceId,
            );
            _returnAfterPayment();
          } else if (status == 'PENDING') {
            _startStatusPolling();
          }
        } catch (error) {
          if (!mounted) return;
          setState(() {
            _paying = false;
            _formProcessing = false;
            _waitingForStatus = _isPaymentOutcomeUncertain(error);
            _statusMessage = _waitingForStatus
                ? 'A tentativa ainda pode estar em processamento. Consulte o status antes de tentar outra cobrança.'
                : null;
            _error = _waitingForStatus
                ? null
                : error.toString().replaceFirst('Exception: ', '');
            _cashFallbackAvailable =
                error is MercadoPagoCardApiException &&
                error.code == 'MERCADOPAGO_CARD_PAYMENT_REJECTED';
            if (!_waitingForStatus) _formGeneration++;
          });
          if (_waitingForStatus) _startStatusPolling();
        }
        break;
    }
  }

  void _startStatusPolling() {
    _statusTimer?.cancel();
    _statusPollCount = 0;
    _statusTimer = Timer.periodic(_fallbackPollInterval, (_) {
      if (!mounted || !_waitingForStatus) return;
      PerfMonitor.countEvent('timer.payment.client_point_status_tick');
      _statusPollCount++;
      unawaited(_checkPaymentStatus());
    });
  }

  Future<void> _checkPaymentStatus() async {
    try {
      final result = await _cards.ridePaymentStatus(widget.serviceId);
      if (!mounted) return;
      final status = result['paymentStatus'] as String? ?? 'PENDING';
      if (status == 'PAID') {
        _statusTimer?.cancel();
        await context.read<ServiceProvider>().refreshService(widget.serviceId);
        _returnAfterPayment();
      } else if (status == 'FAILED' || status == 'REFUNDED') {
        _statusTimer?.cancel();
        setState(() {
          _waitingForStatus = false;
          _statusMessage = null;
          _error =
              'O pagamento não foi aprovado. Confira o cartão e tente novamente.';
          _cashFallbackAvailable = status == 'FAILED';
          _formGeneration++;
        });
      } else if (_statusPollCount >= 15) {
        _statusTimer?.cancel();
        setState(() {
          _waitingForStatus = false;
          _statusMessage =
              'A confirmação ainda está pendente. Consulte novamente antes de tentar outra cobrança.';
        });
      }
    } catch (error) {
      if (!mounted) return;
      _statusTimer?.cancel();
      setState(() {
        _waitingForStatus = false;
        _statusMessage =
            'Não foi possível confirmar o pagamento. Consulte novamente antes de tentar outra cobrança.';
        _error = null;
      });
    }
  }

  Future<void> _manualStatusCheck() async {
    setState(() {
      _waitingForStatus = true;
      _statusMessage = 'Consultando o Mercado Pago...';
      _error = null;
    });
    _startStatusPolling();
    await _checkPaymentStatus();
  }

  void _openRating() {
    if (!mounted) return;
    context.go('/client/rating/${widget.serviceId}');
  }

  void _returnAfterPayment() {
    if (_serviceStatus == 'COMPLETED') {
      _openRating();
    } else if (mounted) {
      context.go('/client/home');
    }
  }

  Future<void> _useCashFallback() async {
    final serviceProvider = context.read<ServiceProvider>();
    setState(() {
      _paying = true;
      _error = null;
    });
    try {
      await _cards.useCashAfterRideCardDecline(widget.serviceId);
      await serviceProvider.refreshService(widget.serviceId);
      if (!mounted) return;
      context.go('/client/home');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _paying = false;
        _error = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final card = _card;
    return Scaffold(
      backgroundColor: BrandColors.background,
      appBar: AppBar(
        title: const Text('Pagar corrida'),
        leading: IconButton(
          tooltip: 'Voltar',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.go('/client/home'),
        ),
      ),
      body: _loading
          ? const Center(child: ClientListCardSkeletonList(itemCount: 1))
          : ListView(
              padding: EdgeInsets.fromLTRB(
                AppAppearance.pageGutter(context),
                AppAppearance.spacing16,
                AppAppearance.pageGutter(context),
                AppAppearance.spacing32,
              ),
              children: [
                if (_amount != null)
                  Card(
                    child: ListTile(
                      leading: const Icon(
                        Icons.directions_car_rounded,
                        color: BrandColors.primary,
                      ),
                      title: const Text('Total da corrida'),
                      subtitle: Text('R\$ ${_amount!.toStringAsFixed(2)}'),
                    ),
                  ),
                const SizedBox(height: AppAppearance.layoutSize8),
                if (_error != null) _errorCard(_error!),
                if (_statusMessage != null) ...[
                  _errorCard(_statusMessage!),
                  if (!_waitingForStatus)
                    Padding(
                      padding: const EdgeInsets.only(
                        top: AppAppearance.spacing8,
                      ),
                      child: OutlinedButton(
                        onPressed: _manualStatusCheck,
                        child: const Text('Consultar pagamento'),
                      ),
                    ),
                ],
                if (card == null || _publicKey == null) ...[
                  _errorCard(
                    card == null
                        ? 'Nenhum cartão está salvo para esta conta.'
                        : 'O pagamento com cartão Mercado Pago não está configurado.',
                  ),
                  const SizedBox(height: AppAppearance.layoutSize8),
                  FilledButton(
                    onPressed: _manageCard,
                    style: AppAppearance.filledButtonStyle(
                      minimumSize: const Size.fromHeight(
                        AppAppearance.layoutSize52,
                      ),
                      backgroundColor: BrandColors.primary,
                      foregroundColor: AppAppearance.paletteWhite,
                      disabledForegroundColor: AppAppearance.paletteWhite,
                    ),
                    child: const Text('Gerenciar cartão'),
                  ),
                ] else if (!_waitingForStatus && _statusMessage == null) ...[
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.credit_card_rounded),
                      title: Text('Cartão •••• ${card['last4'] ?? '----'}'),
                      subtitle: const Text('Informe o CVV do cartão'),
                    ),
                  ),
                  const SizedBox(height: AppAppearance.layoutSize8),
                  SizedBox(
                    height: AppAppearance.layoutSize210,
                    child: MercadoPagoCardFields(
                      key: ValueKey(_formGeneration),
                      html: mercadoPagoCardFormHtml(
                        publicKey: _publicKey!,
                        mode: 'pay',
                        cardId: card['id'] as String?,
                        paymentMethodId: card['paymentMethodId'] as String?,
                      ),
                      onMessage: _handleFormMessage,
                    ),
                  ),
                  if (_paying || _formProcessing) ...[
                    const SizedBox(height: AppAppearance.layoutSize8),
                    const LinearProgressIndicator(),
                  ],
                ],
                if (_cashFallbackAvailable) ...[
                  const SizedBox(height: AppAppearance.layoutSize12),
                  OutlinedButton.icon(
                    onPressed: _paying ? null : _useCashFallback,
                    icon: const Icon(Icons.payments_outlined),
                    label: const Text('Trocar para dinheiro'),
                    style: AppAppearance.outlinedButtonStyle(
                      minimumSize: const Size.fromHeight(
                        AppAppearance.layoutSize48,
                      ),
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: AppAppearance.spacing8),
                    child: Text(
                      'O motorista confirmará o recebimento do dinheiro no app. Pagamentos pendentes não podem ser trocados para evitar cobrança dupla.',
                      style: TextStyle(
                        color: BrandColors.muted,
                        fontSize: AppAppearance.fontSizeCaption,
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: AppAppearance.layoutSize12),
                const Text(
                  'A cobrança é processada pela conta Mercado Pago do motorista. A plataforma retém R\$ 0,50 da corrida.',
                  style: TextStyle(
                    color: BrandColors.muted,
                    fontSize: AppAppearance.fontSizeCaption,
                  ),
                ),
              ],
            ),
    );
  }
}

Widget _errorCard(String message) => Container(
  width: double.infinity,
  padding: const EdgeInsets.all(AppAppearance.spacing14),
  decoration: BoxDecoration(
    color: AppAppearance.warningSurface,
    borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
    border: Border.all(color: AppAppearance.rideWarningBorder),
  ),
  child: Text(
    message,
    style: const TextStyle(color: AppAppearance.rideWarningText),
  ),
);
