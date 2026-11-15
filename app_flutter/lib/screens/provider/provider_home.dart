import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:geolocator/geolocator.dart';

import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/provider_api.dart';
import '../../services/maps_service.dart';
import '../../services/ws_service.dart';
import '../../services/driver_interaction_guard.dart';
import '../../services/layout_service.dart';
import '../../services/ride_location_sync.dart';
import '../../models/home_layout.dart';
import '../../constants/api_config.dart';
import '../../widgets/block_renderer.dart';
import '../../widgets/screen_layout_body.dart';
import '../../widgets/osm_map.dart';
import '../../widgets/swipe_to_confirm_button.dart';
import '../../widgets/start_trip_pin_entry.dart';
import '../../widgets/payment_method_info.dart';
import '../../widgets/account_deletion_button.dart';
import '../../widgets/remote_asset_image.dart';
import '../../theme/brand_theme.dart';
import 'provider_home_bottom_nav.dart';
import '../client/ride_rating.dart';
import '../../utils/address_format.dart';
import '../../utils/avatar_image.dart';

/// Endereco no padrao do projeto. Registros gravados antes do padrao novo
/// (ou texto digitado a mao) continuam legiveis na tela.
String _tripAddress(dynamic value) {
  final raw = value?.toString().trim() ?? '';
  if (raw.isEmpty) return '';
  return normalizeAddressText(raw, includePlaceName: false);
}

class ProviderHomeScreen extends StatefulWidget {
  final int tab;
  final ProviderApi? api;
  final Map<String, dynamic>? initialFavoriteRideInfo;

  const ProviderHomeScreen({
    super.key,
    this.tab = 0,
    this.api,
    this.initialFavoriteRideInfo,
  });
  @override
  State<ProviderHomeScreen> createState() => _ProviderHomeScreenState();
}

