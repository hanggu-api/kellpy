import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../constants/api_config.dart';
import '../services/offline_tile_cache.dart';
import '../theme/app_appearance.dart';
import 'app_ui/app_button.dart';
import 'mapbox_map_widget_types.dart';
import 'remote_asset_image.dart';

export 'package:flutter_map/flutter_map.dart'
    show MapController, Marker, Polyline;
export 'package:latlong2/latlong.dart' show LatLng;
export 'mapbox_map_widget_types.dart'
    show MapboxMarker, MapboxRouteLine, MapboxVehicleMarker;

/// Enquadra todos os pontos importantes sem deixar origem ou destino fora da
/// viewport. O try/catch cobre a primeira montagem, quando o mapa ainda não
/// recebeu dimensões do layout.
void fitMapToPoints(
  MapController controller,
  Iterable<LatLng> points, {
  EdgeInsets padding = const EdgeInsets.all(AppAppearance.spacing56),
  double maxZoom = 16,
}) {
  final visiblePoints = points.toList(growable: false);
  if (visiblePoints.length < 2) return;
  WidgetsBinding.instance.addPostFrameCallback((_) {
    // O callback de frame pode ser executado antes de todos os descendentes
    // terminarem o layout. Aguarde o próximo ciclo para que o MapInteractive-
    // Viewer não receba setState durante o build.
    Future<void>.delayed(Duration.zero, () {
      try {
        controller.fitCamera(
          CameraFit.bounds(
            bounds: LatLngBounds.fromPoints(visiblePoints),
            padding: padding,
            maxZoom: maxZoom,
          ),
        );
      } catch (_) {
        // O mapa pode ainda estar montando ou ter sido desmontado.
      }
    });
  });
}

/// Mapa raster via `flutter_map`, com tiles Mapbox ou Carto.
class OsmMap extends StatefulWidget {
  final MapController controller;
  final LatLng initialCenter;
  final double initialZoom;
  final List<Marker> markers;
  final List<MapboxVehicleMarker> vehicleMarkers;
  final List<LatLng> routePoints;
  final Color routeColor;
  final Color? routeEndColor;
  final double routeStrokeWidth;
  final void Function(LatLng point)? onTap;
  final bool myLocationEnabled;
  final LatLng? myLocation;
  final double? myLocationHeading;
  final LatLng? cameraFollowPosition;
  final double? cameraFollowHeading;
  final double cameraFollowZoom;
  final List<Polyline> extraPolylines;
  final VoidCallback? onUserInteraction;
  final ValueChanged<LatLng>? onCenterChanged;

  /// Inclinação da câmera em graus (0 = visão de cima / 2D).
  ///
  /// O `flutter_map` não tem pitch nativo (só rotação), então a inclinação é
  /// aplicada como projeção em perspectiva sobre a viewport — a borda
  /// superior (horizonte) encolhe e a inferior (primeiro plano) cresce,
  /// dando a leitura 3D de navegação. [_MapPitchView] compensa a projeção com
  /// escala/deslocamento para o mapa continuar cobrindo toda a área.
  final double pitch;

  const OsmMap({
    super.key,
    required this.controller,
    required this.initialCenter,
    this.initialZoom = 15,
    this.markers = const [],
    this.vehicleMarkers = const [],
    this.routePoints = const [],
    this.extraPolylines = const [],
    this.routeColor = AppAppearance.origem,
    this.routeEndColor,
    this.routeStrokeWidth = AppAppearance.mapRouteWidth,
    this.onTap,
    this.myLocationEnabled = false,
    this.myLocation,
    this.myLocationHeading,
    this.cameraFollowPosition,
    this.cameraFollowHeading,
    this.cameraFollowZoom = 15.5,
    this.pitch = 0.0,
    this.onUserInteraction,
    this.onCenterChanged,
  });

  @override
  State<OsmMap> createState() => _OsmMapState();
}

class MapPitchToggle extends StatelessWidget {
  const MapPitchToggle({super.key, required this.is3D, required this.onToggle});

  final bool is3D;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final foreground = is3D ? AppAppearance.paletteWhite : AppAppearance.ink;
    final background = is3D ? AppAppearance.ink : AppAppearance.paletteWhite;
    final semanticLabel = is3D
        ? 'Visão 3D ativa. Toque para mudar para 2D.'
        : 'Visão 2D ativa. Toque para mudar para 3D.';

