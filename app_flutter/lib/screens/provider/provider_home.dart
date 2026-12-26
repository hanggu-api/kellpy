import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show
        TargetPlatform,
        defaultTargetPlatform,
        kDebugMode,
        kIsWeb,
        visibleForTesting;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:geolocator/geolocator.dart';
import 'package:just_audio/just_audio.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../providers/service_provider.dart';
import '../../services/provider_api.dart';
import '../../services/navigation_service.dart';
import '../../services/maps_service.dart';
import '../../services/driver_guided_navigation.dart';
import '../../services/ws_service.dart';
import '../../services/verification_service.dart';
import '../../services/driver_interaction_guard.dart';
import '../../services/layout_service.dart';
import '../../services/live_location_session.dart';
import '../../services/native_driver_gps_tracking_service.dart';
import '../../services/tts_service.dart';
import '../../services/driver_offer_voice_assistant.dart';
import '../../services/driver_offer_notification.dart';
import '../../services/ride_offer_voice_scripts.dart';
import '../../models/home_layout.dart';
import '../../l10n/generated/app_localizations.dart';
import '../../modules/payment_wallet/payment_wallet_panel.dart';
import '../../modules/payment_wallet/payment_wallet_service.dart';
import '../../constants/api_config.dart';
import '../../widgets/app_ui/app_dialog.dart';
import '../../widgets/block_renderer.dart';
import '../../widgets/screen_layout_body.dart';
import '../../widgets/osm_map.dart';
import '../../widgets/swipe_to_confirm_button.dart';
import '../../widgets/start_trip_pin_entry.dart';
import '../../widgets/payment_method_info.dart';
import '../../widgets/ride_payment_confirmation_card.dart';
import '../../widgets/ride_progress_card.dart';
import '../../widgets/ride_point_payment_action.dart';
import '../../widgets/ride_safety_actions.dart';
import '../../widgets/offer_passenger_summary.dart';
import '../shared/ride_chat_push_screen.dart';
import '../../widgets/logout_confirmation_dialog.dart';
import '../../theme/app_appearance.dart';
import '../../widgets/skeleton.dart';
import '../../theme/brand_theme.dart';
import 'provider_home_bottom_nav.dart';
import 'provider_profile_visuals.dart';
import '../client/ride_rating.dart';
import '../../utils/address_format.dart';
import '../../utils/avatar_image.dart';
import '../../utils/geo_distance.dart';
import '../../utils/compass_heading.dart';
import '../../utils/ride_time_estimate.dart';
import '../../utils/app_logger.dart';
import '../../utils/perf_monitor.dart';
import '../../utils/provider_trip_update.dart';
import '../../utils/ride_gps_diagnostics.dart';
import '../../widgets/remote_asset_image.dart';
import '../../widgets/driver_ride_debt_card.dart';
import '../../widgets/map_with_dynamic_panel.dart';
import '../../widgets/ride_gps_diagnostics_panel.dart';
import '../../widgets/provider_document_completion_card.dart';
import '../../widgets/driver_navigation_app_picker.dart';

/// Endereco no padrao do projeto. Registros gravados antes do padrao novo
/// (ou texto digitado a mao) continuam legiveis na tela.
String _tripAddress(dynamic value) {
  final raw = value?.toString().trim() ?? '';
  if (raw.isEmpty) return '';
  return normalizeAddressText(raw, includePlaceName: false);
}

String _formatWaitSeconds(int seconds) {
  final duration = Duration(seconds: seconds);
  final remainingSeconds = duration.inSeconds % 60;
  if (remainingSeconds == 0) return '${duration.inMinutes} min';
  return '${duration.inMinutes} min e $remainingSeconds s';
}

String _noShowWaitLabel(Map<String, dynamic> trip) {
  final rawStatus = trip['noShowStatus'];
  if (rawStatus is Map) {
    final status = Map<String, dynamic>.from(rawStatus);
    final requiredWaitSeconds = (status['requiredWaitSeconds'] as num?)
        ?.toInt();
    final signalDetected = status['activitySignalDetected'] == true;
    final signalSource = switch (status['signalSource']) {
      'PASSENGER_MESSAGE' => 'recebido pela conversa',
      'PASSENGER_MOVEMENT' => 'detectado pelo GPS',
      _ => null,
    };
    if (requiredWaitSeconds != null) {
      final signalLabel = signalDetected
          ? 'Sinal automático do passageiro detectado${signalSource == null ? '' : ': $signalSource'}'
          : 'Nenhum sinal automático do passageiro detectado';
      return '$signalLabel. A ausência pode ser confirmada após ${_formatWaitSeconds(requiredWaitSeconds)}.';
    }
  }
  return 'A ausência pode ser confirmada após ${_formatWaitSeconds(300)} de espera.';
}

bool shouldStartDriverOfferAudio({
  required String? currentOfferId,
  required String offerId,
  required bool offerModalVisible,
  required bool isPlaying,
  required bool isPreparing,
}) =>
    offerModalVisible &&
    (currentOfferId != offerId || (!isPlaying && !isPreparing));

@visibleForTesting
bool shouldSkipSimulatedGpsHold({
  required String? serviceId,
  required String? heldServiceId,
  required bool forceRefresh,
}) => serviceId != null && serviceId == heldServiceId && !forceRefresh;

@visibleForTesting
bool shouldUseSimulatedGpsForArrival({
  required bool isDebugMode,
  required String? serviceId,
  required String? heldServiceId,
}) => isDebugMode && serviceId != null && serviceId == heldServiceId;

@visibleForTesting
bool shouldTrackProviderLocation({
  required bool isAndroid,
  required bool isAvailable,
  required bool hasActiveTrip,
}) => isAndroid || isAvailable || hasActiveTrip;

@visibleForTesting
bool shouldShowDriverGpsMetricsPanel({
  required bool isWeb,
  required bool isDebugMode,
  required bool hasActiveTrip,
  required bool isGuidedNavigationVisible,
}) => isWeb && isDebugMode && hasActiveTrip && !isGuidedNavigationVisible;

@visibleForTesting
bool shouldFollowProviderMap({
  required bool isAvailable,
  required bool hasActiveTrip,
  required bool manuallyMoved,
}) => (isAvailable || hasActiveTrip) && !manuallyMoved;

double? driverCameraFollowHeading({
  required LatLng? position,
  required List<LatLng> route,
  required double? gpsHeading,
  double? movementHeading,
  double? simulatedHeading,
}) {
  if (simulatedHeading != null && simulatedHeading.isFinite) {
    return (simulatedHeading % 360 + 360) % 360;
  }
  if (movementHeading != null &&
      movementHeading.isFinite &&
      movementHeading >= 0 &&
      movementHeading < 360) {
    return movementHeading;
  }
  final routeHeading = position == null
      ? null
      : matchLocationToRoute(position, route)?.heading;
  if (routeHeading != null) return routeHeading;
  return gpsHeading != null &&
          gpsHeading.isFinite &&
          gpsHeading >= 0 &&
          gpsHeading < 360
      ? gpsHeading
      : null;
}

@visibleForTesting
double? providerRadarCameraHeading({
  required bool hasActiveTrip,
  required double? compassHeading,
  required LatLng? position,
  required List<LatLng> route,
  required double? gpsHeading,
  double? movementHeading,
  double? simulatedHeading,
}) {
  if (!hasActiveTrip) return compassHeading ?? 0;
  return driverCameraFollowHeading(
    position: position,
    route: route,
    gpsHeading: gpsHeading,
    movementHeading: movementHeading,
    simulatedHeading: simulatedHeading,
  );
}

bool shouldPauseProviderMapFollowOnGesture({required bool hasActiveTrip}) =>
    !hasActiveTrip;

bool shouldAutomaticallyStartRidePointOrder({
  required String status,
  required String paymentMethod,
  required String paymentStatus,
  required bool hasOrder,
  required String? pointCashFallbackStatus,
}) =>
    status == 'IN_PROGRESS' &&
    paymentMethod == 'MERCADOPAGO_POINT' &&
    paymentStatus == 'PENDING' &&
    !hasOrder &&
    pointCashFallbackStatus != 'REQUESTED' &&
    pointCashFallbackStatus != 'PROCESSING';

@visibleForTesting
bool shouldShowAcceptedProviderOffer(Map<String, dynamic> offer) {
  if (offer['status'] == 'PENDING' || offer['service'] is! Map) return false;

  final service = Map<String, dynamic>.from(offer['service'] as Map);
  final proposal = service['cancellationProposal'];
  final needsEarlyDropoffReceipt =
      proposal is Map &&
      proposal['requestType'] == 'EARLY_DROPOFF' &&
      proposal['status'] == 'DRIVER_RECEIPT_PENDING';
  final completedPointPaymentPending =
      service['status'] == 'COMPLETED' &&
      service['paymentMethod'] == 'MERCADOPAGO_POINT' &&
      service['paymentStatus'] == 'PENDING';

  return !completedPointPaymentPending || needsEarlyDropoffReceipt;
}

@visibleForTesting
void registerProviderHomeEventListeners({
  required void Function(
    String event,
    void Function(Map<String, dynamic> data) handler,
  )
  listen,
  required VoidCallback refresh,
  required VoidCallback onSessionInvalid,
}) {
  const refreshEvents = {
    'service:dispatch',
    'service:accepted',
    'service:status',
    'service:payment',
    'service:payment-method',
  };
  for (final event in refreshEvents) {
    listen(event, (_) => refresh());
  }
  listen('session:invalid', (_) => onSessionInvalid());
}

@visibleForTesting
void registerProviderRideEventListeners({
  required void Function(
    String event,
    void Function(Map<String, dynamic> data) handler,
  )
  listen,
  required String serviceId,
  required VoidCallback refresh,
  required VoidCallback onCancellation,
}) {
  const refreshEvents = {
    'service:payment',
    'service:waiting',
    'service:payment-cash-fallback',
    'service:payment-method',
    'service:cancellation-proposal',
  };
  for (final event in refreshEvents) {
    listen(event, (data) {
      if (data['serviceId'] == serviceId) refresh();
    });
  }
  listen('service:status', (data) {
    if (data['serviceId'] != serviceId) return;
    if (data['status'] == 'CANCELLED') onCancellation();
    refresh();
  });
}

@visibleForTesting
bool isPassengerCancelledRide(Map<String, dynamic> service) {
  final clientId = service['clientId'];
  return service['status'] == 'CANCELLED' &&
      clientId is String &&
      clientId.isNotEmpty &&
      service['cancelledBy'] == clientId;
}

@visibleForTesting
double cancellationFeeFromService(Map<String, dynamic> service) {
  final value = service['cancellationFee'];
  if (value == null) return 0;

  final fee = value is num ? value.toDouble() : double.tryParse('$value');
  if (fee == null || !fee.isFinite || fee < 0) {
    throw const FormatException('Invalid cancellation fee.');
  }
  return fee;
}

@visibleForTesting
bool shouldConfirmCashBeforeCompletingRide({
  required String status,
  required String paymentMethod,
  required String paymentStatus,
}) =>
    status == 'IN_PROGRESS' &&
    paymentMethod == 'CASH' &&
    paymentStatus != 'PAID';

class CashTenderedDialog extends StatefulWidget {
  final String fareText;

  const CashTenderedDialog({required this.fareText, super.key});

  @override
  State<CashTenderedDialog> createState() => _CashTenderedDialogState();
}

class _CashTenderedDialogState extends State<CashTenderedDialog> {
  String _enteredAmount = '';

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Receber pagamento em dinheiro'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Valor da corrida: ${widget.fareText}'),
        const SizedBox(height: 12),
        TextField(
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (value) => _enteredAmount = value,
          decoration: const InputDecoration(
            labelText: 'Valor da nota recebida',
            prefixText: 'R\$ ',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Se houver troco, o app calcula o valor. Devolva o troco ao passageiro por Pix.',
          style: TextStyle(fontSize: AppAppearance.fontSizeCaption),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Voltar'),
      ),
      FilledButton(
        onPressed: () {
          final amount = double.tryParse(
            _enteredAmount.trim().replaceAll(',', '.'),
          );
          if (amount == null || !amount.isFinite || amount <= 0) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Informe um valor de nota válido.')),
            );
            return;
          }
          Navigator.pop(context, amount);
        },
        child: const Text('Confirmar recebimento'),
      ),
    ],
  );
}

class ProviderPassengerCancellationNotice extends StatelessWidget {
  final bool isPassengerCancellationConfirmed;
  final bool isLoading;
  final bool hasError;
  final bool isFreeCancellation;
  final String? amount;
  final VoidCallback onRetry;
  final VoidCallback onDismiss;