class _ProviderHomeScreenState extends State<ProviderHomeScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final ProviderApi _api;
  late final LocationProvider _location;
  late final MapsService _maps;
  late final RideLocationSync _rideLocationSync;
  final DriverInteractionGuard _interactionGuard = DriverInteractionGuard();
  final _mapController = MapController();
  final _offerMapController = MapController();
  WsService? _ws;
  WsService? _rideWs;
  String? _rideWsServiceId;
  Timer? _timer;
  Timer? _offerSoundTimer;
  String? _offerSoundOfferId;
  bool _loading = true,
      _refreshing = false,
      _refreshQueued = false,
      _busy = false,
      _locating = false;
  String? _error, _locationError;
  String? _screenTitle;
  Map<String, dynamic>? _profile;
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
  Map<String, dynamic> _earnings = {};
  List<Map<String, dynamic>> _offers = [], _history = [];
  List<Map<String, dynamic>> _pointCharges = [];
  bool _pointChargesLoading = true;
  bool _pointChargesStatusSyncError = false;
  String? _pointChargesError;
  LatLng? _position;
  DateTime? _providerLastFixAt;
  LatLng? _passengerPosition;
  DateTime? _passengerLocationAt;
  String? _passengerLocationServiceId;
  bool _passengerLocationRefreshing = false;
  List<LatLng> _route = [];
  String? _routeKey;
  LatLng? _lastCameraCenter;
  static const double _cameraFollowDistanceThresholdM = 8.0;
  bool _simulatingGps = false;
  bool _externalNavigationPending = false;
  bool _showTripDetails = false;
  List<LatLng> _offerRouteToPassenger = [];
  List<LatLng> _offerRouteTrip = [];
  String? _offerRoutesLoaded;
  static const double _pickupArrivalRadiusKm = 0.08;
  String? _pickupProgressServiceId;
  double? _lastPickupDistanceKm;
  bool _enteredPickupRadius = false;
  bool _passedPickupOrigin = false;
  String? _simulatedGpsHoldServiceId;
  Timer? _simTimer;
  StreamSubscription<Position>? _providerLocationSubscription;
  String? _providerLocationStreamServiceId;
  late final AnimationController _gpsPositionAnimation;
  LatLng? _gpsAnimationFrom;
  LatLng? _gpsAnimationTo;
  double? _gpsAnimationHeading;
  DateTime? _lastStreamLocationSyncAt;
  double _simBearing = 0.0; // direção atual do veículo (graus)
  /// Radar inclinado em 3D (pitch) — alternado pelo botão da barra superior.
  final bool _mapTilted = true;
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

  /// O modal de oferta cobre a tela inteira. Desligado no painel, a oferta
  /// volta a aparecer no radar em vez de abrir sobre o mapa.
  bool get _showOfferModal => _blockVisible('offer_modal');

  /// Carrega o layout da Home do motorista; falha não quebra a tela.
  Future<void> _loadLayout() async {
    if (mounted) setState(() => _layoutLoading = true);
    final layout = await _layoutService.loadHome('PROVIDER');
    if (!mounted) return;
    setState(() {
      _layout = layout;
      _layoutLoading = false;
    });
  }

  /// Inicia o simulador GPS seguindo a rota OSRM real a ~35 km/h.
  /// Calcula o bearing entre pontos para rotacionar o mapa como um GPS real.
  Future<void> _startGpsSimulation(
    double targetLat,
    double targetLng,
    String tripId,
    String? nextStatus,
  ) async {
    if (_position == null) return;
    _simTimer?.cancel();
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

    // 2. Percorre a rota ponto a ponto.
    // Em debug aceleramos a simulação para validar o fluxo completo em
    // segundos, sem alterar a velocidade do GPS real em produção.
    final speedKmH = kDebugMode ? 240.0 : 35.0;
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
        _simBearing = bearing;
        _trackPickupProgress(_position);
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
        _simulatedGpsHoldServiceId = tripId;
      }
      syncing = true;
      lastSyncAt = now;
      try {
        final userId = context.read<AuthProvider>().user?.id;
        if (userId != null && userId.isNotEmpty) {
          await _rideLocationSync.record(
            serviceId: tripId,
            userId: userId,
            role: 'PROVIDER',
            lat: lat,
            lng: lng,
            capturedAt: DateTime.now().toUtc(),
          );
        }
        await _api.request('POST', '/providers/location', {
          'lat': lat,
          'lng': lng,
          'heading': bearing,
          'speedKmh': reached ? 0 : speedKmH,
        });
        if (reached && mounted && nextStatus == 'ARRIVED') {
          await _action(() async {
            await _api.request('POST', '/services/$tripId/status', {
              'status': 'ARRIVED',
            });
          });
        }
      } catch (error) {
        timer.cancel();
        if (mounted) setState(() => _error = _message(error));
      } finally {
        syncing = false;
        if (mounted && !timer.isActive) {
          setState(() => _simulatingGps = false);
        }
      }
    });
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
            _mapController.moveAndRotate(center, zoom, rotation);
          }
        } catch (_) {
          // O mapa pode ainda estar montando ou sendo desmontado.
        }
      });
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
    return list.isNotEmpty ? list.first : null;
  }

  List<Map<String, dynamic>> get _acceptedOffers => _offers
      .where((o) => o['status'] != 'PENDING' && o['service'] is Map)
      .toList();

  static const _paths = [
    '/provider/home',
    '/provider/wallet',
    '/provider/activity',
    '/provider/settings',
  ];
  static const _titles = [
    'Radar do motorista',
    'Carteira',
    'Atividade',
    'Ajustes',
  ];

  @override
  void initState() {
    super.initState();
    _interactionGuard.addListener(_onInteractionGuardChanged);
    unawaited(_interactionGuard.start());
    _gpsPositionAnimation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
    )..addListener(_updateAnimatedGpsPosition);
    WidgetsBinding.instance.addObserver(this);
    final auth = context.read<AuthProvider>();
    _layoutService = LayoutService(
      http.Client(),
      tokenProvider: () => auth.token,
    );
    _api = widget.api ?? ProviderApi(token: () => auth.token);
    _location = LocationProvider(tokenProvider: () => auth.token);
    _maps = MapsService(tokenProvider: () => auth.token);
    _rideLocationSync = RideLocationSync(tokenProvider: () => auth.token);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _refresh();
      unawaited(_loadPointMenuStatus());
      if (widget.tab == 2) unawaited(_loadPointCharges());
      if (widget.tab == 3) {
        unawaited(_loadSettingsReadiness());
      }
      _loadLayout();
      if (widget.api == null) {
        _ws = WsService(tokenProvider: () => auth.token, dispatchChannel: true)
          ..connect();
        _ws!.listen('service:dispatch', (_) => _refresh());
        _ws!.listen('service:status', (_) => _refresh());
        _ws!.listen('session:invalid', (_) => _forceLogout());
        for (final event in [
          'service:dispatch',
          'service:accepted',
          'service:status',
          'service:payment',
          'service:payment-method',
        ]) {
          _ws!.listen(event, (_) => _refresh());
        }
        _ws!.listen('session:invalid', (_) => _forceLogout());
      }
    });
    _timer = Timer.periodic(const Duration(seconds: 15), (_) {
      _refresh();
      if (_available || _activeTrip != null) _updateLocation();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _interactionGuard.removeListener(_onInteractionGuardChanged);
    _interactionGuard.dispose();
    _layoutService.dispose();
    _timer?.cancel();
    _offerSoundTimer?.cancel();
    _providerLocationSubscription?.cancel();
    _gpsPositionAnimation.dispose();
    _ws?.dispose();
    _rideWs?.dispose();
    _api.dispose();
    _location.dispose();
    _maps.dispose();
    _rideLocationSync.dispose();
    _mapController.dispose();
    _offerMapController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      unawaited(_interactionGuard.stop());
      return;
    }
    unawaited(_interactionGuard.start());
    unawaited(_loadPointMenuStatus());
    if (!_externalNavigationPending) return;
    _externalNavigationPending = false;
    unawaited(_resumeAfterExternalNavigation());
  }

  void _onInteractionGuardChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _resumeAfterExternalNavigation() async {
    final locationUpdated = await _updateLocation();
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
                '/payments/mercadopago-point/provider/devices',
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
    if (widget.tab == 2) await _loadPointCharges();
  }

  Future<void> _openProviderProfile() async {
    await context.push('/provider/profile');
    await _refresh();
    await _loadSettingsReadiness();
  }

  Future<void> _openProviderVerification() async {
    await context.push('/provider/verification');
    await _loadSettingsReadiness();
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

  Widget _settingsCheck(String key, String label) {
    final bool? ready = _settingsReadinessChecks[key];
    final IconData icon;
    final Color color;
    final String semanticsLabel;
    if (_settingsReadinessLoading) {
      return const SizedBox(
        width: 20,
        height: 20,
        child: CircularProgressIndicator(strokeWidth: 2),
      );
    }
    if (_settingsReadinessError != null || ready == null) {
      icon = Icons.error;
      color = BrandColors.error;
      semanticsLabel = 'Não foi possível verificar $label';
    } else if (ready) {
      icon = Icons.check_circle;
      color = BrandColors.positive;
      semanticsLabel = '$label concluído';
    } else {
      icon = Icons.warning_rounded;
      color = BrandColors.warning;
      semanticsLabel = 'Pendência em $label';
    }
    return Semantics(
      label: semanticsLabel,
      child: Icon(icon, color: color),
    );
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
      setState(() {
        final serverProfile = _normalizeProviderProfile(values[0]);
        // Um refresh iniciado antes do toggle pode terminar depois dele e
        // devolver o valor antigo de `available`. Preserve a confirmação
        // local enquanto a alteração ainda está em andamento.
        if (_busy && _profile != null && _profile!.containsKey('available')) {
          serverProfile['available'] = _profile!['available'];
        }
        _profile = serverProfile;
        _offers = _list(values[1]);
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
      unawaited(_refreshPassengerLocation());
      _trackPickupProgress(_position);
      _syncRideSocket();
      _syncProviderLocationStream();
      _syncOfferSound();
      await _updateRoute();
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
    if (serviceId == _rideWsServiceId) return;

    _rideWs?.dispose();
    _rideWs = null;
    _rideWsServiceId = serviceId;
    if (serviceId == null) return;

    final auth = context.read<AuthProvider>();
    final socket = WsService(
      tokenProvider: () => auth.token,
      serviceId: serviceId,
    );
    _rideWs = socket;
    for (final event in [
      'service:status',
      'service:payment',
      'service:waiting',
    ]) {
      socket.listen(event, (data) {
        if (data['serviceId'] == serviceId) unawaited(_refresh());
      });
    }
    socket.listen('session:invalid', (_) => _forceLogout());
    socket.connect();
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
      await showDialog<void>(
        context: context,
        barrierDismissible: true,
        builder: (dialogContext) => AlertDialog(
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

  Marker _ownVehicleMarker(LatLng point) {
    final vehicleType =
        (_profile?['vehicleType'] as String?)?.toLowerCase() ?? '';
    final assetPath = vehicleType.contains('moto')
        ? 'assets/map_markers/motorcycle.png'
        : 'assets/map_markers/car.png';
    return Marker(
      point: point,
      width: 52,
      height: 52,
      child: Transform.rotate(
        angle: _simulatingGps ? _simBearing * math.pi / 180.0 : 0,
        child: RemoteAssetImage(assetPath: assetPath, fit: BoxFit.contain),
      ),
    );
  }

  Future<void> _action(Future<void> Function() run) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await run();
      await _refresh();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(_message(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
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
      disabledHint: locked
          ? _interactionGuard.lockHint
          : 'Aguarde a operação atual concluir',
      onConfirmed: onConfirmed,
    );
  }

  Future<void> _advanceActiveTrip(
    Map<String, dynamic> trip, {
    String? pin,
  }) async {
    final status = trip['status'] as String? ?? '';
    final nextStatus = switch (status) {
      'ACCEPTED' || 'MISSED_PICKUP' => 'ARRIVED',
      'ARRIVED' => 'IN_PROGRESS',
      'IN_PROGRESS' => 'COMPLETED',
      _ => null,
    };
    if (nextStatus == null) return;

    if (!mounted || (status == 'ARRIVED' && pin == null)) return;
    await _action(() async {
      final payload = <String, dynamic>{'status': nextStatus};
      if (pin != null) {
        payload['pin'] = pin;
      }
      await _api.request('POST', '/services/${trip['id']}/status', payload);
      if (nextStatus == 'IN_PROGRESS' &&
          trip['paymentMethod'] == 'MERCADOPAGO_POINT') {
        await _startPointOrder(trip);
      }
    });
  }

  Future<void> _startPointOrder(Map<String, dynamic> trip) async {
    final result = await _api.request(
      'POST',
      '/payments/mercadopago-point/rides/${trip['id']}/point-order',
    );
    final paymentStatus = result is Map
        ? result['paymentStatus'] as String?
        : null;
    if (mounted) {
      final message = paymentStatus == 'PAID'
          ? 'Pagamento Point confirmado.'
          : 'Cobrança enviada para a maquininha.';
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  Future<void> _fallbackPointToCash(Map<String, dynamic> trip) async {
    final cashTendered = await _requestCashTendered(trip);
    if (cashTendered == null || !mounted) return;
    await _action(() async {
      await _api.request(
        'POST',
        '/payments/mercadopago-point/rides/${trip['id']}/cash-fallback',
        {'cashTendered': cashTendered},
      );
    });
  }

  Future<double?> _requestCashTendered(Map<String, dynamic> trip) async {
    final controller = TextEditingController();
    try {
      return await showDialog<double>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Receber pagamento em dinheiro'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Valor da corrida: ${_money(_tripFare(trip))}'),
              const SizedBox(height: 12),
              TextField(
                controller: controller,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Valor da nota recebida',
                  prefixText: 'R\$ ',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Se houver troco, o app calcula o valor. Devolva o troco ao passageiro por Pix.',
                style: TextStyle(fontSize: 12),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Voltar'),
            ),
            FilledButton(
              onPressed: () {
                final amount = double.tryParse(
                  controller.text.trim().replaceAll(',', '.'),
                );
                if (amount == null || !amount.isFinite || amount <= 0) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Informe um valor de nota válido.'),
                    ),
                  );
                  return;
                }
                Navigator.pop(dialogContext, amount);
              },
              child: const Text('Confirmar recebimento'),
            ),
          ],
        ),
      );
    } finally {
      controller.dispose();
    }
  }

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

  Future<void> _collectRidePayment(
    Map<String, dynamic> trip,
    String method,
  ) async {
    final cashTendered = method == 'CASH'
        ? await _requestCashTendered(trip)
        : null;
    if (method == 'CASH' && (cashTendered == null || !mounted)) return;
    final payment = <String, dynamic>{'method': method};
    if (cashTendered != null) payment['cashTendered'] = cashTendered;
    await _action(() async {
      await _api.request('POST', '/services/${trip['id']}/payment', payment);
    });
  }

  Future<void> _markMissedPickup(Map<String, dynamic> trip) async {
    await _action(() async {
      await _api.request('POST', '/services/${trip['id']}/status', {
        'status': 'MISSED_PICKUP',
      });
    });
  }

  Widget _activeTripTopPanel(Map<String, dynamic> trip) {
    final status = trip['status'] as String? ?? '';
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
    final tripDistanceKm = trip['destLat'] is num && trip['destLng'] is num
        ? _haversineDistance(
            (trip['originLat'] as num).toDouble(),
            (trip['originLng'] as num).toDouble(),
            (trip['destLat'] as num).toDouble(),
            (trip['destLng'] as num).toDouble(),
          )
        : 0.0;
    final acceptedAt = DateTime.tryParse(
      '${trip['driverAcceptedAt'] ?? trip['createdAt'] ?? ''}',
    );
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
    final commission = passengerFare * 0.025;
    final driverNet = passengerFare - commission;
    final suggestedFare = trip['suggestedPrice'] is num
        ? (trip['suggestedPrice'] as num).toDouble()
        : double.tryParse('${trip['suggestedPrice']}') ?? 0;
    final cancellationBase = trip['finalAmount'] is num
        ? (trip['finalAmount'] as num).toDouble()
        : double.tryParse('${trip['finalAmount']}') ?? 0;
    final cancellationEstimate = math.max(suggestedFare, cancellationBase);
    final vehicleType =
        (_profile?['vehicleType'] as String?)?.toLowerCase() ?? '';
    final kmPerLiter = vehicleType.contains('moto') ? 35.0 : 12.0;
    final fuelEstimate =
        ((remainingKm ?? 0) + tripDistanceKm) / kmPerLiter * 5.8;
    final pricePerKm = tripDistanceKm > 0
        ? passengerFare / tripDistanceKm
        : 0.0;
    final pickupReady =
        toPickup &&
        remainingKm != null &&
        remainingKm <= _pickupArrivalRadiusKm;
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

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.97),
        borderRadius: BorderRadius.circular(12),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.15),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: _topRideMetric(
                  icon: Icons.receipt_long_outlined,
                  label: 'PAGAMENTO',
                  value: _money(passengerFare),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _topRideMetric(
                  icon: Icons.percent,
                  label: 'COMISSÃO 2,5%',
                  value: '- ${_money(commission)}',
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _topRideMetric(
                  icon: Icons.account_balance_wallet_outlined,
                  label: 'VOCÊ RECEBE',
                  value: _money(driverNet),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: BrandColors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(Icons.info_outline, size: 17, color: BrandColors.primary),
                const SizedBox(width: 7),
                Expanded(
                  child: Text(
                    _status(status),
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (status == 'ARRIVED') ...[
            const SizedBox(height: 6),
            StreamBuilder<DateTime>(
              stream: Stream<DateTime>.periodic(
                const Duration(seconds: 1),
                (_) => DateTime.now(),
              ),
              initialData: DateTime.now(),
              builder: (context, snapshot) {
                final started = DateTime.tryParse(
                  '${trip['waitingStartedAt'] ?? ''}',
                );
                final elapsed = started == null
                    ? Duration.zero
                    : snapshot.data!.difference(started);
                final seconds = math.max(0, elapsed.inSeconds);
                final color = seconds < 120
                    ? BrandColors.primary
                    : seconds < 300
                    ? Colors.amber.shade800
                    : Colors.red;
                final minutes = (seconds ~/ 60).toString().padLeft(2, '0');
                final rest = (seconds % 60).toString().padLeft(2, '0');
                return Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(6),
                            child: LinearProgressIndicator(
                              minHeight: 8,
                              value: (seconds / 300).clamp(0.0, 1.0),
                              backgroundColor: Colors.grey.shade200,
                              valueColor: AlwaysStoppedAnimation<Color>(color),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          '$minutes:$rest',
                          style: TextStyle(
                            color: color,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        seconds < 120
                            ? 'Tempo gratuito de espera'
                            : 'Taxa de espera sendo adicionada',
                        style: TextStyle(fontSize: 10, color: color),
                      ),
                    ),
                  ],
                );
              },
            ),
          ],
          const SizedBox(height: 4),
          InkWell(
            onTap: () => setState(() => _showTripDetails = !_showTripDetails),
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  Icon(
                    _showTripDetails ? Icons.menu_open : Icons.menu,
                    size: 18,
                    color: BrandColors.primary,
                  ),
                  const SizedBox(width: 6),
                  const Expanded(
                    child: Text(
                      'Mais dados da corrida',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Icon(
                    _showTripDetails ? Icons.expand_less : Icons.expand_more,
                    color: BrandColors.primary,
                  ),
                ],
              ),
            ),
          ),
          if (_showTripDetails) ...[
            Row(
              children: [
                Expanded(
                  child: StreamBuilder<DateTime>(
                    stream: Stream<DateTime>.periodic(
                      const Duration(seconds: 1),
                      (_) => DateTime.now(),
                    ),
                    initialData: DateTime.now(),
                    builder: (context, snapshot) => _topRideMetric(
                      icon: Icons.schedule,
                      label: 'DESDE O ACEITE',
                      value: acceptedAt == null
                          ? '--:--'
                          : _elapsedLabel(
                              snapshot.data!.difference(acceptedAt),
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _topRideMetric(
                    icon: Icons.near_me_outlined,
                    label: isInTrip ? 'ATÉ O DESTINO' : 'ATÉ O PASSAGEIRO',
                    value: remainingKm == null
                        ? '-- km'
                        : '${remainingKm.toStringAsFixed(1)} km',
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _topRideMetric(
                    icon: Icons.payments_outlined,
                    label: 'CANCEL. PREVISTO',
                    value: cancellationEstimate > 0
                        ? _money(cancellationEstimate)
                        : '--',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _topRideMetric(
                    icon: Icons.local_gas_station_outlined,
                    label: 'COMBUSTÍVEL EST.',
                    value: _money(fuelEstimate),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _topRideMetric(
                    icon: Icons.route_outlined,
                    label: 'CUSTO POR KM',
                    value: pricePerKm > 0 ? '${_money(pricePerKm)}/km' : '--',
                  ),
                ),
              ],
            ),
          ],
          if (_externalNavigationPending)
            const Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: EdgeInsets.only(top: 4, left: 4),
                child: Text(
                  'Volte ao VeloDireto para atualizar a viagem.',
                  style: TextStyle(fontSize: 11, color: BrandColors.muted),
                ),
              ),
            ),
          if (status == 'ACCEPTED' && _passedPickupOrigin) ...[
            const SizedBox(height: 6),
            OutlinedButton.icon(
              onPressed: _busy ? null : () => _markMissedPickup(trip),
              icon: const Icon(Icons.wrong_location_outlined),
              label: const Text('Passei do ponto'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(42),
                foregroundColor: Colors.red,
              ),
            ),
          ],
          if (toPickup && !pickupReady)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                remainingKm == null
                    ? 'Aguardando localização GPS para confirmar a chegada.'
                    : 'Chegada disponível a até 80 m da origem.',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11, color: Colors.black54),
              ),
            ),
          if (nextStatus != null && (!toPickup || pickupReady)) ...[
            const SizedBox(height: 6),
            if (status == 'ARRIVED')
              _startTripPinEntry(trip)
            else
              _criticalSwipe(
                key: ValueKey('active-step-${trip['id']}-$nextStatus'),
                label: 'Deslize para ${stageLabel.toLowerCase()}',
                onConfirmed: () => _advanceActiveTrip(trip),
              ),
          ],
        ],
      ),
    );
  }

  Widget _topRideMetric({
    required IconData icon,
    required String label,
    required String value,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 14, color: BrandColors.primary),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  color: BrandColors.muted,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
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

  String _elapsedLabel(Duration elapsed) {
    if (elapsed.isNegative) elapsed = Duration.zero;
    final hours = elapsed.inHours;
    final minutes = elapsed.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = elapsed.inSeconds.remainder(60).toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$minutes:$seconds' : '$minutes:$seconds';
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
      if (value) {
        if (_profile?['vehicleType'] == null) {
          throw Exception(
            'Cadastre seu veículo em Ajustes antes de ficar online.',
          );
        }
        if (!await _updateLocation()) {
          throw Exception(
            _locationError ?? 'Atualize sua localização para ficar online.',
          );
        }
      }
      final response = await _api.request('PATCH', '/providers/availability', {
        'available': value,
      });
      if (!mounted) return;
      final confirmed = response is Map && response['available'] is bool
          ? response['available'] as bool
          : value;
      setState(() {
        _profile = {...?_profile, 'available': confirmed};
      });
    });
  }

  Future<bool> _updateLocation() async {
    if (_locating || _simulatingGps || !mounted) return false;
    final activeTrip = _activeTrip;
    final serviceId = activeTrip?['id'] as String?;
    if (serviceId != null && serviceId == _simulatedGpsHoldServiceId) {
      return true;
    }
    final userId = context.read<AuthProvider>().user?.id;
    if (serviceId != null && userId != null) {
      unawaited(
        _rideLocationSync.flush(
          serviceId: serviceId,
          userId: userId,
          role: 'PROVIDER',
        ),
      );
    }
    setState(() => _locating = true);
    try {
      final position = await _location.getCurrentPosition();
      if (!mounted) return false;
      if (_simulatingGps ||
          (serviceId != null && serviceId == _simulatedGpsHoldServiceId)) {
        return true;
      }
      final capturedAt = position.timestamp.toUtc();
      if (serviceId != null && !_simulatingGps) {
        _animateProviderGpsPosition(position);
      } else {
        setState(() {
          _position = LatLng(position.latitude, position.longitude);
          _providerLastFixAt = capturedAt;
          _locationError = null;
          _trackPickupProgress(_position);
        });
      }
      if (serviceId != null &&
          userId != null &&
          const [
            'ACCEPTED',
            'MISSED_PICKUP',
            'ARRIVED',
            'IN_PROGRESS',
          ].contains(activeTrip?['status'])) {
        await _rideLocationSync.enqueue(
          serviceId: serviceId,
          userId: userId,
          role: 'PROVIDER',
          lat: position.latitude,
          lng: position.longitude,
          capturedAt: capturedAt,
        );
        unawaited(
          _rideLocationSync.flush(
            serviceId: serviceId,
            userId: userId,
            role: 'PROVIDER',
          ),
        );
      }
      await _api.request('POST', '/providers/location', {
        'lat': position.latitude,
        'lng': position.longitude,
        if (position.heading.isFinite) 'heading': position.heading,
        if (position.speed.isFinite)
          'speedKmh': position.speed < 0 ? 0 : position.speed * 3.6,
      });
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
      return true;
    } catch (e) {
      if (mounted) setState(() => _locationError = _message(e));
      return false;
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _syncProviderLocationStream() {
    final activeTripId = _activeTrip?['id'] as String?;
    if (_simulatedGpsHoldServiceId != null &&
        _simulatedGpsHoldServiceId != activeTripId) {
      _simulatedGpsHoldServiceId = null;
    }
    final serviceId = widget.tab == 0 ? (_activeTrip?['id'] as String?) : null;
    if (_providerLocationStreamServiceId == serviceId) return;

    unawaited(_providerLocationSubscription?.cancel() ?? Future<void>.value());
    _providerLocationSubscription = null;
    _providerLocationStreamServiceId = serviceId;
    _lastStreamLocationSyncAt = null;
    if (serviceId == null) return;

    try {
      _providerLocationSubscription =
          Geolocator.getPositionStream(
            locationSettings: const LocationSettings(
              accuracy: LocationAccuracy.high,
              distanceFilter: 3,
            ),
          ).listen(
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

  void _handleProviderGpsPosition(Position position, String serviceId) {
    if (!mounted ||
        _activeTrip?['id'] != serviceId ||
        _simulatingGps ||
        _simulatedGpsHoldServiceId == serviceId) {
      return;
    }

    _animateProviderGpsPosition(position);

    final now = DateTime.now();
    if (_lastStreamLocationSyncAt != null &&
        now.difference(_lastStreamLocationSyncAt!) <
            const Duration(seconds: 1)) {
      return;
    }
    _lastStreamLocationSyncAt = now;
    unawaited(_publishStreamLocation(position, serviceId));
  }

  void _animateProviderGpsPosition(Position position) {
    final target = LatLng(position.latitude, position.longitude);
    _gpsAnimationFrom = _position ?? target;
    _gpsAnimationTo = target;
    _gpsAnimationHeading =
        position.speed > 1 && position.heading.isFinite && position.heading >= 0
        ? position.heading
        : null;
    _providerLastFixAt = position.timestamp.toUtc();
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
      _trackPickupProgress(point);
    });
    _scheduleMapMove(point, 16.5, heading == null ? null : -heading);
  }

  Future<void> _publishStreamLocation(
    Position position,
    String serviceId,
  ) async {
    if (_simulatingGps || _simulatedGpsHoldServiceId == serviceId) return;
    try {
      final userId = context.read<AuthProvider>().user?.id;
      if (userId != null && userId.isNotEmpty) {
        await _rideLocationSync.enqueue(
          serviceId: serviceId,
          userId: userId,
          role: 'PROVIDER',
          lat: position.latitude,
          lng: position.longitude,
          capturedAt: position.timestamp.toUtc(),
        );
        if (_simulatingGps || _simulatedGpsHoldServiceId == serviceId) return;
        unawaited(
          _rideLocationSync.flush(
            serviceId: serviceId,
            userId: userId,
            role: 'PROVIDER',
          ),
        );
      }
      await _api.request('POST', '/providers/location', {
        'lat': position.latitude,
        'lng': position.longitude,
        if (position.heading.isFinite && position.heading >= 0)
          'heading': position.heading,
        if (position.speed.isFinite)
          'speedKmh': position.speed < 0 ? 0 : position.speed * 3.6,
      });
    } catch (error) {
      if (mounted) setState(() => _locationError = _message(error));
    }
  }

  Future<void> _refreshPassengerLocation() async {
    if (!mounted || _passengerLocationRefreshing) return;
    final serviceId = _activeTrip?['id'] as String?;
    if (_passengerLocationServiceId != serviceId) {
      setState(() {
        _passengerLocationServiceId = serviceId;
        _passengerPosition = null;
        _passengerLocationAt = null;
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
          _passengerLocationAt = DateTime.tryParse(
            location?['updatedAt'] as String? ?? '',
          );
        } else {
          _passengerPosition = null;
          _passengerLocationAt = null;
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
      if ([
        'ACCEPTED',
        'MISSED_PICKUP',
        'ARRIVED',
        'IN_PROGRESS',
      ].contains(service['status'])) {
        return service;
      }
    }
    return null;
  }

  void _trackPickupProgress(LatLng? position) {
    final trip = _activeTrip;
    if (trip == null || trip['status'] != 'ACCEPTED') {
      _pickupProgressServiceId = null;
      _lastPickupDistanceKm = null;
      _enteredPickupRadius = false;
      _passedPickupOrigin = false;
      return;
    }

    final serviceId = trip['id'] as String?;
    if (serviceId != _pickupProgressServiceId) {
      _pickupProgressServiceId = serviceId;
      _lastPickupDistanceKm = null;
      _enteredPickupRadius = false;
      _passedPickupOrigin = false;
    }
    if (position == null) return;

    final distanceKm = _haversineDistance(
      position.latitude,
      position.longitude,
      (trip['originLat'] as num).toDouble(),
      (trip['originLng'] as num).toDouble(),
    );
    if (distanceKm <= _pickupArrivalRadiusKm) _enteredPickupRadius = true;
    final previousDistanceKm = _lastPickupDistanceKm;
    if (_enteredPickupRadius &&
        previousDistanceKm != null &&
        distanceKm > _pickupArrivalRadiusKm &&
        distanceKm > previousDistanceKm + 0.01) {
      _passedPickupOrigin = true;
    }
    _lastPickupDistanceKm = distanceKm;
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
      return _available ? BrandColors.primary : Colors.white;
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
        ? Colors.white
        : BrandColors.ink;
  }

  Future<void> _updateRoute() async {
    final trip = _activeTrip;
    final position = _position;
    if (trip == null || position == null || widget.tab != 0) {
      if (mounted && _route.isNotEmpty) {
        setState(() {
          _route = [];
          _routeKey = null;
        });
      }
      return;
    }
    final inTrip = trip['status'] == 'IN_PROGRESS';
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
    setState(() => _route = route.map((p) => LatLng(p.lat, p.lng)).toList());
    fitMapToPoints(_mapController, [
      position,
      LatLng(lat.toDouble(), lng.toDouble()),
      ..._route,
    ]);
    if (route.isEmpty) _routeKey = null;
  }

  void _syncOfferSound() {
    final offerId = _pendingOffer?['offerId'] as String?;
    if (offerId == null) {
      _offerSoundTimer?.cancel();
      _offerSoundTimer = null;
      _offerSoundOfferId = null;
      return;
    }
    if (_offerSoundTimer?.isActive == true && _offerSoundOfferId == offerId) {
      return;
    }
    _offerSoundTimer?.cancel();
    _offerSoundOfferId = offerId;

    SystemSound.play(SystemSoundType.alert);
    _offerSoundTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      final stillPending = mounted && _pendingOffer?['offerId'] == offerId;
      if (!stillPending) {
        _offerSoundTimer?.cancel();
        _offerSoundTimer = null;
        if (_offerSoundOfferId == offerId) _offerSoundOfferId = null;
        return;
      }
      SystemSound.play(SystemSoundType.alert);
    });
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
    // Para as abas 1, 2, 3 usamos o AppBar padrão. Para a Home (Radar - tab 0), tudo é flutuante sobre o Mapa!
    final showAppBar = widget.tab != 0 && _pendingOffer == null;

    return Scaffold(
      resizeToAvoidBottomInset: widget.tab == 0 ? false : null,
      appBar: showAppBar
          ? AppBar(
              title: Text(_screenTitle ?? _titles[widget.tab]),
              actions: [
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
              ? const Center(child: CircularProgressIndicator())
              : (widget.tab == 0
                    ? _buildRadarMapView()
                    : RefreshIndicator(
                        onRefresh: widget.tab == 3
                            ? _refreshSettings
                            : widget.tab == 2
                            ? _refreshActivity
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
                              await context.read<AuthProvider>().logout();
                              if (context.mounted) context.go('/login');
                            },
                          },
                          child: ListView(
                            padding: const EdgeInsets.all(20),
                            physics: const AlwaysScrollableScrollPhysics(),
                            children: [
                              if (_error != null) _errorCard(_error!, _refresh),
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
      bottomNavigationBar: _pendingOffer != null || _acceptedOffers.isNotEmpty
          ? null
          : SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 6),
                child: _floatingNavBar(),
              ),
            ),
    );
  }

  Widget _floatingNavBar() {
    return ProviderHomeBottomNav(
      selectedTab: widget.tab,
      pointSelected:
          GoRouterState.of(context).uri.path == '/provider/point-charge',
      pointLoading: _pointMenuLoading,
      pointReady: _pointMenuReady,
      pointConnected: _pointMenuConnected,
      pointError: _pointMenuError,
      pointMessage: _pointMenuMessage,
      onRadarTap: () {
        if (widget.tab != 0) context.go(_paths[0]);
      },
      onPointChargeTap: _openPointCharge,
      onNetworkTap: () => context.go('/provider/network'),
      onSettingsTap: () {
        if (widget.tab != 3) context.go(_paths[3]);
      },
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

  // Home (Radar) - Fullscreen Map with floating controls
  Widget _buildRadarMapView() {
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    final availablePanelHeight =
        (MediaQuery.sizeOf(context).height - keyboardInset - 32)
            .clamp(0.0, double.infinity)
            .toDouble();
    final defaultPoint =
        _position ?? const LatLng(-5.526, -47.477); // Imperatriz MA default
    final banner = _blockOfType('banner');

    return Stack(
      children: [
        // 1. Mapa ocupando 100% da tela de fundo
        Positioned.fill(
          child: OsmMap(
            controller: _mapController,
            initialCenter: defaultPoint,
            initialZoom: 15,
            // Visão de navegação: quanto mais inclinado, mais pista à frente
            // aparece (o veículo fica acima do centro da tela).
            pitch: _mapTilted ? 42 : 0,
            myLocationEnabled: false,
            myLocation: _position,
            // routePoints vazio — usamos extraPolylines para controlar a cor
            routePoints: const [],
            extraPolylines: [
              if (_route.isNotEmpty)
                Polyline(
                  points: _route,
                  strokeWidth: 5.5,
                  // Vermelho deixa claro o trajeto até o passageiro.
                  // Depois do embarque, a rota da viagem volta a ser roxa.
                  color: _activeTrip?['status'] == 'ACCEPTED'
                      ? Colors.red
                      : BrandColors.primary,
                  borderColor: Colors.white.withValues(alpha: 0.4),
                  borderStrokeWidth: 2,
                ),
            ],
            markers: [
              if (_activeTrip != null) ..._tripMarkers(_activeTrip!),
              if (_activeTrip != null && _passengerPosition != null)
                osmPin(
                  point: _passengerPosition!,
                  icon: Icons.person_pin_circle_rounded,
                  color: Colors.blue,
                ),
              if (_position != null) _ownVehicleMarker(_position!),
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
                      borderRadius: BorderRadius.circular(28),
                      border: _topBarBorder == null
                          ? null
                          : Border.all(color: _topBarBorder!, width: 1.5),
                      boxShadow: const [
                        BoxShadow(
                          color: Colors.black26,
                          blurRadius: 10,
                          offset: Offset(0, 4),
                        ),
                      ],
                    ),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(28),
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
                                color: Colors.white,
                                shape: BoxShape.circle,
                              ),
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Text(
                                    'R\$',
                                    style: TextStyle(
                                      color: Colors.black,
                                      fontSize: 9,
                                      height: 1,
                                      fontWeight: FontWeight.w700,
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
                                        color: Colors.black,
                                        fontSize: 13,
                                        height: 1,
                                        fontWeight: FontWeight.w900,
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
                                              fontWeight: FontWeight.w900,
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
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w900,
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
        if (_activeTrip != null)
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
                child: _activeTripBottomCard(_activeTrip!),
              ),
            ),
          ),

        // 3. Controles gerais e resumo da corrida ativa no rodapé.
        Positioned(
          left: 16,
          right: 16,
          bottom: keyboardInset + 16,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight:
                  availablePanelHeight *
                  (_activeTrip != null || _acceptedOffers.isNotEmpty
                      ? .62
                      : .42),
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
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: ListTile(
                        leading: const Icon(
                          Icons.directions_car,
                          color: Colors.amber,
                        ),
                        title: const Text(
                          'Cadastre seu veículo',
                          style: TextStyle(fontWeight: FontWeight.bold),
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
                  if (_pendingOffer != null && !_showOfferModal) ...[
                    _pendingOfferRadarCard(_pendingOffer!),
                  ] else if (_activeTrip != null) ...[
                    _activeTripTopPanel(_activeTrip!),
                  ] else if (_acceptedOffers.isNotEmpty) ...[
                    ..._acceptedOffers.map(_tripCard),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Resumo da oferta pendente exibida sobre o radar.
  Widget _pendingOfferRadarCard(Map<String, dynamic> offer) {
    final service = Map<String, dynamic>.from(offer['service'] as Map);
    final amount =
        num.tryParse(
          '${offer['price'] ?? service['finalAmount'] ?? service['suggestedPrice'] ?? 0}',
        ) ??
        0;
    final offerId = offer['offerId'];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.97),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: BrandColors.primary.withValues(alpha: 0.2)),
        boxShadow: const [
          BoxShadow(
            color: Colors.black12,
            blurRadius: 12,
            offset: Offset(0, 4),
          ),
        ],
      ),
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
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                _money(amount),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${_tripAddress(service['originAddress']) == '' ? 'Origem' : _tripAddress(service['originAddress'])} '
            '→ ${_tripAddress(service['destAddress']) == '' ? 'Destino não informado' : _tripAddress(service['destAddress'])}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13),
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
                        : () => _action(() async {
                            await _api.request(
                              'POST',
                              '/services/offers/$offerId/decline',
                            );
                          }),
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
                    onConfirmed: () => _action(() async {
                      await _api.request(
                        'POST',
                        '/services/offers/$offerId/accept-provider',
                      );
                    }),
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
    // Server-Driven UI: proporções e visibilidade do modal vêm do bloco
    // `offer_modal`. Sem bloco (ou chave ausente) vale o layout atual.
    final modal = _blockOfType('offer_modal');
    int modalInt(String key, int fallback) {
      final value = modal?.props[key];
      if (value is num && value.toInt() == value) return value.toInt();
      if (value is String) return int.tryParse(value) ?? fallback;
      return fallback;
    }

    // Fallback 4:6 (card 60% / mapa 40%) quando o bloco não vem do
    // servidor ou chega sem uma das chaves: o painel de valores e os botões
    // de aceitar/recusar precisam caber na área visível.
    final mapFlex = modalInt('mapFlex', 4).clamp(1, 12);
    final cardFlex = modalInt('cardFlex', 6).clamp(1, 12);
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
    final platformFee = grossPrice * 0.025;
    final netEarnings = grossPrice - platformFee;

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

    final totalDeslocamentoKm =
        (distanceToPassengerKm ?? 0) + (tripDistanceKm ?? 0);

    final vehicleType =
        (_profile?['vehicleType'] as String?)?.toLowerCase() ?? 'carro';
    final kmPerLiter = vehicleType.contains('moto') ? 35.0 : 12.0;
    final gasPricePerLiter = 5.80;
    final fuelCostEstimate = totalDeslocamentoKm > 0
        ? (totalDeslocamentoKm / kmPerLiter) * gasPricePerLiter
        : 0.0;

    final pricePerKm = (tripDistanceKm != null && tripDistanceKm > 0)
        ? (grossPrice / tripDistanceKm)
        : null;

    // Mapa da oferta: rota até o passageiro (preto) e da viagem (verde).
    final offerMap = OsmMap(
      controller: _offerMapController,
      initialCenter: originPoint,
      initialZoom: 14,
      myLocationEnabled: false,
      myLocation: _position,
      extraPolylines: [
        if (_offerRouteToPassenger.isNotEmpty)
          Polyline(
            points: _offerRouteToPassenger,
            color: Colors.black,
            strokeWidth: 5.5,
          ),
        if (_offerRouteTrip.isNotEmpty)
          Polyline(
            points: _offerRouteTrip,
            color: BrandColors.primary,
            strokeWidth: 5,
          ),
      ],
      markers: [
        if (_position != null) _ownVehicleMarker(_position!),
        osmPin(
          point: originPoint,
          icon: Icons.person_pin_circle,
          color: Colors.blue,
        ),
        if (destPoint != null)
          osmPin(point: destPoint, icon: Icons.flag, color: Colors.red),
      ],
    );

    // Painel Detalhado de Valores e Métrica
    final offerCard = Expanded(
      flex: cardFlex,
      child: Column(
        children: [
          Expanded(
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
                        color: BrandColors.success,
                        borderRadius: BorderRadius.circular(16),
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
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 1.1,
                                  color: BrandColors.ink,
                                ),
                              ),
                              Text(
                                'Total pago pelo passageiro',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: BrandColors.ink,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            _money(grossPrice),
                            style: const TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.w900,
                              color: BrandColors.ink,
                            ),
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),
                  // Resumo Financeiro
                  if (showFinancialSummary)
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: BrandColors.surfaceHigh,
                        borderRadius: BorderRadius.circular(16),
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
                                  fontSize: 12,
                                  color: Colors.grey,
                                ),
                              ),
                              Text(
                                _money(netEarnings),
                                style: const TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold,
                                  color: BrandColors.primary,
                                ),
                              ),
                            ],
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'Total cliente: ${_money(grossPrice)}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                'Taxa app: -${_money(platformFee)}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Colors.redAccent,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 10),

                  // Chips de Distâncias (Busca + Percurso Total + Deslocamento Total)
                  Row(
                    children: [
                      if (distanceToPassengerKm != null)
                        Expanded(
                          child: _metricChip(
                            icon: Icons.navigation,
                            label: 'Busca passageiro',
                            value:
                                '${distanceToPassengerKm.toStringAsFixed(1)} km',
                          ),
                        ),
                      if (tripDistanceKm != null) ...[
                        const SizedBox(width: 8),
                        Expanded(
                          child: _metricChip(
                            icon: Icons.route,
                            label: 'Percurso viagem',
                            value: '${tripDistanceKm.toStringAsFixed(1)} km',
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),

                  // Preço real por km e Custo estimado de combustível em par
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
                      const SizedBox(width: 8),
                      Expanded(
                        child: _metricChip(
                          icon: Icons.local_gas_station,
                          label: 'Est. Combustível',
                          value: fuelCostEstimate > 0
                              ? _money(fuelCostEstimate)
                              : 'R\$ 0,00',
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // Origem e Destino
                  Text(
                    '📍 Origem: ${_tripAddress(trip['originAddress'])}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '🏁 Destino: ${_tripAddress(trip['destAddress']) == '' ? 'Não informado' : _tripAddress(trip['destAddress'])}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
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
                        : () => _action(() async {
                            await _api.request(
                              'POST',
                              '/services/offers/${offer['offerId']}/decline',
                            );
                          }),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      foregroundColor: Colors.red.shade700,
                      side: BorderSide(color: Colors.red.shade200),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                    child: const FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        'Recusar',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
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
                      key: ValueKey('modal-accept-${offer['offerId']}'),
                      label: 'Deslize para aceitar',
                      onConfirmed: () => _action(() async {
                        await _api.request(
                          'POST',
                          '/services/offers/${offer['offerId']}/accept-provider',
                        );
                      }),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    // `cardAtTop` inverte a ordem: card em cima, mapa embaixo.
    return Container(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (cardAtTop) ...[
            offerCard,
            Expanded(flex: mapFlex, child: offerMap),
          ] else ...[
            Expanded(flex: mapFlex, child: offerMap),
            offerCard,
          ],
        ],
      ),
    );
  }

  List<Marker> _tripMarkers(Map<String, dynamic> trip) => [
    Marker(
      point: LatLng(
        (trip['originLat'] as num).toDouble(),
        (trip['originLng'] as num).toDouble(),
      ),
      width: 40,
      height: 40,
      child: Container(
        decoration: BoxDecoration(
          color: BrandColors.positive,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: const [BoxShadow(color: Colors.black26, blurRadius: 4)],
        ),
        child: const Icon(
          Icons.person_pin_circle,
          color: Colors.white,
          size: 26,
        ),
      ),
    ),
    if (trip['destLat'] != null && trip['destLng'] != null)
      osmPin(
        point: LatLng(
          (trip['destLat'] as num).toDouble(),
          (trip['destLng'] as num).toDouble(),
        ),
        icon: Icons.location_on,
        color: Colors.red,
      ),
  ];

  Widget _passengerLocationStatus() {
    final now = DateTime.now();
    String age(DateTime? timestamp) {
      if (timestamp == null) return 'sem dados';
      final seconds = now.difference(timestamp).inSeconds;
      if (seconds < 0) return 'agora';
      if (seconds < 60) return 'há ${seconds}s';
      return 'há ${now.difference(timestamp).inMinutes} min';
    }

    final providerSeconds = _providerLastFixAt == null
        ? null
        : now.difference(_providerLastFixAt!).inSeconds;
    final providerFresh =
        providerSeconds != null &&
        providerSeconds >= 0 &&
        providerSeconds <= 45;
    final passengerSeconds = _passengerLocationAt == null
        ? null
        : now.difference(_passengerLocationAt!).inSeconds;
    final passengerFresh =
        passengerSeconds != null &&
        passengerSeconds >= 0 &&
        passengerSeconds <= 45;
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: .96),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Seu GPS: ${age(_providerLastFixAt)}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: providerFresh
                    ? BrandColors.primary
                    : Colors.red.shade700,
              ),
            ),
            Text(
              'Passageiro: ${age(_passengerLocationAt)}',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: passengerFresh
                    ? BrandColors.primary
                    : Colors.red.shade700,
              ),
            ),
            if (_locationError != null)
              Text(
                'Falha ao enviar localização',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Colors.red.shade700,
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _activeTripBottomCard(Map<String, dynamic> trip) {
    final status = trip['status'] as String? ?? '';
    final toPickup = status == 'ACCEPTED' || status == 'MISSED_PICKUP';
    final targetLat = (toPickup ? trip['originLat'] : trip['destLat']) as num?;
    final targetLng = (toPickup ? trip['originLng'] : trip['destLng']) as num?;
    final nextStatus = toPickup ? 'ARRIVED' : 'COMPLETED';

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          PaymentMethodInfo(method: trip['paymentMethod'] as String? ?? 'CASH'),
          const SizedBox(height: 8),
          _passengerLocationStatus(),
          Row(
            children: [
              if (kDebugMode &&
                  status != 'ARRIVED' &&
                  targetLat != null &&
                  targetLng != null) ...[
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy || _simulatingGps
                        ? null
                        : () => _startGpsSimulation(
                            targetLat.toDouble(),
                            targetLng.toDouble(),
                            trip['id'] as String,
                            nextStatus,
                          ),
                    icon: Icon(
                      _simulatingGps
                          ? Icons.directions_run_rounded
                          : Icons.navigation_rounded,
                    ),
                    label: Text(_simulatingGps ? 'Simulando...' : 'Simular'),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: Colors.white.withValues(alpha: 0.96),
                      foregroundColor: Colors.blue.shade800,
                      side: BorderSide(color: Colors.blue.shade300),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : () => _showDriverCancelDialog(trip),
                  icon: const Icon(Icons.cancel_outlined),
                  label: const Text('Cancelar'),
                  style: OutlinedButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.96),
                    foregroundColor: Colors.red.shade700,
                    side: BorderSide(color: Colors.red.shade300),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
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
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 12),
            // Resumo financeiro transparente estilo Uber/99
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Valor da corrida:',
                        style: TextStyle(fontSize: 13, color: BrandColors.ink),
                      ),
                      Text(
                        _money(grossPrice),
                        style: const TextStyle(
                          color: BrandColors.ink,
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            PaymentMethodInfo(method: paymentMethod),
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
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.location_on, color: Colors.red, size: 16),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Destino: ${_tripAddress(trip['destAddress']).isEmpty ? 'Não informado' : _tripAddress(trip['destAddress'])}',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w500,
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
              _passengerPanel(Map<String, dynamic>.from(trip['client'] as Map)),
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
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.pending_actions, color: BrandColors.ink),
                    SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Pagamento pendente. Peça ajuda ao suporte para regularizar esta corrida.',
                        style: TextStyle(color: BrandColors.ink, fontSize: 13),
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
            if (['IN_PROGRESS', 'COMPLETED'].contains(status) &&
                paymentPending &&
                pointCollectsPayment) ...[
              const Text(
                'A cobrança é enviada à Point quando o PIN de embarque é validado. O passageiro pode pagar durante a viagem.',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
              const SizedBox(height: 8),
              FilledButton.icon(
                onPressed: _busy
                    ? null
                    : () => _action(() => _startPointOrder(trip)),
                icon: PaymentMachineIcon(
                  color: Theme.of(context).colorScheme.onPrimary,
                ),
                label: const Text('Atualizar cobrança na Point'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _busy ? null : () => _fallbackPointToCash(trip),
                icon: const Icon(Icons.payments_outlined),
                label: const Text('Registrar pagamento em dinheiro'),
              ),
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  'O app só confirma dinheiro depois de verificar que a ordem Point não foi aprovada e foi cancelada.',
                  style: TextStyle(fontSize: 11, color: Colors.black54),
                ),
              ),
            ],

            if (pending)
              _criticalSwipe(
                key: ValueKey('trip-card-accept-${offer['offerId']}'),
                label: 'Deslize para aceitar',
                onConfirmed: () => _action(() async {
                  await _api.request(
                    'POST',
                    '/services/offers/${offer['offerId']}/accept-provider',
                  );
                }),
              ),
            if (next != null) ...[
              if (status == 'ACCEPTED' && _passedPickupOrigin) ...[
                OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _action(() async {
                          await _api.request(
                            'POST',
                            '/services/${trip['id']}/status',
                            {'status': 'MISSED_PICKUP'},
                          );
                        }),
                  icon: const Icon(Icons.wrong_location_outlined),
                  label: const Text('Passei do ponto'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    foregroundColor: Colors.red,
                    side: const BorderSide(color: Colors.redAccent),
                  ),
                ),
                const SizedBox(height: 8),
              ],
              if (toPickup && !pickupReady)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    distanceToPassengerKm == null
                        ? 'Aguardando localização GPS para confirmar a chegada.'
                        : 'A confirmação de chegada aparece quando você estiver a até 80 m da origem.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 12, color: Colors.black54),
                  ),
                ),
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
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    foregroundColor: Colors.blue.shade800,
                    side: BorderSide(color: Colors.blue.shade300),
                  ),
                ),
              const SizedBox(height: 8),
              if (status == 'IN_PROGRESS' &&
                  paymentPending &&
                  driverCollectsPayment)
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
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size.fromHeight(46),
                    foregroundColor: Colors.red.shade700,
                    side: BorderSide(color: Colors.red.shade300),
                  ),
                ),
              ],
            ],
            if (status == 'COMPLETED' &&
                paymentPending &&
                driverCollectsPayment)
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
    String selectedReason = 'Problema mecânico / Pneu furado';
    final customCtrl = TextEditingController();

    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Row(
            children: [
              Icon(Icons.warning_amber_rounded, color: Colors.redAccent),
              SizedBox(width: 8),
              Text('Cancelar Viagem'),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Selecione o motivo do cancelamento:',
                style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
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
              style: FilledButton.styleFrom(backgroundColor: Colors.red),
              onPressed: () {
                final finalReason = selectedReason == 'Outro motivo'
                    ? (customCtrl.text.trim().isNotEmpty
                          ? customCtrl.text.trim()
                          : 'Outro motivo')
                    : selectedReason;
                Navigator.pop(ctx, finalReason);
              },
              child: const Text('Confirmar Cancelamento'),
            ),
          ],
        ),
      ),
    );

    if (result == null || !mounted) return;
    await _action(() async {
      await _api.request('POST', '/services/$tripId/status', {
        'status': 'CANCELLED',
        'reason': result,
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Viagem cancelada com sucesso.'),
            backgroundColor: Colors.orange,
          ),
        );
        _refresh();
      }
    });
  }

  Widget _passengerPanel(Map<String, dynamic> passenger) {
    final name = passenger['name'] as String? ?? 'Passageiro';
    final avatar = avatarImageProvider(passenger['avatarUrl'] as String?);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F9FD),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFDCE5F4)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 24,
            backgroundImage: avatar,
            child: avatar == null ? const Icon(Icons.person_rounded) : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Passageiro',
                  style: TextStyle(fontSize: 11, color: BrandColors.muted),
                ),
                Text(
                  name,
                  style: const TextStyle(
                    fontWeight: FontWeight.w900,
                    fontSize: 16,
                  ),
                ),
                const Text(
                  'Confirme o PIN antes de iniciar',
                  style: TextStyle(fontSize: 12, color: BrandColors.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _waitingDriverPanel(Map<String, dynamic> trip) {
    final startedAt = DateTime.tryParse('${trip['waitingStartedAt'] ?? ''}');
    final freeUntil = DateTime.tryParse('${trip['waitingFreeUntil'] ?? ''}');
    final elapsed = startedAt == null
        ? Duration.zero
        : DateTime.now().difference(startedAt);
    final freeRemaining = freeUntil == null
        ? Duration.zero
        : freeUntil.difference(DateTime.now());
    final waitingText =
        '${elapsed.inMinutes.toString().padLeft(2, '0')}:${(elapsed.inSeconds % 60).toString().padLeft(2, '0')}';
    final freeText = freeRemaining.isNegative
        ? 'Tempo grátis encerrado'
        : 'Grátis por mais ${freeRemaining.inMinutes}:${(freeRemaining.inSeconds % 60).toString().padLeft(2, '0')}';
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: freeRemaining.isNegative
            ? const Color(0xFFFFF0F0)
            : const Color(0xFFEAF7F0),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          const Icon(Icons.timer_outlined, color: BrandColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Motorista chegou — aguardando passageiro embarcar\n$freeText',
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
          Text(
            waitingText,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w900),
          ),
        ],
      ),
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
        borderRadius: BorderRadius.circular(12),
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
                    fontSize: 10,
                    color: BrandColors.muted,
                  ),
                ),
                Text(
                  value,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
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
    SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Recebido em dinheiro'),
          Text(
            _money(_earnings['received']),
            style: Theme.of(context).textTheme.headlineLarge,
          ),
          const SizedBox(height: 16),
          Text('A confirmar: ${_money(_earnings['pending'])}'),
          Text('Viagens concluídas: ${_earnings['completedTrips'] ?? 0}'),
          const SizedBox(height: 12),
          const Text(
            'Total de todas as viagens. O pagamento é feito diretamente pelo passageiro em dinheiro.',
          ),
        ],
      ),
    ),
    const SizedBox(height: 16),
    OutlinedButton(
      onPressed: () => context.go('/provider/activity'),
      child: const Text('Ver viagens'),
    ),
  ];

  List<Widget> _activity() => [
    SoftCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Receba na maquininha Point',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 6),
          const Text(
            'Informe o valor e envie a cobrança para o cliente pagar.',
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 56,
            child: FilledButton.icon(
              onPressed: _openPointCharge,
              icon: PaymentMachineIcon(
                color: Theme.of(context).colorScheme.onPrimary,
              ),
              label: const Text('Cobrar na maquininha'),
            ),
          ),
        ],
      ),
    ),
    const SizedBox(height: 20),
    const Text(
      'Cobranças avulsas',
      style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
    ),
    const SizedBox(height: 8),
    if (_pointChargesStatusSyncError)
      _errorCard(
        'Não foi possível atualizar o status da cobrança pendente.',
        _loadPointCharges,
      ),
    if (_pointChargesLoading)
      const Center(child: CircularProgressIndicator())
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
            ? const Color(0xFF168A4A)
            : canceled || status == 'FAILED' || status == 'REFUNDED'
            ? Colors.red.shade700
            : Colors.amber.shade800;
        final statusLabel = paid
            ? 'Pago'
            : canceled
            ? 'Cancelada'
            : status == 'REFUNDED'
            ? 'Estornada'
            : status == 'FAILED'
            ? 'Não aprovada ou expirada'
            : 'Aguardando pagamento';
        return Card(
          child: ListTile(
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
            isThreeLine: (charge['description'] as String?)?.isNotEmpty == true,
            onTap: status == 'PENDING'
                ? () async {
                    await context.push(
                      '/provider/point-charge?chargeId=${Uri.encodeComponent(charge['id'] as String)}',
                    );
                    await _loadPointCharges();
                  }
                : null,
          ),
        );
      }),
    const SizedBox(height: 20),
    const Text(
      'Últimas 50 viagens',
      style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
    ),
    const SizedBox(height: 12),
    if (_history.isEmpty) const Text('Você ainda não tem viagens.'),
    ..._history.map(
      (trip) => Card(
        child: ListTile(
          title: Text(_status(trip['status'])),
          subtitle: Text(
            '${_tripAddress(trip['originAddress'])} → '
            '${_tripAddress(trip['destAddress']) == '' ? 'Não informado' : _tripAddress(trip['destAddress'])}\n${_date(trip['createdAt'])} • ${trip['paymentStatus'] == 'PAID' ? 'Pago' : 'Não recebido'}',
          ),
          trailing: Text(_money(trip['agreedPrice'])),
          onTap: () => showModalBottomSheet(
            context: context,
            isScrollControlled: true,
            builder: (ctx) => SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      _status(trip['status']),
                      style: Theme.of(ctx).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    Text('Origem: ${_tripAddress(trip['originAddress'])}'),
                    Text(
                      'Destino: ${_tripAddress(trip['destAddress']) == '' ? 'Não informado' : _tripAddress(trip['destAddress'])}',
                    ),
                    Text('Valor combinado: ${_money(trip['agreedPrice'])}'),
                    Text(
                      'Pagamento: ${trip['paymentStatus'] == 'PAID' ? 'Recebido' : 'Não recebido'}',
                    ),
                    if ([
                          'ACCEPTED',
                          'ARRIVED',
                          'IN_PROGRESS',
                          'COMPLETED',
                        ].contains(trip['status']) &&
                        trip['paymentStatus'] != 'PAID')
                      TextButton(
                        onPressed: () {
                          Navigator.pop(ctx);
                          context.go('/provider/home');
                        },
                        child: const Text('Abrir no radar'),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    ),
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

  Future<void> _refreshActivity() async {
    await Future.wait([_refresh(), _loadPointCharges()]);
  }

  String _date(dynamic raw) {
    final date = DateTime.tryParse('$raw')?.toLocal();
    return date == null
        ? ''
        : '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
  }

  List<Widget> _settings() => [
    SoftCard(
      child: Material(
        color: Colors.transparent,
        child: Column(
          children: [
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('Perfil e veículo'),
              subtitle: Text(
                [
                  _profile?['vehicleModel'],
                  _profile?['vehiclePlate'],
                ].whereType<String>().join(' • '),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _settingsCheck('vehicle', 'perfil e veículo'),
                  const Icon(Icons.chevron_right),
                ],
              ),
              onTap: _openProviderProfile,
            ),
            ListTile(
              leading: const Icon(Icons.verified_user_outlined),
              title: const Text('Documentos e verificação'),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _settingsCheck('identity', 'documentos e verificação'),
                  const Icon(Icons.chevron_right),
                ],
              ),
              onTap: _openProviderVerification,
            ),
            ListTile(
              leading: const PaymentMachineIcon(color: BrandColors.primary),
              title: const Text('Maquininha Point'),
              subtitle: Text(_pointMenuMessage),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_pointMenuLoading)
                    const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    Semantics(
                      label: _pointMenuReady
                          ? 'Maquininha pronta'
                          : 'Pendência na maquininha',
                      child: Icon(
                        _pointMenuReady
                            ? Icons.check_circle
                            : _pointMenuError != null || !_pointMenuConnected
                            ? Icons.error
                            : Icons.warning_rounded,
                        color: _pointMenuReady
                            ? BrandColors.positive
                            : _pointMenuError != null || !_pointMenuConnected
                            ? BrandColors.error
                            : BrandColors.warning,
                      ),
                    ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              onTap: _openPointSetup,
            ),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Sair da conta'),
              onTap: _busy
                  ? null
                  : () => _action(() async {
                      if (_available) {
                        await _api.request('PATCH', '/providers/availability', {
                          'available': false,
                        });
                      }
                      if (mounted) await context.read<AuthProvider>().logout();
                    }),
            ),
          ],
        ),
      ),
    ),
    const SizedBox(height: 12),
    SoftCard(
      child: SizedBox(
        width: double.infinity,
        child: const AccountDeletionButton(),
      ),
    ),
  ];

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
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.white,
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