    return Tooltip(
      message: is3D ? 'Alternar para o mapa 2D' : 'Ativar o mapa 3D',
      child: Semantics(
        key: const Key('map-pitch-toggle-semantics'),
        button: true,
        toggled: is3D,
        label: semanticLabel,
        child: Material(
          color: background,
          elevation: AppAppearance.layoutSize4,
          borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
          child: InkWell(
            key: const Key('map-pitch-toggle'),
            onTap: onToggle,
            borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
            child: SizedBox(
              width: AppAppearance.layoutSize56,
              height: AppAppearance.layoutSize56,
              child: Center(
                child: AppButtonContent(
                  leading: Icon(
                    Icons.threed_rotation,
                    color: foreground,
                    size: AppAppearance.layoutSize22,
                  ),
                  label: Text(
                    is3D ? '3D' : '2D',
                    style: TextStyle(
                      color: foreground,
                      fontSize: AppAppearance.fontSizeCaption,
                      fontWeight: AppAppearance.fontWeightBlack,
                    ),
                  ),
                  gap: AppAppearance.spacing4,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OsmMapState extends State<OsmMap> with SingleTickerProviderStateMixin {
  String _cacheDir = '';
  late final AnimationController _cameraFollowAnimation;
  LatLng? _cameraStartCenter;
  LatLng? _cameraTargetCenter;
  LatLng? _previousFollowPosition;
  double _cameraStartZoom = 15;
  double _cameraTargetZoom = 15;
  double _cameraStartRotation = 0;
  double _cameraRotationDelta = 0;
  int _cameraFollowGeneration = 0;

  // Keep options stable: flutter_map notifies its viewer when options change.
  late final MapOptions _mapOptions = MapOptions(
    initialCenter: widget.initialCenter,
    initialZoom: widget.initialZoom,
    maxZoom: 19,
    minZoom: 3,
    onTap: _handleTap,
    onPositionChanged: (camera, hasGesture) {
      if (hasGesture) {
        widget.onUserInteraction?.call();
        widget.onCenterChanged?.call(camera.center);
      }
    },
  );

  @override
  void initState() {
    super.initState();
    _cameraFollowAnimation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..addListener(_applyCameraFollow);
    _scheduleCameraFollow();
    _loadOfflineCache();
  }

  @override
  void didUpdateWidget(covariant OsmMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.cameraFollowPosition != oldWidget.cameraFollowPosition ||
        widget.cameraFollowHeading != oldWidget.cameraFollowHeading ||
        widget.cameraFollowZoom != oldWidget.cameraFollowZoom) {
      _scheduleCameraFollow();
    }
  }

  void _scheduleCameraFollow() {
    final generation = ++_cameraFollowGeneration;
    if (widget.cameraFollowPosition == null) {
      _cameraFollowAnimation.stop();
      return;
    }

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || generation != _cameraFollowGeneration) return;
      _startCameraFollow();
    });
  }

  void _startCameraFollow() {
    final targetCenter = widget.cameraFollowPosition;
    if (targetCenter == null) return;

    final camera = widget.controller.camera;
    final previousPosition = _previousFollowPosition;
    final distanceMeters = previousPosition == null
        ? 0
        : _VehiclePositionAnimation._distanceMeters(
            previousPosition,
            targetCenter,
          );
    final heading =
        widget.cameraFollowHeading ??
        (distanceMeters > 1
            ? _VehiclePositionAnimation._bearingBetween(
                previousPosition!,
                targetCenter,
              )
            : null);
    final targetRotation = heading == null
        ? camera.rotation
        : _normalizeSignedDegrees(-heading);

    _cameraStartCenter = camera.center;
    _cameraTargetCenter = targetCenter;
    _cameraStartZoom = camera.zoom;
    _cameraTargetZoom = widget.cameraFollowZoom;
    _cameraStartRotation = camera.rotation;
    _cameraRotationDelta = _shortestAngleDelta(camera.rotation, targetRotation);
    _previousFollowPosition = targetCenter;

    if (camera.center == targetCenter &&
        camera.zoom == widget.cameraFollowZoom &&
        _cameraRotationDelta.abs() < 0.01) {
      return;
    }
    _cameraFollowAnimation.forward(from: 0);
  }

  void _applyCameraFollow() {
    final start = _cameraStartCenter;
    final target = _cameraTargetCenter;
    if (!mounted || start == null || target == null) return;

    final progress = _cameraFollowAnimation.value;
    widget.controller.moveAndRotate(
      LatLng(
        start.latitude + (target.latitude - start.latitude) * progress,
        start.longitude + (target.longitude - start.longitude) * progress,
      ),
      _cameraStartZoom + (_cameraTargetZoom - _cameraStartZoom) * progress,
      _cameraStartRotation + _cameraRotationDelta * progress,
    );
  }

  static double _normalizeSignedDegrees(double degrees) =>
      ((degrees + 180) % 360 + 360) % 360 - 180;

  static double _shortestAngleDelta(double from, double to) =>
      ((to - from + 540) % 360) - 180;

  String get _tileStyleKey {
    final token = ApiConfig.mapboxPublicToken;
    final useMapbox = ApiConfig.hasMapboxToken && token.length > 30;
    return useMapbox ? AppAppearance.mapboxStyle : 'carto-voyager';
  }

  Future<void> _loadOfflineCache() async {
    await OfflineTileCache.preload(styleKey: _tileStyleKey);
    if (!mounted) return;
    final nextDir = OfflineTileCache.baseDir;
    if (nextDir != _cacheDir) {
      setState(() => _cacheDir = nextDir);
    }
  }

  void _handleTap(TapPosition _, LatLng point) {
    widget.onTap?.call(point);
  }

  @override
  void dispose() {
    _cameraFollowAnimation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final map = _buildMap();
    if (widget.pitch <= 0.5) return map;
    return _MapPitchView(pitch: widget.pitch, child: map);
  }

  Widget _buildMap() {
    final token = ApiConfig.mapboxPublicToken;
    final bool useMapbox = ApiConfig.hasMapboxToken && token.length > 30;
    final tileUrl = useMapbox
        ? AppAppearance.mapboxTilesUrl(token)
        : AppAppearance.mapFallbackTilesUrl;

    final baseDir = _cacheDir;

    final tileLayer = TileLayer(
      urlTemplate: tileUrl,
      tileProvider: OfflineAwareTileProvider(baseDir: baseDir),
      userAgentPackageName: 'com.flowai.app',
      maxZoom: 19,
    );
    final routeBorderColor = widget.routeColor == AppAppearance.origem
        ? AppAppearance.mapNoRouteBorderColor
        : AppAppearance.mapRouteBorderColor;
    final routeBorderWidth = widget.routeColor == AppAppearance.origem
        ? AppAppearance.mapNoRouteBorderWidth
        : (widget.routeStrokeWidth / 2.5).clamp(
            AppAppearance.mapRouteBorderWidth / 2,
            AppAppearance.mapRouteBorderWidth * 1.5,
          );
    final routePolylines = _routePolylines(
      routeBorderColor: routeBorderColor,
      routeBorderWidth: routeBorderWidth,
    );
    return FlutterMap(
      mapController: widget.controller,
      options: _mapOptions,
      children: [
        tileLayer,

        // ── Polylines extra (tracking) ──
        if (widget.extraPolylines.isNotEmpty)
          PolylineLayer(polylines: widget.extraPolylines),

        // ── Rota principal ──
        if (routePolylines.isNotEmpty) PolylineLayer(polylines: routePolylines),

        // ── Marcadores ──
        _PitchCompensatedMarkerLayer(
          pitch: widget.pitch,
          markers: [
            if (widget.myLocationEnabled && widget.myLocation != null)
              Marker(
                point: widget.myLocation!,
                width: AppAppearance.layoutSize64,
                height: AppAppearance.layoutSize64,
                child: PassengerLocationMarker(
                  headingDegrees: widget.myLocationHeading,
                ),
              ),
            ...widget.markers,
          ],
        ),
        if (widget.vehicleMarkers.isNotEmpty)
          _VehicleMarkerLayer(
            markers: widget.vehicleMarkers,
            initialCenter: widget.initialCenter,
            pitch: widget.pitch,
          ),

        // ── Atribuição obrigatória ──
        RichAttributionWidget(
          attributions: [
            if (useMapbox)
              const TextSourceAttribution('© Mapbox')
            else
              const TextSourceAttribution('© CARTO'),
            const TextSourceAttribution('© OpenStreetMap contributors'),
          ],
        ),
      ],
    );
  }

  List<Polyline> _routePolylines({
    required Color routeBorderColor,
    required double routeBorderWidth,
  }) {
    final points = widget.routePoints;
    if (points.length < 2) return const [];

    Polyline segment(List<LatLng> segmentPoints, Color color) => Polyline(
      points: segmentPoints,
      color: color,
      strokeWidth: widget.routeStrokeWidth,
      borderColor: routeBorderColor,
      borderStrokeWidth: routeBorderWidth,
    );

    final endColor = widget.routeEndColor;
    if (endColor == null) return [segment(points, widget.routeColor)];

    if (points.length == 2) {
      final start = points.first;
      final end = points.last;
      final midpoint = LatLng(
        (start.latitude + end.latitude) / 2,
        (start.longitude + end.longitude) / 2,
      );
      return [
        segment([start, midpoint], widget.routeColor),
        segment([midpoint, end], endColor),
      ];
    }

    final midpointIndex = points.length ~/ 2;
    return [
      segment(points.sublist(0, midpointIndex + 1), widget.routeColor),
      segment(points.sublist(midpointIndex), endColor),
    ];
  }
}

class _VehicleMarkerLayer extends StatefulWidget {
  const _VehicleMarkerLayer({
    required this.markers,
    required this.initialCenter,
    required this.pitch,
  });

  final List<MapboxVehicleMarker> markers;
  final LatLng initialCenter;
  final double pitch;

  @override
  State<_VehicleMarkerLayer> createState() => _VehicleMarkerLayerState();
}

class _VehicleMarkerLayerState extends State<_VehicleMarkerLayer>
    with TickerProviderStateMixin {
  final Map<String, _VehiclePositionAnimation> _animations = {};

  @override
  void initState() {
    super.initState();
    _syncAnimations(widget.markers, animateChanges: false);
  }

  @override
  void didUpdateWidget(covariant _VehicleMarkerLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimations(widget.markers);
  }

  void _syncAnimations(
    List<MapboxVehicleMarker> markers, {
    bool animateChanges = true,
  }) {
    final activeIds = <String>{};
    for (var index = 0; index < markers.length; index++) {
      final marker = markers[index];
      final id = marker.id ?? 'vehicle-$index';
      activeIds.add(id);
      final position = marker.position is LatLng
          ? marker.position as LatLng
          : widget.initialCenter;
      final animation = _animations[id];
      if (animation == null) {
        _animations[id] = _VehiclePositionAnimation(
          vsync: this,
          position: position,
          heading: marker.heading,
          onTick: _rebuild,
        );
      } else if (animateChanges) {
        animation.retarget(position, marker.heading);
      }
    }

    final removedIds = _animations.keys
        .where((id) => !activeIds.contains(id))
        .toList(growable: false);
    for (final id in removedIds) {
      _animations.remove(id)?.dispose();
    }
  }

  void _rebuild() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    for (final animation in _animations.values) {
      animation.dispose();
    }
    _animations.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final camera = MapCamera.of(context);
    return MarkerLayer(
      key: const Key('vehicle-marker-layer'),
      markers: [
        for (var index = 0; index < widget.markers.length; index++)
          _buildMarker(widget.markers[index], index, camera),
      ],
    );
  }

  Marker _buildMarker(
    MapboxVehicleMarker vehicle,
    int index,
    MapCamera camera,
  ) {
    final id = vehicle.id ?? 'vehicle-$index';
    final animation = _animations[id]!;
    final diameter = vehicle.pulsing
        ? AppAppearance.mapPulsingVehicleSize
        : AppAppearance.mapVehiclePinSize;
    final marker = Marker(
      point: animation.position,
      width: diameter,
      height: diameter,
      rotate: vehicle.keepUpright,
      child: Transform.rotate(
        key: Key('vehicle-direction-$id'),
        angle: vehicle.keepUpright ? 0 : animation.headingRadians,
        child: vehicle.pulsing
            ? _PulsingVehicle(assetPath: vehicle.assetPath)
            : RemoteAssetImage(
                assetPath: vehicle.assetPath,
                width: AppAppearance.mapVehicleImageSize,
                height: AppAppearance.mapVehicleImageSize,
              ),
      ),
    );
    return Marker(
      key: marker.key,
      point: marker.point,
      width: marker.width,
      height: marker.height,
      alignment: marker.alignment,
      rotate: marker.rotate,
      child: _compensateMarkerForPitch(marker, camera, widget.pitch),
    );
  }
}

class _PitchCompensatedMarkerLayer extends StatelessWidget {
  const _PitchCompensatedMarkerLayer({
    required this.markers,
    required this.pitch,
  });

  final List<Marker> markers;
  final double pitch;

  @override
  Widget build(BuildContext context) {
    if (pitch <= 0.5) return MarkerLayer(markers: markers);

    final camera = MapCamera.of(context);
    return MarkerLayer(
      markers: [
        for (final marker in markers)
          Marker(
            key: marker.key,
            point: marker.point,
            width: marker.width,
            height: marker.height,
            alignment: marker.alignment,
            rotate: marker.rotate,
            child: _compensateMarkerForPitch(marker, camera, pitch),
          ),
      ],
    );
  }
}

Widget _compensateMarkerForPitch(
  Marker marker,
  MapCamera camera,
  double pitch,
) {
  if (pitch <= 0.5) return marker.child;

  final localPosition =
      camera.projectAtZoom(marker.point) -
      camera.pixelOrigin -
      camera.size.center(Offset.zero);
  final rotation = camera.rotationRad;
  final cosRotation = math.cos(rotation);
  final sinRotation = math.sin(rotation);
  final pitchedPosition = Offset(
    cosRotation * localPosition.dx - sinRotation * localPosition.dy,
    sinRotation * localPosition.dx + cosRotation * localPosition.dy,
  );
  final compensation = mapPitchMarkerCompensation(
    pitch: pitch,
    height: camera.nonRotatedSize.height,
    position: pitchedPosition,
    mapRotation: rotation,
    counterRotated: marker.rotate == true,
  );

  return Transform(
    transform: compensation,
    alignment: (marker.alignment ?? Alignment.center) * -1,
    child: SizedBox.expand(child: marker.child),
  );
}

class _VehiclePositionAnimation {
  _VehiclePositionAnimation({
    required TickerProvider vsync,
    required LatLng position,
    required double? heading,
    required VoidCallback onTick,
  }) : _from = position,
       _to = position,
       _fromHeading = _normalizeHeading(heading ?? 0),
       _toHeading = _normalizeHeading(heading ?? 0) {
    _controller = AnimationController(
      vsync: vsync,
      duration: const Duration(milliseconds: 1100),
    )..addListener(onTick);
  }

  late final AnimationController _controller;
  LatLng _from;
  LatLng _to;
  double _fromHeading;
  double _toHeading;

  double get _progress => _controller.value;

  LatLng get position => LatLng(
    _from.latitude + (_to.latitude - _from.latitude) * _progress,
    _from.longitude + (_to.longitude - _from.longitude) * _progress,
  );

  double get headingRadians =>
      (_fromHeading + (_toHeading - _fromHeading) * _progress) * math.pi / 180;

  void retarget(LatLng position, double? heading) {
    final currentPosition = this.position;
    final currentHeading = _normalizeHeading(
      _fromHeading + (_toHeading - _fromHeading) * _progress,
    );
    if (position == _to &&
        (heading == null ||
            _normalizeHeading(heading) == _normalizeHeading(_toHeading))) {
      return;
    }

    _from = currentPosition;
    _to = position;
    _fromHeading = currentHeading;
    final nextHeading = heading != null
        ? _normalizeHeading(heading)
        : _distanceMeters(currentPosition, position) > 0.5
        ? _bearingBetween(currentPosition, position)
        : currentHeading;
    final headingDelta = ((nextHeading - currentHeading + 540) % 360) - 180;
    _toHeading = currentHeading + headingDelta;
    _controller.forward(from: 0);
  }

  void dispose() => _controller.dispose();

  static double _normalizeHeading(double heading) =>
      (heading % 360 + 360) % 360;

  static double _bearingBetween(LatLng from, LatLng to) {
    final latitude1 = from.latitude * math.pi / 180;
    final latitude2 = to.latitude * math.pi / 180;
    final longitudeDelta = (to.longitude - from.longitude) * math.pi / 180;
    final y = math.sin(longitudeDelta) * math.cos(latitude2);
    final x =
        math.cos(latitude1) * math.sin(latitude2) -
        math.sin(latitude1) * math.cos(latitude2) * math.cos(longitudeDelta);
    return _normalizeHeading(math.atan2(y, x) * 180 / math.pi);
  }

  static double _distanceMeters(LatLng from, LatLng to) {
    const earthRadiusMeters = 6371000.0;
    final latitudeDelta = (to.latitude - from.latitude) * math.pi / 180;
    final longitudeDelta = (to.longitude - from.longitude) * math.pi / 180;
    final a =
        math.pow(math.sin(latitudeDelta / 2), 2) +
        math.cos(from.latitude * math.pi / 180) *
            math.cos(to.latitude * math.pi / 180) *
            math.pow(math.sin(longitudeDelta / 2), 2);
    return earthRadiusMeters * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
  }
}

class MapRouteEndpointMarker extends StatelessWidget {
  final String label;
  final Color color;

  const MapRouteEndpointMarker({
    super.key,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppAppearance.spacing7,
          vertical: AppAppearance.spacing3,
        ),
        decoration: BoxDecoration(
          color: AppAppearance.paletteWhite,
          borderRadius: BorderRadius.circular(AppAppearance.radiusTight),
          boxShadow: const [AppAppearance.componentShadow18],
        ),
        child: Text(
          label,
          maxLines: 1,
          style: TextStyle(
            color: color,
            fontSize: AppAppearance.fontSizeMicro,
            fontWeight: AppAppearance.fontWeightBlack,
          ),
        ),
      ),
      const SizedBox(height: AppAppearance.layoutSize3),
      Container(
        key: const Key('map-route-endpoint-dot'),
        width: AppAppearance.layoutSize16,
        height: AppAppearance.layoutSize16,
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
    ],
  );
}

class PassengerLocationMarker extends StatelessWidget {
  const PassengerLocationMarker({super.key, this.headingDegrees});

  final double? headingDegrees;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Sua localização',
    child: SizedBox(
      key: const Key('passenger-location-indicator'),
      width: AppAppearance.layoutSize64,
      height: AppAppearance.layoutSize64,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (headingDegrees != null)
            Transform.rotate(
              key: const Key('passenger-location-direction'),
              angle: headingDegrees! * math.pi / 180,
              child: const CustomPaint(
                size: Size(
                  AppAppearance.layoutSize64,
                  AppAppearance.layoutSize64,
                ),
                painter: _LocationDirectionPainter(),
              ),
            ),
          Container(
            width: AppAppearance.layoutSize42,
            height: AppAppearance.layoutSize42,
            decoration: const BoxDecoration(
              color: AppAppearance.color263478F6,
              shape: BoxShape.circle,
            ),
          ),
          Container(
            key: const Key('passenger-location-dot'),
            width: AppAppearance.layoutSize22,
            height: AppAppearance.layoutSize22,
            decoration: BoxDecoration(
              color: AppAppearance.origem,
              shape: BoxShape.circle,
              border: Border.all(
                color: AppAppearance.paletteWhite,
                width: AppAppearance.layoutSize4,
              ),
              boxShadow: const [AppAppearance.componentShadow20],
            ),
          ),
        ],
      ),
    ),
  );
}

