import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_device_compass/flutter_device_compass.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../models/service_model.dart';
import '../../models/store.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../providers/service_provider.dart';
import '../../services/maps_service.dart';
import '../../services/gps_tracking_service.dart';
import '../../services/store_service.dart';
import '../../services/ws_service.dart';
import '../../theme/app_appearance.dart';
import '../../theme/brand_theme.dart';
import '../../utils/app_logger.dart';
import '../../utils/geo_distance.dart';
import '../../utils/ride_radar_geometry.dart';
import '../../widgets/osm_map.dart';
import '../../widgets/payment_method_info.dart';
import '../../widgets/ride_radar_camera_map_layout.dart';
import '../../widgets/ride_radar_camera_view.dart';
import '../../widgets/ride_radar_direction_indicator.dart';
import '../../widgets/ride_radar_map.dart';

class RideRadarScreen extends StatefulWidget {
  const RideRadarScreen({
    super.key,
    required this.serviceId,
    this.isStoreDelivery = false,
  });

  final String serviceId;
  final bool isStoreDelivery;

  @override
  State<RideRadarScreen> createState() => _RideRadarScreenState();
}

class _RideRadarScreenState extends State<RideRadarScreen>
    with WidgetsBindingObserver {
  static const _walkingRouteRefreshDistanceMeters = 50.0;
  static const _walkingRouteRefreshInterval = Duration(seconds: 30);
  static const _maximumWalkingRouteGpsAccuracyMeters = 50.0;

  final MapController _mapController = MapController();
  final GlobalKey _rideRadarBottomPanelKey = GlobalKey();
  ServiceProvider? _serviceProvider;
  StoreService? _storeService;
  late final MapsService _mapsService;
  LocationProvider? _locationProvider;
  late final GpsTrackingService _gpsService;
  late final WsService _locationSocket;
  StreamSubscription<Position>? _locationSubscription;
  StreamSubscription<CompassEvent>? _compassSubscription;
  Position? _passengerPosition;
  LatLng? _liveDriverLocation;
  DateTime? _liveDriverLocationUpdatedAt;
  LocationPermission? _locationPermission;
  double? _deviceHeading;
  double? _compassAccuracy;
  bool _targetAligned = false;
  String? _locationError;
  String? _compassError;
  bool _locationLoading = true;
  bool _locationServicesEnabled = true;
  bool? _compassAvailable;
  bool _rideLoading = true;
  String? _rideError;
  bool _foreground = true;
  bool _resourcesRunning = false;
  bool _refreshingDelivery = false;
  StoreOrderTracking? _deliveryTracking;
  MapRouteResult? _walkingRoute;
  LatLng? _lastWalkingRouteOrigin;
  LatLng? _lastWalkingRouteTarget;
  DateTime? _lastWalkingRouteRequestedAt;
  Timer? _deliveryRefreshTimer;
  int _locationGeneration = 0;
  int _compassGeneration = 0;
  int _walkingRouteGeneration = 0;
  bool _walkingRouteLoading = false;
  bool _walkingRouteRefreshQueued = false;
  String? _walkingRouteError;
  bool _detailsExpanded = false;
  bool _cameraOpen = true;
  double? _rideRadarBottomPanelHeight;
  bool _bottomPanelMeasurementScheduled = false;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    _mapsService = MapsService(tokenProvider: () => auth.token);
    if (widget.isStoreDelivery) {
      _storeService = StoreService(tokenProvider: () => auth.token);
    } else {
      _serviceProvider = context.read<ServiceProvider>()
        ..addListener(_scheduleResourceSync);
    }
    _locationProvider = context.read<LocationProvider?>();
    _gpsService =
        _locationProvider?.gpsService ??
        context.read<GpsTrackingService?>() ??
        GpsTrackingService.shared;
    _locationProvider?.addListener(_onSharedLocationChanged);
    _locationSocket =
        WsService(
            tokenProvider: () => auth.token,
            serviceId: widget.serviceId,
            scopeType: widget.isStoreDelivery ? 'STORE_DELIVERY' : null,
          )
          ..listen(
            'location:update',
            widget.isStoreDelivery
                ? _applyCourierLocation
                : _applyDriverLocation,
          )
          ..listen(
            'location:snapshot',
            widget.isStoreDelivery
                ? _applyCourierLocationSnapshot
                : _applyDriverLocationSnapshot,
          )
          ..listen('session:invalid', (_) => _forceLogout())
          ..connect();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _syncResourcesWithRide();
      if (widget.isStoreDelivery) {
        _syncDeliveryRefreshTimer();
        unawaited(_refreshDeliveryTracking());
      } else {
        unawaited(_refreshRide());
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _foreground = true;
      _syncDeliveryRefreshTimer();
      if (widget.isStoreDelivery) {
        unawaited(_refreshDeliveryTracking());
      } else {
        _syncResourcesWithRide();
      }
      return;
    }

    _foreground = false;
    _syncDeliveryRefreshTimer();
    _stopRadarResources();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _walkingRouteGeneration++;
    _serviceProvider?.removeListener(_scheduleResourceSync);
    _locationProvider?.removeListener(_onSharedLocationChanged);
    _deliveryRefreshTimer?.cancel();
    _mapsService.dispose();
    _storeService?.dispose();
    _locationSocket.dispose();
    _stopRadarResources();
    _mapController.dispose();
    super.dispose();
  }

  void _scheduleBottomPanelMeasurement() {
    if (_bottomPanelMeasurementScheduled) return;
    _bottomPanelMeasurementScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _bottomPanelMeasurementScheduled = false;
      if (!mounted) return;

      final measuredHeight =
          _rideRadarBottomPanelKey.currentContext?.size?.height;
      if (measuredHeight == null || !measuredHeight.isFinite) return;
      final previousHeight = _rideRadarBottomPanelHeight;
      if (previousHeight != null &&
          (previousHeight - measuredHeight).abs() < 0.5) {
        return;
      }

      setState(() => _rideRadarBottomPanelHeight = measuredHeight);
    });
  }

  void _applyDriverLocationSnapshot(Map<String, dynamic> data) {
    if (data['serviceId'] != widget.serviceId || data['locations'] is! List) {
      return;
    }
    for (final location in (data['locations'] as List).whereType<Map>()) {
      final point = Map<String, dynamic>.from(location);
      if (point['role'] == 'PROVIDER') _applyDriverLocation(point);
    }
  }

  void _applyCourierLocationSnapshot(Map<String, dynamic> data) {
    final eventOrderId =
        data['orderId'] ?? data['serviceId'] ?? data['trackingId'];
    if (eventOrderId != widget.serviceId || data['locations'] is! List) return;
    for (final location in (data['locations'] as List).whereType<Map>()) {
      _applyCourierLocation(Map<String, dynamic>.from(location));
    }
  }

  Future<void> _forceLogout() async {
    if (!mounted) return;
    await context.read<AuthProvider>().logout();
    if (mounted) context.go('/login');
  }

  void _applyCourierLocation(Map<String, dynamic> data) {
    final eventOrderId =
        data['orderId'] ?? data['serviceId'] ?? data['trackingId'];
    final lat = data['lat'];
    final lng = data['lng'];
    final updatedAt = DateTime.tryParse(
      data['capturedAt']?.toString() ?? data['receivedAt']?.toString() ?? '',
    );
    final previousLocationUpdatedAt =
        _deliveryTracking?.courier?.locationUpdatedAt;
    if (data['role'] != 'DELIVERY_DRIVER' ||
        eventOrderId != widget.serviceId ||
        lat is! num ||
        lng is! num ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat < -90 ||
        lat > 90 ||
        lng < -180 ||
        lng > 180 ||
        updatedAt == null ||
        (previousLocationUpdatedAt != null &&
            !updatedAt.isAfter(previousLocationUpdatedAt))) {
      return;
    }
    final tracking = _deliveryTracking;
    if (!mounted || tracking?.id != widget.serviceId) return;
    AppLogger.debug(
      'RideRadarGPS',
      'Posição do entregador aplicada '
          'capturedAt=${updatedAt.toUtc().toIso8601String()}',
    );
    setState(() {
      _deliveryTracking = tracking!.copyWith(
        courier: (tracking.courier ?? const StoreTrackingLocation()).copyWith(
          lat: lat.toDouble(),
          lng: lng.toDouble(),
          locationUpdatedAt: updatedAt,
        ),
      );
      _updateTargetAlignment();
    });
    unawaited(_refreshWalkingRoute());
  }

  void _applyDriverLocation(Map<String, dynamic> data) {
    if ((data['serviceId'] ?? data['trackingId']) != widget.serviceId ||
        (data['role'] != null && data['role'] != 'PROVIDER')) {
      return;
    }
    final lat = data['lat'];
    final lng = data['lng'];
    final updatedAt = parseRideRadarLocationTimestamp(data);
    if (lat is! num ||
        lng is! num ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat < -90 ||
        lat > 90 ||
        lng < -180 ||
        lng > 180 ||
        updatedAt == null ||
        (_liveDriverLocationUpdatedAt != null &&
            !updatedAt.isAfter(_liveDriverLocationUpdatedAt!))) {
      return;
    }
    if (!mounted) return;
    AppLogger.debug(
      'RideRadarGPS',
      'Posição do motorista aplicada '
          'capturedAt=${updatedAt.toUtc().toIso8601String()}',
    );
    setState(() {
      _liveDriverLocation = LatLng(lat.toDouble(), lng.toDouble());
      _liveDriverLocationUpdatedAt = updatedAt;
      _updateTargetAlignment();
    });
    unawaited(_refreshWalkingRoute());
  }

  void _onSharedLocationChanged() {
    final position = _locationProvider?.position;
    if (position == null) return;
    _applyPassengerPosition(
      position,
      _locationGeneration,
      source: 'LocationProvider compartilhado',
    );
  }

  ServiceRequest? _requestForRide() {
    final provider = _serviceProvider;
    return provider == null ? null : _findRequest(provider);
  }

  String get _targetName => rideRadarTargetLabel(
    category:
        _requestForRide()?.category ??
        _requestForRide()?.assignedDriver?.vehicleType,
    isDelivery: widget.isStoreDelivery,
  );

  String get _targetArticle => switch (_targetName) {
    'moto' => 'a moto',
    'entregador' => 'o entregador',
    _ => 'o carro',
  };

  String get _targetLocationPhrase => switch (_targetName) {
    'moto' => 'da moto',
    'entregador' => 'do entregador',
    _ => 'do carro',
  };

  String get _targetCapitalized => switch (_targetName) {
    'moto' => 'Moto',
    'entregador' => 'Entregador',
    _ => 'Carro',
  };

  String get _targetAlignedTitle => switch (_targetName) {
    'moto' => 'Você está apontando para a moto',
    'entregador' => 'Você está apontando para o entregador',
    _ => 'Direção do carro alinhada',
  };

  String get _targetConfirmDetails => widget.isStoreDelivery
      ? 'Confira os dados do entregador no acompanhamento do pedido.'
      : 'Confira ${_targetName == 'moto' ? 'a moto' : 'o carro'} e a placa abaixo.';

  bool get _targetLocationIsStable =>
      !widget.isStoreDelivery && _requestForRide()?.status == 'ARRIVED';

  LatLng? get _targetLocation {
    if (widget.isStoreDelivery) {
      final courier = _deliveryTracking?.courier;
      if (courier?.lat == null || courier?.lng == null) return null;
      return LatLng(courier!.lat!, courier.lng!);
    }
    final request = _requestForRide();
    final driver = request?.assignedDriver;
    final savedLocation = driver?.lat == null || driver?.lng == null
        ? null
        : LatLng(driver!.lat!, driver.lng!);
    return _targetLocationIsStable
        ? savedLocation ?? _liveDriverLocation
        : _liveDriverLocation ?? savedLocation;
  }

  DateTime? get _targetLocationUpdatedAt {
    if (widget.isStoreDelivery) {
      return _deliveryTracking?.courier?.locationUpdatedAt;
    }
    final savedLocationUpdatedAt =
        _requestForRide()?.assignedDriver?.locationUpdatedAt;
    return _targetLocationIsStable
        ? savedLocationUpdatedAt ?? _liveDriverLocationUpdatedAt
        : _liveDriverLocationUpdatedAt ?? savedLocationUpdatedAt;
  }

  bool get _canShowRadar {
    if (widget.isStoreDelivery) {
      final tracking = _deliveryTracking;
      return tracking != null &&
          canOfferDeliveryRadar(
            deliveryMethod: tracking.deliveryMethod,
            status: tracking.status,
          );
    }
    final request = _requestForRide();
    return request != null &&
        canOfferRideRadar(
          status: request.status,
          hasAssignedDriver: request.assignedDriver != null,
        );
  }

  void _scheduleResourceSync() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() {
        _syncResourcesWithRide();
        _updateTargetAlignment();
      });
    });
  }

  void _updateTargetAlignment() {
    final targetLocation = _targetLocation;
    final now = DateTime.now();
    final passengerPosition = _passengerPosition;
    final passengerIsFresh =
        passengerPosition != null &&
        isRideRadarLocationFresh(passengerPosition.timestamp, now: now);
    final passengerLocation = passengerIsFresh
        ? LatLng(passengerPosition.latitude, passengerPosition.longitude)
        : null;

    if (evaluateRideRadarDirection(
          driverLocation: targetLocation,
          driverLocationUpdatedAt: _targetLocationUpdatedAt,
          driverLocationIsStable: _targetLocationIsStable,
          passengerLocation: passengerLocation,
          deviceHeading: _deviceHeading,
          now: now,
        ) !=
        RideRadarDirectionState.ready) {
      _targetAligned = false;
      return;
    }

    final bearing = bearingBetweenLocations(
      passengerLocation!,
      targetLocation!,
    );
    final relativeBearing = bearing == null || _deviceHeading == null
        ? null
        : relativeBearingDegrees(bearing, _deviceHeading!);
    _targetAligned = isRideRadarTargetAligned(
      relativeBearing,
      compassAccuracyDegrees: _compassAccuracy,
      passengerGpsAccuracyMeters: passengerPosition?.accuracy,
      previouslyAligned: _targetAligned,
    );
  }

  Future<void> _refreshWalkingRoute({bool force = false}) async {
    if (!mounted || !_foreground || !_resourcesRunning || !_canShowRadar) {
      return;
    }

    final passengerPosition = _passengerPosition;
    final passengerLocation = passengerPosition == null
        ? null
        : LatLng(passengerPosition.latitude, passengerPosition.longitude);
    final targetLocation = _targetLocation;
    final now = DateTime.now();
    final passengerLocationIsUsable =
        passengerPosition != null &&
        isRideRadarLocationFresh(passengerPosition.timestamp, now: now) &&
        passengerPosition.accuracy.isFinite &&
        passengerPosition.accuracy >= 0 &&
        passengerPosition.accuracy <= _maximumWalkingRouteGpsAccuracyMeters;
    final targetLocationIsUsable =
        targetLocation != null &&
        (_targetLocationIsStable ||
            isRideRadarLocationFresh(_targetLocationUpdatedAt, now: now));

    if (!passengerLocationIsUsable || !targetLocationIsUsable) {
      _clearWalkingRoute(
        message: passengerLocationIsUsable
            ? 'Aguardando a posição atual do motorista.'
            : 'Aguardando uma localização GPS mais precisa.',
      );
      return;
    }

    final origin = passengerLocation!;
    final destination = targetLocation;
    final directDistance = distanceBetweenMeters(origin, destination);
    if (directDistance <= rideRadarCloseRangeMeters) {
      _clearWalkingRoute();
      return;
    }

    final movedEnough =
        _lastWalkingRouteOrigin == null ||
        distanceBetweenMeters(_lastWalkingRouteOrigin!, origin) >=
            _walkingRouteRefreshDistanceMeters ||
        _lastWalkingRouteTarget == null ||
        distanceBetweenMeters(_lastWalkingRouteTarget!, destination) >=
            _walkingRouteRefreshDistanceMeters;
    final waitedLongEnough =
        _lastWalkingRouteRequestedAt == null ||
        now.difference(_lastWalkingRouteRequestedAt!) >=
            _walkingRouteRefreshInterval;
    if (!force && !movedEnough && !waitedLongEnough) return;
    if (_walkingRouteLoading) {
      _walkingRouteRefreshQueued = true;
      return;
    }

    final generation = ++_walkingRouteGeneration;
    _lastWalkingRouteOrigin = origin;
    _lastWalkingRouteTarget = destination;
    _lastWalkingRouteRequestedAt = now;
    setState(() {
      _walkingRouteLoading = true;
      _walkingRouteError = null;
      if (movedEnough) _walkingRoute = null;
    });

    final route = await _mapsService.getRouteDetails(
      originLat: origin.latitude,
      originLng: origin.longitude,
      destLat: destination.latitude,
      destLng: destination.longitude,
      profile: MapRouteProfile.walking,
    );
    if (!mounted || generation != _walkingRouteGeneration) return;

    setState(() {
      _walkingRoute = route != null && route.points.length >= 2 ? route : null;
      _walkingRouteLoading = false;
      _walkingRouteError = _walkingRoute == null
          ? 'Rota a pé indisponível. A orientação pela bússola continua ativa.'
          : null;
    });

    if (_walkingRouteRefreshQueued) {
      _walkingRouteRefreshQueued = false;
      unawaited(_refreshWalkingRoute(force: true));
    }
  }

  void _clearWalkingRoute({String? message}) {
    _walkingRouteGeneration++;
    _walkingRouteRefreshQueued = false;
    _lastWalkingRouteOrigin = null;
    _lastWalkingRouteTarget = null;
    _lastWalkingRouteRequestedAt = null;
    if (_walkingRoute == null &&
        !_walkingRouteLoading &&
        _walkingRouteError == message) {
      return;
    }
    setState(() {
      _walkingRoute = null;
      _walkingRouteLoading = false;
      _walkingRouteError = message;
    });
  }

  void _syncResourcesWithRide() {
    final shouldRun = _foreground && _canShowRadar;
    if (shouldRun && !_resourcesRunning) {
      _startRadarResources();
    } else if (!shouldRun && _resourcesRunning) {
      _stopRadarResources();
    }
  }

  void _startRadarResources() {
    if (_resourcesRunning || !_foreground) return;
    _resourcesRunning = true;
    unawaited(_initializeLocationAndCompass());
  }

  Future<void> _initializeLocationAndCompass() async {
    await _startLocationUpdates();
    if (!mounted || !_resourcesRunning) return;
    await _startCompassUpdates();
  }

  void _stopRadarResources() {
    if (!_resourcesRunning) return;
    _resourcesRunning = false;
    _locationGeneration++;
    _compassGeneration++;
    _walkingRouteGeneration++;
    _walkingRouteRefreshQueued = false;
    _walkingRoute = null;
    _lastWalkingRouteOrigin = null;
    _lastWalkingRouteTarget = null;
    _lastWalkingRouteRequestedAt = null;
    _walkingRouteLoading = false;
    _walkingRouteError = null;

    final locationSubscription = _locationSubscription;
    _locationSubscription = null;
    final compassSubscription = _compassSubscription;
    _compassSubscription = null;
    if (locationSubscription != null) {
      unawaited(locationSubscription.cancel());
    }
    if (compassSubscription != null) {
      unawaited(compassSubscription.cancel());
    }

    _passengerPosition = null;
    _deviceHeading = null;
    _compassAccuracy = null;
    _targetAligned = false;
    _locationLoading = true;
    _compassAvailable = null;
  }

  Future<void> _refreshRide() async {
    if (widget.isStoreDelivery) {
      await _refreshDeliveryTracking();
      return;
    }
    if (!mounted) return;
    final serviceProvider = _serviceProvider;
    if (serviceProvider == null) return;
    setState(() {
      _rideLoading = true;
      _rideError = null;
    });
    try {
      await serviceProvider.refreshService(widget.serviceId);
      if (!mounted) return;
      setState(() {
        _rideLoading = false;
        if (_requestForRide() == null) {
          _rideError = 'Não foi possível carregar os dados desta viagem.';
        }
      });
      unawaited(_refreshWalkingRoute());
    } on ServiceNotFoundException catch (error) {
      if (!mounted) return;
      setState(() {
        _rideLoading = false;
        _rideError = error.toString();
      });
    } catch (error, stackTrace) {
      debugPrint('Falha ao carregar o radar da viagem: $error\n$stackTrace');
      if (!mounted) return;
      setState(() {
        _rideLoading = false;
        _rideError = 'Não foi possível atualizar os dados da viagem.';
      });
    }
  }

  void _syncDeliveryRefreshTimer() {
    if (!widget.isStoreDelivery || !_foreground) {
      _deliveryRefreshTimer?.cancel();
      _deliveryRefreshTimer = null;
      return;
    }
    if (_deliveryRefreshTimer != null) return;
    _deliveryRefreshTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      unawaited(_refreshDeliveryTracking(quiet: true));
    });
  }

  Future<void> _refreshDeliveryTracking({bool quiet = false}) async {
    if (!mounted || _refreshingDelivery) return;
    final storeService = _storeService;
    if (storeService == null) return;
    _refreshingDelivery = true;
    if (!quiet) {
      setState(() {
        _rideLoading = true;
        _rideError = null;
      });
    }
    try {
      final tracking = await storeService.getCustomerStoreOrderTracking(
        widget.serviceId,
      );
      if (tracking.id != widget.serviceId) {
        throw const FormatException('O pedido carregado não corresponde.');
      }
      if (!mounted) return;
      setState(() {
        _deliveryTracking =
            _deliveryTracking?.copyWith(status: tracking.status) ?? tracking;
        _rideLoading = false;
        _rideError = null;
        _updateTargetAlignment();
        _syncResourcesWithRide();
      });
      unawaited(_refreshWalkingRoute());
    } catch (error, stackTrace) {
      AppLogger.warn(
        'RideRadarGPS',
        'Não foi possível atualizar o radar da entrega: $error\n$stackTrace',
      );
      if (!mounted) return;
      setState(() {
        _rideLoading = false;
        _rideError = 'Não foi possível atualizar os dados da entrega.';
      });
    } finally {
      _refreshingDelivery = false;
    }
  }

  Future<void> _startLocationUpdates() async {
    final generation = ++_locationGeneration;
    final previousSubscription = _locationSubscription;
    _locationSubscription = null;
    if (previousSubscription != null) await previousSubscription.cancel();
    final cachedPosition = _locationProvider?.position;
    final hasFreshCachedPosition =
        cachedPosition != null &&
        isRideRadarLocationFresh(cachedPosition.timestamp, now: DateTime.now());
    if (mounted) {
      setState(() {
        _locationLoading = !hasFreshCachedPosition;
        _locationError = null;
        _locationPermission = null;
        _locationServicesEnabled = true;
        _passengerPosition = hasFreshCachedPosition ? cachedPosition : null;
        _targetAligned = false;
      });
    }

    try {
      final servicesEnabled = await _gpsService.isLocationServiceEnabled();
      if (!mounted || generation != _locationGeneration || !_resourcesRunning) {
        return;
      }
      if (!servicesEnabled) {
        setState(() {
          _locationServicesEnabled = false;
          _locationLoading = false;
        });
        return;
      }

      final permission = await _gpsService.requestPermissionIfDenied();
      if (!mounted || generation != _locationGeneration || !_resourcesRunning) {
        return;
      }
      setState(() => _locationPermission = permission);
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        setState(() => _locationLoading = false);
        return;
      }

      const settings = LocationSettings(
        accuracy: LocationAccuracy.high,
        distanceFilter: 10,
      );
      _locationSubscription = _gpsService
          .watch(settings: settings)
          .listen(
            (position) {
              _applyPassengerPosition(
                position,
                generation,
                source: 'Geolocator (ao vivo)',
              );
            },
            onError: (Object error) {
              debugPrint('Falha na localização do radar: $error');
              if (!mounted || generation != _locationGeneration) return;
              setState(() {
                _locationLoading = false;
                _locationError = 'Não foi possível obter sua localização.';
              });
            },
          );
      unawaited(_readInitialPosition(generation, settings));
    } catch (error, stackTrace) {
      debugPrint(
        'Falha ao preparar a localização do radar: $error\n$stackTrace',
      );
      if (!mounted || generation != _locationGeneration) return;
      setState(() {
        _locationLoading = false;
        _locationError = 'Não foi possível obter sua localização.';
      });
    }
  }

  Future<void> _readInitialPosition(
    int generation,
    LocationSettings settings,
  ) async {
    try {
      final sharedLocation = _locationProvider;
      final position =
          await (sharedLocation == null
                  ? _gpsService.getCurrentPosition(settings: settings)
                  : sharedLocation.getCurrentPosition())
              .timeout(const Duration(seconds: 15));
      _applyPassengerPosition(
        position,
        generation,
        source: sharedLocation == null
            ? 'Geolocator (leitura inicial)'
            : 'LocationProvider (leitura inicial)',
      );
    } on TimeoutException {
      if (!mounted || generation != _locationGeneration) return;
      setState(() {
        _locationLoading = false;
        _locationError = 'Aguardando um sinal de GPS mais preciso.';
      });
    } catch (error, stackTrace) {
      debugPrint(
        'Falha ao ler a localização inicial do radar: $error\n$stackTrace',
      );
      if (!mounted || generation != _locationGeneration) return;
      setState(() {
        _locationLoading = false;
        _locationError = 'Não foi possível obter sua localização.';
      });
    }
  }

  void _applyPassengerPosition(
    Position position,
    int generation, {
    required String source,
  }) {
    if (!mounted ||
        !_resourcesRunning ||
        generation != _locationGeneration ||
        !isRideRadarLocationFresh(position.timestamp, now: DateTime.now()) ||
        _passengerPosition?.timestamp == position.timestamp) {
      return;
    }
    AppLogger.debug(
      'RideRadarGPS',
      'Localização do passageiro aplicada '
          'source=$source '
          'lat=${position.latitude.toStringAsFixed(6)} '
          'lng=${position.longitude.toStringAsFixed(6)} '
          'accuracyM=${position.accuracy.toStringAsFixed(1)} '
          'capturedAt=${position.timestamp.toUtc().toIso8601String()}',
    );
    setState(() {
      _passengerPosition = position;
      _locationLoading = false;
      _locationError = null;
      _updateTargetAlignment();
    });
    unawaited(_refreshWalkingRoute());
  }

  Future<void> _startCompassUpdates() async {
    final generation = ++_compassGeneration;
    final previousSubscription = _compassSubscription;
    _compassSubscription = null;
    if (previousSubscription != null) await previousSubscription.cancel();
    if (mounted) {
      setState(() {
        _compassAvailable = null;
        _compassError = null;
        _deviceHeading = null;
        _compassAccuracy = null;
        _targetAligned = false;
      });
    }
    try {
      final hasSensors = await FlutterCompass.hasSensors;
      if (!mounted || generation != _compassGeneration || !_resourcesRunning) {
        return;
      }
      if (hasSensors != true) {
        setState(() {
          _compassAvailable = false;
          _compassError = 'Este aparelho não possui bússola disponível.';
        });
        return;
      }

      final events = FlutterCompass.eventsFor(CompassUpdateOptions.balanced);
      if (events == null) {
        setState(() {
          _compassAvailable = false;
          _compassError = 'Não foi possível iniciar a bússola.';
        });
        return;
      }
      _compassSubscription = events.listen(
        (event) {
          if (!mounted || generation != _compassGeneration) return;
          final heading = event.headingForCameraMode;
          setState(() {
            _compassAvailable = true;
            _deviceHeading = heading != null && heading.isFinite
                ? heading
                : null;
            final accuracy = event.accuracy;
            _compassAccuracy = accuracy != null && accuracy.isFinite
                ? accuracy
                : null;
            _compassError = null;
            _updateTargetAlignment();
          });
        },
        onError: (Object error) {
          debugPrint('Falha na bússola do radar: $error');
          if (!mounted || generation != _compassGeneration) return;
          setState(() {
            _compassAvailable = false;
            _deviceHeading = null;
            _targetAligned = false;
            _compassError = 'Não foi possível ler a bússola.';
          });
        },
      );
    } catch (error, stackTrace) {
      debugPrint('Falha ao iniciar a bússola do radar: $error\n$stackTrace');
      if (!mounted || generation != _compassGeneration) return;
      setState(() {
        _compassAvailable = false;
        _deviceHeading = null;
        _targetAligned = false;
        _compassError = 'Não foi possível iniciar a bússola.';
      });
    }
  }

  Future<void> _retryLocation() async {
    final permission = _locationPermission;
    if (permission == LocationPermission.deniedForever) {
      final opened = await Geolocator.openAppSettings();
      if (!opened && mounted) {
        setState(
          () => _locationError =
              'Não foi possível abrir as configurações de localização.',
        );
      }
      return;
    }
    if (!_locationServicesEnabled) {
      final opened = await Geolocator.openLocationSettings();
      if (!opened && mounted) {
        setState(
          () => _locationError =
              'Não foi possível abrir as configurações de localização.',
        );
      }
      return;
    }
    await _startLocationUpdates();
    if (mounted && _resourcesRunning) await _startCompassUpdates();
  }

  ServiceRequest? _findRequest(ServiceProvider provider) {
    final current = provider.currentRequest;
    if (current?.id == widget.serviceId) return current;
    for (final request in provider.requests) {
      if (request.id == widget.serviceId) return request;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final provider = widget.isStoreDelivery
        ? null
        : context.watch<ServiceProvider>();
    final request = provider == null ? null : _findRequest(provider);
    final driver = request?.assignedDriver;
    final courier = _deliveryTracking?.courier;
    final canShowRadar = _canShowRadar;
    final systemInsets = MediaQuery.paddingOf(context);
    final targetLocation = _targetLocation;
    final now = DateTime.now();
    final positionIsFresh =
        _passengerPosition != null &&
        isRideRadarLocationFresh(_passengerPosition!.timestamp, now: now);
    final passengerLocation = _passengerPosition == null || !positionIsFresh
        ? null
        : LatLng(_passengerPosition!.latitude, _passengerPosition!.longitude);
    final directionState = evaluateRideRadarDirection(
      driverLocation: targetLocation,
      driverLocationUpdatedAt: _targetLocationUpdatedAt,
      driverLocationIsStable: _targetLocationIsStable,
      passengerLocation: passengerLocation,
      deviceHeading: _deviceHeading,
      now: now,
    );
    final distanceMeters = targetLocation == null || passengerLocation == null
        ? null
        : distanceBetweenMeters(passengerLocation, targetLocation);
    final bearing = targetLocation == null || passengerLocation == null
        ? null
        : bearingBetweenLocations(passengerLocation, targetLocation);
    final relativeBearing = bearing == null || _deviceHeading == null
        ? null
        : relativeBearingDegrees(bearing, _deviceHeading!);
    final targetAligned =
        directionState == RideRadarDirectionState.ready && _targetAligned;
    final alignmentUncertain =
        _targetName == 'carro' &&
        !targetAligned &&
        isRideRadarGpsAlignmentUncertain(
          relativeBearing: relativeBearing,
          compassAccuracyDegrees: _compassAccuracy,
          passengerGpsAccuracyMeters: _passengerPosition?.accuracy,
        );
    final visibleWalkingRoute =
        passengerLocation != null &&
            targetLocation != null &&
            directionState != RideRadarDirectionState.staleDriverLocation
        ? _walkingRoute
        : null;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.dark.copyWith(
        statusBarColor: AppAppearance.paletteTransparent,
        systemNavigationBarColor: AppAppearance.paletteTransparent,
      ),
      child: Scaffold(
        backgroundColor: AppAppearance.surface,
        body: !canShowRadar
            ? SafeArea(
                child: _buildRideUnavailable(request, loading: _rideLoading),
              )
            : Stack(
                fit: StackFit.expand,
                children: [
                  Positioned.fill(
                    child: RideRadarCameraMapLayout(
                      cameraVisible: _cameraOpen,
                      camera: Stack(
                        fit: StackFit.expand,
                        children: [
                          Positioned.fill(
                            child: RideRadarCameraView(
                              relativeBearing: null,
                              targetAligned: false,
                              targetMarker: const SizedBox.shrink(),
                              showGuidanceMarker: false,
                            ),
                          ),
                        ],
                      ),
                      map: LayoutBuilder(
                        builder: (context, mapConstraints) {
                          _scheduleBottomPanelMeasurement();
                          final mapPassengerLocation =
                              directionState ==
                                  RideRadarDirectionState
                                      .waitingForPassengerLocation
                              ? null
                              : passengerLocation;
                          final mapTargetLocation =
                              directionState ==
                                      RideRadarDirectionState
                                          .waitingForDriverLocation ||
                                  directionState ==
                                      RideRadarDirectionState
                                          .staleDriverLocation
                              ? null
                              : targetLocation;
                          final mapPoints = [
                            mapPassengerLocation,
                            mapTargetLocation,
                          ].nonNulls.toList(growable: false);
                          final mapCenter =
                              mapPassengerLocation != null &&
                                  mapTargetLocation != null
                              ? rideRadarMapCenter(
                                  mapPassengerLocation,
                                  mapTargetLocation,
                                )
                              : mapPassengerLocation ??
                                    mapTargetLocation ??
                                    const LatLng(0, 0);
                          final mapDistanceMeters =
                              mapPassengerLocation == null ||
                                  mapTargetLocation == null
                              ? null
                              : distanceBetweenMeters(
                                  mapPassengerLocation,
                                  mapTargetLocation,
                                );
                          final headingLineEnd = rideRadarHeadingLineEndPoint(
                            passengerLocation: mapPassengerLocation,
                            deviceHeading: _deviceHeading,
                            distanceMeters: mapDistanceMeters,
                          );
                          final routePoints =
                              mapPassengerLocation != null &&
                                  headingLineEnd != null
                              ? [mapPassengerLocation, headingLineEnd]
                              : const <LatLng>[];
                          final gpsLocationIsReliable =
                              directionState == RideRadarDirectionState.ready &&
                              positionIsFresh &&
                              _passengerPosition != null &&
                              _passengerPosition!.accuracy.isFinite &&
                              _passengerPosition!.accuracy >= 0 &&
                              _passengerPosition!.accuracy <=
                                  rideRadarAlignmentMaxGpsAccuracyMeters;
                          final guidanceState = rideRadarGuidanceState(
                            relativeBearing: relativeBearing,
                            locationIsReliable: gpsLocationIsReliable,
                            compassAccuracyDegrees: _compassAccuracy,
                          );
                          final guidanceColor = rideRadarGuidanceColorForState(
                            guidanceState,
                            alignedColor: AppAppearance.paletteGreen,
                            warningColor: AppAppearance.paletteAmber,
                            offCourseColor: AppAppearance.paletteRed,
                          );
                          final carMarkerAsset = switch (guidanceState) {
                            RideRadarGuidanceState.green =>
                              'assets/icon/icone2/ride_radar_car_green.webp',
                            RideRadarGuidanceState.yellow =>
                              'assets/icon/icone2/ride_radar_car_yellow.webp',
                            RideRadarGuidanceState.red =>
                              'assets/icon/icone2/ride_radar_car.webp',
                          };
                          final targetMarkerAsset =
                              widget.isStoreDelivery || _targetName == 'moto'
                              ? 'assets/icon/icone2/ride_radar_car.webp'
                              : carMarkerAsset;
                          final panelMaxHeight = math
                              .min(
                                MediaQuery.sizeOf(context).height * .38,
                                math.max(
                                  0.0,
                                  mapConstraints.maxHeight -
                                      systemInsets.bottom -
                                      18.0,
                                ),
                              )
                              .toDouble();
                          final bottomPanelHeight =
                              _rideRadarBottomPanelHeight ??
                              panelMaxHeight + 10 + systemInsets.bottom;
                          final headerTop = _cameraOpen
                              ? 12.0
                              : systemInsets.top + 68.0;
                          final headerHeight = widget.isStoreDelivery
                              ? 62.0
                              : 48.0;
                          final cameraPadding = EdgeInsets.fromLTRB(
                            18,
                            headerTop + headerHeight + 12,
                            18,
                            bottomPanelHeight + 12,
                          );
                          final mapViewportWidth = math.max(
                            1.0,
                            mapConstraints.maxWidth - cameraPadding.horizontal,
                          );
                          final mapViewportHeight = math.max(
                            1.0,
                            mapConstraints.maxHeight - cameraPadding.vertical,
                          );
                          final mapZoom = mapDistanceMeters == null
                              ? rideRadarMapMaximumZoom
                              : rideRadarMapZoomForDistance(
                                  distanceMeters: mapDistanceMeters,
                                  latitude: mapCenter.latitude,
                                  viewportWidth: mapViewportWidth,
                                  viewportHeight: mapViewportHeight,
                                  markerWidth:
                                      widget.isStoreDelivery ||
                                          _targetName == 'moto'
                                      ? 140
                                      : 112,
                                  markerHeight: 224,
                                );

                          return Stack(
                            fit: StackFit.expand,
                            children: [
                              Positioned.fill(
                                child: RideRadarMap(
                                  controller: _mapController,
                                  initialCenter: mapCenter,
                                  initialZoom: mapZoom,
                                  cameraCenter: mapCenter,
                                  cameraHeading: _deviceHeading,
                                  cameraUpdatedAt: _targetLocationUpdatedAt,
                                  cameraPadding: cameraPadding,
                                  routePoints: routePoints,
                                  routeColor: guidanceColor,
                                  targetMarkerColor: guidanceColor,
                                  targetMarkerAsset: targetMarkerAsset,
                                  passengerLocation: mapPassengerLocation,
                                  targetLocation: mapTargetLocation,
                                  passengerMarkerBuilder: _passengerMapMarker,
                                  targetMarkerBuilder: (location) =>
                                      _targetMapMarker(
                                        location,
                                        guidanceColor: guidanceColor,
                                        carMarkerAsset: carMarkerAsset,
                                      ),
                                  showMap: mapPoints.isNotEmpty,
                                  isDelivery: widget.isStoreDelivery,
                                  isMotorcycle: _targetName == 'moto',
                                  pitch: 58,
                                ),
                              ),
                              Positioned(
                                top: _cameraOpen ? 12 : systemInsets.top + 68,
                                left: 12,
                                right: 12,
                                child: _buildHeader(route: visibleWalkingRoute),
                              ),
                              Positioned(
                                left: 0,
                                right: 0,
                                bottom: 0,
                                child: SafeArea(
                                  key: _rideRadarBottomPanelKey,
                                  top: false,
                                  child: Padding(
                                    padding: const EdgeInsets.fromLTRB(
                                      8,
                                      6,
                                      8,
                                      4,
                                    ),
                                    child: ConstrainedBox(
                                      constraints: BoxConstraints(
                                        maxHeight: panelMaxHeight,
                                      ),
                                      child: SingleChildScrollView(
                                        child: _buildBottomPanel(
                                          state: directionState,
                                          relativeBearing: relativeBearing,
                                          alignmentUncertain:
                                              alignmentUncertain,
                                          distanceMeters: distanceMeters,
                                          positionIsFresh: positionIsFresh,
                                          targetAligned: targetAligned,
                                          passengerPosition: _passengerPosition,
                                          targetPosition: targetLocation,
                                          targetUpdatedAt:
                                              _targetLocationUpdatedAt,
                                          request: request,
                                          driver: driver,
                                          courier: courier,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  ),
                  Positioned(
                    top: systemInsets.top + 12,
                    right: 12,
                    child: _buildCameraToggleButton(),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildCameraToggleButton() {
    final label = _cameraOpen ? 'Fechar câmera' : 'Abrir câmera';
    return Material(
      color: AppAppearance.paletteWhite.withValues(alpha: .98),
      borderRadius: BorderRadius.circular(AppAppearance.radiusDialog),
      elevation: AppAppearance.layoutSize3,
      child: TextButton.icon(
        onPressed: () => setState(() => _cameraOpen = !_cameraOpen),
        icon: Icon(
          _cameraOpen ? Icons.videocam_off_rounded : Icons.videocam_rounded,
        ),
        label: Text(label),
        style: AppAppearance.clientRideRadarTabActionButtonStyle(),
      ),
    );
  }

  Widget _passengerMapMarker(LatLng _) => Semantics(
    label: 'Sua posição no mapa',
    child: Image.asset(
      'assets/icon/icone2/ride_radar_pedestrian.webp',
      fit: BoxFit.contain,
    ),
  );

  Widget _targetMapMarker(
    LatLng _, {
    required Color guidanceColor,
    required String carMarkerAsset,
  }) {
    if (widget.isStoreDelivery || _targetName == 'moto') {
      return Semantics(
        label: widget.isStoreDelivery
            ? 'Marcador aproximado do entregador no mapa'
            : 'Marcador aproximado da moto no mapa',
        child: Container(
          width: 76,
          height: 76,
          decoration: BoxDecoration(
            color: AppAppearance.paletteWhite,
            shape: BoxShape.circle,
            border: Border.all(color: guidanceColor, width: 4),
          ),
          alignment: Alignment.center,
          child: widget.isStoreDelivery
              ? const Icon(
                  Icons.delivery_dining_rounded,
                  color: BrandColors.primary,
                  size: 52,
                )
              : Image.asset(
                  'assets/icon/icone2/motorcycle.webp',
                  width: 64,
                  height: 64,
                  fit: BoxFit.contain,
                ),
        ),
      );
    }
    return Semantics(
      label: 'Marcador aproximado do carro no mapa',
      child: Stack(
        alignment: const Alignment(0, .35),
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: guidanceColor.withValues(alpha: .24),
              shape: BoxShape.circle,
              border: Border.all(color: guidanceColor, width: 4),
            ),
          ),
          Image.asset(
            carMarkerAsset,
            width: 48,
            height: 96,
            fit: BoxFit.contain,
          ),
        ],
      ),
    );
  }

  Widget _buildHeader({required MapRouteResult? route}) {
    if (!widget.isStoreDelivery) {
      return Row(
        children: [
          Material(
            color: AppAppearance.paletteWhite.withValues(alpha: .96),
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: 48,
              height: 48,
              child: IconButton(
                tooltip: 'Voltar',
                onPressed: () => context.pop(),
                icon: const Icon(
                  Icons.arrow_back_rounded,
                  color: AppAppearance.ink,
                ),
              ),
            ),
          ),
          const Spacer(),
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 12, 8),
      decoration: BoxDecoration(
        color: AppAppearance.paletteWhite.withValues(alpha: .96),
        borderRadius: BorderRadius.circular(AppAppearance.layoutSize36),
        boxShadow: const [AppAppearance.componentShadow18],
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: AppAppearance.layoutSize23,
            backgroundColor: BrandColors.primary,
            child: const Icon(
              Icons.delivery_dining_rounded,
              color: AppAppearance.paletteWhite,
              size: 28,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Encontre seu entregador',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: AppAppearance.ink,
                    fontSize: AppAppearance.fontSizeLarge,
                    fontWeight: AppAppearance.fontWeightExtraBold,
                  ),
                ),
                Text(
                  _walkingRouteError ??
                      (_walkingRouteLoading
                          ? 'Calculando trajeto pelas ruas…'
                          : route == null
                          ? 'Aguardando as localizações…'
                          : 'Siga o trajeto a pé até $_targetArticle'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppAppearance.muted,
                    fontSize: AppAppearance.fontSizeCaption,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          Container(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 68),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: BrandColors.primary.withValues(alpha: .1),
              borderRadius: BorderRadius.circular(AppAppearance.radiusDialog),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (_walkingRouteLoading)
                  const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  const Icon(
                    Icons.navigation_rounded,
                    color: BrandColors.primary,
                    size: 18,
                  ),
                const SizedBox(width: 5),
                Text(
                  formatRideRadarEta(route?.durationSeconds),
                  style: const TextStyle(
                    color: BrandColors.primary,
                    fontSize: AppAppearance.fontSizeBody,
                    fontWeight: AppAppearance.fontWeightExtraBold,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomPanel({
    required RideRadarDirectionState state,
    required double? relativeBearing,
    required bool alignmentUncertain,
    required double? distanceMeters,
    required bool positionIsFresh,
    required bool targetAligned,
    required Position? passengerPosition,
    required LatLng? targetPosition,
    required DateTime? targetUpdatedAt,
    required ServiceRequest? request,
    required AssignedDriver? driver,
    required StoreTrackingLocation? courier,
  }) {
    final showDirectionMessage =
        state == RideRadarDirectionState.ready && relativeBearing != null;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
      decoration: BoxDecoration(
        color: AppAppearance.paletteWhite.withValues(alpha: .98),
        borderRadius: BorderRadius.circular(AppAppearance.layoutSize34),
        border: Border.all(color: AppAppearance.appearanceColorFFDCE5F4),
        boxShadow: const [AppAppearance.componentShadow19],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          GestureDetector(
            key: const ValueKey('ride-radar-details-toggle'),
            behavior: HitTestBehavior.opaque,
            onTap: () => setState(() => _detailsExpanded = !_detailsExpanded),
            onVerticalDragEnd: (details) {
              final velocity = details.primaryVelocity ?? 0;
              if (velocity.abs() < 150) return;
              setState(() => _detailsExpanded = velocity < 0);
            },
            child: Semantics(
              button: true,
              toggled: _detailsExpanded,
              label: _detailsExpanded
                  ? 'Recolher detalhes da localização'
                  : 'Expandir detalhes da localização',
              child: showDirectionMessage
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: RideRadarDirectionMessage(
                        relativeBearing: relativeBearing,
                        targetAligned: targetAligned,
                        alignmentUncertain: alignmentUncertain,
                        alignedTitle: _targetName == 'carro'
                            ? 'Direção do carro alinhada'
                            : null,
                        alignedInstruction: _targetName == 'carro'
                            ? 'Continue nessa direção; o marcador é aproximado pelo GPS. Confirme o carro visualmente.'
                            : null,
                        uncertainTitle: _targetName == 'carro'
                            ? 'GPS impreciso para confirmar'
                            : null,
                        uncertainInstruction: _targetName == 'carro'
                            ? 'Mantenha o celular apontado e confirme o carro visualmente.'
                            : null,
                      ),
                    )
                  : SizedBox(
                      width: 80,
                      height: 44,
                      child: Center(
                        child: Container(
                          width: 38,
                          height: 4,
                          decoration: BoxDecoration(
                            color: AppAppearance.appearanceColorFFDCE5F4,
                            borderRadius: BorderRadius.circular(
                              AppAppearance.radiusThin,
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 4),
          if (state != RideRadarDirectionState.ready) ...[
            _buildDirectionPanel(
              state: state,
              relativeBearing: relativeBearing,
              distanceMeters: distanceMeters,
              positionIsFresh: positionIsFresh,
              targetAligned: targetAligned,
            ),
            const SizedBox(height: 10),
          ],
          _buildLocationMetrics(request: request),
          AnimatedSize(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: _detailsExpanded
                ? _buildExpandedDetails(
                    passengerPosition: passengerPosition,
                    targetPosition: targetPosition,
                    targetUpdatedAt: targetUpdatedAt,
                    driver: driver,
                    courier: courier,
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
    );
  }

  Widget _buildExpandedDetails({
    required Position? passengerPosition,
    required LatLng? targetPosition,
    required DateTime? targetUpdatedAt,
    required AssignedDriver? driver,
    required StoreTrackingLocation? courier,
  }) {
    final name = widget.isStoreDelivery
        ? courier?.name?.trim()
        : driver?.name.trim();
    final vehicle = [
      driver?.vehicleBrand,
      driver?.vehicleModel,
      driver?.vehicleColor,
    ].whereType<String>().where((value) => value.trim().isNotEmpty).join(' · ');
    final accuracy = passengerPosition?.accuracy;
    final gpsDetails = accuracy != null && accuracy.isFinite && accuracy >= 0
        ? 'GPS do celular ±${accuracy.round()} m'
        : 'Aguardando precisão do GPS do celular';
    final targetDetails = targetPosition == null
        ? 'Aguardando posição do ${widget.isStoreDelivery ? 'entregador' : 'motorista'}'
        : 'Posição do ${widget.isStoreDelivery ? 'entregador' : 'motorista'} '
              '${targetPosition.latitude.toStringAsFixed(5)}, '
              '${targetPosition.longitude.toStringAsFixed(5)}';
    return Container(
      key: const ValueKey('ride-radar-expanded-details'),
      width: double.infinity,
      margin: const EdgeInsets.only(top: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppAppearance.surface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
        border: Border.all(color: AppAppearance.appearanceColorFFDCE5F4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            name?.isNotEmpty == true
                ? name!
                : widget.isStoreDelivery
                ? 'Entregador'
                : 'Motorista',
            style: const TextStyle(
              color: AppAppearance.ink,
              fontSize: AppAppearance.fontSizeBody,
              fontWeight: AppAppearance.fontWeightExtraBold,
            ),
          ),
          if (vehicle.isNotEmpty || driver?.vehiclePlate?.isNotEmpty == true)
            Text(
              [
                vehicle,
                if (driver?.vehiclePlate?.isNotEmpty == true)
                  'Placa ${driver!.vehiclePlate}',
              ].where((value) => value.isNotEmpty).join(' · '),
              style: const TextStyle(
                color: AppAppearance.muted,
                fontSize: AppAppearance.fontSizeCaption,
              ),
            ),
          const SizedBox(height: 6),
          Text(
            gpsDetails,
            style: const TextStyle(
              color: AppAppearance.muted,
              fontSize: AppAppearance.fontSizeCaption,
            ),
          ),
          Text(
            targetDetails,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppAppearance.muted,
              fontSize: AppAppearance.fontSizeMicro,
            ),
          ),
          if (targetUpdatedAt != null)
            Text(
              'Atualizado ${targetUpdatedAt.toLocal().toString().split('.').first}',
              style: const TextStyle(
                color: AppAppearance.muted,
                fontSize: AppAppearance.fontSizeMicro,
              ),
            ),
        ],
      ),
    );
  }

  String _compassGuidance(double? distanceMeters) {
    final distance = distanceMeters == null
        ? null
        : 'Distância aproximada: ${formatRideRadarDistance(distanceMeters)}.';
    final guidance = _compassAvailable == true
        ? 'Gire o celular para encontrar $_targetArticle.'
        : _targetConfirmDetails;
    return [distance, guidance].whereType<String>().join(' ');
  }

  Widget _buildLocationMetrics({required ServiceRequest? request}) {
    if (request == null) return const SizedBox.shrink();
    final hasPin = request.canShowStartPin;
    return Row(
      children: [
        if (hasPin) ...[
          Expanded(child: _buildRidePinMetric(request)),
          const SizedBox(width: 8),
        ],
        Expanded(child: _buildRidePriceMetric(request)),
      ],
    );
  }

  Widget _buildRidePinMetric(ServiceRequest request) {
    if (!request.canShowStartPin) return const SizedBox.shrink();
    final pin = request.startPin!;
    return Semantics(
      container: true,
      label: 'PIN da corrida: $pin',
      child: ExcludeSemantics(
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            color: AppAppearance.paletteBlack,
            borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  'PIN da corrida',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppAppearance.paletteWhite,
                    fontSize: AppAppearance.fontSizeCaptionSmall,
                    fontWeight: AppAppearance.fontWeightSemiBold,
                  ),
                ),
              ),
              Text(
                pin,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: AppAppearance.paletteWhite,
                  fontSize: AppAppearance.fontSizeDisplayLarge,
                  fontWeight: AppAppearance.fontWeightBlack,
                  letterSpacing: AppAppearance.letterSpacing1_5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRidePriceMetric(ServiceRequest request) {
    final amount = request.finalAmount > 0
        ? request.finalAmount
        : request.suggestedPrice ?? request.baseFare ?? 0.0;
    final formattedAmount = amount > 0
        ? 'R\$ ${amount.toStringAsFixed(2).replaceAll('.', ',')}'
        : '—';
    final paymentLabel = PaymentMethodInfo.compactLabelFor(
      request.paymentMethod,
      pointTender: request.pointTender,
    );
    final paymentIcon = switch (request.paymentMethod) {
      'CARD' || 'MERCADOPAGO_CARD' => Icons.credit_card_rounded,
      'CASH' => Icons.payments_rounded,
      'PIX' => Icons.pix_rounded,
      _ => Icons.account_balance_wallet_rounded,
    };

    return Semantics(
      container: true,
      label: 'Preço da corrida: $formattedAmount. Pagamento: $paymentLabel.',
      child: ExcludeSemantics(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Preço',
              maxLines: 1,
              style: TextStyle(
                color: AppAppearance.muted,
                fontSize: AppAppearance.fontSize10_5,
                height: AppAppearance.layoutSize1_1,
              ),
            ),
            const SizedBox(height: 3),
            Row(
              children: [
                if (request.paymentMethod == 'MERCADOPAGO_POINT')
                  const PaymentMachineIcon(
                    color: AppAppearance.paletteGreen,
                    size: 18,
                  )
                else
                  Icon(
                    paymentIcon,
                    color: AppAppearance.paletteGreen,
                    size: 18,
                  ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    formattedAmount,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppAppearance.paletteGreen,
                      fontSize: AppAppearance.fontSizeHeading,
                      fontWeight: AppAppearance.fontWeightExtraBold,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDirectionPanel({
    required RideRadarDirectionState state,
    required double? relativeBearing,
    required double? distanceMeters,
    required bool positionIsFresh,
    required bool targetAligned,
  }) {
    if (!_locationServicesEnabled) {
      return _buildMessageCard(
        icon: Icons.location_disabled_outlined,
        title: 'Ative a localização do aparelho para mostrar sua posição.',
        actionLabel: 'Abrir localização',
        onAction: () => unawaited(_retryLocation()),
      );
    }
    if (_locationPermission == LocationPermission.denied ||
        _locationPermission == LocationPermission.deniedForever) {
      return _buildMessageCard(
        icon: Icons.location_off_outlined,
        title: 'Permita a localização para localizar $_targetArticle.',
        actionLabel: _locationPermission == LocationPermission.deniedForever
            ? 'Abrir configurações'
            : 'Permitir localização',
        onAction: () => unawaited(_retryLocation()),
      );
    }
    if (_locationError != null && _passengerPosition == null) {
      return _buildMessageCard(
        icon: Icons.gps_not_fixed_rounded,
        title: _locationError!,
        actionLabel: 'Tentar novamente',
        onAction: () => unawaited(_retryLocation()),
      );
    }

    switch (state) {
      case RideRadarDirectionState.waitingForDriverLocation:
        return _RadarLoadingCard(
          message: 'Aguardando a posição ao vivo $_targetLocationPhrase…',
        );
      case RideRadarDirectionState.staleDriverLocation:
        return _buildMessageCard(
          icon: Icons.location_searching_rounded,
          title: 'A posição $_targetLocationPhrase está desatualizada.',
          detail: 'O marcador voltará à câmera quando chegar uma posição nova.',
        );
      case RideRadarDirectionState.waitingForPassengerLocation:
        return _RadarLoadingCard(
          message: _locationLoading
              ? 'Obtendo sua localização…'
              : 'Aguardando um sinal de GPS atual…',
        );
      case RideRadarDirectionState.tooCloseToDriver:
        return _buildMessageCard(
          icon: Icons.near_me_rounded,
          title: distanceMeters == null
              ? 'Você está perto de $_targetArticle.'
              : '$_targetCapitalized a aproximadamente ${formatRideRadarDistance(distanceMeters)}.',
          detail:
              'A precisão do GPS não indica com segurança o lado exato. $_targetConfirmDetails',
        );
      case RideRadarDirectionState.compassUnavailable:
        if (_compassAvailable == null && _compassError == null) {
          return const _RadarLoadingCard(message: 'Calibrando a bússola…');
        }
        return _buildMessageCard(
          icon: Icons.explore_off_outlined,
          title:
              _compassError ??
              (_compassAvailable == true
                  ? 'Aguardando uma leitura válida da bússola.'
                  : 'Bússola indisponível neste aparelho.'),
          detail: _compassGuidance(distanceMeters),
          actionLabel: 'Tentar bússola novamente',
          onAction: () => unawaited(_startCompassUpdates()),
        );
      case RideRadarDirectionState.ready:
        if (relativeBearing == null || distanceMeters == null) {
          return _RadarLoadingCard(
            message: 'Calculando a direção para $_targetArticle…',
          );
        }
        final lowGpsAccuracy =
            _passengerPosition != null && _passengerPosition!.accuracy > 30;
        final lowCompassAccuracy =
            _compassAccuracy != null && _compassAccuracy! > 25;
        final alignmentMessage = targetAligned
            ? _targetAlignedTitle
            : relativeBearing > 0
            ? 'Gire para a direita para encontrar $_targetArticle'
            : 'Gire para a esquerda para encontrar $_targetArticle';
        final accuracyMessage = !positionIsFresh
            ? 'Sua localização precisa ser atualizada para orientar a câmera.'
            : lowGpsAccuracy || lowCompassAccuracy
            ? 'Precisão baixa. A direção é aproximada; ${_targetConfirmDetails.toLowerCase()}'
            : _compassAccuracy == null
            ? 'Bússola calibrando. $_targetConfirmDetails'
            : 'Bússola ±${_compassAccuracy!.round()}° · GPS ±${_passengerPosition!.accuracy.round()} m';
        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppAppearance.surface,
            borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
            border: Border.all(color: AppAppearance.appearanceColorFFDCE5F4),
          ),
          child: Row(
            children: [
              Icon(
                targetAligned
                    ? Icons.check_circle_rounded
                    : relativeBearing > 0
                    ? Icons.turn_right_rounded
                    : Icons.turn_left_rounded,
                color: targetAligned
                    ? AppAppearance.paletteGreen
                    : BrandColors.primary,
                size: 32,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      targetAligned
                          ? '$_targetCapitalized a ${formatRideRadarDistance(distanceMeters)}'
                          : alignmentMessage,
                      style: const TextStyle(
                        color: AppAppearance.ink,
                        fontSize: AppAppearance.fontSizeBodyLarge,
                        fontWeight: AppAppearance.fontWeightExtraBold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      targetAligned
                          ? 'A mira destacou a posição de $_targetArticle.'
                          : '${formatRideRadarDistance(distanceMeters)} · $accuracyMessage',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppAppearance.muted,
                        fontSize: AppAppearance.fontSizeCaption,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
    }
  }

  Widget _buildMessageCard({
    required IconData icon,
    required String title,
    String? detail,
    String? actionLabel,
    VoidCallback? onAction,
  }) => Container(
    padding: const EdgeInsets.all(12),
    width: double.infinity,
    decoration: BoxDecoration(
      color: AppAppearance.surface,
      borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
      border: Border.all(color: AppAppearance.appearanceColorFFDCE5F4),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: BrandColors.primary, size: 30),
        const SizedBox(height: 6),
        Text(
          title,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: AppAppearance.ink,
            fontSize: AppAppearance.fontSizeBodyLarge,
            fontWeight: AppAppearance.fontWeightExtraBold,
          ),
        ),
        if (detail != null) ...[
          const SizedBox(height: 8),
          Text(
            detail,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: AppAppearance.muted,
              fontSize: AppAppearance.fontSizeCaption,
            ),
          ),
        ],
        if (actionLabel != null && onAction != null) ...[
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: onAction,
            style: AppAppearance.outlinedButtonStyle(
              foregroundColor: AppAppearance.ink,
              side: const BorderSide(color: BrandColors.primary),
              minimumSize: const Size.fromHeight(48),
            ),
            child: Text(actionLabel),
          ),
        ],
      ],
    ),
  );

  Widget _buildRideUnavailable(
    ServiceRequest? request, {
    required bool loading,
  }) {
    final tracking = _deliveryTracking;
    final noTargetData = widget.isStoreDelivery
        ? tracking == null
        : request == null;
    final message = loading
        ? widget.isStoreDelivery
              ? 'Carregando os dados do pedido…'
              : 'Carregando os dados da viagem…'
        : _rideError ??
              (widget.isStoreDelivery
                  ? tracking == null
                        ? 'Não foi possível carregar os dados deste pedido.'
                        : 'O radar do entregador fica disponível enquanto o pedido está em entrega.'
                  : request == null
                  ? 'Não foi possível carregar os dados desta viagem.'
                  : 'O motorista não está aguardando no embarque agora.');
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (loading)
              const CircularProgressIndicator(color: BrandColors.primary)
            else
              const Icon(
                Icons.info_outline_rounded,
                color: AppAppearance.ink,
                size: 40,
              ),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppAppearance.ink,
                fontSize: AppAppearance.fontSizeBodyLarge,
              ),
            ),
            if (!loading && noTargetData) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => unawaited(_refreshRide()),
                style: AppAppearance.outlinedButtonStyle(
                  foregroundColor: AppAppearance.ink,
                  side: const BorderSide(color: BrandColors.primary),
                  minimumSize: const Size(160, 48),
                ),
                child: const Text('Tentar novamente'),
              ),
            ],
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => context.pop(),
              child: const Text(
                'Voltar para a viagem',
                style: TextStyle(color: BrandColors.primary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RadarLoadingCard extends StatelessWidget {
  const _RadarLoadingCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppAppearance.surface,
      borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
      border: Border.all(color: AppAppearance.appearanceColorFFDCE5F4),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2.5,
            color: BrandColors.primary,
          ),
        ),
        const SizedBox(width: 14),
        Flexible(
          child: Text(
            message,
            style: const TextStyle(
              color: AppAppearance.ink,
              fontSize: AppAppearance.fontSizeBody,
            ),
          ),
        ),
      ],
    ),
  );
}