  const ProviderPassengerCancellationNotice({
    required this.isPassengerCancellationConfirmed,
    required this.isLoading,
    required this.hasError,
    required this.isFreeCancellation,
    required this.amount,
    required this.onRetry,
    required this.onDismiss,
    super.key,
  }) : assert(isLoading || hasError || amount != null);

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final textTheme = Theme.of(context).textTheme;
    return SoftCard(
      padding: const EdgeInsets.all(AppAppearance.spacing16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.cancel_outlined, color: BrandColors.error),
              const SizedBox(width: AppAppearance.spacing8),
              Expanded(
                child: Text(
                  isPassengerCancellationConfirmed
                      ? l10n.passengerCancelledRideNoticeTitle
                      : l10n.rideCancelled,
                  style: textTheme.titleMedium?.copyWith(
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
              ),
              IconButton(
                tooltip: l10n.cancellationNoticeDismiss,
                onPressed: onDismiss,
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          const SizedBox(height: AppAppearance.spacing8),
          if (hasError)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.passengerCancellationDetailsError),
                const SizedBox(height: AppAppearance.spacing8),
                OutlinedButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh),
                  label: Text(l10n.retry),
                ),
              ],
            )
          else if (isLoading)
            Row(
              children: [
                const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                const SizedBox(width: AppAppearance.spacing8),
                Expanded(child: Text(l10n.passengerCancellationFeeLoading)),
              ],
            )
          else if (isFreeCancellation)
            Text(l10n.passengerCancellationFreeUnderThreshold)
          else
            Text(l10n.passengerCancellationFeeNotice(amount!)),
          const SizedBox(height: AppAppearance.spacing8),
          Row(
            children: [
              const Icon(
                Icons.info_outline,
                size: 18,
                color: BrandColors.muted,
              ),
              const SizedBox(width: AppAppearance.spacing8),
              Expanded(
                child: Text(
                  l10n.cancellationPolicyLearnMore,
                  style: textTheme.bodyMedium?.copyWith(
                    color: BrandColors.muted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DriverCancellationNotice {
  final String serviceId;
  final double? fee;
  final bool isPassengerCancellationConfirmed;
  final bool isLoading;
  final bool hasError;

  const _DriverCancellationNotice.loading(this.serviceId)
    : fee = null,
      isPassengerCancellationConfirmed = false,
      isLoading = true,
      hasError = false;

  const _DriverCancellationNotice.loaded(this.serviceId, this.fee)
    : isPassengerCancellationConfirmed = true,
      isLoading = false,
      hasError = false;

  const _DriverCancellationNotice.failed(
    this.serviceId, {
    this.isPassengerCancellationConfirmed = false,
  }) : fee = null,
       isLoading = false,
       hasError = true;
}

Marker homeMapPickupDot({
  required LatLng point,
  required String semanticLabel,
  double size = 20,
}) => _driverOfferEndpointDot(
  point: point,
  semanticLabel: semanticLabel,
  color: AppAppearance.paletteGreen,
  size: size,
);

Marker homeMapDropoffDot({
  required LatLng point,
  required String semanticLabel,
  double size = 20,
}) => _driverOfferEndpointDot(
  point: point,
  semanticLabel: semanticLabel,
  color: AppAppearance.appRed,
  size: size,
);

Marker _driverOfferEndpointDot({
  required LatLng point,
  required String semanticLabel,
  required Color color,
  required double size,
}) => Marker(
  point: point,
  width: size,
  height: size,
  alignment: Alignment.center,
  child: Semantics(
    label: semanticLabel,
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(
          color: AppAppearance.paletteWhite,
          width: AppAppearance.layoutSize3,
        ),
        boxShadow: const [AppAppearance.componentShadow19],
      ),
    ),
  ),
);

class ProviderHomeScreen extends StatefulWidget {
  final int tab;
  final ProviderApi? api;
  final PaymentWalletService? paymentWalletService;
  final Map<String, dynamic>? initialFavoriteRideInfo;
  final String? initialCancellationServiceId;
  final String? initialVoiceOfferId;

  const ProviderHomeScreen({
    super.key,
    this.tab = 0,
    this.api,
    this.paymentWalletService,
    this.initialFavoriteRideInfo,
    this.initialCancellationServiceId,
    this.initialVoiceOfferId,
  });
  @override
  State<ProviderHomeScreen> createState() => _ProviderHomeScreenState();
}

class _ProviderHomeScreenState extends State<ProviderHomeScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final ProviderApi _api;
  late final PaymentWalletService _paymentWalletService;
  late final bool _ownsPaymentWalletService;
  late final LocationProvider _location;
  late final bool _ownsLocation;
  late final NativeDriverGpsTrackingService _nativeDriverGps;
  late final String? Function() _authTokenProvider;
  late final MapsService _maps;
  final LiveLocationSession _liveLocationSession = LiveLocationSession();
  late final DriverGuidedNavigationService _driverGuidedNavigation;
  late final NavigationService _navigationService;
  final DriverInteractionGuard _interactionGuard = DriverInteractionGuard();
  final _mapController = MapController();
  final _offerMapController = MapController();
  final _historyMapController = MapController();
  RideGpsDiagnostics _driverGpsDiagnostics = RideGpsDiagnostics();
  WsService? _ws;
  WsService? _rideWs;
  String? _rideWsServiceId;
  _DriverCancellationNotice? _rideCancellationNotice;
  final Set<String> _cancellationNoticeRequestsInFlight = {};
  Timer? _timer;
  Timer? _locationTimer;
  Duration _locationPollingInterval = const Duration(seconds: 15);
  Timer? _offerExpiryTimer;
  final AudioPlayer _offerAudioPlayer = AudioPlayer();
  final AudioPlayer _voicePromptPlayer = AudioPlayer();
  final DriverOfferVoiceAssistant _offerVoiceAssistant =
      DriverOfferVoiceAssistant();
  final Set<String> _voiceAnnouncementStartedIds = {};
  final Set<String> _dropoffAnnouncedServiceIds = {};
  late final StreamSubscription<PlayerState> _offerAudioStateSubscription;
  Future<void>? _offerAudioSetup;
  String? _offerSoundOfferId;
  String? _voiceTargetOfferId;
  String? _voiceModalOfferId;
  String? _offerVoiceStatusOfferId;
  String? _offerVoiceStatus;
  String? _activeVoiceOfferId;
  bool _offerAudioReady = false;
  bool _offerResponseInProgress = false;
  String? _pointOrderStartingServiceId;
  LatLng? _lastPersistedArrivedLocation;
  bool _arrivalLocationAckPending = false;
  bool _arrivedLocationPublishInFlight = false;
  bool _loading = true,
      _refreshing = false,
      _refreshQueued = false,
      _busy = false,
      _locating = false;
  Future<bool>? _locationUpdateFuture;
  String _busyHint = 'Aguarde a operação atual concluir';
  String? _error, _locationError, _arrivalError, _arrivalErrorServiceId;
  String? _screenTitle;
  Map<String, dynamic>? _profile;
  final Map<String, Map<String, double>> _cashPaymentReceipts = {};
  bool _pointMenuLoading = true;
  bool _pointMenuRequestInFlight = false;
  bool _pointMenuConnected = false;
  bool _pointMenuReady = false;
  String _pointMenuMessage = 'Verificando maquininha...';
  String? _pointMenuError;
  bool _settingsReadinessLoading = true;
  bool _settingsReadinessRequestInFlight = false;
  String? _settingsReadinessError;
  Map<String, bool> _settingsReadinessChecks = const {};
  VerificationStatusInfo? _verificationStatus;
  bool _verificationStatusLoading = true;
  bool _verificationStatusRequestInFlight = false;
  String? _verificationStatusError;
  Map<String, dynamic> _earnings = {};
  List<Map<String, dynamic>> _offers = [], _history = [];
  String? _expandedHistoryTripId;
  Map<String, dynamic>? _expandedHistoryDetails;
  bool _historyDetailsLoading = false;
  String? _historyDetailsError;
  List<Map<String, dynamic>> _pointCharges = [];
  bool _pointChargesLoading = true;
  bool _pointChargesStatusSyncError = false;
  String? _pointChargesError;
  LatLng? _position;
  LatLng? _passengerPosition;
  String? _passengerLocationServiceId;
  bool _passengerLocationRefreshing = false;
  List<LatLng> _route = [];
  String? _routeKey;
  List<LatLng> _passengerTripRoute = [];
  String? _passengerTripRouteKey;
  List<List<LatLng>> _completedRideRouteSegments = [];
  String? _providerRouteProgressStage;
  LatLng? _lastTripRouteTrimPosition;
  LatLng? _lastCameraCenter;
  static const double _cameraFollowDistanceThresholdM = 8.0;
  bool _providerMapManuallyMoved = false;
  String? _providerMapTripId;
  final GlobalKey _radarBottomPanelKey = GlobalKey();
  double _radarBottomPanelHeight = 0;
  bool _radarPanelMeasureQueued = false;
  bool _simulatingGps = false;
  bool _externalNavigationPending = false;
  String? _minimizedActiveTripId;
  List<LatLng> _offerRouteToPassenger = [];
  List<LatLng> _offerRouteTrip = [];
  String? _offerRoutesLoaded;
  static const double _pickupArrivalRadiusKm = 0.08;
  String? _simulatedGpsHoldServiceId;
  LatLng? _simulatedGpsHoldPosition;
  Timer? _simTimer;
  StreamSubscription<Position>? _providerLocationSubscription;
  StreamSubscription<NativeDriverGpsSyncResult>?
  _nativeDriverGpsSyncSubscription;
  StreamSubscription<Map<String, dynamic>>? _driverGuidedNavigationEvents;
  String? _providerLocationStreamServiceId;
  bool _usingNativeDriverLocationStream = false;
  bool _nativeDriverGpsActive = false;
  String? _nativeDriverGpsSyncError;
  String? _guidedNavigationServiceId;
  DriverGuidedNavigationStage? _guidedNavigationStartedStage;
  bool _guidedNavigationStarting = false;
  bool _navigationResolving = false;
  bool _guidedNavigationNativeOpen = false;
  bool _guidedNavigationPickupArrived = false;
  bool _guidedNavigationDestinationArrived = false;
  late final AnimationController _gpsPositionAnimation;
  LatLng? _gpsAnimationFrom;
  LatLng? _gpsAnimationTo;
  double? _gpsAnimationHeading;
  LatLng? _gpsHeadingAnchorPosition;
  double? _gpsMotionHeading;
  double? _deviceCompassHeading;
  StreamSubscription<MagnetometerEvent>? _providerCompassSubscription;
  StreamSubscription<AccelerometerEvent>? _providerGravitySubscription;
  AccelerometerEvent? _lastProviderGravity;
  bool _providerCompassPrimed = false;
  DateTime? _lastStreamLocationSyncAt;
  double _simBearing = 0.0; // direção atual do veículo (graus)
  bool _dynamicIslandExpanded = false;
  final Set<String> _providerRatingShown = <String>{};
  final Set<String> _providerRatingSubmitted = <String>{};

  // Server-Driven UI: o backend decide quais blocos aparecem na Home do
  // motorista (toggle de disponibilidade, ganhos, feed de chamadas). Sem
  // layout, o app se comporta como antes. O token vem do AuthProvider.
  late final LayoutService _layoutService;
  bool _layoutLoading = true;
  HomeLayout _layout = const HomeLayout(
    key: 'provider_home',
    title: 'Home do motorista',
    version: 0,
    source: 'default',
    blocks: [],
  );

  /// Primeiro bloco habilitado do tipo [type] no layout atual.
  LayoutBlock? _blockOfType(String type) {
    for (final block in _layout.blocks) {
      if (block.type == type) return block;
    }
    return null;
  }

  /// true quando o bloco existe e está visível no contexto atual. Bloco ausente
  /// em layout de banco significa desativado; layout padrão mantém o fallback.
  bool _blockVisible(String type) {
    return _layout.isBlockVisible(
      type,
      hasDestination: true,
      isAvailable: _available,
    );
  }

  Widget _arrivalRecoveryAction(Map<String, dynamic> trip) {
    final status = trip['status'] as String? ?? '';
    final serviceId = trip['id'] as String?;
    final error = serviceId == _arrivalErrorServiceId ? _arrivalError : null;
    if (error == null ||
        !const {'ACCEPTED', 'MISSED_PICKUP'}.contains(status)) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        children: [
          Text(
            error,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppAppearance.appRed,
              fontSize: AppAppearance.fontSizeCaption,
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _busy ? null : () => _advanceActiveTrip(trip),
            icon: Icon(
              _locating ? Icons.gps_fixed_rounded : Icons.my_location_rounded,
            ),
            label: Text(
              _locating
                  ? 'Atualizando GPS...'
                  : 'Atualizar GPS e tentar novamente',
            ),
            style: AppAppearance.outlinedButtonStyle(
              minimumSize: const Size.fromHeight(46),
              foregroundColor: AppAppearance.materialBlue.shade800,
              side: BorderSide(color: AppAppearance.materialBlue.shade300),
            ),
          ),
        ],
      ),
    );
  }

  /// O modal de oferta cobre a tela inteira. Desligado no painel, a oferta
  /// volta a aparecer no radar em vez de abrir sobre o mapa.
  bool get _showOfferModal =>
      _voiceModalOfferId == _pendingOffer?['offerId'] ||
      _blockVisible('offer_modal');

  /// Carrega o layout da Home do motorista; falha não quebra a tela.
  Future<void> _loadLayout() async {
    if (mounted) setState(() => _layoutLoading = true);
    final layout = await _layoutService.loadHome('PROVIDER');
    if (!mounted) return;
    setState(() {
      _layout = layout;
      _layoutLoading = false;
    });
    _syncOfferSound();
  }

  /// Inicia o simulador GPS seguindo a rota OSRM a 40 km/h em debug.
  /// Calcula o bearing entre pontos para rotacionar o mapa como um GPS real.
  Future<void> _startGpsSimulation(
    double targetLat,
    double targetLng,
    String tripId,
    String? nextStatus,
  ) async {
    if (_position == null) return;
    _simTimer?.cancel();
    _simulatedGpsHoldPosition = null;
    setState(() => _simulatingGps = true);

    // 1. Busca rota OSRM real (ou cria lista linear como fallback)
    List<LatLng> route;
    if (_maps.isConfigured) {
      try {
        final pts = await _maps.getRoute(
          originLat: _position!.latitude,
          originLng: _position!.longitude,
          destLat: targetLat,
          destLng: targetLng,
        );
        route = pts.map((p) => LatLng(p.lat, p.lng)).toList();
      } catch (_) {
        route = [];
      }
    } else {
      route = [];
    }

    // Fallback: rota linear direta
    if (route.length < 2) {
      route = [_position!, LatLng(targetLat, targetLng)];
    }

    if (!mounted) return;

    // 2. Percorre a rota ponto a ponto a uma velocidade controlada.
    final speedKmH = kDebugMode ? 40.0 : 35.0;
    if (_guidedNavigationNativeOpen) {
      try {
        await _driverGuidedNavigation.startSimulation(speedKmh: speedKmH);
      } on PlatformException catch (error) {
        await _stopGuidedNavigationSimulation();
        if (!mounted) return;
        setState(() => _simulatingGps = false);
        _showGuidedNavigationError(
          error.message ?? 'Não foi possível simular a rota no Mapbox.',
        );
        return;
      } on MissingPluginException {
        if (!mounted) return;
        setState(() => _simulatingGps = false);
        _showGuidedNavigationError(
          'A simulação do Mapbox não está disponível nesta plataforma.',
        );
        return;
      } catch (error) {
        await _stopGuidedNavigationSimulation();
        if (!mounted) return;
        setState(() => _simulatingGps = false);
        _showGuidedNavigationError(
          'Não foi possível simular a rota no Mapbox: ${_message(error)}',
        );
        return;
      }
    }

    const intervalMs = 16;
    final speedMs = speedKmH / 3.6; // m/s
    final advanceM = speedMs * (intervalMs / 1000.0); // metros por tick

    int segIdx = 0; // índice do segmento atual
    double traveled = 0.0; // metros percorridos no segmento atual
    bool syncing = false;
    DateTime? lastSyncAt;

    _simTimer = Timer.periodic(const Duration(milliseconds: intervalMs), (
      timer,
    ) async {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final active = _activeTrip;
      if (active == null ||
          active['id'] != tripId ||
          (nextStatus == 'ARRIVED' &&
              !['ACCEPTED', 'MISSED_PICKUP'].contains(active['status'])) ||
          (nextStatus == 'COMPLETED' && active['status'] != 'IN_PROGRESS')) {
        timer.cancel();
        await _stopGuidedNavigationSimulation();
        if (!mounted) return;
        setState(() => _simulatingGps = false);
        return;
      }

      final from = route[segIdx];
      final to = route[segIdx + 1];
      final segLen =
          _haversineDistance(
            from.latitude,
            from.longitude,
            to.latitude,
            to.longitude,
          ) *
          1000.0; // em metros

      traveled += advanceM;

      // Avança de segmento enquanto tiver excesso de distância
      double excess = traveled - segLen;
      while (excess >= 0 && segIdx < route.length - 2) {
        segIdx++;
        traveled = excess;
        final next = route[segIdx + 1];
        final nextLen =
            _haversineDistance(
              route[segIdx].latitude,
              route[segIdx].longitude,
              next.latitude,
              next.longitude,
            ) *
            1000.0;
        excess = traveled - nextLen;
      }

      // Interpola posição dentro do segmento atual
      final curFrom = route[segIdx];
      final curTo = (segIdx + 1 < route.length)
          ? route[segIdx + 1]
          : route.last;
      final curSegLen =
          _haversineDistance(
            curFrom.latitude,
            curFrom.longitude,
            curTo.latitude,
            curTo.longitude,
          ) *
          1000.0;
      final t = curSegLen > 0 ? (traveled / curSegLen).clamp(0.0, 1.0) : 1.0;
      final lat = curFrom.latitude + (curTo.latitude - curFrom.latitude) * t;
      final lng = curFrom.longitude + (curTo.longitude - curFrom.longitude) * t;

      // Calcula bearing (direção) para rotacionar o mapa
      final bearing = _bearingBetween(
        curFrom.latitude,
        curFrom.longitude,
        curTo.latitude,
        curTo.longitude,
      );

      setState(() {
        _position = LatLng(lat, lng);
        _gpsAnimationTo = _position;
        _simBearing = bearing;
      });

      // Move e rotaciona o mapa estilo GPS depois do layout atual.
      _scheduleMapMove(LatLng(lat, lng), 16.5, -bearing);

      final reached = segIdx == route.length - 2 && t >= 1;
      final now = DateTime.now();
      if (syncing) return;
      final previousSyncAt = lastSyncAt;
      if (!reached &&
          previousSyncAt != null &&
          now.difference(previousSyncAt) < const Duration(seconds: 1)) {
        return;
      }
      if (reached) {
        timer.cancel();
      }
      syncing = true;
      lastSyncAt = now;
      try {
        if (reached) {
          if (_usesNativeDriverGps && _nativeDriverGpsActive) {
            await _stopNativeDriverGpsTracking();
          }
          _simulatedGpsHoldServiceId = tripId;
          _simulatedGpsHoldPosition = LatLng(lat, lng);
        }
        final capturedAt = DateTime.now().toUtc();
        final sample = _liveLocationSession.createSample(
          lat: lat,
          lng: lng,
          capturedAt: capturedAt,
          accuracyM: 5,
          speedMps: reached ? 0 : speedKmH / 3.6,
          headingDeg: bearing,
        );
        if (!_sendActiveRideLocation(tripId, sample)) {
          throw StateError(
            'WebSocket da corrida indisponível para enviar GPS.',
          );
        }
      } catch (error) {
        timer.cancel();
        await _stopGuidedNavigationSimulation();
        if (mounted) setState(() => _error = _message(error));
      } finally {
        syncing = false;
        if (mounted && !timer.isActive) {
          setState(() => _simulatingGps = false);
        }
      }
    });
  }

  Future<void> _stopGuidedNavigationSimulation() async {
    if (!_guidedNavigationNativeOpen) return;
    try {
      await _driverGuidedNavigation.stopSimulation();
    } on PlatformException catch (error) {
      _showGuidedNavigationError(
        error.message ?? 'Não foi possível encerrar a simulação do Mapbox.',
      );
    } on MissingPluginException {
      _showGuidedNavigationError(
        'A simulação do Mapbox não está disponível nesta plataforma.',
      );
    }
  }

  /// Calcula o azimute/bearing de (lat1,lng1) → (lat2,lng2) em graus [0..360).
  double _bearingBetween(double lat1, double lng1, double lat2, double lng2) {
    final dLng = (lng2 - lng1) * math.pi / 180.0;
    final phi1 = lat1 * math.pi / 180.0;
    final phi2 = lat2 * math.pi / 180.0;
    final y = math.sin(dLng) * math.cos(phi2);
    final x =
        math.cos(phi1) * math.sin(phi2) -
        math.sin(phi1) * math.cos(phi2) * math.cos(dLng);
    return (math.atan2(y, x) * 180.0 / math.pi + 360.0) % 360.0;
  }

  void _scheduleMapMove(LatLng center, double zoom, [double? rotation]) {
    if (_activeTrip != null || _available || _providerMapManuallyMoved) return;
    final lastCenter = _lastCameraCenter;
    if (lastCenter != null) {
      final movedMeters =
          _haversineDistance(
            lastCenter.latitude,
            lastCenter.longitude,
            center.latitude,
            center.longitude,
          ) *
          1000.0;
      if (movedMeters < _cameraFollowDistanceThresholdM && rotation == null) {
        return;
      }
    }
    _lastCameraCenter = center;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      Future<void>.delayed(Duration.zero, () {
        if (!mounted) return;
        try {
          if (rotation == null) {
            _mapController.move(center, zoom);
          } else {
            _mapController.move(center, zoom);
          }
        } catch (_) {
          // O mapa pode ainda estar montando ou sendo desmontado.
        }
      });
    });
  }

  void _toggleProviderMapFollow() {
    if (_providerMapManuallyMoved) {
      _recenterProviderMap();
      return;
    }
    setState(() => _providerMapManuallyMoved = true);
  }

  void _recenterProviderMap() {
    final activeTrip = _activeTrip;
    setState(() => _providerMapManuallyMoved = false);
    if (activeTrip != null) {
      return;
    }

    final position = _position;
    if (position == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        _mapController.move(position, 16.5);
        _lastCameraCenter = position;
      } catch (_) {
        // O mapa pode ainda estar montando ou sendo desmontado.
      }
    });
  }

  bool get _available => _profile?['available'] == true;
  double get _todayEarnings =>
      num.tryParse('${_earnings['todayNet']}')?.toDouble() ?? 0;
  String get _localDayStartUtc {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day).toUtc().toIso8601String();
  }

  Map<String, dynamic>? get _pendingOffer {
    final list = _offers
        .where((o) => o['status'] == 'PENDING' && o['service'] is Map)
        .toList();
    final targetOfferId = _voiceTargetOfferId;
    if (targetOfferId != null) {
      for (final offer in list) {
        if (offer['offerId']?.toString() == targetOfferId) return offer;
      }
      return null;
    }
    return list.isNotEmpty ? list.first : null;
  }

  List<Map<String, dynamic>> get _acceptedOffers =>
      _offers.where(shouldShowAcceptedProviderOffer).toList();

  static const _paths = [
    '/provider/home',
    '/provider/wallet',
    '/provider/activity',
    '/provider/settings',
  ];

  Future<void> _openWalletPointCharge(String chargeId) async {
    await context.push(
      '/provider/point-charge?chargeId=${Uri.encodeComponent(chargeId)}',
    );
    if (!mounted) return;
    await _loadPointCharges();
  }

  static const _titles = ['Início', 'Ganhos', 'Corridas', 'Perfil'];

  @override
  void initState() {
    super.initState();
    _offerAudioStateSubscription = _offerAudioPlayer.playerStateStream.listen((
      state,
    ) {
      if (state.processingState == ProcessingState.completed) {
        _syncOfferSound();
      }
    });
    _interactionGuard.addListener(_onInteractionGuardChanged);
    unawaited(_interactionGuard.start());
    _gpsPositionAnimation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    )..addListener(_updateAnimatedGpsPosition);
    WidgetsBinding.instance.addObserver(this);
    _startProviderCompassTracking();
    final auth = context.read<AuthProvider>();
    _authTokenProvider = () => auth.token;
    _ownsPaymentWalletService = widget.paymentWalletService == null;
    _paymentWalletService =
        widget.paymentWalletService ??
        PaymentWalletService(tokenProvider: () => auth.token);
    _layoutService = LayoutService(
      http.Client(),
      tokenProvider: _authTokenProvider,
    );
    _api = widget.api ?? ProviderApi(token: _authTokenProvider);
    _navigationService = NavigationService(_api);
    final sharedLocation = context.read<LocationProvider?>();
    _location =
        sharedLocation ?? LocationProvider(tokenProvider: () => auth.token);
    _ownsLocation = sharedLocation == null;
    _nativeDriverGps = NativeDriverGpsTrackingService();
    _maps = MapsService(tokenProvider: () => auth.token);
    _driverGuidedNavigation = DriverGuidedNavigationService();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _voiceTargetOfferId = widget.initialVoiceOfferId?.trim();
      if (_voiceTargetOfferId?.isEmpty == true) _voiceTargetOfferId = null;
      final cancellationServiceId = widget.initialCancellationServiceId;
      if (cancellationServiceId != null && cancellationServiceId.isNotEmpty) {
        unawaited(_loadPassengerCancellationNotice(cancellationServiceId));
      }
      _refresh();
      unawaited(_loadPointMenuStatus());
      if (widget.tab == 1) unawaited(_loadPointCharges());
      if (widget.tab == 3) {
        unawaited(_loadSettingsReadiness());
      }
      if (widget.tab == 0) unawaited(_loadVerificationStatus());
      _loadLayout();
      if (widget.api == null) {
        _ws = WsService(tokenProvider: () => auth.token, dispatchChannel: true)
          ..connect();
        registerProviderHomeEventListeners(
          listen: _ws!.listen,
          refresh: () => unawaited(_refresh()),
          onSessionInvalid: () => unawaited(_forceLogout()),
        );
      }
    });
    _timer = Timer.periodic(const Duration(seconds: 30), (_) {
      PerfMonitor.countEvent('timer.provider.refresh_tick');
      _refresh();
    });
    _locationTimer = Timer.periodic(_locationPollingInterval, (_) {
      PerfMonitor.countEvent('timer.provider.location_tick');
      if (_nativeDriverGpsActive) return;
      if (_providerLocationStreamServiceId != null &&
          _providerLocationStreamServiceId == _activeTrip?['id']) {
        return;
      }
      if (_available || _activeTrip != null) unawaited(_updateLocation());
    });
  }

  @override
  void didUpdateWidget(covariant ProviderHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.tab != oldWidget.tab) {
      if (widget.tab == 0) {
        _startProviderCompassTracking();
      } else {
        _stopProviderCompassTracking();
      }
    }
    if (widget.initialVoiceOfferId != oldWidget.initialVoiceOfferId) {
      _voiceTargetOfferId = widget.initialVoiceOfferId?.trim();
      if (_voiceTargetOfferId?.isEmpty == true) _voiceTargetOfferId = null;
      _voiceModalOfferId = null;
      if (_voiceTargetOfferId?.isNotEmpty == true) unawaited(_refresh());
    }
    final cancellationServiceId = widget.initialCancellationServiceId;
    if (cancellationServiceId != null &&
        cancellationServiceId.isNotEmpty &&
        cancellationServiceId != oldWidget.initialCancellationServiceId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_loadPassengerCancellationNotice(cancellationServiceId));
        }
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopProviderCompassTracking();
    _interactionGuard.removeListener(_onInteractionGuardChanged);
    _interactionGuard.dispose();
    if (_ownsPaymentWalletService) _paymentWalletService.dispose();
    _layoutService.dispose();
    _timer?.cancel();
    _locationTimer?.cancel();
    _offerExpiryTimer?.cancel();
    unawaited(_offerAudioStateSubscription.cancel());
    unawaited(_offerAudioPlayer.dispose());
    unawaited(_voicePromptPlayer.dispose());
    unawaited(_offerVoiceAssistant.dispose());
    unawaited(TtsService.instance.stop());
    _providerLocationSubscription?.cancel();
    unawaited(
      _nativeDriverGpsSyncSubscription?.cancel() ?? Future<void>.value(),
    );
    unawaited(_disposeNativeDriverGps());
    unawaited(_driverGuidedNavigationEvents?.cancel() ?? Future<void>.value());
    _gpsPositionAnimation.dispose();
    _ws?.dispose();
    _rideWs?.dispose();
    _api.dispose();
    if (_ownsLocation) _location.dispose();
    _maps.dispose();
    _mapController.dispose();
    _offerMapController.dispose();
    _historyMapController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _stopProviderCompassTracking();
      _timer?.cancel();
      _locationTimer?.cancel();
      _timer = null;
      _locationTimer = null;
      if ((state == AppLifecycleState.paused ||
              state == AppLifecycleState.detached) &&
          _activeVoiceOfferId != null) {
        final offerId = _activeVoiceOfferId!;
        _activeVoiceOfferId = null;
        _offerVoiceStatusOfferId = offerId;
        _offerVoiceStatus = 'Voz pausada. Use os botões da oferta.';
        unawaited(_offerVoiceAssistant.stop());
        unawaited(TtsService.instance.stop());
      }
      unawaited(_interactionGuard.stop());
      return;
    }
    _startProviderCompassTracking();
    unawaited(_interactionGuard.start());
    _timer ??= Timer.periodic(const Duration(seconds: 30), (_) {
      PerfMonitor.countEvent('timer.provider.refresh_tick');
      _refresh();
    });
    if (_available || _activeTrip != null) {
      _setLocationPollingInterval(_locationPollingInterval.inSeconds);
    }
    unawaited(_loadPointMenuStatus());
    if (!_externalNavigationPending) return;
    _externalNavigationPending = false;
    unawaited(_resumeAfterExternalNavigation());
  }

  void _onInteractionGuardChanged() {
    if (mounted) setState(() {});
  }

  void _startProviderCompassTracking() {
    if (widget.tab != 0) return;
    _stopProviderCompassTracking();
    _providerCompassPrimed = false;
    _providerGravitySubscription = accelerometerEventStream().listen(
      (event) => _lastProviderGravity = event,
      onError: (Object error) {
        AppLogger.warn(
          'provider.map_compass',
          'Acelerômetro indisponível para compensar a bússola.',
          error: error,
        );
      },
    );
    _providerCompassSubscription = magnetometerEventStream().listen(
      (event) {
        if (!mounted || _activeTrip != null || _guidedNavigationNativeOpen) {
          return;
        }
        final gravity = _lastProviderGravity;
        final heading = tiltCompensatedCompassHeading(
          magneticX: event.x,
          magneticY: event.y,
          magneticZ: event.z,
          gravityX: gravity?.x,
          gravityY: gravity?.y,
          gravityZ: gravity?.z,
        );
        if (heading == null) return;
        final nextHeading = _providerCompassPrimed
            ? smoothCompassHeading(_deviceCompassHeading ?? heading, heading)
            : heading;
        if (_providerCompassPrimed &&
            shortestAngleDeltaDegrees(
                  _deviceCompassHeading ?? nextHeading,
                  nextHeading,
                ).abs() <
                0.7) {
          return;
        }
        _providerCompassPrimed = true;
        setState(() => _deviceCompassHeading = nextHeading);
      },
      onError: (Object error) {
        AppLogger.warn(
          'provider.map_compass',
          'Magnetômetro indisponível; o mapa permanecerá com norte para cima.',
          error: error,
        );
      },
    );
  }

  void _stopProviderCompassTracking() {
    unawaited(_providerCompassSubscription?.cancel() ?? Future<void>.value());
    _providerCompassSubscription = null;
    unawaited(_providerGravitySubscription?.cancel() ?? Future<void>.value());
    _providerGravitySubscription = null;
    _lastProviderGravity = null;
    _providerCompassPrimed = false;
  }

  Future<void> _resumeAfterExternalNavigation() async {
    final locationUpdated = await _updateLocation(forceRefresh: true);
    await _refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          locationUpdated
              ? 'Viagem atualizada. Confirme a chegada quando estiver no ponto.'
              : 'Você voltou da navegação. Confira o GPS antes de continuar.',
        ),
      ),
    );
  }

  List<Map<String, dynamic>> _list(dynamic value) =>
      (value as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();

  Future<dynamic> _loadActiveRequests() async {
    try {
      return await _api.request('GET', '/providers/active-requests');
    } catch (_) {
      // Mantém a viagem ativa e a última localização conhecida durante uma
      // falha temporária; uma lista vazia faria o motorista perder o mapa.
      return _offers;
    }
  }

  Map<String, dynamic> _normalizeProviderProfile(dynamic value) {
    final profile = Map<String, dynamic>.from(value as Map);
    final available = profile['available'];
    if (available is num) profile['available'] = available != 0;
    if (available is String) {
      profile['available'] =
          available.toLowerCase() == 'true' || available == '1';
    }
    return profile;
  }

  Future<void> _loadPointMenuStatus() async {
    if (_pointMenuRequestInFlight) return;
    _pointMenuRequestInFlight = true;
    if (mounted) {
      setState(() {
        _pointMenuLoading = true;
        _pointMenuError = null;
        _pointMenuMessage = 'Verificando maquininha...';
      });
    }
    try {
      final status =
          await _api.request(
                'GET',
                '/payments/mercadopago-point/provider/status',
              )
              as Map;
      final configured = status['configured'] == true;
      final connected = status['connected'] == true;
      if (!configured) {
        if (mounted) {
          setState(() {
            _pointMenuConnected = connected;
            _pointMenuReady = false;
            _pointMenuMessage = 'Integração Point indisponível';
          });
        }
        return;
      }
      if (!connected) {
        if (mounted) {
          setState(() {
            _pointMenuConnected = false;
            _pointMenuReady = false;
            _pointMenuMessage = 'Conecte sua conta Mercado Pago';
          });
        }
        return;
      }

      final response =
          await _api.request(
                'GET',
                '/payment-accounts/me/terminals?context=driver',
              )
              as Map;
      final rawDevices = response['devices'];
      if (rawDevices is! List) {
        throw StateError('Resposta inválida ao verificar a maquininha.');
      }
      final devices = rawDevices
          .whereType<Map>()
          .map((device) => Map<String, dynamic>.from(device))
          .toList();
      final selectedDeviceId =
          response['selectedDeviceId'] ?? status['pointDeviceId'];
      if (selectedDeviceId is! String || selectedDeviceId.isEmpty) {
        if (mounted) {
          setState(() {
            _pointMenuConnected = true;
            _pointMenuReady = false;
            _pointMenuMessage = 'Selecione uma maquininha Point';
          });
        }
        return;
      }
      final selectedDevice = devices
          .where((device) => device['id'] == selectedDeviceId)
          .firstOrNull;
      if (selectedDevice == null) {
        if (mounted) {
          setState(() {
            _pointMenuConnected = true;
            _pointMenuReady = false;
            _pointMenuMessage = 'Atualize a lista da maquininha';
          });
        }
        return;
      }
      final ready =
          status['pointReady'] == true &&
          selectedDevice['operatingMode'] == 'PDV';
      if (mounted) {
        setState(() {
          _pointMenuConnected = true;
          _pointMenuReady = ready;
          _pointMenuMessage = ready
              ? 'Pronta para receber pagamentos'
              : 'Ative o PDV e reinicie a maquininha';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _pointMenuConnected = false;
          _pointMenuReady = false;
          _pointMenuError = _message(error);
          _pointMenuMessage = 'Não foi possível verificar a maquininha';
        });
      }
    } finally {
      _pointMenuRequestInFlight = false;
      if (mounted) setState(() => _pointMenuLoading = false);
    }
  }

  Future<void> _openPointSetup() async {
    await context.push('/provider/point');
    await _refresh();
    await _loadPointMenuStatus();
    await _loadSettingsReadiness();
  }

  Future<void> _openPointCharge() async {
    await context.push('/provider/point-charge');
    await _loadPointMenuStatus();
    if (widget.tab == 1) await _loadPointCharges();
  }

  Future<void> _openProviderProfile() async {
    await context.push('/provider/vehicle-replacement');
    await _refresh();
    await _loadSettingsReadiness();
  }

  Future<void> _openProviderVerification() async {
    await context.push('/provider/verification');
    await Future.wait([_loadSettingsReadiness(), _loadVerificationStatus()]);
  }

  Future<void> _loadVerificationStatus() async {
    if (_verificationStatusRequestInFlight) return;
    _verificationStatusRequestInFlight = true;
    if (mounted) {
      setState(() {
        _verificationStatusLoading = true;
        _verificationStatusError = null;
      });
    }
    try {
      final response = await _api.request('GET', '/verification/me');
      if (response is! Map) {
        throw StateError('Resposta inválida ao verificar os documentos.');
      }
      final status = VerificationStatusInfo.fromJson(
        Map<String, dynamic>.from(response),
      );
      if (mounted) {
        setState(() {
          _verificationStatus = status;
          _verificationStatusError = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _verificationStatus = null;
          _verificationStatusError = _message(error);
        });
      }
    } finally {
      _verificationStatusRequestInFlight = false;
      if (mounted) setState(() => _verificationStatusLoading = false);
    }
  }

  Future<void> _loadSettingsReadiness() async {
    if (_settingsReadinessRequestInFlight) return;
    _settingsReadinessRequestInFlight = true;
    if (mounted) {
      setState(() {
        _settingsReadinessLoading = true;
        _settingsReadinessError = null;
      });
    }
    try {
      final response = await _api.request('GET', '/providers/readiness');
      if (response is! Map || response['checks'] is! List) {
        throw StateError('Resposta inválida ao verificar o perfil.');
      }
      final checks = <String, bool>{};
      for (final rawCheck in response['checks'] as List) {
        if (rawCheck is! Map ||
            rawCheck['key'] is! String ||
            rawCheck['ready'] is! bool) {
          throw StateError('Resposta inválida ao verificar o perfil.');
        }
        checks[rawCheck['key'] as String] = rawCheck['ready'] as bool;
      }
      if (mounted) {
        setState(() {
          _settingsReadinessChecks = checks;
          _settingsReadinessError = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _settingsReadinessChecks = const {};
          _settingsReadinessError = _message(error);
        });
      }
    } finally {
      _settingsReadinessRequestInFlight = false;
      if (mounted) setState(() => _settingsReadinessLoading = false);
    }
  }

  Future<void> _refreshSettings() async {
    await Future.wait([
      _refresh(),
      _loadPointMenuStatus(),
      _loadSettingsReadiness(),
    ]);
  }

  Future<void> _refresh() async {
    if (!mounted) return;
    if (_refreshing) {
      _refreshQueued = true;
      return;
    }
    _refreshing = true;
    try {
      final values = await Future.wait([
        _api.request('GET', '/providers/me'),
        _loadActiveRequests(),
        if (widget.tab == 0 || widget.tab == 1)
          _api.request(
            'GET',
            '/providers/earnings${widget.tab == 0 ? '?dayStart=${Uri.encodeQueryComponent(_localDayStartUtc)}' : ''}',
          ),
        if (widget.tab == 2) _api.request('GET', '/providers/history'),
      ]);
      if (!mounted) return;
      final refreshedOffers = _list(values[1]);
      setState(() {
        final serverProfile = _normalizeProviderProfile(values[0]);
        // Um refresh iniciado antes do toggle pode terminar depois dele e
        // devolver o valor antigo de `available`. Preserve a confirmação
        // local enquanto a alteração ainda está em andamento.
        if (_busy && _profile != null && _profile!.containsKey('available')) {
          serverProfile['available'] = _profile!['available'];
        }
        _profile = serverProfile;
        _offers = refreshedOffers;
        final pendingOfferIds = refreshedOffers
            .where((offer) => offer['status'] == 'PENDING')
            .map((offer) => offer['offerId']?.toString())
            .whereType<String>()
            .toSet();
        _voiceAnnouncementStartedIds.removeWhere(
          (offerId) => !pendingOfferIds.contains(offerId),
        );
        final targetOfferId = _voiceTargetOfferId;
        if (targetOfferId != null &&
            refreshedOffers.any(
              (offer) =>
                  offer['status'] == 'PENDING' &&
                  offer['service'] is Map &&
                  offer['offerId']?.toString() == targetOfferId,
            )) {
          _voiceModalOfferId = targetOfferId;
          _voiceTargetOfferId = null;
        } else if (targetOfferId != null) {
          // Mantém o ID solicitado até o refresh encontrar a oferta ou ela
          // expirar; nunca abre a primeira oferta PENDING diferente.
        }
        final activeTripId = _activeTrip?['id'] as String?;
        if (_providerMapTripId != activeTripId) {
          _providerMapTripId = activeTripId;
          _providerMapManuallyMoved = false;
          _lastCameraCenter = null;
          _gpsAnimationTo = _position;
          _gpsHeadingAnchorPosition = null;
          _gpsMotionHeading = null;
          _lastTripRouteTrimPosition = _position;
          _completedRideRouteSegments = [];
          _providerRouteProgressStage = null;
        }
        final loc = _profile?['locations'];
        if (_position == null && loc is Map) {
          _position = LatLng(
            (loc['lat'] as num).toDouble(),
            (loc['lng'] as num).toDouble(),
          );
        }
        if (widget.tab == 0 || widget.tab == 1) {
          _earnings = Map<String, dynamic>.from(values[2] as Map);
        }
        if (widget.tab == 2) _history = _list(values[2]);
        _error = null;
      });
      await _syncGuidedNavigationWithTrip();
      await _refreshPendingPointPayment();
      unawaited(_refreshPassengerLocation());
      _syncRideSocket();
      _syncProviderLocationStream();
      _syncOfferSound();
      await _updateRoute();
      await _updatePassengerTripRoute();
      await _updateOfferRoutes();
      _showPendingProviderRating();
    } catch (e) {
      if (mounted) setState(() => _error = _message(e));
    } finally {
      _refreshing = false;
      if (mounted) setState(() => _loading = false);
      if (mounted && _refreshQueued) {
        _refreshQueued = false;
        unawaited(_refresh());
      }
    }
  }

  Future<void> _refreshPendingPointPayment() async {
    Map<String, dynamic>? ride;
    final activeRide = _activeTrip;
    if (activeRide != null &&
        activeRide['paymentMethod'] == 'MERCADOPAGO_POINT' &&
        activeRide['paymentStatus'] != 'PAID' &&
        activeRide['paymentStatus'] != 'FAILED' &&
        activeRide['paymentStatus'] != 'REFUNDED') {
      ride = activeRide;
    } else {
      for (final offer in _offers.reversed) {
        final rawService = offer['service'];
        if (offer['status'] != 'ACCEPTED' || rawService is! Map) continue;
        final service = Map<String, dynamic>.from(rawService);
        if (service['status'] == 'COMPLETED' &&
            service['paymentMethod'] == 'MERCADOPAGO_POINT' &&
            service['paymentStatus'] != 'PAID' &&
            service['paymentStatus'] != 'FAILED' &&
            service['paymentStatus'] != 'REFUNDED') {
          ride = service;
          break;
        }
      }
    }

    final trackedRide = ride;
    final serviceId = trackedRide?['id'] as String?;
    if (trackedRide == null || serviceId == null) return;

    final result = await _api.request(
      'GET',
      '/payments/mercadopago-point/rides/${Uri.encodeComponent(serviceId)}/point-order',
    );
    if (result is! Map) {
      throw const FormatException(
        'Resposta inválida ao consultar pagamento Point.',
      );
    }
    if (!mounted) return;
    final paymentStatus = result['paymentStatus'];
    if (paymentStatus is! String) {
      throw const FormatException('Status de pagamento Point inválido.');
    }
    final orderId = result['orderId'];
    if (orderId != null && orderId is! String) {
      throw const FormatException('Identificador de ordem Point inválido.');
    }
    if (shouldAutomaticallyStartRidePointOrder(
      status: trackedRide['status'] as String? ?? '',
      paymentMethod: trackedRide['paymentMethod'] as String? ?? '',
      paymentStatus: paymentStatus,
      hasOrder: orderId is String && orderId.isNotEmpty,
      pointCashFallbackStatus:
          trackedRide['pointCashFallbackStatus'] as String?,
    )) {
      await _startPointOrder(trackedRide, showSuccessFeedback: false);
      return;
    }
    final hasNewOrderId =
        orderId is String && orderId != trackedRide['paymentExternalId'];
    if (paymentStatus == trackedRide['paymentStatus'] && !hasNewOrderId) {
      return;
    }
    setState(() {
      for (final offer in _offers) {
        final rawService = offer['service'];
        if (rawService is! Map || rawService['id'] != serviceId) continue;
        final updatedService = Map<String, dynamic>.from(rawService)
          ..['paymentStatus'] = paymentStatus;
        if (orderId is String) updatedService['paymentExternalId'] = orderId;
        offer['service'] = updatedService;
      }
    });
  }

  Future<void> _updateOfferRoutes() async {
    final offer = _pendingOffer;
    final offerId = offer?['offerId'] as String?;
    if (offer == null || offerId == null) {
      _offerRoutesLoaded = null;
      _offerRouteToPassenger = [];
      _offerRouteTrip = [];
      return;
    }
    if (_offerRoutesLoaded == offerId) return;
    final trip = Map<String, dynamic>.from(offer['service'] as Map);
    final originLat = (trip['originLat'] as num).toDouble();
    final originLng = (trip['originLng'] as num).toDouble();
    final destLat = trip['destLat'] is num
        ? (trip['destLat'] as num).toDouble()
        : null;
    final destLng = trip['destLng'] is num
        ? (trip['destLng'] as num).toDouble()
        : null;

    var toPassenger = <LatLng>[];
    var tripRoute = <LatLng>[];
    if (_position != null && _maps.isConfigured) {
      final route = await _maps.getRoute(
        originLat: _position!.latitude,
        originLng: _position!.longitude,
        destLat: originLat,
        destLng: originLng,
      );
      toPassenger = route.map((p) => LatLng(p.lat, p.lng)).toList();
    }
    if (destLat != null && destLng != null && _maps.isConfigured) {
      final route = await _maps.getRoute(
        originLat: originLat,
        originLng: originLng,
        destLat: destLat,
        destLng: destLng,
      );
      tripRoute = route.map((p) => LatLng(p.lat, p.lng)).toList();
    }
    if (!mounted || _pendingOffer?['offerId'] != offerId) return;
    setState(() {
      _offerRoutesLoaded = offerId;
      _offerRouteToPassenger = toPassenger;
      _offerRouteTrip = tripRoute;
    });

    final points = <LatLng?>[
      _position,
      LatLng(originLat, originLng),
      if (destLat != null && destLng != null) LatLng(destLat, destLng),
      ...toPassenger,
      ...tripRoute,
    ].whereType<LatLng>().toList();
    fitMapToPoints(
      _offerMapController,
      points,
      padding: const EdgeInsets.fromLTRB(42, 72, 42, 42),
      maxZoom: 15,
    );
  }

  Future<void> _updatePassengerTripRoute() async {
    if (!mounted) return;
    final trip = _activeTrip;
    if (trip == null) {
      if (_passengerTripRoute.isEmpty && _passengerTripRouteKey == null) {
        return;
      }
      setState(() {
        _passengerTripRoute = [];
        _passengerTripRouteKey = null;
      });
      return;
    }

    final originLat = trip['originLat'] as num?;
    final originLng = trip['originLng'] as num?;
    final destLat = trip['destLat'] as num?;
    final destLng = trip['destLng'] as num?;
    if (originLat == null ||
        originLng == null ||
        destLat == null ||
        destLng == null) {
      if (_passengerTripRoute.isNotEmpty || _passengerTripRouteKey != null) {
        setState(() {
          _passengerTripRoute = [];
          _passengerTripRouteKey = null;
        });
      }
      return;
    }
    final key = '${trip['id']}:$originLat:$originLng:$destLat:$destLng';
    if (_passengerTripRouteKey == key) return;

    final route = await _maps.getRoute(
      originLat: originLat.toDouble(),
      originLng: originLng.toDouble(),
      destLat: destLat.toDouble(),
      destLng: destLng.toDouble(),
    );
    if (!mounted || _activeTrip?['id'] != trip['id']) return;
    setState(() {
      _passengerTripRoute = route
          .map((point) => LatLng(point.lat, point.lng))
          .toList();
      _passengerTripRouteKey = key;
    });
  }

  void _syncRideSocket() {
    if (widget.api != null) return;
    Map<String, dynamic>? activeRide;
    for (final offer in _offers) {
      if (offer['status'] != 'ACCEPTED' || offer['service'] is! Map) continue;
      final service = Map<String, dynamic>.from(offer['service'] as Map);
      if (const [
        'ACCEPTED',
        'MISSED_PICKUP',
        'ARRIVED',
        'IN_PROGRESS',
      ].contains(service['status'])) {
        activeRide = service;
        break;
      }
    }
    final serviceId = activeRide?['id'] as String?;
    if (activeRide?['status'] != 'ARRIVED') {
      _lastPersistedArrivedLocation = null;
    } else {
      _setLocationPollingInterval(5);
    }
    if (serviceId == _rideWsServiceId) return;

    _rideWs?.dispose();
    _rideWs = null;
    _rideWsServiceId = serviceId;
    _driverGpsDiagnostics = RideGpsDiagnostics();
    _lastPersistedArrivedLocation = null;
    if (serviceId == null) return;

    final auth = context.read<AuthProvider>();
    final socket = WsService(
      tokenProvider: () => auth.token,
      serviceId: serviceId,
    );
    _rideWs = socket;
    registerProviderRideEventListeners(
      listen: socket.listen,
      serviceId: serviceId,
      refresh: () => unawaited(_refresh()),
      onCancellation: () =>
          unawaited(_loadPassengerCancellationNotice(serviceId)),
    );
    socket.listen('session:invalid', (_) => _forceLogout());
    socket.listen('location:snapshot', (data) {
      if (_rideWsServiceId != serviceId ||
          _activeTrip?['id'] != serviceId ||
          _activeTrip?['status'] != 'ARRIVED') {
        return;
      }
      final locations = data['locations'];
      if (locations is! List) return;
      for (final item in locations.whereType<Map>()) {
        final location = Map<String, dynamic>.from(item);
        final lat = location['lat'];
        final lng = location['lng'];
        if (location['role'] != 'PROVIDER' ||
            (location['trackingId'] ?? location['serviceId']) != serviceId ||
            lat is! num ||
            lng is! num ||
            !lat.isFinite ||
            !lng.isFinite) {
          continue;
        }
        _lastPersistedArrivedLocation = LatLng(lat.toDouble(), lng.toDouble());
        break;
      }
    });
    socket.listen('location:ack', (data) {
      if (_rideWsServiceId != serviceId) return;
      final recommendedInterval = data['recommendedIntervalSeconds'];
      if (recommendedInterval is num) {
        _setLocationPollingInterval(
          _activeTrip?['status'] == 'ARRIVED' ? 5 : recommendedInterval.toInt(),
        );
      }
    });
    socket.connect();
  }

  Future<void> _loadPassengerCancellationNotice(String serviceId) async {
    if (!_cancellationNoticeRequestsInFlight.add(serviceId)) return;
    var isPassengerCancellationConfirmed = false;
    if (mounted) {
      setState(
        () => _rideCancellationNotice = _DriverCancellationNotice.loading(
          serviceId,
        ),
      );
    }

    try {
      final response = await _api.request(
        'GET',
        '/services/${Uri.encodeComponent(serviceId)}',
      );
      if (response is! Map) {
        throw const FormatException('Invalid ride cancellation response.');
      }
      final service = Map<String, dynamic>.from(response);
      if (service['id'] != serviceId) {
        throw const FormatException('Unexpected ride cancellation response.');
      }
      if (!isPassengerCancelledRide(service)) {
        if (mounted && _rideCancellationNotice?.serviceId == serviceId) {
          setState(() => _rideCancellationNotice = null);
        }
        return;
      }
      isPassengerCancellationConfirmed = true;
      final fee = cancellationFeeFromService(service);
      if (mounted && _rideCancellationNotice?.serviceId == serviceId) {
        setState(
          () => _rideCancellationNotice = _DriverCancellationNotice.loaded(
            serviceId,
            fee,
          ),
        );
      }
    } catch (error, stack) {
      AppLogger.error(
        'ProviderHome',
        'Falha ao carregar os detalhes do cancelamento da corrida.',
        error: error,
        stack: stack,
      );
      if (mounted && _rideCancellationNotice?.serviceId == serviceId) {
        setState(
          () => _rideCancellationNotice = _DriverCancellationNotice.failed(
            serviceId,
            isPassengerCancellationConfirmed: isPassengerCancellationConfirmed,
          ),
        );
      }
    } finally {
      _cancellationNoticeRequestsInFlight.remove(serviceId);
    }
  }

  bool _sendActiveRideLocation(String serviceId, Map<String, dynamic> sample) {
    final socket = _rideWs;
    final sent =
        socket != null &&
        _rideWsServiceId == serviceId &&
        socket.sendLocation(sample);
    if (sent) _recordDriverGpsSample(sample);
    return sent;
  }

  void _recordDriverGpsSample(Map<String, dynamic> sample) {
    if (!kDebugMode) return;
    _driverGpsDiagnostics.record(
      sample,
      receivedAt: DateTime.now().toUtc(),
      payloadBytes: utf8.encode(jsonEncode(sample)).length,
    );
    if (mounted) setState(() {});
  }

  double? _readProviderMapRotationDegrees() {
    try {
      return _mapController.camera.rotation;
    } on Exception {
      return null;
    }
  }

  void _showPendingProviderRating() {
    if (!mounted) return;
    Map<String, dynamic>? latestCompleted;
    for (final offer in _acceptedOffers) {
      final service = Map<String, dynamic>.from(offer['service'] as Map);
      // Avaliação do passageiro só é liberada com pagamento confirmado.
      if (service['status'] == 'COMPLETED' &&
          service['paymentStatus'] == 'PAID') {
        latestCompleted = service;
        break;
      }
    }
    if (latestCompleted == null ||
        latestCompleted['hasProviderReview'] == true) {
      return;
    }
    final serviceId = latestCompleted['id'] as String;
    if (_providerRatingShown.contains(serviceId) ||
        _providerRatingSubmitted.contains(serviceId)) {
      return;
    }
    _providerRatingShown.add(serviceId);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await showAppFullscreenModal<void>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) => AlertDialog(
          scrollable: true,
          content: SizedBox(
            width: double.maxFinite,
            child: RideRatingForm(
              serviceId: serviceId,
              forPassenger: true,
              onRatingSubmitted: () {
                _providerRatingSubmitted.add(serviceId);
                Navigator.pop(dialogContext);
                if (mounted) _refresh();
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Fechar'),
            ),
          ],
        ),
      );
      if (mounted) _refresh();
    });
  }

  String _message(Object e) => e.toString().replaceFirst('Exception: ', '');

  /// Chamado quando o servidor fecha o WS com 1008 (sessão inválida):
  /// faz logout local e redireciona para o login.
  Future<void> _forceLogout() async {
    if (!mounted) return;
    await context.read<AuthProvider>().logout();
    if (!mounted) return;
    if (context.mounted) context.go('/login');
  }

  String _money(dynamic value) =>
      'R\$ ${(num.tryParse('$value') ?? 0).toStringAsFixed(2).replaceAll('.', ',')}';
  String _status(dynamic value) =>
      const {
        'PENDING': 'Aguardando motorista',
        'OFFERED': 'Procurando motorista',
        'ACCEPTED': 'A caminho do passageiro',
        'MISSED_PICKUP': 'Passou do ponto — retornando ao passageiro',
        'ARRIVED': 'Aguardando embarque',
        'IN_PROGRESS': 'Viagem em andamento',
        'COMPLETED': 'Viagem concluída',
        'CANCELLED': 'Viagem cancelada',
      }[value] ??
      '$value';

  Marker _ownVehicleMarker(LatLng point, {bool keepUpright = false}) {
    final vehicleType =
        (_profile?['vehicleType'] as String?)?.toLowerCase() ?? '';
    return homeMapVehiclePin(
      point: point,
      vehicleType: vehicleType,
      headingDegrees: keepUpright
          ? 0.0
          : (_gpsAnimationHeading ??
                _gpsMotionHeading ??
                (_simulatingGps ? _simBearing : null)),
      keepUpright: keepUpright,
    );
  }

  Future<void> _action(
    Future<void> Function() run, {
    bool refreshInBackground = false,
    String? busyHint,
  }) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _busyHint = busyHint ?? 'Aguarde a operação atual concluir';
    });
    try {
      await run();
      if (refreshInBackground) {
        unawaited(_refresh());
      } else {
        await _refresh();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_message(e))));
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyHint = 'Aguarde a operação atual concluir';
        });
      }
    }
  }

  Future<void> _respondToOffer(String offerId, {required bool accept}) async {
    if (offerId.isEmpty || _busy || _offerResponseInProgress) return;
    final currentOffer = _pendingOffer;
    final trip = currentOffer == null
        ? null
        : Map<String, dynamic>.from(
            currentOffer['service'] as Map? ?? const {},
          );
    final pickupAddress = trip == null
        ? ''
        : _tripAddress(trip['originAddress']);
    _offerResponseInProgress = true;
    _activeVoiceOfferId = null;
    if (_voiceModalOfferId == offerId) _voiceModalOfferId = null;
    _offerVoiceStatus = null;
    _offerVoiceStatusOfferId = null;
    await _offerVoiceAssistant.stop();
    await TtsService.instance.stop();
    _offerSoundOfferId = null;
    await _stopOfferSound();
    try {
      await _action(() async {
        final responsePath = accept ? 'accept-provider' : 'decline';
        await _api.request(
          'POST',
          '/services/offers/${Uri.encodeComponent(offerId)}/$responsePath',
        );
      });
      if (accept && pickupAddress.isNotEmpty && mounted) {
        await TtsService.instance.speakAndWait(
          'Corrida aceita. Dirija até o endereço de embarque: $pickupAddress.',
        );
      }
    } finally {
      _offerResponseInProgress = false;
      if (mounted) _syncOfferSound();
    }
  }

  Widget _criticalSwipe({
    required Key key,
    required String label,
    required VoidCallback onConfirmed,
  }) {
    final locked = _interactionGuard.isLocked;
    return SwipeToConfirmButton(
      key: key,
      label: label,
      enabled: !_busy && !locked,
      disabledHint: locked ? _interactionGuard.lockHint : _busyHint,
      idleTrackColor: AppAppearance.providerSwipeIdleColor,
      idleThumbColor: AppAppearance.paletteBlack,
      selectedTrackColor: AppAppearance.providerSwipeSelectedColor,
      labelColor: AppAppearance.providerSwipeTextColor,
      onConfirmed: onConfirmed,
    );
  }

  Future<void> _advanceActiveTrip(
    Map<String, dynamic> trip, {
    String? pin,
  }) async {
    final status = trip['status'] as String? ?? '';
    final serviceId = trip['id'] as String?;
    if (serviceId == null || serviceId.isEmpty) return;
    final nextStatus = switch (status) {
      'ACCEPTED' || 'MISSED_PICKUP' => 'ARRIVED',
      'ARRIVED' => 'IN_PROGRESS',
      'IN_PROGRESS' => 'COMPLETED',
      _ => null,
    };
    if (nextStatus == null) return;
    if (nextStatus == 'COMPLETED' && _hasPendingRideCancellation(trip)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Resolva a proposta de cancelamento e a devolução antes de concluir a corrida.',
          ),
        ),
      );
      return;
    }

    final confirmCash = shouldConfirmCashBeforeCompletingRide(
      status: status,
      paymentMethod: trip['paymentMethod'] as String? ?? 'CASH',
      paymentStatus: trip['paymentStatus'] as String? ?? 'PENDING',
    );
    final cashFare = confirmCash ? _tripFare(trip) : null;
    if (confirmCash) {
      if (cashFare == null || !cashFare.isFinite || cashFare <= 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'O valor final da corrida ainda não está disponível.',
            ),
          ),
        );
        return;
      }
      if (!await _confirmCashPaymentReceived(cashFare) || !mounted) return;
    }

    if (!mounted || (status == 'ARRIVED' && pin == null)) return;
    await _action(
      () async {
        try {
          dynamic response;
          if (nextStatus == 'ARRIVED') {
            final useSimulatedPosition = shouldUseSimulatedGpsForArrival(
              isDebugMode: kDebugMode,
              serviceId: serviceId,
              heldServiceId: _simulatedGpsHoldServiceId,
            );
            if (mounted) {
              setState(() {
                _arrivalError = null;
                _arrivalErrorServiceId = serviceId;
                _busyHint = useSimulatedPosition
                    ? 'Confirmando GPS simulado...'
                    : 'Atualizando GPS...';
              });
            }
            if (useSimulatedPosition) {
              await _confirmSimulatedGpsForArrival(serviceId);
            } else {
              if (!await _performLocationUpdate(
                trip,
                serviceId,
                forceRefresh: true,
                requireServerPersisted: true,
              )) {
                throw Exception(
                  _locationError ??
                      'Não foi possível atualizar o GPS. Tente novamente.',
                );
              }
            }
            if (mounted) {
              setState(() => _busyHint = 'Confirmando chegada...');
            }
            response = await _api.confirmRideArrival(serviceId);
          } else {
            if (cashFare != null) {
              await _recordRidePayment(trip, 'CASH', cashTendered: cashFare);
            }
            final payload = <String, dynamic>{'status': nextStatus};
            if (pin != null) {
              payload['pin'] = pin;
            }
            response = await _api.request(
              'POST',
              '/services/$serviceId/status',
              payload,
            );
          }
          if (response is! Map ||
              response['status'] != nextStatus ||
              (cashFare != null && response['paymentStatus'] != 'PAID')) {
            throw Exception(
              cashFare != null
                  ? 'O servidor não confirmou a conclusão da corrida como paga.'
                  : 'O servidor não confirmou a atualização da viagem.',
            );
          }
          if (mounted) {
            setState(() {
              _arrivalError = null;
              _arrivalErrorServiceId = null;
              _offers = mergeProviderTripUpdateIntoOffers(
                _offers,
                Map<String, dynamic>.from(response),
              );
            });
          }
        } catch (error) {
          if (nextStatus == 'ARRIVED' && mounted) {
            setState(() {
              _arrivalError = _message(error);
              _arrivalErrorServiceId = serviceId;
            });
            if (error is ProviderApiOutcomeUnknownException) {
              unawaited(_refresh());
            }
          }
          rethrow;
        }
      },
      refreshInBackground: true,
      busyHint: switch (nextStatus) {
        'ARRIVED' => 'Atualizando GPS...',
        'IN_PROGRESS' => 'Iniciando viagem...',
        'COMPLETED' => 'Concluindo viagem...',
        _ => 'Atualizando viagem...',
      },
    );
  }

  Future<void> _confirmSimulatedGpsForArrival(String serviceId) async {
    final position = _simulatedGpsHoldPosition;
    if (position == null) {
      throw StateError('A posição GPS simulada não está disponível.');
    }
    final socket = _rideWs;
    if (socket == null || _rideWsServiceId != serviceId) {
      throw StateError('WebSocket da corrida indisponível para confirmar GPS.');
    }

    final sample = _liveLocationSession.createSample(
      lat: position.latitude,
      lng: position.longitude,
      capturedAt: DateTime.now().toUtc(),
      accuracyM: 5,
      speedMps: 0,
      headingDeg: _simBearing,
    );
    await socket.sendLocationAndWait(sample);
    _recordDriverGpsSample(sample);
    _lastPersistedArrivedLocation = position;
  }

  Future<void> _syncGuidedNavigationWithTrip() async {
    final trip = _activeTrip;
    final serviceId = trip?['id'] as String?;
    if (_guidedNavigationServiceId != null &&
        serviceId != _guidedNavigationServiceId) {
      await _clearGuidedNavigationSession();
      return;
    }

    if (trip == null ||
        _guidedNavigationServiceId == null ||
        trip['status'] != 'IN_PROGRESS' ||
        _guidedNavigationStartedStage ==
            DriverGuidedNavigationStage.destination ||
        _guidedNavigationStarting) {
      return;
    }

    await _launchGuidedNavigation(
      trip,
      DriverGuidedNavigationStage.destination,
    );
  }

  Future<void> _startGuidedNavigation(Map<String, dynamic> trip) async {
    if (_navigationResolving ||
        _guidedNavigationStarting ||
        _guidedNavigationNativeOpen) {
      return;
    }
    final stage = trip['status'] == 'IN_PROGRESS'
        ? DriverGuidedNavigationStage.destination
        : DriverGuidedNavigationStage.pickup;
    setState(() => _navigationResolving = true);
    try {
      final apps = await _navigationService.availableApps(
        includeInApp: ApiConfig.hasMapboxToken,
      );
      if (!mounted) return;
      if (apps.isEmpty) {
        throw StateError('Nenhum aplicativo de navegação está disponível.');
      }

      final preferredApp = await _navigationService.preference();
      if (!mounted) return;
      var selectedApp = preferredApp;
      if (selectedApp == null || !apps.contains(selectedApp)) {
        final choice = await showDriverNavigationAppPicker(
          context: context,
          apps: apps,
          preferredApp: preferredApp,
          unavailableApp: preferredApp != null && !apps.contains(preferredApp)
              ? preferredApp
              : null,
        );
        if (!mounted || choice == null) return;
        selectedApp = choice.app;
        if (selectedApp == null) return;
        if (choice.saveAsDefault) {
          try {
            await _navigationService.savePreference(selectedApp);
          } catch (error) {
            _showGuidedNavigationError(
              'A rota será aberta, mas não foi possível salvar o padrão: ${_message(error)}',
            );
          }
        }
      }

      if (selectedApp == NavigationApp.inApp) {
        await _launchGuidedNavigation(trip, stage);
        return;
      }

      final targetPrefix = stage == DriverGuidedNavigationStage.pickup
          ? 'origin'
          : 'dest';
      final latitude = trip['${targetPrefix}Lat'];
      final longitude = trip['${targetPrefix}Lng'];
      if (latitude is! num || longitude is! num) {
        _showGuidedNavigationError(
          'Não foi possível iniciar: as coordenadas do destino estão ausentes.',
        );
        return;
      }
      final address = _tripAddress(trip['${targetPrefix}Address']);
      _externalNavigationPending = true;
      final opened = await _navigationService.navigate(
        app: selectedApp,
        latitude: latitude.toDouble(),
        longitude: longitude.toDouble(),
        label: address.isEmpty
            ? stage == DriverGuidedNavigationStage.pickup
                  ? 'Passageiro'
                  : 'Destino da corrida'
            : address,
      );
      if (!opened) {
        _externalNavigationPending = false;
        _showGuidedNavigationError(
          'Não foi possível abrir ${selectedApp.label}. Verifique se o aplicativo está instalado.',
        );
      }
    } catch (error) {
      _externalNavigationPending = false;
      _showGuidedNavigationError(_message(error));
    } finally {
      if (mounted) setState(() => _navigationResolving = false);
    }
  }

  Future<void> _launchGuidedNavigation(
    Map<String, dynamic> trip,
    DriverGuidedNavigationStage stage,
  ) async {
    final serviceId = trip['id'] as String?;
    if (serviceId == null || serviceId.isEmpty || _guidedNavigationStarting) {
      return;
    }
    if (_guidedNavigationNativeOpen) return;

    final targetPrefix = stage == DriverGuidedNavigationStage.pickup
        ? 'origin'
        : 'dest';
    final targetLatitude = trip['${targetPrefix}Lat'];
    final targetLongitude = trip['${targetPrefix}Lng'];
    if (targetLatitude is! num || targetLongitude is! num) {
      _showGuidedNavigationError(
        'Não foi possível iniciar: as coordenadas do destino estão ausentes.',
      );
      return;
    }
    if (!ApiConfig.hasMapboxToken) {
      _showGuidedNavigationError(
        'A navegação não está configurada. Verifique o token público do Mapbox.',
      );
      return;
    }

    if (_position == null && !await _updateLocation()) {
      _showGuidedNavigationError(
        _locationError ?? 'Não foi possível obter sua localização atual.',
      );
      return;
    }
    final origin = _position;
    if (origin == null) {
      _showGuidedNavigationError(
        'Não foi possível obter sua localização atual.',
      );
      return;
    }

    _driverGuidedNavigationEvents ??= _driverGuidedNavigation.events.listen(
      _handleGuidedNavigationEvent,
      onError: (Object error, StackTrace stackTrace) {
        _handleGuidedNavigationEventError(error);
      },
    );
    if (!mounted) return;
    setState(() {
      _guidedNavigationStarting = true;
      if (_guidedNavigationServiceId != serviceId) {
        _guidedNavigationStartedStage = null;
        _guidedNavigationPickupArrived = false;
        _guidedNavigationDestinationArrived = false;
      }
      _guidedNavigationServiceId = serviceId;
      _guidedNavigationNativeOpen = true;
    });

    try {
      await _driverGuidedNavigation.start(
        tripId: serviceId,
        stage: stage,
        originLatitude: origin.latitude,
        originLongitude: origin.longitude,
        destinationLatitude: targetLatitude.toDouble(),
        destinationLongitude: targetLongitude.toDouble(),
        accessToken: ApiConfig.mapboxPublicToken,
      );
      if (!mounted) return;
      setState(() {
        _guidedNavigationStartedStage = stage;
      });
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() => _guidedNavigationNativeOpen = false);
      }
      _showGuidedNavigationError(
        error.message ?? 'O Mapbox não conseguiu iniciar a navegação.',
      );
    } on MissingPluginException {
      if (mounted) {
        setState(() => _guidedNavigationNativeOpen = false);
      }
      _showGuidedNavigationError(
        'A navegação guiada não está disponível nesta plataforma.',
      );
    } on ArgumentError catch (error) {
      if (mounted) {
        setState(() => _guidedNavigationNativeOpen = false);
      }
      _showGuidedNavigationError(_message(error));
    } finally {
      if (mounted) setState(() => _guidedNavigationStarting = false);
    }
  }

  void _handleGuidedNavigationEvent(Map<String, dynamic> event) {
    if (event['tripId'] is! String ||
        event['tripId'] != _guidedNavigationServiceId) {
      return;
    }
    final type = event['type'];
    final stage = event['stage'];
    if (type == 'arrived') {
      if (stage != DriverGuidedNavigationStage.pickup.name &&
          stage != DriverGuidedNavigationStage.destination.name) {
        _showGuidedNavigationError(
          'O Mapbox informou uma etapa de navegação inválida.',
        );
        return;
      }
      if (!mounted) return;
      setState(() {
        _guidedNavigationNativeOpen = false;
        if (stage == DriverGuidedNavigationStage.pickup.name) {
          _guidedNavigationPickupArrived = true;
        } else if (stage == DriverGuidedNavigationStage.destination.name) {
          _guidedNavigationDestinationArrived = true;
        }
      });
      return;
    }
    if (type == 'cancelled') {
      if (mounted) {
        setState(() => _guidedNavigationNativeOpen = false);
      }
      return;
    }
    if (type == 'error') {
      if (mounted) {
        setState(() => _guidedNavigationNativeOpen = false);
      }
      _showGuidedNavigationError(
        event['message'] as String? ??
            'O Mapbox não conseguiu calcular a rota.',
      );
      return;
    }
    if (mounted) {
      setState(() => _guidedNavigationNativeOpen = false);
    }
    _showGuidedNavigationError(
      'O Mapbox enviou um evento de navegação desconhecido.',
    );
  }

  void _handleGuidedNavigationEventError(Object error) {
    if (mounted) {
      setState(() => _guidedNavigationNativeOpen = false);
    }
    _showGuidedNavigationError(
      'Falha ao receber atualizações da navegação: ${_message(error)}',
    );
  }

  void _showGuidedNavigationError(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _clearGuidedNavigationSession() async {
    final shouldStop = _guidedNavigationNativeOpen || _guidedNavigationStarting;
    if (mounted) {
      setState(() {
        _guidedNavigationServiceId = null;
        _guidedNavigationStartedStage = null;
        _guidedNavigationNativeOpen = false;
        _guidedNavigationPickupArrived = false;
        _guidedNavigationDestinationArrived = false;
      });
    }
    if (!shouldStop) return;
    try {
      await _driverGuidedNavigation.stop();
    } on PlatformException catch (error) {
      _showGuidedNavigationError(
        error.message ?? 'Não foi possível encerrar a navegação.',
      );
    } on MissingPluginException {
      _showGuidedNavigationError(
        'Não foi possível encerrar a navegação nesta plataforma.',
      );
    }
  }

  bool _hasPendingRideCancellation(Map<String, dynamic> trip) {
    final proposal = trip['cancellationProposal'];
    if (proposal is! Map) return false;
    return const {
      'PENDING',
      'ACCEPTING',
      'REFUND_REQUESTING',
      'REFUND_PENDING',
      'CASH_RETURN_PENDING',
      'CASH_RETURNED',
      'PROVIDER_APPROVAL_PENDING',
      'FARE_CONFIRMATION_PENDING',
      'DRIVER_RECEIPT_PENDING',
      'GATEWAY_PAYMENT_PENDING',
    }.contains(proposal['status']);
  }

  Future<void> _startPointOrder(
    Map<String, dynamic> trip, {
    bool showSuccessFeedback = true,
  }) async {
    final serviceId = trip['id']?.toString();
    if (serviceId == null || serviceId.isEmpty) {
      throw const FormatException('Identificador da corrida inválido.');
    }
    if (_pointOrderStartingServiceId == serviceId) return;
    _pointOrderStartingServiceId = serviceId;
    try {
      final result = await _api.request(
        'POST',
        '/payments/mercadopago-point/rides/${Uri.encodeComponent(serviceId)}/point-order',
      );
      if (result is! Map || result['paymentStatus'] is! String) {
        throw const FormatException(
          'Resposta inválida ao enviar cobrança para a Point.',
        );
      }
      final paymentStatus = result['paymentStatus'] as String;
      final orderId = result['orderId'];
      if (orderId != null && orderId is! String) {
        throw const FormatException('Identificador de ordem Point inválido.');
      }
      if (mounted) {
        setState(() {
          for (final offer in _offers) {
            final rawService = offer['service'];
            if (rawService is! Map ||
                rawService['id']?.toString() != serviceId) {
              continue;
            }
            final updatedService = Map<String, dynamic>.from(rawService)
              ..['paymentStatus'] = paymentStatus;
            if (orderId is String) {
              updatedService['paymentExternalId'] = orderId;
            }
            offer['service'] = updatedService;
          }
        });
        if (showSuccessFeedback) {
          final message = paymentStatus == 'PAID'
              ? 'Pagamento Point confirmado.'
              : 'Cobrança enviada para a maquininha.';
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(message)));
        }
      }
    } finally {
      if (_pointOrderStartingServiceId == serviceId) {
        _pointOrderStartingServiceId = null;
      }
    }
  }

  Future<void> _changePointRidePaymentMethod(
    Map<String, dynamic> trip,
    RidePointPaymentChoice choice,
  ) async {
    final serviceId = trip['id'];
    if (serviceId is! String || serviceId.isEmpty) {
      throw const FormatException('Corrida inválida para trocar pagamento.');
    }

    final targetMethod = choice == RidePointPaymentChoice.cash
        ? 'CASH'
        : 'MERCADOPAGO_POINT';
    await _action(() async {
      await _api.request(
        'POST',
        '/payments/mercadopago-point/rides/${Uri.encodeComponent(serviceId)}/payment-method',
        {
          'method': targetMethod,
          if (choice == RidePointPaymentChoice.debit) 'pointTender': 'DEBIT',
        },
      );
      if (choice == RidePointPaymentChoice.debit) {
        await _startPointOrder(trip, showSuccessFeedback: false);
      }
      if (mounted) {
        final message = choice == RidePointPaymentChoice.cash
            ? 'Pagamento alterado para dinheiro. Combine o recebimento diretamente com o passageiro.'
            : 'Pagamento alterado para débito. Enviando a nova cobrança à Point.';
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(message)));
      }
    });
  }

  Future<double?> _requestCashTendered(Map<String, dynamic> trip) =>
      showAppFullscreenModal<double>(
        context: context,
        builder: (_) => CashTenderedDialog(fareText: _money(_tripFare(trip))),
      );

  Future<bool> _confirmCashPaymentReceived(double fare) async =>
      await showAppFullscreenModal<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Confirmar recebimento em dinheiro'),
          content: Text(
            'Você confirma que recebeu ${_money(fare)} do passageiro?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Voltar'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Sim, recebi'),
            ),
          ],
        ),
      ) ??
      false;

  double _tripFare(Map<String, dynamic> trip) {
    for (final key in ['finalAmount', 'baseFare', 'suggestedPrice']) {
      final value = trip[key];
      final amount = value is num
          ? value.toDouble()
          : double.tryParse('$value');
      if (amount != null && amount > 0) return amount;
    }
    return 0;
  }

  Future<Map<String, dynamic>> _recordRidePayment(
    Map<String, dynamic> trip,
    String method, {
    double? cashTendered,
  }) async {
    final payment = <String, dynamic>{'method': method};
    if (cashTendered != null) payment['cashTendered'] = cashTendered;
    final result = await _api.request(
      'POST',
      '/services/${trip['id']}/payment',
      payment,
    );
    if (result is! Map || result['paymentStatus'] != 'PAID') {
      throw const FormatException(
        'O servidor não confirmou o pagamento da corrida.',
      );
    }
    final received = result['cashTendered'];
    final change = result['changeDue'];
    if (const {'CASH', 'DIRECT'}.contains(method) &&
        received is num &&
        change is num) {
      _cashPaymentReceipts[trip['id'] as String] = {
        'cashTendered': received.toDouble(),
        'changeDue': change.toDouble(),
      };
    }
    return Map<String, dynamic>.from(result);
  }

  Future<void> _collectRidePayment(
    Map<String, dynamic> trip,
    String method,
  ) async {
    final manualPayment = const {'CASH', 'DIRECT'}.contains(method);
    final needsCashTendered = manualPayment && trip['paymentStatus'] != 'PAID';
    final cashTendered = needsCashTendered
        ? await _requestCashTendered(trip)
        : null;
    if (needsCashTendered && (cashTendered == null || !mounted)) return;
    await _action(() async {
      await _recordRidePayment(trip, method, cashTendered: cashTendered);
      final proposal = trip['cancellationProposal'];
      final proposalId = proposal is Map ? proposal['id'] as String? : null;
      if (proposal is Map &&
          proposal['status'] == 'DRIVER_RECEIPT_PENDING' &&
          proposalId != null) {
        await _api.request(
          'POST',
          '/services/${Uri.encodeComponent(trip['id'] as String)}/'
              'cancellation-proposals/${Uri.encodeComponent(proposalId)}/'
              'confirm-fare-receipt',
          {},
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Pagamento confirmado. A viagem foi encerrada.'),
            ),
          );
        }
      }
    });
  }

  Widget _activeTripTopPanel(Map<String, dynamic> trip) {
    final status = trip['status'] as String? ?? '';
    final serviceId = trip['id'] as String?;
    final passenger = trip['client'] is Map
        ? Map<String, dynamic>.from(trip['client'] as Map)
        : null;
    final passengerName = passenger?['name'] as String? ?? 'Passageiro';
    final pickupAddress = _tripAddress(trip['originAddress']);
    final cancellationProposal = trip['cancellationProposal'] is Map
        ? Map<String, dynamic>.from(trip['cancellationProposal'] as Map)
        : null;
    final isEarlyDropoffReceiptPending =
        status == 'COMPLETED' &&
        cancellationProposal?['requestType'] == 'EARLY_DROPOFF' &&
        cancellationProposal?['status'] == 'DRIVER_RECEIPT_PENDING';
    final hasPendingCancellation = _hasPendingRideCancellation(trip);
    final minimizedTripTitle = switch (status) {
      'ACCEPTED' => 'Ir até $passengerName',
      'MISSED_PICKUP' => 'Voltar até $passengerName',
      'ARRIVED' => 'Aguardando $passengerName',
      'IN_PROGRESS' => 'Viagem com $passengerName',
      _ => 'Passageiro: $passengerName',
    };
    final isMinimized =
        !hasPendingCancellation &&
        serviceId != null &&
        _minimizedActiveTripId == serviceId;
    final isInTrip = status == 'IN_PROGRESS';
    final toPickup = status == 'ACCEPTED' || status == 'MISSED_PICKUP';
    final targetLat = trip[isInTrip ? 'destLat' : 'originLat'] as num?;
    final targetLng = trip[isInTrip ? 'destLng' : 'originLng'] as num?;
    final remainingKm =
        _position != null && targetLat != null && targetLng != null
        ? _haversineDistance(
            _position!.latitude,
            _position!.longitude,
            targetLat.toDouble(),
            targetLng.toDouble(),
          )
        : null;
    final acceptedOffer = _offers.where((offer) {
      final service = offer['service'];
      return offer['status'] == 'ACCEPTED' &&
          service is Map &&
          service['id'] == trip['id'];
    }).firstOrNull;
    final fareValues = [
      trip['finalAmount'],
      trip['totalAmount'],
      trip['suggestedPrice'],
      acceptedOffer?['price'],
    ];
    var passengerFare = 0.0;
    for (final value in fareValues) {
      final amount = value is num
          ? value.toDouble()
          : double.tryParse('$value') ?? 0;
      if (amount > 0) {
        passengerFare = amount;
        break;
      }
    }
    final pickupReady =
        toPickup &&
        remainingKm != null &&
        remainingKm <= _pickupArrivalRadiusKm;
    final showArrivalSwipeInHeading = status == 'ACCEPTED' && pickupReady;
    final nextStatus = switch (status) {
      'ACCEPTED' || 'MISSED_PICKUP' => 'ARRIVED',
      'ARRIVED' => 'IN_PROGRESS',
      'IN_PROGRESS' => 'COMPLETED',
      _ => null,
    };
    final stageLabel = switch (status) {
      'ACCEPTED' => 'Cheguei na origem',
      'MISSED_PICKUP' => 'Voltei ao ponto',
      'ARRIVED' => 'Iniciar viagem',
      'IN_PROGRESS' => 'Finalizar viagem',
      _ => '',
    };
    final progressTitle = switch (status) {
      'ACCEPTED' => 'A caminho do passageiro',
      'MISSED_PICKUP' => 'Retornando ao embarque',
      'ARRIVED' => 'Aguardando embarque',
      'IN_PROGRESS' => 'Viagem em andamento',
      'COMPLETED' when isEarlyDropoffReceiptPending =>
        'Viagem concluída; confirme o recebimento',
      _ => _status(status),
    };

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(AppAppearance.spacing16),
      decoration: BoxDecoration(
        color: AppAppearance.surface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusSheet),
        border: Border.all(color: AppAppearance.inputBorder),
        boxShadow: const [AppAppearance.componentShadow13],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'SUA CORRIDA',
                  style: TextStyle(
                    fontSize: AppAppearance.fontSizeCaptionSmall,
                    fontWeight: AppAppearance.fontWeightExtraBold,
                    letterSpacing: AppAppearance.letterSpacing1_2,
                    color: BrandColors.primary,
                  ),
                ),
              ),
              IconButton(
                tooltip: hasPendingCancellation
                    ? 'Resolva o cancelamento antes de minimizar'
                    : isMinimized
                    ? 'Expandir corrida'
                    : 'Minimizar corrida',
                onPressed: serviceId == null || hasPendingCancellation
                    ? null
                    : () => setState(
                        () => _minimizedActiveTripId = isMinimized
                            ? null
                            : serviceId,
                      ),
                icon: Icon(
                  isMinimized
                      ? Icons.expand_more_rounded
                      : Icons.expand_less_rounded,
                  color: BrandColors.primary,
                ),
              ),
              if (!isMinimized &&
                  kDebugMode &&
                  status != 'ARRIVED' &&
                  nextStatus != null &&
                  targetLat != null &&
                  targetLng != null)
                PopupMenuButton<String>(
                  tooltip: 'Ações de teste',
                  onSelected: (action) {
                    if (action == 'simulate') {
                      _startGpsSimulation(
                        targetLat.toDouble(),
                        targetLng.toDouble(),
                        trip['id'] as String,
                        nextStatus,
                      );
                    }
                  },
                  itemBuilder: (context) => [
                    PopupMenuItem(
                      value: 'simulate',
                      child: Text(
                        toPickup
                            ? 'Simular até o passageiro'
                            : 'Simular até o destino',
                      ),
                    ),
                  ],
                ),
            ],
          ),
          if (isMinimized)
            _minimizedActiveTripSummary(
              title: minimizedTripTitle,
              pickupAddress: pickupAddress,
              serviceId: serviceId,
            )
          else ...[
            const SizedBox(height: AppAppearance.spacing10),
            if (status == 'ARRIVED' &&
                nextStatus != null &&
                (!toPickup || pickupReady))
              _startTripPinEntry(trip)
            else if (showArrivalSwipeInHeading)
              _criticalSwipe(
                key: ValueKey('active-step-${trip['id']}-$nextStatus'),
                label: 'Deslize para ${stageLabel.toLowerCase()}',
                onConfirmed: () => _advanceActiveTrip(trip),
              )
            else
              RideProgressCard(
                title: progressTitle,
                description: '',
                icon: Icons.route_rounded,
                accent: BrandColors.primary,
                titleOnly: true,
                cardKey: const ValueKey('driver-ride-progress-card'),
                titleKey: const ValueKey('driver-ride-progress-title'),
              ),
            if (_arrivalErrorServiceId == trip['id'] && _arrivalError != null)
              _arrivalRecoveryAction(trip),
            if (status == 'IN_PROGRESS' && nextStatus != null) ...[
              const SizedBox(height: AppAppearance.spacing12),
              if (hasPendingCancellation)
                Text(
                  switch (cancellationProposal?['status']) {
                    'PROVIDER_APPROVAL_PENDING' =>
                      'Responda ao pedido de Desembarque Antecipado abaixo.',
                    'FARE_CONFIRMATION_PENDING' =>
                      'Aguardando o passageiro confirmar a tarifa integral.',
                    'DRIVER_RECEIPT_PENDING' =>
                      'Confirme o recebimento do valor integral abaixo.',
                    'GATEWAY_PAYMENT_PENDING' =>
                      'Aguardando o gateway confirmar o pagamento integral.',
                    'CASH_RETURN_PENDING' || 'CASH_RETURNED' =>
                      'Aguarde a confirmação da devolução antes de finalizar.',
                    _ =>
                      'Aguarde a decisão do passageiro sobre o cancelamento.',
                  },
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: BrandColors.ink,
                    fontWeight: AppAppearance.fontWeightSemiBold,
                  ),
                )
              else
                _criticalSwipe(
                  key: ValueKey('active-step-${trip['id']}-$nextStatus'),
                  label: 'Deslize para ${stageLabel.toLowerCase()}',
                  onConfirmed: () => _advanceActiveTrip(trip),
                ),
            ],
            const SizedBox(height: AppAppearance.spacing12),
            if (serviceId != null && (toPickup || status == 'IN_PROGRESS')) ...[
              _guidedNavigationAction(trip),
              const SizedBox(height: AppAppearance.spacing12),
            ],
            _activeTripRouteCard(trip),
            const SizedBox(height: AppAppearance.spacing12),
            if (trip['client'] is Map)
              _passengerPanel(
                Map<String, dynamic>.from(trip['client'] as Map),
                serviceId: trip['id'] as String?,
              ),
            const SizedBox(height: AppAppearance.spacing12),
            _activeTripPaymentRow(trip, passengerFare),
            if (serviceId != null)
              RideSafetyActions(
                serviceId: serviceId,
                status: status,
                trustedContactsRoute: '/provider/trusted-contacts',
              ),
            if (trip['paymentStatus'] == 'PAID') ...[
              const SizedBox(height: AppAppearance.spacing8),
              RidePaymentConfirmationCard(
                key: ValueKey('active-ride-paid-${trip['id']}'),
                fare: _tripFare(trip),
                paymentMethod: trip['paymentMethod'] as String? ?? 'CASH',
                pointTender: trip['pointTender'] as String? ?? 'PIX',
              ),
            ],
            RidePointPaymentAction(
              status: status,
              paymentMethod: trip['paymentMethod'] as String? ?? 'CASH',
              paymentStatus: trip['paymentStatus'] as String? ?? 'PENDING',
              pointTender: trip['pointTender'] as String? ?? 'PIX',
              chargeSent:
                  trip['paymentExternalId'] is String &&
                  (trip['paymentExternalId'] as String).isNotEmpty,
              pointCashFallbackStatus:
                  trip['pointCashFallbackStatus'] as String?,
              busy: _busy,
              onActivate: () => _action(() => _startPointOrder(trip)),
              onChangePaymentMethod: (choice) =>
                  _changePointRidePaymentMethod(trip, choice),
            ),
            _rideCancellationProposalPanel(trip),
            if (status == 'ARRIVED') ...[
              const SizedBox(height: 6),
              StreamBuilder<DateTime>(
                stream: Stream<DateTime>.periodic(
                  const Duration(seconds: 1),
                  (_) => DateTime.now(),
                ),
                initialData: DateTime.now(),
                builder: (context, snapshot) {
                  final rawNoShowStatus = trip['noShowStatus'];
                  final noShowStatus = rawNoShowStatus is Map
                      ? Map<String, dynamic>.from(rawNoShowStatus)
                      : null;
                  final started = DateTime.tryParse(
                    '${trip['arrivedAt'] ?? trip['waitingStartedAt'] ?? ''}',
                  );
                  final requiredWaitSeconds =
                      (noShowStatus?['requiredWaitSeconds'] as num?)?.toInt() ??
                      300;
                  final progressTargetSeconds = math
                      .max(1, requiredWaitSeconds)
                      .toInt();
                  final elapsed = started == null
                      ? Duration.zero
                      : snapshot.data!.difference(started);
                  final seconds = math.max(0, elapsed.inSeconds).toInt();
                  final remainingSeconds = math
                      .max(0, requiredWaitSeconds - seconds)
                      .toInt();
                  final color = remainingSeconds > 0
                      ? BrandColors.primary
                      : AppAppearance.appRed;
                  final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
                  final rest = (seconds % 60).toString().padLeft(2, '0');
                  return Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(
                                AppAppearance.radiusTightest,
                              ),
                              child: LinearProgressIndicator(
                                minHeight: 8,
                                value: (seconds / progressTargetSeconds).clamp(
                                  0.0,
                                  1.0,
                                ),
                                backgroundColor:
                                    AppAppearance.paletteGrey.shade200,
                                valueColor: AlwaysStoppedAnimation<Color>(
                                  color,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '$minutes:$rest',
                            style: TextStyle(
                              color: color,
                              fontWeight: AppAppearance.fontWeightBlack,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Sem taxa de espera. ${_noShowWaitLabel(trip)} '
                          '${remainingSeconds > 0 ? 'Faltam ${_formatWaitSeconds(remainingSeconds)}.' : 'Prazo mínimo cumprido; confirme a ausência somente se o passageiro realmente não embarcou.'}',
                          style: const TextStyle(
                            fontSize: AppAppearance.fontSizeMicro,
                            color: BrandColors.ink,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
            const SizedBox(height: AppAppearance.spacing8),
            if (_externalNavigationPending)
              const Align(
                alignment: Alignment.centerLeft,
                child: Padding(
                  padding: EdgeInsets.only(top: 4, left: 4),
                  child: Text(
                    'Volte ao VeloDireto para atualizar a viagem.',
                    style: TextStyle(
                      fontSize: AppAppearance.fontSizeCaptionSmall,
                      color: BrandColors.muted,
                    ),
                  ),
                ),
              ),
            if (toPickup && !pickupReady)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(
                  remainingKm == null
                      ? _locationError ??
                            'Aguardando localização GPS para confirmar a chegada.'
                      : 'Chegada disponível a até 80 m da origem.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeCaptionSmall,
                    color: AppAppearance.paletteBlack54,
                  ),
                ),
              ),
            if (toPickup &&
                !pickupReady &&
                remainingKm == null &&
                _arrivalErrorServiceId != trip['id'])
              _arrivalGpsRefreshAction(),
            if (nextStatus != null &&
                (!toPickup || pickupReady) &&
                !showArrivalSwipeInHeading &&
                status != 'ARRIVED' &&
                status != 'IN_PROGRESS') ...[
              const SizedBox(height: AppAppearance.spacing12),
              _criticalSwipe(
                key: ValueKey('active-step-${trip['id']}-$nextStatus'),
                label: 'Deslize para ${stageLabel.toLowerCase()}',
                onConfirmed: () => _advanceActiveTrip(trip),
              ),
            ],
            if (const {
              'ACCEPTED',
              'MISSED_PICKUP',
              'ARRIVED',
              'IN_PROGRESS',
            }.contains(status)) ...[
              const SizedBox(height: AppAppearance.spacing4),
              SizedBox(
                width: double.infinity,
                child: TextButton(
                  onPressed: _busy ? null : () => _showDriverCancelDialog(trip),
                  style: AppAppearance.textButtonStyle(
                    minimumSize: const Size.fromHeight(
                      AppAppearance.controlTouchTarget,
                    ),
                    foregroundColor: AppAppearance.appRed,
                  ),
                  child: const Text('Cancelar'),
                ),
              ),
            ],
          ],
          if (trip['client'] is Map && serviceId != null && isMinimized) ...[
            const SizedBox(height: AppAppearance.spacing8),
            RideChatPushScreen(
              key: ValueKey('provider-ride-chat-inline-$serviceId'),
              serviceId: serviceId,
              isClient: false,
              inlinePreview: true,
              compactInlinePreview: true,
              onReply: () => context.push('/provider/ride-chat/$serviceId'),
            ),
          ],
        ],
      ),
    );
  }

  Widget _minimizedActiveTripSummary({
    required String title,
    required String pickupAddress,
    required String? serviceId,
  }) {
    return Row(
      key: const ValueKey('driver-minimized-active-trip-summary'),
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        const Icon(
          Icons.navigation_rounded,
          color: BrandColors.primary,
          size: 22,
        ),
        const SizedBox(width: AppAppearance.spacing8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: BrandColors.ink,
                  fontSize: AppAppearance.fontSizeBodyLarge,
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
              const SizedBox(height: AppAppearance.spacing2),
              Text(
                pickupAddress.isEmpty
                    ? 'Endereço de embarque não informado'
                    : 'Embarque: $pickupAddress',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: BrandColors.muted,
                  fontSize: AppAppearance.fontSizeSmall,
                ),
              ),
            ],
          ),
        ),
        IconButton(
          key: const ValueKey('driver-minimized-message-button'),
          tooltip: 'Conversar com o passageiro',
          onPressed: serviceId == null
              ? null
              : () => context.push('/provider/ride-chat/$serviceId'),
          icon: const Icon(Icons.message_rounded),
          color: BrandColors.primary,
          constraints: const BoxConstraints(
            minWidth: AppAppearance.controlTouchTarget,
            minHeight: AppAppearance.controlTouchTarget,
          ),
        ),
      ],
    );
  }

  Widget _activeTripRouteCard(Map<String, dynamic> trip) {
    final origin = _tripAddress(trip['originAddress']);
    final destination = _tripAddress(trip['destAddress']);
    final toDestination = trip['status'] == 'IN_PROGRESS';

    return Column(
      children: [
        _routeAddressLine(
          icon: Icons.circle,
          iconColor: AppAppearance.appRed,
          label: 'Origem',
          address: origin,
          emphasized: !toDestination,
        ),
        const Padding(
          padding: EdgeInsets.only(left: 5),
          child: Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              height: AppAppearance.spacing12,
              child: VerticalDivider(
                width: 10,
                thickness: 1.5,
                color: AppAppearance.providerPrimary,
              ),
            ),
          ),
        ),
        _routeAddressLine(
          icon: Icons.location_on_rounded,
          iconColor: AppAppearance.providerPrimary,
          label: 'Destino',
          address: destination.isEmpty ? 'Não informado' : destination,
          emphasized: toDestination,
        ),
      ],
    );
  }

  Widget _guidedNavigationAction(Map<String, dynamic> trip) {
    final serviceId = trip['id'] as String?;
    final isDestination = trip['status'] == 'IN_PROGRESS';
    final stage = isDestination
        ? DriverGuidedNavigationStage.destination
        : DriverGuidedNavigationStage.pickup;
    final stageArrived =
        serviceId == _guidedNavigationServiceId &&
        (isDestination
            ? _guidedNavigationDestinationArrived
            : _guidedNavigationPickupArrived);
    if (stageArrived) {
      return Semantics(
        liveRegion: true,
        child: Row(
          children: [
            const Icon(Icons.check_circle, color: BrandColors.primary),
            const SizedBox(width: AppAppearance.spacing8),
            Expanded(
              child: Text(
                isDestination
                    ? 'Você chegou ao destino. Finalize a corrida quando estiver pronto.'
                    : 'Navegação até o passageiro concluída. Confirme a chegada na corrida.',
                style: const TextStyle(
                  color: BrandColors.ink,
                  fontWeight: AppAppearance.fontWeightSemiBold,
                ),
              ),
            ),
          ],
        ),
      );
    }

    final hasStartedStage =
        serviceId == _guidedNavigationServiceId &&
        _guidedNavigationStartedStage == stage;
    final targetLabel = isDestination ? 'o destino' : 'o passageiro';
    final label = _navigationResolving
        ? 'Carregando opções de navegação...'
        : _guidedNavigationStarting
        ? 'Preparando navegação...'
        : _guidedNavigationNativeOpen
        ? 'Navegação guiada aberta'
        : hasStartedStage
        ? 'Retomar navegação até $targetLabel'
        : 'Navegar até $targetLabel';

    return SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        key: ValueKey('guided-navigation-${trip['id']}'),
        onPressed:
            _navigationResolving ||
                _guidedNavigationStarting ||
                _guidedNavigationNativeOpen
            ? null
            : () => unawaited(_startGuidedNavigation(trip)),
        icon: _navigationResolving || _guidedNavigationStarting
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator.adaptive(strokeWidth: 2),
              )
            : const Icon(Icons.navigation_rounded),
        label: Text(label),
        style: AppAppearance.providerHomePrimaryActionButtonStyle(),
      ),
    );
  }

  Widget _routeAddressLine({
    required IconData icon,
    required Color iconColor,
    required String label,
    required String address,
    required bool emphasized,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 2),
          child: Icon(icon, size: 15, color: iconColor),
        ),
        const SizedBox(width: AppAppearance.spacing8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: AppAppearance.fontSizeSmall,
                  color: AppAppearance.muted,
                  fontWeight: emphasized
                      ? AppAppearance.fontWeightBold
                      : AppAppearance.fontWeightMedium,
                ),
              ),
              Text(
                address.isEmpty ? 'Endereço não informado' : address,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: AppAppearance.ink,
                  fontWeight: emphasized
                      ? AppAppearance.fontWeightBold
                      : AppAppearance.fontWeightRegular,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _startTripPinEntry(Map<String, dynamic> trip) {
    return StartTripPinEntry(
      key: ValueKey('start-trip-pin-${trip['id']}'),
      enabled: !_busy && !_interactionGuard.isLocked,
      onSubmit: (pin) => _advanceActiveTrip(trip, pin: pin),
    );
  }

  /// Disponibilidade só muda entre viagens. Com corrida ativa o prestador fica
  /// preso no atendimento: nem online nem offline.
  Future<void> _setAvailable(bool value) {
    if (_activeTrip != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Você está em viagem. Finalize o atendimento antes de mudar sua disponibilidade.',
          ),
        ),
      );
      return Future<void>.value();
    }
    return _action(() async {
      try {
        if (value) {
          if (_profile?['vehicleType'] == null) {
            throw Exception(
              'Cadastre seu veículo em Ajustes antes de ficar online.',
            );
          }
          if (_usesNativeDriverGps) {
            await _ensureNativeDriverGpsTracking(
              activeTrip: false,
              waitForFix: true,
            );
          }
          if (!await _updateLocation()) {
            throw Exception(
              _locationError ?? 'Atualize sua localização para ficar online.',
            );
          }
        }
        final response = await _api.request(
          'PATCH',
          '/providers/availability',
          {'available': value},
        );
        if (!mounted) return;
        final confirmed = response is Map && response['available'] is bool
            ? response['available'] as bool
            : value;
        setState(() {
          _profile = {...?_profile, 'available': confirmed};
        });
        if (!confirmed &&
            !shouldTrackProviderLocation(
              isAndroid: _usesNativeDriverGps,
              isAvailable: confirmed,
              hasActiveTrip: _activeTrip != null,
            )) {
          await _stopNativeDriverGpsTracking();
        }
      } catch (error, stack) {
        if (value &&
            !_available &&
            !shouldTrackProviderLocation(
              isAndroid: _usesNativeDriverGps,
              isAvailable: _available,
              hasActiveTrip: _activeTrip != null,
            )) {
          try {
            await _stopNativeDriverGpsTracking();
          } catch (stopError, stopStack) {
            AppLogger.warn(
              'ProviderHome',
              'Falha ao encerrar GPS após não conseguir ficar online.',
              error: stopError,
              stack: stopStack,
            );
          }
          _cancelNativeDriverGpsStream();
        }
        Error.throwWithStackTrace(error, stack);
      }
    });
  }

  Future<bool> _updateLocation({
    bool forceRefresh = false,
    Position? position,
  }) {
    if (_simulatingGps || !mounted) return Future.value(false);
    final activeTrip = _activeTrip;
    final serviceId = activeTrip?['id'] as String?;
    if (shouldSkipSimulatedGpsHold(
      serviceId: serviceId,
      heldServiceId: _simulatedGpsHoldServiceId,
      forceRefresh: forceRefresh,
    )) {
      return Future.value(true);
    }
    final pendingUpdate = _locationUpdateFuture;
    if (pendingUpdate != null && !forceRefresh) return pendingUpdate;
    final update = _performLocationUpdate(
      activeTrip,
      serviceId,
      forceRefresh: forceRefresh,
      requireServerPersisted: false,
      positionOverride: position,
    );
    _locationUpdateFuture = update;
    return update.whenComplete(() {
      if (identical(_locationUpdateFuture, update)) {
        _locationUpdateFuture = null;
      }
    });
  }

  void _setLocationPollingInterval(int seconds) {
    final interval = Duration(seconds: seconds.clamp(1, 15).toInt());
    if (_locationPollingInterval == interval &&
        (_nativeDriverGpsActive || (_locationTimer?.isActive ?? false))) {
      return;
    }
    _locationPollingInterval = interval;
    if (_nativeDriverGpsActive) {
      unawaited(_updateNativeDriverGpsMode());
      _locationTimer?.cancel();
      _locationTimer = null;
      return;
    }
    _locationTimer?.cancel();
    _locationTimer = Timer.periodic(interval, (_) {
      PerfMonitor.countEvent('timer.provider.location_tick');
      if (_nativeDriverGpsActive) return;
      if (_providerLocationStreamServiceId != null &&
          _providerLocationStreamServiceId == _activeTrip?['id']) {
        return;
      }
      if (_available || _activeTrip != null) unawaited(_updateLocation());
    });
  }

  Future<bool> _performLocationUpdate(
    Map<String, dynamic>? activeTrip,
    String? serviceId, {
    required bool forceRefresh,
    required bool requireServerPersisted,
    Position? positionOverride,
  }) async {
    if (!mounted) return false;
    if (requireServerPersisted && serviceId == null) {
      setState(() => _locationError = 'A corrida ativa não foi encontrada.');
      return false;
    }
    setState(() => _locating = true);
    try {
      final position =
          positionOverride ??
          await (_usesNativeDriverGps && _nativeDriverGpsActive
              ? _nativeDriverGps.getCurrentPosition(forceRefresh: forceRefresh)
              : _location.getCurrentPosition());
      if (!mounted) return false;
      if (_simulatingGps) return false;
      if (shouldSkipSimulatedGpsHold(
        serviceId: serviceId,
        heldServiceId: _simulatedGpsHoldServiceId,
        forceRefresh: forceRefresh,
      )) {
        return true;
      }
      final capturedAt = position.timestamp.toUtc();
      if (serviceId != null && !_simulatingGps) {
        _animateProviderGpsPosition(position);
      } else {
        setState(() {
          _position = LatLng(position.latitude, position.longitude);
          _locationError = null;
        });
      }
      final sample = _liveLocationSession.createSample(
        lat: position.latitude,
        lng: position.longitude,
        capturedAt: capturedAt,
        accuracyM: position.accuracy,
        speedMps: position.speed < 0 ? 0 : position.speed,
        headingDeg: position.heading,
      );
      final activeRide =
          serviceId != null &&
          const [
            'ACCEPTED',
            'MISSED_PICKUP',
            'ARRIVED',
            'IN_PROGRESS',
          ].contains(activeTrip?['status']);
      if (_usesNativeDriverGps && _nativeDriverGpsActive) {
        if (serviceId != null && !activeRide) {
          throw StateError(
            'Corrida ativa com estado de rastreamento inválido.',
          );
        }
        await _nativeDriverGps.waitForSync(
          position,
          requireLocationStatePersisted: requireServerPersisted,
        );
        if (serviceId != null) {
          _recordDriverGpsSample(sample);
          if (activeTrip?['status'] == 'ARRIVED') {
            _lastPersistedArrivedLocation = LatLng(
              position.latitude,
              position.longitude,
            );
          }
        }
      } else if (serviceId != null) {
        if (!activeRide) {
          throw StateError(
            'Corrida ativa com estado de rastreamento inválido.',
          );
        }
        final isArrived = activeTrip?['status'] == 'ARRIVED';
        final hasMoved = _hasMeaningfulArrivedMovement(position);
        if (!isArrived || forceRefresh || hasMoved) {
          final socket = _rideWs;
          if (socket == null || _rideWsServiceId != serviceId) {
            throw StateError(
              'WebSocket da corrida indisponível para enviar GPS.',
            );
          }
          if (requireServerPersisted || isArrived) {
            if (_arrivedLocationPublishInFlight) {
              return false;
            }
            _arrivedLocationPublishInFlight = true;
            _arrivalLocationAckPending = requireServerPersisted;
            try {
              await socket.sendLocationAndWait(sample);
              _recordDriverGpsSample(sample);
              _lastPersistedArrivedLocation = LatLng(
                position.latitude,
                position.longitude,
              );
            } finally {
              _arrivedLocationPublishInFlight = false;
              _arrivalLocationAckPending = false;
            }
          } else if (!_sendActiveRideLocation(serviceId, sample)) {
            throw StateError(
              'WebSocket da corrida indisponível para enviar GPS.',
            );
          }
        }
        _setLocationPollingInterval(5);
      } else {
        final locationResponse = await _api
            .request('POST', '/providers/location', {
              ...sample,
              if (position.heading.isFinite) 'heading': position.heading,
              if (position.speed.isFinite)
                'speedKmh': position.speed < 0 ? 0 : position.speed * 3.6,
            });
        final recommendedInterval = locationResponse is Map
            ? locationResponse['recommendedIntervalSeconds']
            : null;
        _setLocationPollingInterval(
          recommendedInterval is num ? recommendedInterval.toInt() : 15,
        );
      }
      if (forceRefresh && serviceId == _simulatedGpsHoldServiceId) {
        _simulatedGpsHoldServiceId = null;
        _simulatedGpsHoldPosition = null;
      }
      if (position.speed.isFinite &&
          position.speed > 1 &&
          position.heading.isFinite) {
        _scheduleMapMove(
          LatLng(position.latitude, position.longitude),
          _activeTrip == null ? 15.5 : 16.5,
          -position.heading,
        );
      } else {
        _scheduleMapMove(
          LatLng(position.latitude, position.longitude),
          _activeTrip == null ? 15.5 : 16.5,
        );
      }
      if (mounted && _locationError != null) {
        setState(() => _locationError = null);
      }
      final currentTrip = _activeTrip;
      if (currentTrip != null) {
        unawaited(
          _announceDropoffApproaching(currentTrip, positionOverride: _position),
        );
      }
      return true;
    } catch (e) {
      if (mounted) setState(() => _locationError = _message(e));
      return false;
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  Future<void> _refreshArrivalGps() async {
    await _action(
      () async {
        if (!await _performLocationUpdate(
          _activeTrip,
          _activeTrip?['id'] as String?,
          forceRefresh: true,
          requireServerPersisted: true,
        )) {
          throw Exception(
            _locationError ??
                'Não foi possível atualizar o GPS. Tente novamente.',
          );
        }
      },
      refreshInBackground: true,
      busyHint: 'Atualizando GPS...',
    );
  }

  Widget _arrivalGpsRefreshAction() {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: OutlinedButton.icon(
        onPressed: _busy ? null : _refreshArrivalGps,
        icon: Icon(
          _locating ? Icons.gps_fixed_rounded : Icons.my_location_rounded,
        ),
        label: Text(_locating ? 'Atualizando GPS...' : 'Atualizar GPS'),
        style: AppAppearance.outlinedButtonStyle(
          minimumSize: const Size.fromHeight(46),
          foregroundColor: AppAppearance.materialBlue.shade800,
          side: BorderSide(color: AppAppearance.materialBlue.shade300),
        ),
      ),
    );
  }

  void _syncProviderLocationStream() {
    final activeTripId = _activeTrip?['id'] as String?;
    if (_simulatedGpsHoldServiceId != null &&
        _simulatedGpsHoldServiceId != activeTripId) {
      _simulatedGpsHoldServiceId = null;
      _simulatedGpsHoldPosition = null;
    }
    if (kDebugMode &&
        (_simulatingGps ||
            (activeTripId != null &&
                _simulatedGpsHoldServiceId == activeTripId))) {
      return;
    }
    final shouldTrackLocation = shouldTrackProviderLocation(
      isAndroid: _usesNativeDriverGps,
      isAvailable: _available,
      hasActiveTrip: activeTripId != null,
    );
    if (shouldTrackLocation && _usesNativeDriverGps) {
      if (_usingNativeDriverLocationStream &&
          _providerLocationStreamServiceId == activeTripId) {
        _startNativeDriverGpsForRefresh(activeTrip: activeTripId != null);
        return;
      }

      _listenToNativeDriverGps(activeTripId);
      _startNativeDriverGpsForRefresh(activeTrip: activeTripId != null);
      return;
    }

    if (_usingNativeDriverLocationStream) {
      _cancelNativeDriverGpsStream();
      unawaited(_stopNativeDriverGpsTracking());
    }

    final serviceId = widget.tab == 0 ? activeTripId : null;
    if (_providerLocationStreamServiceId == serviceId) return;

    unawaited(_providerLocationSubscription?.cancel() ?? Future<void>.value());
    _providerLocationSubscription = null;
    _providerLocationStreamServiceId = serviceId;
    _lastStreamLocationSyncAt = null;
    if (serviceId == null) return;

    try {
      _providerLocationSubscription = _location.gpsService
          .watch(
            settings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 3,
            ),
          )
          .listen(
            (position) => _handleProviderGpsPosition(position, serviceId),
            onError: (Object error) {
              if (mounted) setState(() => _locationError = _message(error));
            },
          );
    } catch (error) {
      _providerLocationStreamServiceId = null;
      if (mounted) setState(() => _locationError = _message(error));
    }
  }

  void _handleProviderGpsPosition(Position position, String? serviceId) {
    if (!mounted || _simulatingGps) {
      return;
    }

    if (serviceId == null) {
      if (!_available) return;
      _animateProviderGpsPosition(position);
      if (_usesNativeDriverGps && _nativeDriverGpsActive) return;
      final now = DateTime.now();
      if (_lastStreamLocationSyncAt != null &&
          now.difference(_lastStreamLocationSyncAt!) <
              _locationPollingInterval) {
        return;
      }
      _lastStreamLocationSyncAt = now;
      unawaited(_updateLocation(position: position));
      return;
    }

    if (_activeTrip?['id'] != serviceId ||
        _simulatedGpsHoldServiceId == serviceId) {
      return;
    }

    _animateProviderGpsPosition(position);
    if (_usesNativeDriverGps && _nativeDriverGpsActive) return;

    final now = DateTime.now();
    // Fora da zona de aproximação, reduzimos a frequência de rede para
    // preservar bateria e evitar pressão no Worker/D1. Ao desacelerar,
    // voltamos ao intervalo de 1s para manter a aproximação precisa.
    final moving = position.speed.isFinite && position.speed * 3.6 >= 5;
    final syncInterval = Duration(
      seconds: math
          .min(
            _activeTrip?['status'] == 'ARRIVED' ? 5 : (moving ? 5 : 1),
            _locationPollingInterval.inSeconds,
          )
          .toInt(),
    );
    if (_lastStreamLocationSyncAt != null &&
        now.difference(_lastStreamLocationSyncAt!) < syncInterval) {
      return;
    }
    _lastStreamLocationSyncAt = now;
    unawaited(_publishStreamLocation(position, serviceId));
  }

  void _listenToNativeDriverGps(String? activeTripId) {
    unawaited(_providerLocationSubscription?.cancel() ?? Future<void>.value());
    unawaited(
      _nativeDriverGpsSyncSubscription?.cancel() ?? Future<void>.value(),
    );
    _providerLocationStreamServiceId = activeTripId;
    _lastStreamLocationSyncAt = null;
    _usingNativeDriverLocationStream = true;
    _providerLocationSubscription = _nativeDriverGps.positions.listen(
      (position) =>
          _handleProviderGpsPosition(position, _activeTrip?['id'] as String?),
      onError: (Object error, StackTrace stack) {
        _recordNativeDriverGpsError(error, stack);
      },
    );
    _nativeDriverGpsSyncSubscription = _nativeDriverGps.syncResults.listen(
      _handleNativeDriverGpsSyncResult,
    );
  }

  void _handleNativeDriverGpsSyncResult(NativeDriverGpsSyncResult result) {
    final syncError = result.error;
    if (syncError != null) {
      if (_nativeDriverGpsSyncError != syncError) {
        AppLogger.warn(
          'ProviderHome',
          'Não foi possível confirmar a sincronização da localização nativa.',
          error: StateError(syncError),
        );
      }
      _nativeDriverGpsSyncError = syncError;
      if (mounted && _locationError != syncError) {
        setState(() => _locationError = syncError);
      }
      return;
    }

    final previousSyncError = _nativeDriverGpsSyncError;
    _nativeDriverGpsSyncError = null;
    if (mounted &&
        previousSyncError != null &&
        _locationError == previousSyncError) {
      setState(() => _locationError = null);
    }
  }

  void _cancelNativeDriverGpsStream() {
    if (!_usingNativeDriverLocationStream) return;
    unawaited(_providerLocationSubscription?.cancel() ?? Future<void>.value());
    unawaited(
      _nativeDriverGpsSyncSubscription?.cancel() ?? Future<void>.value(),
    );
    _providerLocationSubscription = null;
    _nativeDriverGpsSyncSubscription = null;
    _providerLocationStreamServiceId = null;
    _usingNativeDriverLocationStream = false;
    _lastStreamLocationSyncAt = null;
  }

  bool get _usesNativeDriverGps =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  void _startNativeDriverGpsForRefresh({required bool activeTrip}) {
    unawaited(
      _ensureNativeDriverGpsTracking(activeTrip: activeTrip).catchError((
        Object error,
        StackTrace stack,
      ) {
        _recordNativeDriverGpsError(error, stack);
        _nativeDriverGpsActive = false;
        _cancelNativeDriverGpsStream();
        if (_available || _activeTrip != null) {
          _setLocationPollingInterval(_locationPollingInterval.inSeconds);
        }
        unawaited(
          _stopNativeDriverGpsTracking().catchError((
            Object stopError,
            StackTrace stopStack,
          ) {
            _recordNativeDriverGpsError(stopError, stopStack);
          }),
        );
      }),
    );
  }

  Future<void> _ensureNativeDriverGpsTracking({
    required bool activeTrip,
    bool waitForFix = false,
  }) async {
    if (!_usesNativeDriverGps) return;
    if (!_usingNativeDriverLocationStream) {
      _listenToNativeDriverGps(_activeTrip?['id'] as String?);
    }
    if (!await _location.gpsService.isLocationServiceEnabled()) {
      throw StateError('Ative a localização do aparelho para continuar.');
    }

    var permission = await _location.gpsService.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await _location.gpsService.requestPermissionIfDenied();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever ||
        permission == LocationPermission.unableToDetermine) {
      throw StateError('Permissão de localização não concedida.');
    }

    if (waitForFix) {
      await _nativeDriverGps.startAndWaitForFix(
        activeTrip: activeTrip,
        intervalSeconds: _nativeDriverGpsIntervalSeconds(
          activeTrip: activeTrip,
        ),
        apiBaseUrl: ApiConfig.baseUrl,
        accessToken: _requireNativeDriverGpsToken(),
      );
    } else {
      await _nativeDriverGps.start(
        activeTrip: activeTrip,
        intervalSeconds: _nativeDriverGpsIntervalSeconds(
          activeTrip: activeTrip,
        ),
        apiBaseUrl: ApiConfig.baseUrl,
        accessToken: _requireNativeDriverGpsToken(),
      );
    }
    _nativeDriverGpsActive = true;
    _locationTimer?.cancel();
    _locationTimer = null;
  }

  Future<void> _stopNativeDriverGpsTracking() async {
    try {
      await _nativeDriverGps.stop();
      _nativeDriverGpsActive = false;
    } catch (error, stack) {
      AppLogger.warn(
        'ProviderHome',
        'Não foi possível parar o serviço nativo de GPS.',
        error: error,
        stack: stack,
      );
      if (mounted) setState(() => _locationError = _message(error));
      rethrow;
    }
  }

  Future<void> _disposeNativeDriverGps() async {
    try {
      await _nativeDriverGps.dispose();
    } catch (error, stack) {
      AppLogger.warn(
        'ProviderHome',
        'Não foi possível encerrar o serviço nativo de GPS.',
        error: error,
        stack: stack,
      );
    }
  }

  Future<void> _updateNativeDriverGpsMode() async {
    try {
      await _nativeDriverGps.updateTrackingMode(
        activeTrip: _activeTrip != null,
        intervalSeconds: _nativeDriverGpsIntervalSeconds(
          activeTrip: _activeTrip != null,
        ),
        apiBaseUrl: ApiConfig.baseUrl,
        accessToken: _requireNativeDriverGpsToken(),
      );
    } catch (error, stack) {
      AppLogger.warn(
        'ProviderHome',
        'Não foi possível atualizar o intervalo do GPS nativo.',
        error: error,
        stack: stack,
      );
      if (mounted) setState(() => _locationError = _message(error));
    }
  }

  int _nativeDriverGpsIntervalSeconds({required bool activeTrip}) {
    if (!activeTrip) return 10;
    return _activeTrip?['status'] == 'ARRIVED' ? 30 : 1;
  }

  String _requireNativeDriverGpsToken() {
    final token = _authTokenProvider();
    if (token == null || token.isEmpty) {
      throw StateError('A sessão do motorista expirou. Entre novamente.');
    }
    return token;
  }

  void _recordNativeDriverGpsError(Object error, StackTrace stack) {
    AppLogger.warn(
      'ProviderHome',
      'O serviço nativo não conseguiu fornecer uma posição válida.',
      error: error,
      stack: stack,
    );
    if (error is PlatformException && _nativeDriverGpsActive) {
      _nativeDriverGpsActive = false;
      _cancelNativeDriverGpsStream();
      unawaited(
        _nativeDriverGps.stop().catchError((
          Object stopError,
          StackTrace stopStack,
        ) {
          AppLogger.warn(
            'ProviderHome',
            'Não foi possível parar o serviço de GPS após uma falha.',
            error: stopError,
            stack: stopStack,
          );
        }),
      );
      if (_available || _activeTrip != null) {
        _setLocationPollingInterval(_locationPollingInterval.inSeconds);
      }
    }
    if (mounted) setState(() => _locationError = _message(error));
  }

  void _animateProviderGpsPosition(Position position) {
    final target = LatLng(position.latitude, position.longitude);
    final headingAnchor = _gpsHeadingAnchorPosition;
    if (headingAnchor == null) {
      _gpsHeadingAnchorPosition = target;
    } else {
      final accuracy = position.accuracy.isFinite && position.accuracy >= 0
          ? position.accuracy
          : 0.0;
      final minimumHeadingDistance = math.max(4.0, accuracy * 1.5).toDouble();
      if (distanceBetweenMeters(headingAnchor, target) >=
          minimumHeadingDistance) {
        _gpsMotionHeading = _bearingBetween(
          headingAnchor.latitude,
          headingAnchor.longitude,
          target.latitude,
          target.longitude,
        );
        _gpsHeadingAnchorPosition = target;
      }
    }
    final activeTrip = _activeTrip;
    final isPassengerTrip = activeTrip?['status'] == 'IN_PROGRESS';
    final routeToTrim = isPassengerTrip ? _passengerTripRoute : _route;
    final previousTrimPosition = _lastTripRouteTrimPosition;
    if (activeTrip != null &&
        routeToTrim.length >= 2 &&
        (previousTrimPosition == null ||
            distanceBetweenMeters(previousTrimPosition, target) >= 12)) {
      final split = splitRouteAtPosition(routeToTrim, target);
      if (split != null) {
        _completedRideRouteSegments = appendRouteProgressSegment(
          _completedRideRouteSegments,
          split.completed,
        );
        if (isPassengerTrip) {
          _passengerTripRoute = split.remaining;
          if (_route.length >= 2) {
            _route = trimRouteFromPosition(_route, target);
          }
        } else {
          _route = split.remaining;
        }
        _lastTripRouteTrimPosition = target;
      }
    }
    _gpsAnimationFrom = _position ?? target;
    _gpsAnimationTo = target;
    _gpsAnimationHeading =
        position.speed > 1 && position.heading.isFinite && position.heading >= 0
        ? position.heading
        : null;
    _gpsPositionAnimation.forward(from: 0);
  }

  void _updateAnimatedGpsPosition() {
    final from = _gpsAnimationFrom;
    final to = _gpsAnimationTo;
    if (!mounted || from == null || to == null || _simulatingGps) return;

    final progress = _gpsPositionAnimation.value;
    final point = LatLng(
      from.latitude + (to.latitude - from.latitude) * progress,
      from.longitude + (to.longitude - from.longitude) * progress,
    );
    final heading = _gpsAnimationHeading;
    setState(() {
      _position = point;
      if (heading != null) _simBearing = heading;
    });
    _scheduleMapMove(point, 16.5, heading == null ? null : -heading);
  }

  Future<void> _publishStreamLocation(
    Position position,
    String serviceId,
  ) async {
    if (_simulatingGps || _simulatedGpsHoldServiceId == serviceId) return;
    final isArrived =
        _activeTrip?['id'] == serviceId && _activeTrip?['status'] == 'ARRIVED';
    if (_arrivalLocationAckPending ||
        (isArrived &&
            (_arrivedLocationPublishInFlight ||
                !_hasMeaningfulArrivedMovement(position)))) {
      return;
    }
    try {
      final sample = _liveLocationSession.createSample(
        lat: position.latitude,
        lng: position.longitude,
        capturedAt: position.timestamp.toUtc(),
        accuracyM: position.accuracy,
        speedMps: position.speed < 0 ? 0 : position.speed,
        headingDeg: position.heading,
      );
      if (isArrived) {
        final socket = _rideWs;
        if (socket == null || _rideWsServiceId != serviceId) {
          throw StateError(
            'WebSocket da corrida indisponível para enviar GPS.',
          );
        }
        _arrivedLocationPublishInFlight = true;
        try {
          await socket.sendLocationAndWait(sample);
          _recordDriverGpsSample(sample);
          _lastPersistedArrivedLocation = LatLng(
            position.latitude,
            position.longitude,
          );
        } finally {
          _arrivedLocationPublishInFlight = false;
        }
      } else if (!_sendActiveRideLocation(serviceId, sample)) {
        throw StateError('WebSocket da corrida indisponível para enviar GPS.');
      }
      AppLogger.debug(
        'DriverGPS',
        'Enviando posição role=PROVIDER via WebSocket '
            'capturedAt=${position.timestamp.toUtc().toIso8601String()} '
            'accuracyM=${position.accuracy.toStringAsFixed(1)}',
      );
    } catch (error) {
      if (mounted) setState(() => _locationError = _message(error));
    }
  }

  bool _hasMeaningfulArrivedMovement(Position position) {
    final previous = _lastPersistedArrivedLocation;
    if (previous == null) return true;
    return hasMeaningfulLocationMovement(
      previousLat: previous.latitude,
      previousLng: previous.longitude,
      currentLat: position.latitude,
      currentLng: position.longitude,
      accuracyM: position.accuracy,
    );
  }

  Future<void> _refreshPassengerLocation() async {
    if (!mounted || _passengerLocationRefreshing) return;
    final serviceId = _activeTrip?['id'] as String?;
    if (_passengerLocationServiceId != serviceId) {
      setState(() {
        _passengerLocationServiceId = serviceId;
        _passengerPosition = null;
      });
    }
    if (serviceId == null) return;

    _passengerLocationRefreshing = true;
    try {
      final response = await _api.request('GET', '/services/$serviceId');
      if (!mounted || _activeTrip?['id'] != serviceId || response is! Map) {
        return;
      }
      final rawLocation = response['passengerLocation'];
      final location = rawLocation is Map
          ? Map<String, dynamic>.from(rawLocation)
          : null;
      final lat = location?['lat'];
      final lng = location?['lng'];
      setState(() {
        if (lat is num && lng is num) {
          _passengerPosition = LatLng(lat.toDouble(), lng.toDouble());
        } else {
          _passengerPosition = null;
        }
      });
    } catch (_) {
      // Mantém a última amostra visível com sua idade enquanto a API falha.
    } finally {
      _passengerLocationRefreshing = false;
    }
  }

  Map<String, dynamic>? get _activeTrip {
    for (final offer in _offers) {
      final rawService = offer['service'];
      if (rawService is! Map) continue;
      final service = Map<String, dynamic>.from(rawService);
      final proposal = service['cancellationProposal'];
      final needsEarlyDropoffReceipt =
          proposal is Map &&
          proposal['requestType'] == 'EARLY_DROPOFF' &&
          proposal['status'] == 'DRIVER_RECEIPT_PENDING';
      if ([
            'ACCEPTED',
            'MISSED_PICKUP',
            'ARRIVED',
            'IN_PROGRESS',
          ].contains(service['status']) ||
          (service['status'] == 'COMPLETED' && needsEarlyDropoffReceipt)) {
        return service;
      }
    }
    return null;
  }

  String get _topBarLabel {
    final activeTrip = _activeTrip;
    const offlineLabel = 'Ficar online';
    const onlineLabel = 'Estamos on-line';
    if (activeTrip == null) {
      return _available ? onlineLabel : offlineLabel;
    }
    final status = activeTrip['status'] as String? ?? '';
    if (status == 'ACCEPTED' || status == 'MISSED_PICKUP') {
      final originLat = (activeTrip['originLat'] as num).toDouble();
      final originLng = (activeTrip['originLng'] as num).toDouble();
      final distM = _position != null
          ? (_haversineDistance(
                      _position!.latitude,
                      _position!.longitude,
                      originLat,
                      originLng,
                    ) *
                    1000)
                .round()
          : null;
      if (distM == null) return 'A CAMINHO DO PASSAGEIRO';
      if (distM <= 5) return '📍 NO LOCAL (0m)!';
      return '📍 A ${distM}m DO PASSAGEIRO';
    }
    if (status == 'ARRIVED') {
      return '📍 AGUARDANDO PASSAGEIRO';
    }
    if (status == 'IN_PROGRESS') {
      return '🚕 EM VIAGEM AO DESTINO';
    }
    return _available ? onlineLabel : offlineLabel;
  }

  /// Cor de fundo da ilha do topo. Sem corrida ativa o card segue a
  /// disponibilidade: preto quando online, branco com borda vermelha clara
  /// quando offline. Em viagem mantém o fundo preto dos estados de corrida.
  Color get _topBarColor {
    final activeTrip = _activeTrip;
    if (activeTrip == null) {
      return _available ? BrandColors.primary : AppAppearance.paletteWhite;
    }
    final status = activeTrip['status'] as String? ?? '';
    if (status == 'ARRIVED') return BrandColors.primary;
    if (status == 'IN_PROGRESS') return BrandColors.primaryContainer;
    return BrandColors.primary;
  }

  /// Borda da ilha: verde-viva quando online (mistura invisível sobre o preto
  /// do card), vermelha clara quando offline para destacar o card branco.
  Color? get _topBarBorder {
    final activeTrip = _activeTrip;
    if (activeTrip != null) return null;
    if (_available) return BrandColors.positive.withValues(alpha: 0.35);
    return BrandColors.error.withValues(alpha: 0.35);
  }

  /// Cor do indicador de status: verde viva online; mesma cor com 50% de
  /// opacidade quando offline, deixando o ponto "apagado".
  Color get _statusDotColor => _available
      ? BrandColors.positive
      : BrandColors.positive.withValues(alpha: 0.5);

  /// Cor de texto/ícone sobre [_topBarColor]. Fundo preto exige tinta clara; o
  /// card branco offline usa vermelho para leitura imediata.
  Color get _topBarForeground {
    if (_activeTrip == null && !_available) return BrandColors.error;
    return _topBarColor.computeLuminance() < 0.45
        ? AppAppearance.paletteWhite
        : BrandColors.ink;
  }

  Future<void> _updateRoute() async {
    final trip = _activeTrip;
    final position = _position;
    if (trip == null || position == null || widget.tab != 0) {
      if (mounted &&
          (_route.isNotEmpty || _completedRideRouteSegments.isNotEmpty)) {
        setState(() {
          _route = [];
          _routeKey = null;
          _completedRideRouteSegments = [];
          _providerRouteProgressStage = null;
        });
      }
      return;
    }
    final inTrip = trip['status'] == 'IN_PROGRESS';
    final progressStage = '${trip['id']}:${inTrip ? 'trip' : 'pickup'}';
    if (_providerRouteProgressStage != progressStage) {
      _providerRouteProgressStage = progressStage;
      _completedRideRouteSegments = [];
      _lastTripRouteTrimPosition = null;
    }
    final lat = trip[inTrip ? 'destLat' : 'originLat'] as num?;
    final lng = trip[inTrip ? 'destLng' : 'originLng'] as num?;
    if (lat == null || lng == null) return;
    final key = '${trip['id']}:${trip['status']}';
    if (_routeKey == key) return;
    _routeKey = key;
    final route = await _maps.getRoute(
      originLat: position.latitude,
      originLng: position.longitude,
      destLat: lat.toDouble(),
      destLng: lng.toDouble(),
    );
    if (!mounted || _routeKey != key) return;
    setState(() {
      _route = route.map((p) => LatLng(p.lat, p.lng)).toList();
      _lastTripRouteTrimPosition = position;
    });
    if (route.isEmpty) _routeKey = null;
  }

  void _syncOfferSound() {
    final offer = _pendingOffer;
    final offerId = offer?['offerId']?.toString();
    if (offerId == null || offerId.isEmpty) {
      _offerExpiryTimer?.cancel();
      _offerExpiryTimer = null;
      _offerSoundOfferId = null;
      unawaited(_stopOfferSound());
      return;
    }
    if (_offerResponseInProgress) {
      _offerSoundOfferId = null;
      unawaited(_stopOfferSound());
      return;
    }
    final expiry = DateTime.tryParse(
      offer?['offerExpiresAt']?.toString() ?? '',
    );
    if (expiry != null && !expiry.isAfter(DateTime.now())) {
      _expirePendingOffer(offerId);
      return;
    }
    if (!_showOfferModal) {
      _offerSoundOfferId = null;
      unawaited(_stopOfferSound());
      return;
    }
    if (_activeVoiceOfferId == offerId) {
      _offerSoundOfferId = offerId;
      unawaited(_stopOfferSound());
      return;
    }
    if (!shouldStartDriverOfferAudio(
      currentOfferId: _offerSoundOfferId,
      offerId: offerId,
      offerModalVisible: _showOfferModal,
      isPlaying: _offerAudioPlayer.playing,
      isPreparing: _offerAudioSetup != null,
    )) {
      return;
    }

    _offerExpiryTimer?.cancel();
    _offerSoundOfferId = offerId;
    if (expiry != null) {
      _offerExpiryTimer = Timer(expiry.difference(DateTime.now()), () {
        _expirePendingOffer(offerId);
      });
    }
    if (_voiceAnnouncementStartedIds.add(offerId)) {
      _activeVoiceOfferId = offerId;
      unawaited(_announceOfferAndListen(offer!));
      return;
    }
    unawaited(_playOfferSound(offerId));
  }

  Future<void> _playOfferSound(String offerId) async {
    try {
      final setup = _offerAudioSetup;
      if (!_offerAudioReady) {
        if (setup != null) {
          await setup;
          _offerAudioReady = true;
        } else {
          final preparing = () async {
            await _offerAudioPlayer.setAsset('assets/notificacao.mp3');
            await _offerAudioPlayer.setLoopMode(LoopMode.one);
          }();
          _offerAudioSetup = preparing;
          try {
            await preparing;
            _offerAudioReady = true;
          } finally {
            _offerAudioSetup = null;
          }
        }
      }
      if (!mounted ||
          _offerSoundOfferId != offerId ||
          _pendingOffer?['offerId']?.toString() != offerId ||
          !_showOfferModal) {
        return;
      }
      if (_offerAudioPlayer.processingState == ProcessingState.completed) {
        await _offerAudioPlayer.seek(Duration.zero);
        if (!mounted ||
            _offerSoundOfferId != offerId ||
            _pendingOffer?['offerId']?.toString() != offerId ||
            !_showOfferModal) {
          return;
        }
      }
      await _offerAudioPlayer.play();
    } catch (error) {
      if (_offerSoundOfferId == offerId) _offerSoundOfferId = null;
      if (mounted) {
        AppLogger.warn(
          'ProviderHome',
          'Não foi possível tocar o alerta da corrida.',
          error: error,
        );
      }
    }
  }

  Future<void> _stopOfferSound() async {
    if (!_offerAudioReady) return;
    try {
      await _offerAudioPlayer.stop();
    } catch (error) {
      if (mounted) {
        AppLogger.warn(
          'ProviderHome',
          'Não foi possível parar o alerta da corrida.',
          error: error,
        );
      }
    }
  }

  Future<void> _playVoicePromptBeep() async {
    try {
      await _voicePromptPlayer.setAsset('assets/notificacao1.mp3');
      await _voicePromptPlayer.setLoopMode(LoopMode.off);
      await _voicePromptPlayer.seek(Duration.zero);
      final completer = Completer<void>();
      late final StreamSubscription<PlayerState> subscription;
      subscription = _voicePromptPlayer.playerStateStream.listen((state) {
        if (state.processingState == ProcessingState.completed &&
            !completer.isCompleted) {
          completer.complete();
        }
      });
      await _voicePromptPlayer.play();
      await completer.future.timeout(const Duration(seconds: 5));
      await subscription.cancel();
    } catch (error) {
      AppLogger.warn(
        'ProviderHome',
        'Não foi possível tocar o bip de comando de voz.',
        error: error,
      );
    }
  }

  Future<void> _announceOfferAndListen(Map<String, dynamic> offer) async {
    final offerId = offer['offerId']?.toString() ?? '';
    if (offerId.isEmpty) return;
    _offerVoiceStatusOfferId = offerId;
    _offerVoiceStatus = 'Lendo os dados da oferta...';
    setState(() {});
    await _offerVoiceAssistant.stop();
    await _stopOfferSound();
    try {
      await _announceOfferViaTts(offer);
    } catch (error) {
      AppLogger.warn(
        'ProviderHome',
        'Não foi possível ler a oferta em voz alta.',
        error: error,
      );
      if (mounted && _pendingOffer?['offerId']?.toString() == offerId) {
        setState(() {
          _offerVoiceStatus = 'Não foi possível ler. Use os botões da oferta.';
        });
      }
    }
    if (!mounted ||
        _activeVoiceOfferId != offerId ||
        _pendingOffer?['offerId']?.toString() != offerId) {
      return;
    }
    if (!mounted ||
        _activeVoiceOfferId != offerId ||
        _pendingOffer?['offerId']?.toString() != offerId) {
      return;
    }
    if (mounted) {
      setState(() {
        _offerVoiceStatus = 'Sinal: diga “aceitar” ou “recusar”.';
      });
    }
    await _playVoicePromptBeep();
    if (!mounted ||
        _activeVoiceOfferId != offerId ||
        _pendingOffer?['offerId']?.toString() != offerId) {
      return;
    }
    final listening = await _offerVoiceAssistant.listenForCommand(
      onStatus: (status) {
        if (!mounted || _pendingOffer?['offerId']?.toString() != offerId) {
          return;
        }
        setState(() => _offerVoiceStatus = status);
        if (status.startsWith('Tempo de escuta encerrado') ||
            status.startsWith('Não foi possível ouvir') ||
            status.startsWith('Microfone indisponível') ||
            status.startsWith('Reconhecimento em português') ||
            status.startsWith('Comando de voz indisponível')) {
          _activeVoiceOfferId = null;
          _syncOfferSound();
        }
      },
      onCommand: (action) =>
          _respondToOffer(offerId, accept: action == DriverOfferAction.accept),
    );
    if (!listening &&
        mounted &&
        _activeVoiceOfferId == offerId &&
        _pendingOffer?['offerId']?.toString() == offerId) {
      _activeVoiceOfferId = null;
      _syncOfferSound();
    }
  }

  Future<void> _announceOfferViaTts(Map<String, dynamic> offer) async {
    final trip = Map<String, dynamic>.from(offer['service'] as Map? ?? {});
    final offerId = offer['offerId']?.toString() ?? '';

    double numValue(dynamic v) {
      if (v is num) return v.toDouble();
      if (v is String) {
        return double.tryParse(v.trim().replaceAll(',', '.')) ?? 0;
      }
      return 0;
    }

    double grossPrice = numValue(offer['price']);
    for (final key in [
      'finalAmount',
      'totalAmount',
      'baseFare',
      'suggestedPrice',
    ]) {
      if (grossPrice > 0) break;
      final fromTrip = numValue(trip[key]);
      if (fromTrip > 0) grossPrice = fromTrip;
    }
    if (grossPrice <= 0) {
      final oLat = numValue(trip['originLat']);
      final oLng = numValue(trip['originLng']);
      final dLat = numValue(trip['destLat']);
      final dLng = numValue(trip['destLng']);
      if (oLat != 0 && oLng != 0 && dLat != 0 && dLng != 0) {
        const earthKm = 6371.0;
        const rad = math.pi / 180;
        final dLa = (dLat - oLat) * rad;
        final dLo = (dLng - oLng) * rad;
        final a =
            math.sin(dLa / 2) * math.sin(dLa / 2) +
            math.cos(oLat * rad) *
                math.cos(dLat * rad) *
                math.sin(dLo / 2) *
                math.sin(dLo / 2);
        final km = 2 * earthKm * math.asin(math.sqrt(a));
        final cat = (trip['category'] ?? '').toString().toLowerCase();
        final mult = cat == 'moto' ? 0.85 : 1.0;
        grossPrice = math.max(8.0, (5.5 + km * 1.65) * mult);
      }
    }

    double? distanceToPassengerKm;
    if (_position != null) {
      final oLat = numValue(trip['originLat']);
      final oLng = numValue(trip['originLng']);
      if (oLat != 0 && oLng != 0) {
        distanceToPassengerKm = _haversineDistance(
          _position!.latitude,
          _position!.longitude,
          oLat,
          oLng,
        );
      }
    }

    double? tripDistanceKm;
    final oLat = numValue(trip['originLat']);
    final oLng = numValue(trip['originLng']);
    final dLat = numValue(trip['destLat']);
    final dLng = numValue(trip['destLng']);
    if (oLat != 0 && oLng != 0 && dLat != 0 && dLng != 0) {
      tripDistanceKm = _haversineDistance(oLat, oLng, dLat, dLng);
    }

    final announcement = RideOfferVoiceScripts.announcement(
      offerAmount: grossPrice,
      distanceToPickupKm: distanceToPassengerKm,
      tripDistanceKm: tripDistanceKm,
      pickupAddress: _tripAddress(trip['originAddress']),
    );
    await TtsService.instance.speakAndWait(announcement);
    AppLogger.info(
      'ProviderHome',
      'TTS anuncio oferta $offerId: $announcement',
    );
  }

  static const double _dropoffAnnounceRadiusM = 200;

  Future<void> _announceDropoffApproaching(
    Map<String, dynamic> activeTrip, {
    LatLng? positionOverride,
  }) async {
    if (!mounted) return;
    final serviceId = activeTrip['id']?.toString() ?? '';
    if (serviceId.isEmpty) return;
    if (activeTrip['status'] != 'IN_PROGRESS') return;
    if (_dropoffAnnouncedServiceIds.contains(serviceId)) return;
    final position = positionOverride ?? _position;
    if (position == null) return;
    final destLat = _numValue(activeTrip['destLat']);
    final destLng = _numValue(activeTrip['destLng']);
    if (destLat == 0 || destLng == 0) return;
    final distM =
        _haversineDistance(
          position.latitude,
          position.longitude,
          destLat,
          destLng,
        ) *
        1000.0;
    if (distM > _dropoffAnnounceRadiusM) return;
    _dropoffAnnouncedServiceIds.add(serviceId);
    final announcement = RideOfferVoiceScripts.dropoffApproaching();
    await TtsService.instance.speakAndWait(announcement);
    AppLogger.info(
      'ProviderHome',
      'TTS desembarque a ${distM.round()}m ($serviceId)',
    );
  }

  double _numValue(dynamic value) {
    if (value is num) return value.toDouble();
    if (value is String) {
      return double.tryParse(value.trim().replaceAll(',', '.')) ?? 0;
    }
    return 0;
  }

  void _expirePendingOffer(String offerId) {
    if (!mounted || _pendingOffer?['offerId']?.toString() != offerId) return;
    _offerExpiryTimer?.cancel();
    _offerExpiryTimer = null;
    _activeVoiceOfferId = null;
    if (_voiceModalOfferId == offerId) _voiceModalOfferId = null;
    _offerVoiceStatus = null;
    _offerVoiceStatusOfferId = null;
    unawaited(_offerVoiceAssistant.stop());
    unawaited(TtsService.instance.stop());
    _offerSoundOfferId = null;
    setState(() {
      _offers = _offers
          .where((offer) => offer['offerId']?.toString() != offerId)
          .toList();
    });
    unawaited(_stopOfferSound());
    unawaited(_refresh());
  }

  @override
  Widget build(BuildContext context) {
    if (widget.tab == 0 &&
        ApiConfig.requireDatabaseLayouts &&
        (_layoutLoading || !_layout.fromDatabase || _layout.blocks.isEmpty)) {
      return Scaffold(
        backgroundColor: BrandColors.background,
        body: Center(
          child: _layoutLoading
              ? const CircularProgressIndicator()
              : Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'O Radar do motorista exige um layout publicado no banco.',
                    ),
                    TextButton(
                      onPressed: _loadLayout,
                      child: const Text('Tentar novamente'),
                    ),
                  ],
                ),
        ),
      );
    }
    // As páginas secundárias usam AppBar; a tela inicial mantém os controles sobre o mapa.
    final usesProfileChrome = widget.tab == 1 || widget.tab == 3;
    final showAppBar =
        widget.tab != 0 && !usesProfileChrome && _pendingOffer == null;

    return Scaffold(
      backgroundColor: widget.tab == 0
          ? null
          : AppAppearance.providerBackground,
      resizeToAvoidBottomInset: widget.tab == 0 ? false : null,
      appBar: showAppBar
          ? AppBar(
              title: Text(
                _screenTitle ?? _titles[widget.tab],
                style: widget.tab == 3
                    ? const TextStyle(color: AppAppearance.paletteBlack)
                    : null,
              ),
              actions: [
                if (_activeTrip != null && widget.tab != 0)
                  IconButton(
                    tooltip: 'Voltar à corrida',
                    onPressed: () => context.go(_paths[0]),
                    icon: const Icon(Icons.navigation_rounded),
                  ),
                IconButton(
                  tooltip: 'Atualizar',
                  onPressed: _refreshing ? null : _refresh,
                  icon: const Icon(Icons.refresh),
                ),
                IconButton(
                  tooltip: 'Perfil',
                  onPressed: () =>
                      context.push('/provider/profile').then((_) => _refresh()),
                  icon: const Icon(Icons.person_outline),
                ),
              ],
            )
          : null,
      body: Stack(
        children: [
          _loading
              ? Center(child: ProviderHomeSkeleton())
              : (widget.tab == 0
                    ? _buildRadarMapView()
                    : RefreshIndicator(
                        onRefresh: widget.tab == 3
                            ? _refreshSettings
                            : widget.tab == 2
                            ? _refreshActivity
                            : widget.tab == 1
                            ? _refreshEarnings
                            : _refresh,
                        child: ScreenLayoutBody(
                          screenKey: switch (widget.tab) {
                            1 => 'provider_wallet',
                            2 => 'provider_activity',
                            3 => 'provider_settings',
                            _ => 'provider_home',
                          },
                          tokenProvider: () =>
                              context.read<AuthProvider>().token,
                          renderScreenTitle: false,
                          useChildForConfiguredLayout: usesProfileChrome,
                          onLayoutLoaded: (layout) {
                            final title = layout.screenTitle;
                            if (mounted &&
                                title != null &&
                                title != _screenTitle) {
                              setState(() => _screenTitle = title);
                            }
                          },
                          actions: {
                            'navigation.provider.home': (_) async =>
                                context.go('/provider/home'),
                            'provider.settings.open_profile': (_) async {
                              await _openPointSetup();
                            },
                            'provider.settings.toggle_availability': (_) =>
                                _setAvailable(!_available),
                            'auth.logout': (_) async {
                              final confirmed =
                                  await showLogoutConfirmationDialog(context);
                              if (confirmed != true || !context.mounted) return;
                              await context.read<AuthProvider>().logout();
                              if (context.mounted) context.go('/login');
                            },
                          },
                          child: ListTileTheme(
                            data: usesProfileChrome
                                ? const ListTileThemeData(
                                    textColor: AppAppearance.paletteBlack,
                                  )
                                : Theme.of(context).listTileTheme,
                            child: ListView(
                              padding: EdgeInsets.fromLTRB(
                                usesProfileChrome
                                    ? 16
                                    : AppAppearance.pageGutter(context),
                                widget.tab == 3
                                    ? 54
                                    : usesProfileChrome
                                    ? 10
                                    : 20,
                                usesProfileChrome
                                    ? 16
                                    : AppAppearance.pageGutter(context),
                                usesProfileChrome ? 18 : 20,
                              ),
                              physics: const AlwaysScrollableScrollPhysics(),
                              children: [
                                if (_error != null)
                                  _errorCard(_error!, _refresh),
                                if (_profile != null)
                                  ...switch (widget.tab) {
                                    1 => _wallet(),
                                    2 => _activity(),
                                    3 => _settings(),
                                    _ => const [],
                                  },
                              ],
                            ),
                          ),
                        ),
                      )),

          // Oferta em tela inteira para priorizar a decisão do motorista.
          // Desligar o bloco `offer_modal` no painel devolve a oferta para o
          // radar, em vez de cobrir a tela.
          if (_pendingOffer != null && _showOfferModal)
            Positioned.fill(
              child: Material(
                elevation: 16,
                clipBehavior: Clip.antiAlias,
                child: SizedBox.expand(
                  child: _showOfferModalOverlay(_pendingOffer!),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar:
          widget.tab == 0 &&
              (_activeTrip != null ||
                  _pendingOffer != null ||
                  _acceptedOffers.isNotEmpty)
          ? null
          : _floatingNavBar(),
    );
  }

  Widget _floatingNavBar() {
    return ProviderHomeBottomNav(
      selectedTab: widget.tab == 1 || widget.tab == 2 ? 3 : widget.tab,
      pointReady: _pointMenuReady,
      onHomeTap: () => context.go(_paths[0]),
      onSocialTap: () => context.go('/provider/social'),
      onProfileTap: () => context.go(_paths[3]),
      onChargeTap: _openPointCharge,
    );
  }

  Widget _errorCard(String text, VoidCallback retry) => Card(
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(text),
          TextButton(onPressed: retry, child: const Text('Tentar novamente')),
        ],
      ),
    ),
  );

  void _scheduleRadarPanelMeasurement() {
    if (_radarPanelMeasureQueued) return;
    _radarPanelMeasureQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _radarPanelMeasureQueued = false;
      if (!mounted) return;
      final renderObject = _radarBottomPanelKey.currentContext
          ?.findRenderObject();
      if (renderObject is! RenderBox || !renderObject.hasSize) return;
      final height = renderObject.size.height;
      if ((_radarBottomPanelHeight - height).abs() > 1) {
        setState(() => _radarBottomPanelHeight = height);
      }
    });
  }

  // Home (Radar) - Fullscreen Map with floating controls
  Widget _buildRadarMapView() {
    _scheduleRadarPanelMeasurement();
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final safeInsets = MediaQuery.viewPaddingOf(context);
    final availablePanelHeight =
        (MediaQuery.sizeOf(context).height - keyboardInset - 32)
            .clamp(0.0, double.infinity)
            .toDouble();
    final defaultPoint =
        _position ?? const LatLng(-5.526, -47.477); // Imperatriz MA default
    final banner = _blockOfType('banner');
    final activeTrip = _activeTrip;
    final isActiveTripMinimized =
        activeTrip != null && activeTrip['id'] == _minimizedActiveTripId;
    final isGuidedNavigationVisible = _guidedNavigationNativeOpen;
    final shouldFollowMap = shouldFollowProviderMap(
      isAvailable: _available,
      hasActiveTrip: activeTrip != null,
      manuallyMoved: _providerMapManuallyMoved,
    );
    final cameraFollowPosition = shouldFollowMap
        ? (_gpsAnimationTo ?? _position)
        : null;
    final double? cameraFollowHeading = shouldFollowMap
        ? providerRadarCameraHeading(
            hasActiveTrip: activeTrip != null,
            compassHeading: _deviceCompassHeading,
            position: _position,
            route: _route,
            gpsHeading: _gpsAnimationHeading,
            movementHeading: _gpsMotionHeading,
            simulatedHeading: _simulatingGps ? _simBearing : null,
          )
        : null;
    final currentPosition = _position;
    final routeMatch = currentPosition == null
        ? null
        : matchLocationToRoute(currentPosition, _route);
    final mapRotationDegrees =
        kDebugMode && activeTrip != null && !isGuidedNavigationVisible
        ? _readProviderMapRotationDegrees()
        : null;
    final expectedMapRotation = cameraFollowHeading == null
        ? null
        : mapRotationForHeading(cameraFollowHeading);
    final gpsHeading = _driverGpsDiagnostics.lastHeadingDegrees;
    final routeGpsHeadingDelta = routeMatch == null || gpsHeading == null
        ? null
        : shortestAngleDeltaDegrees(routeMatch.heading, gpsHeading);
    final cameraRotationDelta =
        mapRotationDegrees == null || expectedMapRotation == null
        ? null
        : shortestAngleDeltaDegrees(mapRotationDegrees, expectedMapRotation);
    final mapBottomPadding = activeTrip == null
        ? AppAppearance.spacing56
        : _radarBottomPanelHeight +
              (isActiveTripMinimized ? 36 : 16) +
              safeInsets.bottom +
              24;
    final mapControlsBottom = activeTrip == null
        ? _radarBottomPanelHeight + safeInsets.bottom + 16
        : mapBottomPadding + 8;

    return Stack(
      children: [
        // 1. Mapa ocupando 100% da tela de fundo
        Positioned(
          left: 0,
          top: 0,
          right: 0,
          bottom: isGuidedNavigationVisible ? mapBottomPadding : 0,
          child: isGuidedNavigationVisible
              ? DriverGuidedNavigationMapView(
                  key: ValueKey('guided-map-$_guidedNavigationServiceId'),
                )
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final cameraFollowPadding = activeTrip == null
                        ? EdgeInsets.fromLTRB(
                            40,
                            safeInsets.top + 64,
                            40,
                            mapBottomPadding,
                          )
                        : mapCameraFollowPaddingForPanel(
                            mapSize: Size(
                              constraints.maxWidth,
                              constraints.maxHeight,
                            ),
                            panelHeight: _radarBottomPanelHeight,
                            panelBottom:
                                keyboardInset +
                                (isActiveTripMinimized ? 36 : 16),
                          );

                    return OsmMap(
                      controller: _mapController,
                      initialCenter: defaultPoint,
                      initialZoom: homeMapZoom,
                      cameraFollowPosition: cameraFollowPosition,
                      cameraFollowHeading: cameraFollowHeading,
                      cameraFollowZoom: activeTrip == null
                          ? homeMapFollowZoom
                          : rideMapFollowZoom,
                      cameraFollowDuration: activeTrip == null
                          ? const Duration(milliseconds: 180)
                          : const Duration(milliseconds: 250),
                      cameraFollowPadding: cameraFollowPadding,
                      pitch: activeTrip == null
                          ? standardMapPitch
                          : rideMapFollowPitch,
                      myLocationEnabled: false,
                      myLocation: _position,
                      onUserInteraction: () {
                        if (shouldPauseProviderMapFollowOnGesture(
                              hasActiveTrip: activeTrip != null,
                            ) &&
                            !_providerMapManuallyMoved) {
                          setState(() => _providerMapManuallyMoved = true);
                        }
                      },
                      routePoints: const [],
                      extraPolylines: rideTrackingRoutePolylines(
                        toPassenger: _route,
                        passengerTrip: _passengerTripRoute,
                        completedRouteSegments: _completedRideRouteSegments,
                        showToPassenger:
                            _activeTrip != null &&
                            _activeTrip?['status'] != 'IN_PROGRESS',
                        showPassengerTrip: true,
                      ),
                      markers: [
                        if (_activeTrip != null) ..._tripMarkers(_activeTrip!),
                        if (_position != null)
                          _ownVehicleMarker(
                            _position!,
                            keepUpright: activeTrip != null,
                          ),
                      ],
                    );
                  },
                ),
        ),
        if (shouldShowDriverGpsMetricsPanel(
          isWeb: kIsWeb,
          isDebugMode: kDebugMode,
          hasActiveTrip: activeTrip != null,
          isGuidedNavigationVisible: isGuidedNavigationVisible,
        ))
          Positioned(
            top: 8,
            left: 12,
            right: 76,
            child: RideGpsDiagnosticsPanel(
              diagnostics: _driverGpsDiagnostics,
              webSocketConnected: _rideWs?.connected ?? false,
              now: DateTime.now().toUtc(),
              routeHeadingDegrees: routeMatch?.heading,
              mapRotationDegrees: mapRotationDegrees,
              targetRotationDegrees: expectedMapRotation,
              routeGpsHeadingDeltaDegrees: routeGpsHeadingDelta,
              cameraRotationDeltaDegrees: cameraRotationDelta,
            ),
          ),
        if (!isGuidedNavigationVisible)
          Positioned(
            right: 16,
            bottom: mapControlsBottom,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FloatingActionButton.small(
                  heroTag: 'provider_map_follow',
                  tooltip: _providerMapManuallyMoved
                      ? 'Voltar a acompanhar o mapa'
                      : 'Pausar acompanhamento do mapa',
                  onPressed: _toggleProviderMapFollow,
                  backgroundColor: _providerMapManuallyMoved
                      ? AppAppearance.paletteWhite
                      : BrandColors.primary,
                  foregroundColor: _providerMapManuallyMoved
                      ? BrandColors.primary
                      : AppAppearance.paletteWhite,
                  child: Icon(
                    _providerMapManuallyMoved
                        ? Icons.explore_off_rounded
                        : Icons.navigation_rounded,
                  ),
                ),
                const SizedBox(height: 8),
                FloatingActionButton.small(
                  heroTag: 'provider_map_recenter',
                  tooltip: activeTrip != null
                      ? 'Recentrar no motorista'
                      : 'Centralizar no motorista',
                  onPressed: _recenterProviderMap,
                  backgroundColor: AppAppearance.paletteWhite,
                  foregroundColor: BrandColors.primary,
                  child: const Icon(Icons.my_location_rounded),
                ),
              ],
            ),
          ),

        // 2. Ilha Dinâmica do motorista: substitui os controles dispersos.
        if (_activeTrip == null)
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Center(
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 280),
                    curve: Curves.easeOutBack,
                    width: _dynamicIslandExpanded ? 350 : 258,
                    height: _dynamicIslandExpanded ? 76 : 68,
                    decoration: BoxDecoration(
                      color: _topBarColor,
                      borderRadius: BorderRadius.circular(
                        AppAppearance.radiusSheet,
                      ),
                      border: _topBarBorder == null
                          ? null
                          : Border.all(color: _topBarBorder!, width: 1.5),
                      boxShadow: const [AppAppearance.componentShadow11],
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(
                        AppAppearance.radiusSheet,
                      ),
                      onTap: () {
                        // Fora de viagem o toque no card alterna a
                        // disponibilidade: é o atalho para ficar online.
                        if (_activeTrip == null) {
                          if (!_busy) _setAvailable(!_available);
                          return;
                        }
                        setState(
                          () =>
                              _dynamicIslandExpanded = !_dynamicIslandExpanded,
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 4,
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 58,
                              height: 58,
                              padding: const EdgeInsets.all(5),
                              decoration: const BoxDecoration(
                                color: AppAppearance.surface,
                                shape: BoxShape.circle,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text(
                                    'R\$',
                                    style: TextStyle(
                                      color: AppAppearance.paletteBlack,
                                      fontSize:
                                          AppAppearance.fontSizeMicroSmall,
                                      height: 1,
                                      fontWeight: AppAppearance.fontWeightBold,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      _todayEarnings
                                          .toStringAsFixed(2)
                                          .replaceAll('.', ','),
                                      style: const TextStyle(
                                        color: AppAppearance.paletteBlack,
                                        fontSize: AppAppearance.fontSizeSmall,
                                        height: 1,
                                        fontWeight:
                                            AppAppearance.fontWeightBlack,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _dynamicIslandExpanded
                                  ? Row(
                                      children: [
                                        Icon(
                                          _available
                                              ? Icons.toggle_on
                                              : Icons.toggle_off,
                                          color: _topBarForeground,
                                          size: 30,
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            _topBarLabel,
                                            style: TextStyle(
                                              color: _topBarForeground,
                                              fontWeight:
                                                  AppAppearance.fontWeightBlack,
                                            ),
                                          ),
                                        ),
                                        IconButton(
                                          tooltip: 'Alterar disponibilidade',
                                          onPressed: _busy
                                              ? null
                                              : () =>
                                                    _setAvailable(!_available),
                                          icon: Icon(
                                            Icons.swap_vert,
                                            color: _topBarForeground,
                                          ),
                                        ),
                                      ],
                                    )
                                  : Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Container(
                                              width: 9,
                                              height: 9,
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                color: _statusDotColor,
                                              ),
                                            ),
                                            const SizedBox(width: 7),
                                            Flexible(
                                              child: Text(
                                                _topBarLabel,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: _topBarForeground,
                                                  fontSize: AppAppearance
                                                      .fontSizeCaptionSmall,
                                                  fontWeight: AppAppearance
                                                      .fontWeightBlack,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        if (_rideCancellationNotice == null &&
            _activeTrip == null &&
            !_verificationStatusLoading &&
            (_verificationStatusError != null ||
                (_verificationStatus != null &&
                    _verificationStatus!.status != 'APPROVED' &&
                    _verificationStatus!.status != 'IN_REVIEW')))
          Positioned(
            top: safeInsets.top + 84,
            left: 16,
            right: 16,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.48,
              ),
              child: ProviderDocumentCompletionCard(
                status: _verificationStatus,
                errorMessage: _verificationStatusError,
                onContinue: _openProviderVerification,
                onRetry: _loadVerificationStatus,
              ),
            ),
          ),
        // 3. Controles gerais e resumo da corrida ativa no rodapé.
        if (_rideCancellationNotice == null)
          Positioned(
            left: 0,
            right: 0,
            bottom: keyboardInset + (isActiveTripMinimized ? 36 : 16),
            child: ConstrainedBox(
              key: _radarBottomPanelKey,
              constraints: BoxConstraints(
                maxHeight: _activeTrip != null
                    ? maximumRidePanelHeight(availablePanelHeight)
                    : availablePanelHeight *
                          (_acceptedOffers.isNotEmpty ? .62 : .42),
              ),
              child: SingleChildScrollView(
                reverse: true,
                padding: const EdgeInsets.only(top: 8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (_busy) const LinearProgressIndicator(),
                    if (banner != null && _blockVisible('banner')) ...[
                      LayoutBlocks.banner(context, banner),
                      const SizedBox(height: 8),
                    ],
                    if (_error != null) ...[
                      _errorCard(_error!, _refresh),
                      const SizedBox(height: 8),
                    ],
                    if (_profile?['vehicleType'] == null)
                      Card(
                        elevation: 6,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            AppAppearance.radiusCardSmall,
                          ),
                        ),
                        child: ListTile(
                          leading: const Icon(
                            Icons.directions_car,
                            color: AppAppearance.paletteAmber,
                          ),
                          title: const Text(
                            'Cadastre seu veículo',
                            style: TextStyle(
                              fontWeight: AppAppearance.fontWeightBold,
                            ),
                          ),
                          subtitle: const Text(
                            'Informe carro ou moto para receber chamadas.',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => context
                              .push('/provider/profile')
                              .then((_) => _refresh()),
                        ),
                      ),
                    if (_activeTrip != null) ...[
                      _activeTripTopPanel(_activeTrip!),
                    ] else if (_pendingOffer != null && !_showOfferModal) ...[
                      _pendingOfferRadarCard(_pendingOffer!),
                    ] else if (_acceptedOffers.isNotEmpty) ...[
                      ..._acceptedOffers.map(_tripCard),
                    ],
                  ],
                ),
              ),
            ),
          )
        else
          Positioned(
            left: 16,
            right: 16,
            bottom: keyboardInset + safeInsets.bottom + 16,
            child: ConstrainedBox(
              key: _radarBottomPanelKey,
              constraints: BoxConstraints(
                maxHeight: availablePanelHeight * .48,
              ),
              child: SingleChildScrollView(
                reverse: true,
                child: ProviderPassengerCancellationNotice(
                  isPassengerCancellationConfirmed:
                      _rideCancellationNotice!.isPassengerCancellationConfirmed,
                  isLoading: _rideCancellationNotice!.isLoading,
                  hasError: _rideCancellationNotice!.hasError,
                  isFreeCancellation: _rideCancellationNotice!.fee == 0,
                  amount: _rideCancellationNotice!.fee == null
                      ? null
                      : _money(_rideCancellationNotice!.fee!),
                  onRetry: () => unawaited(
                    _loadPassengerCancellationNotice(
                      _rideCancellationNotice!.serviceId,
                    ),
                  ),
                  onDismiss: () {
                    if (mounted) {
                      setState(() => _rideCancellationNotice = null);
                    }
                  },
                ),
              ),
            ),
          ),
      ],
    );
  }

  /// Resumo da oferta pendente exibida sobre o radar.
  Widget _offerVoiceStatusIndicator(String status, {required bool listening}) {
    final color = listening ? BrandColors.primary : BrandColors.muted;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: listening
            ? BrandColors.primary.withValues(alpha: 0.10)
            : BrandColors.surfaceHigh,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        border: Border.all(
          color: listening
              ? BrandColors.primary.withValues(alpha: 0.55)
              : BrandColors.surfaceHigh,
          width: listening ? 2 : 1,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOut,
            width: listening ? 72 : 56,
            height: listening ? 72 : 56,
            decoration: BoxDecoration(
              color: listening ? BrandColors.primary : BrandColors.surfaceHigh,
              shape: BoxShape.circle,
              border: listening
                  ? Border.all(
                      color: BrandColors.primary.withValues(alpha: 0.25),
                      width: 8,
                    )
                  : null,
              boxShadow: listening
                  ? const [AppAppearance.componentShadow19]
                  : null,
            ),
            alignment: Alignment.center,
            child: Icon(
              listening ? Icons.mic_rounded : Icons.record_voice_over_rounded,
              color: listening
                  ? AppAppearance.paletteWhite
                  : BrandColors.primary,
              size: listening ? 38 : 30,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            status,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: AppAppearance.fontSizeSmall,
              fontWeight: listening
                  ? AppAppearance.fontWeightExtraBold
                  : AppAppearance.fontWeightMedium,
              color: listening ? color : BrandColors.ink,
            ),
          ),
        ],
      ),
    );
  }

  Widget _pendingOfferRadarCard(Map<String, dynamic> offer) {
    final service = Map<String, dynamic>.from(offer['service'] as Map);
    final amount =
        num.tryParse(
          '${offer['price'] ?? service['finalAmount'] ?? service['suggestedPrice'] ?? 0}',
        ) ??
        0;
    final offerId = offer['offerId']?.toString() ?? '';
    return SoftCard(
      padding: const EdgeInsets.all(AppAppearance.spacing16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.radar, color: BrandColors.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Nova corrida',
                  style: TextStyle(
                    fontWeight: AppAppearance.fontWeightExtraBold,
                  ),
                ),
              ),
              Text(
                _money(amount),
                style: const TextStyle(
                  fontWeight: AppAppearance.fontWeightBlack,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${_tripAddress(service['originAddress']) == '' ? 'Origem' : _tripAddress(service['originAddress'])} '
            '→ ${_tripAddress(service['destAddress']) == '' ? 'Destino não informado' : _tripAddress(service['destAddress'])}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: AppAppearance.fontSizeSmall),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _respondToOffer(offerId, accept: false),
                    child: const Text('Recusar'),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: _criticalSwipe(
                    key: ValueKey('radar-accept-$offerId'),
                    label: 'Deslize para aceitar',
                    onConfirmed: () => _respondToOffer(offerId, accept: true),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _showOfferModalOverlay(Map<String, dynamic> offer) {
    final offerId = offer['offerId']?.toString() ?? '';
    // Server-Driven UI: proporções e visibilidade do modal vêm do bloco
    // `offer_modal`. Sem bloco (ou chave ausente) vale o layout atual.
    final modal = _blockOfType('offer_modal');
    int modalInt(String key, int fallback) {
      final value = modal?.props[key];
      if (value is num && value.toInt() == value) return value.toInt();
      if (value is String) return int.tryParse(value) ?? fallback;
      return fallback;
    }

    final cardAtTop = modal?.props['cardAtTop'] == true;
    final declineWidth = modalInt(
      'declineWidth',
      110,
    ).clamp(60, 200).toDouble();
    final buttonHeight = modalInt('buttonHeight', 64).clamp(64, 80).toDouble();
    final showFareCard = modal?.props['showFareCard'] != false;
    final showFinancialSummary = modal?.props['showFinancialSummary'] != false;

    final trip = Map<String, dynamic>.from(offer['service'] as Map);
    // Valor da corrida: oferta (despacho) > finalAmount/baseFare/suggestedPrice do
    // serviço > cálculo local (haversine + mesma tarifa do backend). Corridas
    // antigas criadas antes do cálculo no servidor podem vir com preço 0.
    double numValue(dynamic v) {
      if (v is num) return v.toDouble();
      if (v is String) {
        return double.tryParse(v.trim().replaceAll(',', '.')) ?? 0;
      }
      return 0;
    }

    double fallbackFare() {
      final oLat = numValue(trip['originLat']);
      final oLng = numValue(trip['originLng']);
      final dLat = numValue(trip['destLat']);
      final dLng = numValue(trip['destLng']);
      if (oLat == 0 || oLng == 0 || dLat == 0 || dLng == 0) return 0;
      const earthKm = 6371.0;
      const rad = 3.141592653589793 / 180;
      final dLa = (dLat - oLat) * rad;
      final dLo = (dLng - oLng) * rad;
      final a =
          math.sin(dLa / 2) * math.sin(dLa / 2) +
          math.cos(oLat * rad) *
              math.cos(dLat * rad) *
              math.sin(dLo / 2) *
              math.sin(dLo / 2);
      final km = 2 * earthKm * math.asin(math.sqrt(a));
      final cat = (trip['category'] ?? '').toString().toLowerCase();
      final mult = cat == 'moto' ? 0.85 : 1.0;
      return math.max(8.0, (5.5 + km * 1.65) * mult);
    }

    var grossPrice = numValue(offer['price']);
    for (final key in [
      'finalAmount',
      'totalAmount',
      'baseFare',
      'suggestedPrice',
    ]) {
      if (grossPrice > 0) break;
      final fromTrip = numValue(trip[key]);
      if (fromTrip > 0) grossPrice = fromTrip;
    }
    if (grossPrice <= 0) grossPrice = fallbackFare();
    final netEarnings = grossPrice - (grossPrice * 0.025);

    final originLat = (trip['originLat'] as num).toDouble();
    final originLng = (trip['originLng'] as num).toDouble();
    final destLat = trip['destLat'] != null
        ? (trip['destLat'] as num).toDouble()
        : null;
    final destLng = trip['destLng'] != null
        ? (trip['destLng'] as num).toDouble()
        : null;
    final originPoint = LatLng(originLat, originLng);
    final destPoint = destLat != null && destLng != null
        ? LatLng(destLat, destLng)
        : null;

    final offerRoutesCurrent = _offerRoutesLoaded == offerId;
    final routedPickupDistanceKm = offerRoutesCurrent
        ? distanceAlongRouteMeters(_offerRouteToPassenger)?.toDouble()
        : null;
    final routedTripDistanceKm = offerRoutesCurrent
        ? distanceAlongRouteMeters(_offerRouteTrip)?.toDouble()
        : null;
    final distanceToPassengerKm = _position != null
        ? (routedPickupDistanceKm != null
              ? routedPickupDistanceKm / 1000
              : _haversineDistance(
                  _position!.latitude,
                  _position!.longitude,
                  originLat,
                  originLng,
                ))
        : null;

    final tripDistanceKm = (destLat != null && destLng != null)
        ? (routedTripDistanceKm != null
              ? routedTripDistanceKm / 1000
              : _haversineDistance(originLat, originLng, destLat, destLng))
        : null;

    final vehicleType =
        (_profile?['vehicleType'] as String?)?.toLowerCase() ?? 'carro';
    final pickupEtaMinutes = estimatePickupArrivalMinutes(
      distanceKm: distanceToPassengerKm,
      speedKmh: null,
      isMoto: vehicleType.contains('moto'),
    );
    final tripEtaMinutes = estimateRideLegMinutes(tripDistanceKm);
    final estimatedTotalMinutes =
        pickupEtaMinutes != null && tripEtaMinutes != null
        ? pickupEtaMinutes + tripEtaMinutes
        : null;
    final totalDeslocamentoKm =
        distanceToPassengerKm != null && tripDistanceKm != null
        ? distanceToPassengerKm + tripDistanceKm
        : null;
    final netPerKm = totalDeslocamentoKm != null && totalDeslocamentoKm > 0
        ? netEarnings / totalDeslocamentoKm
        : null;
    final netPerHour =
        estimatedTotalMinutes != null && estimatedTotalMinutes > 0
        ? netEarnings * 60 / estimatedTotalMinutes
        : null;

    // Mapa da oferta: rota até o passageiro (preto) e da viagem (verde).
    final offerMap = OsmMap(
      controller: _offerMapController,
      initialCenter: originPoint,
      initialZoom: homeMapZoom,
      fitPoints: [originPoint, ?destPoint],
      myLocationEnabled: false,
      myLocation: _position,
      extraPolylines: rideTrackingRoutePolylines(
        toPassenger: _offerRouteToPassenger,
        passengerTrip: _offerRouteTrip,
      ),
      markers: [
        if (_position != null) _ownVehicleMarker(_position!),
        homeMapPickupDot(
          point: originPoint,
          semanticLabel: 'Embarque do passageiro',
        ),
        if (destPoint != null)
          homeMapDropoffDot(
            point: destPoint,
            semanticLabel: 'Desembarque do passageiro',
          ),
      ],
    );

    // Painel Detalhado de Valores e Métrica
    final offerCardContent = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          fit: FlexFit.loose,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Valor da corrida em destaque no topo do modal
                if (showFareCard)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: BrandColors.primary,
                      borderRadius: BorderRadius.circular(
                        AppAppearance.radiusCardSmall,
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'VALOR DA CORRIDA',
                              style: TextStyle(
                                fontSize: AppAppearance.fontSizeCaptionSmall,
                                fontWeight: AppAppearance.fontWeightExtraBold,
                                letterSpacing: AppAppearance.letterSpacing1_1,
                                color: AppAppearance.paletteWhite,
                              ),
                            ),
                            Text(
                              'Total pago pelo passageiro',
                              style: TextStyle(
                                fontSize: AppAppearance.fontSizeCaptionSmall,
                                color: AppAppearance.paletteWhite70,
                              ),
                            ),
                          ],
                        ),
                        Text(
                          _money(grossPrice),
                          style: const TextStyle(
                            fontSize: AppAppearance.fontSizeDisplayLarge,
                            fontWeight: AppAppearance.fontWeightBlack,
                            color: AppAppearance.paletteWhite,
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),
                if (_offerVoiceStatusOfferId == offerId &&
                    _offerVoiceStatus != null)
                  _offerVoiceStatusIndicator(
                    _offerVoiceStatus!,
                    listening: _offerVoiceStatus!.startsWith('Ouvindo'),
                  ),
                if (_offerVoiceStatusOfferId == offerId &&
                    _offerVoiceStatus != null)
                  const SizedBox(height: 10),
                // Resumo Financeiro
                if (showFinancialSummary)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: BrandColors.surfaceHigh,
                      borderRadius: BorderRadius.circular(
                        AppAppearance.radiusCardSmall,
                      ),
                      border: Border.all(color: BrandColors.surfaceHigh),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Ganhos Líquidos',
                              style: TextStyle(
                                fontSize: AppAppearance.fontSizeCaption,
                                color: AppAppearance.paletteGrey,
                              ),
                            ),
                            Text(
                              _money(netEarnings),
                              style: const TextStyle(
                                fontSize: AppAppearance.fontSizeDisplaySmall,
                                fontWeight: AppAppearance.fontWeightBold,
                                color: BrandColors.primary,
                              ),
                            ),
                          ],
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text(
                                  'R\$/km',
                                  style: TextStyle(
                                    fontSize:
                                        AppAppearance.fontSizeCaptionSmall,
                                    color: BrandColors.muted,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  netPerKm == null ? '—' : _money(netPerKm),
                                  style: const TextStyle(
                                    fontSize: AppAppearance.fontSizeBody,
                                    fontWeight:
                                        AppAppearance.fontWeightExtraBold,
                                    color: AppAppearance.paletteGreen,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Text(
                                  'R\$/hora',
                                  style: TextStyle(
                                    fontSize:
                                        AppAppearance.fontSizeCaptionSmall,
                                    color: BrandColors.muted,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  netPerHour == null ? '—' : _money(netPerHour),
                                  style: const TextStyle(
                                    fontSize: AppAppearance.fontSizeSmall,
                                    fontWeight: AppAppearance.fontWeightBold,
                                    color: BrandColors.primary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 10),

                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: BrandColors.surfaceHigh,
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusCardSmall,
                    ),
                  ),
                  child: Column(
                    children: [
                      _offerRouteLeg(
                        icon: Icons.navigation_rounded,
                        color: BrandColors.primary,
                        title: 'Endereço de embarque não informado',
                        distanceKm: distanceToPassengerKm,
                        durationMinutes: pickupEtaMinutes,
                        address: _tripAddress(trip['originAddress']),
                        addressAsTitle: true,
                      ),
                      const Padding(
                        padding: EdgeInsets.only(left: 30),
                        child: Divider(height: 20),
                      ),
                      _offerRouteLeg(
                        icon: Icons.flag_rounded,
                        color: AppAppearance.appRed,
                        title: 'Destino não informado',
                        distanceKm: tripDistanceKm,
                        durationMinutes: tripEtaMinutes,
                        address: _tripAddress(trip['destAddress']).isEmpty
                            ? 'Destino não informado'
                            : _tripAddress(trip['destAddress']),
                        addressAsTitle: true,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
        // O padding inferior soma o inset da barra de navegacao do sistema
        // (gestos/3 botoes): sem isso os botoes ficam sob a barra.
        Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            4,
            16,
            12 + MediaQuery.paddingOf(context).bottom,
          ),
          child: Row(
            children: [
              SizedBox(
                width: declineWidth,
                height: buttonHeight,
                child: OutlinedButton(
                  onPressed: _busy
                      ? null
                      : () => _respondToOffer(offerId, accept: false),
                  style: AppAppearance.outlinedButtonStyle(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    foregroundColor: AppAppearance.appRed,
                    side: BorderSide(color: AppAppearance.appRed),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        AppAppearance.radiusCardSmall,
                      ),
                    ),
                  ),
                  child: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Recusar',
                      style: TextStyle(
                        fontWeight: AppAppearance.fontWeightBold,
                        fontSize: AppAppearance.fontSizeBodyCompact,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: SizedBox(
                  height: buttonHeight,
                  child: _criticalSwipe(
                    key: ValueKey('modal-accept-$offerId'),
                    label: 'Deslize para aceitar',
                    onConfirmed: () => _respondToOffer(offerId, accept: true),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final offerCard = ConstrainedBox(
          constraints: BoxConstraints(maxHeight: constraints.maxHeight * .76),
          child: offerCardContent,
        );
        return Container(
          color: Theme.of(context).scaffoldBackgroundColor,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (cardAtTop) ...[
                offerCard,
                Expanded(child: offerMap),
              ] else ...[
                Expanded(child: offerMap),
                offerCard,
              ],
            ],
          ),
        );
      },
    );
  }

  List<Marker> _tripMarkers(Map<String, dynamic> trip) {
    final durationS = trip['durationS'];
    int? travelMinutes;
    if (durationS != null) {
      travelMinutes = (durationS as num).toInt() ~/ 60;
    }
    final travelTime = travelMinutes != null ? '$travelMinutes min' : null;
    final fareValue = trip['price'] ?? trip['fareAmount'];
    final fare = fareValue != null ? _money(fareValue) : null;
    return [
      homeMapOriginCard(
        point:
            _passengerPosition ??
            LatLng(
              (trip['originLat'] as num).toDouble(),
              (trip['originLng'] as num).toDouble(),
            ),
        semanticLabel: 'Origem',
      ),
      if (trip['destLat'] != null && trip['destLng'] != null)
        homeMapDestinationCard(
          point: LatLng(
            (trip['destLat'] as num).toDouble(),
            (trip['destLng'] as num).toDouble(),
          ),
          semanticLabel: 'Destino',
          travelTime: travelTime,
          fare: fare,
        ),
    ];
  }

  Widget _activeTripPaymentRow(
    Map<String, dynamic> trip,
    double passengerFare,
  ) {
    final paymentMethod = trip['paymentMethod'] as String? ?? 'CASH';
    final pointTender = trip['pointTender'] as String? ?? 'PIX';

    return Row(
      key: const ValueKey('driver-active-trip-payment-row'),
      children: [
        Expanded(
          flex: 3,
          child: Text(
            passengerFare > 0
                ? 'Valor ${_money(passengerFare)}'
                : 'Valor a confirmar',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppAppearance.paletteGreen,
              fontSize: AppAppearance.fontSizeBodyLarge,
              fontWeight: AppAppearance.fontWeightBlack,
            ),
          ),
        ),
        const SizedBox(width: AppAppearance.spacing8),
        Expanded(
          flex: 2,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              RemoteAssetImage(
                assetPath: PaymentMethodInfo.iconAssetPathFor(paymentMethod),
                width: 32,
                height: 32,
                fit: BoxFit.contain,
              ),
              const SizedBox(width: AppAppearance.spacing6),
              Flexible(
                child: Text(
                  PaymentMethodInfo.compactLabelFor(
                    paymentMethod,
                    pointTender: pointTender,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                    color: BrandColors.ink,
                    fontSize: AppAppearance.fontSizeSmall,
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _tripCard(Map<String, dynamic> offer) {
    final trip = Map<String, dynamic>.from(offer['service'] as Map);
    final status = trip['status'];
    if (const [
      'ACCEPTED',
      'MISSED_PICKUP',
      'ARRIVED',
      'IN_PROGRESS',
    ].contains(status)) {
      return const SizedBox.shrink();
    }
    final toPickup = status == 'ACCEPTED' || status == 'MISSED_PICKUP';
    final pending = offer['status'] == 'PENDING';
    final offerId = offer['offerId']?.toString() ?? '';
    final next = switch (status) {
      'ACCEPTED' => 'ARRIVED',
      'MISSED_PICKUP' => 'ARRIVED',
      'ARRIVED' => 'IN_PROGRESS',
      'IN_PROGRESS' => 'COMPLETED',
      _ => null,
    };
    final label = switch (status) {
      'ACCEPTED' => 'Cheguei na origem',
      'MISSED_PICKUP' => 'Voltei ao ponto de embarque',
      'ARRIVED' => 'Iniciar viagem',
      'IN_PROGRESS' => 'Finalizar viagem',
      _ => '',
    };

    // Cálculos detalhados Uber/99
    final grossPrice = (num.tryParse('${offer['price']}') ?? 0).toDouble();

    // Distâncias
    final originLat = (trip['originLat'] as num).toDouble();
    final originLng = (trip['originLng'] as num).toDouble();
    final destLat = trip['destLat'] != null
        ? (trip['destLat'] as num).toDouble()
        : null;
    final destLng = trip['destLng'] != null
        ? (trip['destLng'] as num).toDouble()
        : null;

    final distanceToPassengerKm = _position != null
        ? _haversineDistance(
            _position!.latitude,
            _position!.longitude,
            originLat,
            originLng,
          )
        : null;

    final tripDistanceKm = (destLat != null && destLng != null)
        ? _haversineDistance(originLat, originLng, destLat, destLng)
        : null;

    final pricePerKm = (tripDistanceKm != null && tripDistanceKm > 0)
        ? (grossPrice / tripDistanceKm)
        : null;

    final estimatedDurationMin = (tripDistanceKm != null)
        ? (tripDistanceKm / 30.0) * 60.0
        : null;
    final pickupReady =
        distanceToPassengerKm != null &&
        distanceToPassengerKm <= _pickupArrivalRadiusKm;
    final canAdvance = !toPickup || pickupReady;
    final paymentMethod = trip['paymentMethod'] as String? ?? 'CASH';
    final paymentPending = trip['paymentStatus'] != 'PAID';
    final cancellationProposal = trip['cancellationProposal'];
    final isEarlyDropoffReceiptPending =
        cancellationProposal is Map &&
        cancellationProposal['requestType'] == 'EARLY_DROPOFF' &&
        cancellationProposal['status'] == 'DRIVER_RECEIPT_PENDING';
    final cashReceipt = _cashPaymentReceipts[trip['id']?.toString()];
    final driverCollectsPayment = const {
      'CASH',
      'DIRECT',
    }.contains(paymentMethod);
    final pointCollectsPayment = paymentMethod == 'MERCADOPAGO_POINT';
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: SoftCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  pending ? 'Nova solicitação' : _status(status),
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Resumo financeiro transparente estilo Uber/99
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppAppearance.surface,
                borderRadius: BorderRadius.circular(
                  AppAppearance.radiusCardSmall,
                ),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Valor da corrida:',
                        style: TextStyle(
                          fontSize: AppAppearance.fontSizeSmall,
                          color: BrandColors.ink,
                        ),
                      ),
                      Text(
                        _money(grossPrice),
                        style: const TextStyle(
                          color: BrandColors.ink,
                          fontWeight: AppAppearance.fontWeightBold,
                          fontSize: AppAppearance.fontSizeBodyCompact,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            PaymentMethodInfo(
              method: paymentMethod,
              pointTender: trip['pointTender'] as String? ?? 'PIX',
            ),
            if (status == 'COMPLETED' && !paymentPending) ...[
              const SizedBox(height: AppAppearance.spacing8),
              RidePaymentConfirmationCard(
                key: ValueKey('ride-payment-confirmation-${trip['id']}'),
                fare: _tripFare(trip),
                paymentMethod: paymentMethod,
                pointTender: trip['pointTender'] as String? ?? 'PIX',
                cashTendered: cashReceipt?['cashTendered'],
                changeDue: cashReceipt?['changeDue'],
              ),
            ],
            const SizedBox(height: 14),

            // Métricas de Rota e Distância
            Row(
              children: [
                if (distanceToPassengerKm != null)
                  Expanded(
                    child: _metricChip(
                      icon: Icons.navigation_outlined,
                      label: 'Até o passageiro',
                      value: '${distanceToPassengerKm.toStringAsFixed(1)} km',
                    ),
                  ),
                if (tripDistanceKm != null) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: _metricChip(
                      icon: Icons.route,
                      label: 'Percurso total',
                      value: '${tripDistanceKm.toStringAsFixed(1)} km',
                    ),
                  ),
                ],
              ],
            ),
            if (pricePerKm != null || estimatedDurationMin != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  if (pricePerKm != null)
                    Expanded(
                      child: _metricChip(
                        icon: Icons.attach_money,
                        label: 'Preço real por km',
                        value: 'R\$ ${pricePerKm.toStringAsFixed(2)}/km',
                      ),
                    ),
                  if (estimatedDurationMin != null) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: _metricChip(
                        icon: Icons.access_time,
                        label: 'Tempo estimado',
                        value: '~${estimatedDurationMin.ceil()} min',
                      ),
                    ),
                  ],
                ],
              ),
            ],
            const SizedBox(height: 14),

            // Origem e Destino
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.circle, color: BrandColors.positive, size: 14),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Origem: ${_tripAddress(trip['originAddress'])}',
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeSmall,
                      fontWeight: AppAppearance.fontWeightMedium,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.location_on,
                  color: AppAppearance.appRed,
                  size: 16,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Destino: ${_tripAddress(trip['destAddress']).isEmpty ? 'Não informado' : _tripAddress(trip['destAddress'])}',
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeSmall,
                      fontWeight: AppAppearance.fontWeightMedium,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),

            if (status == 'ARRIVED') ...[
              _waitingDriverPanel(trip),
              const SizedBox(height: 14),
            ],

            if (trip['client'] is Map) ...[
              _passengerPanel(
                Map<String, dynamic>.from(trip['client'] as Map),
                serviceId: trip['id'] as String?,
                showChatPreview: false,
              ),
              const SizedBox(height: 14),
            ],

            if (status == 'COMPLETED' &&
                paymentPending &&
                !driverCollectsPayment &&
                !pointCollectsPayment)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: BrandColors.surfaceHigh,
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusMedium,
                  ),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.pending_actions, color: BrandColors.ink),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Pagamento pendente. Peça ajuda ao suporte para regularizar esta corrida.',
                        style: TextStyle(
                          color: BrandColors.ink,
                          fontSize: AppAppearance.fontSizeSmall,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (status == 'COMPLETED' &&
                paymentPending &&
                !driverCollectsPayment &&
                !pointCollectsPayment)
              const SizedBox(height: 14),
            if (status == 'COMPLETED' &&
                paymentPending &&
                paymentMethod == 'MERCADOPAGO_POINT')
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.point_of_sale_rounded),
                title: Text(
                  trip['paymentStatus'] == 'FAILED'
                      ? 'Cobrança Point não concluída'
                      : 'Pagamento Point pendente',
                ),
                subtitle: const Text(
                  'Confira o status na maquininha antes de registrar outro pagamento.',
                ),
              ),

            if (pending)
              _criticalSwipe(
                key: ValueKey('trip-card-accept-$offerId'),
                label: 'Deslize para aceitar',
                onConfirmed: () => _respondToOffer(offerId, accept: true),
              ),
            if (next != null) ...[
              if (toPickup && !pickupReady)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    distanceToPassengerKm == null
                        ? _locationError ??
                              'Aguardando localização GPS para confirmar a chegada.'
                        : 'A confirmação de chegada aparece quando você estiver a até 80 m da origem.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeCaption,
                      color: AppAppearance.paletteBlack54,
                    ),
                  ),
                ),
              if (toPickup &&
                  !pickupReady &&
                  distanceToPassengerKm == null &&
                  _arrivalErrorServiceId != trip['id'])
                _arrivalGpsRefreshAction(),
              if (_arrivalErrorServiceId == trip['id'] && _arrivalError != null)
                _arrivalRecoveryAction(trip),
              if (kDebugMode && status != 'ARRIVED')
                OutlinedButton.icon(
                  onPressed: _simulatingGps
                      ? null
                      : () {
                          final toPassenger = toPickup;
                          _startGpsSimulation(
                            toPassenger ? originLat : (destLat ?? originLat),
                            toPassenger ? originLng : (destLng ?? originLng),
                            trip['id'] as String,
                            next,
                          );
                        },
                  icon: Icon(
                    _simulatingGps
                        ? Icons.directions_run_rounded
                        : Icons.navigation_rounded,
                  ),
                  label: Text(
                    _simulatingGps
                        ? 'Simulando movimento GPS...'
                        : status == 'ACCEPTED'
                        ? 'Simular até o passageiro'
                        : 'Simular até o destino',
                  ),
                  style: AppAppearance.outlinedButtonStyle(
                    minimumSize: const Size.fromHeight(46),
                    foregroundColor: AppAppearance.materialBlue.shade800,
                    side: BorderSide(
                      color: AppAppearance.materialBlue.shade300,
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              if (status == 'IN_PROGRESS' &&
                  paymentPending &&
                  driverCollectsPayment &&
                  !isEarlyDropoffReceiptPending)
                _criticalSwipe(
                  key: ValueKey('confirm-payment-${trip['id']}'),
                  label: 'Deslize após receber o pagamento',
                  onConfirmed: () =>
                      unawaited(_collectRidePayment(trip, paymentMethod)),
                )
              else if (canAdvance)
                if (status == 'ARRIVED')
                  _startTripPinEntry(trip)
                else
                  _criticalSwipe(
                    key: ValueKey('trip-card-step-${trip['id']}-$next'),
                    label: paymentPending && paymentMethod == 'CARD'
                        ? 'Deslize para confirmar pagamento'
                        : 'Deslize para ${label.toLowerCase()}',
                    onConfirmed: () => _advanceActiveTrip(trip),
                  ),
              if ([
                'ACCEPTED',
                'MISSED_PICKUP',
                'ARRIVED',
                'IN_PROGRESS',
              ].contains(status)) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _busy ? null : () => _showDriverCancelDialog(trip),
                  icon: const Icon(Icons.cancel_outlined),
                  label: const Text('Cancelar viagem'),
                  style: AppAppearance.outlinedButtonStyle(
                    minimumSize: const Size.fromHeight(46),
                    foregroundColor: AppAppearance.appRed,
                    side: BorderSide(color: AppAppearance.appRed),
                  ),
                ),
              ],
            ],
            if (status == 'COMPLETED' &&
                paymentPending &&
                driverCollectsPayment &&
                !isEarlyDropoffReceiptPending)
              _criticalSwipe(
                key: ValueKey('confirm-payment-${trip['id']}'),
                label: 'Deslize após receber o pagamento',
                onConfirmed: () =>
                    unawaited(_collectRidePayment(trip, paymentMethod)),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDriverCancelDialog(Map<String, dynamic> trip) async {
    final tripId = trip['id'] as String;
    final isInProgress = trip['status'] == 'IN_PROGRESS';
    String selectedReason = 'Problema mecânico / Pneu furado';
    final customCtrl = TextEditingController();

    final result = await showAppFullscreenModal<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Row(
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                color: AppAppearance.appRed,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  isInProgress ? 'Solicitar encerramento' : 'Cancelar Viagem',
                ),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                isInProgress
                    ? 'Explique ao passageiro por que precisa encerrar a viagem. Ele decidirá se aceita.'
                    : 'Selecione o motivo do cancelamento:',
                style: TextStyle(
                  fontWeight: AppAppearance.fontWeightSemiBold,
                  fontSize: AppAppearance.fontSizeSmall,
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: selectedReason,
                isExpanded: true,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                ),
                items: const [
                  DropdownMenuItem(
                    value: 'Problema mecânico / Pneu furado',
                    child: Text('Problema mecânico / Pneu furado'),
                  ),
                  DropdownMenuItem(
                    value: 'Passageiro ausente / Não localizado',
                    child: Text('Passageiro ausente / Não localizado'),
                  ),
                  DropdownMenuItem(
                    value: 'Trânsito intenso / Impossibilitado',
                    child: Text('Trânsito intenso / Impossibilitado'),
                  ),
                  DropdownMenuItem(
                    value: 'Emergência pessoal',
                    child: Text('Emergência pessoal'),
                  ),
                  DropdownMenuItem(
                    value: 'Outro motivo',
                    child: Text('Outro motivo'),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setDialogState(() => selectedReason = val);
                },
              ),
              if (selectedReason == 'Outro motivo') ...[
                const SizedBox(height: 10),
                TextField(
                  controller: customCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Descreva o motivo',
                    border: OutlineInputBorder(),
                  ),
                  maxLength: 300,
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Voltar'),
            ),
            FilledButton(
              style: AppAppearance.filledButtonStyle(
                backgroundColor: AppAppearance.appRed,
              ),
              onPressed: () {
                final finalReason = selectedReason == 'Outro motivo'
                    ? (customCtrl.text.trim().isNotEmpty
                          ? customCtrl.text.trim()
                          : 'Outro motivo')
                    : selectedReason;
                Navigator.pop(ctx, finalReason);
              },
              child: Text(
                isInProgress ? 'Enviar proposta' : 'Confirmar Cancelamento',
              ),
            ),
          ],
        ),
      ),
    );

    if (result == null || !mounted) return;
    await _action(() async {
      final isConfirmedNoShow =
          trip['status'] == 'ARRIVED' &&
          result == 'Passageiro ausente / Não localizado';
      final isRequeued =
          !isConfirmedNoShow &&
          ['ACCEPTED', 'MISSED_PICKUP', 'ARRIVED'].contains(trip['status']);
      if (isConfirmedNoShow) {
        await _api.request('POST', '/services/$tripId/no-show', {});
      } else if (isInProgress) {
        await _api.request('POST', '/services/$tripId/cancellation-proposals', {
          'reason': result,
        });
      } else {
        await _api.request('POST', '/services/$tripId/status', {
          'status': 'CANCELLED',
          'reason': result,
        });
      }
      if (mounted) {
        final message = isConfirmedNoShow
            ? 'Ausência registrada. Buscando outro motorista para o passageiro.'
            : isInProgress
            ? 'Proposta enviada. A viagem continua até o passageiro responder.'
            : 'Corrida cancelada.';
        if (!isRequeued) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(message),
              backgroundColor: isInProgress
                  ? AppAppearance.paletteOrange
                  : null,
            ),
          );
        }
        _refresh();
      }
    });
  }

  Widget _rideCancellationProposalPanel(Map<String, dynamic> trip) {
    final rawProposal = trip['cancellationProposal'];
    if (rawProposal is! Map) return const SizedBox.shrink();
    final proposal = Map<String, dynamic>.from(rawProposal);
    final status = proposal['status'] as String? ?? '';
    final proposalId = proposal['id'] as String?;
    final serviceId = trip['id'] as String?;
    final amountCents = (proposal['amountCents'] as num?)?.toInt() ?? 0;
    final amount = amountCents / 100;
    final requestType = proposal['requestType'] as String? ?? '';
    final isCashReturnPending = status == 'CASH_RETURN_PENDING';
    final isEarlyDropoff = requestType == 'EARLY_DROPOFF';
    final hideEarlyDropoffDetails =
        status == 'PROVIDER_APPROVAL_PENDING' && isEarlyDropoff;
    final message = switch (status) {
      'PROVIDER_APPROVAL_PENDING' =>
        'O passageiro pediu para desembarcar antes do destino. Aceite ou recuse; se aceitar, será cobrada a tarifa integral.',
      'FARE_CONFIRMATION_PENDING' =>
        'Aguardando o passageiro confirmar a tarifa integral de R\$ ${amount.toStringAsFixed(2)}.',
      'DRIVER_RECEIPT_PENDING' =>
        'O passageiro confirmou a tarifa. Receba R\$ ${amount.toStringAsFixed(2)} e confirme o recebimento no aplicativo.',
      'GATEWAY_PAYMENT_PENDING' =>
        'O passageiro confirmou a tarifa integral. Aguardando a confirmação do meio de pagamento.',
      'PENDING' =>
        'Aguardando a decisão do passageiro. Continue a viagem normalmente enquanto isso.',
      'ACCEPTING' =>
        'Confirmando o cancelamento de uma cobrança pendente. A viagem ainda não foi encerrada.',
      'REFUND_REQUESTING' =>
        'Solicitação aceita. Estamos iniciando a devolução do pagamento.',
      'REFUND_PENDING' =>
        'Estorno em processamento. A viagem continua ativa até a confirmação do Mercado Pago.',
      'CASH_RETURN_PENDING' =>
        'Devolva o valor ao passageiro em mãos. Confirme somente depois de entregar o dinheiro.',
      'CASH_RETURNED' =>
        'Você confirmou a devolução. Aguardando o passageiro confirmar o recebimento.',
      _ => '',
    };
    if (status == 'DRIVER_RECEIPT_PENDING' &&
        proposalId != null &&
        serviceId != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            onPressed: _busy
                ? null
                : () => _collectRidePayment(
                    trip,
                    trip['paymentMethod'] as String? ?? 'CASH',
                  ),
            icon: const Icon(Icons.payments_outlined),
            label: Text(
              _busy
                  ? 'Confirmando...'
                  : 'Confirmar recebimento de R\$ ${amount.toStringAsFixed(2)}',
            ),
          ),
        ),
      );
    }
    if (message.isEmpty && !hideEarlyDropoffDetails) {
      return const SizedBox.shrink();
    }
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: hideEarlyDropoffDetails
            ? AppAppearance.surface
            : AppAppearance.warningSurface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        border: Border.all(
          color: hideEarlyDropoffDetails
              ? AppAppearance.ridePaymentBorder
              : AppAppearance.rideWarningBorder,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.handshake_outlined,
                color: AppAppearance.paletteAmber,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  status == 'PENDING'
                      ? 'Proposta aguardando resposta'
                      : status == 'PROVIDER_APPROVAL_PENDING'
                      ? 'Pedido de Desembarque Antecipado'
                      : status == 'DRIVER_RECEIPT_PENDING'
                      ? 'Confirmação do pagamento pendente'
                      : status == 'CASH_RETURN_PENDING'
                      ? 'Devolução em dinheiro necessária'
                      : 'Cancelamento em processamento',
                  style: const TextStyle(
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
              ),
            ],
          ),
          if (!hideEarlyDropoffDetails) ...[
            const SizedBox(height: 6),
            Text(proposal['reason'] as String? ?? ''),
            if (amount > 0) ...[
              const SizedBox(height: 4),
              Text(
                isEarlyDropoff || status == 'FARE_CONFIRMATION_PENDING'
                    ? 'Tarifa integral: R\$ ${amount.toStringAsFixed(2)}'
                    : 'Valor da corrida: R\$ ${amount.toStringAsFixed(2)}',
              ),
            ],
            const SizedBox(height: 6),
            Text(message),
          ],
          if (status == 'PROVIDER_APPROVAL_PENDING' &&
              proposalId != null &&
              serviceId != null) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => _respondToEarlyDropoffProposal(
                            trip,
                            proposalId,
                            accept: false,
                          ),
                    child: const Text('Recusar pedido'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    onPressed: _busy
                        ? null
                        : () => _respondToEarlyDropoffProposal(
                            trip,
                            proposalId,
                            accept: true,
                          ),
                    child: const Text('Aceitar pedido'),
                  ),
                ),
              ],
            ),
          ],
          if (isCashReturnPending &&
              proposalId != null &&
              serviceId != null) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: _busy
                    ? null
                    : () => _action(() async {
                        await _api.request(
                          'POST',
                          '/services/$serviceId/cancellation-proposals/'
                              '$proposalId/confirm-cash-return',
                          {},
                        );
                        _refresh();
                      }),
                style: AppAppearance.filledButtonStyle(
                  minimumSize: const Size.fromHeight(48),
                ),
                icon: const Icon(Icons.payments_outlined),
                label: Text(
                  _busy
                      ? 'Confirmando...'
                      : 'Confirme que devolveu R\$ ${amount.toStringAsFixed(2)}',
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Future<void> _respondToEarlyDropoffProposal(
    Map<String, dynamic> trip,
    String proposalId, {
    required bool accept,
  }) async {
    final serviceId = trip['id']?.toString();
    if (serviceId == null || serviceId.isEmpty) return;
    Map<String, dynamic>? receiptPendingTrip;
    await _action(() async {
      final response = await _api.request(
        'POST',
        '/services/${Uri.encodeComponent(serviceId)}/'
            'cancellation-proposals/${Uri.encodeComponent(proposalId)}/'
            'provider-decision',
        {'decision': accept ? 'ACCEPT' : 'DECLINE'},
      );
      if (accept && response is Map) {
        final updatedTrip = Map<String, dynamic>.from(response);
        final proposal = updatedTrip['cancellationProposal'];
        if (updatedTrip['status'] == 'COMPLETED' &&
            proposal is Map &&
            proposal['requestType'] == 'EARLY_DROPOFF' &&
            proposal['status'] == 'DRIVER_RECEIPT_PENDING') {
          receiptPendingTrip = updatedTrip;
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              accept
                  ? receiptPendingTrip == null
                        ? 'Pedido aceito. A viagem foi concluída.'
                        : 'Pedido aceito. Confirme o recebimento em dinheiro.'
                  : 'Pedido recusado. A viagem continua normalmente.',
            ),
          ),
        );
      }
    });
    final pendingTrip = receiptPendingTrip;
    if (pendingTrip != null && mounted) {
      await _collectRidePayment(
        pendingTrip,
        pendingTrip['paymentMethod'] as String? ?? 'CASH',
      );
    }
  }

  Widget _passengerPanel(
    Map<String, dynamic> passenger, {
    String? serviceId,
    bool showChatButton = true,
    bool showChatPreview = true,
  }) {
    final passengerName =
        passenger['name'] is String &&
            (passenger['name'] as String).trim().isNotEmpty
        ? (passenger['name'] as String).trim()
        : 'Passageiro';
    return Container(
      padding: const EdgeInsets.all(AppAppearance.spacing12),
      decoration: BoxDecoration(
        color: AppAppearance.rideSummarySurface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
        border: Border.all(color: AppAppearance.appearanceColorFFDCE5F4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            key: const ValueKey('provider-passenger-card-content'),
            children: [
              Expanded(
                child: OfferPassengerSummary(
                  compact: true,
                  passenger: passenger,
                  avatarRadius: 54,
                  onAvatarTap: (avatar) =>
                      unawaited(_showPassengerPhoto(passengerName, avatar)),
                ),
              ),
              if (serviceId != null && showChatButton)
                _passengerChatButton(passengerName, serviceId),
            ],
          ),
          if (serviceId != null && showChatPreview)
            RideChatPushScreen(
              key: ValueKey('provider-ride-chat-inline-$serviceId'),
              serviceId: serviceId,
              isClient: false,
              inlinePreview: true,
              compactInlinePreview: true,
              onReply: () => context.push('/provider/ride-chat/$serviceId'),
            ),
        ],
      ),
    );
  }

  Widget _passengerChatButton(String name, String serviceId) => Semantics(
    key: const ValueKey('provider-passenger-chat'),
    button: true,
    label: 'Conversar com $name',
    child: Material(
      color: AppAppearance.paletteTransparent,
      borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
      child: InkWell(
        onTap: () => context.push('/provider/ride-chat/$serviceId'),
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        child: SizedBox(
          width: 96,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Image.asset(
                  'assets/icon/icone2/bate-papo.webp',
                  key: const ValueKey('provider-passenger-chat-icon'),
                  width: 48,
                  height: 48,
                  fit: BoxFit.contain,
                  excludeFromSemantics: true,
                ),
                const SizedBox(height: 4),
                Text(
                  'Conversar com $name',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: BrandColors.primary,
                    fontSize: AppAppearance.fontSizeCaptionSmall,
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
  );

  Future<void> _showPassengerPhoto(
    String name,
    ImageProvider<Object> avatar,
  ) async {
    final screenSize = MediaQuery.sizeOf(context);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: AppAppearance.paletteTransparent,
        insetPadding: const EdgeInsets.all(24),
        child: Semantics(
          label: 'Foto ampliada de $name',
          child: Stack(
            alignment: Alignment.topRight,
            children: [
              InteractiveViewer(
                minScale: 1,
                maxScale: 4,
                child: Image(
                  image: avatar,
                  width: screenSize.width - 48,
                  height: screenSize.height * 0.75,
                  fit: BoxFit.contain,
                  errorBuilder: (_, _, _) => const Center(
                    child: Icon(
                      Icons.broken_image_outlined,
                      color: AppAppearance.paletteWhite,
                      size: 48,
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(8),
                child: IconButton.filled(
                  tooltip: 'Fechar foto',
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _waitingDriverPanel(Map<String, dynamic> trip) {
    final startedAt = DateTime.tryParse('${trip['waitingStartedAt'] ?? ''}');
    final elapsed = startedAt == null
        ? Duration.zero
        : DateTime.now().difference(startedAt);
    final waitingText =
        '${elapsed.inMinutes.toString().padLeft(2, '0')}:${(elapsed.inSeconds % 60).toString().padLeft(2, '0')}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppAppearance.rideWaitingSurface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
      ),
      child: Row(
        children: [
          const Icon(Icons.timer_outlined, color: BrandColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Aguardando o passageiro embarcar. Sem taxa de espera. ${_noShowWaitLabel(trip)}',
              style: const TextStyle(fontWeight: AppAppearance.fontWeightBold),
            ),
          ),
          Text(
            waitingText,
            style: const TextStyle(
              fontSize: AppAppearance.fontSizeHeading,
              fontWeight: AppAppearance.fontWeightBlack,
            ),
          ),
        ],
      ),
    );
  }

  Widget _offerRouteLeg({
    required IconData icon,
    required Color color,
    required String title,
    required double? distanceKm,
    required int? durationMinutes,
    required String address,
    bool addressAsTitle = false,
  }) {
    final heading = addressAsTitle && address.isNotEmpty ? address : title;
    final routeDetails = [
      if (distanceKm != null)
        '${distanceKm.toStringAsFixed(1).replaceAll('.', ',')} km',
      if (durationMinutes != null) '~$durationMinutes min',
    ].join(' · ');

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                heading,
                maxLines: addressAsTitle ? 2 : 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: AppAppearance.fontSizeSmall,
                  fontWeight: AppAppearance.fontWeightBold,
                  color: BrandColors.ink,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                routeDetails.isEmpty
                    ? 'Ative a localização para ver a distância.'
                    : routeDetails,
                style: const TextStyle(
                  fontSize: AppAppearance.fontSizeSmall,
                  fontWeight: AppAppearance.fontWeightExtraBold,
                  color: BrandColors.ink,
                ),
              ),
              if (!addressAsTitle && address.isNotEmpty) ...[
                const SizedBox(height: 2),
                Text(
                  address,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeCaptionSmall,
                    color: BrandColors.muted,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _metricChip({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: BrandColors.surfaceLow,
        borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: BrandColors.primary),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeMicro,
                    color: BrandColors.muted,
                  ),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeCaption,
                    fontWeight: AppAppearance.fontWeightBold,
                    color: BrandColors.ink,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _wallet() => [
    ProviderSettingsHeader(
      name: context.watch<AuthProvider>().user?.name ?? 'Motorista',
      avatar: avatarImageProvider(
        context.watch<AuthProvider>().user?.avatarUrl,
      ),
      title: 'Carteira do motorista',
      subtitle: 'Acompanhe seus ganhos e pagamentos',
      refreshLabel: 'Atualizar carteira',
      onNotifications: () => context.push('/provider/notifications'),
      onRefresh: _refreshEarnings,
      onInvite: () => context.go('/provider/social'),
    ),
    DriverRideDebtCard(service: context.read<ServiceProvider>()),
    const SizedBox(height: AppAppearance.spacing12),
    PaymentWalletPanel(
      service: _paymentWalletService,
      contextKey: 'driver',
      onPointChargeTap: _openWalletPointCharge,
    ),
    const SizedBox(height: AppAppearance.spacing12),
    SoftCard(
      padding: const EdgeInsets.all(AppAppearance.spacing20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(
                width: 44,
                height: 44,
                child: const Icon(
                  Icons.account_balance_wallet_outlined,
                  color: AppAppearance.providerPrimary,
                ),
              ),
              const SizedBox(width: AppAppearance.spacing12),
              const Expanded(
                child: Text(
                  'Recebido em dinheiro',
                  style: TextStyle(
                    fontSize: AppAppearance.fontSizeBody,
                    fontWeight: AppAppearance.fontWeightSemiBold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: AppAppearance.spacing16),
          Text(
            _money(_earnings['received']),
            style: Theme.of(context).textTheme.headlineMedium?.copyWith(
              color: AppAppearance.providerPrimary,
              fontWeight: AppAppearance.fontWeightExtraBold,
            ),
          ),
          const SizedBox(height: AppAppearance.spacing8),
          const Text(
            'Total recebido diretamente dos passageiros em corridas pagas em dinheiro.',
            style: TextStyle(color: AppAppearance.muted),
          ),
        ],
      ),
    ),
    const SizedBox(height: AppAppearance.spacing12),
    Row(
      children: [
        Expanded(
          child: SoftCard(
            padding: const EdgeInsets.all(AppAppearance.spacing16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('A confirmar'),
                const SizedBox(height: AppAppearance.spacing6),
                Text(
                  _money(_earnings['pending']),
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeTitle,
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: AppAppearance.spacing8),
        Expanded(
          child: SoftCard(
            padding: const EdgeInsets.all(AppAppearance.spacing16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Corridas concluídas'),
                const SizedBox(height: AppAppearance.spacing6),
                Text(
                  '${_earnings['completedTrips'] ?? 0}',
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeTitle,
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ),
    const SizedBox(height: AppAppearance.spacing12),
    OutlinedButton.icon(
      onPressed: () => context.go('/provider/activity'),
      icon: const Icon(Icons.route_outlined),
      label: const Text('Ver histórico de corridas'),
      style: AppAppearance.outlinedButtonStyle(
        minimumSize: const Size.fromHeight(AppAppearance.buttonHeight),
      ),
    ),
    const SizedBox(height: AppAppearance.spacing24),
    ..._pointChargeHistory(),
  ];

  List<Widget> _pointChargeHistory() => [
    Text(
      'Cobranças na Point',
      style: Theme.of(context).textTheme.titleLarge?.copyWith(
        fontWeight: AppAppearance.fontWeightBold,
      ),
    ),
    const SizedBox(height: AppAppearance.spacing8),
    if (_pointChargesStatusSyncError)
      _errorCard(
        'Não foi possível atualizar o status da cobrança pendente.',
        _loadPointCharges,
      ),
    if (_pointChargesLoading)
      const Center(child: StoreListingCardSkeletonList(itemCount: 3))
    else if (_pointChargesError != null)
      _errorCard(_pointChargesError!, _loadPointCharges)
    else if (_pointCharges.isEmpty)
      const Text('Suas cobranças avulsas aparecerão aqui.')
    else
      ..._pointCharges.take(20).map((charge) {
        final status = charge['status']?.toString() ?? 'PENDING';
        final canceled = charge['canceledAt'] != null;
        final paid = status == 'PAID';
        final color = paid
            ? AppAppearance.colorFF168A4A
            : canceled || status == 'FAILED' || status == 'REFUNDED'
            ? AppAppearance.appRed
            : AppAppearance.paletteAmber.shade800;
        final statusLabel = paid
            ? 'Pago'
            : canceled
            ? 'Cancelada'
            : status == 'REFUNDED'
            ? 'Estornada'
            : status == 'FAILED'
            ? 'Não aprovada ou expirada'
            : 'Aguardando pagamento';
        return Padding(
          padding: const EdgeInsets.only(bottom: AppAppearance.spacing8),
          child: SoftCard(
            padding: const EdgeInsets.all(AppAppearance.spacing12),
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: paid
                  ? Icon(Icons.check_circle, color: color)
                  : PaymentMachineIcon(color: color),
              title: Text(_money(charge['amount'])),
              subtitle: Text(
                [
                  if ((charge['description'] as String?)?.isNotEmpty == true)
                    charge['description'] as String,
                  statusLabel,
                  _date(charge['createdAt']),
                ].join(' • '),
              ),
              isThreeLine:
                  (charge['description'] as String?)?.isNotEmpty == true,
              onTap: status == 'PENDING'
                  ? () async {
                      await context.push(
                        '/provider/point-charge?chargeId=${Uri.encodeComponent(charge['id'] as String)}',
                      );
                      await _loadPointCharges();
                    }
                  : null,
            ),
          ),
        );
      }),
  ];

  double? _historyNumber(dynamic value) {
    if (value is num) return value.toDouble();
    return double.tryParse(value?.toString().trim().replaceAll(',', '.') ?? '');
  }

  DateTime? _historyDateTime(dynamic value) {
    if (value is DateTime) return value.toLocal();
    if (value is! String || value.trim().isEmpty) return null;
    return DateTime.tryParse(value)?.toLocal();
  }

  double? _historyFare(Map<String, dynamic> trip) {
    for (final key in ['finalAmount', 'agreedPrice', 'suggestedPrice']) {
      final value = _historyNumber(trip[key]);
      if (value != null && value > 0) return value;
    }
    return null;
  }

  double? _historyDistanceKm() {
    final distanceKm = _historyNumber(_expandedHistoryDetails?['distanceKm']);
    return distanceKm != null && distanceKm > 0 ? distanceKm : null;
  }

  Duration? _historyDuration() {
    final seconds = _historyNumber(_expandedHistoryDetails?['durationSeconds']);
    return seconds != null && seconds > 0
        ? Duration(seconds: seconds.round())
        : null;
  }

  String _historyDurationLabel(Duration? duration) {
    if (duration == null) return 'Não disponível';
    if (duration.inSeconds < 60) return '${duration.inSeconds} s';
    final hours = duration.inMinutes ~/ 60;
    final minutes = duration.inMinutes % 60;
    return hours > 0 ? '$hours h $minutes min' : '${duration.inMinutes} min';
  }

  String _historyDateTimeLabel(DateTime? dateTime) {
    if (dateTime == null) return 'Não disponível';
    final hour = dateTime.hour.toString().padLeft(2, '0');
    final minute = dateTime.minute.toString().padLeft(2, '0');
    return '${_date(dateTime.toIso8601String())} às $hour:$minute';
  }

  void _toggleHistoryTrip(Map<String, dynamic> trip) {
    final tripId = trip['id']?.toString();
    if (tripId == null || tripId.isEmpty) return;
    if (_expandedHistoryTripId == tripId) {
      setState(() => _expandedHistoryTripId = null);
      return;
    }

    setState(() {
      _expandedHistoryTripId = tripId;
      _expandedHistoryDetails = null;
      _historyDetailsLoading = true;
      _historyDetailsError = null;
    });
    unawaited(_loadHistoryTripDetails(tripId));
  }

  Future<void> _loadHistoryTripDetails(String tripId) async {
    try {
      final result = await _api.request(
        'GET',
        '/providers/history/${Uri.encodeComponent(tripId)}',
      );
      if (result is! Map || result['routePoints'] is! List) {
        throw const FormatException(
          'Os detalhes GPS desta viagem estão inválidos.',
        );
      }
      if (!mounted || _expandedHistoryTripId != tripId) return;
      setState(() {
        _expandedHistoryDetails = Map<String, dynamic>.from(result);
        _historyDetailsLoading = false;
      });
    } on Exception catch (error) {
      if (!mounted || _expandedHistoryTripId != tripId) return;
      setState(() {
        _historyDetailsLoading = false;
        _historyDetailsError = _message(error);
      });
    }
  }

  void _retryHistoryTripDetails(Map<String, dynamic> trip) {
    final tripId = trip['id']?.toString();
    if (tripId == null || tripId.isEmpty) return;
    setState(() {
      _expandedHistoryDetails = null;
      _historyDetailsLoading = true;
      _historyDetailsError = null;
    });
    unawaited(_loadHistoryTripDetails(tripId));
  }

  List<LatLng> _historyActualRoute() {
    final rawPoints = _expandedHistoryDetails?['routePoints'];
    if (rawPoints is! List) return const [];
    final points = <LatLng>[];
    for (final rawPoint in rawPoints) {
      if (rawPoint is! Map) continue;
      final lat = _historyNumber(rawPoint['lat']);
      final lng = _historyNumber(rawPoint['lng']);
      if (lat == null ||
          lng == null ||
          !lat.isFinite ||
          !lng.isFinite ||
          lat < -90 ||
          lat > 90 ||
          lng < -180 ||
          lng > 180) {
        continue;
      }
      points.add(LatLng(lat, lng));
    }
    return points;
  }

  Widget _historyTripMap(Map<String, dynamic> trip) {
    if (_historyDetailsLoading) {
      return const SizedBox(
        height: 190,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_historyDetailsError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_historyDetailsError!),
          TextButton.icon(
            onPressed: () => _retryHistoryTripDetails(trip),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Tentar novamente'),
          ),
        ],
      );
    }
    final route = _historyActualRoute();
    if (route.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppAppearance.spacing12),
        child: Text('Não há pontos GPS registrados para esta viagem.'),
      );
    }
    final tripId = trip['id']?.toString() ?? 'history';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(AppAppearance.radiusCard),
          child: SizedBox(
            height: 210,
            child: OsmMap(
              key: ValueKey('history-map-$tripId'),
              controller: _historyMapController,
              initialCenter: route.first,
              initialZoom: homeMapZoom,
              fitPoints: route.length >= 2 ? route : const [],
              fitPadding: const EdgeInsets.all(AppAppearance.spacing24),
              routePoints: route,
              markers: [
                homeMapPickupPin(
                  point: route.first,
                  semanticLabel: 'Início registrado por GPS',
                ),
                if (route.length >= 2)
                  homeMapDropoffPin(
                    point: route.last,
                    semanticLabel: 'Último ponto GPS registrado',
                  ),
              ],
            ),
          ),
        ),
        if (route.length < 2)
          const Padding(
            padding: EdgeInsets.only(top: AppAppearance.spacing8),
            child: Text('Amostras insuficientes para calcular o trajeto real.'),
          ),
      ],
    );
  }

  Widget _historyTripDetails(Map<String, dynamic> trip) {
    final fare = _historyFare(trip);
    final distanceKm = _historyDistanceKm();
    final duration = _historyDuration();
    final startedAt = _historyDateTime(_expandedHistoryDetails?['startedAt']);
    final completedAt = _historyDateTime(
      _expandedHistoryDetails?['completedAt'],
    );
    final paid = trip['paymentStatus'] == 'PAID';
    final pricePerKm = fare != null && distanceKm != null && distanceKm > 0
        ? fare / distanceKm
        : null;
    final isUnpaidActiveTrip =
        trip['paymentStatus'] != 'PAID' &&
        const [
          'ACCEPTED',
          'MISSED_PICKUP',
          'ARRIVED',
          'IN_PROGRESS',
          'COMPLETED',
        ].contains(trip['status']);

    return Padding(
      padding: const EdgeInsets.only(top: AppAppearance.spacing14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Mapa da viagem',
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
              fontWeight: AppAppearance.fontWeightBold,
            ),
          ),
          const SizedBox(height: AppAppearance.spacing8),
          _historyTripMap(trip),
          const SizedBox(height: AppAppearance.spacing12),
          Row(
            children: [
              Expanded(
                child: _metricChip(
                  icon: Icons.account_balance_wallet_outlined,
                  label: paid ? 'Valor recebido' : 'Valor da corrida',
                  value: fare == null ? 'Não informado' : _money(fare),
                ),
              ),
              const SizedBox(width: AppAppearance.spacing8),
              Expanded(
                child: _metricChip(
                  icon: Icons.route_outlined,
                  label: 'Distância da rota',
                  value: distanceKm == null
                      ? 'Não disponível'
                      : '${distanceKm.toStringAsFixed(2)} km',
                ),
              ),
            ],
          ),
          const SizedBox(height: AppAppearance.spacing8),
          Row(
            children: [
              Expanded(
                child: _metricChip(
                  icon: Icons.timer_outlined,
                  label: 'Tempo de deslocamento',
                  value: _historyDurationLabel(duration),
                ),
              ),
              const SizedBox(width: AppAppearance.spacing8),
              Expanded(
                child: _metricChip(
                  icon: Icons.price_change_outlined,
                  label: paid ? 'Valor real por km' : 'Valor por km',
                  value: pricePerKm == null
                      ? 'Não disponível'
                      : '${_money(pricePerKm)}/km',
                ),
              ),
            ],
          ),
          const SizedBox(height: AppAppearance.spacing12),
          Row(
            children: [
              const Icon(
                Icons.schedule_rounded,
                size: 18,
                color: BrandColors.primary,
              ),
              const SizedBox(width: AppAppearance.spacing8),
              Expanded(
                child: Text(
                  'Horário: ${_historyDateTimeLabel(startedAt)}'
                  '${trip['status'] != 'COMPLETED' || completedAt == null ? '' : ' • finalizada às ${completedAt.hour.toString().padLeft(2, '0')}:${completedAt.minute.toString().padLeft(2, '0')}'}',
                  style: const TextStyle(
                    color: AppAppearance.muted,
                    fontSize: AppAppearance.fontSizeSmall,
                  ),
                ),
              ),
            ],
          ),
          if (isUnpaidActiveTrip)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => context.go('/provider/home'),
                child: const Text('Abrir no início'),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _activity() => [
    Card(
      margin: EdgeInsets.fromLTRB(
        AppAppearance.pageGutter(context),
        AppAppearance.spacing4,
        AppAppearance.pageGutter(context),
        AppAppearance.spacing8,
      ),
      child: Padding(
        padding: const EdgeInsets.all(AppAppearance.spacing16),
        child: Row(
          children: [
            SizedBox(
              width: 40,
              height: 40,
              child: const Icon(
                Icons.history_rounded,
                size: 30,
                color: AppAppearance.providerPrimary,
              ),
            ),
            const SizedBox(width: AppAppearance.layoutSize10),
            Expanded(
              child: Text(
                'Histórico de corridas',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
            ),
            Text(
              '${_history.length}',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: AppAppearance.providerPrimary,
                fontWeight: AppAppearance.fontWeightBold,
              ),
            ),
          ],
        ),
      ),
    ),
    const SizedBox(height: AppAppearance.spacing4),
    if (_history.isEmpty)
      Card(
        margin: EdgeInsets.fromLTRB(
          AppAppearance.pageGutter(context),
          0,
          AppAppearance.pageGutter(context),
          AppAppearance.spacing8,
        ),
        child: const Padding(
          padding: EdgeInsets.all(AppAppearance.spacing16),
          child: Text('Suas corridas aparecerão aqui quando forem concluídas.'),
        ),
      ),
    ..._history.map((trip) {
      final origin = _tripAddress(trip['originAddress']);
      final destination = _tripAddress(trip['destAddress']);
      final fare = _historyFare(trip);
      final tripId = trip['id']?.toString() ?? '';
      final expanded = tripId.isNotEmpty && _expandedHistoryTripId == tripId;
      final paid = trip['paymentStatus'] == 'PAID';
      return Card(
        margin: EdgeInsets.fromLTRB(
          AppAppearance.pageGutter(context),
          AppAppearance.spacing4,
          AppAppearance.pageGutter(context),
          AppAppearance.spacing8,
        ),
        child: Padding(
          padding: const EdgeInsets.all(AppAppearance.spacing16),
          child: Column(
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(AppAppearance.radiusCard),
                onTap: tripId.isEmpty ? null : () => _toggleHistoryTrip(trip),
                child: Row(
                  children: [
                    SizedBox(
                      width: 42,
                      height: 42,
                      child: Center(
                        child: Image.asset(
                          'assets/icon/icone2/rota.webp',
                          width: 24,
                          height: 24,
                          fit: BoxFit.contain,
                          semanticLabel: 'Rota da corrida',
                        ),
                      ),
                    ),
                    const SizedBox(width: AppAppearance.spacing12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _status(trip['status']),
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(
                                  fontWeight: AppAppearance.fontWeightBold,
                                ),
                          ),
                          const SizedBox(height: AppAppearance.spacing4),
                          Text(
                            '$origin → ${destination.isEmpty ? 'Não informado' : destination}',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: AppAppearance.muted),
                          ),
                          const SizedBox(height: AppAppearance.spacing4),
                          Row(
                            children: [
                              Text(
                                _date(trip['createdAt']),
                                style: const TextStyle(
                                  fontSize: AppAppearance.fontSizeSmall,
                                  color: AppAppearance.muted,
                                ),
                              ),
                              const SizedBox(width: AppAppearance.spacing6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: AppAppearance.spacing6,
                                  vertical: AppAppearance.spacing2,
                                ),
                                decoration: BoxDecoration(
                                  color:
                                      (paid
                                              ? AppAppearance.paletteGreen
                                              : AppAppearance.paletteDeepOrange)
                                          .withValues(alpha: 0.12),
                                  borderRadius: BorderRadius.circular(
                                    AppAppearance.radiusPill,
                                  ),
                                ),
                                child: Text(
                                  paid ? 'Pago' : 'Não recebido',
                                  style: TextStyle(
                                    fontSize: AppAppearance.fontSizeSmall,
                                    fontWeight: AppAppearance.fontWeightBold,
                                    color: paid
                                        ? AppAppearance.paletteGreen
                                        : AppAppearance.paletteDeepOrange,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: AppAppearance.spacing8),
                    Text(
                      fare == null ? '—' : _money(fare),
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: AppAppearance.fontWeightBold,
                      ),
                    ),
                    const SizedBox(width: AppAppearance.spacing4),
                    Icon(
                      expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: AppAppearance.muted,
                    ),
                  ],
                ),
              ),
              AnimatedSize(
                alignment: Alignment.topCenter,
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeInOut,
                child: expanded
                    ? _historyTripDetails(trip)
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );
    }),
  ];

  Future<void> _loadPointCharges() async {
    if (!mounted) return;
    setState(() {
      _pointChargesLoading = true;
      _pointChargesError = null;
    });
    try {
      final result = await _api.request(
        'GET',
        '/payments/mercadopago-point/provider/charges',
      );
      if (!mounted) return;
      final charges = result is Map ? result['charges'] : null;
      if (charges is! List) {
        throw const FormatException('A lista de cobranças está inválida.');
      }
      setState(() {
        _pointCharges = charges
            .whereType<Map>()
            .map((charge) => Map<String, dynamic>.from(charge))
            .toList(growable: false);
        _pointChargesStatusSyncError =
            result is Map && result['statusSyncError'] == true;
        _pointChargesLoading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _pointChargesError = _message(error);
          _pointChargesLoading = false;
        });
      }
    }
  }

  Future<void> _refreshEarnings() async {
    await Future.wait([_refresh(), _loadPointCharges()]);
  }

  Future<void> _refreshActivity() => _refresh();

  String _date(dynamic raw) {
    final date = DateTime.tryParse('$raw')?.toLocal();
    return date == null
        ? ''
        : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  List<Widget> _settings() {
    final auth = context.watch<AuthProvider>();
    final ratingCount = int.tryParse('${_profile?['ratingCount']}') ?? 0;
    final ratingAverage = double.tryParse('${_profile?['ratingAvg']}') ?? 0;
    return [
      ProviderVehicleBanner(
        name: auth.user?.name ?? _profile?['name']?.toString() ?? 'Motorista',
        avatar: avatarImageProvider(auth.user?.avatarUrl),
        rating: ratingCount > 0 ? ratingAverage.toStringAsFixed(1) : 'Novo',
        onNotifications: () => context.push('/provider/notifications'),
        model: _profile?['vehicleModel']?.toString().trim().isNotEmpty == true
            ? _profile!['vehicleModel'].toString().trim()
            : 'Veículo',
        color: _profile?['vehicleColor']?.toString().trim() ?? '',
        plate: _profile?['vehiclePlate']?.toString().trim() ?? '',
        ready: _readinessValue('vehicle') == true,
        onTap: _openProviderProfile,
        onChangePhoto: () => unawaited(
          context
              .push('/provider/profile?editAvatar=true')
              .then((_) => _refresh()),
        ),
      ),
      Align(
        alignment: Alignment.centerRight,
        child: TextButton.icon(
          onPressed: _openProviderProfile,
          icon: const Icon(Icons.swap_horiz_rounded),
          label: const Text('Trocar veículo'),
        ),
      ),
      const SizedBox(height: 12),
      _profileSettingsCard(
        children: [
          ProviderSettingsRow(
            glyph: ProviderProfileGlyph.shield,
            title: 'Documentos e verificação',
            onTap: _openProviderVerification,
            ready: _readinessValue('identity'),
          ),
        ],
      ),
      const ProviderSettingsSectionTitle('Minha atividade'),
      _profileSettingsCard(
        child: Column(
          children: [
            ProviderSettingsRow(
              glyph: ProviderProfileGlyph.route,
              title: 'Corridas',
              subtitle: 'Histórico de corridas e ganhos',
              onTap: () => context.go(_paths[2]),
            ),
            ProviderSettingsRow(
              glyph: ProviderProfileGlyph.wallet,
              title: 'Ganhos',
              subtitle: 'Seus ganhos e extratos',
              onTap: () => context.go(_paths[1]),
              topDivider: true,
            ),
          ],
        ),
      ),
      const ProviderSettingsSectionTitle('Ferramentas e comunicação'),
      _profileSettingsCard(
        child: Column(
          children: [
            ProviderSettingsRow(
              glyph: ProviderProfileGlyph.charge,
              title: 'Maquininha Point',
              subtitle: _pointMenuMessage,
              onTap: _openPointSetup,
              ready: _pointMenuLoading || _pointMenuError != null
                  ? null
                  : _pointMenuReady && _pointMenuConnected,
              tint: AppAppearance.providerSettingsHighlightSurface,
            ),
            ProviderSettingsRow(
              glyph: ProviderProfileGlyph.store,
              title: 'Fazer uma cobrança',
              subtitle: 'Envie uma cobrança pela maquininha Point',
              onTap: _openPointCharge,
              topDivider: true,
            ),
            ProviderSettingsRow(
              glyph: ProviderProfileGlyph.bell,
              title: 'Notificações',
              subtitle: 'Receba atualizações importantes',
              onTap: () => context.push('/provider/notifications'),
              topDivider: true,
            ),
            ProviderSettingsRow(
              glyph: ProviderProfileGlyph.shield,
              title: 'Contatos de confiança',
              subtitle: 'Pessoas que receberão o SMS quando você acionar o SOS',
              onTap: () => context.push('/provider/trusted-contacts'),
              topDivider: true,
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      _profileSettingsCard(
        children: [
          ProviderSettingsRow(
            glyph: ProviderProfileGlyph.logout,
            title: 'Sair da conta',
            subtitle: 'Encerrar sua sessão com segurança',
            destructive: true,
            onTap: () async {
              if (_busy) return;
              final confirmed = await showLogoutConfirmationDialog(context);
              if (confirmed != true || !mounted) return;
              await _action(() async {
                if (_available) {
                  await _api.request('PATCH', '/providers/availability', {
                    'available': false,
                  });
                }
                if (mounted) {
                  await context.read<AuthProvider>().logout();
                  if (mounted) context.go('/login');
                }
              });
            },
          ),
        ],
      ),
    ];
  }

  Widget _profileSettingsCard({Widget? child, List<Widget>? children}) =>
      Container(
        decoration: BoxDecoration(
          color: AppAppearance.paletteWhite,
          borderRadius: BorderRadius.circular(AppAppearance.radiusCard),
          boxShadow: const [AppAppearance.providerSettingsCardShadow],
        ),
        clipBehavior: Clip.antiAlias,
        child: child ?? Column(children: children ?? const []),
      );

  bool? _readinessValue(String key) {
    if (_settingsReadinessLoading || _settingsReadinessError != null) {
      return null;
    }
    return _settingsReadinessChecks[key];
  }

  double _haversineDistance(
    double lat1,
    double lng1,
    double lat2,
    double lng2,
  ) {
    const earthRadiusKm = 6371.0;
    final dLat = (lat2 - lat1) * math.pi / 180;
    final dLng = (lng2 - lng1) * math.pi / 180;
    final a =
        math.sin(dLat / 2) * math.sin(dLat / 2) +
        math.cos(lat1 * math.pi / 180) *
            math.cos(lat2 * math.pi / 180) *
            math.sin(dLng / 2) *
            math.sin(dLng / 2);
    return 2 * earthRadiusKm * math.asin(math.sqrt(a));
  }
}

/// Diálogo do PIN de embarque.
///
/// O controller pertence ao ciclo de vida deste widget: só é descartado em
/// [dispose], quando a árvore do diálogo já desmontou. Dispor o controller
/// logo após `showDialog` retornar (enquanto a rota ainda anima a saída)
/// derruba o app com `'_dependents.isEmpty': is not true`.
class _StartPinDialog extends StatefulWidget {
  const _StartPinDialog();

  @override
  State<_StartPinDialog> createState() => _StartPinDialogState();
}

class _StartPinDialogState extends State<_StartPinDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: AppAppearance.surface,
    surfaceTintColor: AppAppearance.surface,
    title: const Text('PIN do embarque'),
    content: TextField(
      controller: _controller,
      autofocus: true,
      keyboardType: TextInputType.number,
      maxLength: 4,
      decoration: const InputDecoration(
        labelText: 'Digite o PIN informado pelo passageiro',
        hintText: '0000',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _controller.text.trim()),
        child: const Text('Iniciar viagem'),
      ),
    ],
  );
}