class _LocationDirectionPainter extends CustomPainter {
  const _LocationDirectionPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    canvas.drawCircle(
      center,
      26,
      Paint()..color = AppAppearance.origem.withValues(alpha: .12),
    );
    final cone = ui.Path()
      ..moveTo(center.dx, center.dy)
      ..lineTo(center.dx - 13, 3)
      ..quadraticBezierTo(center.dx, -2, center.dx + 13, 3)
      ..close();
    canvas.drawPath(
      cone,
      Paint()..color = AppAppearance.origem.withValues(alpha: .22),
    );
  }

  @override
  bool shouldRepaint(covariant _LocationDirectionPainter oldDelegate) => false;
}

class _PulsingVehicle extends StatefulWidget {
  final String assetPath;
  const _PulsingVehicle({required this.assetPath});

  @override
  State<_PulsingVehicle> createState() => _PulsingVehicleState();
}

class _PulsingVehicleState extends State<_PulsingVehicle>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    builder: (_, child) => Stack(
      alignment: Alignment.center,
      children: [
        Positioned(
          bottom: 0,
          child: Transform.scale(
            scale:
                AppAppearance.mapPulseMinScale +
                (_controller.value * AppAppearance.mapPulseScaleRange),
            child: Container(
              width: AppAppearance.mapPulseSize,
              height: AppAppearance.mapPulseSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: AppAppearance.mapMarkerBackgroundColor.withValues(
                  alpha: 0.48 * (1 - _controller.value),
                ),
                border: Border.all(
                  color: AppAppearance.mapMarkerBorderColor.withValues(
                    alpha: 1 - _controller.value,
                  ),
                  width: AppAppearance.mapMarkerBorderWidth,
                ),
              ),
            ),
          ),
        ),
        Align(alignment: Alignment.topCenter, child: child!),
      ],
    ),
    child: RemoteAssetImage(
      assetPath: widget.assetPath,
      width: AppAppearance.mapVehicleImageSize,
      height: AppAppearance.mapVehicleImageSize,
    ),
  );
}

