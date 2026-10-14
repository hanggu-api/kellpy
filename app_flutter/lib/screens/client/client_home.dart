import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../constants/api_config.dart';
import '../../providers/location_provider.dart';
import '../../providers/service_provider.dart';
import '../../models/service_model.dart';
import '../../services/maps_service.dart';
import '../../services/fare_calculator.dart';
import '../../services/layout_service.dart';
import '../../services/ride_location_sync.dart';
import '../../services/pending_pix_ride_storage.dart';
import '../../models/home_layout.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/address_autocomplete_field.dart';
import '../../widgets/block_renderer.dart';
import '../../widgets/osm_map.dart';
import '../../widgets/pix_payment_dialog.dart';
import '../../widgets/screen_layout_body.dart';
import '../../widgets/payment_method_info.dart';
import '../../widgets/ride_payment_method_selector.dart';
import 'mercado_pago_card_entry.dart';
import '../../utils/address_format.dart';
import '../../utils/geo_distance.dart';
import '../../utils/service_status.dart';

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
        : 5.0;
    return MapAppearanceConfig(
      originIcon: _iconFromString(props['originIcon'] as String?),
      originColor: RideOption.parseHex(
        props['originColor'] as String? ?? '#1565C0',
        fallback: BrandColors.primary,
      ),
      destinationIcon: _iconFromString(props['destinationIcon'] as String?),
      destinationColor: RideOption.parseHex(
        props['destinationColor'] as String? ?? '#1F2937',
        fallback: Colors.black87,
      ),
      routeColor: RideOption.parseHex(
        props['routeColor'] as String? ?? '#1565C0',
        fallback: BrandColors.primary,
      ),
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
  const ClientHomeScreen({super.key});

  @override
  State<ClientHomeScreen> createState() => _ClientHomeScreenState();
}

