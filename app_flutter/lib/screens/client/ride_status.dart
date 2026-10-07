import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../../widgets/osm_map.dart';
import 'package:provider/provider.dart';
import '../../providers/service_provider.dart';
import '../../models/service_model.dart';
import '../../services/ws_service.dart';
import 'package:go_router/go_router.dart';
import '../../theme/brand_theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/maps_service.dart';
import 'ride_rating.dart';
import '../../constants/api_config.dart';
import '../../widgets/pix_payment_dialog.dart';
import '../../widgets/mercado_pago_card_fields.dart';
import '../../widgets/mercado_pago_card_fields_html.dart';
import '../../widgets/notifying_driver_card.dart';
import '../../utils/address_format.dart';

class RideStatusScreen extends StatefulWidget {
  final String serviceId;
  const RideStatusScreen({super.key, required this.serviceId});

  @override
  State<RideStatusScreen> createState() => _RideStatusScreenState();
}

class _RideStatusScreenState extends State<RideStatusScreen> {
  late WsService _ws;
  Timer? _pollTimer;
  late final MapsService _maps;
  final MapController _mapController = MapController();
  List<LatLng> _driverRoute = const [];
  String? _driverRouteKey;

  /// Garante que o modal de avaliação apareça apenas uma vez por viagem.
  bool _ratingShown = false;