/// Marcador de endereço no estilo Uber/99 (balão com texto de endereço + pino).
Marker osmRouteAddressPin({
  required LatLng point,
  required String label,
  required String addressText,
  required bool isOrigin,
  VoidCallback? onTap,
}) {
  return Marker(
    point: point,
    width: AppAppearance.mapRouteAddressWidth,
    height: AppAppearance.mapRouteAddressHeight,
    alignment: Alignment.topCenter,
    child: GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: AppAppearance.mapRouteAddressHorizontalPadding,
              vertical: AppAppearance.mapRouteAddressVerticalPadding,
            ),
            decoration: BoxDecoration(
              color: AppAppearance.mapMarkerBackgroundColor,
              borderRadius: BorderRadius.circular(
                AppAppearance.mapRouteAddressRadius,
              ),
              boxShadow: const [AppAppearance.componentShadow21],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: AppAppearance.mapRouteAddressDotSize,
                  height: AppAppearance.mapRouteAddressDotSize,
                  decoration: BoxDecoration(
                    color: AppAppearance.origem,
                    shape: isOrigin ? BoxShape.circle : BoxShape.rectangle,
                  ),
                ),
                const SizedBox(width: AppAppearance.mapRouteAddressLabelGap),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$label ',
                        style: const TextStyle(
                          fontSize: AppAppearance.mapRouteAddressLabelFontSize,
                          fontWeight: AppAppearance.fontWeightSemiBold,
                          color: AppAppearance.inkDim,
                        ),
                      ),
                      Text(
                        addressText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: AppAppearance.mapRouteAddressTextFontSize,
                          fontWeight: AppAppearance.fontWeightExtraBold,
                          color: AppAppearance.ink,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: AppAppearance.mapRouteAddressTrailingGap),
                const Icon(
                  Icons.chevron_right_rounded,
                  size: AppAppearance.mapRouteAddressArrowSize,
                  color: AppAppearance.ink,
                ),
              ],
            ),
          ),
          const SizedBox(height: AppAppearance.mapRouteAddressPinGap),
          Container(
            width: AppAppearance.mapRouteAddressPinSize,
            height: AppAppearance.mapRouteAddressPinSize,
            decoration: BoxDecoration(
              color: AppAppearance.origem,
              shape: isOrigin ? BoxShape.circle : BoxShape.rectangle,
              border: Border.all(
                color: AppAppearance.mapMarkerBackgroundColor,
                width: AppAppearance.mapRouteAddressPinBorderWidth,
              ),
              boxShadow: const [AppAppearance.componentShadow17],
            ),
          ),
        ],
      ),
    ),
  );
}