class _ClientHomeScreenState extends State<ClientHomeScreen>
    with WidgetsBindingObserver {
  static const double _maxDirectTripDistanceKm = 100;

  final _titleCtrl = TextEditingController(text: 'Corrida VeloDireto');

  /// Fica vazia até o cliente escolher Carro ou Moto nos cards.
  final _categoryCtrl = TextEditingController();
  final _originCtrl = TextEditingController();
  final _destCtrl = TextEditingController();
  String _paymentMethod = 'CARD';
  bool _mercadoPagoReady = false;
  bool _pagBankReady = false;
  int _rideFarePocCents = 0;
  String? _changingActiveRidePaymentMethod;
  bool _mercadoPagoCardPaymentProcessing = false;

  final _originLatCtrl = TextEditingController();
  final _originLngCtrl = TextEditingController();
  final _destLatCtrl = TextEditingController();
  final _destLngCtrl = TextEditingController();
  late final MapsService _maps;
  late final RideLocationSync _rideLocationSync;
  final LocationProvider _location = LocationProvider();

  PlaceLocation? _origin;
  PlaceLocation? _destination;
  List<MapPoint> _route = [];
  bool _routeLoading = false;
  bool _locationReady = false;
  bool _locationLoading = false;
  LatLng? _currentLatLng;
  final MapController _mapController = MapController();
  final MapController _pickupMapController = MapController();
  final ScrollController _pageScrollController = ScrollController();
  final GlobalKey _destinationHomeKey = GlobalKey();
  FareEstimate? _fareEstimate;

  int? _selectedRide;
  bool _destinationSearchOpen = false;
  bool _editingLocations = false;
  final int _notificationsUnread = 3;
  double _mapRotation = 0;
  double _currentCompassHeading = 0;
  bool _followModeEnabled = true;
  StreamSubscription<MagnetometerEvent>? _compassSubscription;
  StreamSubscription<AccelerometerEvent>? _gravitySubscription;
  AccelerometerEvent? _lastGravity;
  bool _compassPrimed = false;
  bool _mapTilted = true;
  bool _pickingDestinationOnMap = false;
  int _routeAnimationSeq = 0;
  Timer? _nearbyDriversTimer;
  Timer? _trackingTimer;
  Timer? _passengerLocationTimer;
  String? _trackingRequestId;
  String? _requeuedRequestId;
  bool _trackingHadDriver = false;
  bool _trackingMapManuallyMoved = false;
  String? _closeDriverZoomRequestId;
  bool _passengerLocationCapturing = false;
  // Paleta do mapa nativo do iOS: pinos pretos (sao os unicos pontos de
  // referencia que se destacam) sobre fundo de rua claro.
  MapAppearanceConfig _mapAppearance = const MapAppearanceConfig(
    originIcon: Icons.trip_origin_rounded,
    originColor: Colors.black,
    destinationIcon: Icons.flag_rounded,
    destinationColor: Colors.black,
    // Azul de rota do mapa nativo do iOS. Preto brigaria com as ruas
    // amarelas/claras do fundo e sumiria onde a via e' larga.
    routeColor: Color(0xFF2F6FE4),
    routeWidth: 5,
  );
  String? _requestIdempotencyKey;
  bool _pixPrepaymentProcessing = false;
  List<LatLng> _pickupRoute = [];
  bool _trackingRefreshing = false;
  String? _pickupRouteKey;
  List<NearbyDriver> _nearbyDrivers = [];
  bool _nearbyAuthFailed = false;
  bool _nearbyDriversLoading = false;
  List<NearbyDriver>? _pendingNearbyDrivers;
  bool _nearbyDriversUpdateScheduled = false;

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
    WidgetsBinding.instance.addObserver(this);
    _maps = MapsService(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    _rideLocationSync = RideLocationSync(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    _layoutService = LayoutService(
      http.Client(),
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    _nearbyDriversTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => _refreshNearbyDrivers(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _useCurrentLocation();
      _loadLayout();
      _loadMercadoPagoPaymentConfig();
      unawaited(_restorePendingPixRide());
      _startCompassTracking();
      context
          .read<ServiceProvider>()
          .loadServices()
          .then((_) {
            if (!mounted) return null;
            return context.read<ServiceProvider>().restoreActiveService();
          })
          .then((active) {
            if (!mounted || active == null) return;
            _startTracking(active.id);
          })
          .catchError((_) {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_restorePendingPixRide());
    }
  }

  Future<void> _restorePendingPixRide() async {
    if (_pixPrepaymentProcessing) return;
    _pixPrepaymentProcessing = true;
    var retryPendingPix = false;
    try {
      final draft = await PendingPixRideStorage.read();
      if (!mounted || draft == null) return;

      final service = context.read<ServiceProvider>();
      if (draft.prepaymentId case final prepaymentId?) {
        final status = await service.refreshMercadoPagoPixPrepaymentStatus(
          prepaymentId,
        );
        final paymentStatus = '${status['status'] ?? 'PENDING'}';
        final serviceRequestId = status['serviceRequestId'] as String?;
        if (paymentStatus == 'PAID' &&
            serviceRequestId != null &&
            serviceRequestId.isNotEmpty) {
          await PendingPixRideStorage.clear();
          if (mounted) _startTracking(serviceRequestId);
          return;
        }
        if (paymentStatus == 'FAILED' ||
            paymentStatus == 'EXPIRED' ||
            paymentStatus == 'REFUND_PENDING' ||
            paymentStatus == 'REFUNDED') {
          await PendingPixRideStorage.clear();
          throw Exception(
            'Este Pix expirou ou foi reembolsado. Solicite uma nova corrida.',
          );
        }
        if (paymentStatus == 'PAID') {
          await _createRideFromPixDraft(service, draft);
          return;
        }
      }

      final prepayment = await service.createMercadoPagoPixPrepayment(
        category: draft.category,
        originAddress: draft.originAddress,
        originLat: draft.originLat,
        originLng: draft.originLng,
        destAddress: draft.destAddress,
        destLat: draft.destLat,
        destLng: draft.destLng,
        idempotencyKey: draft.idempotencyKey,
      );
      final prepaymentId = prepayment['prepaymentId'] as String?;
      if (prepaymentId == null || prepaymentId.isEmpty) {
        throw Exception('O Mercado Pago não retornou o identificador do Pix');
      }
      final savedDraft = draft.withPrepaymentId(prepaymentId);
      await PendingPixRideStorage.save(savedDraft);

      if (prepayment['status'] != 'PAID') {
        final qrCode = prepayment['qrCode'] as String?;
        if (qrCode == null || qrCode.isEmpty) {
          throw Exception('O Mercado Pago não retornou o código Pix');
        }
        final expiresAt = DateTime.tryParse('${prepayment['expiresAt'] ?? ''}');
        final paid = await _showPixPrepaymentDialog(
          service: service,
          prepayment: prepayment,
          prepaymentId: prepaymentId,
          qrCode: qrCode,
          expiresAt: expiresAt,
        );
        if (paid != true) {
          _showPixResumeSnackBar();
          return;
        }
      }

      await _createRideFromPixDraft(service, savedDraft);
    } catch (error) {
      if (!mounted) return;
      final canRetry = await PendingPixRideStorage.read() != null;
      if (!mounted) return;
      retryPendingPix = await _showPixRecoveryError(error, canRetry: canRetry);
    } finally {
      _pixPrepaymentProcessing = false;
    }
    if (retryPendingPix && mounted) {
      unawaited(_restorePendingPixRide());
    }
  }

  Future<bool> _showPixRecoveryError(
    Object error, {
    required bool canRetry,
  }) async {
    final message = error.toString().replaceFirst('Exception: ', '');
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Não foi possível carregar sua corrida'),
        content: Text(
          canRetry
              ? '$message\n\nOs dados do Pix foram preservados. '
                    'Se ele já foi pago, tentar novamente não gera outra cobrança.'
              : message,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Fechar'),
          ),
          if (canRetry)
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('Tentar novamente'),
            ),
        ],
      ),
    ).then((retry) => retry ?? false);
  }

  Future<bool?> _showPixPrepaymentDialog({
    required ServiceProvider service,
    required Map<String, dynamic> prepayment,
    required String prepaymentId,
    required String qrCode,
    required DateTime? expiresAt,
  }) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => RidePixPrepaymentDialog(
        prepaymentId: prepaymentId,
        qrCodeText: qrCode,
        qrCodeBase64: prepayment['qrCodeBase64'] as String?,
        amount: (prepayment['amount'] as num?)?.toDouble() ?? 0.5,
        expiresAt: expiresAt ?? DateTime.now().add(const Duration(minutes: 10)),
        checkStatus: (id) async {
          final payment = await service.refreshMercadoPagoPixPrepaymentStatus(
            id,
          );
          return '${payment['status'] ?? 'PENDING'}';
        },
      ),
    );
  }

  Future<void> _createRideFromPixDraft(
    ServiceProvider service,
    PendingPixRideDraft draft,
  ) async {
    final prepaymentId = draft.prepaymentId;
    if (prepaymentId == null || prepaymentId.isEmpty) {
      throw Exception('Não foi possível recuperar o pagamento Pix');
    }
    final request = await service.createService(
      title: draft.title,
      category: draft.category,
      originAddress: draft.originAddress,
      originLat: draft.originLat,
      originLng: draft.originLng,
      destAddress: draft.destAddress,
      destLat: draft.destLat,
      destLng: draft.destLng,
      paymentMethod: 'PIX',
      idempotencyKey: draft.idempotencyKey,
      pixPrepaymentId: prepaymentId,
    );
    await PendingPixRideStorage.clear();
    _requestIdempotencyKey = null;
    if (mounted) _startTracking(request.id);
  }

  void _showPixResumeSnackBar() {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: const Text('O Pix continua pendente. Retome para continuar.'),
        action: SnackBarAction(
          label: 'Retomar Pix',
          onPressed: () => unawaited(_restorePendingPixRide()),
        ),
      ),
    );
  }

  Future<void> _loadMercadoPagoPaymentConfig() async {
    final service = context.read<ServiceProvider>();
    try {
      final config = await service.getMercadoPagoPaymentConfig();
      final pagBankConfig = config['gateway'] == 'PAGBANK'
          ? await service.getPagBankCheckoutConfig()
          : null;
      if (!mounted) return;
      setState(() {
        _mercadoPagoReady =
            config['enabled'] == true && config['gateway'] == 'MERCADOPAGO';
        _pagBankReady = pagBankConfig?['pagBankEnabled'] == true;
        _rideFarePocCents = config['rideFarePocCents'] is num
            ? (config['rideFarePocCents'] as num).toInt()
            : 0;
        _syncPaymentMethodSelection();
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _mercadoPagoReady = false;
        _pagBankReady = false;
        _rideFarePocCents = 0;
        _syncPaymentMethodSelection();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error.toString().replaceFirst('Exception: ', '')),
        ),
      );
    }
  }

  Future<void> _loadLayout() async {
    if (mounted) setState(() => _layoutLoading = true);
    final layout = await _layoutService.loadHome('CLIENT');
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

  List<RideOption> _paymentMethods() {
    final block = _blockOfType('payment_selector');
    final configuredMethods = block == null
        ? const <RideOption>[
            RideOption(
              key: 'PIX',
              label: 'Pix',
              icon: 'pix',
              color: Color(0xFF1565C0),
            ),
            RideOption(
              key: 'CARD',
              label: 'Cartão de crédito com motorista',
              icon: 'credit_card',
              color: Color(0xFF1565C0),
            ),
            RideOption(
              key: 'CASH',
              label: 'Dinheiro direto com motorista',
              icon: 'payments',
              color: Color(0xFF2E7D32),
            ),
          ]
        : RideOption.listFrom(block.props, 'methods');
    final methods = <String, RideOption>{};
    for (final method in configuredMethods) {
      if (method.key == 'CARD' ||
          method.key == 'MP_CHECKOUT' ||
          method.key == 'PAGBANK_CARD') {
        if (_mercadoPagoReady) {
          methods.putIfAbsent(
            'MP_CHECKOUT',
            () => const RideOption(
              key: 'MP_CHECKOUT',
              label: 'Cartão Mercado Pago (checkout após a corrida)',
              icon: 'credit_card',
              color: Color(0xFF1565C0),
            ),
          );
        }
        if (_pagBankReady) {
          methods.putIfAbsent(
            'PAGBANK_CARD',
            () => const RideOption(
              key: 'PAGBANK_CARD',
              label: 'Cartão PagBank (após a corrida)',
              icon: 'credit_card',
              color: Color(0xFF1565C0),
            ),
          );
        }
      } else if (method.key == 'PIX' || method.key == 'PAGBANK_PIX') {
        if (_mercadoPagoReady) {
          methods.putIfAbsent(
            'PIX',
            () => const RideOption(
              key: 'PIX',
              label: 'Pix pelo Mercado Pago (após a corrida)',
              icon: 'pix',
              color: Color(0xFF1565C0),
            ),
          );
        } else if (_pagBankReady) {
          methods.putIfAbsent(
            'PAGBANK_PIX',
            () => const RideOption(
              key: 'PAGBANK_PIX',
              label: 'Pix PagBank (após a corrida)',
              icon: 'pix',
              color: Color(0xFF1565C0),
            ),
          );
        }
      } else if (method.key == 'CASH') {
        methods.putIfAbsent(
          'CASH',
          () => RideOption(
            key: 'CASH',
            label: 'Dinheiro direto com motorista',
            icon: method.icon,
            color: method.color,
          ),
        );
      }
    }
    methods.putIfAbsent(
      'CASH',
      () => const RideOption(
        key: 'CASH',
        label: 'Dinheiro direto com motorista',
        icon: 'payments',
        color: Color(0xFF2E7D32),
      ),
    );
    return methods.values.toList();
  }

  void _syncPaymentMethodSelection() {
    final methods = _paymentMethods();
    if (methods.any((method) => method.key == _paymentMethod)) return;
    if (methods.isNotEmpty) _paymentMethod = methods.first.key;
  }

  Map<String, BlockBuilder> get _homeBlockBuilders => {
    'destination': (context, block) => _destinationBlock(block),
    'route_summary': (context, block) => _routeSummaryBlock(block),
    'ride_options': (context, block) => _rideOptionsBlock(block),
    'payment_selector': (context, block) => _paymentSelectorBlock(block),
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
                style: const TextStyle(fontWeight: FontWeight.w800),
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
    WidgetsBinding.instance.removeObserver(this);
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
    _rideLocationSync.dispose();
    _pageScrollController.dispose();
    _mapController.dispose();
    _pickupMapController.dispose();
    _nearbyDriversTimer?.cancel();
    _trackingTimer?.cancel();
    _passengerLocationTimer?.cancel();
    super.dispose();
  }

  Future<void> _onOriginSelected(PlaceLocation loc) async {
    if (!mounted) return;
    setState(() => _origin = loc);
    await _updateRoute();
  }

  Future<void> _onDestinationSelected(PlaceLocation loc) async {
    if (!mounted) return;
    setState(() {
      _destination = loc;
      _destinationSearchOpen = false;
    });
    await _updateRoute();
  }

  void _cancelRideSelection() {
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _routeAnimationSeq++;
      _destination = null;
      _destCtrl.clear();
      _destLatCtrl.clear();
      _destLngCtrl.clear();
      _route = [];
      _routeLoading = false;
      _fareEstimate = null;
      _selectedRide = null;
      _categoryCtrl.text = '';
      _destinationSearchOpen = false;
      _pickingDestinationOnMap = false;
    });
    final origin = _origin;
    if (origin != null) {
      _moveCamera(LatLng(origin.lat, origin.lng), 15);
    }
  }

  void _startMapDestinationPicker() {
    if (!mounted) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _destinationSearchOpen = false;
      _pickingDestinationOnMap = true;
    });
  }

  void _showNotifications() => context.push('/client/notifications');

  Future<void> _selectDestinationOnMap(LatLng point) async {
    if (!mounted) return;
    setState(() => _pickingDestinationOnMap = false);
    final address = await _maps.reverseGeocode(point.latitude, point.longitude);
    if (!mounted) return;
    _destCtrl.text = address == null
        ? 'Destino selecionado no mapa'
        : normalizeAddressText(address);
    await _onDestinationSelected(
      PlaceLocation(
        lat: point.latitude,
        lng: point.longitude,
        formattedAddress: address,
      ),
    );
  }

  Future<void> _updateRoute() async {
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
    _fitRouteOnMap();
    await _animateRouteCamera();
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

  double _routeZoom({
    required double latitudeSpan,
    required double longitudeSpan,
  }) {
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final viewportHeight = (MediaQuery.sizeOf(context).height * .52).clamp(
      390.0,
      620.0,
    );
    const routePadding = 1.55;
    final paddedLat = math.max(latitudeSpan * routePadding, 0.008);
    final paddedLng = math.max(longitudeSpan * routePadding, 0.008);

    // Web Mercator aproximado: escolhe o menor zoom permitido pela largura
    // ou altura, garantindo que a rota inteira caiba em ambas as dimensões.
    final zoomForWidth =
        math.log((360 * viewportWidth * .88) / (256 * paddedLng)) / math.ln2;
    final zoomForHeight =
        math.log((360 * viewportHeight * .78) / (256 * paddedLat)) / math.ln2;
    return math.min(
      15.5,
      math.max(10.0, math.min(zoomForWidth, zoomForHeight)),
    );
  }

  List<LatLng> _routeCameraPoints() => [
    if (_origin != null) LatLng(_origin!.lat, _origin!.lng),
    if (_destination != null) LatLng(_destination!.lat, _destination!.lng),
    ..._route.map((point) => LatLng(point.lat, point.lng)),
  ];

  ({LatLng center, double zoom}) _routeOverview() {
    final points = _routeCameraPoints();
    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLng = points.first.longitude;
    var maxLng = points.first.longitude;
    for (final point in points.skip(1)) {
      minLat = math.min(minLat, point.latitude);
      maxLat = math.max(maxLat, point.latitude);
      minLng = math.min(minLng, point.longitude);
      maxLng = math.max(maxLng, point.longitude);
    }
    final latitudeSpan = maxLat - minLat;
    final longitudeSpan = maxLng - minLng;
    return (
      center: LatLng((minLat + maxLat) / 2, (minLng + maxLng) / 2),
      zoom: _routeZoom(
        latitudeSpan: latitudeSpan,
        longitudeSpan: longitudeSpan,
      ),
    );
  }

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

  Future<void> _animateRouteCamera() async {
    final origin = _origin;
    final destination = _destination;
    if (origin == null || destination == null) return;
    final points = _routeCameraPoints();
    if (points.length < 2) return;
    final sequence = ++_routeAnimationSeq;
    final overview = _routeOverview();

    Future<bool> move(LatLng center, double zoom, Duration duration) async {
      if (!mounted || sequence != _routeAnimationSeq) return false;
      _moveCamera(center, zoom);
      await Future<void>.delayed(duration);
      return mounted && sequence == _routeAnimationSeq;
    }

    // Mantém início, fim e rota completos na janela. Não aproxima em etapas,
    // pois isso escondia uma das pontas enquanto o passageiro confirmava.
    await move(
      overview.center,
      overview.zoom,
      const Duration(milliseconds: 700),
    );
  }

  void _fitRouteOnMap() {
    final points = _routeCameraPoints();
    if (points.length < 2) return;
    var minLat = points.first.latitude;
    var maxLat = points.first.latitude;
    var minLng = points.first.longitude;
    var maxLng = points.first.longitude;
    for (final point in points.skip(1)) {
      minLat = math.min(minLat, point.latitude);
      maxLat = math.max(maxLat, point.latitude);
      minLng = math.min(minLng, point.longitude);
      maxLng = math.max(maxLng, point.longitude);
    }
    final zoom = _routeZoom(
      latitudeSpan: maxLat - minLat,
      longitudeSpan: maxLng - minLng,
    );
    _moveCamera(LatLng((minLat + maxLat) / 2, (minLng + maxLng) / 2), zoom);
  }

  Future<void> _useCurrentLocation() async {
    if (_locationLoading || !mounted) return;
    setState(() => _locationLoading = true);
    try {
      final position = await _location.getCurrentPosition();
      if (!mounted) return;
      _originCtrl.text = 'Minha localização atual';
      final location = PlaceLocation(
        lat: position.latitude,
        lng: position.longitude,
        formattedAddress: null,
      );
      setState(() {
        _locationReady = true;
        _locationLoading = false;
        _currentLatLng = LatLng(position.latitude, position.longitude);
      });
      await _refreshNearbyDrivers();
      await _onOriginSelected(location);
      _moveCamera(LatLng(position.latitude, position.longitude), 15);
      final address = await _maps.reverseGeocode(
        position.latitude,
        position.longitude,
      );
      if (!mounted || address == null || address.isEmpty) return;
      final formatted = normalizeAddressText(address);
      _originCtrl.text = formatted;
      setState(() {
        _origin = PlaceLocation(
          lat: position.latitude,
          lng: position.longitude,
          formattedAddress: formatted,
        );
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _locationLoading = false;
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Não foi possível obter sua localização: $error'),
        ),
      );
    }
  }

  Future<void> _refreshNearbyDrivers() async {
    final current = _currentLatLng;
    if (current == null || _nearbyAuthFailed || _nearbyDriversLoading) return;
    _nearbyDriversLoading = true;
    try {
      final drivers = await _maps.getNearbyDrivers(
        lat: current.latitude,
        lng: current.longitude,
      );
      if (!mounted || _nearbyDriversEqual(drivers)) return;
      _pendingNearbyDrivers = List<NearbyDriver>.unmodifiable(drivers);
      if (_nearbyDriversUpdateScheduled) return;
      _nearbyDriversUpdateScheduled = true;
      WidgetsBinding.instance.endOfFrame.then((_) {
        _nearbyDriversUpdateScheduled = false;
        if (!mounted) return;
        final pending = _pendingNearbyDrivers;
        _pendingNearbyDrivers = null;
        if (pending == null || _nearbyDriversEqual(pending)) return;
        setState(() => _nearbyDrivers = pending);
      });
    } on NearbyDriversAuthError {
      // A lista de motoristas próximos é apenas decorativa na Home. Se o
      // endpoint opcional rejeitar a sessão, a tela continua utilizável para
      // buscar destino e solicitar a corrida; operações críticas continuam
      // responsáveis por validar a autenticação.
      _nearbyDriversTimer?.cancel();
      if (!mounted) return;
      setState(() => _nearbyAuthFailed = true);
    } finally {
      _nearbyDriversLoading = false;
    }
  }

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
    if (ApiConfig.requireDatabaseLayouts &&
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
                      'A Home do passageiro exige um layout publicado no banco.',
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
    final service = context.watch<ServiceProvider>();
    ServiceRequest? trackingRequest;
    if (_trackingRequestId != null) {
      trackingRequest = service.currentRequest?.id == _trackingRequestId
          ? service.currentRequest
          : _findRequest(service.requests, _trackingRequestId!);
    }
    final tracking = _trackingRequestId != null;
    final currentLocation = GoRouter.of(
      context,
    ).routerDelegate.currentConfiguration.uri.toString();
    final currentUri = GoRouter.of(
      context,
    ).routerDelegate.currentConfiguration.uri;
    if (currentUri.queryParameters['ratingDone'] == '1' &&
        _trackingRequestId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _trackingTimer?.cancel();
        _passengerLocationTimer?.cancel();
        final userId = context.read<AuthProvider>().user?.id;
        if (userId != null && _trackingRequestId != null) {
          unawaited(
            _rideLocationSync.flush(
              serviceId: _trackingRequestId!,
              userId: userId,
              role: 'CLIENT',
            ),
          );
        }
        setState(() => _trackingRequestId = null);
        context.go('/client/home');
      });
    }
    final selectedIndex = switch (currentLocation) {
      '/client/history' => 1,
      '/client/profile' => 2,
      _ => 0,
    };
    final showBottomNavigation =
        currentLocation == '/client/home' &&
        !_destinationSearchOpen &&
        !_pickingDestinationOnMap &&
        !tracking &&
        _destination == null;

    return Scaffold(
      backgroundColor: BrandColors.background,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: SingleChildScrollView(
              controller: _pageScrollController,
              padding: const EdgeInsets.only(bottom: 24),
              child: Column(
                crossAxisAlignment: tracking
                    ? CrossAxisAlignment.stretch
                    : CrossAxisAlignment.center,
                children: [
                  if (!_destinationSearchOpen || tracking) _buildMap(),
                  if (tracking && trackingRequest?.status == 'ARRIVED')
                    _pickupPhotoBelowMap(trackingRequest!),
                  if (_destinationSearchOpen && !tracking)
                    _buildDestinationSearch()
                  else if (!tracking)
                    Container(
                      decoration: const BoxDecoration(
                        color: BrandColors.surface,
                        borderRadius: BorderRadius.vertical(
                          top: Radius.circular(28),
                        ),
                      ),
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (_layout.blocks.isNotEmpty)
                            BlockRenderer(
                              layout: _layout,
                              builders: _homeBlockBuilders,
                              hasDestination: _destination != null,
                            )
                          else ...[
                            _buildRouteSummary(),
                            const SizedBox(height: 16),
                            if (_destination != null && !_editingLocations) ...[
                              const SizedBox(height: 4),
                              _buildRideOptions(),
                              const SizedBox(height: 4),
                              if (_selectedRide != null)
                                _buildPaymentMethodSelector(),
                            ],
                          ],
                          if (_destination != null && !_editingLocations) ...[
                            if (service.error != null) ...[
                              const SizedBox(height: 14),
                              Text(
                                service.error!,
                                style: const TextStyle(
                                  color: BrandColors.error,
                                ),
                              ),
                            ],
                            if (_requeuedRequestId != null) ...[
                              const SizedBox(height: 8),
                              const Row(
                                children: [
                                  Icon(
                                    Icons.radar_rounded,
                                    color: BrandColors.primary,
                                  ),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Seu pedido continua ativo. Buscando outro motorista.',
                                      style: TextStyle(
                                        color: BrandColors.ink,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                            const SizedBox(height: 12),
                            _requeuedRequestId != null
                                ? ElevatedButton.icon(
                                    onPressed: null,
                                    icon: const Icon(Icons.radar_rounded),
                                    label: const Text(
                                      'Buscando outro motorista',
                                    ),
                                  )
                                : service.loading
                                ? const Center(
                                    child: CircularProgressIndicator(),
                                  )
                                : ElevatedButton.icon(
                                    onPressed:
                                        _selectedRide == null ||
                                            (_blockOfType('payment_selector') !=
                                                    null &&
                                                _paymentMethods().isEmpty)
                                        ? null
                                        : () => _submit(service),
                                    icon: const Icon(
                                      Icons.arrow_forward_rounded,
                                    ),
                                    label: Text(
                                      'Procurar motorista de ${_categoryCtrl.text == 'moto' ? 'moto' : 'carro'}',
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: BrandColors.primary,
                                      foregroundColor: Colors.white,
                                      disabledBackgroundColor: const Color(
                                        0xFFD8E2F4,
                                      ),
                                      disabledForegroundColor:
                                          BrandColors.muted,
                                      minimumSize: const Size.fromHeight(56),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(18),
                                      ),
                                    ),
                                  ),
                            if (_destination != null) ...[
                              const SizedBox(height: 12),
                              TextButton.icon(
                                onPressed: service.loading
                                    ? null
                                    : _requeuedRequestId != null
                                    ? () => _cancelTracking(_requeuedRequestId!)
                                    : _cancelRideSelection,
                                icon: const Icon(Icons.close_rounded),
                                label: Text(
                                  _requeuedRequestId != null
                                      ? 'Cancelar pedido'
                                      : 'Cancelar viagem',
                                ),
                                style: TextButton.styleFrom(
                                  foregroundColor: BrandColors.error,
                                  backgroundColor: Colors.transparent,
                                  minimumSize: const Size.fromHeight(40),
                                  padding: EdgeInsets.zero,
                                ),
                              ),
                            ],
                          ],
                        ],
                      ),
                    )
                  else
                    _trackingLayout(trackingRequest),
                ],
              ),
            ),
          ),
          if (!_destinationSearchOpen && !tracking)
            Positioned(
              top: 12,
              right: 16,
              child: SizedBox(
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
                                  color: Colors.white,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900,
                                ),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white,
                    elevation: 2,
                    fixedSize: const Size(44, 44),
                    shape: const CircleBorder(),
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: showBottomNavigation
          ? SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                child: _floatingNavBar(selectedIndex),
              ),
            )
          : null,
    );
  }

  /// Rodapé flutuante do passageiro em estilo Uber: caixa branca em cápsula
  /// (100% arredondado) com sombra suave e sem borda preta. O item ativo ganha
  /// um círculo preto com o ícone branco e o rótulo fica oculto; os inativos
  /// exibem o ícone e o rótulo em cinza.
  Widget _floatingNavBar(int selectedIndex) {
    const icons = [
      Icons.home_outlined,
      Icons.receipt_long_outlined,
      Icons.person_outline,
    ];
    const activeIcons = [Icons.home, Icons.receipt_long, Icons.person];
    const labels = ['Início', 'Atividade', 'Conta'];
    const routes = ['/client/home', '/client/history', '/client/profile'];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1F000000),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Row(
        children: List.generate(labels.length, (index) {
          final selected = selectedIndex == index;
          return Expanded(
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: () {
                  if (!selected) context.go(routes[index]);
                },
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        curve: Curves.easeOut,
                        width: 34,
                        height: 34,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: selected ? Colors.black : Colors.transparent,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          selected ? activeIcons[index] : icons[index],
                          size: 20,
                          color: selected ? Colors.white : BrandColors.muted,
                        ),
                      ),
                      const SizedBox(height: 1),
                      // O rótulo do item ativo fica oculto (mantemos o espaço
                      // para o círculo preto continuar alinhado aos demais).
                      Text(
                        labels[index],
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        softWrap: false,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: selected
                              ? Colors.transparent
                              : BrandColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
      ),
    );
  }

  Widget _trackingLocationStatus(ServiceRequest? request) {
    final now = DateTime.now();
    final driverAt = request?.assignedDriver?.locationUpdatedAt;
    final passengerAt = request?.passengerLocation?.updatedAt;
    String age(DateTime? timestamp) {
      if (timestamp == null) return 'sem posição';
      final seconds = now.difference(timestamp).inSeconds;
      if (seconds < 0) return 'agora';
      if (seconds < 60) return 'há ${seconds}s';
      return 'há ${now.difference(timestamp).inMinutes} min';
    }

    String line(String label, DateTime? timestamp) {
      final fresh =
          timestamp != null &&
          now.difference(timestamp) <= const Duration(seconds: 45);
      return '$label: ${fresh ? 'atualizada' : 'desatualizada'} · ${age(timestamp)}';
    }

    final driverFresh =
        driverAt != null &&
        now.difference(driverAt) <= const Duration(seconds: 45);
    final passengerFresh =
        passengerAt != null &&
        now.difference(passengerAt) <= const Duration(seconds: 45);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: .96),
        borderRadius: BorderRadius.circular(12),
        boxShadow: const [
          BoxShadow(
            color: Color(0x18000000),
            blurRadius: 8,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            line('Motorista', driverAt),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: driverFresh ? BrandColors.primary : Colors.red.shade700,
            ),
          ),
          Text(
            line('Passageiro', passengerAt),
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: passengerFresh ? BrandColors.primary : Colors.red.shade700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMap() {
    final trackedRequest =
        context.read<ServiceProvider>().currentRequest?.id == _trackingRequestId
        ? context.read<ServiceProvider>().currentRequest
        : null;
    final trackedDriver = trackedRequest?.assignedDriver;
    final origin = _origin;
    final currentLocation = _currentLatLng;
    final driverDistanceMeters =
        trackedDriver?.lat != null &&
            trackedDriver?.lng != null &&
            currentLocation != null
        ? distanceBetweenMeters(
            currentLocation,
            LatLng(trackedDriver!.lat!, trackedDriver.lng!),
          )
        : null;
    final originMatchesCurrentLocation =
        origin != null &&
        currentLocation != null &&
        (origin.lat - currentLocation.latitude).abs() < 0.00005 &&
        (origin.lng - currentLocation.longitude).abs() < 0.00005;
    final markers = <Marker>[
      if (origin != null && !originMatchesCurrentLocation)
        Marker(
          point: LatLng(origin.lat, origin.lng),
          width: 52,
          height: 58,
          alignment: Alignment.bottomCenter,
          child: Image.asset(
            'assets/icon/pin_user.png',
            width: 52,
            height: 58,
            fit: BoxFit.contain,
            errorBuilder: (context, error, stackTrace) => Icon(
              _mapAppearance.originIcon,
              color: _mapAppearance.originColor,
              size: 36,
            ),
          ),
        ),
      if (_destination != null)
        Marker(
          point: LatLng(_destination!.lat, _destination!.lng),
          width: 52,
          height: 58,
          alignment: Alignment.bottomCenter,
          child: Image.asset(
            'assets/icon/pin_user.png',
            width: 52,
            height: 58,
            fit: BoxFit.contain,
            semanticLabel: 'Destino',
            errorBuilder: (context, error, stackTrace) => Icon(
              _mapAppearance.destinationIcon,
              color: _mapAppearance.destinationColor,
              size: 36,
            ),
          ),
        ),
    ];
    final routePoints = _trackingRequestId != null
        ? _pickupRoute
        : _route.map((point) => LatLng(point.lat, point.lng)).toList();
    final vehicleMarkers = <MapboxVehicleMarker>[
      // Ícones de motoristas próximos somem ao traçar a rota (destino
      // escolhido) para não poluir a visualização do trajeto.
      if (_trackingRequestId == null && _destination == null)
        ..._nearbyDrivers.map(
          (driver) => MapboxVehicleMarker(
            id: 'driver-${driver.id}',
            position: LatLng(driver.lat, driver.lng),
            assetPath: driver.vehicle == 'moto'
                ? 'assets/map_markers/motorcycle.png'
                : 'assets/map_markers/car.png',
            title: driver.vehicle == 'moto' ? 'Moto' : 'Carro',
          ),
        ),
      if (trackedDriver?.lat != null && trackedDriver?.lng != null)
        MapboxVehicleMarker(
          id: 'assigned-driver',
          position: LatLng(trackedDriver!.lat!, trackedDriver.lng!),
          assetPath: trackedDriver.vehicleType == 'moto'
              ? 'assets/map_markers/motorcycle.png'
              : 'assets/map_markers/car.png',
          title: trackedDriver.vehicleType == 'moto' ? 'Moto' : 'Carro',
          pulsing: true,
        ),
    ];

    final mapHeight =
        (MediaQuery.sizeOf(context).height *
                (_trackingRequestId != null
                    ? .38
                    : (_selectedRide == null ? .52 : .43)))
            .clamp(_trackingRequestId != null ? 280.0 : 320.0, 620.0)
            .toDouble();
    return SizedBox(
      height: mapHeight,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
        child: Stack(
          children: [
            Positioned.fill(
              child: OsmMap(
                controller: _mapController,
                initialCenter:
                    _currentLatLng ?? const LatLng(-5.5058, -47.4537),
                initialZoom: 15,
                pitch: _mapTilted ? 30 : 0,
                markers: markers,
                vehicleMarkers: vehicleMarkers,
                routePoints: routePoints,
                routeColor: _trackingRequestId != null
                    ? const Color(0xFF14532D)
                    : _mapAppearance.routeColor,
                routeStrokeWidth: _trackingRequestId != null
                    ? 7
                    : _mapAppearance.routeWidth,
                onUserInteraction: () {
                  if (_trackingRequestId != null) {
                    _trackingMapManuallyMoved = true;
                  }
                },
                onTap: _pickingDestinationOnMap
                    ? _selectDestinationOnMap
                    : null,
                myLocationEnabled: _locationReady,
                myLocation: _currentLatLng,
              ),
            ),
            if (_destination == null)
              Positioned(
                top: 16,
                left: 16,
                right: 16,
                child: Row(
                  children: [
                    _mapHeaderButton(
                      icon: Icons.menu_rounded,
                      tooltip: 'Perfil',
                      onPressed: () => context.push('/client/profile'),
                    ),
                    const SizedBox(width: 8),
                    const Spacer(),
                    Container(
                      constraints: BoxConstraints(
                        maxWidth: MediaQuery.sizeOf(context).width - 96,
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 13,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: .96),
                        borderRadius: BorderRadius.circular(18),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x18000000),
                            blurRadius: 12,
                            offset: Offset(0, 4),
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
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              driverDistanceMeters == null
                                  ? 'Sua localização'
                                  : 'Motorista a ${formatDistanceMeters(driverDistanceMeters)} de você',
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
                  ],
                ),
              ),
            if (_destination == null)
              Positioned(
                right: 16,
                bottom: 76,
                child: SizedBox(
                  width: 48,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _mapControlButton(
                        icon: Icons.add_rounded,
                        tooltip: 'Aumentar zoom',
                        onPressed: () => _changeMapZoom(1),
                      ),
                      const SizedBox(height: 8),
                      _mapControlButton(
                        icon: Icons.remove_rounded,
                        tooltip: 'Diminuir zoom',
                        onPressed: () => _changeMapZoom(-1),
                      ),
                      const SizedBox(height: 8),
                      _mapControlButton(
                        icon: _mapTilted
                            ? Icons.explore_rounded
                            : Icons.threed_rotation_rounded,
                        tooltip: _mapTilted
                            ? 'Voltar para a visão 2D'
                            : 'Inclinar o mapa (3D)',
                        onPressed: _toggleMapInclination,
                      ),
                    ],
                  ),
                ),
              ),
            if (_destination == null)
              Positioned(
                right: 16,
                bottom: 80,
                child: FloatingActionButton.small(
                  heroTag: 'follow_mode',
                  onPressed: _toggleFollowMode,
                  backgroundColor: _followModeEnabled
                      ? BrandColors.primary
                      : Colors.white,
                  foregroundColor: _followModeEnabled
                      ? Colors.white
                      : BrandColors.primary,
                  child: Icon(
                    _followModeEnabled
                        ? Icons.navigation_rounded
                        : Icons.explore_off_rounded,
                  ),
                ),
              ),
            if (_destination == null)
              Positioned(
                right: 16,
                bottom: 16,
                child: FloatingActionButton.small(
                  heroTag: 'recenter',
                  onPressed: _locationLoading ? null : _useCurrentLocation,
                  backgroundColor: Colors.white,
                  foregroundColor: BrandColors.primary,
                  child: _locationLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.my_location_rounded),
                ),
              ),
            if (_trackingRequestId != null)
              Positioned(
                left: 12,
                right: 72,
                bottom: 12,
                child: _trackingLocationStatus(trackedRequest),
              ),
            if (_pickingDestinationOnMap)
              Positioned(
                top: 18,
                left: 18,
                right: 18,
                child: Material(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  elevation: 3,
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                    child: Text(
                      'Toque no mapa para escolher o destino',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                ),
              ),
            if (_routeLoading) const Center(child: CircularProgressIndicator()),
          ],
        ),
      ),
    );
  }

  Widget _pickupPhotoBelowMap(ServiceRequest request) {
    final mapHeight = (MediaQuery.sizeOf(context).height * .38)
        .clamp(280.0, 620.0)
        .toDouble();
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
      child: SizedBox(
        height: (mapHeight * .5).clamp(120.0, 190.0).toDouble(),
        width: double.infinity,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(18),
          child: _pickupStreetPhoto(request.originLat, request.originLng),
        ),
      ),
    );
  }

  Widget _mapControlButton({
    required IconData icon,
    required String tooltip,
    required VoidCallback onPressed,
  }) => Material(
    color: Colors.white.withValues(alpha: .96),
    borderRadius: BorderRadius.circular(14),
    elevation: 2,
    child: IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, color: BrandColors.ink, size: 22),
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      padding: EdgeInsets.zero,
    ),
  );

  void _changeMapZoom(double delta) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        final camera = _mapController.camera;
        final zoom = (camera.zoom + delta).clamp(3.0, 19.0).toDouble();
        _mapController.moveAndRotate(camera.center, zoom, _mapRotation);
      } catch (_) {
        // O mapa ainda pode estar montando no primeiro frame.
      }
    });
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
            color: Colors.white.withValues(alpha: .97),
            borderRadius: BorderRadius.circular(14),
            boxShadow: const [
              BoxShadow(
                color: Color(0x22000000),
                blurRadius: 8,
                offset: Offset(0, 3),
              ),
            ],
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
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      _fareLabel(category),
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w900,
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
                              fontSize: 10,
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
                              fontSize: 10,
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
              color: const Color(0xFF1565C0),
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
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
    if (!_followModeEnabled) return;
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
          if (!mounted) return;
          final heading = _tiltCompensatedHeading(event);
          if (heading == null) return;
          // Primeira leitura cola direto; as seguintes suavizam.
          final nextHeading = _compassPrimed
              ? _smoothHeadingToward(heading)
              : heading;
          _compassPrimed = true;
          setState(() {
            _currentCompassHeading = nextHeading;
            // O flutter_map gira o conteúdo no sentido horário; para manter
            // a direção do aparelho apontando para o topo a rotação é o
            // negativo do rumo (mesma convenção do -heading do motorista).
            _mapRotation = -nextHeading;
          });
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

  void _toggleMapInclination() {
    setState(() => _mapTilted = !_mapTilted);
    // Uma rotação leve acompanha o 3D (como no app do Uber); o pitch em si é
    // aplicado pelo OsmMap.
    _mapRotation = _mapTilted ? -18 : 0;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        final camera = _mapController.camera;
        _mapController.moveAndRotate(camera.center, camera.zoom, _mapRotation);
      } catch (_) {
        // O mapa ainda pode estar montando no primeiro frame.
      }
    });
  }

  Widget _mapHeaderButton({
    required IconData icon,
    required VoidCallback onPressed,
    String? tooltip,
  }) => Tooltip(
    message: tooltip ?? '',
    child: Material(
      color: Colors.white.withValues(alpha: .96),
      borderRadius: BorderRadius.circular(18),
      elevation: 1,
      child: InkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(18),
        child: SizedBox(
          width: 44,
          height: 44,
          child: Icon(icon, color: BrandColors.ink, size: 21),
        ),
      ),
    ),
  );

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
          fontSize: 20,
          fontWeight: FontWeight.w900,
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
    bool autofocus = false,
    String hint = ' Seviço Produto ou destino   rua, número ou local',
  }) => AddressAutocompleteField(
    label: '',
    hint: hint,
    controller: _destCtrl,
    autofocus: autofocus,
    tokenProvider: () => context.read<AuthProvider>().token,
    biasLat: _currentLatLng?.latitude,
    biasLng: _currentLatLng?.longitude,
    onTap: () => setState(() => _destinationSearchOpen = true),
    onChanged: (_) {
      if (mounted) setState(() {});
    },
    onLocateOnMap: _startMapDestinationPicker,
    onPlaceSelected: _onDestinationSelected,
  );

  Widget _buildDestinationSearch() => Container(
    color: BrandColors.surface,
    constraints: const BoxConstraints(minHeight: 620),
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
            const Expanded(
              child: Text(
                'Destino, serviço ou produto desejado',
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: BrandColors.ink,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _destinationField(autofocus: true),
        if (_destCtrl.text.trim().length < 3) ...[
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _placeShortcut(
                Icons.local_pharmacy_rounded,
                'Farmácias',
                'farmácia',
              ),
              _placeShortcut(
                Icons.local_hospital_rounded,
                'Hospitais',
                'hospital',
              ),
              _placeShortcut(
                Icons.local_grocery_store_rounded,
                'Mercados',
                'supermercado',
              ),
              _placeShortcut(
                Icons.restaurant_rounded,
                'Restaurantes',
                'restaurante',
              ),
              _placeShortcut(Icons.storefront_rounded, 'Comércios', 'comércio'),
              _placeShortcut(
                Icons.local_gas_station_rounded,
                'Postos',
                'posto',
              ),
            ],
          ),
        ],
      ],
    ),
  );

  // Cor da borda/sombra dos cards de atalho de destino (grid "Para onde vamos hoje ?").
  static const Color _shortcutBorder = Color(0xFFD1D5DB); // cinza claro

  Widget _placeShortcut(
    IconData icon,
    String label,
    String searchTerm, {
    double width = 104,
  }) => InkWell(
    borderRadius: BorderRadius.circular(16),
    onTap: () {
      _destCtrl.text = searchTerm;
      setState(() => _destinationSearchOpen = true);
    },
    child: Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _shortcutBorder),
        boxShadow: [
          BoxShadow(
            color: _shortcutBorder,
            blurRadius: 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        children: [
          Icon(icon, size: 23, color: Colors.black),
          const SizedBox(height: 6),
          Text(
            label,
            textAlign: TextAlign.center,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: Colors.black,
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
                fontSize: 16,
                fontWeight: FontWeight.w900,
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
                fontSize: 20,
                fontWeight: FontWeight.w900,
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
        onPlaceSelected: _onDestinationSelected,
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
    borderRadius: BorderRadius.circular(16),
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
                    fontSize: 11,
                    color: BrandColors.muted,
                  ),
                ),
                Text(
                  address,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13),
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
          fontSize: 17,
          fontWeight: FontWeight.w900,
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
    final options = optionsBlock == null
        ? const [
            RideOption(
              key: 'carro',
              label: 'Carro',
              icon: 'directions_car',
              color: Color(0xFF04458F),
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
          onTap: () => _chooseRide(category == 'moto' ? 1 : 0, category),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: selected ? color : const Color(0xFFD9DEE7),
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
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        _fareLabel(category),
                        style: TextStyle(
                          color: color,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      Text(
                        '${distance.toStringAsFixed(1)} km · $minutes min',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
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
          color: Colors.white,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color, width: 1.5),
        ),
        child: Row(
          children: [
            Icon(selected.iconData, color: color, size: 21),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '${selected.label} · ${_fareLabel(category)} · $minutes min',
                style: const TextStyle(fontWeight: FontWeight.w900),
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
    final estimate = _estimateFor(category);
    if (estimate == null) return 'Preço após rota';
    return 'R\$ ${estimate.price.toStringAsFixed(2).replaceAll('.', ',')}';
  }

  FareEstimate? _estimateFor(String category) {
    final origin = _origin;
    final destination = _destination;
    if (origin == null || destination == null) return null;
    return FareCalculator.calculate(
      origin: origin,
      destination: destination,
      category: category,
      route: _route,
    );
  }

  Widget _buildPaymentMethodSelector({String? title}) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0xFFB7DCCF)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title ?? 'Forma de pagamento',
          style: TextStyle(fontWeight: FontWeight.w800, color: BrandColors.ink),
        ),
        const SizedBox(height: 8),
        Builder(
          builder: (context) {
            final category = _categoryCtrl.text.isEmpty
                ? 'carro'
                : _categoryCtrl.text;
            final base = _estimateFor(category)?.price ?? 0.0;
            final direct = base * .975;
            // Multiplicadores por método; a lista e a ordem vêm do servidor.
            const factors = {
              'DIRECT': .975,
              'PIX': 1.025,
              'CARD': 1.05,
              'CASH': 1.0,
            };
            const labels = {
              'DIRECT': 'Direto',
              'PIX': 'Pix',
              'CARD': 'Cartão de crédito com motorista',
              'CASH': 'Dinheiro direto com motorista',
            };
            final methods = _paymentMethods();
            if (methods.isEmpty) {
              return const Text('Nenhuma forma de pagamento disponível.');
            }
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var index = 0; index < methods.length; index++) ...[
                    if (index > 0) const SizedBox(width: 8),
                    _paymentOptionCard(
                      value: methods[index].key,
                      label:
                          labels[methods[index].key] ??
                          (methods[index].label.isEmpty
                              ? methods[index].key
                              : methods[index].label),
                      icon: RideOption.paymentIcon(methods[index].icon),
                      amount: _rideFarePocCents > 0
                          ? _rideFarePocCents / 100
                          : base * (factors[methods[index].key] ?? 1.0),
                      directAmount: _rideFarePocCents > 0
                          ? _rideFarePocCents / 100
                          : direct,
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ],
    ),
  );

  Widget _paymentOptionCard({
    required String value,
    required String label,
    required IconData icon,
    required double amount,
    required double directAmount,
  }) {
    final selected = _paymentMethod == value;
    final difference = amount - directAmount;
    final differenceLabel = difference.abs() < .005
        ? 'Menor valor'
        : difference > 0
        ? '+ R\$ ${difference.toStringAsFixed(2).replaceAll('.', ',')}'
        : '- R\$ ${difference.abs().toStringAsFixed(2).replaceAll('.', ',')}';
    final cardColor = selected ? Colors.black : Colors.white;
    final foregroundColor = selected ? Colors.white : Colors.black;
    return InkWell(
      onTap: () => _changePaymentMethod(value),
      borderRadius: BorderRadius.circular(14),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        width: const {'CARD', 'CASH'}.contains(value) ? 148 : 108,
        height: 124,
        padding: const EdgeInsets.all(9),
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected ? Colors.black : Colors.black26,
            width: selected ? 2 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: foregroundColor),
            const SizedBox(height: 3),
            Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: foregroundColor,
                fontSize: 12,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              'R\$ ${amount.toStringAsFixed(2).replaceAll('.', ',')}',
              style: TextStyle(
                color: foregroundColor,
                fontSize: 14,
                fontWeight: FontWeight.w900,
              ),
            ),
            Text(
              differenceLabel,
              style: TextStyle(
                fontSize: 10,
                color: selected ? Colors.white70 : Colors.black54,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _changePaymentMethod(String method) async {
    setState(() => _paymentMethod = method);
  }

  ServiceRequest? _findRequest(List<ServiceRequest> requests, String id) {
    for (final request in requests) {
      if (request.id == id) return request;
    }
    return null;
  }

  void _startTracking(String requestId) {
    if (!mounted) return;
    _trackingTimer?.cancel();
    _requeuedRequestId = null;
    _trackingMapManuallyMoved = false;
    _closeDriverZoomRequestId = null;
    final service = context.read<ServiceProvider>();
    final request = service.currentRequest?.id == requestId
        ? service.currentRequest
        : _findRequest(service.requests, requestId);
    _trackingHadDriver = request?.assignedDriver != null;
    _trackingRequestId = requestId;
    _refreshTracking();
    final userId = context.read<AuthProvider>().user?.id;
    if (userId != null) {
      unawaited(
        _rideLocationSync.flush(
          serviceId: requestId,
          userId: userId,
          role: 'CLIENT',
        ),
      );
    }
    _passengerLocationTimer?.cancel();
    _capturePassengerLocation();
    _passengerLocationTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _capturePassengerLocation(),
    );
    _trackingTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _refreshTracking(),
    );
    if (mounted) setState(() {});
  }

  Future<void> _capturePassengerLocation() async {
    final id = _trackingRequestId;
    if (!mounted || id == null || _passengerLocationCapturing) return;
    final userId = context.read<AuthProvider>().user?.id;
    if (userId == null || userId.isEmpty) return;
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
      await _rideLocationSync.record(
        serviceId: id,
        userId: userId,
        role: 'CLIENT',
        lat: position.latitude,
        lng: position.longitude,
        capturedAt: capturedAt,
      );
    } catch (_) {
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
    final userId = context.read<AuthProvider>().user?.id;
    _trackingRefreshing = true;
    try {
      var request = await services.refreshService(id);
      if (!mounted ||
          (_trackingRequestId != id && _requeuedRequestId != id) ||
          request == null) {
        return;
      }
      if (request.status == 'COMPLETED' &&
          const {
            'CARD',
            'PIX',
            'MP_CHECKOUT',
          }.contains(request.paymentMethod) &&
          request.paymentStatus != 'PAID') {
        await services.refreshMercadoPagoPaymentStatus(id);
        if (!mounted) return;
        request = await services.refreshService(id) ?? request;
        if (!mounted) return;
      }
      if (request.status == 'COMPLETED' &&
          const {
            'PAGBANK_PIX',
            'PAGBANK_CARD',
          }.contains(request.paymentMethod) &&
          request.paymentStatus != 'PAID') {
        await services.getPagBankRidePaymentStatus(id);
        if (!mounted) return;
        request = await services.refreshService(id) ?? request;
        if (!mounted) return;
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
        if (['COMPLETED', 'CANCELLED', 'EXPIRED'].contains(request.status)) {
          _trackingTimer?.cancel();
          if (mounted) setState(() => _requeuedRequestId = null);
          return;
        }
      } else if (_trackingHadDriver &&
          request.assignedDriver == null &&
          ['PENDING', 'OFFERED'].contains(request.status)) {
        _passengerLocationTimer?.cancel();
        setState(() {
          _trackingRequestId = null;
          _requeuedRequestId = id;
          _trackingHadDriver = false;
          _pickupRoute = [];
          _pickupRouteKey = null;
        });
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Pedido mantido. Buscando outro motorista.'),
          ),
        );
        return;
      }
      if (request.assignedDriver != null) _trackingHadDriver = true;
      if (const [
        'COMPLETED',
        'CANCELLED',
        'EXPIRED',
      ].contains(request.status)) {
        _passengerLocationTimer?.cancel();
        _trackingTimer?.cancel();
        if (userId != null) {
          unawaited(
            _rideLocationSync.flush(
              serviceId: id,
              userId: userId,
              role: 'CLIENT',
            ),
          );
        }
      }
      final driver = request.assignedDriver;
      if (_trackingRequestId == id &&
          const [
            'ACCEPTED',
            'MISSED_PICKUP',
            'ARRIVED',
          ].contains(request.status) &&
          driver?.lat != null &&
          driver?.lng != null &&
          _currentLatLng != null &&
          distanceBetweenMeters(
                _currentLatLng!,
                LatLng(driver!.lat!, driver.lng!),
              ) <=
              200 &&
          _closeDriverZoomRequestId != id &&
          !_trackingMapManuallyMoved) {
        _closeDriverZoomRequestId = id;
        fitMapToPoints(
          _mapController,
          [_currentLatLng!, LatLng(driver.lat!, driver.lng!)],
          padding: const EdgeInsets.all(64),
          maxZoom: 19,
        );
      }
      if (![
            'ACCEPTED',
            'MISSED_PICKUP',
            'ARRIVED',
            'IN_PROGRESS',
          ].contains(request.status) ||
          driver?.lat == null ||
          driver?.lng == null) {
        setState(() {
          _pickupRoute = [];
          _pickupRouteKey = null;
        });
        return;
      }
      final lat = request.status == 'IN_PROGRESS'
          ? request.destLat
          : request.originLat;
      final lng = request.status == 'IN_PROGRESS'
          ? request.destLng
          : request.originLng;
      if (lat == null || lng == null) return;
      final key =
          '$id:${request.status}:${driver!.lat!.toStringAsFixed(4)}:${driver.lng!.toStringAsFixed(4)}:$lat:$lng';
      if (_pickupRouteKey == key) return;
      final route = await _maps.getRoute(
        originLat: driver.lat!,
        originLng: driver.lng!,
        destLat: lat,
        destLng: lng,
      );
      if (!mounted || _trackingRequestId != id) return;
      setState(() {
        _pickupRoute = route.map((p) => LatLng(p.lat, p.lng)).toList();
        _pickupRouteKey = route.length >= 2 ? key : null;
      });
      if (!_trackingMapManuallyMoved && _closeDriverZoomRequestId != id) {
        fitMapToPoints(_mapController, [
          LatLng(driver.lat!, driver.lng!),
          LatLng(lat, lng),
          ..._pickupRoute,
        ]);
      }
    } catch (_) {
      // A próxima atualização tenta novamente sem interromper o acompanhamento.
    } finally {
      _trackingRefreshing = false;
    }
  }

  Widget _buildTrackingPanel(ServiceRequest? request) {
    if (request == null) {
      return const Padding(
        padding: EdgeInsets.all(4),
        child: CircularProgressIndicator(),
      );
    }
    final driver = request.assignedDriver;
    final status = switch (request.status) {
      'PENDING' => 'Notificando motoristas',
      'OFFERED' => 'Aguardando resposta',
      'ACCEPTED' => 'Motorista a caminho',
      'MISSED_PICKUP' => 'Motorista passou do ponto — aguardando retorno',
      'ARRIVED' => 'Motorista chegou',
      'IN_PROGRESS' => 'Viagem em andamento',
      'COMPLETED' => 'Viagem concluída',
      _ => 'Acompanhando viagem',
    };
    return Transform.translate(
      offset: const Offset(0, -18),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(20, 22, 20, 30),
        decoration: const BoxDecoration(
          color: BrandColors.surface,
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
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
            const SizedBox(height: 10),
            PaymentMethodInfo(method: request.paymentMethod),
            if (request.paymentStatus != 'PAID' &&
                request.status != 'CANCELLED') ...[
              const SizedBox(height: 12),
              RidePaymentMethodSelector(
                selectedMethod: request.paymentMethod,
                busy: _changingActiveRidePaymentMethod != null,
                onChanged: (method) =>
                    _changeActiveRidePaymentMethod(request, method),
              ),
            ],
            if (request.canShowStartPin) ...[
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: Colors.black,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: Colors.black),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.lock_rounded, color: Colors.white),
                    const SizedBox(width: 8),
                    const Expanded(
                      child: Text(
                        'PIN do embarque',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    Text(
                      request.startPin!,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                        letterSpacing: 3,
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        driver == null
                            ? Icons.radar_rounded
                            : Icons.directions_car_filled_rounded,
                        color: driver == null
                            ? BrandColors.secondary
                            : BrandColors.primary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          status,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: BrandColors.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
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
                    Row(
                      children: [
                        CircleAvatar(
                          radius: 23,
                          backgroundColor: const Color(0xFFEAF0FF),
                          child: Icon(
                            driver.vehicleType == 'moto'
                                ? Icons.two_wheeler_rounded
                                : Icons.directions_car_filled_rounded,
                            color: BrandColors.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                driver.vehicleType == 'moto' ? 'Moto' : 'Carro',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  fontSize: 16,
                                ),
                              ),
                              Text(
                                '${driver.vehicleColor ?? 'Veículo'} ${driver.vehicleModel ?? ''}',
                                style: const TextStyle(
                                  color: BrandColors.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (driver.vehiclePlate != null)
                          Text(
                            driver.vehiclePlate!,
                            style: const TextStyle(fontWeight: FontWeight.w900),
                          ),
                      ],
                    ),
                  ],
                  if (request.suggestedPrice != null) ...[
                    const SizedBox(height: 18),
                    Text(
                      'Preço estimado  R\$ ${request.suggestedPrice!.toStringAsFixed(2).replaceAll('.', ',')}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w900,
                        color: BrandColors.primary,
                      ),
                    ),
                  ],
                  if (request.paymentStatus == 'PAID') ...[
                    const SizedBox(height: 10),
                    const Row(
                      children: [
                        Icon(
                          Icons.payments_rounded,
                          color: BrandColors.success,
                        ),
                        SizedBox(width: 8),
                        Text(
                          'Pagamento recebido e confirmado',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: BrandColors.success,
                          ),
                        ),
                      ],
                    ),
                  ],
                  if (request.status == 'COMPLETED' &&
                      request.paymentStatus != 'PAID' &&
                      request.paymentMethod == 'PIX') ...[
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: () => _payRideWithPix(request),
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
                    const SizedBox(height: 14),
                    FilledButton.icon(
                      onPressed: _mercadoPagoCardPaymentProcessing
                          ? null
                          : () => _payRideWithMercadoPagoCard(request),
                      icon: const Icon(Icons.credit_card_rounded),
                      label: Text(
                        _mercadoPagoCardPaymentProcessing
                            ? 'Processando pagamento...'
                            : request.paymentStatus == 'FAILED'
                            ? 'Tentar pagar com cartão novamente'
                            : 'Pagar R\$ ${request.finalAmount.toStringAsFixed(2).replaceAll('.', ',')} com cartão',
                      ),
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(52),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Pague o valor final no app, sem sair para o Mercado Pago.',
                      style: TextStyle(color: BrandColors.muted),
                    ),
                  ],
                  if (const {'ARRIVED', 'COMPLETED'}.contains(request.status) &&
                      request.paymentStatus != 'PAID' &&
                      request.paymentMethod == 'CARD') ...[
                    const SizedBox(height: 14),
                    Material(
                      color: Colors.transparent,
                      child: ListTile(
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
                    ),
                  ],
                  const SizedBox(height: 16),
                  _trackingProgressBar(request.status),
                ],
              ),
            ),
            if (canCancelService(request.status)) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () =>
                    _cancelTracking(request.id, status: request.status),
                icon: const Icon(Icons.close_rounded),
                label: const Text('Cancelar serviço'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(48),
                  foregroundColor: const Color(0xFFB42318),
                  side: const BorderSide(color: Color(0xFFF0B5B0)),
                ),
              ),
            ],
            if (request.status == 'COMPLETED') ...[
              const SizedBox(height: 18),
              ElevatedButton.icon(
                onPressed: () => context.push('/client/rating/${request.id}'),
                icon: const Icon(Icons.star_rounded),
                label: const Text('Avaliar viagem'),
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                  backgroundColor: BrandColors.primary,
                  foregroundColor: Colors.white,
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
      ),
    );
  }

  Widget _trackingLayout(ServiceRequest? request) => ScreenLayoutBody(
    screenKey: 'client_ride_status',
    tokenProvider: () => context.read<AuthProvider>().token,
    expandNativeContent: false,
    useChildWhenUnconfigured: true,
    actions: {
      'ride.cancel': (_) async {
        if (request != null) {
          await _cancelTracking(request.id, status: request.status);
        }
      },
      'ride.pay': (_) async {
        if (request != null && request.status == 'ARRIVED') {
          if (request.paymentMethod != 'MP_CHECKOUT') {
            await _payRideWithPix(request);
          }
        } else if (request != null &&
            request.status == 'COMPLETED' &&
            request.paymentMethod == 'MP_CHECKOUT') {
          await _payRideWithMercadoPagoCard(request);
        }
      },
      'ride.review': (_) async {
        if (request != null) await context.push('/client/rating/${request.id}');
      },
      'navigation.client.home': (_) async => context.go('/client/home'),
    },
    child: _buildTrackingPanel(request),
  );

  Widget _pickupStreetPhoto(double lat, double lng) {
    // Foto real do ponto de embarque (Google Street View via backend).
    final token = context.read<AuthProvider>().token;
    final uri =
        '${ApiConfig.baseUrl}/geo/streetview/photo?lat=$lat&lng=$lng&width=640&height=360';
    return Image.network(
      uri,
      fit: BoxFit.cover,
      headers: token == null ? null : {'Authorization': 'Bearer $token'},
      loadingBuilder: (context, child, progress) => progress == null
          ? child
          : const Center(child: CircularProgressIndicator()),
      errorBuilder: (_, _, _) => Container(
        color: const Color(0xFFE8EDF5),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(16),
        child: const Text(
          'Foto do local indisponível para este ponto.',
          textAlign: TextAlign.center,
        ),
      ),
    );
  }

  Widget _trackingProgressBar(String status) {
    final progress = switch (status) {
      'PAYMENT_AUTHORIZING' || 'PENDING' || 'OFFERED' => 0.25,
      'ACCEPTED' => 0.50,
      'ARRIVED' => 0.75,
      'IN_PROGRESS' => 0.90,
      'COMPLETED' => 1.0,
      _ => 0.1,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Etapa da corrida',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.bold,
                color: Colors.grey.shade700,
              ),
            ),
            Text(
              switch (status) {
                'PAYMENT_AUTHORIZING' => 'Aguardando pagamento',
                'PENDING' || 'OFFERED' => 'Buscando motorista',
                'ACCEPTED' => 'A caminho',
                'MISSED_PICKUP' => 'Aguardando retorno',
                'ARRIVED' => 'Aguardando embarque',
                'IN_PROGRESS' => 'Em viagem',
                'COMPLETED' => 'Concluída',
                _ => 'Encerrada',
              },
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w900,
                color: BrandColors.primary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: LinearProgressIndicator(
            value: progress,
            minHeight: 8,
            backgroundColor: Colors.grey.shade200,
            valueColor: const AlwaysStoppedAnimation<Color>(
              BrandColors.primary,
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _cancelTracking(String requestId, {String? status}) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: Colors.white,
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
      _trackingTimer?.cancel();
      _passengerLocationTimer?.cancel();
      if (mounted) {
        setState(() {
          _trackingRequestId = null;
          _requeuedRequestId = null;
          _trackingHadDriver = false;
        });
      }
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
    if (!mounted) return;
    setState(() => _trackingRequestId = null);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Avaliação ignorada.')));
  }

  Future<void> _payRideWithPix(ServiceRequest request) async {
    try {
      final services = context.read<ServiceProvider>();
      final checkout = await services.createMercadoPagoPix(request.id);
      if (!mounted) return;
      final code = checkout['qrCode'] as String?;
      if (code == null || code.isEmpty) {
        throw Exception('O Mercado Pago não retornou o código Pix');
      }
      await showDialog<void>(
        context: context,
        builder: (_) => PixPaymentDialog(
          qrCodeBase64: checkout['qrCodeBase64'] as String?,
          qrCodeText: code,
          amount:
              (checkout['amount'] as num?)?.toDouble() ?? request.finalAmount,
        ),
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

  Future<void> _changeActiveRidePaymentMethod(
    ServiceRequest request,
    String method,
  ) async {
    if (_changingActiveRidePaymentMethod != null) return;
    setState(() => _changingActiveRidePaymentMethod = method);
    _scrollTrackingPageToBottom();
    try {
      await context.read<ServiceProvider>().changeRidePaymentMethod(
        request.id,
        method,
      );
      if (!mounted) return;
      final label = switch (method) {
        'CARD' => 'cartão na maquininha',
        'PIX' => 'Pix',
        _ => 'dinheiro',
      };
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Pagamento alterado para $label. A corrida continua com o mesmo motorista.',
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
      if (mounted) setState(() => _changingActiveRidePaymentMethod = null);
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

  Future<void> _payRideWithMercadoPagoCard(ServiceRequest request) async {
    if (_mercadoPagoCardPaymentProcessing) return;
    setState(() => _mercadoPagoCardPaymentProcessing = true);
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
      if (mounted) setState(() => _mercadoPagoCardPaymentProcessing = false);
    }
  }

  Future<void> _submit(ServiceProvider service) async {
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

    try {
      _requestIdempotencyKey ??=
          'ride:${DateTime.now().microsecondsSinceEpoch}';
      final originAddress = _tripAddress(
        origin.formattedAddress ?? _originCtrl.text,
      );
      final destAddress = _tripAddress(
        destination.formattedAddress ?? _destCtrl.text,
      );
      final request = await service.createService(
        title: _titleCtrl.text.trim(),
        category: _categoryCtrl.text.trim(),
        originAddress: originAddress,
        originLat: origin.lat,
        originLng: origin.lng,
        destAddress: destAddress,
        destLat: destination.lat,
        destLng: destination.lng,
        paymentMethod: _paymentMethod,
        idempotencyKey: _requestIdempotencyKey,
      );
      _requestIdempotencyKey = null;
      if (mounted) _startTracking(request.id);
    } catch (error) {
      if (error is CardPreauthorizationFailure) {
        _requestIdempotencyKey = null;
        if (mounted) context.push('/client/ride/${error.serviceId}');
        return;
      }
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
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
