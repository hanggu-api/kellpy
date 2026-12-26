import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show kDebugMode, kIsWeb, visibleForTesting;
import 'package:sensors_plus/sensors_plus.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../../data/vehicle_catalog.dart';
import '../../providers/auth_provider.dart';
import '../../constants/api_config.dart';
import '../../providers/location_provider.dart';
import '../../providers/service_provider.dart';
import '../../models/service_model.dart';
import '../../services/maps_service.dart';
import '../../services/fare_calculator.dart';
import '../../services/layout_service.dart';

import '../../widgets/app_ui/app_dialog.dart';
import '../../widgets/skeleton.dart';
import '../../services/mercado_pago_card_service.dart';
import '../../services/live_location_session.dart';
import '../../services/ws_service.dart';
import '../../services/store_service.dart';
import '../../models/home_layout.dart';
import '../../theme/app_appearance.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/address_autocomplete_field.dart';
import '../../widgets/block_renderer.dart';
import '../../widgets/client_ride_progress_card.dart';
import '../../widgets/delivery_location_picker.dart';
import '../../utils/ride_gps_diagnostics.dart';
import '../../widgets/ride_gps_diagnostics_panel.dart';
import '../../widgets/layout_document_renderer.dart';
import '../../widgets/notifying_driver_card.dart';
import '../../widgets/osm_map.dart';
import '../../widgets/payment_method_info.dart';
import '../../widgets/ride_payment_method_selector.dart';
import '../../widgets/remote_asset_image.dart';
import '../../widgets/ride_debt_pix_payment_dialog.dart';
import '../../widgets/ride_radar_find_button.dart';
import '../../widgets/google_street_view_embed.dart';
import '../../widgets/map_with_dynamic_panel.dart';
import '../../widgets/ride_point_passenger_instruction.dart';
import '../../widgets/ride_safety_actions.dart';
import '../../widgets/ride_radar_map.dart';
import '../../widgets/stripe_intent_element.dart';
import '../../utils/address_format.dart';
import '../../utils/app_logger.dart';
import '../../utils/avatar_image.dart';
import '../../utils/geo_distance.dart';
import '../../utils/perf_monitor.dart';
import '../../utils/ride_time_estimate.dart';
import '../../utils/service_status.dart';
import '../../widgets/client_section_navigation_bar.dart';
import '../../widgets/perf_report_overlay.dart';
import '../shared/ride_chat_push_screen.dart';
import 'client_explore_screen.dart';
import 'client_ride_destination_confirmation.dart';

/// Endereco enviado ao backend ja no padrao do projeto (logradouro, numero,
/// bairro, cidade, UF e CEP), para o registro nao depender do texto exato
/// devolvido pelo provedor de mapas.
String _tripAddress(String raw) {
  final value = raw.trim();
  return value.isEmpty ? raw : normalizeAddressText(value);
}

class MapAppearanceConfig {
  final IconData originIcon;
  final Color originColor;
  final IconData destinationIcon;
  final Color destinationColor;
  final Color routeColor;
  final double routeWidth;

  const MapAppearanceConfig({
    required this.originIcon,
    required this.originColor,
    required this.destinationIcon,
    required this.destinationColor,
    required this.routeColor,
    required this.routeWidth,
  });

  static const List<IconData> availableIcons = [
    Icons.trip_origin_rounded,
    Icons.location_on_rounded,
    Icons.flag_rounded,
    Icons.place_rounded,
    Icons.home_rounded,
    Icons.store_rounded,
    Icons.local_taxi_rounded,
    Icons.pin_drop_rounded,
    Icons.navigation_rounded,
    Icons.my_location_rounded,
    Icons.gps_fixed_rounded,
    Icons.map_rounded,
  ];

  static IconData _iconFromString(String? value) {
    switch (value) {
      case 'location_on_rounded':
        return Icons.location_on_rounded;
      case 'flag_rounded':
        return Icons.flag_rounded;
      case 'place_rounded':
        return Icons.place_rounded;
      case 'home_rounded':
        return Icons.home_rounded;
      case 'store_rounded':
        return Icons.store_rounded;
      case 'local_taxi_rounded':
        return Icons.local_taxi_rounded;
      case 'pin_drop_rounded':
        return Icons.pin_drop_rounded;
      case 'navigation_rounded':
        return Icons.navigation_rounded;
      case 'my_location_rounded':
        return Icons.my_location_rounded;
      case 'gps_fixed_rounded':
        return Icons.gps_fixed_rounded;
      case 'map_rounded':
        return Icons.map_rounded;
      case 'trip_origin_rounded':
      default:
        return Icons.trip_origin_rounded;
    }
  }

  factory MapAppearanceConfig.fromLayoutBlock(LayoutBlock? block) {
    final props = block?.props ?? const {};
    final routeWidth = (props['routeWidth'] is num)
        ? (props['routeWidth'] as num).toDouble().clamp(2.0, 12.0)
        : standardMapRouteWidth;
    Color colorFromProp(String key, Color fallback) {
      final value = props[key];
      return value is String
          ? RideOption.parseHex(value, fallback: fallback)
          : fallback;
    }

    return MapAppearanceConfig(
      originIcon: _iconFromString(props['originIcon'] as String?),
      originColor: colorFromProp('originColor', AppAppearance.origem),
      destinationIcon: _iconFromString(props['destinationIcon'] as String?),
      destinationColor: colorFromProp(
        'destinationColor',
        AppAppearance.destino,
      ),
      routeColor: colorFromProp('routeColor', standardMapRouteColor),
      routeWidth: routeWidth,
    );
  }

  MapAppearanceConfig copyWith({
    IconData? originIcon,
    Color? originColor,
    IconData? destinationIcon,
    Color? destinationColor,
    Color? routeColor,
    double? routeWidth,
  }) => MapAppearanceConfig(
    originIcon: originIcon ?? this.originIcon,
    originColor: originColor ?? this.originColor,
    destinationIcon: destinationIcon ?? this.destinationIcon,
    destinationColor: destinationColor ?? this.destinationColor,
    routeColor: routeColor ?? this.routeColor,
    routeWidth: routeWidth ?? this.routeWidth,
  );
}

class ClientHomeScreen extends StatefulWidget {
  const ClientHomeScreen({
    super.key,
    this.initialDestination,
    this.initialTrackingRequest,
    this.startupRecovery,
    this.openTransportRequest = false,
    this.initialRideCategory,
    @visibleForTesting this.showMapTiles = true,
  });

  final PlaceLocation? initialDestination;
  final ServiceRequest? initialTrackingRequest;
  final Future<void>? startupRecovery;
  final bool openTransportRequest;
  final String? initialRideCategory;
  @visibleForTesting
  final bool showMapTiles;

  @override
  State<ClientHomeScreen> createState() => _ClientHomeScreenState();
}

