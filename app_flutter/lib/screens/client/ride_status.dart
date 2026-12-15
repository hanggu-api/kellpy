import 'dart:async';

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import '../../widgets/osm_map.dart';
import 'package:provider/provider.dart';
import '../../providers/service_provider.dart';
import '../../models/service_model.dart';
import '../../services/ws_service.dart';
import '../../services/ride_safety_service.dart';
import 'package:go_router/go_router.dart';
import '../../theme/brand_theme.dart';
import '../../providers/auth_provider.dart';
import '../../services/maps_service.dart';
import '../../widgets/notifying_driver_card.dart';
import '../../widgets/payment_method_info.dart';
import '../../widgets/ride_point_passenger_instruction.dart';
import '../../widgets/passenger_pickup_guidance_map.dart';
import '../../widgets/skeleton.dart';
import '../../theme/app_appearance.dart';
import '../../utils/address_format.dart';
import '../../utils/avatar_image.dart';
import '../../utils/geo_distance.dart';
import '../../utils/perf_monitor.dart';
import '../../utils/ride_radar_geometry.dart';
import '../../utils/ride_time_estimate.dart';
import '../../utils/service_status.dart';
import '../../widgets/app_ui/app_dialog.dart';
import '../../widgets/client_ride_progress_card.dart';
import '../../widgets/google_street_view_embed.dart';
import '../../widgets/ride_radar_find_button.dart';

class RideStatusScreen extends StatefulWidget {
  final String serviceId;
  const RideStatusScreen({super.key, required this.serviceId});

  @override
  State<RideStatusScreen> createState() => _RideStatusScreenState();
}