/// Marcador simples com ícone Material.
Marker osmPin({
  required LatLng point,
  required IconData icon,
  required Color color,
  double size = AppAppearance.mapPinSize,
}) {
  return Marker(
    point: point,
    width: size,
    height: size,
    child: color == AppAppearance.mapMarkerBackgroundColor
        ? Container(
            decoration: BoxDecoration(
              color: AppAppearance.mapMarkerBackgroundColor,
              shape: BoxShape.circle,
              border: Border.all(
                color: AppAppearance.mapMarkerBorderColor,
                width: AppAppearance.mapMarkerBorderWidth,
              ),
              boxShadow: const [AppAppearance.componentShadow17],
            ),
            child: Icon(
              icon,
              color: AppAppearance.mapMarkerIconColor,
              size: size * 0.65,
            ),
          )
        : Icon(icon, color: color, size: size),
  );
}

/// Marcador de veiculo com imagem do asset (carro/moto).
/// No nativo vira anotação circular; na Web usa a imagem do asset.
Marker osmVehiclePin({
  required String id,
  required LatLng point,
  required String assetPath,
  double size = 34,
}) {
  return Marker(
    point: point,
    width: size,
    height: size,
    child: RemoteAssetImage(
      assetPath: assetPath,
      width: size,
      height: size,
      errorBuilder: (context, error, stackTrace) => Icon(
        assetPath.contains('motorcycle')
            ? Icons.two_wheeler_rounded
            : Icons.directions_car_filled_rounded,
        color: AppAppearance.mapVehicleFallbackColor,
        size: size,
      ),
    ),
  );
}