class _ClientHomeScreenState extends State<ClientHomeScreen>
    with TickerProviderStateMixin {
  static const double _maxDirectTripDistanceKm = 100;
  static const double _cameraApproachZoomDistanceM = 200;
  static const Duration _arrivalWalkingRouteRefreshInterval = Duration(
    seconds: 15,
  );

  final _titleCtrl = TextEditingController(text: 'Corrida VeloDireto');

  /// Fica vazia até o cliente escolher Carro ou Moto nos cards.
  final _categoryCtrl = TextEditingController();
  final _originCtrl = TextEditingController();
  final _destCtrl = TextEditingController();
  String _paymentMethod = 'CASH';
  String _pointTender = 'PIX';
  bool _paymentMethodChosen = false;
  bool _quietRide = false;
  Set<String> _availableRidePaymentMethods = {'CASH'};
  bool _mercadoPagoCardConfigured = false;
  bool _mercadoPagoCardSaved = false;
  late final MercadoPagoCardService _mercadoPagoCards;

  final _originLatCtrl = TextEditingController();
  final _originLngCtrl = TextEditingController();
  final _destLatCtrl = TextEditingController();
  final _destLngCtrl = TextEditingController();
  late final MapsService _maps;
  final LiveLocationSession _liveLocationSession = LiveLocationSession();
  late final StoreService _storeService;
  late final LocationProvider _location;
  late final bool _ownsLocation;
  int _initialRideGeneration = 0;

  PlaceLocation? _origin;
  PlaceLocation? _destination;
  List<MapPoint> _route = [];
  bool _routeLoading = false;
  bool _locationReady = false;
  bool _locationLoading = false;
  bool _startupRecoveryReady = false;
  bool _restoringActiveService = false;
  String? _locationFailureMessage;
  LatLng? _currentLatLng;
  final MapController _mapController = MapController();
  final MapController _pickupMapController = MapController();
  final ScrollController _pageScrollController = ScrollController();
  final GlobalKey _destinationHomeKey = GlobalKey();
  final GlobalKey _pickupLocationPhotoKey = GlobalKey();
  FareEstimate? _fareEstimate;
  final Map<String, Map<String, dynamic>> _rideFareQuotes = {};
  final Map<String, String> _rideFareQuoteErrors = {};
  int _fareQuoteGeneration = 0;
  bool _fareQuoteLoading = false;

  int? _selectedRide;
  bool _universalSearchOpen = false;
  bool _destinationSearchOpen = false;
  bool _destinationPanelOpen = false;
  bool _editingLocations = false;
  late AnimationController _panelController;
  final int _notificationsUnread = 3;
  double _mapRotation = 0;
  double _currentCompassHeading = 0;
  bool _mapRotationUpdateQueued = false;
  bool _followModeEnabled = true;
  StreamSubscription<MagnetometerEvent>? _compassSubscription;
  StreamSubscription<AccelerometerEvent>? _gravitySubscription;
  AccelerometerEvent? _lastGravity;
  bool _compassPrimed = false;
  Timer? _deferredHomeTasksTimer;
  Timer? _nearbyDriversTimer;
  Timer? _trackingTimer;
  Timer? _passengerLocationTimer;
  Timer? _gpsDiagnosticsTimer;
  WsService? _trackingWs;
  Duration? _passengerLocationPollInterval;
  String? _trackingRequestId;
  String? _lastTrackingStatus;
  String? _trackingWsServiceId;
  LatLng? _liveDriverPosition;
  DateTime? _liveDriverPositionUpdatedAt;
  double? _liveDriverHeading;
  RideGpsDiagnostics _rideGpsDiagnostics = RideGpsDiagnostics();
  String? _gpsDiagnosticsServiceId;
  String? _ratingRouteOpenedForServiceId;
  String? _ratingNavigationScheduledForServiceId;
  String? _requeuedRequestId;
  bool _trackingHadDriver = false;
  bool _trackingMapManuallyMoved = false;
  bool _passengerLocationCapturing = false;
  // Paleta do mapa nativo do iOS: pinos pretos (sao os unicos pontos de
  // referencia que se destacam) sobre fundo de rua claro.
  MapAppearanceConfig _mapAppearance = const MapAppearanceConfig(
    originIcon: Icons.trip_origin_rounded,
    originColor: AppAppearance.paletteBlack,
    destinationIcon: Icons.flag_rounded,
    destinationColor: AppAppearance.paletteBlack,
    routeColor: standardMapRouteColor,
    routeWidth: standardMapRouteWidth,
  );
  String? _requestIdempotencyKey;
  String? _requestIdempotencyFingerprint;
  List<LatLng> _pickupRoute = [];
  List<LatLng> _passengerTripRoute = [];
  List<LatLng> _arrivalWalkingRoute = [];
  LatLng? _arrivalCarStopLocation;
  String? _arrivalCarStopRequestId;
  String? _arrivalWalkingRouteKey;
  String? _arrivalWalkingRouteRequestKey;
  DateTime? _arrivalWalkingRouteRequestedAt;
  bool _trackingRefreshing = false;
  String? _trackingError;
  bool _trackingChatOpen = false;
  DateTime? _lastPassengerLocationSyncAt;
  double? _lastPassengerLocationLat;
  double? _lastPassengerLocationLng;
  String? _pickupRouteKey;
  String? _passengerTripRouteKey;
  List<NearbyDriver> _nearbyDrivers = [];
  bool _nearbyAuthFailed = false;
  bool _nearbyDriversLoading = false;
  List<NearbyDriver>? _pendingNearbyDrivers;
  bool _nearbyDriversUpdateScheduled = false;
  bool _homeListIsScrolling = false;

  late final LayoutService _layoutService;
  bool _layoutLoading = true;
  HomeLayout _layout = const HomeLayout(
    key: 'client_home',
    title: 'Home do passageiro',
    version: 0,
    source: 'default',
    blocks: [],
  );

  @override
  void initState() {
    super.initState();
    _trackingRequestId = widget.initialTrackingRequest?.id;
    _destinationSearchOpen = widget.openTransportRequest;
    final sharedLocation = context.read<LocationProvider?>();
    _location =
        sharedLocation ??
        LocationProvider(
          tokenProvider: () => context.read<AuthProvider>().token,
        );
    _ownsLocation = sharedLocation == null;
    _mercadoPagoCards = MercadoPagoCardService(
      () => context.read<AuthProvider>().token,
    );
    _maps = MapsService(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    _storeService = StoreService(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    _layoutService = LayoutService(
      http.Client(),
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    _panelController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    final startupRecovery = widget.startupRecovery;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_startHomeAfterStartupRecovery(startupRecovery));
    });
  }

  Future<void> _startHomeAfterStartupRecovery(
    Future<void>? startupRecovery,
  ) async {
    try {
      await startupRecovery;
    } catch (error, stack) {
      AppLogger.error(
        'ClientHomeScreen',
        'Falha ao aguardar a recuperação inicial.',
        error: error,
        stack: stack,
      );
    }
    if (!mounted) return;
    _startupRecoveryReady = true;
    if (!_homeListIsScrolling) _startNearbyDriversPolling();
    unawaited(_initializeInitialDestination());
    unawaited(_loadLayout());
    final initialTrackingRequest = widget.initialTrackingRequest;
    if (initialTrackingRequest == null) {
      unawaited(_restoreActiveRide());
    } else {
      _startTracking(initialTrackingRequest.id);
    }

    // Pagamentos e sensores não são necessários para pintar a Home. Adiá-los
    // libera o primeiro frame e evita competir com layout, mapa e sessão.
    _deferredHomeTasksTimer = Timer(const Duration(milliseconds: 250), () {
      if (!mounted) return;
      unawaited(_loadMercadoPagoCardAvailability());
      unawaited(_loadAvailableRidePaymentMethods());
      _startCompassTracking();
    });
  }

  void _startNearbyDriversPolling() {
    if (_nearbyDriversTimer?.isActive == true || _nearbyAuthFailed) return;
    _nearbyDriversTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      PerfMonitor.countEvent('timer.client.nearby_drivers_tick');
      _refreshNearbyDrivers();
    });
  }

  void _onHomeListScrollActivityChanged(bool isScrolling) {
    if (!mounted || _homeListIsScrolling == isScrolling) return;
    _homeListIsScrolling = isScrolling;
    if (isScrolling) {
      _nearbyDriversTimer?.cancel();
      _nearbyDriversTimer = null;
      _stopCompassTracking();
      return;
    }

    _applyPendingNearbyDrivers();
    if (_startupRecoveryReady) _startNearbyDriversPolling();
    if (_followModeEnabled && _trackingRequestId == null) {
      _startCompassTracking();
    }
  }

  @override
  void didUpdateWidget(covariant ClientHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldDestination = oldWidget.initialDestination;
    final newDestination = widget.initialDestination;
    final destinationChanged =
        oldDestination?.lat != newDestination?.lat ||
        oldDestination?.lng != newDestination?.lng ||
        oldDestination?.formattedAddress != newDestination?.formattedAddress;
    final requestChanged =
        oldWidget.openTransportRequest != widget.openTransportRequest ||
        oldWidget.initialRideCategory != widget.initialRideCategory ||
        destinationChanged;
    if (!requestChanged) return;

    if (!widget.openTransportRequest) {
      _initialRideGeneration++;
      if (oldWidget.openTransportRequest) _cancelRideSelection();
      return;
    }

    _destinationSearchOpen = true;
    _destinationPanelOpen = false;
    final category = widget.initialRideCategory;
    if (category != null && (category == 'carro' || category == 'moto')) {
      _categoryCtrl.text = category;
    }
    if (newDestination == null) {
      _destination = null;
      _destCtrl.clear();
      _destLatCtrl.clear();
      _destLngCtrl.clear();
      _route = [];
      _routeLoading = false;
      _fareEstimate = null;
    } else {
      _destCtrl.text = normalizeAddressText(
        newDestination.formattedAddress ?? '',
      );
      _destLatCtrl.text = '${newDestination.lat}';
      _destLngCtrl.text = '${newDestination.lng}';
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _startupRecoveryReady) {
        unawaited(_initializeInitialDestination());
      }
    });
  }

  double? _readMapRotationDegrees() {
    try {
      return _mapController.camera.rotation;
    } on Exception {
      // FlutterMap throws until its widget has attached the controller.
      return null;
    }
  }

  Future<void> _initializeInitialDestination() async {
    final generation = ++_initialRideGeneration;
    if (widget.openTransportRequest && !await _ensureRideRequestAllowed()) {
      return;
    }
    if (!mounted || generation != _initialRideGeneration) return;
    final category = widget.initialRideCategory;
    if (category != null && (category == 'carro' || category == 'moto')) {
      _categoryCtrl.text = category;
    }
    unawaited(_useCurrentLocation());
    if (!mounted || generation != _initialRideGeneration) return;
    final destination = widget.initialDestination;
    if (!mounted || destination == null) return;
    await _onDestinationSelected(destination);
    if (_categoryCtrl.text.isNotEmpty) unawaited(_refreshRideFareQuotes());
  }

  Future<void> _loadLayout() async {
    final cached = await PerfMonitor.measure(
      'layout_cache_load',
      () => _layoutService.loadCachedHome('CLIENT'),
      category: PerfCategory.layout,
    );
    if (!mounted) return;
    if (cached != null) {
      _applyHomeLayout(cached);
      unawaited(_refreshHomeLayout());
      return;
    }

    final layout = await PerfMonitor.measure(
      'layout_load',
      () => _layoutService.loadHome('CLIENT'),
      category: PerfCategory.layout,
    );
    _applyHomeLayout(layout);
    PerfMonitor.instance.printReport();
  }

  Future<void> _refreshHomeLayout() async {
    final layout = await PerfMonitor.measure(
      'layout_refresh',
      () => _layoutService.refreshHome('CLIENT'),
      category: PerfCategory.layout,
    );
    _applyHomeLayout(layout);
    PerfMonitor.instance.printReport();
  }

  void _applyHomeLayout(HomeLayout layout) {
    if (!mounted) return;
    setState(() {
      _layout = layout;
      _layoutLoading = false;
      _mapAppearance = MapAppearanceConfig.fromLayoutBlock(
        _blockOfType('map_appearance'),
      );
      _syncPaymentMethodSelection();
    });
  }

  Future<void> _restoreActiveRide() async {
    if (_restoringActiveService || !mounted) return;
    setState(() => _restoringActiveService = true);
    try {
      final service = context.read<ServiceProvider>();
      final active = await PerfMonitor.measure(
        'restore_active_service',
        () => service.restoreActiveService(),
        category: PerfCategory.api,
      );
      if (mounted && active != null) _startTracking(active.id);
    } catch (error) {
      if (!mounted) return;
      debugPrint('Falha ao restaurar a viagem ativa: $error');
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          margin: EdgeInsets.fromLTRB(
            AppAppearance.spacing16,
            0,
            AppAppearance.spacing16,
            _layout.document == null
                ? AppAppearance.spacing16
                : AppAppearance.layoutSize76 + AppAppearance.spacing12,
          ),
          showCloseIcon: true,
          content: const Text(
            'Não foi possível atualizar suas viagens. Você pode continuar usando o app.',
          ),
          action: SnackBarAction(
            label: 'Tentar novamente',
            onPressed: () => unawaited(_restoreActiveRide()),
          ),
          duration: const Duration(seconds: 4),
        ),
      );
    } finally {
      if (mounted) setState(() => _restoringActiveService = false);
    }
  }

  LayoutBlock? _blockOfType(String type) {
    for (final block in _layout.blocks) {
      if (block.type == type) return block;
    }
    return null;
  }

  List<RideOption> _rideOptions() {
    final block = _blockOfType('ride_options');
    if (block == null) return const [];
    return RideOption.listFrom(block.props, 'options');
  }

  List<RidePaymentMethodOption> _paymentMethods() {
    final methods = <RidePaymentMethodOption>[];
    if (_availableRidePaymentMethods.contains('MERCADOPAGO_POINT')) {
      for (final tender in const [
        (key: 'PIX', label: 'PIX', icon: Icons.pix_rounded),
        (key: 'DEBIT', label: 'Débito', icon: Icons.credit_card_rounded),
        (key: 'CREDIT', label: 'Crédito', icon: Icons.credit_card_rounded),
      ]) {
        methods.add(
          _ridePaymentOption(
            key: 'POINT_${tender.key}',
            paymentMethod: 'MERCADOPAGO_POINT',
            label: tender.label,
            subtitle: 'Escolha na maquininha após embarcar',
            icon: tender.icon,
            color: AppAppearance.appearanceColorFF009EE3,
            useMachineIcon: true,
          ),
        );
      }
    }
    if (_availableRidePaymentMethods.contains('CASH')) {
      methods.add(
        _ridePaymentOption(
          key: 'CASH',
          paymentMethod: 'CASH',
          label: 'Dinheiro',
          subtitle: 'Direto com o motorista',
          icon: Icons.payments_rounded,
          color: AppAppearance.colorFF333333,
        ),
      );
    }
    if (_availableRidePaymentMethods.contains('MERCADOPAGO_CARD') &&
        _mercadoPagoCardConfigured &&
        _mercadoPagoCardSaved) {
      methods.add(
        _ridePaymentOption(
          key: 'MERCADOPAGO_CARD',
          paymentMethod: 'MERCADOPAGO_CARD',
          label: 'Cartão no app',
          subtitle: 'Pagamento após concluir a corrida',
          icon: Icons.credit_card_rounded,
          color: AppAppearance.appearanceColorFF009EE3,
        ),
      );
    }
    return methods;
  }

  RidePaymentMethodOption _ridePaymentOption({
    required String key,
    required String paymentMethod,
    required String label,
    required String subtitle,
    required IconData icon,
    required Color color,
    bool useMachineIcon = false,
  }) {
    final category = _categoryCtrl.text.isEmpty ? 'carro' : _categoryCtrl.text;
    final quoteKey = _fareQuoteKey(category, paymentMethod);
    final quote = _rideFareQuotes[quoteKey];
    final amount = (quote?['amount'] as num?)?.toDouble();
    final directAmount = (quote?['baseFare'] as num?)?.toDouble();
    final pendingAmount =
        ((quote?['pendingCancellationFee'] as num?)?.toDouble() ?? 0) +
        ((quote?['pendingCardFareBalance'] as num?)?.toDouble() ?? 0);
    final difference = amount == null || directAmount == null
        ? null
        : amount - directAmount;
    final quoteDetail = difference == null
        ? _rideFareQuoteErrors.containsKey(quoteKey)
              ? 'Falha na cotação'
              : _fareQuoteLoading
              ? 'Calculando...'
              : 'Valor indisponível'
        : pendingAmount > 0.005
        ? difference > 0.005
              ? 'Saldo anterior incluído'
              : 'Saldo anterior não incluído'
        : 'Tarifa fixa';
    final details = <String>[quoteDetail];
    if (paymentMethod == 'MERCADOPAGO_POINT') {
      details.add(
        'R\$ 0,50 da corrida vão para a plataforma, sem cobrança extra ao passageiro.',
      );
    } else if (paymentMethod == 'MERCADOPAGO_CARD') {
      details.add(
        'Informe o CVV do cartão salvo após concluir a corrida. A plataforma retém R\$ 0,50.',
      );
    }
    return RidePaymentMethodOption(
      key: key,
      label: label,
      subtitle: subtitle,
      icon: icon,
      color: color,
      useMachineIcon: useMachineIcon,
      amountLabel: amount == null ? null : _formatFare(amount),
      detail: details.join(' · '),
    );
  }

  String get _selectedPaymentSelection => _paymentMethod == 'MERCADOPAGO_POINT'
      ? 'POINT_$_pointTender'
      : _paymentMethod;

  String _paymentMethodForSelection(String selection) =>
      selection.startsWith('POINT_') ? 'MERCADOPAGO_POINT' : selection;

  String? _pointTenderForSelection(String selection) => switch (selection) {
    'POINT_PIX' => 'PIX',
    'POINT_DEBIT' => 'DEBIT',
    'POINT_CREDIT' => 'CREDIT',
    _ => null,
  };

  void _syncPaymentMethodSelection() {
    final methods = _paymentMethods();
    if (methods.isEmpty) return;
    if (!_paymentMethodChosen &&
        methods.any((method) => method.key == 'POINT_PIX')) {
      _paymentMethod = 'MERCADOPAGO_POINT';
      _pointTender = 'PIX';
      return;
    }
    if (!_paymentMethodChosen &&
        methods.any((method) => method.key == 'MERCADOPAGO_CARD')) {
      _paymentMethod = 'MERCADOPAGO_CARD';
      return;
    }
    final selected = _selectedPaymentSelection;
    if (methods.any((method) => method.key == selected)) return;
    final fallback = methods.first;
    _paymentMethod = _paymentMethodForSelection(fallback.key);
    _pointTender = _pointTenderForSelection(fallback.key) ?? _pointTender;
  }

  Future<void> _loadMercadoPagoCardAvailability() async {
    try {
      final result = await _mercadoPagoCards.availability();
      if (!mounted) return;
      setState(() {
        _mercadoPagoCardConfigured = result['available'] == true;
        _mercadoPagoCardSaved = result['cardSaved'] == true;
        _syncPaymentMethodSelection();
      });
      unawaited(_refreshRideFareQuotes());
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _mercadoPagoCardConfigured = false;
        _mercadoPagoCardSaved = false;
        _syncPaymentMethodSelection();
      });
    }
  }

  Future<void> _loadAvailableRidePaymentMethods() async {
    try {
      final config = await context
          .read<ServiceProvider>()
          .getRidePricingConfig();
      final available = config['availablePaymentMethods'];
      if (available is! List) {
        throw const FormatException(
          'A configuração de preços não retornou métodos de pagamento.',
        );
      }
      final methods = available.whereType<String>().toSet();
      if (!mounted) return;
      setState(() {
        _availableRidePaymentMethods = methods;
        _syncPaymentMethodSelection();
      });
      unawaited(_refreshRideFareQuotes());
    } catch (error, stack) {
      AppLogger.warn(
        'ClientHomeScreen',
        'Não foi possível carregar os métodos de pagamento disponíveis.',
        error: error,
        stack: stack,
      );
      if (!mounted) return;
      setState(() {
        _availableRidePaymentMethods = {'CASH'};
        _syncPaymentMethodSelection();
      });
      unawaited(_refreshRideFareQuotes());
    }
  }

  Future<void> _manageMercadoPagoCard() async {
    await context.push('/client/mercadopago-card');
    if (mounted) await _loadMercadoPagoCardAvailability();
  }

  Map<String, NativeLayoutSlotBuilder> _homeDocumentSlots({
    required ServiceProvider service,
    required Uri currentUri,
    required bool showBottomNavigation,
  }) => {
    'map': (_, node) =>
        _destinationSearchOpen || _destination != null || _destinationPanelOpen
        ? _buildMap(
            height: _destinationPanelOpen
                ? MediaQuery.sizeOf(context).height * .22
                : MediaQuery.sizeOf(context).height * .38,
          )
        : _buildPassengerHomeMap(layout: _layout.document),
    'destination': (_, _) =>
        _destination == null &&
            !_destinationSearchOpen &&
            !_destinationPanelOpen
        ? _buildPassengerHomeContent()
        : const SizedBox.shrink(),
    'destination_search': (_, _) => _destinationSearchOpen
        ? _buildDestinationSearch()
        : const SizedBox.shrink(),
    'route_summary': (_, _) =>
        _destination == null || _destinationSearchOpen || _destinationPanelOpen
        ? const SizedBox.shrink()
        : _buildRouteSummary(),
    'ride_options': (_, _) => _destination != null && !_editingLocations
        ? _buildRideOptions()
        : const SizedBox.shrink(),
    'payment_selector': (_, _) =>
        _destination != null && !_editingLocations && _selectedRide != null
        ? _buildPaymentMethodSelector()
        : const SizedBox.shrink(),
    'ride_preferences': (_, _) => _buildRidePreferences(),
    'ride_actions': (_, _) => _buildRideActions(service),
    'destination_panel': (_, _) => _destinationPanelOpen
        ? _buildDestinationPanel()
        : const SizedBox.shrink(),
    'notifications': (_, _) => const SizedBox.shrink(),
    'bottom_navigation': (_, _) => showBottomNavigation
        ? _homeBottomNavigation(currentUri)
        : const SizedBox.shrink(),
  };

  Widget _buildHomeNotificationsButton() => SizedBox(
    key: const ValueKey('client-home-notifications-button'),
    width: 44,
    height: 44,
    child: IconButton(
      tooltip: 'Notificações',
      onPressed: _showNotifications,
      icon: Stack(
        children: [
          const Icon(
            Icons.notifications_none_rounded,
            size: 24,
            color: BrandColors.primary,
          ),
          if (_notificationsUnread > 0)
            Positioned(
              right: 0,
              child: Container(
                width: 18,
                height: 18,
                decoration: const BoxDecoration(
                  color: BrandColors.error,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: Text(
                    '$_notificationsUnread',
                    style: const TextStyle(
                      color: AppAppearance.paletteWhite,
                      fontSize: AppAppearance.fontSizeMicro,
                      fontWeight: AppAppearance.fontWeightBlack,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      style: AppAppearance.iconButtonStyle(
        backgroundColor: AppAppearance.surface,
        elevation: 2,
        fixedSize: const Size(44, 44),
        shape: const CircleBorder(),
      ),
    ),
  );

  Widget _buildRideActions(ServiceProvider service) {
    if (_destination == null || _editingLocations) {
      return const SizedBox.shrink();
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (service.error != null) ...[
          const SizedBox(height: 14),
          Text(
            service.error!,
            style: const TextStyle(color: BrandColors.error),
          ),
        ],
        if (_requeuedRequestId != null) ...[
          const SizedBox(height: 8),
          const Row(
            children: [
              Icon(Icons.radar_rounded, color: BrandColors.primary),
              SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Seu pedido continua ativo. Buscando outro motorista.',
                  style: TextStyle(
                    color: BrandColors.ink,
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        if (_requeuedRequestId != null)
          ElevatedButton.icon(
            onPressed: null,
            icon: const Icon(Icons.radar_rounded),
            label: const Text('Buscando outro motorista'),
          )
        else if (service.loading)
          const Center(child: CircularProgressIndicator())
        else
          ElevatedButton.icon(
            onPressed:
                _selectedRide == null ||
                    (_blockOfType('payment_selector') != null &&
                        _paymentMethods().isEmpty)
                ? null
                : () => _submit(service),
            icon: const Icon(Icons.arrow_forward_rounded),
            label: Text(
              'Procurar motorista de ${_categoryCtrl.text == 'moto' ? 'moto' : 'carro'}',
            ),
            style: AppAppearance.elevatedButtonStyle(
              backgroundColor: BrandColors.primary,
              foregroundColor: AppAppearance.paletteWhite,
              disabledBackgroundColor: AppAppearance.clientRideSearchDisabled,
              disabledForegroundColor: BrandColors.muted,
              minimumSize: const Size.fromHeight(56),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
              ),
            ),
          ),
        const SizedBox(height: 12),
        TextButton.icon(
          onPressed: service.loading
              ? null
              : _requeuedRequestId != null
              ? () => _cancelTracking(_requeuedRequestId!)
              : _cancelRideSelection,
          icon: const Icon(Icons.close_rounded),
          label: Text(
            _requeuedRequestId != null ? 'Cancelar pedido' : 'Cancelar viagem',
          ),
          style: AppAppearance.textButtonStyle(
            foregroundColor: BrandColors.error,
            backgroundColor: AppAppearance.paletteTransparent,
            minimumSize: const Size.fromHeight(40),
            padding: EdgeInsets.zero,
          ),
        ),
      ],
    );
  }

  Widget _buildRidePreferences() {
    if (_destination == null || _editingLocations) {
      return const SizedBox.shrink();
    }
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 8),
      child: SwitchListTile(
        key: const ValueKey('quiet-ride-preference'),
        secondary: const Icon(
          Icons.volume_off_rounded,
          color: BrandColors.primary,
        ),
        title: const Text('Prefiro ficar em silêncio'),
        subtitle: const Text('Pedido opcional ao motorista.'),
        value: _quietRide,
        onChanged: (value) => setState(() => _quietRide = value),
      ),
    );
  }

  Map<String, BlockBuilder> get _homeBlockBuilders => {
    'destination': (context, block) => _destinationBlock(block),
    'route_summary': (context, block) => _routeSummaryBlock(block),
    'ride_options': (context, block) => _rideOptionsBlock(block),
    'payment_selector': (context, block) => _paymentSelectorBlock(block),
    'ride_preferences': (_, _) => _buildRidePreferences(),
    'text_block': (context, block) => LayoutBlocks.text(context, block),
    'spacer': (context, block) => LayoutBlocks.spacer(block),
    'divider': (context, block) => LayoutBlocks.divider(context, block),
    'banner': (context, block) => LayoutBlocks.banner(context, block),
  };

  Widget _destinationBlock(LayoutBlock block) {
    if (_destination != null) return const SizedBox.shrink();
    return _buildRouteSummary(destinationBlock: block);
  }

  Widget _routeSummaryBlock(LayoutBlock block) {
    if (_destination == null) return const SizedBox.shrink();
    return _buildRouteSummary(routeBlock: block);
  }

  Widget _rideOptionsBlock(LayoutBlock block) {
    if (_destination == null || _editingLocations) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (block.title?.isNotEmpty == true)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                block.title!,
                style: const TextStyle(
                  fontWeight: AppAppearance.fontWeightExtraBold,
                ),
              ),
            ),
          _buildRideOptions(),
        ],
      ),
    );
  }

  Widget _paymentSelectorBlock(LayoutBlock block) {
    if (_destination == null || _editingLocations || _selectedRide == null) {
      return const SizedBox.shrink();
    }
    if (_paymentMethods().isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Text('Nenhuma forma de pagamento disponível.'),
      );
    }
    return _buildPaymentMethodSelector(title: block.title);
  }

  @override
  void dispose() {
    _compassSubscription?.cancel();
    _gravitySubscription?.cancel();
    _layoutService.dispose();
    for (final controller in [
      _titleCtrl,
      _categoryCtrl,
      _originCtrl,
      _destCtrl,
      _originLatCtrl,
      _originLngCtrl,
      _destLatCtrl,
      _destLngCtrl,
    ]) {
      controller.dispose();
    }
    _maps.dispose();
    _storeService.dispose();
    _mercadoPagoCards.close();
    if (_ownsLocation) _location.dispose();
    _pageScrollController.dispose();
    _mapController.dispose();
    _pickupMapController.dispose();
    _panelController.dispose();
    _deferredHomeTasksTimer?.cancel();
    _nearbyDriversTimer?.cancel();
    _trackingTimer?.cancel();
    _passengerLocationTimer?.cancel();
    _gpsDiagnosticsTimer?.cancel();
    _trackingWs?.dispose();
    super.dispose();
  }

  Widget _homeBottomNavigation(Uri currentUri) => ClientSectionNavigationBar(
    key: const ValueKey('client-home-bottom-navigation-visible'),
    currentLocation: currentUri.toString(),
  );

  Future<void> _onOriginSelected(PlaceLocation loc) async {
    if (!mounted) return;
    setState(() => _origin = loc);
    await _updateRoute();
  }

  Future<void> _onDestinationSelected(PlaceLocation loc) async {
    if (!mounted) return;
    final address = normalizeAddressText(
      loc.formattedAddress ?? _destCtrl.text,
    );
    setState(() {
      _destination = loc;
      _destinationSearchOpen = false;
      _destinationPanelOpen = false;
      _destCtrl.text = address;
      _destLatCtrl.text = '${loc.lat}';
      _destLngCtrl.text = '${loc.lng}';
    });
    _panelController.reverse();
    await _updateRoute();
  }

  /// Quando o passageiro escolhe um destino na lista de autocompletar, abre a
  /// tela de confirmacao (mapa + Street View) antes de aplicar o destino.
  Future<void> _onDestinationPlaceSelected(PlaceLocation loc) async {
    if (!mounted) return;
    final confirmed = await context.push<RideDestinationSelection>(
      Uri(
        path: '/client/ride-confirm-destination',
        queryParameters: {
          'destLat': loc.lat.toString(),
          'destLng': loc.lng.toString(),
          'destAddress': loc.formattedAddress ?? '',
          'destDisplayAddress': loc.addressForDisplay ?? '',
          'destPlaceName': loc.placeName ?? '',
          'destBusinessType': loc.businessType ?? '',
          'destCity': loc.city ?? '',
          if (_origin != null) ...{
            'originLat': _origin!.lat.toString(),
            'originLng': _origin!.lng.toString(),
            'originAddress': _origin!.formattedAddress ?? _originCtrl.text,
          },
        },
      ).toString(),
    );
    if (!mounted || confirmed == null) return;
    await _onDestinationSelected(
      PlaceLocation(
        lat: confirmed.position.latitude,
        lng: confirmed.position.longitude,
        formattedAddress: confirmed.address,
        addressForDisplay: loc.addressForDisplay,
        placeName: loc.placeName,
        businessType: loc.businessType,
        city: loc.city,
      ),
    );
  }

  void _cancelRideSelection() {
    if (!mounted) return;
    _initialRideGeneration++;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _destination = null;
      _destCtrl.clear();
      _destLatCtrl.clear();
      _destLngCtrl.clear();
      _route = [];
      _routeLoading = false;
      _fareEstimate = null;
      _selectedRide = null;
      _quietRide = false;
      _categoryCtrl.text = '';
      _destinationSearchOpen = false;
      _destinationPanelOpen = false;
    });
    _panelController.reverse();
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      final currentUri = router.state.uri;
      if (currentUri.path == '/client/home' &&
          currentUri.queryParameters.containsKey('rideRequest')) {
        router.go('/client/home');
      }
    }
    final origin = _origin;
    if (origin != null) {
      _moveCamera(LatLng(origin.lat, origin.lng), 15);
    }
  }

  void _startMapDestinationPicker() {
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(_chooseDestinationOnMap());
  }

  Future<void> _chooseDestinationOnMap() async {
    final currentLocation = _currentLatLng;
    final origin = _origin;
    final selection = await showAppFullscreenModal<DeliveryLocationSelection>(
      context: context,
      builder: (context) => DeliveryLocationPickerDialog(
        title: 'Selecionar destino',
        instruction: 'Mova o mapa para escolher o destino.',
        initialPosition: currentLocation == null
            ? origin == null
                  ? null
                  : LatLng(origin.lat, origin.lng)
            : LatLng(currentLocation.latitude, currentLocation.longitude),
        reverseGeocode: (position) =>
            _maps.reverseGeocode(position.latitude, position.longitude),
      ),
    );
    if (!mounted || selection == null) return;
    _destCtrl.text = normalizeAddressText(selection.address);
    await _onDestinationSelected(
      PlaceLocation(
        lat: selection.position.latitude,
        lng: selection.position.longitude,
        formattedAddress: selection.address,
      ),
    );
  }

  void _showNotifications() => context.push('/client/notifications');

  Future<void> _showRideDebtPayments() async {
    final service = context.read<ServiceProvider>();
    try {
      final response = await service.getRideDebts();
      final debts = (response['debts'] as List? ?? const [])
          .whereType<Map>()
          .map((debt) => Map<String, dynamic>.from(debt))
          .toList(growable: false);
      if (!mounted) return;
      if (debts.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Você não tem taxas de viagem pendentes.'),
          ),
        );
        return;
      }

      final selectedDebt = await showModalBottomSheet<Map<String, dynamic>>(
        context: context,
        isScrollControlled: true,
        builder: (sheetContext) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.all(16),
            children: [
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  'Taxas de cancelamento',
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
              ),
              for (final debt in debts)
                ListTile(
                  leading: const SizedBox(
                    width: 40,
                    height: 40,
                    child: Icon(Icons.receipt_long_rounded),
                  ),
                  title: Text(
                    debt['creditorName'] as String? ?? 'Taxa de viagem',
                  ),
                  subtitle: Text(
                    'R\$ ${_formatRideDebtAmount(debt['amountCents'])}',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => Navigator.pop(sheetContext, debt),
                ),
            ],
          ),
        ),
      );
      if (!mounted || selectedDebt == null) return;

      final creditorProviderId = selectedDebt['creditorProviderId'];
      if (creditorProviderId is! String || creditorProviderId.isEmpty) {
        throw StateError('Não foi possível identificar a taxa selecionada.');
      }
      final paymentResponse = await service.createRideDebtPixPayment(
        creditorProviderId: creditorProviderId,
        idempotencyKey:
            'ride-debt-client:${DateTime.now().microsecondsSinceEpoch}',
      );
      final paymentData = paymentResponse['payment'];
      if (paymentData is! Map) {
        throw const FormatException('Resposta inválida ao gerar o Pix.');
      }
      if (!mounted) return;
      await showRideDebtPixPaymentDialog(
        context: context,
        service: service,
        initialPayment: Map<String, dynamic>.from(paymentData),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    }
  }

  String _formatRideDebtAmount(dynamic amountCents) {
    final cents = amountCents is num
        ? amountCents.toInt()
        : int.tryParse(amountCents?.toString() ?? '') ?? 0;
    return (cents / 100).toStringAsFixed(2).replaceAll('.', ',');
  }

  Future<void> _updateRoute() async {
    _fareQuoteGeneration++;
    if (mounted) {
      setState(() {
        _rideFareQuotes.clear();
        _rideFareQuoteErrors.clear();
        _fareQuoteLoading = false;
      });
    }
    final origin = _origin;
    final destination = _destination;
    if (origin == null || destination == null) return;
    if (_directTripDistanceKm(origin, destination) > _maxDirectTripDistanceKm) {
      if (mounted) {
        setState(() {
          _route = [];
          _routeLoading = false;
          _fareEstimate = null;
        });
        _showInvalidTripDistance();
      }
      return;
    }
    var points = <MapPoint>[];
    if (_maps.isConfigured) {
      if (mounted) setState(() => _routeLoading = true);
      points = await _maps.getRoute(
        originLat: origin.lat,
        originLng: origin.lng,
        destLat: destination.lat,
        destLng: destination.lng,
      );
    }
    if (!mounted || _origin != origin || _destination != destination) return;
    setState(() {
      _route = points;
      _routeLoading = false;
      _fareEstimate = FareCalculator.calculate(
        origin: origin,
        destination: destination,
        category: _categoryCtrl.text,
        route: points,
      );
    });
    unawaited(_refreshRideFareQuotes());
  }

  double _directTripDistanceKm(
    PlaceLocation origin,
    PlaceLocation destination,
  ) => FareCalculator.calculate(
    origin: origin,
    destination: destination,
    category: _categoryCtrl.text,
  ).distanceKm;

  void _showInvalidTripDistance() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Origem e destino parecem estar longe demais. Confira os endereços selecionados.',
        ),
      ),
    );
  }

  List<LatLng> _routeCameraPoints() => [
    if (_origin != null) LatLng(_origin!.lat, _origin!.lng),
    if (_destination != null) LatLng(_destination!.lat, _destination!.lng),
    ..._route.map((point) => LatLng(point.lat, point.lng)),
  ];

  void _moveCamera(LatLng center, double zoom) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        _mapController.move(center, zoom);
      } catch (_) {
        // O mapa ainda pode estar montando no primeiro frame.
      }
    });
  }

  Future<void> _useCurrentLocation() async {
    if (_locationLoading || !mounted) return;
    setState(() {
      _locationLoading = true;
      _locationFailureMessage = null;
    });
    try {
      final snapshot = await PerfMonitor.measure(
        'gps_get_position',
        () => _location.getCurrentLocation(
          onCachedLocation: _applyCachedLocation,
          reverseGeocode: _maps.reverseGeocodeDetails,
        ),
        category: PerfCategory.location,
      );
      if (!mounted) return;
      final position = snapshot.position;
      final address = _formattedCurrentAddress(snapshot.address);
      _originCtrl.text = address ?? 'Minha localização atual';
      final origin = PlaceLocation(
        lat: position.latitude,
        lng: position.longitude,
        formattedAddress: address,
      );
      setState(() {
        _locationReady = true;
        _locationLoading = false;
        _locationFailureMessage = null;
        _currentLatLng = LatLng(position.latitude, position.longitude);
      });
      await _onOriginSelected(origin);
      _moveCamera(LatLng(position.latitude, position.longitude), 15);
      await PerfMonitor.measure(
        'nearby_drivers_refresh',
        () => _refreshNearbyDrivers(),
        category: PerfCategory.api,
      );
    } catch (error) {
      if (!mounted) return;
      final message = _locationFailureMessageFor(error);
      setState(() {
        _locationLoading = false;
        _locationFailureMessage = message;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  void _applyCachedLocation(CurrentLocationSnapshot snapshot) {
    if (!mounted) return;
    final position = snapshot.position;
    final address = _formattedCurrentAddress(snapshot.address);
    final latLng = LatLng(position.latitude, position.longitude);
    final location = PlaceLocation(
      lat: position.latitude,
      lng: position.longitude,
      formattedAddress: address,
    );
    _originCtrl.text = address ?? 'Minha localização atual';
    setState(() {
      _locationReady = true;
      _locationLoading = false;
      _currentLatLng = latLng;
      _origin = location;
    });
    _moveCamera(latLng, 15);
  }

  String? _formattedCurrentAddress(String? address) {
    if (address == null || address.trim().isEmpty) return null;
    return normalizeAddressText(address);
  }

  String _locationFailureMessageFor(Object error) {
    final details = error.toString().toLowerCase();
    if (details.contains('localização desativada')) {
      return 'O GPS do aparelho está desativado. Ative-o e tente novamente.';
    }
    if (details.contains('permissão negada permanentemente')) {
      return 'O acesso à localização está bloqueado. Permita-o nas configurações do app.';
    }
    if (details.contains('permissão de localização negada')) {
      return 'Permita que o app acesse sua localização e tente novamente.';
    }
    if (error is TimeoutException) {
      return 'Não foi possível obter uma posição GPS. Verifique o sinal e tente novamente.';
    }
    return 'Não foi possível obter sua localização. Confira o GPS e a permissão do app.';
  }

  Future<void> _refreshNearbyDrivers() async {
    final current = _currentLatLng;
    if (!_shouldPollNearbyDrivers ||
        current == null ||
        _nearbyAuthFailed ||
        _nearbyDriversLoading ||
        _homeListIsScrolling) {
      return;
    }
    _nearbyDriversLoading = true;
    try {
      final drivers = await _maps.getNearbyDrivers(
        lat: current.latitude,
        lng: current.longitude,
      );
      if (!mounted ||
          !_shouldPollNearbyDrivers ||
          _nearbyDriversEqual(drivers)) {
        return;
      }
      _pendingNearbyDrivers = List<NearbyDriver>.unmodifiable(drivers);
      _scheduleNearbyDriversUpdate();
    } on NearbyDriversAuthError {
      _nearbyDriversTimer?.cancel();
      _nearbyDriversTimer = null;
      if (!mounted) return;
      // Nearby drivers are decorative; keep Home usable when this endpoint
      // rejects the session.
      if (_homeListIsScrolling) {
        _nearbyAuthFailed = true;
      } else {
        setState(() => _nearbyAuthFailed = true);
      }
    } catch (error, stack) {
      AppLogger.warn(
        'ClientHomeScreen',
        'Não foi possível atualizar motoristas próximos.',
        error: error,
        stack: stack,
      );
    } finally {
      _nearbyDriversLoading = false;
    }
  }

  void _scheduleNearbyDriversUpdate() {
    if (_homeListIsScrolling ||
        _nearbyDriversUpdateScheduled ||
        _pendingNearbyDrivers == null) {
      return;
    }
    _nearbyDriversUpdateScheduled = true;
    WidgetsBinding.instance.endOfFrame.then((_) {
      _nearbyDriversUpdateScheduled = false;
      _applyPendingNearbyDrivers();
    });
  }

  void _applyPendingNearbyDrivers() {
    if (!mounted || _homeListIsScrolling) return;
    final pending = _pendingNearbyDrivers;
    if (pending == null) return;
    _pendingNearbyDrivers = null;
    if (_nearbyDriversEqual(pending)) return;
    setState(() => _nearbyDrivers = pending);
  }

  bool get _shouldPollNearbyDrivers =>
      mounted &&
      _startupRecoveryReady &&
      _locationReady &&
      !_destinationSearchOpen &&
      !_destinationPanelOpen &&
      !_universalSearchOpen &&
      _destination == null &&
      !_restoringActiveService &&
      _trackingRequestId == null &&
      _requeuedRequestId == null &&
      (WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);

  bool _nearbyDriversEqual(List<NearbyDriver> drivers) {
    if (drivers.length != _nearbyDrivers.length) return false;
    for (var index = 0; index < drivers.length; index++) {
      final next = drivers[index];
      final previous = _nearbyDrivers[index];
      if (next.id != previous.id ||
          next.vehicle != previous.vehicle ||
          next.lat != previous.lat ||
          next.lng != previous.lng) {
        return false;
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.openTransportRequest &&
        _trackingRequestId == null &&
        ApiConfig.requireDatabaseLayouts &&
        _layoutLoading &&
        !_layout.fromDatabase) {
      return Scaffold(
        backgroundColor: BrandColors.background,
        body: Center(child: const ClientHomeSkeleton()),
      );
    }
    final service = context.watch<ServiceProvider>();
    ServiceRequest? trackingRequest;
    if (_trackingRequestId != null) {
      trackingRequest = service.currentRequest?.id == _trackingRequestId
          ? service.currentRequest
          : _findRequest(service.requests, _trackingRequestId!) ??
                (widget.initialTrackingRequest?.id == _trackingRequestId
                    ? widget.initialTrackingRequest
                    : null);
    }
    final tracking = _trackingRequestId != null;
    final currentUri = GoRouter.of(
      context,
    ).routerDelegate.currentConfiguration.uri;
    if (currentUri.queryParameters['ratingDone'] == '1' &&
        _trackingRequestId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _trackingTimer?.cancel();
        _passengerLocationTimer?.cancel();
        _gpsDiagnosticsTimer?.cancel();
        _syncTrackingSocket(null);
        setState(() => _trackingRequestId = null);
        _startCompassTracking();
        context.go('/client/home');
      });
    }
    final shouldOpenCardPayment =
        trackingRequest?.status == 'COMPLETED' &&
        trackingRequest?.paymentMethod == 'MERCADOPAGO_CARD' &&
        trackingRequest?.paymentStatus != 'PAID';
    final canOpenRideRating =
        trackingRequest != null &&
        canRateCompletedRide(
          status: trackingRequest.status,
          paymentStatus: trackingRequest.paymentStatus,
        );
    if (trackingRequest?.status == 'COMPLETED' &&
        currentUri.path == '/client/home' &&
        currentUri.queryParameters['ratingDone'] != '1' &&
        (shouldOpenCardPayment || canOpenRideRating) &&
        _ratingRouteOpenedForServiceId != trackingRequest!.id &&
        _ratingNavigationScheduledForServiceId != trackingRequest.id) {
      final completedServiceId = trackingRequest.id;
      _ratingNavigationScheduledForServiceId = completedServiceId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_ratingNavigationScheduledForServiceId == completedServiceId) {
          _ratingNavigationScheduledForServiceId = null;
        }
        if (_trackingRequestId != completedServiceId) return;
        final uri = GoRouter.of(
          context,
        ).routerDelegate.currentConfiguration.uri;
        if (uri.path != '/client/home' ||
            uri.queryParameters['ratingDone'] == '1') {
          return;
        }
        final currentService = context.read<ServiceProvider>();
        final latestRequest =
            currentService.currentRequest?.id == completedServiceId
            ? currentService.currentRequest
            : _findRequest(currentService.requests, completedServiceId) ??
                  trackingRequest;
        final openCardPayment =
            latestRequest?.status == 'COMPLETED' &&
            latestRequest?.paymentMethod == 'MERCADOPAGO_CARD' &&
            latestRequest?.paymentStatus != 'PAID';
        final openRating =
            latestRequest != null &&
            canRateCompletedRide(
              status: latestRequest.status,
              paymentStatus: latestRequest.paymentStatus,
            );
        if (!openCardPayment && !openRating) return;
        _ratingRouteOpenedForServiceId = completedServiceId;
        context.go(
          openCardPayment
              ? '/client/card-payment/$completedServiceId'
              : '/client/rating/$completedServiceId',
        );
      });
    }
    final showBottomNavigation =
        currentUri.path == '/client/home' &&
        !tracking &&
        !_destinationPanelOpen &&
        (_destinationSearchOpen || _destination == null);
    final homeDocument = _layout.document;
    final usesNativeHomeNavigationSlot =
        homeDocument != null &&
        (_currentLatLng == null || _destinationPanelOpen);

    return PerfReportOverlay(
      child: Scaffold(
        backgroundColor: BrandColors.background,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (widget.openTransportRequest &&
                _destinationSearchOpen &&
                !tracking &&
                homeDocument == null)
              Positioned.fill(
                child: _buildMap(height: MediaQuery.sizeOf(context).height),
              ),
            SafeArea(
              bottom: false,
              child: tracking
                  ? _trackingLayout(trackingRequest)
                  : _universalSearchOpen
                  ? _buildUniversalSearchLayout()
                  : _destination != null &&
                        !_destinationSearchOpen &&
                        !_destinationPanelOpen
                  ? _buildRideRequestLayout(
                      service: service,
                      homeDocument: homeDocument,
                      currentUri: currentUri,
                      showBottomNavigation: showBottomNavigation,
                    )
                  : _destinationSearchOpen && !tracking
                  ? _buildDestinationSearch()
                  : homeDocument != null &&
                        (_currentLatLng == null || _destinationPanelOpen)
                  ? LayoutDocumentRenderer(
                      document: homeDocument,
                      scrollController: _pageScrollController,
                      nativeSlots: _homeDocumentSlots(
                        service: service,
                        currentUri: currentUri,
                        showBottomNavigation: showBottomNavigation,
                      ),
                      states: {
                        'destinationSearchOpen': _destinationSearchOpen,
                        'destinationPanelOpen': _destinationPanelOpen,
                        'hasDestination': _destination != null,
                        'editingLocations': _editingLocations,
                        'showBottomNavigation': showBottomNavigation,
                      },
                    )
                  : _destinationPanelOpen
                  ? Column(
                      children: [
                        AnimatedContainer(
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeOutCubic,
                          height: MediaQuery.sizeOf(context).height * 0.22,
                          child: _buildMap(),
                        ),
                        Expanded(
                          child: SlideTransition(
                            position:
                                Tween<Offset>(
                                  begin: const Offset(0, 1),
                                  end: Offset.zero,
                                ).animate(
                                  CurvedAnimation(
                                    parent: _panelController,
                                    curve: Curves.easeOutCubic,
                                  ),
                                ),
                            child: _buildDestinationPanel(),
                          ),
                        ),
                      ],
                    )
                  : _currentLatLng != null
                  ? ClientStoreDiscoverySection(
                      lat: _currentLatLng!.latitude,
                      lng: _currentLatLng!.longitude,
                      includeAllPlaces: true,
                      homeMapHeader: _buildPassengerHomeMap(),
                      afterCategoryCards: _buildPassengerHomeQuickActions(),
                      homeScrollController: _pageScrollController,
                      onHomeScrollActivityChanged:
                          _onHomeListScrollActivityChanged,
                      onUniversalSearchRequested: () =>
                          unawaited(_openUniversalSearchFromHome()),
                    )
                  : SingleChildScrollView(
                      controller: _pageScrollController,
                      padding: const EdgeInsets.only(bottom: 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if ((!_destinationSearchOpen || tracking))
                            !tracking &&
                                    !_destinationPanelOpen &&
                                    _destination == null
                                ? _buildPassengerHomeMap()
                                : _buildMap(),
                          if (_destinationSearchOpen && !tracking)
                            _buildDestinationSearch()
                          else if (!tracking && !_destinationPanelOpen)
                            _buildPassengerHomeContent(),
                        ],
                      ),
                    ),
            ),
          ],
        ),
        bottomNavigationBar:
            showBottomNavigation &&
                (_universalSearchOpen ||
                    _destinationSearchOpen ||
                    !usesNativeHomeNavigationSlot)
            ? _homeBottomNavigation(currentUri)
            : null,
      ),
    );
  }

  Widget _buildPassengerHomeMap({LayoutDocumentNode? layout}) {
    final props = layout?.props ?? const {};
    final top =
        (props['locationTop'] as num?)?.toDouble().clamp(0, 64).toDouble() ??
        12.0;
    final height =
        (props['locationHeight'] as num?)
            ?.toDouble()
            .clamp(44, 72)
            .toDouble() ??
        60.0;
    final radius =
        (props['locationRadius'] as num?)?.toDouble().clamp(0, 32).toDouble() ??
        18.0;
    final surface = props['locationSurface'] is String
        ? RideOption.parseHex(
            props['locationSurface'] as String,
            fallback: Theme.of(context).colorScheme.surface,
          )
        : Theme.of(context).colorScheme.surface;

    return Stack(
      children: [
        _buildMap(height: 300),
        Positioned(
          top: top,
          left: AppAppearance.layoutSize2,
          right: AppAppearance.layoutSize2,
          child: Material(
            color: surface,
            elevation: 3,
            borderRadius: BorderRadius.circular(radius),
            child: SizedBox(
              height: height,
              child: ClientUniversalSearchField(
                key: const ValueKey('client-home-search'),
                readOnly: true,
                onTap: () => unawaited(_openUniversalSearchFromHome()),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPassengerHomeContent() => Container(
    width: double.infinity,
    decoration: const BoxDecoration(
      color: BrandColors.surface,
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppAppearance.radiusSheet),
      ),
    ),
    padding: EdgeInsets.fromLTRB(
      AppAppearance.pageGutter(context),
      18,
      AppAppearance.pageGutter(context),
      20,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildPassengerHomeQuickActions(),
        const SizedBox(height: 24),
        _buildHomeLocationPrompt(),
      ],
    ),
  );

  Widget _buildRideRequestLayout({
    required ServiceProvider service,
    required LayoutDocumentNode? homeDocument,
    required Uri currentUri,
    required bool showBottomNavigation,
  }) {
    final panelStates = {
      'destinationSearchOpen': _destinationSearchOpen,
      'destinationPanelOpen': _destinationPanelOpen,
      'hasDestination': _destination != null,
      'editingLocations': _editingLocations,
      'showBottomNavigation': showBottomNavigation,
    };
    final nativeSlots = _homeDocumentSlots(
      service: service,
      currentUri: currentUri,
      showBottomNavigation: showBottomNavigation,
    );
    nativeSlots['map'] = (_, _) => const SizedBox.shrink();
    final panelDocument = _rideRequestPanelDocument(homeDocument, panelStates);
    final panel = panelDocument == null
        ? Container(
            key: const ValueKey('client-ride-request-panel'),
            decoration: const BoxDecoration(
              color: BrandColors.surface,
              borderRadius: BorderRadius.vertical(
                top: Radius.circular(AppAppearance.radiusSheet),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(2, 2, 2, 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_layout.blocks.isNotEmpty && !widget.openTransportRequest)
                  BlockRenderer(
                    layout: _layout,
                    builders: _homeBlockBuilders,
                    hasDestination: _destination != null,
                  )
                else ...[
                  _buildRouteSummary(),
                  const SizedBox(height: 16),
                  if (!_editingLocations) ...[
                    const SizedBox(height: 4),
                    _buildRideOptions(),
                    const SizedBox(height: 4),
                    if (_selectedRide != null) _buildPaymentMethodSelector(),
                    _buildRidePreferences(),
                  ],
                ],
                _buildRideActions(service),
              ],
            ),
          )
        : LayoutDocumentRenderer(
            document: panelDocument,
            nativeSlots: nativeSlots,
            states: panelStates,
          );
    return MapWithDynamicPanel(
      key: const ValueKey('client-ride-request-layout'),
      mapBuilder: (_, constraints) => _buildMap(height: constraints.maxHeight),
      panel: panel,
    );
  }

  LayoutDocumentNode? _rideRequestPanelDocument(
    LayoutDocumentNode? document,
    Map<String, bool> states,
  ) {
    if (document == null) return null;

    LayoutDocumentNode? panelRoot = document;
    if (document.type == 'stack') {
      panelRoot = null;
      for (final child in document.children) {
        if (child.type != 'positioned' && child.isVisible(states)) {
          panelRoot = child;
          break;
        }
      }
    }

    if (panelRoot?.type == 'scroll_view' && panelRoot!.children.length == 1) {
      return panelRoot.children.single;
    }
    return panelRoot;
  }

  Widget _buildPassengerHomeQuickActions() => Row(
    key: const ValueKey('client-home-quick-actions'),
    children: [
      Expanded(
        child: _passengerHomeAction(
          key: const ValueKey('client-home-ride-action'),
          imageAssetPath: 'assets/icon/icone2/geolocalizador.webp',
          title: 'Pedir transporte',
          subtitle: 'Encontre um carro ou moto',
          onTap: () => context.go('/client/home?rideRequest=carro'),
        ),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: _passengerHomeAction(
          key: const ValueKey('client-home-explore-action'),
          imageAssetPath: 'assets/icon/icone2/endereco.webp',
          title: 'Explorar lugares',
          subtitle: 'Lojas e serviços próximos',
          onTap: () => context.push('/client/explore'),
        ),
      ),
    ],
  );

  Widget _buildHomeLocationPrompt() => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
    ),
    child: Row(
      children: [
        Icon(
          _locationLoading
              ? Icons.location_searching_rounded
              : Icons.location_off_outlined,
          color: BrandColors.primary,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            _locationLoading
                ? 'Buscando sua localização...'
                : _locationFailureMessage ??
                      'Localizando você para mostrar lojas e serviços próximos.',
            style: const TextStyle(
              color: BrandColors.ink,
              fontWeight: AppAppearance.fontWeightSemiBold,
            ),
          ),
        ),
        TextButton(
          onPressed: _locationLoading ? null : _useCurrentLocation,
          child: _locationLoading
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: AppAppearance.layoutSize2,
                  ),
                )
              : const Text('Tentar novamente'),
        ),
      ],
    ),
  );

  Widget _passengerHomeAction({
    required Key key,
    required String imageAssetPath,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) => Material(
    color: Theme.of(context).colorScheme.surface,
    borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
    child: InkWell(
      key: key,
      borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      title,
                      maxLines: 1,
                      style: const TextStyle(
                        color: BrandColors.ink,
                        fontSize: AppAppearance.fontSizeBody,
                        fontWeight: AppAppearance.fontWeightExtraBold,
                      ),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    subtitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: BrandColors.muted,
                      fontSize: AppAppearance.fontSizeCaptionSmall,
                      height: 1.25,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 4),
            RemoteAssetImage(
              assetPath: imageAssetPath,
              width: 44,
              height: 44,
              fit: BoxFit.contain,
              excludeFromSemantics: true,
              fallbackToLocal: false,
              errorBuilder: (_, _, _) => const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _buildMap({double? height}) {
    final service = context.read<ServiceProvider>();
    final requestId = _trackingRequestId;
    final trackedRequest = requestId == null
        ? null
        : service.currentRequest?.id == requestId
        ? service.currentRequest
        : _findRequest(service.requests, requestId);
    final trackedDriver = trackedRequest?.assignedDriver;
    final origin = _origin;
    final currentLocation = _currentLatLng;
    final originMatchesCurrentLocation =
        origin != null &&
        currentLocation != null &&
        (origin.lat - currentLocation.latitude).abs() < 0.00005 &&
        (origin.lng - currentLocation.longitude).abs() < 0.00005;
    final markers = <Marker>[
      if (origin != null && !originMatchesCurrentLocation)
        homeMapOriginCard(
          point: LatLng(origin.lat, origin.lng),
          semanticLabel: 'Origem',
        ),
      if (_destination != null)
        homeMapDestinationCard(
          point: LatLng(_destination!.lat, _destination!.lng),
          semanticLabel: 'Destino',
        ),
    ];
    final arrivalGuidanceLine = rideArrivalGuidanceRoute(
      status: trackedRequest?.status ?? '',
      walkingRoute: _arrivalWalkingRoute,
    );
    final isTrackingRide = _trackingRequestId != null;
    final trackingDriverPosition =
        _liveDriverPosition ??
        (trackedDriver?.lat != null && trackedDriver?.lng != null
            ? LatLng(trackedDriver!.lat!, trackedDriver.lng!)
            : null);
    final trackingDriverUpdatedAt =
        _liveDriverPositionUpdatedAt ?? trackedDriver?.locationUpdatedAt;
    final trackingRoute = trackedRequest?.status == 'IN_PROGRESS'
        ? _passengerTripRoute
        : trackedRequest?.status == 'ARRIVED'
        ? const <LatLng>[]
        : _pickupRoute;
    final trackingRouteMatch = trackingDriverPosition == null
        ? null
        : matchLocationToRoute(trackingDriverPosition, trackingRoute);
    final trackingDriverHeading =
        _liveDriverHeading ??
        trackingRouteMatch?.heading ??
        trackedDriver?.heading;
    final displayedDriverPosition =
        trackingRouteMatch?.point ?? trackingDriverPosition;
    final routePoints = isTrackingRide
        ? const <LatLng>[]
        : _route.map((point) => LatLng(point.lat, point.lng)).toList();
    final vehicleMarkers = <MapboxVehicleMarker>[
      // Ícones de motoristas próximos somem ao traçar a rota (destino
      // escolhido) para não poluir a visualização do trajeto.
      if (_trackingRequestId == null && _destination == null)
        ..._nearbyDrivers.map(
          (driver) => homeMapVehicleMarker(
            id: 'driver-${driver.id}',
            point: LatLng(driver.lat, driver.lng),
            vehicleType: driver.vehicle,
            title: driver.vehicle == 'moto' ? 'Moto' : 'Carro',
          ),
        ),
      if (trackedDriver != null &&
          trackedDriver.lat != null &&
          trackedDriver.lng != null)
        homeMapVehicleMarker(
          id: 'assigned-driver',
          point: displayedDriverPosition!,
          vehicleType: trackedDriver.vehicleType,
          title: trackedDriver.vehicleType == 'moto' ? 'Moto' : 'Carro',
          heading: trackingDriverHeading ?? trackingRouteMatch?.heading,
          positionUpdatedAt: trackingDriverUpdatedAt,
          pulsing: true,
          keepUpright: isTrackingRide,
          routePointsForSnapping: trackingRoute,
        ),
    ];
    final trackingCameraPoints = _trackingCameraPoints(trackedRequest);
    final trackingTarget = trackedRequest == null
        ? null
        : _trackingTarget(trackedRequest);
    final isDriverArrived = trackedRequest?.status == 'ARRIVED';
    final arrivalPassengerLocation = isDriverArrived && trackedRequest != null
        ? _passengerCurrentPosition(trackedRequest)
        : null;
    final isTrackedMotorcycle =
        trackedDriver?.vehicleType.toLowerCase().contains('moto') ?? false;
    const arrivalPassengerMarkerAsset =
        'assets/icon/icone2/ride_radar_pedestrian.webp';
    final arrivalCarMarkerAsset = homeMapVehicleAssetPath(null);
    final arrivalVehicleMarkerAsset = isTrackedMotorcycle
        ? 'assets/icon/icone2/motorcycle.webp'
        : arrivalCarMarkerAsset;
    final cameraFollowPosition = isTrackingRide
        ? rideTrackingCameraFollowPosition(
            status: trackedRequest?.status ?? '',
            driverPosition: displayedDriverPosition,
            pickupPosition: arrivalPassengerLocation ?? trackingTarget,
            manuallyMoved: _trackingMapManuallyMoved,
          )
        : null;
    final cameraFollowHeading = cameraFollowPosition == null
        ? null
        : trackingDriverHeading ?? trackingRouteMatch?.heading;
    final mapRotationDegrees = kDebugMode && isTrackingRide && !isDriverArrived
        ? _readMapRotationDegrees()
        : null;
    final expectedMapRotation = cameraFollowHeading == null
        ? null
        : mapRotationForHeading(cameraFollowHeading);
    final gpsHeading = _rideGpsDiagnostics.lastHeadingDegrees;
    final routeGpsHeadingDelta =
        trackingRouteMatch == null || gpsHeading == null
        ? null
        : shortestAngleDeltaDegrees(trackingRouteMatch.heading, gpsHeading);
    final cameraRotationDelta =
        mapRotationDegrees == null || expectedMapRotation == null
        ? null
        : shortestAngleDeltaDegrees(expectedMapRotation, mapRotationDegrees);
    final cameraFollowZoom = isTrackingRide
        ? rideTrackingCameraFollowZoom(status: trackedRequest?.status ?? '')
        : homeMapFollowZoom;
    final mapFitPoints = isTrackingRide
        ? trackingDriverPosition == null && !_trackingMapManuallyMoved
              ? trackingCameraPoints
              : const <LatLng>[]
        : _destination == null
        ? const <LatLng>[]
        : _routeCameraPoints();
    final trackingNearTarget =
        trackingTarget != null &&
        trackingDriverPosition != null &&
        (trackedRequest?.status == 'ARRIVED' ||
            distanceBetweenMeters(trackingDriverPosition, trackingTarget) <=
                _cameraApproachZoomDistanceM);

    final mapHeight =
        height ??
        (MediaQuery.sizeOf(context).height *
                (_trackingRequestId != null
                    ? .38
                    : (_selectedRide == null ? .52 : .43)))
            .clamp(_trackingRequestId != null ? 280.0 : 320.0, 620.0)
            .toDouble();
    final mapWidget = isDriverArrived && trackedRequest != null
        ? RideRadarMap(
            key: const ValueKey('client-arrival-mapbox-3d'),
            controller: _mapController,
            initialCenter:
                arrivalPassengerLocation ??
                trackingTarget ??
                currentLocation ??
                const LatLng(-5.5058, -47.4537),
            initialZoom: cameraFollowZoom,
            cameraCenter: cameraFollowPosition,
            cameraHeading: cameraFollowHeading,
            cameraUpdatedAt: null,
            cameraPadding: isDriverArrived
                ? mapCameraFollowPaddingForPanel(
                    mapSize: Size(MediaQuery.sizeOf(context).width, mapHeight),
                    panelHeight: 0,
                    panelBottom: 0,
                    pitch: 0,
                  )
                : EdgeInsets.zero,
            routePoints: arrivalGuidanceLine,
            routeColor: AppAppearance.mapArrivalGuidanceColor,
            targetMarkerColor: BrandColors.primary,
            targetMarkerAsset: arrivalVehicleMarkerAsset,
            passengerLocation:
                arrivalPassengerLocation ?? trackingTarget ?? currentLocation,
            targetLocation: displayedDriverPosition,
            passengerMarkerAsset: arrivalPassengerMarkerAsset,
            passengerMarkerBuilder: (_) => RemoteAssetImage(
              assetPath: arrivalPassengerMarkerAsset,
              width: 48,
              height: 48,
              fit: BoxFit.contain,
            ),
            targetMarkerBuilder: (_) => RemoteAssetImage(
              assetPath: arrivalVehicleMarkerAsset,
              width: 48,
              height: 64,
              fit: BoxFit.contain,
            ),
            showMap: widget.showMapTiles,
            isDelivery: false,
            isMotorcycle: isTrackedMotorcycle,
            pitch: rideMapFollowPitch,
          )
        : OsmMap(
            controller: _mapController,
            initialCenter: _currentLatLng ?? const LatLng(-5.5058, -47.4537),
            initialZoom: homeMapZoom,
            cameraFollowPosition: cameraFollowPosition,
            cameraFollowHeading: cameraFollowHeading,
            inferCameraFollowHeadingFromMovement: !isTrackingRide,
            cameraFollowUpdatedAt:
                cameraFollowPosition == null || isDriverArrived
                ? null
                : trackingDriverUpdatedAt,
            cameraFollowZoom: cameraFollowZoom,
            cameraFollowDuration: mapVehiclePositionAnimationDuration,
            cameraFollowPadding: isTrackingRide && !isDriverArrived
                ? mapCameraFollowPaddingForPanel(
                    mapSize: Size(MediaQuery.sizeOf(context).width, mapHeight),
                    panelHeight: 0,
                    panelBottom: 0,
                  )
                : EdgeInsets.zero,
            pitch: isTrackingRide ? rideMapFollowPitch : standardMapPitch,
            fitPoints: mapFitPoints,
            fitPadding: const EdgeInsets.all(48),
            fitMaxZoom: trackingNearTarget ? 19 : homeMapFollowZoom,
            markers: markers,
            vehicleMarkers: vehicleMarkers,
            routePoints: routePoints,
            routeColor: isTrackingRide
                ? AppAppearance.mapTrackingRouteColor
                : _mapAppearance.routeColor,
            routeStrokeWidth: isTrackingRide
                ? AppAppearance.mapTrackingRouteWidth
                : _mapAppearance.routeWidth,
            showTiles: widget.showMapTiles,
            extraPolylines: isTrackingRide && trackedRequest != null
                ? rideTrackingRoutePolylines(
                    toPassenger: _pickupRoute,
                    passengerTrip: _passengerTripRoute,
                    arrivalGuidanceLine: arrivalGuidanceLine,
                    showToPassenger: !const [
                      'ARRIVED',
                      'IN_PROGRESS',
                    ].contains(trackedRequest.status),
                  )
                : const [],
            onUserInteraction: () {
              if (_trackingRequestId != null && !_trackingMapManuallyMoved) {
                setState(() => _trackingMapManuallyMoved = true);
              }
            },
            myLocationEnabled: _locationReady,
            myLocation: _currentLatLng,
          );
    return SizedBox(
      height: mapHeight,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(
          bottom: Radius.circular(AppAppearance.radiusSheet),
        ),
        child: Stack(
          key: const ValueKey('client-map-control-overlay'),
          children: [
            Positioned.fill(child: mapWidget),
            if (kDebugMode &&
                _trackingRequestId != null &&
                const [
                  'ACCEPTED',
                  'MISSED_PICKUP',
                  'ARRIVED',
                  'IN_PROGRESS',
                ].contains(_lastTrackingStatus))
              Positioned(
                top: 8,
                left: 12,
                right: 76,
                child: RideGpsDiagnosticsPanel(
                  diagnostics: _rideGpsDiagnostics,
                  webSocketConnected: _trackingWs?.connected ?? false,
                  now: DateTime.now().toUtc(),
                  routeHeadingDegrees: trackingRouteMatch?.heading,
                  mapRotationDegrees: mapRotationDegrees,
                  targetRotationDegrees: expectedMapRotation,
                  routeGpsHeadingDeltaDegrees: routeGpsHeadingDelta,
                  cameraRotationDeltaDegrees: cameraRotationDelta,
                ),
              ),
            if (_trackingRequestId != null && _trackingMapManuallyMoved)
              Positioned(
                top: MediaQuery.viewPaddingOf(context).top + 12,
                right: 16,
                child: FilledButton.icon(
                  onPressed: () =>
                      setState(() => _trackingMapManuallyMoved = false),
                  icon: const Icon(Icons.my_location_rounded),
                  label: Text(
                    isDriverArrived
                        ? 'Voltar ao ponto de embarque'
                        : 'Voltar a acompanhar o motorista',
                  ),
                  style: AppAppearance.filledButtonStyle(
                    minimumSize: const Size(48, 48),
                    backgroundColor: BrandColors.primary,
                    foregroundColor: AppAppearance.paletteWhite,
                  ),
                ),
              ),
            if (isDriverArrived &&
                trackedRequest != null &&
                trackedDriver != null)
              Positioned(
                top: 8,
                left: 16,
                child: Material(
                  color: AppAppearance.surface,
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusLarge,
                  ),
                  child: SizedBox(
                    width: 156,
                    child: RideRadarFindButton(
                      rideId: trackedRequest.id,
                      category: trackedRequest.category,
                      compact: true,
                    ),
                  ),
                ),
              ),
            if (_trackingRequestId == null &&
                _destination == null &&
                !_destinationSearchOpen &&
                !_destinationPanelOpen)
              Positioned(
                left: 16,
                bottom: 16,
                child: _buildHomeNotificationsButton(),
              ),

            if (_trackingRequestId == null &&
                _destination == null &&
                !_destinationPanelOpen)
              Positioned(
                right: 16,
                bottom: 80,
                child: FloatingActionButton.small(
                  key: const ValueKey('passenger-compass-follow-control'),
                  heroTag: 'follow_mode',
                  onPressed: _toggleFollowMode,
                  backgroundColor: _followModeEnabled
                      ? BrandColors.primary
                      : AppAppearance.paletteWhite,
                  foregroundColor: _followModeEnabled
                      ? AppAppearance.paletteWhite
                      : BrandColors.primary,
                  child: Icon(
                    _followModeEnabled
                        ? Icons.navigation_rounded
                        : Icons.explore_off_rounded,
                  ),
                ),
              ),
            if (_destination == null && !_destinationPanelOpen)
              Positioned(
                right: 16,
                bottom: 16,
                child: FloatingActionButton.small(
                  heroTag: 'recenter',
                  onPressed: _locationLoading ? null : _useCurrentLocation,
                  backgroundColor: AppAppearance.surface,
                  foregroundColor: BrandColors.primary,
                  child: _locationLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: AppAppearance.layoutSize2,
                          ),
                        )
                      : const Icon(Icons.my_location_rounded),
                ),
              ),
            if (_routeLoading) const Center(child: CircularProgressIndicator()),
          ],
        ),
      ),
    );
  }

  Widget _pickupLocationPhoto(ServiceRequest request) {
    final pickupLocation = request.pickupPhotoLocation;
    return KeyedSubtree(
      key: _pickupLocationPhotoKey,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
        child: _pickupStreetPhoto(pickupLocation.lat, pickupLocation.lng),
      ),
    );
  }

  Future<void> _scrollToPickupLocationPhoto() async {
    final photoContext = _pickupLocationPhotoKey.currentContext;
    if (photoContext == null) return;

    await Scrollable.ensureVisible(
      photoContext,
      alignment: 0.15,
      duration: const Duration(milliseconds: 450),
      curve: Curves.easeOutCubic,
    );
  }

  // ignore: unused_element
  Widget _buildMapRouteInfo() {
    final distance = _fareEstimate?.distanceKm ?? 0;
    final routeText = distance > 0
        ? '${distance.toStringAsFixed(1)} km'
        : 'Calculando rota...';
    final minutes = _tripMinutes();

    Widget vehicleCard({
      required IconData icon,
      required Color color,
      required String label,
      required String category,
    }) => Expanded(
      child: GestureDetector(
        onTap: () => _chooseRide(category == 'moto' ? 1 : 0, category),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: AppAppearance.surface.withValues(alpha: .97),
            borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
            boxShadow: const [AppAppearance.componentShadow23],
          ),
          child: Row(
            children: [
              Icon(icon, size: 20, color: color),
              const SizedBox(width: 7),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeCaptionSmall,
                        fontWeight: AppAppearance.fontWeightExtraBold,
                      ),
                    ),
                    Text(
                      _fareLabel(category),
                      style: TextStyle(
                        fontSize: AppAppearance.fontSizeBody,
                        fontWeight: AppAppearance.fontWeightBlack,
                        color: color,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Icon(
                          Icons.route_rounded,
                          size: 11,
                          color: BrandColors.muted,
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            routeText,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: AppAppearance.fontSizeMicro,
                              color: BrandColors.muted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 7),
                        Icon(
                          Icons.schedule_rounded,
                          size: 11,
                          color: BrandColors.muted,
                        ),
                        const SizedBox(width: 3),
                        Flexible(
                          child: Text(
                            '$minutes min',
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: AppAppearance.fontSizeMicro,
                              color: BrandColors.muted,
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
    );

    return Column(
      children: [
        Row(
          children: [
            vehicleCard(
              icon: Icons.directions_car_rounded,
              color: AppAppearance.primary,
              label: 'Carro',
              category: 'carro',
            ),
            const SizedBox(width: 7),
            vehicleCard(
              icon: Icons.two_wheeler_rounded,
              color: BrandColors.primary,
              label: 'Moto',
              category: 'moto',
            ),
          ],
        ),
      ],
    );
  }

  double _normalizeCompassHeading(double heading) {
    var normalized = heading % 360;
    if (normalized < 0) normalized += 360;
    return normalized;
  }

  void _applyMapRotation() {
    if (_mapRotationUpdateQueued) return;
    _mapRotationUpdateQueued = true;
    WidgetsBinding.instance.scheduleFrameCallback((_) {
      _mapRotationUpdateQueued = false;
      if (!mounted || _trackingRequestId != null || _homeListIsScrolling) {
        return;
      }
      try {
        final camera = _mapController.camera;
        _mapController.moveAndRotate(camera.center, camera.zoom, _mapRotation);
      } catch (_) {
        // O mapa ainda pode estar montando no primeiro frame.
      }
    });
  }

  /// Direção do aparelho (0 = norte, horário) compensando a inclinação.
  ///
  /// O magnetômetro sozinho só descreve o campo no plano do celular; com o
  /// aparelho em pé (uso normal) isso gira o mapa de cabeça para baixo. Para
  /// corrigir usamos o acelerômetro como "para cima", projetamos o campo
  /// magnético no plano horizontal (norte) e medimos o ângulo da direção
  /// frente do aparelho — o topo (+Y) quando deitado, o olhar (-Z) quando em
  /// pé — contra o norte. Devolve `null` quando o sensor não dá leitura útil.
  double? _tiltCompensatedHeading(MagnetometerEvent mag) {
    // "Para cima" no sistema de coordenadas do aparelho. Sem gravidade
    // disponível assumimos o celular deitado (Z para cima).
    double ux = 0, uy = 0, uz = 1;
    final gravity = _lastGravity;
    if (gravity != null) {
      final norm = math.sqrt(
        gravity.x * gravity.x + gravity.y * gravity.y + gravity.z * gravity.z,
      );
      if (norm > 1) {
        ux = gravity.x / norm;
        uy = gravity.y / norm;
        uz = gravity.z / norm;
      }
    }

    // Norte = componente horizontal do campo magnético.
    final vertical = mag.x * ux + mag.y * uy + mag.z * uz;
    var nx = mag.x - vertical * ux;
    var ny = mag.y - vertical * uy;
    var nz = mag.z - vertical * uz;
    final northNorm = math.sqrt(nx * nx + ny * ny + nz * nz);
    if (northNorm < 1e-6) return null; // campo quase paralelo à gravidade.
    nx /= northNorm;
    ny /= northNorm;
    nz /= northNorm;

    // Leste = norte × cima (sistema de referência do aparelho).
    final ex = ny * uz - nz * uy;
    final ey = nz * ux - nx * uz;
    final ez = nx * uy - ny * ux;

    // Frente do aparelho: escolhe +Y (topo) ou -Z (olhar, atrás da tela),
    // o que tiver maior projeção horizontal. Os dois apontam para a mesma
    // direção no plano, então a troca não pula.
    final double fx, fy, fz;
    if (1 - uy * uy >= 1 - uz * uz) {
      fx = -ux * uy;
      fy = 1 - uy * uy;
      fz = -uz * uy;
    } else {
      fx = uz * ux;
      fy = uz * uy;
      fz = uz * uz - 1;
    }

    return _normalizeCompassHeading(
      math.atan2(fx * ex + fy * ey + fz * ez, fx * nx + fy * ny + fz * nz) *
          180 /
          math.pi,
    );
  }

  /// Suaviza por menor arco para não "dar a volta" ao cruzar 0°/360°.
  double _smoothHeadingToward(double heading) {
    var delta = heading - _currentCompassHeading;
    if (delta > 180) delta -= 360;
    if (delta < -180) delta += 360;
    return _normalizeCompassHeading(_currentCompassHeading + delta * 0.2);
  }

  void _startCompassTracking() {
    if (!_followModeEnabled ||
        _trackingRequestId != null ||
        _homeListIsScrolling) {
      _stopCompassTracking();
      return;
    }
    _compassSubscription?.cancel();
    _gravitySubscription?.cancel();
    _compassPrimed = false;
    try {
      // A gravidade permite compensar a inclinação do aparelho; sem ela a
      // rotação do mapa sai errada quando o celular não está deitado.
      _gravitySubscription = accelerometerEventStream().listen(
        (event) => _lastGravity = event,
        onError: (_) {
          // Sem acelerômetro usamos o fallback "celular deitado".
        },
      );
      _compassSubscription = magnetometerEventStream().listen(
        (event) {
          if (!mounted || _trackingRequestId != null || _homeListIsScrolling) {
            return;
          }
          final heading = _tiltCompensatedHeading(event);
          if (heading == null) return;
          // Primeira leitura cola direto; as seguintes suavizam.
          final nextHeading = _compassPrimed
              ? _smoothHeadingToward(heading)
              : heading;
          _compassPrimed = true;
          _currentCompassHeading = nextHeading;
          // O flutter_map gira o conteúdo no sentido horário; para manter
          // a direção do aparelho apontando para o topo a rotação é o
          // negativo do rumo (mesma convenção do -heading do motorista).
          _mapRotation = -nextHeading;
          _applyMapRotation();
        },
        onError: (_) {
          // O sensor pode não estar disponível em alguns dispositivos ou ambientes.
        },
      );
    } catch (_) {
      // Alguns aparelhos e emuladores não expõem o magnetômetro.
    }
  }

  void _stopCompassTracking() {
    _compassSubscription?.cancel();
    _compassSubscription = null;
    _gravitySubscription?.cancel();
    _gravitySubscription = null;
    _lastGravity = null;
    _compassPrimed = false;
  }

  void _toggleFollowMode() {
    if (_trackingRequestId != null) return;
    setState(() {
      _followModeEnabled = !_followModeEnabled;
    });

    if (_followModeEnabled) {
      _startCompassTracking();
      return;
    }

    _stopCompassTracking();
    _mapRotation = 0;
    _applyMapRotation();
  }

  Widget _buildRouteSummary({
    LayoutBlock? destinationBlock,
    LayoutBlock? routeBlock,
  }) {
    if (_destinationSearchOpen) return _buildDestinationSearch();
    if (_editingLocations) return _buildEditLocations();
    if (_destination != null) return _buildTripSummary(routeBlock);
    return _buildDestinationHome(destinationBlock);
  }

  Widget _buildDestinationHome([LayoutBlock? block]) => Column(
    key: _destinationHomeKey,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        block?.title ?? 'Para onde vamos hoje ?',
        style: TextStyle(
          fontSize: AppAppearance.fontSizeHeading,
          fontWeight: AppAppearance.fontWeightBlack,
          color: BrandColors.ink,
          letterSpacing: -.7,
        ),
      ),

      const SizedBox(height: 10),
      _destinationField(
        hint:
            block?.textOr(
              ' Seviço Produto ou destino   rua, número ou local',
              'placeholder',
            ) ??
            ' Seviço Produto ou destino   rua, número ou local',
      ),
      const SizedBox(height: 10),
      LayoutBuilder(
        builder: (context, constraints) {
          const gap = 10.0;
          final cardWidth = (constraints.maxWidth - gap * 2) / 3;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              _placeShortcut(
                Icons.local_pharmacy_rounded,
                'Farmácias',
                'farmácia',
                width: cardWidth,
              ),
              _placeShortcut(
                Icons.local_hospital_rounded,
                'Hospitais',
                'hospital',
                width: cardWidth,
              ),
              _placeShortcut(
                Icons.local_grocery_store_rounded,
                'Mercados',
                'supermercado',
                width: cardWidth,
              ),
              _placeShortcut(
                Icons.restaurant_rounded,
                'Restaurantes',
                'restaurante',
                width: cardWidth,
              ),
              _placeShortcut(
                Icons.storefront_rounded,
                'Comércios',
                'comércio',
                width: cardWidth,
              ),
              _placeShortcut(
                Icons.local_gas_station_rounded,
                'Postos',
                'posto',
                width: cardWidth,
              ),
            ],
          );
        },
      ),
    ],
  );

  Widget _destinationField({
    Key? key,
    bool autofocus = false,
    String hint = ' Seviço Produto ou destino   rua, número ou local',
    VoidCallback? onTap,
    bool openSearchOnTap = true,
    bool addressOnly = false,
    bool destinationSearchLayout = false,
    bool expandPlaceResults = false,
  }) => AddressAutocompleteField(
    key: key,
    label: '',
    hint: hint,
    controller: _destCtrl,
    autofocus: autofocus,
    tokenProvider: () => context.read<AuthProvider>().token,
    biasLat: _currentLatLng?.latitude,
    biasLng: _currentLatLng?.longitude,
    addressOnly: addressOnly,
    destinationSearchLayout: destinationSearchLayout,
    expandPlaceResults: expandPlaceResults,
    searchBackendStores: !addressOnly,
    onTap: onTap ?? (openSearchOnTap ? _openDestinationPanel : null),
    onChanged: (_) {
      if (mounted) setState(() {});
    },
    onLocateOnMap: _startMapDestinationPicker,
    onPlaceSelected: _onDestinationPlaceSelected,
  );

  void _openDestinationPanel() {
    if (!mounted || _destinationPanelOpen) return;
    setState(() {
      _destinationSearchOpen = false;
      _destinationPanelOpen = true;
    });
    _panelController.forward(from: 0);
  }

  void _closeDestinationPanel() {
    if (!mounted || !_destinationPanelOpen) return;
    FocusManager.instance.primaryFocus?.unfocus();
    unawaited(
      _panelController.reverse().then((_) {
        if (!mounted) return;
        setState(() => _destinationPanelOpen = false);
      }),
    );
  }

  Widget _buildDestinationPanel() => Container(
    decoration: const BoxDecoration(
      color: BrandColors.surface,
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppAppearance.radiusSheet),
      ),
      boxShadow: [AppAppearance.componentShadow05],
    ),
    child: SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Row(
            children: [
              IconButton(
                onPressed: _closeDestinationPanel,
                icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 28),
                tooltip: 'Fechar',
              ),
              const Expanded(
                child: Text(
                  'Para onde vamos?',
                  style: TextStyle(
                    fontSize: AppAppearance.fontSizeTitle,
                    fontWeight: AppAppearance.fontWeightBlack,
                    color: BrandColors.ink,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AnimatedSize(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _destinationField(
              hint: 'Digite o destino',
              autofocus: true,
              openSearchOnTap: false,
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: _destCtrl.text.trim().length < 3
                ? Padding(
                    key: const ValueKey('destination-shortcuts'),
                    padding: const EdgeInsets.only(top: 14),
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        const gap = 10.0;
                        final cardWidth = (constraints.maxWidth - gap * 2) / 3;
                        return Wrap(
                          spacing: gap,
                          runSpacing: gap,
                          children: [
                            _placeShortcut(
                              Icons.local_pharmacy_rounded,
                              'Farmácias',
                              'farmácia',
                              width: cardWidth,
                            ),
                            _placeShortcut(
                              Icons.local_hospital_rounded,
                              'Hospitais',
                              'hospital',
                              width: cardWidth,
                            ),
                            _placeShortcut(
                              Icons.local_grocery_store_rounded,
                              'Mercados',
                              'supermercado',
                              width: cardWidth,
                            ),
                            _placeShortcut(
                              Icons.restaurant_rounded,
                              'Restaurantes',
                              'restaurante',
                              width: cardWidth,
                            ),
                            _placeShortcut(
                              Icons.storefront_rounded,
                              'Comércios',
                              'comércio',
                              width: cardWidth,
                            ),
                            _placeShortcut(
                              Icons.local_gas_station_rounded,
                              'Postos',
                              'posto',
                              width: cardWidth,
                            ),
                          ],
                        );
                      },
                    ),
                  )
                : const SizedBox.shrink(
                    key: ValueKey('destination-shortcuts-hidden'),
                  ),
          ),
        ],
      ),
    ),
  );

  Widget _buildUniversalSearchLayout() => ClientStoreDiscoverySection(
    key: const ValueKey('client-home-universal-search'),
    lat: _currentLatLng?.latitude,
    lng: _currentLatLng?.longitude,
    expanded: true,
    includeAllPlaces: true,
    searchOnly: true,
    storeService: _storeService,
    onSearchClosed: () {
      if (mounted) setState(() => _universalSearchOpen = false);
    },
  );

  Future<void> _openUniversalSearchFromHome() async {
    if (_universalSearchOpen) return;

    if (_pageScrollController.hasClients) {
      final position = _pageScrollController.position;
      if (position.pixels > position.minScrollExtent) {
        await _pageScrollController.animateTo(
          position.minScrollExtent,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    }

    if (!mounted || _universalSearchOpen) return;
    setState(() => _universalSearchOpen = true);
  }

  Widget _buildDestinationSearch() => Container(
    color: BrandColors.surface,
    child: ListView(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () => setState(() => _destinationSearchOpen = false),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  'Destino da corrida',
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeHeadingSmall,
                    fontWeight: AppAppearance.fontWeightBlack,
                    color: BrandColors.ink,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppAppearance.spacing8,
          ),
          child: AddressAutocompleteField(
            key: const ValueKey('client-origin-search-field'),
            label: 'Origem da viagem',
            hint:
                _locationFailureMessage ??
                (_locationLoading
                    ? 'Buscando localização atual...'
                    : 'Informe o ponto de partida'),
            controller: _originCtrl,
            tokenProvider: () => context.read<AuthProvider>().token,
            biasLat: _currentLatLng?.latitude,
            biasLng: _currentLatLng?.longitude,
            addressOnly: true,
            destinationSearchLayout: true,
            searchOnProgrammaticTextChanges: false,
            suffixIcon: _locationLoading
                ? const SizedBox(
                    width: AppAppearance.layoutSize16,
                    height: AppAppearance.layoutSize16,
                    child: CircularProgressIndicator(
                      strokeWidth: AppAppearance.layoutSize2,
                    ),
                  )
                : null,
            onPlaceSelected: _onOriginSelected,
          ),
        ),
        const SizedBox(height: 12),
        _destinationField(
          key: const ValueKey('client-destination-search-field'),
          autofocus: true,
          openSearchOnTap: false,
          hint: 'Digite o destino',
          destinationSearchLayout: true,
        ),
      ],
    ),
  );

  // ignore: unused_element
  Widget _buildLegacyDestinationSearch() => SizedBox(
    height: 720,
    child: ClientStoreDiscoverySection(
      lat: _currentLatLng?.latitude,
      lng: _currentLatLng?.longitude,
      expanded: true,
      includeAllPlaces: true,
      afterCategoryCards: _buildPassengerHomeQuickActions(),
    ),
  );

  // ignore: unused_element
  Widget _buildLegacyDestinationAddressSearch() => Container(
    color: BrandColors.surface,
    padding: const EdgeInsets.fromLTRB(20, 28, 20, 32),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            IconButton(
              onPressed: () => setState(() => _destinationSearchOpen = false),
              icon: const Icon(Icons.arrow_back_rounded),
            ),
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  'Destino, serviço ou produto desejado',
                  maxLines: 1,
                  softWrap: false,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeTitle,
                    fontWeight: AppAppearance.fontWeightBlack,
                    color: BrandColors.ink,
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (widget.openTransportRequest) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: AppAppearance.surface,
              borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
              border: Border.all(color: AppAppearance.inputBorder),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.my_location_rounded,
                  color: BrandColors.primary,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Origem da viagem',
                        style: TextStyle(
                          color: BrandColors.ink,
                          fontWeight: AppAppearance.fontWeightBold,
                        ),
                      ),
                      Text(
                        _originCtrl.text.isNotEmpty
                            ? _originCtrl.text
                            : _locationFailureMessage ??
                                  'Buscando localização atual...',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppAppearance.paletteBlack54,
                          fontSize: AppAppearance.fontSizeSmall,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_locationLoading)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: AppAppearance.layoutSize2,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        _destinationField(
          autofocus: !widget.openTransportRequest,
          openSearchOnTap: false,
          addressOnly: false,
        ),
      ],
    ),
  );

  // Os atalhos usam a superfície publicada pelo backend, sem fundo ou sombra cinza.
  static const Color _shortcutBorder = AppAppearance.neutralGray;

  Widget _placeShortcut(
    IconData icon,
    String label,
    String searchTerm, {
    double width = 104,
  }) => InkWell(
    borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
    onTap: () {
      _destCtrl.text = searchTerm;
      _openDestinationPanel();
    },
    child: Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      decoration: BoxDecoration(
        color: AppAppearance.surface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        border: Border.all(color: _shortcutBorder),
        boxShadow: [AppAppearance.componentShadow22],
      ),
      child: Column(
        children: [
          Icon(icon, size: 23, color: AppAppearance.paletteBlack),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: AppAppearance.fontSizeCaptionSmall,
              fontWeight: AppAppearance.fontWeightBold,
              color: AppAppearance.paletteBlack,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _buildTripSummary([LayoutBlock? block]) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(
            child: Text(
              block?.title ?? 'Confirme sua viagem',
              style: TextStyle(
                fontSize: AppAppearance.fontSizeBodyLarge,
                fontWeight: AppAppearance.fontWeightBlack,
                color: BrandColors.ink,
                letterSpacing: -.7,
              ),
            ),
          ),
          if (_fareEstimate != null && (block?.flagOr('showDistance') ?? true))
            _tripMetricInline(
              Icons.route_rounded,
              '${_fareEstimate!.distanceKm.toStringAsFixed(1)} km',
            ),
          if (_fareEstimate != null &&
              (block?.flagOr('showDuration') ?? true)) ...[
            const SizedBox(width: 12),
            _tripMetricInline(Icons.schedule_rounded, '${_tripMinutes()} min'),
          ],
          PopupMenuButton<String>(
            tooltip: 'Editar viagem',
            icon: const Icon(Icons.more_horiz_rounded),
            onSelected: (value) {
              if (value == 'edit') setState(() => _editingLocations = true);
              if (value == 'cancel') _cancelRideSelection();
            },
            itemBuilder: (context) => const [
              PopupMenuItem(value: 'edit', child: Text('Editar locais')),
              PopupMenuItem(value: 'cancel', child: Text('Cancelar viagem')),
            ],
          ),
        ],
      ),
      const SizedBox(height: 5),
      _routeAddressTile(
        icon: Icons.my_location_rounded,
        label: 'Origem',
        address: _originCtrl.text.isEmpty
            ? 'Obtendo sua localização...'
            : _originCtrl.text,
      ),
      const SizedBox(height: 10),
      _routeAddressTile(
        icon: Icons.location_on_rounded,
        label: 'Destino',
        address: _destCtrl.text,
        onTap: () => setState(() => _destinationSearchOpen = true),
      ),
    ],
  );

  Widget _buildEditLocations() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        children: [
          const Expanded(
            child: Text(
              'Editar locais',
              style: TextStyle(
                fontSize: AppAppearance.fontSizeHeading,
                fontWeight: AppAppearance.fontWeightBlack,
                color: BrandColors.ink,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Fechar edição',
            onPressed: () => setState(() => _editingLocations = false),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      const SizedBox(height: 12),
      AddressAutocompleteField(
        label: 'Origem',
        hint: 'Informe o ponto de partida',
        controller: _originCtrl,
        tokenProvider: () => context.read<AuthProvider>().token,
        biasLat: _currentLatLng?.latitude,
        biasLng: _currentLatLng?.longitude,
        addressOnly: true,
        onPlaceSelected: _onOriginSelected,
      ),
      const SizedBox(height: 12),
      AddressAutocompleteField(
        label: 'Destino',
        hint: 'Informe para onde você vai',
        controller: _destCtrl,
        tokenProvider: () => context.read<AuthProvider>().token,
        biasLat: _currentLatLng?.latitude,
        biasLng: _currentLatLng?.longitude,
        addressOnly: true,
        onPlaceSelected: _onDestinationPlaceSelected,
      ),
      const SizedBox(height: 14),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => setState(() => _editingLocations = false),
              child: const Text('Cancelar'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton.icon(
              onPressed: () {
                setState(() => _editingLocations = false);
                _updateRoute();
              },
              icon: const Icon(Icons.check_rounded),
              label: const Text('Salvar locais'),
            ),
          ),
        ],
      ),
    ],
  );

  Widget _routeAddressTile({
    required IconData icon,
    required String label,
    required String address,
    VoidCallback? onTap,
  }) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Icon(icon, size: 21, color: BrandColors.primary),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeCaptionSmall,
                    color: BrandColors.muted,
                  ),
                ),
                Text(
                  address,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: AppAppearance.fontSizeSmall),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _tripMetricInline(IconData icon, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: 20, color: BrandColors.primary),
      const SizedBox(width: 6),
      Text(
        text,
        style: const TextStyle(
          fontSize: AppAppearance.fontSizeLarge,
          fontWeight: AppAppearance.fontWeightBlack,
          color: BrandColors.ink,
        ),
      ),
    ],
  );

  int _tripMinutes() {
    final km = _fareEstimate?.distanceKm ?? 0;
    final speed = _categoryCtrl.text == 'moto' ? 35 : 28;
    return math.max(1, (km / speed * 60).ceil());
  }

  /// Cards de categoria. Nenhum vem selecionado: o cliente precisa tocar em
  /// Carro ou Moto para habilitar o botão de buscar motorista.
  Widget _buildRideOptions() {
    if (_destination == null) return const SizedBox.shrink();
    final distance = _fareEstimate?.distanceKm ?? 0;
    final minutes = _tripMinutes();
    // Vem do servidor; sem layout carregado, mantém Carro e Moto.
    final optionsBlock = _blockOfType('ride_options');
    final options = widget.openTransportRequest || optionsBlock == null
        ? const [
            RideOption(
              key: 'carro',
              label: 'Carro',
              icon: 'directions_car',
              color: AppAppearance.appearanceColorFF04458F,
            ),
            RideOption(
              key: 'moto',
              label: 'Moto',
              icon: 'two_wheeler',
              color: BrandColors.primary,
            ),
          ]
        : _rideOptions();
    if (options.isEmpty) {
      return const Text('Nenhum meio de transporte disponível.');
    }
    Widget card(RideOption option) {
      final category = option.key;
      final color = option.color;
      final selected =
          _selectedRide != null &&
          _categoryCtrl.text.isNotEmpty &&
          _categoryCtrl.text == category;
      return Expanded(
        child: GestureDetector(
          key: ValueKey('ride-option-$category'),
          onTap: () => _chooseRide(category == 'moto' ? 1 : 0, category),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: AppAppearance.surface,
              borderRadius: BorderRadius.circular(
                AppAppearance.radiusCardSmall,
              ),
              border: Border.all(
                color: selected ? color : AppAppearance.colorFFD9DEE7,
                width: selected ? 2 : 1,
              ),
            ),
            child: Row(
              children: [
                Icon(option.iconData, color: color, size: 20),
                const SizedBox(width: 7),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        option.label,
                        style: const TextStyle(
                          fontSize: AppAppearance.fontSizeBody,
                          fontWeight: AppAppearance.fontWeightExtraBold,
                        ),
                      ),
                      Text(
                        _fareLabel(category),
                        style: TextStyle(
                          color: color,
                          fontWeight: AppAppearance.fontWeightBlack,
                        ),
                      ),
                      Text(
                        '${distance.toStringAsFixed(1)} km · $minutes min',
                        style: const TextStyle(
                          fontSize: AppAppearance.fontSizeTitle,
                          fontWeight: AppAppearance.fontWeightExtraBold,
                          color: BrandColors.ink,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(
                  selected ? Icons.check_circle : Icons.radio_button_unchecked,
                  color: selected ? color : BrandColors.muted,
                  size: 18,
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (_selectedRide != null) {
      // Resumo da escolha com rótulo e cor vindos do servidor.
      final category = _categoryCtrl.text;
      final selected = options.firstWhere(
        (o) => o.key == category,
        orElse: () => options.first,
      );
      final color = selected.color;
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: AppAppearance.surface,
          borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
          border: Border.all(color: color, width: 1.5),
        ),
        child: Row(
          children: [
            Icon(selected.iconData, color: color, size: 21),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${selected.label} · ${_fareLabel(category)} · $minutes min',
                style: const TextStyle(
                  fontWeight: AppAppearance.fontWeightBlack,
                ),
              ),
            ),
            TextButton(
              onPressed: () => setState(() => _selectedRide = null),
              child: const Text('Trocar'),
            ),
          ],
        ),
      );
    }
    return Row(
      children: [
        for (var index = 0; index < options.length; index++) ...[
          if (index > 0) const SizedBox(width: 10),
          card(options[index]),
        ],
      ],
    );
  }

  void _chooseRide(int index, String category) {
    setState(() {
      _selectedRide = index;
      _categoryCtrl.text = category;
      if (_origin != null && _destination != null) {
        _fareEstimate = FareCalculator.calculate(
          origin: _origin!,
          destination: _destination!,
          category: category,
          route: _route,
        );
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_pageScrollController.hasClients) return;
      _pageScrollController.animateTo(
        _pageScrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 450),
        curve: Curves.easeOut,
      );
    });
  }

  String _fareLabel(String category) {
    final key = _fareQuoteKey(category, _paymentMethod);
    final quote = _rideFareQuotes[key];
    final amount = (quote?['amount'] as num?)?.toDouble();
    if (amount != null) return _formatFare(amount);
    if (_rideFareQuoteErrors.containsKey(key)) return 'Falha na cotação';
    if (_fareQuoteLoading) return 'Calculando valor';
    return 'Preço indisponível';
  }

  String _fareQuoteKey(String category, String paymentMethod) =>
      '$category:$paymentMethod';

  String _formatFare(double value) =>
      'R\$ ${value.toStringAsFixed(2).replaceAll('.', ',')}';

  Future<void> _refreshRideFareQuotes({
    ServiceProvider? provider,
    PlaceLocation? originLocation,
    PlaceLocation? destinationLocation,
  }) async {
    final origin = originLocation ?? _origin;
    final destination = destinationLocation ?? _destination;
    if (origin == null || destination == null) {
      _fareQuoteGeneration++;
      if (mounted) {
        setState(() {
          _rideFareQuotes.clear();
          _rideFareQuoteErrors.clear();
          _fareQuoteLoading = false;
        });
      }
      return;
    }
    final service = provider ?? context.read<ServiceProvider>();
    final optionsBlock = _blockOfType('ride_options');
    final categories =
        (optionsBlock == null
                ? const ['carro', 'moto']
                : _rideOptions().map((option) => option.key).toList())
            .toSet();
    if (_categoryCtrl.text.isNotEmpty) categories.add(_categoryCtrl.text);
    final methods = _paymentMethods()
        .map((method) => _paymentMethodForSelection(method.key))
        .toSet();
    if (_paymentMethod.isNotEmpty) methods.add(_paymentMethod);
    final generation = ++_fareQuoteGeneration;
    final originAddress = _tripAddress(
      origin.formattedAddress ?? _originCtrl.text,
    );
    final destAddress = _tripAddress(
      destination.formattedAddress ?? _destCtrl.text,
    );
    setState(() {
      _fareQuoteLoading = true;
      _rideFareQuotes.clear();
      _rideFareQuoteErrors.clear();
    });
    final quotes = <String, Map<String, dynamic>>{};
    final errors = <String, String>{};
    final requests = <Future<void>>[];
    for (final category in categories) {
      for (final method in methods) {
        final key = _fareQuoteKey(category, method);
        requests.add(() async {
          try {
            final quote = await service.quoteService(
              category: category,
              originAddress: originAddress,
              originLat: origin.lat,
              originLng: origin.lng,
              destAddress: destAddress,
              destLat: destination.lat,
              destLng: destination.lng,
              paymentMethod: method,
            );
            quotes[key] = {
              ...quote,
              '_originAddress': originAddress,
              '_originLat': origin.lat,
              '_originLng': origin.lng,
              '_destAddress': destAddress,
              '_destLat': destination.lat,
              '_destLng': destination.lng,
            };
          } catch (error) {
            errors[key] = error is PendingRideDebtException
                ? 'PENDING_RIDE_DEBT: ${error.message}'
                : error.toString();
          }
        }());
      }
    }
    await Future.wait(requests);
    if (!mounted || generation != _fareQuoteGeneration) return;
    setState(() {
      _rideFareQuotes.addAll(quotes);
      _rideFareQuoteErrors.addAll(errors);
      _fareQuoteLoading = false;
    });
  }

  Widget _buildPaymentMethodSelector({String? title}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      RidePaymentMethodSelector(
        key: const ValueKey('ride-payment-selector'),
        selectedMethod: _selectedPaymentSelection,
        methods: _paymentMethods(),
        title: title ?? 'Escolha o pagamento',
        changeLabel: 'Trocar',
        showTitle: false,
        activeColor: BrandColors.primary,
        onChanged: (selection) {
          unawaited(_changePaymentSelection(selection));
        },
      ),
      if (_mercadoPagoCardConfigured && !_mercadoPagoCardSaved) ...[
        const SizedBox(height: 8),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _manageMercadoPagoCard,
            icon: const Icon(Icons.add_card_rounded),
            label: const Text('Cadastrar cartão para pagar no app'),
            style: AppAppearance.textButtonStyle(
              minimumSize: const Size(48, 48),
              foregroundColor: BrandColors.ink,
            ),
          ),
        ),
      ],
    ],
  );

  Future<void> _changePaymentSelection(String selection) async {
    final paymentMethod = _paymentMethodForSelection(selection);
    final pointTender = _pointTenderForSelection(selection);
    final paymentMethodChanged = paymentMethod != _paymentMethod;
    setState(() {
      _paymentMethod = paymentMethod;
      if (pointTender != null) _pointTender = pointTender;
      _paymentMethodChosen = true;
      _clearRideRequestIdempotency();
    });
    if (paymentMethodChanged) await _refreshRideFareQuotes();
  }

  void _clearRideRequestIdempotency() {
    _requestIdempotencyKey = null;
    _requestIdempotencyFingerprint = null;
  }

  String _rideRequestIdempotencyKey({
    required String title,
    required String category,
    required String originAddress,
    required PlaceLocation origin,
    required String destAddress,
    required PlaceLocation destination,
    required String fareQuoteToken,
  }) {
    final fingerprint = jsonEncode([
      title,
      category,
      originAddress,
      origin.lat,
      origin.lng,
      destAddress,
      destination.lat,
      destination.lng,
      _paymentMethod,
      _pointTender,
      fareQuoteToken,
      _quietRide,
    ]);
    if (_requestIdempotencyKey == null ||
        _requestIdempotencyFingerprint != fingerprint) {
      _requestIdempotencyFingerprint = fingerprint;
      _requestIdempotencyKey = 'ride:${DateTime.now().microsecondsSinceEpoch}';
    }
    return _requestIdempotencyKey!;
  }

  ServiceRequest? _findRequest(List<ServiceRequest> requests, String id) {
    for (final request in requests) {
      if (request.id == id) return request;
    }
    return null;
  }

  void _syncTrackingSocket(String? serviceId) {
    if (_trackingWsServiceId == serviceId) return;
    _trackingWs?.dispose();
    _trackingWs = null;
    _trackingWsServiceId = serviceId;
    if (serviceId == null) return;

    final auth = context.read<AuthProvider>();
    final socket = WsService(
      tokenProvider: () => auth.token,
      serviceId: serviceId,
    );
    _trackingWs = socket;
    socket.listen('location:update', (data) {
      _applyLiveDriverLocation(data, serviceId);
    });
    socket.listen('location:snapshot', (data) {
      final locations = data['locations'];
      if (locations is! List) return;
      for (final location in locations.whereType<Map>()) {
        _applyLiveDriverLocation(
          Map<String, dynamic>.from(location),
          serviceId,
        );
      }
    });
    socket.listen('location:ack', (data) {
      if (!mounted || _trackingRequestId != serviceId) return;
      final recommendedInterval = data['recommendedIntervalSeconds'];
      if (recommendedInterval is num) {
        _setPassengerLocationPollingInterval(
          Duration(seconds: recommendedInterval.toInt().clamp(1, 15).toInt()),
        );
      }
    });
    for (final event in [
      'service:accepted',
      'service:status',
      'service:payment',
      'service:waiting',
      'service:payment-cash-fallback',
      'service:payment-method',
    ]) {
      socket.listen(event, (data) {
        if (data['serviceId'] == serviceId) unawaited(_refreshTracking());
      });
    }
    socket.listen('session:invalid', (_) => _forceLogout());
    socket.connect();
  }

  Future<void> _forceLogout() async {
    if (!mounted) return;
    await context.read<AuthProvider>().logout();
    if (mounted && context.mounted) context.go('/login');
  }

  void _applyLiveDriverLocation(Map<String, dynamic> data, String serviceId) {
    if (data['role'] != 'PROVIDER' ||
        (data['serviceId'] ?? data['trackingId']) != serviceId) {
      return;
    }
    if (!mounted || _trackingRequestId != serviceId) return;
    if (kDebugMode) {
      _rideGpsDiagnostics.record(
        data,
        receivedAt: DateTime.now().toUtc(),
        payloadBytes: utf8.encode(jsonEncode(data)).length,
      );
    }
    final lat = data['lat'];
    final lng = data['lng'];
    if (lat is! num ||
        lng is! num ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat < -90 ||
        lat > 90 ||
        lng < -180 ||
        lng > 180) {
      if (kDebugMode) setState(() {});
      return;
    }
    final position = LatLng(lat.toDouble(), lng.toDouble());
    final capturedAt =
        DateTime.tryParse(data['capturedAt']?.toString() ?? '')?.toUtc() ??
        DateTime.now().toUtc();
    final service = context.read<ServiceProvider>();
    final request = service.currentRequest?.id == serviceId
        ? service.currentRequest
        : _findRequest(service.requests, serviceId);
    final previousCapturedAt =
        _liveDriverPositionUpdatedAt ??
        request?.assignedDriver?.locationUpdatedAt;
    if (previousCapturedAt != null && !capturedAt.isAfter(previousCapturedAt)) {
      if (kDebugMode) setState(() {});
      return;
    }

    final rawSpeed = data['speedMps'];
    final speedMps = rawSpeed is num && rawSpeed.isFinite && rawSpeed >= 0
        ? rawSpeed.toDouble()
        : null;
    final rawHeading = data['headingDeg'];
    final reportedHeading =
        rawHeading is num &&
            rawHeading.isFinite &&
            rawHeading >= 0 &&
            rawHeading < 360
        ? rawHeading.toDouble()
        : null;
    final rawAccuracy = data['accuracyM'];
    final accuracyMeters = rawAccuracy is num && rawAccuracy.isFinite
        ? rawAccuracy.toDouble()
        : null;
    final previousHeading =
        _liveDriverHeading ?? request?.assignedDriver?.heading;
    final heading = smoothReliableHeading(
      currentHeading: previousHeading,
      reportedHeading: reportedHeading,
      accuracyMeters: accuracyMeters,
      speedMetersPerSecond: speedMps,
    );

    setState(() {
      _liveDriverPosition = position;
      _liveDriverPositionUpdatedAt = capturedAt;
      _liveDriverHeading = heading;
      if (_arrivalCarStopRequestId == serviceId) {
        _arrivalCarStopLocation = position;
      }
    });
    service.updateDriverLocationLocally(
      serviceId,
      position.latitude,
      position.longitude,
      heading: heading,
      speedKmh: speedMps == null ? null : speedMps * 3.6,
      locationUpdatedAt: capturedAt,
    );
    if (request?.status == 'ARRIVED') {
      unawaited(_updateArrivalWalkingRoute(request!, serviceId));
    }
  }

  void _clearLiveDriverPosition() {
    _liveDriverPosition = null;
    _liveDriverPositionUpdatedAt = null;
    _liveDriverHeading = null;
  }

  void _startTracking(String requestId) {
    if (!mounted) return;
    _stopCompassTracking();
    _trackingTimer?.cancel();
    if (_trackingRequestId != requestId) {
      _clearLiveDriverPosition();
      _pickupRoute = [];
      _pickupRouteKey = null;
      _passengerTripRoute = [];
      _passengerTripRouteKey = null;
      _arrivalWalkingRoute = [];
      _arrivalWalkingRouteKey = null;
      _arrivalWalkingRouteRequestedAt = null;
      _arrivalCarStopLocation = null;
      _arrivalCarStopRequestId = null;
      _lastPassengerLocationSyncAt = null;
      _lastPassengerLocationLat = null;
      _lastPassengerLocationLng = null;
    }
    _requeuedRequestId = null;
    _trackingMapManuallyMoved = false;
    _trackingError = null;
    _trackingChatOpen = false;
    final service = context.read<ServiceProvider>();
    final request = service.currentRequest?.id == requestId
        ? service.currentRequest
        : _findRequest(service.requests, requestId);
    _trackingHadDriver = request?.assignedDriver != null;
    _lastTrackingStatus = request?.status;
    _trackingRequestId = requestId;
    _stopCompassTracking();
    if (_gpsDiagnosticsServiceId != requestId) {
      _gpsDiagnosticsServiceId = requestId;
      _rideGpsDiagnostics = RideGpsDiagnostics();
    }
    _syncTrackingSocket(requestId);
    _refreshTracking();
    _passengerLocationTimer?.cancel();
    _capturePassengerLocation();
    _setPassengerLocationPollingInterval(const Duration(seconds: 15));
    _gpsDiagnosticsTimer?.cancel();
    if (kDebugMode) {
      _gpsDiagnosticsTimer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted || _trackingRequestId != requestId) {
          _gpsDiagnosticsTimer?.cancel();
          return;
        }
        setState(() {});
      });
    }
    _trackingTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      PerfMonitor.countEvent('timer.client.ride_tracking_tick');
      _refreshTracking();
    });
    if (mounted) setState(() {});
  }

  void _setPassengerLocationPollingInterval(Duration interval) {
    if (_passengerLocationTimer?.isActive == true &&
        _passengerLocationPollInterval == interval) {
      return;
    }
    _passengerLocationTimer?.cancel();
    _passengerLocationPollInterval = interval;
    _passengerLocationTimer = Timer.periodic(interval, (_) {
      PerfMonitor.countEvent('timer.client.passenger_location_tick');
      _capturePassengerLocation();
    });
  }

  Future<void> _capturePassengerLocation() async {
    final id = _trackingRequestId;
    if (!mounted || id == null || _passengerLocationCapturing) return;
    final service = context.read<ServiceProvider>();
    final request = service.currentRequest?.id == id
        ? service.currentRequest
        : _findRequest(service.requests, id);
    if (request == null ||
        request.assignedDriver == null ||
        !const [
          'ACCEPTED',
          'MISSED_PICKUP',
          'ARRIVED',
          'IN_PROGRESS',
        ].contains(request.status)) {
      return;
    }

    _passengerLocationCapturing = true;
    try {
      final position = await _location.getCurrentPosition();
      if (!mounted || _trackingRequestId != id) return;
      final capturedAt = position.timestamp.toUtc();
      setState(() {
        _currentLatLng = LatLng(position.latitude, position.longitude);
        _locationReady = true;
      });
      if (request.status == 'ARRIVED') {
        unawaited(_updateArrivalWalkingRoute(request, id));
      }
      final now = DateTime.now().toUtc();
      final lastSync = _lastPassengerLocationSyncAt;
      final minSyncInterval =
          _passengerLocationPollInterval ?? const Duration(seconds: 15);
      final movedMeters =
          lastSync == null ||
              _lastPassengerLocationLat == null ||
              _lastPassengerLocationLng == null
          ? double.infinity
          : distanceBetweenMeters(
              LatLng(_lastPassengerLocationLat!, _lastPassengerLocationLng!),
              LatLng(position.latitude, position.longitude),
            );
      if (lastSync != null &&
          now.difference(lastSync) < minSyncInterval &&
          movedMeters < 25) {
        return;
      }
      _lastPassengerLocationSyncAt = now;
      _lastPassengerLocationLat = position.latitude;
      _lastPassengerLocationLng = position.longitude;
      final sample = _liveLocationSession.createSample(
        lat: position.latitude,
        lng: position.longitude,
        capturedAt: capturedAt,
        accuracyM: position.accuracy,
        speedMps: position.speed,
        headingDeg: position.heading,
      );
      final socket = _trackingWs;
      if (socket == null || !socket.sendLocation(sample)) {
        AppLogger.warn(
          'ClientGPS',
          'Posição do passageiro não enviada: WebSocket da corrida indisponível',
        );
      }
    } catch (error) {
      AppLogger.warn(
        'ClientGPS',
        'Falha ao capturar ou enviar posição do passageiro.',
        error: error,
      );
      // A próxima janela tenta novamente; o mapa mantém a última posição conhecida.
    } finally {
      _passengerLocationCapturing = false;
    }
  }

  Future<void> _refreshTracking() async {
    final id = _trackingRequestId ?? _requeuedRequestId;
    if (!mounted || id == null || _trackingRefreshing) return;
    final returningToForm = _requeuedRequestId == id;
    final services = context.read<ServiceProvider>();
    _trackingRefreshing = true;
    try {
      var request = await services.refreshService(id);
      if (!mounted || (_trackingRequestId != id && _requeuedRequestId != id)) {
        return;
      }
      if (request == null) {
        if (_trackingRequestId == id) {
          setState(
            () => _trackingError =
                'Não foi possível carregar os dados da viagem. Tente novamente.',
          );
        }
        return;
      }
      if (_trackingRequestId == id && _trackingError != null) {
        setState(() => _trackingError = null);
      }
      if (returningToForm) {
        if (['PENDING', 'OFFERED'].contains(request.status) &&
            request.assignedDriver == null) {
          return;
        }
        if (request.assignedDriver != null &&
            [
              'ACCEPTED',
              'MISSED_PICKUP',
              'ARRIVED',
              'IN_PROGRESS',
            ].contains(request.status)) {
          _startTracking(id);
          return;
        }
        if (['COMPLETED', 'EXPIRED'].contains(request.status)) {
          _trackingTimer?.cancel();
          _gpsDiagnosticsTimer?.cancel();
          if (mounted) {
            setState(() {
              _lastTrackingStatus = request.status;
              _requeuedRequestId = null;
            });
          }
          return;
        }
      } else if (_trackingHadDriver &&
          request.assignedDriver == null &&
          ['PENDING', 'OFFERED'].contains(request.status)) {
        _syncTrackingSocket(null);
        _passengerLocationTimer?.cancel();
        _gpsDiagnosticsTimer?.cancel();
        _clearLiveDriverPosition();
        setState(() {
          _trackingRequestId = null;
          _requeuedRequestId = id;
          _trackingHadDriver = false;
          _pickupRoute = [];
          _pickupRouteKey = null;
          _passengerTripRoute = [];
          _passengerTripRouteKey = null;
          _arrivalCarStopLocation = null;
          _arrivalCarStopRequestId = null;
        });
        _startCompassTracking();
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Pedido mantido. Buscando outro motorista.'),
          ),
        );
        return;
      }
      if (request.status == 'CANCELLED') {
        _returnHomeAfterCancelledRide(id);
        return;
      }
      if (_trackingRequestId == id) {
        if (request.status == 'ARRIVED' && _lastTrackingStatus != 'ARRIVED') {
          _trackingMapManuallyMoved = false;
        }
        _lastTrackingStatus = request.status;
      }
      if (request.assignedDriver != null) _trackingHadDriver = true;
      _updateArrivalCarStopLocation(request);
      if (request.status == 'ARRIVED') {
        _setPassengerLocationPollingInterval(const Duration(seconds: 3));
        unawaited(_capturePassengerLocation());
        unawaited(_updateArrivalWalkingRoute(request, id));
      } else {
        _clearArrivalWalkingRoute();
        _setPassengerLocationPollingInterval(const Duration(seconds: 15));
      }
      if (const ['COMPLETED', 'EXPIRED'].contains(request.status)) {
        _passengerLocationTimer?.cancel();
        _trackingTimer?.cancel();
        _gpsDiagnosticsTimer?.cancel();
        _syncTrackingSocket(null);
        _clearLiveDriverPosition();
      }
      final driver = request.assignedDriver;
      final liveDriverPosition =
          _liveDriverPosition ??
          (driver?.lat != null && driver?.lng != null
              ? LatLng(driver!.lat!, driver.lng!)
              : null);
      if (![
            'ACCEPTED',
            'MISSED_PICKUP',
            'ARRIVED',
            'IN_PROGRESS',
          ].contains(request.status) ||
          driver == null ||
          liveDriverPosition == null) {
        setState(() {
          _pickupRoute = [];
          _pickupRouteKey = null;
          _passengerTripRoute = [];
          _passengerTripRouteKey = null;
        });
        return;
      }
      await _updatePassengerTripRoute(request, id);
      if (!mounted || _trackingRequestId != id) return;
      final lat = request.status == 'IN_PROGRESS'
          ? request.destLat
          : request.originLat;
      final lng = request.status == 'IN_PROGRESS'
          ? request.destLng
          : request.originLng;
      if (lat == null || lng == null) return;
      final key =
          '$id:${request.status}:${liveDriverPosition.latitude.toStringAsFixed(4)}:${liveDriverPosition.longitude.toStringAsFixed(4)}:$lat:$lng';
      if (_pickupRouteKey == key) return;
      final route = await _maps.getRoute(
        originLat: liveDriverPosition.latitude,
        originLng: liveDriverPosition.longitude,
        destLat: lat,
        destLng: lng,
      );
      if (!mounted || _trackingRequestId != id) return;
      setState(() {
        _pickupRoute = trimRouteFromPosition(
          route.map((p) => LatLng(p.lat, p.lng)).toList(),
          liveDriverPosition,
        );
        _pickupRouteKey = route.length >= 2 ? key : null;
      });
    } catch (error, stack) {
      AppLogger.warn(
        'ClientHomeScreen',
        'Não foi possível atualizar o acompanhamento da viagem.',
        error: error,
        stack: stack,
      );
      if (mounted && _trackingRequestId == id) {
        setState(
          () => _trackingError =
              'Não foi possível atualizar os dados da viagem. Tente novamente.',
        );
      }
    } finally {
      _trackingRefreshing = false;
    }
  }

  Future<void> _updatePassengerTripRoute(
    ServiceRequest request,
    String requestId,
  ) async {
    final destLat = request.destLat;
    final destLng = request.destLng;
    if (destLat == null || destLng == null) {
      if (_passengerTripRoute.isNotEmpty || _passengerTripRouteKey != null) {
        setState(() {
          _passengerTripRoute = [];
          _passengerTripRouteKey = null;
        });
      }
      return;
    }

    final key =
        '$requestId:${request.originLat}:${request.originLng}:$destLat:$destLng';
    if (_passengerTripRouteKey == key) return;
    final route = await _maps.getRoute(
      originLat: request.originLat,
      originLng: request.originLng,
      destLat: destLat,
      destLng: destLng,
    );
    if (!mounted || _trackingRequestId != requestId) return;
    setState(() {
      _passengerTripRoute = route
          .map((point) => LatLng(point.lat, point.lng))
          .toList();
      _passengerTripRouteKey = key;
    });
  }

  void _updateArrivalCarStopLocation(ServiceRequest request) {
    if (request.status != 'ARRIVED') {
      if (_arrivalCarStopRequestId == request.id) {
        setState(() {
          _arrivalCarStopLocation = null;
          _arrivalCarStopRequestId = null;
        });
      }
      return;
    }

    final driver = request.assignedDriver;
    final position =
        _liveDriverPosition ??
        (driver?.lat != null && driver?.lng != null
            ? LatLng(driver!.lat!, driver.lng!)
            : null);
    if (_arrivalCarStopRequestId == request.id &&
        _arrivalCarStopLocation == position) {
      return;
    }
    setState(() {
      _arrivalCarStopRequestId = request.id;
      _arrivalCarStopLocation = position;
    });
  }

  LatLng? _passengerCurrentPosition(ServiceRequest request) {
    final snapshot = request.passengerLocation;
    return _currentLatLng ??
        (snapshot == null ? null : LatLng(snapshot.lat, snapshot.lng));
  }

  void _clearArrivalWalkingRoute() {
    if (_arrivalWalkingRoute.isEmpty &&
        _arrivalWalkingRouteKey == null &&
        _arrivalWalkingRouteRequestedAt == null) {
      return;
    }
    _arrivalWalkingRoute = [];
    _arrivalWalkingRouteKey = null;
    _arrivalWalkingRouteRequestedAt = null;
    if (mounted) setState(() {});
  }

  String _arrivalWalkingRouteKeyFor(
    String requestId,
    LatLng passengerPosition,
    LatLng carStop,
  ) =>
      '$requestId:'
      '${passengerPosition.latitude.toStringAsFixed(4)}:'
      '${passengerPosition.longitude.toStringAsFixed(4)}:'
      '${carStop.latitude.toStringAsFixed(4)}:'
      '${carStop.longitude.toStringAsFixed(4)}';

  Future<void> _updateArrivalWalkingRoute(
    ServiceRequest request,
    String requestId,
  ) async {
    if (request.status != 'ARRIVED' || _trackingRequestId != requestId) return;
    final passengerPosition = _passengerCurrentPosition(request);
    final driver = request.assignedDriver;
    final carStop =
        (request.id == _arrivalCarStopRequestId
            ? _arrivalCarStopLocation
            : null) ??
        _liveDriverPosition ??
        (driver?.lat != null && driver?.lng != null
            ? LatLng(driver!.lat!, driver.lng!)
            : null);
    if (passengerPosition == null || carStop == null) return;

    final key = _arrivalWalkingRouteKeyFor(
      requestId,
      passengerPosition,
      carStop,
    );
    if (_arrivalWalkingRouteKey == key ||
        _arrivalWalkingRouteRequestKey != null) {
      return;
    }
    final now = DateTime.now();
    final lastRequestedAt = _arrivalWalkingRouteRequestedAt;
    if (lastRequestedAt != null &&
        now.difference(lastRequestedAt) < _arrivalWalkingRouteRefreshInterval) {
      return;
    }

    _arrivalWalkingRouteRequestKey = key;
    _arrivalWalkingRouteRequestedAt = now;
    if (_arrivalWalkingRoute.isNotEmpty) {
      setState(() => _arrivalWalkingRoute = []);
    }
    try {
      final route = await _maps.getRoute(
        originLat: passengerPosition.latitude,
        originLng: passengerPosition.longitude,
        destLat: carStop.latitude,
        destLng: carStop.longitude,
        profile: MapRouteProfile.walking,
      );
      if (!mounted || _trackingRequestId != requestId) return;

      final service = context.read<ServiceProvider>();
      final latestRequest = service.currentRequest?.id == requestId
          ? service.currentRequest
          : _findRequest(service.requests, requestId) ?? request;
      if (latestRequest?.status != 'ARRIVED') return;
      final latestPassengerPosition = _passengerCurrentPosition(latestRequest!);
      final latestDriver = latestRequest.assignedDriver;
      final latestCarStop =
          (latestRequest.id == _arrivalCarStopRequestId
              ? _arrivalCarStopLocation
              : null) ??
          _liveDriverPosition ??
          (latestDriver?.lat != null && latestDriver?.lng != null
              ? LatLng(latestDriver!.lat!, latestDriver.lng!)
              : null);
      if (latestPassengerPosition == null || latestCarStop == null) return;
      if (_arrivalWalkingRouteKeyFor(
            requestId,
            latestPassengerPosition,
            latestCarStop,
          ) !=
          key) {
        return;
      }

      final walkingRoute = rideArrivalGuidanceRoute(
        status: latestRequest.status,
        walkingRoute: route
            .map((point) => LatLng(point.lat, point.lng))
            .toList(),
      );
      setState(() {
        _arrivalWalkingRoute = walkingRoute;
        _arrivalWalkingRouteKey = walkingRoute.isEmpty ? null : key;
      });
    } catch (error, stack) {
      AppLogger.warn(
        'ClientHomeScreen',
        'Não foi possível carregar o trajeto a pé até o motorista.',
        error: error,
        stack: stack,
      );
    } finally {
      if (_arrivalWalkingRouteRequestKey == key) {
        _arrivalWalkingRouteRequestKey = null;
      }
    }
  }

  double? _trackingDistanceToPickupKm(ServiceRequest request) {
    final driver = request.assignedDriver;
    if (driver?.lat == null || driver?.lng == null) return null;
    final routeMeters = distanceAlongRouteMeters(_pickupRoute);
    final meters =
        routeMeters ??
        distanceBetweenMeters(
          LatLng(driver!.lat!, driver.lng!),
          LatLng(request.originLat, request.originLng),
        );
    return meters.isFinite && meters > 0 ? meters / 1000 : null;
  }

  Widget _buildTrackingPanel(ServiceRequest? request) {
    if (request == null) {
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(0, 0, 0, 30),
        decoration: const BoxDecoration(
          color: BrandColors.surface,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppAppearance.radiusSheet),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppAppearance.surface,
                borderRadius: BorderRadius.circular(AppAppearance.radiusDialog),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(
                        Icons.radar_rounded,
                        color: BrandColors.secondary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _trackingError ??
                              'Carregando o acompanhamento da viagem.',
                          style: const TextStyle(
                            fontWeight: AppAppearance.fontWeightExtraBold,
                            color: BrandColors.ink,
                          ),
                        ),
                      ),
                      if (_trackingError == null)
                        const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                  if (_trackingError != null)
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _trackingRefreshing
                            ? null
                            : () => unawaited(_refreshTracking()),
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Tentar novamente'),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    }
    final driver = request.assignedDriver;
    final driverApproaching = const {
      'ACCEPTED',
      'MISSED_PICKUP',
    }.contains(request.status);
    final remainingDistanceKm = driverApproaching
        ? _trackingDistanceToPickupKm(request)
        : null;
    final remainingMinutes = estimatePickupArrivalMinutes(
      distanceKm: remainingDistanceKm,
      speedKmh: driver?.speedKmh,
      isMoto: driver?.vehicleType == 'moto',
    );
    final showSearchingCard = const {
      'PAYMENT_AUTHORIZING',
      'PENDING',
      'OFFERED',
    }.contains(request.status);
    final showNotifyingDrivers =
        driver == null &&
        request.notifiedDrivers.isNotEmpty &&
        const {'PENDING', 'OFFERED'}.contains(request.status);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(0, 0, 0, 30),
      decoration: const BoxDecoration(
        color: BrandColors.surface,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppAppearance.radiusSheet),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppAppearance.surface,
              borderRadius: BorderRadius.circular(AppAppearance.radiusDialog),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!showNotifyingDrivers)
                  if (request.status == 'ARRIVED' && request.canShowStartPin)
                    ClientRideArrivalActionRow(startPin: request.startPin!)
                  else
                    ClientRideProgressCard(
                      status: request.status,
                      titleOnly: !showSearchingCard,
                      remainingDistanceKm: remainingDistanceKm,
                      remainingMinutes: remainingMinutes,
                      speedKmh: driver?.speedKmh,
                      hasStartPin: request.canShowStartPin,
                      paymentStatus: request.paymentStatus,
                    ),
                if (showNotifyingDrivers) ...[
                  const SizedBox(height: 12),
                  NotifyingDriverCard(
                    drivers: request.notifiedDrivers,
                    statusLabel: request.status == 'OFFERED'
                        ? 'Aguardando resposta'
                        : 'Notificando motoristas',
                  ),
                ],
                const SizedBox(height: 14),
                _routeAddressTile(
                  icon: Icons.radio_button_checked,
                  label: 'Origem',
                  address: request.originAddress,
                ),
                const SizedBox(height: 10),
                _routeAddressTile(
                  icon: Icons.location_on_rounded,
                  label: 'Destino',
                  address: request.destAddress ?? 'Destino não informado',
                ),
                if (driver != null) ...[
                  const Divider(height: 28),
                  _trackingDriverCard(driver, request.id),
                ],
                if (request.suggestedPrice != null) ...[
                  const SizedBox(height: 18),
                  Row(
                    key: const ValueKey('tracking-estimate-payment-label-row'),
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(
                          'Valor  R\$ ${request.suggestedPrice!.toStringAsFixed(2).replaceAll('.', ',')}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: AppAppearance.fontSizeTitle,
                            fontWeight: AppAppearance.fontWeightBlack,
                            color: AppAppearance.paletteGreen,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            RemoteAssetImage(
                              assetPath: PaymentMethodInfo.iconAssetPathFor(
                                request.paymentMethod,
                              ),
                              key: const ValueKey(
                                'tracking-estimate-payment-icon',
                              ),
                              width: 32,
                              height: 32,
                              fit: BoxFit.contain,
                            ),
                            const SizedBox(width: 6),
                            Flexible(
                              child: Text(
                                PaymentMethodInfo.compactLabelFor(
                                  request.paymentMethod,
                                  pointTender: request.pointTender,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.end,
                                style: const TextStyle(
                                  fontSize: AppAppearance.fontSizeCaption,
                                  color: BrandColors.ink,
                                  fontWeight: AppAppearance.fontWeightExtraBold,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
                if (request.paymentStatus == 'PAID') ...[
                  const SizedBox(height: 10),
                  const Row(
                    children: [
                      Icon(Icons.payments_rounded, color: BrandColors.success),
                      SizedBox(width: 8),
                      Text(
                        'Pagamento recebido e confirmado',
                        style: TextStyle(
                          fontWeight: AppAppearance.fontWeightExtraBold,
                          color: BrandColors.success,
                        ),
                      ),
                    ],
                  ),
                ],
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
                if (request.status == 'COMPLETED' &&
                    request.paymentStatus != 'PAID' &&
                    request.paymentMethod == 'MERCADOPAGO_POINT') ...[
                  const SizedBox(height: 14),
                  const Text(
                    'Pague na maquininha do motorista. A plataforma recebe R\$ 0,50 do valor da corrida, sem acréscimo.',
                    style: TextStyle(color: BrandColors.muted),
                  ),
                ],
                if (request.status == 'COMPLETED' &&
                    request.paymentStatus != 'PAID' &&
                    request.paymentMethod == 'MERCADOPAGO_CARD') ...[
                  const SizedBox(height: 14),
                  const Text(
                    'Informe o CVV do cartão salvo para pagar a corrida.',
                    style: TextStyle(color: BrandColors.muted),
                  ),
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    onPressed: () =>
                        context.go('/client/card-payment/${request.id}'),
                    icon: const Icon(Icons.credit_card_rounded),
                    label: const Text('Pagar com cartão'),
                    style: AppAppearance.filledButtonStyle(
                      minimumSize: const Size.fromHeight(52),
                      backgroundColor: AppAppearance.paletteBlack,
                    ),
                  ),
                ],
                if (request.status == 'COMPLETED' &&
                    request.paymentStatus != 'PAID' &&
                    request.paymentMethod != 'CASH' &&
                    request.paymentMethod != 'MERCADOPAGO_POINT' &&
                    request.paymentMethod != 'MERCADOPAGO_CARD') ...[
                  const SizedBox(height: 14),
                  Text(
                    'Esta forma de pagamento não está mais disponível. Entre em contato com o suporte para regularizar a corrida.',
                    style: TextStyle(color: BrandColors.muted),
                  ),
                ],
              ],
            ),
          ),
          RideSafetyActions(
            serviceId: request.id,
            status: request.status,
            trustedContactsRoute: '/client/trusted-contacts',
          ),
          if (driver != null &&
              const [
                'ACCEPTED',
                'MISSED_PICKUP',
                'ARRIVED',
                'IN_PROGRESS',
              ].contains(request.status)) ...[
            const SizedBox(height: 12),
            if (!_trackingChatOpen) ...[
              if (request.status == 'ARRIVED') ...[
                InkWell(
                  onTap: _scrollToPickupLocationPhoto,
                  child: Text.rich(
                    TextSpan(
                      text: 'Motorista está aguardando você ',
                      children: [
                        TextSpan(
                          text: 'aqui',
                          style: TextStyle(color: BrandColors.primary),
                        ),
                      ],
                    ),
                    key: ValueKey('ride-driver-waiting-message'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: BrandColors.ink,
                      fontSize: AppAppearance.fontSizeBodyLarge,
                      fontWeight: AppAppearance.fontWeightExtraBold,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
              ],
              AspectRatio(
                key: ValueKey('ride-location-photo-area'),
                aspectRatio: 16 / 9,
                child: request.status == 'ARRIVED'
                    ? _pickupLocationPhoto(request)
                    : const SizedBox.expand(),
              ),
            ],
          ],
          if (canCancelService(request.status)) ...[
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: TextButton(
                onPressed: () =>
                    _cancelTracking(request.id, status: request.status),
                style: AppAppearance.textButtonStyle(
                  minimumSize: const Size.fromHeight(48),
                  foregroundColor: AppAppearance.appRed,
                ),
                child: const Text('Cancelar'),
              ),
            ),
          ],
          if (canRateCompletedRide(
            status: request.status,
            paymentStatus: request.paymentStatus,
          )) ...[
            const SizedBox(height: 18),
            ElevatedButton.icon(
              onPressed: () => context.push('/client/rating/${request.id}'),
              icon: const Icon(Icons.star_rounded),
              label: const Text('Avaliar viagem'),
              style: AppAppearance.elevatedButtonStyle(
                minimumSize: const Size.fromHeight(54),
                backgroundColor: BrandColors.primary,
                foregroundColor: AppAppearance.paletteWhite,
              ),
            ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: _skipRating,
              child: const Text('Pular avaliação'),
            ),
          ],
        ],
      ),
    );
  }

  LatLng? _trackingTarget(ServiceRequest request) {
    final latitude = request.status == 'IN_PROGRESS'
        ? request.destLat
        : request.originLat;
    final longitude = request.status == 'IN_PROGRESS'
        ? request.destLng
        : request.originLng;
    if (latitude == null || longitude == null) return null;
    return LatLng(latitude, longitude);
  }

  List<LatLng> _trackingCameraPoints(ServiceRequest? request) {
    final driver = request?.assignedDriver;
    if (request == null || driver?.lat == null || driver?.lng == null) {
      return const [];
    }
    final target = _trackingTarget(request);
    if (target == null) return const [];
    final driverPosition = LatLng(driver!.lat!, driver.lng!);
    final nearTarget =
        request.status == 'ARRIVED' ||
        distanceBetweenMeters(driverPosition, target) <=
            _cameraApproachZoomDistanceM;
    return [
      driverPosition,
      target,
      if (!nearTarget) ..._pickupRoute,
      if (!nearTarget) ..._passengerTripRoute,
      ...rideArrivalGuidanceRoute(
        status: request.status,
        walkingRoute: _arrivalWalkingRoute,
      ),
    ];
  }

  Widget _trackingChatScreen(ServiceRequest? request) {
    if (request == null) return _buildTrackingPanel(null);
    return RideChatPushScreen(
      serviceId: request.id,
      isClient: true,
      embedded: true,
      onClose: () {
        if (mounted) setState(() => _trackingChatOpen = false);
      },
    );
  }

  Widget _trackingNativeContent(ServiceRequest? request) {
    if (_trackingChatOpen) return _trackingChatScreen(request);
    return MapWithDynamicPanel(
      key: const ValueKey('client-ride-tracking-layout'),
      mapBuilder: (_, constraints) => _buildMap(height: constraints.maxHeight),
      minimumMapHeight: 450,
      panel: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [_buildTrackingPanel(request)],
      ),
    );
  }

  Widget _trackingLayout(ServiceRequest? request) {
    final nativeContent = _trackingNativeContent(request);
    return nativeContent;
  }

  Widget _pickupStreetPhoto(double lat, double lng) {
    return GoogleStreetViewEmbed(
      latitude: lat,
      longitude: lng,
      unavailableMessage: 'Foto do local indisponível para este ponto.',
    );
  }

  Widget _vehiclePlateBadge(String plate, String? vehicleColor) {
    final badgeColor =
        VehicleCatalog.colorOf(vehicleColor?.trim())?.sample ??
        BrandColors.primary;
    final badgeTextColor = badgeColor.computeLuminance() > 0.18
        ? AppAppearance.paletteBlack
        : AppAppearance.paletteWhite;
    return Semantics(
      label: 'Placa $plate',
      child: Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(
          color: AppAppearance.paletteWhite,
          border: Border.all(color: BrandColors.primary, width: 1.5),
          borderRadius: BorderRadius.circular(AppAppearance.radiusTightest),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 8),
              decoration: BoxDecoration(
                color: badgeColor,
                borderRadius: BorderRadius.circular(AppAppearance.radiusMicro),
              ),
              child: Text(
                'BR',
                style: TextStyle(
                  color: badgeTextColor,
                  fontSize: AppAppearance.fontSizeSmallest,
                  fontWeight: AppAppearance.fontWeightBlack,
                ),
              ),
            ),
            const SizedBox(width: 5),
            Text(
              plate,
              style: const TextStyle(
                color: BrandColors.ink,
                fontSize: AppAppearance.fontSizeBodyLarge,
                fontWeight: AppAppearance.fontWeightBlack,
                letterSpacing: AppAppearance.letterSpacing1,
              ),
            ),
            const SizedBox(width: 3),
          ],
        ),
      ),
    );
  }

  Widget _trackingDriverCard(AssignedDriver driver, String serviceId) {
    final isMoto = driver.vehicleType.toLowerCase() == 'moto';
    final brandName = driver.vehicleBrand?.trim();
    final vehicleModel = driver.vehicleModel?.trim() ?? '';
    final vehicleColor = driver.vehicleColor?.trim() ?? '';
    final rating = driver.ratingCount > 0
        ? driver.ratingAvg.toStringAsFixed(1).replaceAll('.', ',')
        : 'Novo';

    return Container(
      padding: const EdgeInsets.all(12),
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
            key: const ValueKey('tracking-driver-card-content'),
            children: [
              _driverPhotoButton(driver),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      driver.name,
                      key: const ValueKey('tracking-driver-name'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.start,
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeBody,
                        fontWeight: AppAppearance.fontWeightBlack,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      key: const ValueKey('tracking-driver-rating'),
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.start,
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          size: 16,
                          color: AppAppearance.rideRatingStar,
                        ),
                        const SizedBox(width: 3),
                        Text(
                          rating,
                          style: const TextStyle(
                            fontSize: AppAppearance.fontSizeSmall,
                            fontWeight: AppAppearance.fontWeightExtraBold,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      key: const ValueKey('tracking-driver-vehicle-details'),
                      mainAxisAlignment: MainAxisAlignment.start,
                      children: [
                        Tooltip(
                          message: brandName?.isNotEmpty == true
                              ? brandName!
                              : 'Marca do veículo',
                          child: Icon(
                            key: const ValueKey('tracking-driver-brand-icon'),
                            isMoto
                                ? Icons.two_wheeler_rounded
                                : Icons.directions_car_filled_rounded,
                            color: BrandColors.primary,
                            size: 18,
                          ),
                        ),
                        if (vehicleModel.isNotEmpty) ...[
                          const SizedBox(width: 4),
                          Flexible(
                            child: Text(
                              vehicleModel,
                              key: const ValueKey('tracking-driver-model'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.start,
                              style: const TextStyle(
                                color: BrandColors.muted,
                                fontSize: AppAppearance.fontSizeBodyLarge,
                              ),
                            ),
                          ),
                        ],
                        if (vehicleModel.isNotEmpty && vehicleColor.isNotEmpty)
                          const SizedBox(width: 4),
                        if (vehicleColor.isNotEmpty)
                          Flexible(child: _vehicleColorLabel(vehicleColor)),
                      ],
                    ),
                    if (driver.vehiclePlate != null) ...[
                      const SizedBox(height: 4),
                      FittedBox(
                        alignment: Alignment.centerLeft,
                        fit: BoxFit.scaleDown,
                        child: _vehiclePlateBadge(
                          driver.vehiclePlate!,
                          driver.vehicleColor,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _driverChatButton(driver),
            ],
          ),
          RideChatPushScreen(
            key: ValueKey('tracking-driver-chat-preview-$serviceId'),
            serviceId: serviceId,
            isClient: true,
            inlinePreview: true,
            compactInlinePreview: true,
            onReply: () => setState(() => _trackingChatOpen = true),
          ),
        ],
      ),
    );
  }

  Widget _vehicleColorLabel(String colorName) {
    final colorOption = VehicleCatalog.colorOf(colorName);
    final textColor = colorOption?.sample ?? BrandColors.muted;
    final isWhite = colorOption?.name == 'Branco';
    return Container(
      key: const ValueKey('tracking-driver-color'),
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: BoxDecoration(
        color: isWhite ? BrandColors.ink : textColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(4),
        border: isWhite ? Border.all(color: BrandColors.muted) : null,
      ),
      child: Text(
        colorName,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: textColor,
          fontSize: AppAppearance.fontSizeSmall,
          fontWeight: AppAppearance.fontWeightBold,
        ),
      ),
    );
  }

  Widget _driverChatButton(AssignedDriver driver) => Semantics(
    key: const ValueKey('tracking-driver-chat'),
    button: true,
    label: 'Conversar com ${driver.name}',
    child: Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
      child: InkWell(
        onTap: () => setState(() => _trackingChatOpen = true),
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
                  key: const ValueKey('tracking-driver-chat-icon'),
                  width: 48,
                  height: 48,
                  fit: BoxFit.contain,
                  excludeFromSemantics: true,
                ),
                const SizedBox(height: 4),
                Text(
                  'Conversar com ${driver.name}',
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

  Widget _driverPhotoButton(AssignedDriver driver) {
    const photoSize = 108.0;
    final avatar =
        avatarImageProvider(driver.avatarUrl) ??
        (kDebugMode
            ? const AssetImage('assets/debug/driver-avatar-male.jpg')
            : null);
    const fallback = Icon(
      Icons.person_rounded,
      color: BrandColors.primary,
      size: 48,
    );
    return Semantics(
      key: const ValueKey('tracking-driver-photo'),
      button: avatar != null,
      onTap: avatar == null ? null : () => _showDriverPhoto(driver, avatar),
      label: avatar == null
          ? 'Foto de ${driver.name} indisponível'
          : 'Ver foto de ${driver.name}',
      child: ExcludeSemantics(
        child: Material(
          color: BrandColors.primary.withValues(alpha: 0.12),
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: avatar == null
                ? null
                : () => _showDriverPhoto(driver, avatar),
            child: SizedBox(
              width: photoSize,
              height: photoSize,
              child: avatar == null
                  ? fallback
                  : Image(
                      image: avatar,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => fallback,
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showDriverPhoto(
    AssignedDriver driver,
    ImageProvider avatar,
  ) async {
    final screenSize = MediaQuery.sizeOf(context);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: AppAppearance.paletteTransparent,
        insetPadding: const EdgeInsets.all(24),
        child: Semantics(
          label: 'Foto ampliada de ${driver.name}',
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

  void _returnHomeAfterCancelledRide(String id) {
    if (!mounted || (_trackingRequestId != id && _requeuedRequestId != id)) {
      return;
    }

    _trackingTimer?.cancel();
    _passengerLocationTimer?.cancel();
    _gpsDiagnosticsTimer?.cancel();
    _syncTrackingSocket(null);
    _clearLiveDriverPosition();
    setState(() {
      _trackingRequestId = null;
      _lastTrackingStatus = null;
      _requeuedRequestId = null;
      _trackingHadDriver = false;
      _trackingMapManuallyMoved = false;
      _trackingChatOpen = false;
      _trackingError = null;
      _pickupRoute = [];
      _pickupRouteKey = null;
      _passengerTripRoute = [];
      _passengerTripRouteKey = null;
      _arrivalWalkingRoute = [];
      _arrivalWalkingRouteKey = null;
      _arrivalWalkingRouteRequestedAt = null;
      _arrivalCarStopLocation = null;
      _arrivalCarStopRequestId = null;
    });
    _startCompassTracking();
    _cancelRideSelection();
    context.go('/client/home');
  }

  Future<void> _cancelTracking(String requestId, {String? status}) async {
    final confirmed = await showAppFullscreenModal<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: AppAppearance.surface,
        title: const Text('Cancelar corrida?'),
        content: Text(
          status == 'ARRIVED'
              ? 'O motorista já chegou. Ao cancelar, será cobrada a taxa de '
                    'cancelamento. Se você aguardar 5 minutos completos antes '
                    'de cancelar, o motorista também receberá a compensação.'
              : status == 'IN_PROGRESS'
              ? 'A viagem já começou. O cancelamento gera uma taxa igual ao '
                    'valor total da corrida.'
              : 'Se o motorista ainda não saiu, você não paga nada. Após a '
                    'partida, a taxa é proporcional ao tempo, distância e valor '
                    'da corrida e entra na sua próxima viagem. Se o motorista '
                    'cancelar, você não paga.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Voltar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Cancelar corrida'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await context.read<ServiceProvider>().updateStatus(
        requestId,
        'CANCELLED',
        reason: 'Cancelamento solicitado pelo passageiro',
      );
      _returnHomeAfterCancelledRide(requestId);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível cancelar: $error')),
        );
      }
    }
  }

  void _skipRating() {
    _trackingTimer?.cancel();
    _passengerLocationTimer?.cancel();
    _gpsDiagnosticsTimer?.cancel();
    if (!mounted) return;
    _syncTrackingSocket(null);
    _clearLiveDriverPosition();
    setState(() {
      _trackingRequestId = null;
      _pickupRoute = [];
      _pickupRouteKey = null;
      _passengerTripRoute = [];
      _passengerTripRouteKey = null;
      _arrivalWalkingRoute = [];
      _arrivalWalkingRouteKey = null;
      _arrivalWalkingRouteRequestedAt = null;
      _arrivalCarStopLocation = null;
      _arrivalCarStopRequestId = null;
    });
    _startCompassTracking();
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Avaliação ignorada.')));
  }

  Future<bool> _ensureRideRequestAllowed() async {
    final auth = context.read<AuthProvider>();
    if (auth.user?.role != 'CLIENT' ||
        auth.token == null ||
        auth.token!.isEmpty) {
      return true;
    }

    try {
      final orders = await _storeService.getCustomerStoreOrders();
      if (!mounted) return false;
      if (!orders.any((order) => order.isActive)) return true;

      _cancelRideSelection();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Aguarde a conclusão ou o cancelamento do pedido antes de solicitar uma viagem.',
          ),
        ),
      );
      context.go('/client/store-orders');
      return false;
    } catch (error, stack) {
      AppLogger.warn(
        'ClientHomeScreen',
        'Não foi possível verificar se há um pedido ativo antes da viagem.',
        error: error,
        stack: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Não foi possível verificar seus pedidos. Tente novamente antes de solicitar uma viagem.',
            ),
          ),
        );
      }
      return false;
    }
  }

  Future<void> _submit(ServiceProvider service) async {
    final canRequestRide = await _ensureRideRequestAllowed();
    if (!mounted || !canRequestRide) return;

    var origin = _origin;
    var destination = _destination;
    if (!_maps.isConfigured) {
      origin ??= _manualLocation(_originLatCtrl, _originLngCtrl, _originCtrl);
      destination ??= _manualLocation(_destLatCtrl, _destLngCtrl, _destCtrl);
    }
    if (origin == null || destination == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Selecione origem e destino ou informe as coordenadas nos detalhes.',
          ),
        ),
      );
      return;
    }
    if (_directTripDistanceKm(origin, destination) > _maxDirectTripDistanceKm) {
      _showInvalidTripDistance();
      return;
    }

    ServiceRequest? requestAwaitingCardAuthorization;
    var cardUiConfirmed = false;
    var cancellationAttempted = false;
    var requestCreationAttempted = false;
    var requestCreationReturned = false;
    try {
      final originAddress = _tripAddress(
        origin.formattedAddress ?? _originCtrl.text,
      );
      final destAddress = _tripAddress(
        destination.formattedAddress ?? _destCtrl.text,
      );
      final title = _titleCtrl.text.trim();
      final category = _categoryCtrl.text.trim();
      final quoteKey = _fareQuoteKey(category, _paymentMethod);
      var quote = _rideFareQuotes[quoteKey];
      final quoteMatchesRequest =
          quote != null &&
          quote['_originAddress'] == originAddress &&
          quote['_originLat'] == origin.lat &&
          quote['_originLng'] == origin.lng &&
          quote['_destAddress'] == destAddress &&
          quote['_destLat'] == destination.lat &&
          quote['_destLng'] == destination.lng;
      if (!quoteMatchesRequest) {
        await _refreshRideFareQuotes(
          provider: service,
          originLocation: origin,
          destinationLocation: destination,
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Atualizamos a cotação. Confira o valor e toque novamente para solicitar.',
              ),
            ),
          );
        }
        return;
      }
      final fareQuoteToken = quote['fareQuoteToken'];
      if (fareQuoteToken is! String || fareQuoteToken.isEmpty) {
        throw const FormatException('A cotação não retornou um token válido.');
      }
      final idempotencyKey = _rideRequestIdempotencyKey(
        title: title,
        category: category,
        originAddress: originAddress,
        origin: origin,
        destAddress: destAddress,
        destination: destination,
        fareQuoteToken: fareQuoteToken,
      );
      if (!mounted) return;
      requestCreationAttempted = true;
      var request = await service.createService(
        title: title,
        category: category,
        originAddress: originAddress,
        originLat: origin.lat,
        originLng: origin.lng,
        destAddress: destAddress,
        destLat: destination.lat,
        destLng: destination.lng,
        paymentMethod: _paymentMethod,
        pointTender: _pointTender,
        fareQuoteToken: fareQuoteToken,
        idempotencyKey: idempotencyKey,
        quietRide: _quietRide,
      );
      requestCreationReturned = true;
      if (request.paymentMethod == 'CARD') {
        requestAwaitingCardAuthorization = request;
        final clientSecret = request.paymentIntentClientSecret;
        if (request.status == 'PAYMENT_AUTHORIZING' &&
            clientSecret != null &&
            clientSecret.isNotEmpty) {
          if (kIsWeb) {
            final publishableKey = await service.getStripePublishableKey();
            if (!mounted) return;
            final confirmed = await showStripeIntentElementDialog(
              context,
              publishableKey: publishableKey,
              clientSecret: clientSecret,
              setupIntent: false,
            );
            if (!confirmed) {
              cancellationAttempted = true;
              await service.updateStatus(
                request.id,
                'CANCELLED',
                reason: 'Autorização do cartão cancelada pelo passageiro',
              );
              _clearRideRequestIdempotency();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text(
                      'Pagamento cancelado; a corrida não foi solicitada.',
                    ),
                  ),
                );
              }
              _clearRideRequestIdempotency();
              return;
            }
          } else {
            await service.presentStripePaymentSheet(clientSecret);
          }
          cardUiConfirmed = true;
          request = await service.authorizeRidePayment(request.id);
        }
        if (request.status == 'PAYMENT_AUTHORIZING' ||
            request.paymentStatus != 'AUTHORIZED') {
          throw StateError(
            'A Stripe ainda não confirmou o cartão. A corrida não foi enviada aos motoristas.',
          );
        }
      }
      _clearRideRequestIdempotency();
      if (mounted) _startTracking(request.id);
    } catch (error) {
      final definitiveCreateFailure =
          error is RideQuoteExpiredException ||
          error is PendingRideDebtException ||
          (error is RideCreationApiException && !error.outcomeMayBeUnknown);
      var preserveRequestKey =
          requestCreationAttempted &&
          !requestCreationReturned &&
          !definitiveCreateFailure;
      var message = error.toString();
      if (preserveRequestKey) {
        message =
            'Não foi possível confirmar se a solicitação foi registrada. Tente novamente para consultar a mesma corrida.';
      }
      if (error is RideQuoteExpiredException) {
        await _refreshRideFareQuotes(
          provider: service,
          originLocation: origin,
          destinationLocation: destination,
        );
        message =
            'A cotação expirou. Atualizamos o valor; confira e solicite novamente.';
      } else if (error is PendingRideDebtException) {
        message = error.message;
      }
      if (requestAwaitingCardAuthorization != null &&
          !cardUiConfirmed &&
          !cancellationAttempted) {
        try {
          await service.updateStatus(
            requestAwaitingCardAuthorization.id,
            'CANCELLED',
            reason: 'Autorização do cartão não concluída',
          );
          preserveRequestKey = false;
        } catch (cancellationError) {
          preserveRequestKey = true;
          message =
              '$message. Não foi possível cancelar a solicitação pendente: $cancellationError';
        }
      }
      if (!preserveRequestKey) _clearRideRequestIdempotency();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message.replaceFirst('Exception: ', '')),
            action: error is PendingRideDebtException
                ? SnackBarAction(
                    label: 'Pagar Pix',
                    onPressed: () => unawaited(_showRideDebtPayments()),
                  )
                : null,
          ),
        );
      }
    }
  }

  PlaceLocation? _manualLocation(
    TextEditingController lat,
    TextEditingController lng,
    TextEditingController address,
  ) {
    final latitude = double.tryParse(lat.text.replaceAll(',', '.'));
    final longitude = double.tryParse(lng.text.replaceAll(',', '.'));
    if (latitude == null ||
        longitude == null ||
        latitude == 0 ||
        longitude == 0) {
      return null;
    }
    return PlaceLocation(
      lat: latitude,
      lng: longitude,
      formattedAddress: address.text,
    );
  }
}