class _RideStatusScreenState extends State<RideStatusScreen>
    with WidgetsBindingObserver {
  static const _fallbackPollInterval = Duration(minutes: 1);
  late WsService _ws;
  Timer? _pollTimer;
  late final MapsService _maps;
  final MapController _mapController = MapController();
  final ScrollController _pageScrollController = ScrollController();
  List<LatLng> _driverRoute = const [];
  String? _driverRouteKey;
  bool _mapUserInteracted = false;

  /// Garante que a tela de avaliação apareça apenas uma vez por viagem.
  bool _ratingShown = false;

  /// Trava o processamento de fim de viagem para evitar avaliações duplicadas.
  bool _completionHandled = false;
  bool _driverCancellationShown = false;
  String? _driverCancellationReason;
  bool _rideNotFound = false;
  bool _cancellationProposalBusy = false;
  String? _cancellationProposalError;
  bool _wsDisposed = false;
  bool _pickupGuidanceActive = true;
  bool _sharingRide = false;
  bool _revokingRideShare = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
        // A avaliação depende da conclusão da corrida, não do status do pagamento.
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
          heading: (data['heading'] as num?)?.toDouble(),
          speedKmh: (data['speedKmh'] as num?)?.toDouble(),
          locationUpdatedAt: parseRideRadarLocationTimestamp(data),
        );
      }
    });
    _ws.listen('service:waiting', (data) {
      if (data['serviceId'] == widget.serviceId && mounted) _refreshRide();
    });
    _ws.listen('service:payment-method', (data) {
      if (data['serviceId'] == widget.serviceId && mounted) _refreshRide();
    });
    _ws.listen('service:payment-cash-fallback', (data) {
      if (data['serviceId'] == widget.serviceId && mounted) _refreshRide();
    });
    _ws.listen('service:cancellation-proposal', (data) {
      if (data['serviceId'] == widget.serviceId && mounted) _refreshRide();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _refreshRide());
    _startPolling();
  }

  void _startPolling() {
    _pollTimer?.cancel();
    _pollTimer = Timer.periodic(_fallbackPollInterval, (_) {
      PerfMonitor.countEvent('timer.client.ride_status_tick');
      _refreshRide();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _startPolling();
      _refreshRide();
      return;
    }
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
  }

  Future<void> _refreshRide() async {
    if (!mounted || _rideNotFound) return;
    try {
      final services = context.read<ServiceProvider>();
      final request = await services.refreshService(widget.serviceId);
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
      if (request?.status == 'COMPLETED' &&
          ![
            'REQUESTED',
            'PROCESSING',
          ].contains(request?.pointCashFallbackStatus)) {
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

      if (_ratingShown) return;
      _ratingShown = true;
      if (request.paymentMethod == 'MERCADOPAGO_CARD' &&
          request.paymentStatus != 'PAID') {
        GoRouter.of(context).go('/client/card-payment/${request.id}');
      } else {
        GoRouter.of(context).go('/client/rating/${request.id}');
      }
    } finally {
      // Libera a trava para que o polling possa tentar novamente após falhas.
      _completionHandled = false;
    }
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

    final trimmedRoute = trimRouteFromPosition(
      calculatedRoute,
      LatLng(driver.lat!, driver.lng!),
    );

    setState(() => _driverRoute = trimmedRoute);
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
    WidgetsBinding.instance.removeObserver(this);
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
    final reason = await showAppFullscreenModal<String>(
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
          'A tarifa integral de R\$ ${rideTotal.toStringAsFixed(2)} '
          'foi mantida. A solicitação de análise de devolução foi enviada ao suporte.',
        );
      }
      if (!wasInProgress && compensation > 0) {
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
    showAppFullScreenBottomSheet(
      context: context,
      backgroundColor: AppAppearance.background,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.emergency_rounded,
                size: 48,
                color: AppAppearance.appRed,
              ),
              const SizedBox(height: 12),
              Text(
                'Botão SOS',
                style: TextStyle(
                  color: Theme.of(sheetContext).colorScheme.onSurface,
                  fontSize: AppAppearance.fontSizeDisplaySmall,
                  fontWeight: AppAppearance.fontWeightBlack,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Em caso de emergência, toque para compartilhar sua localização em tempo real com seus contatos de confiança.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                  fontSize: AppAppearance.fontSizeBody,
                ),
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
                          backgroundColor: AppAppearance.appRed,
                          duration: Duration(seconds: 5),
                        ),
                      );
                  });
                },
                style: AppAppearance.elevatedButtonStyle(
                  backgroundColor: AppAppearance.appRed,
                  foregroundColor: AppAppearance.paletteWhite,
                  minimumSize: const Size.fromHeight(52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusButton,
                    ),
                  ),
                ),
                child: const Text(
                  'Compartilhar localização',
                  style: TextStyle(
                    fontWeight: AppAppearance.fontWeightBlack,
                    fontSize: AppAppearance.fontSizeBodyCompact,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton(
                onPressed: () => Navigator.pop(sheetContext),
                style: AppAppearance.outlinedButtonStyle(
                  foregroundColor: Theme.of(
                    sheetContext,
                  ).colorScheme.onSurfaceVariant,
                  side: BorderSide(
                    color: Theme.of(sheetContext).colorScheme.outlineVariant,
                  ),
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusButton,
                    ),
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

  Future<void> _shareRide() async {
    if (_sharingRide) return;
    setState(() => _sharingRide = true);
    try {
      final url = await RideSafetyService(
        token: context.read<AuthProvider>().token,
      ).createShareLink(widget.serviceId);
      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          text:
              'Acompanhe minha viagem em tempo real: $url\nQualquer pessoa com este link poderá ver o trajeto e a localização do motorista até o fim da viagem.',
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Não foi possível compartilhar a viagem: ${error.toString().replaceFirst('Exception: ', '')}',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _sharingRide = false);
    }
  }

  Future<void> _revokeRideShare() async {
    final confirmed = await showAppConfirmationDialog(
      context: context,
      title: 'Revogar acompanhamento?',
      message:
          'Os links de acompanhamento desta viagem deixarão de funcionar para todas as pessoas que os receberam.',
      confirmLabel: 'Revogar link',
      isDestructive: true,
    );
    if (confirmed != true || !mounted || _revokingRideShare) return;

    setState(() => _revokingRideShare = true);
    try {
      await RideSafetyService(
        token: context.read<AuthProvider>().token,
      ).revokeShareLink(widget.serviceId);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Links de acompanhamento revogados.')),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Não foi possível revogar o link: ${error.toString().replaceFirst('Exception: ', '')}',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _revokingRideShare = false);
    }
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
                          fontSize: AppAppearance.fontSizeHeading,
                          fontWeight: AppAppearance.fontWeightExtraBold,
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
                : const RideStatusSkeleton(),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Acompanhamento'),
        actions: request.status == 'COMPLETED' || request.status == 'CANCELLED'
            ? const []
            : [
                IconButton(
                  icon: _sharingRide
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.share_rounded),
                  tooltip: 'Compartilhar viagem',
                  onPressed: _sharingRide ? null : _shareRide,
                ),
                IconButton(
                  icon: _revokingRideShare
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.link_off_rounded),
                  tooltip: 'Revogar links compartilhados',
                  onPressed: _revokingRideShare ? null : _revokeRideShare,
                ),
              ],
      ),
      floatingActionButton:
          request.status != 'COMPLETED' && request.status != 'CANCELLED'
          ? FloatingActionButton(
              backgroundColor: AppAppearance.appRed,
              heroTag: 'rideSosButton',
              onPressed: _showSos,
              child: const Icon(
                Icons.emergency_rounded,
                color: AppAppearance.paletteWhite,
                size: 28,
              ),
            )
          : null,
      body: SingleChildScrollView(
        controller: _pageScrollController,
        padding: EdgeInsets.fromLTRB(
          AppAppearance.pageGutter(context),
          8,
          AppAppearance.pageGutter(context),
          28,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'SUA VIAGEM',
              style: TextStyle(
                fontSize: AppAppearance.fontSizeCaptionSmall,
                fontWeight: AppAppearance.fontWeightExtraBold,
                letterSpacing: AppAppearance.letterSpacing1_2,
                color: BrandColors.primary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              request.title,
              style: const TextStyle(
                fontSize: AppAppearance.fontSizeDisplayHeading,
                fontWeight: AppAppearance.fontWeightBlack,
                color: BrandColors.ink,
                letterSpacing: AppAppearance.letterSpacingMinus0_8,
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
                  if (request.pointCashFallbackStatus != null) ...[
                    _pointCashFallbackCard(request),
                    const SizedBox(height: 14),
                  ],
                  if (request.cancellationProposal != null) ...[
                    _cancellationProposalCard(request),
                    const SizedBox(height: 14),
                  ],
                  PaymentMethodInfo(
                    method: request.paymentMethod,
                    pointTender: request.pointTender,
                  ),
                  if (request.status == 'IN_PROGRESS' &&
                      request.paymentMethod == 'MERCADOPAGO_POINT' &&
                      request.paymentStatus != 'PAID') ...[
                    const SizedBox(height: 12),
                    RidePointPassengerInstruction(
                      status: request.status,
                      paymentMethod: request.paymentMethod,
                      paymentStatus: request.paymentStatus,
                    ),
                  ],
                  if (request.canShowStartPin) ...[
                    const SizedBox(height: 10),
                    _startPinCard(request.startPin!),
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
                  if (_isAwaitingPickup(request.status)) ...[
                    const SizedBox(height: 18),
                    PassengerPickupGuidanceMap(
                      pickupLat: request.originLat,
                      pickupLng: request.originLng,
                      pickupAddress: request.originAddress,
                      mapsService: _maps,
                      isActive: _pickupGuidanceActive,
                    ),
                  ],
                  if (request.assignedDriver != null) ...[
                    const SizedBox(height: 18),
                    if (request.assignedDriver!.lat != null &&
                        request.assignedDriver!.lng != null &&
                        !_isAwaitingPickup(request.status))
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
                      'Tarifa fixa',
                      style: TextStyle(
                        fontSize: AppAppearance.fontSizeCaptionSmall,
                        fontWeight: AppAppearance.fontWeightExtraBold,
                        letterSpacing: AppAppearance.letterSpacing1,
                        color: BrandColors.muted,
                      ),
                    ),
                    Text(
                      'R\$ ${(request.baseFare ?? request.suggestedPrice!).toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeDisplay,
                        fontWeight: AppAppearance.fontWeightBlack,
                        color: BrandColors.primary,
                      ),
                    ),
                  ],
                  if (request.fareAdjustments.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    const Text(
                      'Adicionais',
                      style: TextStyle(
                        fontWeight: AppAppearance.fontWeightExtraBold,
                      ),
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
                        color: AppAppearance.warningSurface,
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusCardSmall,
                        ),
                        border: Border.all(
                          color: AppAppearance.rideWarningBorder,
                        ),
                      ),
                      child: Text(
                        'O pagamento não foi concluído. Escolha outra forma de pagamento para continuar.',
                        style: TextStyle(
                          color: AppAppearance.rideWarningText,
                          fontWeight: AppAppearance.fontWeightSemiBold,
                        ),
                      ),
                    ),
                  ],
                  if (request.status == 'COMPLETED') ...[
                    const SizedBox(height: 12),
                    Text(
                      'Total final: R\$ ${request.finalAmount.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeTitle,
                        fontWeight: AppAppearance.fontWeightBlack,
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
                  if (_shouldOfferRideRadar(request)) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        onPressed: () => _openRideRadar(request.id),
                        icon: const RideRadarLocateIcon(),
                        label: Text(
                          'Localizar ${rideRadarFindLabel(category: request.category)}',
                        ),
                        style: OutlinedButton.styleFrom(
                          backgroundColor: Colors.transparent,
                          foregroundColor: BrandColors.primary,
                          side: const BorderSide(
                            color: BrandColors.primary,
                            width: 1.5,
                          ),
                          minimumSize: const Size.fromHeight(54),
                          textStyle: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              AppAppearance.radiusLarge,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Opcional: a câmera só é ativada quando você abrir este recurso.',
                      style: TextStyle(
                        color: BrandColors.muted,
                        fontSize: AppAppearance.fontSizeCaption,
                      ),
                    ),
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
                style: AppAppearance.outlinedButtonStyle(
                  foregroundColor: AppAppearance.paletteWhite,
                  backgroundColor: AppAppearance.paletteBlack,
                  minimumSize: const Size.fromHeight(54),
                  side: const BorderSide(
                    color: AppAppearance.paletteBlack,
                    width: 1.5,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusLarge,
                    ),
                  ),
                ),
              ),
            if (request.status == 'COMPLETED')
              FilledButton.icon(
                onPressed: () =>
                    request.paymentMethod == 'MERCADOPAGO_CARD' &&
                        request.paymentStatus != 'PAID'
                    ? context.go('/client/card-payment/${request.id}')
                    : context.push('/client/rating/${request.id}'),
                icon: Icon(
                  request.paymentMethod == 'MERCADOPAGO_CARD' &&
                          request.paymentStatus != 'PAID'
                      ? Icons.credit_card_rounded
                      : Icons.star_rounded,
                ),
                style: AppAppearance.filledButtonStyle(
                  backgroundColor: BrandColors.primary,
                  foregroundColor: AppAppearance.paletteWhite,
                  minimumSize: const Size.fromHeight(54),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusLarge,
                    ),
                  ),
                ),
                label: Text(
                  request.paymentMethod == 'MERCADOPAGO_CARD' &&
                          request.paymentStatus != 'PAID'
                      ? 'Pagar com cartão'
                      : 'Avaliar serviço',
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _respondToCancellationProposal(
    ServiceRequest request, {
    required bool accept,
  }) async {
    final proposal = request.cancellationProposal;
    if (proposal == null || _cancellationProposalBusy) return;
    setState(() {
      _cancellationProposalBusy = true;
      _cancellationProposalError = null;
    });
    try {
      final updated = await context
          .read<ServiceProvider>()
          .decideRideCancellationProposal(
            serviceId: request.id,
            proposalId: proposal.id,
            accept: accept,
          );
      if (!mounted) return;
      if (updated.status == 'CANCELLED') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Cancelamento confirmado e devolução processada.'),
          ),
        );
        context.go('/client/home');
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              accept
                  ? 'Aceite registrado. A viagem só será encerrada após a devolução ser confirmada.'
                  : 'Proposta recusada. A viagem continua normalmente.',
            ),
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _cancellationProposalError = error.toString().replaceFirst(
          'Exception: ',
          '',
        );
      });
    } finally {
      if (mounted) setState(() => _cancellationProposalBusy = false);
    }
  }

  Future<void> _confirmCancellationCashReceipt(ServiceRequest request) async {
    final proposal = request.cancellationProposal;
    if (proposal == null || _cancellationProposalBusy) return;
    setState(() {
      _cancellationProposalBusy = true;
      _cancellationProposalError = null;
    });
    try {
      await context.read<ServiceProvider>().confirmRideCancellationCashReceipt(
        serviceId: request.id,
        proposalId: proposal.id,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Recebimento confirmado. A viagem foi encerrada.'),
        ),
      );
      context.go('/client/home');
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _cancellationProposalError = error.toString().replaceFirst(
          'Exception: ',
          '',
        );
      });
    } finally {
      if (mounted) setState(() => _cancellationProposalBusy = false);
    }
  }

  Widget _cancellationProposalCard(ServiceRequest request) {
    final proposal = request.cancellationProposal!;
    final isPending = proposal.status == 'PENDING';
    final isCashReturnPending = proposal.status == 'CASH_RETURN_PENDING';
    final isCashReturned = proposal.status == 'CASH_RETURNED';
    final message = switch (proposal.status) {
      'ACCEPTING' =>
        'Estamos confirmando o cancelamento de uma cobrança pendente. A viagem continua ativa até a confirmação.',
      'REFUND_REQUESTING' =>
        'Sua aceitação foi registrada. Estamos solicitando a devolução do pagamento.',
      'REFUND_PENDING' =>
        'O estorno foi solicitado. A viagem continua ativa até o Mercado Pago confirmar a devolução.',
      'CASH_RETURN_PENDING' =>
        'Você aceitou. O motorista precisa devolver o valor em dinheiro e confirmar no aplicativo.',
      'CASH_RETURNED' =>
        'O motorista informou que devolveu o dinheiro. Confirme abaixo somente se recebeu o valor.',
      _ => 'O motorista solicitou o encerramento da viagem.',
    };
    final amount = proposal.amountCents > 0
        ? proposal.amountCents / 100
        : request.finalAmount;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: BrandColors.surfaceHigh,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        border: Border.all(color: BrandColors.primary.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.handshake_outlined, color: BrandColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  isPending
                      ? 'Pedido de cancelamento do motorista'
                      : 'Cancelamento em andamento',
                  style: const TextStyle(
                    fontWeight: AppAppearance.fontWeightExtraBold,
                    color: BrandColors.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(proposal.reason),
          if (amount > 0) ...[
            const SizedBox(height: 6),
            Text('Valor a devolver: R\$ ${amount.toStringAsFixed(2)}'),
          ],
          const SizedBox(height: 8),
          Text(
            message,
            style: const TextStyle(
              fontSize: AppAppearance.fontSizeSmall,
              color: BrandColors.ink,
            ),
          ),
          if (_cancellationProposalError != null) ...[
            const SizedBox(height: 8),
            Text(
              _cancellationProposalError!,
              style: const TextStyle(color: AppAppearance.appRed),
            ),
          ],
          if (isPending) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _cancellationProposalBusy
                        ? null
                        : () => _respondToCancellationProposal(
                            request,
                            accept: false,
                          ),
                    style: AppAppearance.outlinedButtonStyle(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: const Text('Recusar'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton(
                    onPressed: _cancellationProposalBusy
                        ? null
                        : () => _respondToCancellationProposal(
                            request,
                            accept: true,
                          ),
                    style: AppAppearance.filledButtonStyle(
                      minimumSize: const Size.fromHeight(48),
                    ),
                    child: _cancellationProposalBusy
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Aceitar'),
                  ),
                ),
              ],
            ),
          ],
          if (isCashReturned) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _cancellationProposalBusy
                    ? null
                    : () => _confirmCancellationCashReceipt(request),
                style: AppAppearance.filledButtonStyle(
                  minimumSize: const Size.fromHeight(48),
                ),
                icon: const Icon(Icons.check_circle_outline_rounded),
                label: Text(
                  _cancellationProposalBusy
                      ? 'Confirmando...'
                      : 'Confirmar que recebi',
                ),
              ),
            ),
          ],
          if (isCashReturnPending && _cancellationProposalBusy) ...[
            const SizedBox(height: 12),
            const Center(child: CircularProgressIndicator()),
          ],
        ],
      ),
    );
  }

  Widget _pointCashFallbackCard(ServiceRequest request) {
    final status = request.pointCashFallbackStatus;
    final isRequested = status == 'REQUESTED';
    final isProcessing = status == 'PROCESSING';
    final isDeclined = status == 'DECLINED';
    if (!isRequested && !isProcessing && !isDeclined) {
      return const SizedBox.shrink();
    }

    final background = isDeclined
        ? AppAppearance.appearanceColorFFF4F4F4
        : AppAppearance.colorFFEAF2FF;
    final border = isDeclined
        ? AppAppearance.appearanceColorFFD8D8D8
        : AppAppearance.appearanceColorFFB7D1FF;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                isDeclined
                    ? Icons.info_outline_rounded
                    : isProcessing
                    ? Icons.hourglass_top_rounded
                    : Icons.swap_horiz_rounded,
                color: BrandColors.primary,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isDeclined
                          ? 'Pagamento continua pela Point'
                          : isProcessing
                          ? 'Atualizando forma de pagamento'
                          : 'O motorista está alterando o pagamento',
                      style: const TextStyle(
                        fontWeight: AppAppearance.fontWeightExtraBold,
                        color: BrandColors.ink,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isDeclined
                          ? 'A troca não foi concluída. Nenhuma alteração foi feita.'
                          : isProcessing
                          ? 'Confirmando o cancelamento da cobrança Point antes de concluir a troca.'
                          : 'O motorista iniciou a troca. Uma cobrança Point pendente será cancelada antes de atualizar o pagamento.',
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeSmall,
                        color: BrandColors.ink,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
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
        color: AppAppearance.ridePaymentFailedSurface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
        border: Border.all(color: AppAppearance.ridePaymentFailedBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: const [
              Icon(Icons.error_outline_rounded, color: AppAppearance.appRed),
              SizedBox(width: 8),
              Text(
                'Corrida cancelada pelo motorista',
                style: TextStyle(
                  fontSize: AppAppearance.fontSizeLarge,
                  fontWeight: AppAppearance.fontWeightBlack,
                  color: AppAppearance.appRed,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            reason,
            style: const TextStyle(
              fontSize: AppAppearance.fontSizeBody,
              color: AppAppearance.ridePaymentFailedText,
              fontWeight: AppAppearance.fontWeightSemiBold,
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
                  style: AppAppearance.filledButtonStyle(
                    backgroundColor: BrandColors.primary,
                    foregroundColor: AppAppearance.paletteWhite,
                    minimumSize: const Size.fromHeight(48),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        AppAppearance.radiusButton,
                      ),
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
              style: AppAppearance.outlinedButtonStyle(
                foregroundColor: AppAppearance.paletteBlack,
                side: const BorderSide(
                  color: AppAppearance.paletteBlack,
                  width: 1.2,
                ),
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusButton,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _waitingPanel(ServiceRequest request) {
    final fee = request.waitingFee;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: fee > 0
            ? AppAppearance.warningSurface
            : AppAppearance.rideWaitingSurface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            fee > 0
                ? 'Motorista aguardando com cobrança'
                : 'Motorista aguardando',
            style: const TextStyle(
              fontWeight: AppAppearance.fontWeightExtraBold,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            fee > 0
                ? 'Taxa de espera registrada: R\$ ${fee.toStringAsFixed(2)}'
                : 'O tempo de espera é registrado, mas não altera a tarifa fixa.',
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
    final pickupLocation = request.pickupPhotoLocation;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
      child: AspectRatio(
        aspectRatio: 2,
        child: GoogleStreetViewEmbed(
          latitude: pickupLocation.lat,
          longitude: pickupLocation.lng,
          unavailableMessage: 'Foto do local indisponível; veja o mapa.',
        ),
      ),
    );
  }

  Widget _rideSummaryCard(ServiceRequest request) {
    final isMoto = request.category.toLowerCase().contains('moto');
    final driver = request.assignedDriver;
    final isApproaching = const {
      'ACCEPTED',
      'MISSED_PICKUP',
    }.contains(request.status);
    final routeMeters = distanceAlongRouteMeters(_driverRoute);
    final driverLat = driver?.lat;
    final driverLng = driver?.lng;
    final directMeters = driverLat != null && driverLng != null
        ? distanceBetweenMeters(
            LatLng(driverLat, driverLng),
            LatLng(request.originLat, request.originLng),
          )
        : null;
    final distanceMeters = routeMeters ?? directMeters;
    final remainingDistanceKm =
        isApproaching &&
            distanceMeters != null &&
            distanceMeters.isFinite &&
            distanceMeters > 0
        ? distanceMeters / 1000
        : null;

    return ClientRideProgressCard(
      status: request.status,
      vehicleLabel: isMoto ? 'Moto' : 'Carro',
      fareAmount: request.finalAmount,
      remainingDistanceKm: remainingDistanceKm,
      remainingMinutes: estimatePickupArrivalMinutes(
        distanceKm: remainingDistanceKm,
        speedKmh: driver?.speedKmh,
        isMoto: isMoto,
      ),
      speedKmh: isApproaching ? driver?.speedKmh : null,
      hasStartPin: request.canShowStartPin,
      paymentStatus: request.paymentStatus,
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

  bool _isAwaitingPickup(String status) => const {
    'PENDING',
    'OFFERED',
    'ACCEPTED',
    'MISSED_PICKUP',
    'ARRIVED',
  }.contains(status);

  bool _shouldOfferRideRadar(ServiceRequest request) {
    return canOfferRideRadar(
      status: request.status,
      hasAssignedDriver: request.assignedDriver != null,
    );
  }

  Future<void> _openRideRadar(String serviceId) async {
    setState(() => _pickupGuidanceActive = false);
    try {
      await context.push(
        '/client/ride-radar/${Uri.encodeComponent(serviceId)}',
      );
    } finally {
      if (mounted) setState(() => _pickupGuidanceActive = true);
    }
  }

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
        color: AppAppearance.rideSummarySurface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
        border: Border.all(color: AppAppearance.appearanceColorFFDCE5F4),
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
                        fontSize: AppAppearance.fontSizeBodyLarge,
                        fontWeight: AppAppearance.fontWeightBlack,
                      ),
                    ),
                    Text(
                      '$vehicleLabel${vehicleDescription.isEmpty ? '' : ' • $vehicleDescription'}',
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeSmall,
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
                color: AppAppearance.rideRatingStar,
                size: 20,
              ),
              const SizedBox(width: 4),
              Text(
                driver.ratingCount > 0
                    ? driver.ratingAvg.toStringAsFixed(1)
                    : 'Novo',
                style: const TextStyle(
                  fontWeight: AppAppearance.fontWeightBlack,
                ),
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
                style: const TextStyle(
                  fontWeight: AppAppearance.fontWeightBold,
                ),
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
                  style: TextStyle(
                    fontSize: AppAppearance.fontSizeCaption,
                    color: BrandColors.muted,
                  ),
                ),
                const Spacer(),
                Text(
                  driver.vehiclePlate!,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeBody,
                    fontWeight: AppAppearance.fontWeightBlack,
                    letterSpacing: AppAppearance.letterSpacing1_2,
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
      color: AppAppearance.ridePinSurface,
      borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
      border: Border.all(color: AppAppearance.ridePinBorder),
    ),
    child: Row(
      children: [
        const Icon(Icons.lock_rounded, color: AppAppearance.ridePinLock),
        const SizedBox(width: 10),
        const Expanded(
          child: Text(
            'Informe este código ao motorista antes de entrar',
            style: TextStyle(fontWeight: AppAppearance.fontWeightBold),
          ),
        ),
        Text(
          pin,
          style: const TextStyle(
            fontSize: AppAppearance.fontSizeHeadingLarge,
            fontWeight: AppAppearance.fontWeightBlack,
            letterSpacing: AppAppearance.letterSpacing4,
          ),
        ),
      ],
    ),
  );

  Widget _driverMap(ServiceRequest request, AssignedDriver driver) {
    final rawPoint = LatLng(driver.lat!, driver.lng!);
    final routeMatch = matchLocationToRoute(rawPoint, _driverRoute);
    final point = routeMatch?.point ?? rawPoint;
    final passengerPoint = LatLng(request.originLat, request.originLng);
    final distanceMeters = distanceBetweenMeters(point, passengerPoint);
    final isInTrip = request.status == 'IN_PROGRESS';
    final targetPoint =
        isInTrip && request.destLat != null && request.destLng != null
        ? LatLng(request.destLat!, request.destLng!)
        : passengerPoint;
    final isNearTarget =
        request.status == 'ARRIVED' ||
        distanceBetweenMeters(point, targetPoint) <= 200;
    final shouldFollowDriver =
        request.status == 'IN_PROGRESS' && !_mapUserInteracted;
    final fitPoints = _mapUserInteracted || shouldFollowDriver
        ? const <LatLng>[]
        : [point, targetPoint, if (!isNearTarget) ..._driverRoute];
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
      child: SizedBox(
        height: 220,
        child: Stack(
          children: [
            Positioned.fill(
              child: OsmMap(
                controller: _mapController,
                initialCenter: point,
                initialZoom: homeMapZoom,
                cameraFollowPosition: shouldFollowDriver ? point : null,
                cameraFollowHeading: shouldFollowDriver
                    ? routeMatch?.heading
                    : null,
                cameraFollowUpdatedAt: shouldFollowDriver
                    ? driver.locationUpdatedAt
                    : null,
                cameraFollowZoom: rideMapFollowZoom,
                cameraFollowDuration: mapVehiclePositionAnimationDuration,
                cameraFollowPadding: const EdgeInsets.all(28),
                pitch: rideMapFollowPitch,
                fitPoints: fitPoints,
                fitPadding: const EdgeInsets.all(28),
                fitMaxZoom: isNearTarget ? 19 : homeMapFollowZoom,
                routePoints: _driverRoute,
                onUserInteraction: () {
                  if (!_mapUserInteracted) {
                    setState(() => _mapUserInteracted = true);
                  }
                },
                markers: [
                  if (request.status == 'IN_PROGRESS' &&
                      request.destLat != null &&
                      request.destLng != null)
                    homeMapDestinationCard(
                      point: LatLng(request.destLat!, request.destLng!),
                      semanticLabel: 'Destino',
                      travelTime: null,
                      fare:
                          'R\$ ${(request.finalAmount as num).toStringAsFixed(2).replaceAll('.', ',')}',
                    )
                  else
                    homeMapOriginCard(
                      point: passengerPoint,
                      semanticLabel: request.status == 'IN_PROGRESS'
                          ? 'Destino'
                          : 'Origem',
                    ),
                ],
                vehicleMarkers: [
                  homeMapVehicleMarker(
                    id: 'assigned-driver',
                    point: point,
                    vehicleType: driver.vehicleType,
                    title: driver.vehicleType == 'moto' ? 'Moto' : 'Carro',
                    heading: routeMatch?.heading,
                    positionUpdatedAt: driver.locationUpdatedAt,
                    keepUpright: true,
                    routePointsForSnapping: _driverRoute,
                  ),
                ],
              ),
            ),
            if (_mapUserInteracted)
              Positioned(
                top: 10,
                right: 10,
                child: IconButton.filled(
                  tooltip: 'Voltar a acompanhar o motorista',
                  onPressed: () => setState(() => _mapUserInteracted = false),
                  icon: const Icon(Icons.my_location_rounded),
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
                      color: AppAppearance.surface.withValues(alpha: .96),
                      borderRadius: BorderRadius.circular(
                        AppAppearance.radiusLarge,
                      ),
                      boxShadow: const [AppAppearance.componentShadow07],
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.directions_car_rounded,
                          size: 16,
                          color: AppAppearance.rideDriverMapIcon,
                        ),
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            'Motorista a ${formatDistanceMeters(distanceMeters)} de você',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: AppAppearance.fontSizeCaption,
                              fontWeight: AppAppearance.fontWeightExtraBold,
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
                  fontSize: AppAppearance.fontSizeCaptionSmall,
                  fontWeight: AppAppearance.fontWeightExtraBold,
                  letterSpacing: AppAppearance.letterSpacing1,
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
                  fontSize: AppAppearance.fontSizeBodyCompact,
                  fontWeight: AppAppearance.fontWeightBold,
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
/// Mostra o aviso conforme a etapa da corrida — em `IN_PROGRESS`, a tarifa
/// integral deve estar paga e qualquer devolução será mediada pelo suporte.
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
      'A tarifa integral da viagem é R\$ ${_rideTotal.toStringAsFixed(2)} e precisa estar paga antes do cancelamento. '
          'Depois, o suporte analisará qualquer pedido de devolução. Se o pagamento ainda estiver pendente, a viagem continuará ativa.',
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
        Text(
          _warning,
          style: const TextStyle(fontSize: AppAppearance.fontSizeBody),
        ),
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
        style: AppAppearance.filledButtonStyle(
          backgroundColor: BrandColors.error,
          foregroundColor: AppAppearance.paletteWhite,
        ),
        child: const Text('Cancelar viagem'),
      ),
    ],
  );
}