/// Ampliação que a inclinação [pitch] aplica ao mapa de altura [height]
/// (1.0 = visão 2D).
///
/// A perspectiva encolhe a borda superior, então o plano é ampliado para
/// continuar cobrindo toda a viewport. Quem enquadra rotas/marcadores deve
/// abrir o zoom na mesma proporção: `zoom - log2(fator)`.
double mapPitchZoomFactor({required double pitch, required double height}) {
  if (pitch <= 0.5) return 1.0;

  final theta = pitch.clamp(0.0, 65.0) * math.pi / 180.0;
  final sin = math.sin(theta);
  final cos = math.cos(theta);

  // "Câmera" a 1.8 alturas do plano: quanto maior a distância, mais suave a
  // perspectiva (e menor a escala extra necessária).
  final ratio = (height / 2) / (height * 1.8);

  var scale = 1 + sin * 0.5;
  for (var attempt = 0; attempt < 32; attempt++) {
    final near = 1 + sin * scale * ratio; // divisor da borda superior
    final far = 1 - sin * scale * ratio; // divisor da borda inferior
    if (far > 0.05) {
      final top = cos * scale / near;
      final bottom = cos * scale / far;
      // A borda superior precisa cobrir a largura e as duas bordas juntas
      // precisam cobrir a altura da viewport.
      if (scale / near >= 1.0 && top + bottom >= 2.0) break;
    }
    scale *= 1.05;
  }
  return scale;
}

