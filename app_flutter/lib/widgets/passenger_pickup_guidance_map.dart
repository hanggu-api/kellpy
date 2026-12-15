import 'dart:async';

import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';

import '../services/gps_tracking_service.dart';
import '../services/maps_service.dart';
import '../theme/app_appearance.dart';
import '../utils/geo_distance.dart';
import 'osm_map.dart';

class PassengerPickupGuidanceMap extends StatefulWidget {
  const PassengerPickupGuidanceMap({
    super.key,
    required this.pickupLat,
    required this.pickupLng,
    required this.pickupAddress,
    required this.mapsService,
    this.isActive = true,
  });

  final double pickupLat;
  final double pickupLng;
  final String pickupAddress;
  final MapsService mapsService;
  final bool isActive;

  @override
  State<PassengerPickupGuidanceMap> createState() =>
      _PassengerPickupGuidanceMapState();
}

class _PassengerPickupGuidanceMapState extends State<PassengerPickupGuidanceMap>
    with WidgetsBindingObserver {
  static const _locationSettings = LocationSettings(
    accuracy: LocationAccuracy.high,
    distanceFilter: 10,
  );
  static const _maximumUsableAccuracyMeters = 50.0;
  static const _routeRefreshDistanceMeters = 50.0;
  static const _routeRefreshInterval = Duration(seconds: 30);

  final MapController _mapController = MapController();
  StreamSubscription<Position>? _positionSubscription;
  Position? _passengerPosition;
  List<LatLng> _walkingRoute = const [];
  List<LatLng> _fitPoints = const [];
  LatLng? _lastRouteOrigin;
  DateTime? _lastRouteRequestedAt;
  String? _locationMessage;
  String? _routeMessage;
  int _routeGeneration = 0;
  bool _locationLoading = false;
  bool _routeLoading = false;
  bool _locationServicesDisabled = false;
  bool _permissionDeniedForever = false;
  bool _trackingRequested = false;
  bool _locationStarting = false;
  bool _mapUserInteracted = false;
  bool _appResumed = true;

  LatLng get _pickupPoint => LatLng(widget.pickupLat, widget.pickupLng);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _fitPoints = [_pickupPoint];
  }

  @override
  void didUpdateWidget(covariant PassengerPickupGuidanceMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.pickupLat != oldWidget.pickupLat ||
        widget.pickupLng != oldWidget.pickupLng) {
      _walkingRoute = const [];
      _lastRouteOrigin = null;
      _lastRouteRequestedAt = null;
      _fitPoints = [_pickupPoint];
      final position = _passengerPosition;
      if (position != null) {
        unawaited(_loadWalkingRoute(position, force: true));
      }
    }
    if (widget.isActive != oldWidget.isActive) {
      if (widget.isActive && _trackingRequested) {
        unawaited(_startLocationUpdates(requestPermission: false));
      } else if (!widget.isActive) {
        _routeGeneration++;
        unawaited(_stopLocationUpdates());
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _appResumed = true;
      if (widget.isActive && _trackingRequested) {
        unawaited(_startLocationUpdates(requestPermission: false));
      }
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _appResumed = false;
      _routeGeneration++;
      unawaited(_stopLocationUpdates());
    }
  }

  Future<void> _startLocationUpdates({required bool requestPermission}) async {
    if (!widget.isActive ||
        !_appResumed ||
        _locationStarting ||
        _positionSubscription != null) {
      return;
    }
    _locationStarting = true;
    if (mounted) {
      setState(() {
        _locationLoading = true;
        _locationMessage = null;
        _locationServicesDisabled = false;
        _permissionDeniedForever = false;
      });
    }

    try {
      final gpsService = GpsTrackingService.shared;
      final servicesEnabled = await gpsService.isLocationServiceEnabled();
      if (!mounted || !widget.isActive) return;
      if (!servicesEnabled) {
        setState(() {
          _locationServicesDisabled = true;
          _locationLoading = false;
          _locationMessage =
              'Ative a localização do aparelho para ver o trajeto.';
        });
        return;
      }

      var permission = await gpsService.checkPermission();
      if (permission == LocationPermission.denied && requestPermission) {
        permission = await gpsService.requestPermission();
      }
      if (!mounted || !widget.isActive) return;
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        _trackingRequested =
            permission == LocationPermission.deniedForever &&
            (_trackingRequested || requestPermission);
        setState(() {
          _permissionDeniedForever =
              permission == LocationPermission.deniedForever;
          _locationLoading = false;
          _locationMessage = _permissionDeniedForever
              ? 'Permita a localização nas configurações para ver a rota a pé.'
              : 'Permita sua localização para ver a rota a pé até o embarque.';
        });
        return;
      }

      _trackingRequested = true;
      if (!_appResumed) {
        setState(() => _locationLoading = false);
        return;
      }
      _positionSubscription = gpsService
          .watch(settings: _locationSettings)
          .listen(
            _handlePosition,
            onError: (Object error, StackTrace stackTrace) {
              debugPrint(
                'Falha na localização do passageiro: $error\n$stackTrace',
              );
              if (!mounted) return;
              setState(() {
                _locationLoading = false;
                _locationMessage =
                    'Não foi possível atualizar sua localização.';
              });
            },
          );
      final position = await gpsService
          .getCurrentPosition(settings: _locationSettings)
          .timeout(const Duration(seconds: 15));
      _handlePosition(position);
    } on TimeoutException {
      if (!mounted) return;
      setState(() {
        _locationLoading = false;
        _locationMessage = 'Aguardando uma localização GPS mais precisa.';
      });
    } catch (error, stackTrace) {
      debugPrint(
        'Falha ao iniciar a localização do passageiro: $error\n$stackTrace',
      );
      if (!mounted) return;
      setState(() {
        _locationLoading = false;
        _locationMessage = 'Não foi possível obter sua localização.';
      });
    } finally {
      _locationStarting = false;
    }
  }

  void _handlePosition(Position position) {
    if (!mounted ||
        !widget.isActive ||
        !_appResumed ||
        !_trackingRequested ||
        !position.latitude.isFinite ||
        !position.longitude.isFinite ||
        !position.accuracy.isFinite ||
        position.accuracy < 0 ||
        position.latitude.abs() > 90 ||
        position.longitude.abs() > 180) {
      return;
    }
    setState(() {
      _passengerPosition = position;
      _locationLoading = false;
      _locationMessage = null;
    });
    unawaited(_loadWalkingRoute(position));
  }

  Future<void> _loadWalkingRoute(
    Position position, {
    bool force = false,
  }) async {
    if (!widget.isActive || !_appResumed || !_trackingRequested) return;
    final passengerPoint = LatLng(position.latitude, position.longitude);
    final age = DateTime.now().difference(position.timestamp);
    if (position.accuracy > _maximumUsableAccuracyMeters ||
        age > const Duration(minutes: 1) ||
        age < const Duration(minutes: -1)) {
      if (mounted) {
        _routeGeneration++;
        setState(() {
          _walkingRoute = const [];
          _routeMessage =
              'Aguardando uma localização mais precisa para calcular o trajeto.';
          _routeLoading = false;
        });
      }
      return;
    }

    final distanceToPickup = distanceBetweenMeters(
      passengerPoint,
      _pickupPoint,
    );
    if (distanceToPickup <= 20) {
      _routeGeneration++;
      setState(() {
        _walkingRoute = const [];
        _fitPoints = [passengerPoint, _pickupPoint];
        _routeMessage = null;
        _routeLoading = false;
      });
      return;
    }

    final now = DateTime.now();
    final movedEnough =
        _lastRouteOrigin == null ||
        distanceBetweenMeters(_lastRouteOrigin!, passengerPoint) >=
            _routeRefreshDistanceMeters;
    final waitedLongEnough =
        _lastRouteRequestedAt == null ||
        now.difference(_lastRouteRequestedAt!) >= _routeRefreshInterval;
    if (!force && !movedEnough && !waitedLongEnough) return;

    _lastRouteOrigin = passengerPoint;
    _lastRouteRequestedAt = now;
    final generation = ++_routeGeneration;
    setState(() {
      _routeLoading = true;
      _routeMessage = null;
    });
    final route = await widget.mapsService.getRoute(
      originLat: passengerPoint.latitude,
      originLng: passengerPoint.longitude,
      destLat: widget.pickupLat,
      destLng: widget.pickupLng,
      profile: MapRouteProfile.walking,
    );
    if (!mounted || generation != _routeGeneration) return;
    final points = route
        .map((point) => LatLng(point.lat, point.lng))
        .toList(growable: false);
    setState(() {
      _walkingRoute = points.length >= 2 ? points : const [];
      _fitPoints = points.length >= 2 ? points : [passengerPoint, _pickupPoint];
      _routeLoading = false;
      _routeMessage = points.length >= 2
          ? null
          : 'Rota a pé indisponível. O embarque confirmado continua marcado.';
    });
  }

  Future<void> _stopLocationUpdates() async {
    final subscription = _positionSubscription;
    _positionSubscription = null;
    await subscription?.cancel();
  }

  Future<void> _stopSharingLocation() async {
    _trackingRequested = false;
    _routeGeneration++;
    await _stopLocationUpdates();
    if (!mounted) return;
    setState(() {
      _passengerPosition = null;
      _walkingRoute = const [];
      _fitPoints = [_pickupPoint];
      _lastRouteOrigin = null;
      _lastRouteRequestedAt = null;
      _routeLoading = false;
      _routeMessage = null;
      _locationMessage = null;
    });
  }

  Future<void> _openLocationSettings() async {
    final opened = _locationServicesDisabled
        ? await Geolocator.openLocationSettings()
        : await Geolocator.openAppSettings();
    if (!opened && mounted) {
      setState(() {
        _locationMessage =
            'Não foi possível abrir as configurações do aparelho.';
      });
    }
  }

  String _guidanceMessage() {
    final position = _passengerPosition;
    if (position == null) {
      return _locationMessage ??
          'Ative sua localização para ver como voltar ao ponto combinado.';
    }
    if (position.accuracy > _maximumUsableAccuracyMeters) {
      return 'O sinal de GPS está impreciso; aguarde alguns instantes.';
    }
    final distance = distanceBetweenMeters(
      LatLng(position.latitude, position.longitude),
      _pickupPoint,
    );
    if (distance <= 20) return 'Você está no ponto de embarque confirmado.';
    if (_routeLoading) return 'Calculando a rota a pé até o embarque...';
    if (_routeMessage != null) return _routeMessage!;
    return 'Você está a ${formatDistanceMeters(distance)} do ponto combinado.';
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_positionSubscription?.cancel());
    _mapController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final position = _passengerPosition;
    final pickupAddress = widget.pickupAddress.trim();
    return Container(
      padding: const EdgeInsets.all(AppAppearance.spacing14),
      decoration: BoxDecoration(
        color: AppAppearance.surface,
        borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
        border: Border.all(color: AppAppearance.appearanceColorFFDCE5F4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'VOLTE AO EMBARQUE COMBINADO',
            style: TextStyle(
              color: AppAppearance.ink,
              fontSize: AppAppearance.fontSizeCaptionSmall,
              fontWeight: AppAppearance.fontWeightExtraBold,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            pickupAddress.isEmpty ? 'Ponto confirmado no mapa' : pickupAddress,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: AppAppearance.ink,
              fontSize: AppAppearance.fontSizeBodyCompact,
              fontWeight: AppAppearance.fontWeightSemiBold,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Este ponto não muda quando você se desloca; siga o mapa para voltar até ele.',
            style: TextStyle(
              color: AppAppearance.muted,
              fontSize: AppAppearance.fontSizeCaption,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Para calcular e atualizar a rota, sua posição e este ponto são enviados ao serviço de rotas (Cloudflare/Mapbox) enquanto ela estiver ativa. O motorista não vê sua posição; toque em “Parar de compartilhar localização” para interromper novas atualizações.',
            style: TextStyle(
              color: AppAppearance.muted,
              fontSize: AppAppearance.fontSizeCaption,
            ),
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
            child: SizedBox(
              height: 190,
              child: Stack(
                children: [
                  Positioned.fill(
                    child: OsmMap(
                      controller: _mapController,
                      initialCenter: _pickupPoint,
                      initialZoom: 16,
                      fitPoints: _mapUserInteracted ? const [] : _fitPoints,
                      fitPadding: const EdgeInsets.all(32),
                      fitMaxZoom: 18,
                      routePoints: _walkingRoute,
                      routeColor: AppAppearance.mapToPassengerRouteColor,
                      pitch: 0,
                      myLocationEnabled: position != null,
                      myLocation: position == null
                          ? null
                          : LatLng(position.latitude, position.longitude),
                      markers: [
                        homeMapOriginCard(
                          point: _pickupPoint,
                          semanticLabel: 'Ponto de embarque confirmado',
                        ),
                      ],
                      onUserInteraction: () {
                        if (!_mapUserInteracted) {
                          setState(() => _mapUserInteracted = true);
                        }
                      },
                    ),
                  ),
                  if (_mapUserInteracted)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: IconButton.filled(
                        tooltip: 'Enquadrar novamente a rota',
                        constraints: const BoxConstraints.tightFor(
                          width: 48,
                          height: 48,
                        ),
                        onPressed: () {
                          setState(() => _mapUserInteracted = false);
                        },
                        icon: const Icon(Icons.my_location_rounded),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_locationLoading || _routeLoading)
                const Padding(
                  padding: EdgeInsets.only(right: 8, top: 2),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else
                const Padding(
                  padding: EdgeInsets.only(right: 8, top: 1),
                  child: Icon(
                    Icons.directions_walk_rounded,
                    size: 18,
                    color: AppAppearance.mapToPassengerRouteColor,
                  ),
                ),
              Expanded(
                child: Text(
                  _guidanceMessage(),
                  style: const TextStyle(
                    color: AppAppearance.ink,
                    fontSize: AppAppearance.fontSizeCaption,
                    fontWeight: AppAppearance.fontWeightSemiBold,
                  ),
                ),
              ),
            ],
          ),
          if (position == null && !_locationLoading) ...[
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _locationServicesDisabled || _permissionDeniedForever
                    ? _openLocationSettings
                    : () => _startLocationUpdates(requestPermission: true),
                icon: Icon(
                  _locationServicesDisabled || _permissionDeniedForever
                      ? Icons.settings_rounded
                      : Icons.my_location_rounded,
                ),
                label: Text(
                  _locationServicesDisabled || _permissionDeniedForever
                      ? 'Abrir configurações de localização'
                      : 'Concordar e ativar rota a pé',
                ),
                style: AppAppearance.outlinedButtonStyle(
                  foregroundColor: AppAppearance.ink,
                  minimumSize: const Size.fromHeight(48),
                ),
              ),
            ),
          ],
          if (_routeMessage != null && !_routeLoading && position != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => _loadWalkingRoute(position, force: true),
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Tentar rota novamente'),
              ),
            ),
          ],
          if (position != null) ...[
            const SizedBox(height: 4),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: _stopSharingLocation,
                icon: const Icon(Icons.location_off_rounded),
                label: const Text('Parar de compartilhar localização'),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
