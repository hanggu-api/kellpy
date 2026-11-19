import 'dart:async';

import 'package:flutter/material.dart';

import 'package:flowai/theme/app_appearance.dart';
import '../../services/ride_safety_service.dart';
import '../../theme/brand_theme.dart';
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
      setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
      if (_error!.contains('expirado') || _error!.contains('inválido')) {
        _poll?.cancel();
      }
    }
  }

  List<Marker> _markers() {
    final markers = <Marker>[];
    final origin = _location('originLat', 'originLng');
    final destination = _location('destLat', 'destLng');
    if (origin != null) {
      markers.add(homeMapPickupPin(point: origin, semanticLabel: 'Origem'));
    }
    if (destination != null) {
      markers.add(
        homeMapDropoffPin(point: destination, semanticLabel: 'Destino'),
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
    return markers;
  }

  List<MapboxVehicleMarker> _vehicleMarkers() {
    final driver = _ride?['driver'];
    if (driver is! Map) return const [];
    final driverLat = driver['currentLat'];
    final driverLng = driver['currentLng'];
    if (driverLat is num && driverLng is num) {
      final vehicleType = driver['vehicleType']?.toString();
      return [
        homeMapVehicleMarker(
          id: 'public-ride-driver',
          point: LatLng(driverLat.toDouble(), driverLng.toDouble()),
          vehicleType: vehicleType,
          title: vehicleType,
        ),
      ];
    }
    return const [];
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
    final driver = ride?['driver'];
    final finished =
        ride?['status'] == 'COMPLETED' || ride?['status'] == 'CANCELLED';
    final statusLabel = finished
        ? (ride?['status'] == 'COMPLETED'
              ? 'Viagem concluída'
              : 'Viagem cancelada')
        : _statusLabel(ride?['status'] as String?);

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
                    vehicleMarkers: _vehicleMarkers(),
                    routePoints: _routePoints(),
                    routeColor: BrandColors.primary,
                    routeStrokeWidth: 5,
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
                            if (driver is Map && !finished) ...[
                              const SizedBox(height: AppAppearance.layoutSize8),
                              Text(
                                '${driver['vehicleModel'] ?? 'Veículo'} · ${driver['vehicleColor'] ?? ''} · ${driver['vehiclePlate'] ?? ''}',
                              ),
                            ],
                            if (_error != null && !finished) ...[
                              const SizedBox(height: AppAppearance.layoutSize8),
                              Text(
                                _error!,
                                style: const TextStyle(
                                  color: AppAppearance.paletteRed,
                                ),
                              ),
                            ],
                            if (!finished) ...[
                              const SizedBox(height: AppAppearance.layoutSize8),
                              const Text(
                                'Localização atualizada automaticamente.',
                              ),
                            ],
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