/// Matriz de inclinação (pitch) aplicada ao mapa por [_MapPitchView].
///
/// Combina `translação · perspectiva · rotação(θ) · escala(k)`, com `k` vindo
/// de [mapPitchZoomFactor], em torno do centro da viewport de altura [height].
/// O deslocamento vertical ancora a borda superior do plano no topo da tela.
///
/// Exposta para testes — com `pitch` em 0 devolve a identidade.
Matrix4 mapPitchMatrix({required double pitch, required double height}) {
  // 2D puro: nada a projetar.
  if (pitch <= 0.5) return Matrix4.identity();

  final theta = pitch.clamp(0.0, 65.0) * math.pi / 180.0;
  final distance = height * 1.8;
  final ratio = (height / 2) / distance;
  final scale = mapPitchZoomFactor(pitch: pitch, height: height);

  // Borda superior projetada, em unidades de meia-altura (1 = borda da tela).
  final top = math.cos(theta) * scale / (1 + math.sin(theta) * scale * ratio);
  final dy = -(height / 2) * (1 - top);

  return Matrix4.identity()
    ..translateByDouble(0.0, dy, 0.0, 1.0)
    ..setEntry(3, 2, 1 / distance)
    ..rotateX(-theta)
    ..scaleByDouble(scale, scale, 1.0, 1.0);
}