  /// Trava o processamento de fim de viagem enquanto um checkout está em
  /// andamento, evitando abrir dois checkouts/avaliações no polling.
  bool _completionHandled = false;
  bool _paymentPromptShown = false;
  bool _changingPaymentMethod = false;
  bool _driverCancellationShown = false;
  String? _driverCancellationReason;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    _maps = MapsService(tokenProvider: () => auth.token);
    _ws = WsService(
      tokenProvider: () => auth.token,
      serviceId: widget.serviceId,
    );
    _ws.connect();
    _ws.listen('service:status', (data) {
      if (data['serviceId'] == widget.serviceId) {
        final status = data['status'] as String? ?? '';
        final message = switch (status) {
          'MISSED_PICKUP' => 'O motorista passou do ponto de embarque.',
          'ARRIVED' => 'O motorista chegou. Aguarde o embarque.',
          'IN_PROGRESS' => 'Embarque confirmado. Boa viagem!',
          _ => 'Status: $status',
        };
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
        _refreshRide();
        // Quando a viagem é concluída, o fluxo de pagamento é disparado. A
        // avaliação só aparece depois que o pagamento é confirmado (PAID).
        if (status == 'COMPLETED') _onRideCompleted();
      }
    });
    _ws.listen('service:requeued', (data) {
      if (data['serviceId'] == widget.serviceId && mounted) {
        _driverCancellationShown = false;
        _driverCancellationReason = null;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Pedido mantido. Buscando outro motorista.'),
            backgroundColor: BrandColors.primary,
          ),
        );
        _refreshRide();
      }
    });
    _ws.listen('service:accepted', (data) {
      if (data['serviceId'] == widget.serviceId && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Motorista aceitou sua corrida.')),
        );
        _refreshRide();
      }
    });
    // Sessão morta (close 1008): limpa credenciais e volta ao login.
    _ws.listen('session:invalid', (_) => _forceLogout());
    _ws.listen('location:update', (data) {
      if (data['serviceId'] == widget.serviceId &&
          (data['role'] == null || data['role'] == 'PROVIDER') &&
          mounted) {
        context.read<ServiceProvider>().updateDriverLocationLocally(
          widget.serviceId,
          (data['lat'] as num).toDouble(),
          (data['lng'] as num).toDouble(),
          speedKmh: (data['speedKmh'] as num?)?.toDouble(),
          locationUpdatedAt: DateTime.tryParse(
            data['updatedAt'] as String? ?? '',
          ),
        );
      }
    });
    _ws.listen('service:waiting', (data) {
      if (data['serviceId'] == widget.serviceId && mounted) _refreshRide();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshRide());
    _pollTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _refreshRide(),
    );
  }

  Future<void> _refreshRide() async {
    if (!mounted) return;
    try {
      final request = await context.read<ServiceProvider>().refreshService(
        widget.serviceId,
      );
      if (request != null) {
        if ([
          'PENDING',
          'OFFERED',
          'COMPLETED',
          'CANCELLED',
        ].contains(request.status)) {
          _driverCancellationShown = false;
          _driverCancellationReason = null;
        }
        await _refreshDriverRoute(request);
      }
      // Viagem concluída: garante primeiro o pagamento (PIX/cartão). O modal
      // de avaliação só é exibido depois que `paymentStatus` virar PAID.
      if (request?.status == 'COMPLETED') {
        await _onRideCompleted(request);
      }
    } catch (_) {
      // The WebSocket remains available if a temporary poll fails.
    }
  }

  Future<bool> _maybeStartOnlinePayment(ServiceRequest request) async {
    if (_paymentPromptShown ||
        request.status != 'COMPLETED' ||
        request.paymentStatus == 'PAID') {
      return true;
    }

    _paymentPromptShown = true;
    if (request.paymentMethod == 'PIX') return _startPixPayment(request);
    if (request.paymentMethod == 'CARD') return _startCardPayment(request);
    if (request.paymentMethod == 'MERCADOPAGO_SANDBOX') {
      return _startMercadoPagoSandboxPayment(request);
    }
    return true;
  }

  Future<bool> _startMercadoPagoSandboxPayment(ServiceRequest request) async {
    try {
      final services = context.read<ServiceProvider>();
      for (var attempt = 0; attempt < 3; attempt++) {
        final cardContext = await services.getMercadoPagoSandboxRideCards(
          request.id,
        );
        if (!mounted) return false;
        final rawCards = cardContext['cards'];
        final cards = rawCards is List
            ? rawCards
                  .whereType<Map>()
                  .map((card) => Map<String, dynamic>.from(card))
                  .toList(growable: false)
            : <Map<String, dynamic>>[];
        final publicKey = cardContext['publicKey'];
        if (publicKey is! String || publicKey.isEmpty) {
          throw Exception(
            'O Mercado Pago não retornou a chave segura do motorista',
          );
        }
        final bridgeId = DateTime.now().microsecondsSinceEpoch.toString();
        final tokenResult = await showDialog<Map<String, dynamic>>(
          context: context,
          barrierDismissible: false,
          builder: (dialogContext) {
            return AlertDialog(
              title: const Text('Pagamento seguro · sandbox'),
              content: SizedBox(
                width: 420,
                height: 540,
                child: MercadoPagoCardFields(
                  key: ValueKey(bridgeId),
                  html: mercadoPagoSandboxCardFieldsHtml(
                    publicKey: publicKey,
                    cards: cards,
                    bridgeId: kIsWeb ? bridgeId : null,
                    parentOrigin: kIsWeb ? Uri.base.origin : null,
                  ),
                  onMessage: (rawMessage) async {
                    final decoded = jsonDecode(rawMessage);
                    if (decoded is! Map<String, dynamic>) return;
                    final type = decoded['type'];
                    try {
                      if (type == 'save_card') {
                        final token = decoded['token'];
                        final paymentMethodId = decoded['paymentMethodId'];
                        if (token is! String || paymentMethodId is! String) {
                          throw Exception(
                            'O Mercado Pago não retornou o token do cartão',
                          );
                        }
                        await services.saveMercadoPagoSandboxRideCard(
                          request.id,
                          token: token,
                          paymentMethodId: paymentMethodId,
                          idempotencyKey: 'save:${request.id}:$bridgeId',
                        );
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop({'saved': true});
                        }
                      } else if (type == 'payment_token') {
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop(decoded);
                        }
                      }
                    } catch (error) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              error.toString().replaceFirst('Exception: ', ''),
                            ),
                          ),
                        );
                      }
                    }
                  },
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancelar'),
                ),
              ],
            );
          },
        );
        if (!mounted || tokenResult == null) return false;
        if (tokenResult['saved'] == true) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Cartão salvo para este motorista. Informe o CVV para concluir o pagamento.',
              ),
            ),
          );
          continue;
        }
        final token = tokenResult['token'];
        final cardId = tokenResult['cardId'];
        final paymentMethodId = tokenResult['paymentMethodId'];
        final identificationNumber = tokenResult['identificationNumber'];
        if (token is! String ||
            cardId is! String ||
            paymentMethodId is! String ||
            identificationNumber is! String) {
          throw Exception('Não foi possível preparar o pagamento do cartão');
        }
        final payment = await services.createMercadoPagoSandboxRidePayment(
          request.id,
          method: 'card',
          idempotencyKey: 'ride:${request.id}:mercadopago:card:$bridgeId',
          cardId: cardId,
          cardToken: token,
          paymentMethodId: paymentMethodId,
          identificationNumber: identificationNumber,
        );
        await _refreshRide();
        if (payment['paymentStatus'] != 'PAID' && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'O Mercado Pago está confirmando o cartão. O status será atualizado automaticamente.',
              ),
            ),
          );
        }
        return payment['paymentStatus'] == 'PAID';
      }
      throw Exception(
        'Não foi possível concluir o pagamento. Tente novamente.',
      );
    } catch (error) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
          action: SnackBarAction(
            label: 'Tentar novamente',
            onPressed: () {
              _paymentPromptShown = false;
              unawaited(_startMercadoPagoSandboxPayment(request));
            },
          ),
        ),
      );
      return false;
    }
  }

  Future<bool> _startMercadoPagoSandboxPixPayment(
    ServiceRequest request,
  ) async {
    try {
      final payment = await context
          .read<ServiceProvider>()
          .createMercadoPagoSandboxRidePayment(
            request.id,
            method: 'pix',
            idempotencyKey:
                'ride:${request.id}:mercadopago:pix:${DateTime.now().microsecondsSinceEpoch}',
          );
      if (!mounted) return false;
      final pix = payment['pix'] as Map<String, dynamic>?;
      final qrCode = pix?['qr_code'] as String?;
      if (qrCode == null || qrCode.isEmpty) {
        throw Exception('O Mercado Pago não retornou o QR Code Pix');
      }
      await showDialog<void>(
        context: context,
        builder: (_) => PixPaymentDialog(
          qrCodeBase64: pix?['qr_code_base64'] as String?,
          qrCodeText: qrCode,
          amount:
              (payment['amount'] as num?)?.toDouble() ?? request.finalAmount,
          onPaymentConfirmed: () => _refreshRide(),
        ),
      );
      await _refreshRide();
      return true;
    } catch (error) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
          action: SnackBarAction(
            label: 'Tentar novamente',
            onPressed: () {
              _paymentPromptShown = false;
              unawaited(_startMercadoPagoSandboxPixPayment(request));
            },
          ),
        ),
      );
      return false;
    }
  }

  Future<bool> _startPixPayment(ServiceRequest request) async {
    try {
      final checkout = await context
          .read<ServiceProvider>()
          .createPaymentCheckout(request.id);
      if (!mounted) return false;
      final pix = checkout['pix'] as Map<String, dynamic>?;
      if (pix == null || (pix['qrCode'] as String?)?.isEmpty != false) {
        throw Exception('O Mercado Pago não retornou o QR Code Pix');
      }
      await showDialog<void>(
        context: context,
        builder: (_) => PixPaymentDialog(
          qrCodeBase64: pix['qrCodeBase64'] as String?,
          qrCodeText: pix['qrCode'] as String,
          amount:
              (checkout['amount'] as num?)?.toDouble() ?? request.finalAmount,
          onPaymentConfirmed: () => _refreshRide(),
        ),
      );
      return true;
    } catch (error) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
          action: SnackBarAction(
            label: 'Tentar novamente',
            onPressed: () => unawaited(_retryPixPayment(request)),
          ),
        ),
      );
      return false;
    }
  }

  Future<void> _retryPixPayment(ServiceRequest request) async {
    final succeeded = await _startPixPayment(request);
    if (succeeded && mounted) GoRouter.of(context).go('/client/home');
  }

  Future<bool> _startCardPayment(ServiceRequest request) async {
    try {
      if (request.paymentStatus == 'AUTHORIZED') {
        final checkout = await context
            .read<ServiceProvider>()
            .createPaymentCheckout(request.id);
        if (!mounted) return false;
        await _refreshRide();
        if (!mounted) return false;
        final status = checkout['paymentStatus'];
        if (status == 'PENDING') {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('A captura do cartão está em processamento.'),
            ),
          );
        }
        return status == 'PAID';
      }
      final checkout = await GoRouter.of(
        context,
      ).push<Map<String, dynamic>>('/client/card-payment/${request.id}');
      if (!mounted) return false;
      await _refreshRide();
      if (!mounted) return false;
      final status = checkout?['paymentStatus'];
      if (status == 'PENDING') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Pagamento em processamento. A confirmação será atualizada pelo Mercado Pago.',
            ),
          ),
        );
      } else if (status == 'FAILED') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('O cartão não foi aprovado.'),
            action: SnackBarAction(
              label: 'Tentar novamente',
              onPressed: () => unawaited(_retryCardPayment(request)),
            ),
          ),
        );
      }
      return true;
    } catch (error) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
          action: SnackBarAction(
            label: 'Tentar novamente',
            onPressed: () => unawaited(_retryCardPayment(request)),
          ),
        ),
      );
      return false;
    }
  }

  Future<void> _retryCardPayment(ServiceRequest request) async {
    await _startCardPayment(request);
  }

  Future<void> _changePaymentMethod(ServiceRequest request) async {
    String selectedMethod = 'PIX';
    final method = await showDialog<String>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Escolha outra forma de pagamento'),
          content: RadioGroup<String>(
            groupValue: selectedMethod,
            onChanged: (value) {
              if (value == null) return;
              setDialogState(() => selectedMethod = value);
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RadioListTile<String>(
                  value: 'PIX',
                  title: const Text('Pix'),
                  subtitle: const Text(
                    'Pague pelo QR Code após a conclusão da viagem.',
                  ),
                  contentPadding: EdgeInsets.zero,
                  minTileHeight: 72,
                ),
                RadioListTile<String>(
                  value: 'DIRECT',
                  title: const Text('Direto com o motorista'),
                  subtitle: const Text(
                    'Pague ao motorista no final da viagem.',
                  ),
                  contentPadding: EdgeInsets.zero,
                  minTileHeight: 72,
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Voltar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, selectedMethod),
              child: const Text('Continuar'),
            ),
          ],
        ),
      ),
    );
    if (method == null || !mounted) return;

    setState(() => _changingPaymentMethod = true);
    try {
      await context.read<ServiceProvider>().changeRidePaymentMethod(
        request.id,
        method,
      );
      if (!mounted) return;
      await _refreshRide();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            method == 'PIX'
                ? 'Pix selecionado. Você pagará após a conclusão da viagem.'
                : 'Pagamento direto selecionado. Pague ao motorista no final.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
          action: SnackBarAction(
            label: 'Tentar novamente',
            onPressed: () => unawaited(_changePaymentMethod(request)),
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _changingPaymentMethod = false);
    }
  }

  /// Orquestra o fim da viagem: pagamento primeiro, avaliação depois.
  ///
  /// - Se o pagamento já está `PAID`, abre a avaliação imediatamente.
  /// - Se ainda não está, dispara o checkout (PIX/cartão) e espera a
  ///   confirmação; só então abre a avaliação.
  /// - Se o passageiro não concluir o pagamento, a avaliação fica bloqueada
  ///   (o backend também recusa com 409).
  Future<void> _onRideCompleted([ServiceRequest? known]) async {
    if (!mounted || _completionHandled) return;
    _completionHandled = true;
    try {
      var request = known ?? context.read<ServiceProvider>().currentRequest;
      if (request == null || request.id != widget.serviceId) {
        request = await context.read<ServiceProvider>().refreshService(
          widget.serviceId,
        );
      }
      if (!mounted || request == null) return;

      if (request.paymentStatus != 'PAID') {
        final left = await _maybeStartOnlinePayment(request);
        if (!mounted) return;
        // Sem pagamento confirmado não há avaliação.
        if (!left) return;
        final updated = await context.read<ServiceProvider>().refreshService(
          widget.serviceId,
        );
        if (!mounted) return;
        request = updated ?? request;
        if (request.paymentStatus != 'PAID') return;
      }

      if (_ratingShown) return;
      _ratingShown = true;
      await _showRatingModal();
    } finally {
      // Libera a trava para que o polling tente novamente a cada ciclo,
      // caso o pagamento ainda não tenha sido confirmado.
      _completionHandled = false;
    }
  }

  /// Exibe o modal de avaliação do motorista de forma automática.
  /// Só é chamado por [_onRideCompleted], isto é, com pagamento confirmado.
  Future<void> _showRatingModal() async {
    if (!mounted) return;
    await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => AlertDialog(
        content: SizedBox(
          width: double.maxFinite,
          child: RideRatingForm(
            serviceId: widget.serviceId,
            onRatingSubmitted: () {
              Navigator.pop(dialogContext);
            },
          ),
        ),
      ),
    );
    if (mounted) GoRouter.of(context).go('/client/home');
  }

  Future<void> _refreshDriverRoute(ServiceRequest request) async {
    final driver = request.assignedDriver;
    if (driver?.lat == null ||
        driver?.lng == null ||
        ![
          'ACCEPTED',
          'MISSED_PICKUP',
          'ARRIVED',
          'IN_PROGRESS',
        ].contains(request.status)) {
      return;
    }
    final targetLat = request.status == 'IN_PROGRESS'
        ? request.destLat
        : request.originLat;
    final targetLng = request.status == 'IN_PROGRESS'
        ? request.destLng
        : request.originLng;
    if (targetLat == null || targetLng == null) return;
    final key =
        '${driver!.lat!.toStringAsFixed(4)}:${driver.lng!.toStringAsFixed(4)}:${request.status}:$targetLat:$targetLng';
    if (key == _driverRouteKey) return;
    _driverRouteKey = key;
    final points = await _maps.getRoute(
      originLat: driver.lat!,
      originLng: driver.lng!,
      destLat: targetLat,
      destLng: targetLng,
    );
    if (!mounted || key != _driverRouteKey) return;
    final calculatedRoute = points
        .map((point) => LatLng(point.lat, point.lng))
        .toList();
    if (calculatedRoute.length < 2) {
      calculatedRoute
        ..clear()
        ..add(LatLng(driver.lat!, driver.lng!))
        ..add(LatLng(targetLat, targetLng));
    }

    final trimmedRoute = _trimRouteFromDriver(
      calculatedRoute,
      LatLng(driver.lat!, driver.lng!),
    );

    setState(() => _driverRoute = trimmedRoute);
    fitMapToPoints(_mapController, [
      LatLng(driver.lat!, driver.lng!),
      LatLng(targetLat, targetLng),
      if (request.status != 'IN_PROGRESS')
        LatLng(request.originLat, request.originLng),
      if (request.status != 'IN_PROGRESS' &&
          request.destLat != null &&
          request.destLng != null)
        LatLng(request.destLat!, request.destLng!),
      ..._driverRoute,
    ]);
  }

  List<LatLng> _trimRouteFromDriver(List<LatLng> route, LatLng driverPosition) {
    if (route.length < 2) return route;

    var bestIndex = 0;
    var bestDistance = double.infinity;

    for (var i = 0; i < route.length; i++) {
      final distance = _haversineKm(route[i], driverPosition);
      if (distance < bestDistance) {
        bestDistance = distance;
        bestIndex = i;
      }
    }

    final trimmed = route.sublist(bestIndex);
    if (trimmed.isEmpty) return route;

    final firstDistance = _haversineKm(trimmed.first, driverPosition);
    if (firstDistance > 0.02) {
      return [driverPosition, ...trimmed];
    }
    return trimmed;
  }

  /// Chamado quando o servidor fecha o WS com 1008 (sessão inválida):
  /// faz logout local e redireciona para o login.
  Future<void> _forceLogout() async {
    if (!mounted) return;
    await context.read<AuthProvider>().logout();
    if (!mounted) return;
    if (context.mounted) context.go('/login');
  }

  @override
  void dispose() {
    _ws.dispose();
    _pollTimer?.cancel();
    _maps.dispose();
    _mapController.dispose();
    super.dispose();
  }

  /// Mostra o diálogo de confirmação de cancelamento da viagem.
  ///
  /// Devolve o motivo informado (possivelmente vazio) ao confirmar e `null`
  /// quando o passageiro decide manter a viagem.
  Future<void> _showCancelDialog(ServiceRequest request) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _CancelRideDialog(request: request),
    );
    if (reason == null || !mounted) return;
    await _cancelRide(reason.trim());
  }

  /// Cancela a viagem atual através da API.
  Future<void> _cancelRide([String? reason]) async {
    final provider = context.read<ServiceProvider>();
    final before = provider.currentRequest;
    final wasInProgress = before != null && before.status == 'IN_PROGRESS';
    final rideTotal = before == null
        ? 0.0
        : (before.finalAmount > 0
              ? before.finalAmount
              : (before.suggestedPrice ?? before.baseFare ?? 0.0));
    try {
      await provider.updateStatus(
        widget.serviceId,
        'CANCELLED',
        // O backend exige motivo com no mínimo 3 caracteres quando presente.
        reason: (reason == null || reason.isEmpty) ? null : reason,
      );
      if (!mounted) return;
      final cancelled = provider.currentRequest;
      final compensation = cancelled?.cancellationFee ?? 0.0;
      final messages = <String>['Viagem cancelada com sucesso.'];
      if (wasInProgress && rideTotal > 0) {
        messages.add(
          'Taxa de cancelamento: R\$ ${rideTotal.toStringAsFixed(2)} '
          '(valor total da viagem).',
        );
      }
      if (compensation > 0) {
        messages.add(
          'O motorista recebeu R\$ ${compensation.toStringAsFixed(2)} '
          'como compensacao.',
        );
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            messages.join(' '),
            style: const TextStyle(color: BrandColors.ink),
          ),
          backgroundColor: BrandColors.success,
        ),
      );
      GoRouter.of(context).go('/client/home');
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível cancelar: ${e.toString()}'),
          backgroundColor: BrandColors.error,
        ),
      );
    }
  }

  void _showSos() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFFB42318),
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.emergency_rounded,
                size: 48,
                color: Colors.white,
              ),
              const SizedBox(height: 12),
              const Text(
                'Botão SOS',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Em caso de emergência, toque para compartilhar sua localização em tempo real com seus contatos de confiança.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white70, fontSize: 14),
              ),
              const SizedBox(height: 20),
              ElevatedButton(
                onPressed: () {
                  Navigator.pop(sheetContext);
                  Future<void>.delayed(const Duration(milliseconds: 350), () {
                    if (!mounted) return;
                    ScaffoldMessenger.of(context)
                      ..hideCurrentSnackBar()
                      ..showSnackBar(
                        const SnackBar(
                          content: Text(
                            'SOS acionado — localização compartilhada com contatos de confiança',
                          ),
                          backgroundColor: Color(0xFFB42318),
                          duration: Duration(seconds: 5),
                        ),
                      );
                  });
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: const Color(0xFFB42318),
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text(
                  'Compartilhar localização',
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: () => Navigator.pop(sheetContext),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white70,
                  side: const BorderSide(color: Colors.white54),
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                child: const Text('Cancelar'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final service = context.watch<ServiceProvider>();
    final request = service.requests
        .where((r) => r.id == widget.serviceId)
        .firstOrNull;
    if (request == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Acompanhamento')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Acompanhamento'),
        actions: [
          IconButton(
            icon: const Icon(Icons.share_rounded),
            tooltip: 'Compartilhar viagem',
            onPressed: () {
              final driver = request.assignedDriver;
              String status = _statusLabel(request.status);
              String shareText = driver != null
                  ? 'Estou numa viagem do VeloDireto: $status\nVeículo: ${driver.vehicleType == 'moto' ? 'Moto' : 'Carro'} ${driver.vehicleColor ?? ''} ${driver.vehicleModel ?? ''}\nPlaca: ${driver.vehiclePlate ?? 'N/A'}\nDe: ${request.originAddress} até ${request.destAddress ?? 'N/A'}'
                  : 'Estou numa viagem do VeloDireto: $status\nDe: ${request.originAddress} até ${request.destAddress ?? 'N/A'}';
              SharePlus.instance.share(ShareParams(text: shareText));
            },
          ),
        ],
      ),
      floatingActionButton:
          request.status != 'COMPLETED' && request.status != 'CANCELLED'
          ? FloatingActionButton(
              backgroundColor: const Color(0xFFB42318),
              heroTag: 'rideSosButton',
              onPressed: _showSos,
              child: const Icon(
                Icons.emergency_rounded,
                color: Colors.white,
                size: 28,
              ),
            )
          : null,
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'SUA VIAGEM',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
                color: BrandColors.primary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              request.title,
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w900,
                color: BrandColors.ink,
                letterSpacing: -0.8,
              ),
            ),
            const SizedBox(height: 16),
            if (_driverCancellationShown ||
                (request.status == 'PENDING' &&
                    _driverCancellationReason != null)) ...[
              _driverCancelledCard(request),
              const SizedBox(height: 16),
            ],
            SoftCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _rideSummaryCard(request),
                  const SizedBox(height: 18),
                  if (request.status == 'PAYMENT_AUTHORIZING' &&
                      request.paymentMethod == 'CARD' &&
                      request.paymentStatus == 'FAILED') ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF4E5),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFF4C27A)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'O cartão não foi aprovado',
                            style: TextStyle(
                              fontWeight: FontWeight.w800,
                              color: BrandColors.ink,
                            ),
                          ),
                          const SizedBox(height: 6),
                          const Text(
                            'A corrida ainda não foi enviada aos motoristas. '
                            'Escolha Pix ou pagamento direto para continuar '
                            'com esta mesma solicitação.',
                            style: TextStyle(color: BrandColors.muted),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: _changingPaymentMethod
                                ? null
                                : () =>
                                      unawaited(_changePaymentMethod(request)),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(52),
                            ),
                            child: _changingPaymentMethod
                                ? const SizedBox(
                                    width: 22,
                                    height: 22,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Text('Mudar forma de pagamento'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  if (request.startPin != null &&
                      request.startPin!.isNotEmpty &&
                      ['ACCEPTED', 'ARRIVED'].contains(request.status)) ...[
                    _startPinCard(request.startPin!),
                    const SizedBox(height: 14),
                  ],
                  _addressRow(
                    Icons.radio_button_checked,
                    'Origem',
                    request.originAddress,
                    BrandColors.primary,
                  ),
                  const Padding(
                    padding: EdgeInsets.only(left: 11),
                    child: SizedBox(
                      height: 20,
                      child: VerticalDivider(color: BrandColors.surfaceHigh),
                    ),
                  ),
                  _addressRow(
                    Icons.location_on,
                    'Destino',
                    request.destAddress,
                    BrandColors.secondary,
                  ),
                  if (request.assignedDriver != null) ...[
                    const SizedBox(height: 18),
                    _driverProgress(request, request.assignedDriver!),
                    const SizedBox(height: 14),
                    if (request.assignedDriver!.lat != null &&
                        request.assignedDriver!.lng != null)
                      _driverMap(request, request.assignedDriver!),
                    const SizedBox(height: 14),
                    _driverCard(request.assignedDriver!),
                  ],
                  // Antes do aceite não existe `assignedDriver`: mostramos quem
                  // já foi notificado, com o veículo e o círculo pulsante.
                  if (request.assignedDriver == null &&
                      request.notifiedDrivers.isNotEmpty &&
                      (request.status == 'PENDING' ||
                          request.status == 'OFFERED')) ...[
                    const SizedBox(height: 18),
                    NotifyingDriverCard(
                      drivers: request.notifiedDrivers,
                      statusLabel: _statusLabel(request.status),
                    ),
                  ],
                  if ((request.baseFare ?? request.suggestedPrice) != null) ...[
                    const SizedBox(height: 16),
                    Text(
                      'Tarifa-base',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 1,
                        color: BrandColors.muted,
                      ),
                    ),
                    Text(
                      'R\$ ${(request.baseFare ?? request.suggestedPrice!).toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w900,
                        color: BrandColors.primary,
                      ),
                    ),
                  ],
                  if (request.fareAdjustments.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Adicionais',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    ...request.fareAdjustments.map(
                      (adjustment) => Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          '${adjustment.reason}: R\$ ${adjustment.amount.toStringAsFixed(2)}',
                        ),
                      ),
                    ),
                  ],
                  if (request.status == 'COMPLETED') ...[
                    const SizedBox(height: 12),
                    Text(
                      'Total final: R\$ ${request.finalAmount.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w900,
                        color: BrandColors.primary,
                      ),
                    ),
                    if (request.paymentStatus != 'PAID' &&
                        request.paymentMethod == 'PIX') ...[
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        onPressed: () => _startPixPayment(request),
                        icon: const Icon(Icons.pix_rounded),
                        label: const Text('Pagar com Pix'),
                        style: FilledButton.styleFrom(
                          backgroundColor: BrandColors.success,
                          foregroundColor: BrandColors.ink,
                          minimumSize: const Size.fromHeight(52),
                        ),
                      ),
                    ],
                    if (request.paymentStatus != 'PAID' &&
                        request.paymentMethod == 'CARD') ...[
                      const SizedBox(height: 14),
                      const Text(
                        'O pagamento com cartão será aberto após a tokenização segura do cartão.',
                        style: TextStyle(color: BrandColors.muted),
                      ),
                    ],
                    if (request.paymentStatus != 'PAID' &&
                        request.paymentMethod == 'MERCADOPAGO_SANDBOX') ...[
                      const SizedBox(height: 14),
                      FilledButton.icon(
                        onPressed: () =>
                            _startMercadoPagoSandboxPayment(request),
                        icon: const Icon(Icons.credit_card_rounded),
                        label: Text(
                          request.paymentStatus == 'FAILED'
                              ? 'Tentar pagar com cartão de teste'
                              : 'Pagar com cartão Mercado Pago (sandbox)',
                        ),
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () =>
                            _startMercadoPagoSandboxPixPayment(request),
                        icon: const Icon(Icons.pix_rounded),
                        label: const Text(
                          'Pagar com Pix Mercado Pago (sandbox)',
                        ),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(52),
                        ),
                      ),
                    ],
                  ],
                  if (request.status == 'ARRIVED') ...[
                    const SizedBox(height: 16),
                    _pickupPreview(request),
                    const SizedBox(height: 12),
                    _waitingPanel(request),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 24),
            if (request.status != 'COMPLETED' && request.status != 'CANCELLED')
              OutlinedButton.icon(
                onPressed: () => _showCancelDialog(request),
                icon: const Icon(Icons.cancel_rounded),
                label: const Text('Cancelar viagem'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  backgroundColor: Colors.black,
                  minimumSize: const Size.fromHeight(54),
                  side: const BorderSide(color: Colors.black, width: 1.5),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
              ),
            if (request.status == 'COMPLETED')
              FilledButton.icon(
                onPressed: () => context.push('/client/rating/${request.id}'),
                icon: const Icon(Icons.star_rounded),
                style: FilledButton.styleFrom(
                  backgroundColor: BrandColors.primary,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(54),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                  ),
                ),
                label: const Text('Avaliar serviço'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _driverCancelledCard(ServiceRequest request) {
    final reason =
        _driverCancellationReason ??
        'O motorista cancelou a viagem. Estamos procurando outro motorista.';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF1F1),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFEBC3C3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: const [
              Icon(Icons.error_outline_rounded, color: Color(0xFFB42318)),
              SizedBox(width: 8),
              Text(
                'Corrida cancelada pelo motorista',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w900,
                  color: Color(0xFFB42318),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            reason,
            style: const TextStyle(
              fontSize: 14,
              color: Color(0xFF7A1F1F),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () {
                    _driverCancellationShown = false;
                    _driverCancellationReason = null;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Buscando outro motorista para você...'),
                        backgroundColor: BrandColors.primary,
                      ),
                    );
                    _refreshRide();
                  },
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Buscar outro motorista'),
                  style: FilledButton.styleFrom(
                    backgroundColor: BrandColors.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () => _showCancelDialog(request),
              icon: const Icon(Icons.cancel_rounded),
              label: const Text('Cancelar viagem'),
              style: OutlinedButton.styleFrom(
                foregroundColor: Colors.black,
                side: const BorderSide(color: Colors.black, width: 1.2),
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _waitingPanel(ServiceRequest request) {
    final remaining = request.waitingFreeUntil == null
        ? Duration.zero
        : request.waitingFreeUntil!.difference(DateTime.now());
    final freeSeconds = remaining.inSeconds.clamp(0, 120);
    final fee = request.waitingFee;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: fee > 0 ? const Color(0xFFFFF4E5) : const Color(0xFFEAF7F0),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            fee > 0
                ? 'Motorista aguardando com cobrança'
                : 'Motorista aguardando',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Text(
            freeSeconds > 0
                ? 'Tempo gratuito restante: ${freeSeconds ~/ 60}:${(freeSeconds % 60).toString().padLeft(2, '0')}'
                : 'A espera já começou a ser cobrada.',
          ),
          if (fee > 0)
            Text(
              'Valor da espera: R\$ ${fee.toStringAsFixed(2).replaceAll('.', ',')}',
            ),
        ],
      ),
    );
  }

  Widget _pickupPreview(ServiceRequest request) {
    final token = context.read<AuthProvider>().token;
    final uri =
        '${ApiConfig.baseUrl}/geo/streetview/photo?lat=${request.originLat}&lng=${request.originLng}&width=640&height=320';
    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: AspectRatio(
        aspectRatio: 2,
        child: Image.network(
          uri,
          fit: BoxFit.cover,
          headers: token == null ? null : {'Authorization': 'Bearer $token'},
          errorBuilder: (_, _, _) => Container(
            color: const Color(0xFFE8EDF5),
            alignment: Alignment.center,
            child: const Text('Foto do local indisponível; veja o mapa.'),
          ),
        ),
      ),
    );
  }

  Widget _rideSummaryCard(ServiceRequest request) {
    final isMoto = request.category.toLowerCase().contains('moto');
    final progress = switch (request.status) {
      'PENDING' || 'OFFERED' => .12,
      'ACCEPTED' || 'MISSED_PICKUP' => .35,
      'ARRIVED' => .55,
      'IN_PROGRESS' => .78,
      'COMPLETED' => 1.0,
      _ => .08,
    };
    final status = _statusLabel(request.status);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 14, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFF0F4FA),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Container(
                width: 58,
                height: 48,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Image.asset(
                  isMoto
                      ? 'assets/map_markers/motorcycle.png'
                      : 'assets/map_markers/car.png',
                  fit: BoxFit.contain,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isMoto ? 'Moto' : 'Carro',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                        color: BrandColors.ink,
                      ),
                    ),
                    Text(
                      status,
                      style: const TextStyle(
                        fontSize: 12,
                        color: BrandColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                'R\$ ${request.finalAmount.toStringAsFixed(2)}',
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w900,
                  color: BrandColors.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'Etapa da corrida',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: BrandColors.muted,
                ),
              ),
              Text(
                status,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: BrandColors.ink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 7,
              backgroundColor: Colors.white,
              valueColor: const AlwaysStoppedAnimation<Color>(Colors.black),
            ),
          ),
        ],
      ),
    );
  }

  String _statusLabel(String status) => switch (status) {
    'PAYMENT_AUTHORIZING' => 'Cartão recusado — escolha outro pagamento',
    'PENDING' => 'Notificando motoristas',
    'OFFERED' => 'Aguardando resposta',
    'ACCEPTED' => 'Motorista a caminho',
    'MISSED_PICKUP' => 'Motorista passou do ponto de embarque',
    'ARRIVED' => 'MOTORISTA NO LOCAL — AGUARDANDO VOCÊ',
    'IN_PROGRESS' => 'Em andamento',
    'COMPLETED' => 'Serviço concluído',
    _ => status,
  };

  Widget _driverCard(AssignedDriver driver) {
    final isMoto = driver.vehicleType == 'moto';
    final color = isMoto ? BrandColors.success : BrandColors.warning;
    final vehicleLabel = isMoto ? 'Moto' : 'Carro';
    final vehicleDescription = [
      driver.vehicleColor,
      driver.vehicleModel,
    ].whereType<String>().where((value) => value.isNotEmpty).join(' • ');

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F9FD),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFDCE5F4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 28,
                backgroundColor: color.withValues(alpha: .14),
                backgroundImage: driver.avatarUrl?.isNotEmpty == true
                    ? NetworkImage(driver.avatarUrl!)
                    : null,
                child: driver.avatarUrl?.isNotEmpty == true
                    ? null
                    : Icon(
                        isMoto
                            ? Icons.two_wheeler_rounded
                            : Icons.directions_car_filled_rounded,
                        color: color,
                        size: 25,
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      driver.name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                    Text(
                      '$vehicleLabel${vehicleDescription.isEmpty ? '' : ' • $vehicleDescription'}',
                      style: const TextStyle(
                        fontSize: 13,
                        color: BrandColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.verified_rounded, color: BrandColors.success),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              const Icon(
                Icons.star_rounded,
                color: Color(0xFFF2A900),
                size: 20,
              ),
              const SizedBox(width: 4),
              Text(
                driver.ratingCount > 0
                    ? driver.ratingAvg.toStringAsFixed(1)
                    : 'Novo',
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
              const SizedBox(width: 14),
              const Icon(
                Icons.route_rounded,
                color: BrandColors.primary,
                size: 19,
              ),
              const SizedBox(width: 4),
              Text(
                '${driver.completedTrips} corridas',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ],
          ),
          if (driver.vehiclePlate != null) ...[
            const SizedBox(height: 13),
            Row(
              children: [
                const Icon(
                  Icons.confirmation_number_outlined,
                  size: 19,
                  color: BrandColors.muted,
                ),
                const SizedBox(width: 8),
                const Text(
                  'Placa',
                  style: TextStyle(fontSize: 12, color: BrandColors.muted),
                ),
                const Spacer(),
                Text(
                  driver.vehiclePlate!,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.2,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _startPinCard(String pin) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: const Color(0xFFFFF4D6),
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: const Color(0xFFF1C75B)),
    ),
    child: Row(
      children: [
        const Icon(Icons.lock_rounded, color: Color(0xFF9A6A00)),
        const SizedBox(width: 10),
        const Expanded(
          child: Text(
            'Informe este código ao motorista antes de entrar',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        Text(
          pin,
          style: const TextStyle(
            fontSize: 25,
            fontWeight: FontWeight.w900,
            letterSpacing: 4,
          ),
        ),
      ],
    ),
  );

  double _distanceKm(List<LatLng> points) {
    var total = 0.0;
    for (var index = 1; index < points.length; index++) {
      total += _haversineKm(points[index - 1], points[index]);
    }
    return total;
  }

  double _haversineKm(LatLng a, LatLng b) {
    const earthRadiusKm = 6371.0;
    final lat1 = a.latitude * math.pi / 180;
    final lat2 = b.latitude * math.pi / 180;
    final dLat = (b.latitude - a.latitude) * math.pi / 180;
    final dLng = (b.longitude - a.longitude) * math.pi / 180;
    final h =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1) *
            math.cos(lat2) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * earthRadiusKm * math.asin(math.sqrt(h));
  }

  Widget _driverProgress(ServiceRequest request, AssignedDriver driver) {
    final speed = (driver.speedKmh ?? (driver.vehicleType == 'moto' ? 32 : 25))
        .clamp(5, 120)
        .toDouble();
    final distance = _driverRoute.length >= 2
        ? _distanceKm(_driverRoute)
        : (driver.lat != null && driver.lng != null
              ? _haversineKm(
                  LatLng(driver.lat!, driver.lng!),
                  LatLng(request.originLat, request.originLng),
                )
              : 0.0);
    final minutes = math.max(1, (distance / speed * 60).ceil());
    return Row(
      children: [
        _progressMetric(
          Icons.speed_rounded,
          '${speed.toStringAsFixed(0)} km/h',
          'Velocidade atual',
        ),
        _progressMetric(
          Icons.social_distance_rounded,
          '${distance.toStringAsFixed(1)} km',
          'Distância restante',
        ),
        _progressMetric(
          Icons.schedule_rounded,
          '$minutes min',
          'Tempo restante',
        ),
      ],
    );
  }

  Widget _progressMetric(IconData icon, String value, String label) => Expanded(
    child: Column(
      children: [
        Icon(icon, color: BrandColors.primary, size: 20),
        const SizedBox(height: 3),
        Text(
          value,
          style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 13),
        ),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(color: BrandColors.muted, fontSize: 10),
        ),
      ],
    ),
  );

  Widget _driverMap(ServiceRequest request, AssignedDriver driver) {
    final point = LatLng(driver.lat!, driver.lng!);
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        height: 220,
        child: OsmMap(
          controller: _mapController,
          initialCenter: point,
          initialZoom: 15,
          // Inclinação suave: no cartão pequeno o pitch forte cortaria a rota.
          pitch: 22,
          routePoints: _driverRoute,
          // Rota restante em verde para mostrar claramente o trajeto do motorista.
          routeColor: BrandColors.success,
          routeStrokeWidth: 7,
          markers: [
            osmPin(
              point:
                  request.status == 'IN_PROGRESS' &&
                      request.destLat != null &&
                      request.destLng != null
                  ? LatLng(request.destLat!, request.destLng!)
                  : LatLng(request.originLat, request.originLng),
              icon: request.status == 'IN_PROGRESS'
                  ? Icons.location_on_rounded
                  : Icons.person_pin_circle_rounded,
              color: BrandColors.secondary,
            ),
          ],
          vehicleMarkers: [
            MapboxVehicleMarker(
              id: 'assigned-driver',
              position: point,
              assetPath: driver.vehicleType == 'moto'
                  ? 'assets/map_markers/motorcycle.png'
                  : 'assets/map_markers/car.png',
              title: driver.vehicleType == 'moto' ? 'Moto' : 'Carro',
            ),
          ],
        ),
      ),
    );
  }

  Widget _addressRow(
    IconData icon,
    String label,
    String? address,
    Color color,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 22, color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1,
                  color: BrandColors.muted,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                // Enderecos de corrida exibem via, numero, bairro e CEP,
                // sem o nome do estabelecimento nem cidade/estado repetidos.
                address == null || address.trim().isEmpty
                    ? 'Não informado'
                    : normalizeAddressText(address, includePlaceName: false),
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: BrandColors.ink,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Diálogo de confirmação de cancelamento da viagem.
///
/// Mostra a aviso da taxa conforme a etapa da corrida — em `IN_PROGRESS`
/// (passageiro embarcado) a taxa é igual ao valor total da viagem.
/// Devolve o motivo (possivelmente vazio) ao confirmar e `null` ao manter.
class _CancelRideDialog extends StatefulWidget {
  final ServiceRequest request;
  const _CancelRideDialog({required this.request});

  @override
  State<_CancelRideDialog> createState() => _CancelRideDialogState();
}

class _CancelRideDialogState extends State<_CancelRideDialog> {
  final _reasonCtrl = TextEditingController();

  @override
  void dispose() {
    _reasonCtrl.dispose();
    super.dispose();
  }

  double get _rideTotal {
    final r = widget.request;
    if (r.finalAmount > 0) return r.finalAmount;
    return r.suggestedPrice ?? r.baseFare ?? 0.0;
  }

  String get _warning => switch (widget.request.status) {
    'IN_PROGRESS' =>
      'O passageiro já embarcou. Cancelar agora gera taxa de cancelamento '
          'igual ao valor total da viagem: R\$ ${_rideTotal.toStringAsFixed(2)}.',
    'ACCEPTED' || 'MISSED_PICKUP' || 'ARRIVED' =>
      'O motorista já está a caminho. Esta ação pode gerar uma taxa de '
          'cancelamento.',
    _ =>
      'Tem a certeza que quer cancelar esta viagem? '
          'Nenhuma taxa será cobrada.',
  };

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Cancelar viagem'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(_warning, style: const TextStyle(fontSize: 14)),
        const SizedBox(height: 16),
        TextField(
          controller: _reasonCtrl,
          decoration: const InputDecoration(
            labelText: 'Motivo (opcional)',
            border: OutlineInputBorder(),
          ),
          maxLength: 300,
          maxLines: 2,
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Manter viagem'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_reasonCtrl.text.trim()),
        style: FilledButton.styleFrom(
          backgroundColor: BrandColors.error,
          foregroundColor: Colors.white,
        ),
        child: const Text('Cancelar viagem'),
      ),
    ],
  );
}
