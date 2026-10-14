import 'dart:async';
import 'dart:math' as math;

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
import '../../widgets/notifying_driver_card.dart';
import '../../widgets/payment_method_info.dart';
import '../../widgets/ride_payment_method_selector.dart';
import '../../widgets/pagbank_pix_payment_dialog.dart';
import '../../widgets/pagbank_card_payment_dialog.dart';
import 'mercado_pago_card_entry.dart';
import '../../utils/address_format.dart';
import '../../utils/avatar_image.dart';
import '../../utils/geo_distance.dart';
import '../../utils/service_status.dart';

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
  final ScrollController _pageScrollController = ScrollController();
  List<LatLng> _driverRoute = const [];
  String? _driverRouteKey;
  bool _mapUserInteracted = false;
  bool _closeDriverZoomed = false;

  /// Garante que o modal de avaliação apareça apenas uma vez por viagem.
  bool _ratingShown = false;

  /// Trava o processamento de fim de viagem enquanto um checkout está em
  /// andamento, evitando abrir dois checkouts/avaliações no polling.
  bool _completionHandled = false;
  bool _driverCancellationShown = false;
  String? _driverCancellationReason;
  String? _changingPaymentMethod;
  bool _pagBankPaymentBusy = false;
  bool _mercadoPagoPaymentBusy = false;
  bool _rideNotFound = false;
  bool _wsDisposed = false;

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
    _ws.listen('service:payment-method', (data) {
      if (data['serviceId'] == widget.serviceId && mounted) _refreshRide();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshRide());
    _pollTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _refreshRide(),
    );
  }

  Future<void> _refreshRide() async {
    if (!mounted || _rideNotFound) return;
    try {
      final services = context.read<ServiceProvider>();
      var request = await services.refreshService(widget.serviceId);
      if (request != null &&
          request.status == 'COMPLETED' &&
          request.paymentStatus != 'PAID' &&
          const {
            'CARD',
            'PIX',
            'MP_CHECKOUT',
          }.contains(request.paymentMethod)) {
        await services.refreshMercadoPagoPaymentStatus(widget.serviceId);
        request = await services.refreshService(widget.serviceId);
      }
      if (request?.status == 'COMPLETED' &&
          request?.paymentStatus != 'PAID' &&
          const {
            'PAGBANK_PIX',
            'PAGBANK_CARD',
          }.contains(request?.paymentMethod)) {
        await services.getPagBankRidePaymentStatus(widget.serviceId);
        request = await services.refreshService(widget.serviceId);
      }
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
    } on ServiceNotFoundException {
      if (!mounted) return;
      _pollTimer?.cancel();
      _disposeWs();
      setState(() => _rideNotFound = true);
    } catch (_) {
      // The WebSocket remains available if a temporary poll fails.
    }
  }

  void _disposeWs() {
    if (_wsDisposed) return;
    _wsDisposed = true;
    _ws.dispose();
  }

  Future<bool> _maybeStartOnlinePayment(ServiceRequest request) async {
    return request.paymentStatus == 'PAID';
  }

  Future<void> _changeRidePaymentMethod(
    String method, {
    required bool keepCurrentDriver,
  }) async {
    if (_changingPaymentMethod != null) return;
    setState(() => _changingPaymentMethod = method);
    _scrollTrackingPageToBottom();
    try {
      await context.read<ServiceProvider>().changeRidePaymentMethod(
        widget.serviceId,
        method,
      );
      if (!mounted) return;
      final label = switch (method) {
        'CARD' => 'cartão na maquininha',
        'PIX' => 'Pix',
        'PAGBANK_PIX' => 'Pix pelo PagBank',
        'PAGBANK_CARD' => 'cartão pelo PagBank',
        _ => 'dinheiro',
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            keepCurrentDriver
                ? 'Pagamento alterado para $label. A corrida continua com o mesmo motorista.'
                : 'Pagamento alterado para $label. Estamos procurando um motorista.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
          backgroundColor: BrandColors.error,
        ),
      );
    } finally {
      if (mounted) setState(() => _changingPaymentMethod = null);
    }
  }

  void _scrollTrackingPageToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pageScrollController.hasClients) return;
      unawaited(
        _pageScrollController.animateTo(
          _pageScrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 450),
          curve: Curves.easeOut,
        ),
      );
    });
  }

  Future<bool> _startPixPayment(ServiceRequest request) async {
    try {
      final checkout = await context
          .read<ServiceProvider>()
          .createMercadoPagoPix(request.id);
      if (!mounted) return false;
      final code = checkout['qrCode'] as String?;
      if (code == null || code.isEmpty) {
        throw Exception('O Mercado Pago não retornou o código Pix');
      }
      await showDialog<void>(
        context: context,
        builder: (_) => PixPaymentDialog(
          qrCodeBase64: checkout['qrCodeBase64'] as String?,
          qrCodeImageUrl: checkout['ticketUrl'] as String?,
          qrCodeText: code,
          amount:
              (checkout['amount'] as num?)?.toDouble() ?? request.finalAmount,
        ),
      );
      return true;
    } catch (error) {
      if (!mounted) return false;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
      return false;
    }
  }

  Future<void> _startMercadoPagoCardPayment(ServiceRequest request) async {
    if (_mercadoPagoPaymentBusy) return;
    setState(() => _mercadoPagoPaymentBusy = true);
    try {
      final service = context.read<ServiceProvider>();
      final config = await service.getMercadoPagoRideCardConfig(request.id);
      if (!mounted) return;
      final tokenizedCard = await showDialog<Map<String, dynamic>>(
        context: context,
        barrierDismissible: false,
        builder: (_) => MercadoPagoCardEntryDialog(
          publicKey: config['publicKey'] as String,
          forPayment: true,
        ),
      );
      if (tokenizedCard == null || !mounted) return;
      final result = await service.payRideWithMercadoPagoCard(
        serviceId: request.id,
        tokenizedCard: tokenizedCard,
      );
      final paymentStatus = result['paymentStatus'] as String? ?? 'PENDING';
      await service.refreshMercadoPagoPaymentStatus(request.id);
      await service.refreshService(request.id);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            paymentStatus == 'PAID'
                ? 'Pagamento confirmado pelo Mercado Pago.'
                : paymentStatus == 'FAILED'
                ? 'O Mercado Pago recusou o pagamento. Confira os dados ou tente outro cartão.'
                : 'Pagamento em análise pelo Mercado Pago.',
          ),
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    } finally {
      if (mounted) setState(() => _mercadoPagoPaymentBusy = false);
    }
  }

  Future<void> _startPagBankPixPayment(ServiceRequest request) async {
    if (_pagBankPaymentBusy || request.status != 'COMPLETED') return;
    setState(() => _pagBankPaymentBusy = true);
    try {
      final service = context.read<ServiceProvider>();
      final checkout = await service.payRideWithPagBank(
        serviceId: request.id,
        method: 'PIX',
      );
      if (!mounted) return;
      if (checkout['paymentStatus'] == 'FAILED') {
        throw StateError(
          'O PagBank não criou a cobrança Pix. Tente novamente.',
        );
      }
      final qrCode = checkout['qrCode'] as String?;
      if (qrCode == null || qrCode.isEmpty) {
        throw StateError('O PagBank não retornou o código Pix.');
      }
      final expiresAt = DateTime.tryParse('${checkout['expiresAt'] ?? ''}');
      await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (_) => PagBankPixPaymentDialog(
          qrCode: qrCode,
          qrCodeImageUrl: checkout['qrCodeImageUrl'] as String?,
          amount: request.finalAmount,
          expiresAt: expiresAt,
          checkStatus: () async {
            final status = await service.getPagBankRidePaymentStatus(
              request.id,
            );
            return '${status['paymentStatus'] ?? 'PENDING'}';
          },
        ),
      );
      if (!mounted) return;
      final updated = await service.refreshService(request.id);
      if (updated?.paymentStatus == 'PAID') {
        await _onRideCompleted(updated);
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    } finally {
      if (mounted) setState(() => _pagBankPaymentBusy = false);
    }
  }

  Future<void> _startPagBankCardPayment(ServiceRequest request) async {
    if (_pagBankPaymentBusy || request.status != 'COMPLETED') return;
    final router = GoRouter.of(context);
    setState(() => _pagBankPaymentBusy = true);
    try {
      final service = context.read<ServiceProvider>();
      final cards = await service.getPagBankSavedCards();
      if (!mounted) return;
      if (cards.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Adicione um cartão PagBank à sua carteira primeiro.',
            ),
          ),
        );
        await router.push('/client/wallet');
        return;
      }

      final paymentDetails = await showDialog<Map<String, String>>(
        context: context,
        builder: (_) => PagBankCardPaymentDialog(cards: cards),
      );
      if (paymentDetails == null || !mounted) return;
      final payment = await service.payRideWithPagBank(
        serviceId: request.id,
        method: 'CARD',
        savedCardId: paymentDetails['savedCardId'],
        securityCode: paymentDetails['securityCode'],
      );
      if (!mounted) return;
      if (payment['paymentStatus'] == 'FAILED') {
        throw StateError('O PagBank não aprovou o pagamento. Tente novamente.');
      }
      final status = await service.getPagBankRidePaymentStatus(request.id);
      final updated = await service.refreshService(request.id);
      if (!mounted) return;
      if (status['paymentStatus'] == 'PAID' ||
          updated?.paymentStatus == 'PAID') {
        await _onRideCompleted(updated);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Aguardando confirmação do cartão.')),
        );
      }
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    } finally {
      if (mounted) setState(() => _pagBankPaymentBusy = false);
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
      await _showRatingModal(request);
    } finally {
      // Libera a trava para que o polling tente novamente a cada ciclo,
      // caso o pagamento ainda não tenha sido confirmado.
      _completionHandled = false;
    }
  }

  /// Exibe o modal de avaliação do motorista de forma automática.
  /// Só é chamado por [_onRideCompleted], isto é, com pagamento confirmado.
  Future<void> _showRatingModal(ServiceRequest request) async {
    if (!mounted) return;
    await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) => AlertDialog(
        content: SizedBox(
          width: double.maxFinite,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.sizeOf(dialogContext).height * 0.75,
            ),
            child: SingleChildScrollView(
              child: RideRatingForm(
                serviceId: widget.serviceId,
                assignedDriver: request.assignedDriver,
                onRatingSubmitted: () {
                  Navigator.pop(dialogContext);
                },
              ),
            ),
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
    if (!_mapUserInteracted) {
      final driverPoint = LatLng(driver.lat!, driver.lng!);
      final pickupPoint = LatLng(request.originLat, request.originLng);
      final isApproachingPickup =
          request.status != 'IN_PROGRESS' &&
          distanceBetweenMeters(driverPoint, pickupPoint) <= 200;
      if (isApproachingPickup && !_closeDriverZoomed) {
        _closeDriverZoomed = true;
        fitMapToPoints(
          _mapController,
          [driverPoint, pickupPoint],
          padding: const EdgeInsets.all(44),
          maxZoom: 19,
        );
      } else if (!_closeDriverZoomed) {
        fitMapToPoints(_mapController, [
          driverPoint,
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
    }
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
    _disposeWs();
    _pollTimer?.cancel();
    _maps.dispose();
    _mapController.dispose();
    _pageScrollController.dispose();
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
              Text(
                'Botão SOS',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                ),
              ),
              const SizedBox(height: 8),
              Text(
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
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: _rideNotFound
                ? Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(
                        Icons.search_off_rounded,
                        size: 56,
                        color: BrandColors.muted,
                      ),
                      const SizedBox(height: 16),
                      const Text(
                        'Corrida não encontrada',
                        style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          color: BrandColors.ink,
                        ),
                      ),
                      const SizedBox(height: 8),
                      const Text(
                        'Esta corrida não está mais disponível. Volte ao início para consultar suas corridas.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: BrandColors.muted),
                      ),
                      const SizedBox(height: 20),
                      FilledButton.icon(
                        onPressed: () => context.go('/client/home'),
                        icon: const Icon(Icons.home_rounded),
                        label: const Text('Voltar ao início'),
                      ),
                    ],
                  )
                : const CircularProgressIndicator(),
          ),
        ),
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
        controller: _pageScrollController,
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
                  PaymentMethodInfo(method: request.paymentMethod),
                  if (request.canShowStartPin) ...[
                    const SizedBox(height: 10),
                    _startPinCard(request.startPin!),
                  ],
                  if (request.paymentStatus != 'PAID' &&
                      request.status != 'CANCELLED') ...[
                    const SizedBox(height: 12),
                    RidePaymentMethodSelector(
                      selectedMethod: request.paymentMethod,
                      includePagBankMethods: request.paymentMethod.startsWith(
                        'PAGBANK_',
                      ),
                      busy: _changingPaymentMethod != null,
                      onChanged: (method) => _changeRidePaymentMethod(
                        method,
                        keepCurrentDriver: request.assignedDriver != null,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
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
                  if (request.paymentStatus == 'FAILED' &&
                      request.status != 'CANCELLED') ...[
                    const SizedBox(height: 16),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: const Color(0xFFFFF4E5),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: const Color(0xFFFFD591)),
                      ),
                      child: Text(
                        'O pagamento não foi concluído. Escolha outra forma de pagamento para continuar.',
                        style: TextStyle(
                          color: Color(0xFF7A4B00),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                  if (request.status == 'COMPLETED' &&
                      request.paymentStatus != 'PAID' &&
                      request.paymentMethod == 'PIX') ...[
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: () => _startPixPayment(request),
                      icon: const Icon(Icons.pix_rounded),
                      label: const Text('Gerar QR Code Pix para pagar'),
                      style: FilledButton.styleFrom(
                        backgroundColor: BrandColors.success,
                        foregroundColor: BrandColors.ink,
                        minimumSize: const Size.fromHeight(52),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Gere o Pix para pagar o valor final da corrida.',
                      style: TextStyle(color: BrandColors.muted),
                    ),
                  ],
                  if (request.status == 'COMPLETED' &&
                      request.paymentStatus != 'PAID' &&
                      request.paymentMethod == 'MP_CHECKOUT') ...[
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _mercadoPagoPaymentBusy
                          ? null
                          : () => _startMercadoPagoCardPayment(request),
                      icon: _mercadoPagoPaymentBusy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.credit_card_rounded),
                      label: Text(
                        _mercadoPagoPaymentBusy
                            ? 'Processando cartão…'
                            : request.paymentStatus == 'FAILED'
                            ? 'Tentar pagar com cartão novamente'
                            : 'Pagar R\$ ${request.finalAmount.toStringAsFixed(2)} com cartão',
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Pague dentro do app, sem redirecionamento. Os dados do cartão são tokenizados pelo Mercado Pago e não ficam salvos nesta cobrança.',
                      style: TextStyle(color: BrandColors.muted),
                    ),
                  ],
                  if (request.status == 'COMPLETED' &&
                      request.paymentStatus != 'PAID' &&
                      request.paymentMethod == 'PAGBANK_PIX') ...[
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _pagBankPaymentBusy
                          ? null
                          : () => _startPagBankPixPayment(request),
                      icon: _pagBankPaymentBusy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.pix_rounded),
                      label: Text(
                        request.paymentStatus == 'FAILED'
                            ? 'Tentar pagar novamente com Pix'
                            : 'Pagar R\$ ${request.finalAmount.toStringAsFixed(2)} com Pix',
                      ),
                      style: FilledButton.styleFrom(
                        backgroundColor: BrandColors.success,
                        foregroundColor: BrandColors.ink,
                        minimumSize: const Size.fromHeight(52),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'O Pix será dividido entre a plataforma e o motorista. A cobrança só é iniciada após a conclusão.',
                      style: TextStyle(color: BrandColors.muted),
                    ),
                  ],
                  if (request.status == 'COMPLETED' &&
                      request.paymentStatus != 'PAID' &&
                      request.paymentMethod == 'PAGBANK_CARD') ...[
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      onPressed: _pagBankPaymentBusy
                          ? null
                          : () => _startPagBankCardPayment(request),
                      icon: _pagBankPaymentBusy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.credit_card_rounded),
                      label: Text(
                        request.paymentStatus == 'FAILED'
                            ? 'Tentar pagar novamente com cartão'
                            : 'Pagar R\$ ${request.finalAmount.toStringAsFixed(2)} com cartão',
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'O cartão salvo será cobrado pelo PagBank após a conclusão da corrida.',
                      style: TextStyle(color: BrandColors.muted),
                    ),
                  ],
                  if (const {'ARRIVED', 'COMPLETED'}.contains(request.status) &&
                      request.paymentStatus != 'PAID' &&
                      request.paymentMethod == 'CARD') ...[
                    const SizedBox(height: 16),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const PaymentMachineIcon(
                        color: BrandColors.primary,
                        size: 32,
                      ),
                      title: const Text(
                        'Pague na Máquina do Motorista',
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      subtitle: Text(
                        request.status == 'COMPLETED'
                            ? 'Peça ao motorista para concluir a cobrança na máquina.'
                            : 'Pague na maquininha do motorista. A viagem começa depois da aprovação.',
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
            if (canCancelService(request.status))
              OutlinedButton.icon(
                onPressed: () => _showCancelDialog(request),
                icon: const Icon(Icons.cancel_rounded),
                label: const Text('Cancelar serviço'),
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
            if (request.status == 'COMPLETED' &&
                request.paymentStatus == 'PAID')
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
      'PAYMENT_AUTHORIZING' || 'PENDING' || 'OFFERED' => .12,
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
    final avatar = avatarImageProvider(driver.avatarUrl);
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
                backgroundImage: avatar,
                child: avatar == null
                    ? Icon(
                        isMoto
                            ? Icons.two_wheeler_rounded
                            : Icons.directions_car_filled_rounded,
                        color: color,
                        size: 25,
                      )
                    : null,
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
    final passengerPoint = LatLng(request.originLat, request.originLng);
    final distanceMeters = distanceBetweenMeters(point, passengerPoint);
    return ClipRRect(
      borderRadius: BorderRadius.circular(18),
      child: SizedBox(
        height: 220,
        child: Stack(
          children: [
            Positioned.fill(
              child: OsmMap(
                controller: _mapController,
                initialCenter: point,
                initialZoom: 15,
                pitch: 22,
                routePoints: _driverRoute,
                routeColor: const Color(0xFF14532D),
                routeStrokeWidth: 7,
                onUserInteraction: () => _mapUserInteracted = true,
                markers: [
                  osmPin(
                    point:
                        request.status == 'IN_PROGRESS' &&
                            request.destLat != null &&
                            request.destLng != null
                        ? LatLng(request.destLat!, request.destLng!)
                        : passengerPoint,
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
            if (request.status != 'IN_PROGRESS')
              Positioned(
                top: 10,
                left: 10,
                right: 10,
                child: Align(
                  alignment: Alignment.topLeft,
                  child: Container(
                    constraints: const BoxConstraints(maxWidth: 240),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: .96),
                      borderRadius: BorderRadius.circular(18),
                      boxShadow: const [
                        BoxShadow(
                          color: Color(0x24000000),
                          blurRadius: 10,
                          offset: Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.directions_car_rounded,
                          size: 16,
                          color: Color(0xFF14532D),
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Motorista a ${formatDistanceMeters(distanceMeters)} de você',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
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