/// Cancels the local scale and skew that the pitched map applies to a marker.
///
/// The marker position still follows the map projection, but its icon keeps
/// the same screen size and shape as in the 2D view.
Matrix4 mapPitchMarkerCompensation({
  required double pitch,
  required double height,
  required Offset position,
  double mapRotation = 0,
  bool counterRotated = false,
}) {
  if (pitch <= 0.5) return Matrix4.identity();

  final matrix = mapPitchMatrix(pitch: pitch, height: height);
  final x = position.dx;
  final y = position.dy;
  final w =
      matrix.entry(3, 0) * x + matrix.entry(3, 1) * y + matrix.entry(3, 3);
  final clipX =
      matrix.entry(0, 0) * x + matrix.entry(0, 1) * y + matrix.entry(0, 3);
  final clipY =
      matrix.entry(1, 0) * x + matrix.entry(1, 1) * y + matrix.entry(1, 3);
  final denominatorSquared = w * w;
  final dxDx =
      (matrix.entry(0, 0) * w - clipX * matrix.entry(3, 0)) /
      denominatorSquared;
  final dxDy =
      (matrix.entry(0, 1) * w - clipX * matrix.entry(3, 1)) /
      denominatorSquared;
  final dyDx =
      (matrix.entry(1, 0) * w - clipY * matrix.entry(3, 0)) /
      denominatorSquared;
  final dyDy =
      (matrix.entry(1, 1) * w - clipY * matrix.entry(3, 1)) /
      denominatorSquared;
  final determinant = dxDx * dyDy - dxDy * dyDx;
  final inverse00 = dyDy / determinant;
  final inverse01 = -dxDy / determinant;
  final inverse10 = -dyDx / determinant;
  final inverse11 = dxDx / determinant;

  var a = inverse00;
  var b = inverse01;
  var c = inverse10;
  var d = inverse11;
  if (!counterRotated) {
    final cosRotation = math.cos(mapRotation);
    final sinRotation = math.sin(mapRotation);
    a =
        cosRotation * cosRotation * inverse00 +
        cosRotation * sinRotation * (inverse01 + inverse10) +
        sinRotation * sinRotation * inverse11;
    b =
        -cosRotation * sinRotation * inverse00 +
        cosRotation * cosRotation * inverse01 -
        sinRotation * sinRotation * inverse10 +
        cosRotation * sinRotation * inverse11;
    c =
        -cosRotation * sinRotation * inverse00 -
        sinRotation * sinRotation * inverse01 +
        cosRotation * cosRotation * inverse10 +
        cosRotation * sinRotation * inverse11;
    d =
        sinRotation * sinRotation * inverse00 -
        cosRotation * sinRotation * (inverse01 + inverse10) +
        cosRotation * cosRotation * inverse11;
  }

  return Matrix4.identity()
    ..setEntry(0, 0, a)
    ..setEntry(0, 1, b)
    ..setEntry(1, 0, c)
    ..setEntry(1, 1, d);
}

/// Inclinação (pitch) 3D do mapa por projeção em perspectiva.
///
/// O `flutter_map` só desenha em visão de cima, então a inclinação é obtida
/// projetando a viewport em um plano inclinado: a borda superior (horizonte)
/// encolhe e a inferior (primeiro plano) cresce — a mesma leitura de câmera de
/// navegação do Uber/Google Maps.
///
/// A matriz aplicada é `translação · perspectiva · rotação(θ) · escala(k)`.
/// Como a projeção encolhe o topo, o plano precisaria de uma faixa vazia na
/// borda superior; por isso `k` é calculado como o menor valor que faz a
/// projeção cobrir 100% da viewport (largura na borda superior e altura
/// total), e o deslocamento vertical ancora a borda superior no topo da tela.
/// O excesso que sobra embaixo é recortado pelo [ClipRect].
class _MapPitchView extends StatelessWidget {
  const _MapPitchView({required this.pitch, required this.child});

  /// Inclinação em graus (0 = 2D, 90 = horizonte na altura do olho).
  final double pitch;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        if (!constraints.hasBoundedHeight || height <= 1) return child;

        final matrix = mapPitchMatrix(pitch: pitch, height: height);

        return ClipRect(
          child: Transform(
            transform: matrix,
            alignment: Alignment.center,
            child: child,
          ),
        );
      },
    );
  }
}
