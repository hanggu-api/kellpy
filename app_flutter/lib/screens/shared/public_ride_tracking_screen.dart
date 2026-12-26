import 'dart:async';

import 'package:flutter/material.dart';

import 'package:flowai/theme/app_appearance.dart';
import '../../services/ride_safety_service.dart';
import '../../theme/brand_theme.dart';
import '../../utils/geo_distance.dart';
import '../../utils/ride_time_estimate.dart';
import '../../widgets/osm_map.dart';

class PublicRideTrackingScreen extends StatefulWidget {
  const PublicRideTrackingScreen({super.key, required this.token});

  final String token;

  @override
  State<PublicRideTrackingScreen> createState() =>
      _PublicRideTrackingScreenState();
}

class _PublicRideTrackingScreenState extends State<PublicRideTrackingScreen> {
  final MapController _mapController = MapController();
  Map<String, dynamic>? _ride;
  Timer? _poll;
  String? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _refresh();
    _poll = Timer.periodic(const Duration(seconds: 15), (_) => _refresh());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _mapController.dispose();
    super.dispose();
  }

  LatLng? _location(String latKey, String lngKey) {
    final lat = _ride?[latKey];
    final lng = _ride?[lngKey];
    if (lat is! num || lng is! num) return null;
    return LatLng(lat.toDouble(), lng.toDouble());
  }

  LatLng? _driverLocation() {
    final location = _ride?['currentLocation'];
    if (location is! Map) return null;
    final lat = location['lat'];
    final lng = location['lng'];
    if (lat is! num || lng is! num) return null;
    return LatLng(lat.toDouble(), lng.toDouble());
  }

  LatLng? _etaTarget() {
    final status = _ride?['status'];
    if (status == 'IN_PROGRESS') {
      final stops = _ride?['stops'];
      if (stops is List) {
        for (final stop in stops) {
          if (stop is! Map || stop['completed'] == true) continue;
          final lat = stop['lat'];
          final lng = stop['lng'];
          if (lat is num && lng is num) {
            return LatLng(lat.toDouble(), lng.toDouble());
          }
        }
      }
      return _location('destLat', 'destLng');
    }
    if (status == 'ARRIVED') return null;
    return _location('originLat', 'originLng');
  }

  int? _estimatedArrivalMinutes() {
    final driver = _driverLocation();
    final target = _etaTarget();
    if (driver == null || target == null) return null;
    return estimateRideLegMinutes(distanceBetweenMeters(driver, target) / 1000);
  }

  Future<void> _refresh() async {
    try {
      final ride = await RideSafetyService.loadPublicTracking(widget.token);
      if (!mounted) return;
      setState(() {
        _ride = ride;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      final message = error.toString().replaceFirst('Exception: ', '');
      final unavailable = message.contains('inválido ou expirado');
      setState(() {
        _error = message;
        if (unavailable) _ride = null;
        _loading = false;
      });
      if (unavailable) _poll?.cancel();
    }
  }

  List<Marker> _markers() {
    final markers = <Marker>[];
    final origin = _location('originLat', 'originLng');
    final destination = _location('destLat', 'destLng');
    if (origin != null) {
      markers.add(homeMapOriginCard(point: origin, semanticLabel: 'Origem'));
    }
    if (destination != null) {
      markers.add(
        homeMapDestinationCard(point: destination, semanticLabel: 'Destino'),
      );
    }
    final stops = _ride?['stops'];
    if (stops is List) {
      for (final rawStop in stops) {
        if (rawStop is! Map) continue;
        final lat = rawStop['lat'];
        final lng = rawStop['lng'];
        if (lat is! num || lng is! num) continue;
        markers.add(
          homeMapPin(
            point: LatLng(lat.toDouble(), lng.toDouble()),
            semanticLabel: 'Parada',
          ),
        );
      }
    }
    final currentLocation = _driverLocation();
    if (currentLocation != null) {
      markers.add(
        homeMapPin(point: currentLocation, semanticLabel: 'Localização atual'),
      );
    }
    return markers;
  }

  List<LatLng> _routePoints() {
    final points = <LatLng>[];
    final origin = _location('originLat', 'originLng');
    final destination = _location('destLat', 'destLng');
    if (origin != null) points.add(origin);
    final stops = _ride?['stops'];
    if (stops is List) {
      for (final rawStop in stops) {
        if (rawStop is! Map) continue;
        final lat = rawStop['lat'];
        final lng = rawStop['lng'];
        if (lat is num && lng is num) {
          points.add(LatLng(lat.toDouble(), lng.toDouble()));
        }
      }
    }
    if (destination != null) points.add(destination);
    return points;
  }

  @override
  Widget build(BuildContext context) {
    final ride = _ride;
    final center =
        _location('originLat', 'originLng') ?? const LatLng(-23.5505, -46.6333);
    final statusLabel = _statusLabel(ride?['status'] as String?);
    final etaMinutes = _estimatedArrivalMinutes();

    return Scaffold(
      appBar: AppBar(title: const Text('Viagem compartilhada')),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null && ride == null
          ? Center(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing24,
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing24,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.link_off_rounded,
                      size: AppAppearance.layoutSize48,
                    ),
                    const SizedBox(height: AppAppearance.layoutSize12),
                    Text(_error!, textAlign: TextAlign.center),
                    const SizedBox(height: AppAppearance.layoutSize16),
                    FilledButton.icon(
                      onPressed: _refresh,
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Tentar novamente'),
                    ),
                  ],
                ),
              ),
            )
          : Column(
              children: [
                Expanded(
                  child: OsmMap(
                    controller: _mapController,
                    initialCenter: center,
                    initialZoom: homeMapZoom,
                    fitPoints: _routePoints(),
                    markers: _markers(),
                    routePoints: _routePoints(),
                    routeColor: AppAppearance.mapPassengerTripRouteColor,
                  ),
                ),
                SafeArea(
                  top: false,
                  child: Padding(
                    padding: const EdgeInsets.all(AppAppearance.spacing16),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(AppAppearance.spacing16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              statusLabel,
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(
                                    fontWeight: AppAppearance.fontWeightBold,
                                  ),
                            ),
                            if (etaMinutes != null) ...[
                              const SizedBox(height: AppAppearance.layoutSize8),
                              Text(
                                'Previsão aproximada: cerca de $etaMinutes min',
                              ),
                            ],
                            if (_error != null) ...[
                              const SizedBox(height: AppAppearance.layoutSize8),
                              Text(
                                _error!,
                                style: const TextStyle(
                                  color: AppAppearance.paletteRed,
                                ),
                              ),
                            ],
                            const SizedBox(height: AppAppearance.layoutSize8),
                            const Text(
                              'Localização atualizada automaticamente.',
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  String _statusLabel(String? status) => switch (status) {
    'PENDING' || 'OFFERED' => 'Procurando motorista',
    'ACCEPTED' || 'MISSED_PICKUP' => 'Motorista a caminho',
    'ARRIVED' => 'Motorista chegou',
    'IN_PROGRESS' => 'Viagem em andamento',
    _ => 'Acompanhamento da viagem',
  };
}
