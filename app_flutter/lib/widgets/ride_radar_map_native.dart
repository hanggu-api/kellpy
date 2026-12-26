import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_map/flutter_map.dart' show MapController;
import 'package:latlong2/latlong.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart';

import '../constants/api_config.dart';
import '../theme/app_appearance.dart';
import '../theme/brand_theme.dart';
import '../utils/async_serial_queue.dart';
import '../utils/app_logger.dart';

class RideRadarMap extends StatefulWidget {
  const RideRadarMap({
    super.key,
    required this.controller,
    required this.initialCenter,
    required this.initialZoom,
    required this.cameraCenter,
    required this.cameraHeading,
    required this.cameraUpdatedAt,
    required this.cameraPadding,
    required this.routePoints,
    required this.routeColor,
    required this.targetMarkerColor,
    required this.targetMarkerAsset,
    required this.passengerLocation,
    required this.targetLocation,
    required this.passengerMarkerBuilder,
    required this.targetMarkerBuilder,
    this.passengerMarkerAsset = 'assets/icon/icone2/ride_radar_pedestrian.webp',
    required this.showMap,
    required this.isDelivery,
    required this.isMotorcycle,
    required this.pitch,
  });

  final MapController controller;
  final LatLng initialCenter;
  final double initialZoom;
  final LatLng? cameraCenter;
  final double? cameraHeading;
  final DateTime? cameraUpdatedAt;
  final EdgeInsets cameraPadding;
  final List<LatLng> routePoints;
  final Color routeColor;
  final Color targetMarkerColor;
  final String targetMarkerAsset;
  final LatLng? passengerLocation;
  final LatLng? targetLocation;
  final Widget Function(LatLng location) passengerMarkerBuilder;
  final Widget Function(LatLng location) targetMarkerBuilder;
  final String passengerMarkerAsset;
  final bool showMap;
  final bool isDelivery;
  final bool isMotorcycle;
  final double pitch;

  @override
  State<RideRadarMap> createState() => _RideRadarMapState();
}

class _RideRadarMapState extends State<RideRadarMap> {
  static const _cameraUpdateInterval = Duration(milliseconds: 100);
  static const _cameraAnimationDuration = 120;
  static const _markerCanvasSize = 96.0;
  static const _carMarkerAssets = [
    'assets/icon/icone2/ride_radar_car.webp',
    'assets/icon/icone2/ride_radar_car_yellow.webp',
    'assets/icon/icone2/ride_radar_car_green.webp',
  ];

  MapboxMap? _mapboxMap;
  PointAnnotationManager? _pointAnnotationManager;
  PolylineAnnotationManager? _polylineAnnotationManager;
  PointAnnotation? _passengerMarkerAnnotation;
  PointAnnotation? _targetMarkerAnnotation;
  PolylineAnnotation? _routeHaloAnnotation;
  PolylineAnnotation? _routeOutlineAnnotation;
  PolylineAnnotation? _routeCoreAnnotation;
  CameraViewportState? _initialViewport;
  Timer? _cameraUpdateTimer;
  Uint8List? _passengerMarkerImage;
  Uint8List? _targetMarkerImage;
  Map<String, Uint8List> _carMarkerImages = {};
  Future<Map<String, Uint8List>>? _carMarkerImagesLoading;
  String? _errorMessage;
  bool _styleLoaded = false;
  bool _loading = true;
  bool _cameraInitialized = false;
  bool _routeGeometryUpdateInProgress = false;
  bool _routeGeometryUpdatePending = false;
  bool _routeColorUpdateInProgress = false;
  bool _routeColorUpdatePending = false;
  int _overlayGeneration = 0;
  final _annotationOperationQueue = AsyncSerialQueue();
  UniqueKey _mapWidgetKey = UniqueKey();

  @override
  void initState() {
    super.initState();
    if (ApiConfig.hasMapboxToken) {
      MapboxOptions.setAccessToken(ApiConfig.mapboxPublicToken);
    }
    _initialViewport = _createInitialViewport(widget);
  }

  @override
  void didUpdateWidget(covariant RideRadarMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.showMap != widget.showMap) {
      if (widget.showMap) {
        _initialViewport = _createInitialViewport(widget);
        _loading = true;
        _errorMessage = null;
      } else {
        _overlayGeneration++;
        _mapboxMap = null;
        _pointAnnotationManager = null;
        _polylineAnnotationManager = null;
        _passengerMarkerAnnotation = null;
        _targetMarkerAnnotation = null;
        _routeHaloAnnotation = null;
        _routeOutlineAnnotation = null;
        _routeCoreAnnotation = null;
        _styleLoaded = false;
        _cameraInitialized = false;
      }
    }

    if (!_sameCamera(oldWidget, widget)) {
      _scheduleCameraUpdate();
    }
    final oldTargetUsesCustomStyle =
        oldWidget.isDelivery || oldWidget.isMotorcycle;
    final targetUsesCustomStyle = widget.isDelivery || widget.isMotorcycle;
    final markerStyleChanged =
        oldWidget.isDelivery != widget.isDelivery ||
        oldWidget.isMotorcycle != widget.isMotorcycle ||
        oldWidget.passengerMarkerAsset != widget.passengerMarkerAsset ||
        oldWidget.targetMarkerAsset != widget.targetMarkerAsset ||
        ((oldTargetUsesCustomStyle || targetUsesCustomStyle) &&
            oldWidget.targetMarkerColor != widget.targetMarkerColor);
    final markerLocationChanged =
        oldWidget.passengerLocation != widget.passengerLocation ||
        oldWidget.targetLocation != widget.targetLocation;
    final routeGeometryChanged = !_sameLocations(
      oldWidget.routePoints,
      widget.routePoints,
    );
    if (markerStyleChanged && _styleLoaded) {
      final cachedCarMarker =
          !oldTargetUsesCustomStyle && !targetUsesCustomStyle
          ? _carMarkerImages[widget.targetMarkerAsset]
          : null;
      if (cachedCarMarker != null &&
          oldWidget.targetMarkerAsset != widget.targetMarkerAsset) {
        _targetMarkerImage = cachedCarMarker;
        unawaited(_syncMarkerAnnotations(recreateTargetMarker: true));
      } else {
        unawaited(_refreshMarkerImages(recreateTargetMarker: true));
      }
    } else if (markerLocationChanged && _styleLoaded) {
      unawaited(_syncMarkerAnnotations());
    }
    if (routeGeometryChanged && _styleLoaded) {
      _scheduleRouteGeometryUpdate();
    }
    if (oldWidget.routeColor != widget.routeColor && _styleLoaded) {
      _scheduleRouteColorUpdate();
    }
  }

  @override
  void dispose() {
    _overlayGeneration++;
    _cameraUpdateTimer?.cancel();
    super.dispose();
  }

  CameraViewportState _createInitialViewport(RideRadarMap widget) =>
      CameraViewportState(
        center: _point(widget.initialCenter),
        zoom: widget.initialZoom,
        bearing: widget.cameraHeading ?? 0,
        pitch: widget.pitch,
        padding: widget.cameraPadding,
      );

  bool _sameCamera(RideRadarMap first, RideRadarMap second) =>
      first.initialCenter == second.initialCenter &&
      first.initialZoom == second.initialZoom &&
      first.cameraCenter == second.cameraCenter &&
      first.cameraHeading == second.cameraHeading &&
      first.cameraPadding == second.cameraPadding &&
      first.pitch == second.pitch;

  bool _sameLocations(List<LatLng> first, List<LatLng> second) {
    if (first.length != second.length) return false;
    for (var index = 0; index < first.length; index++) {
      if (first[index] != second[index]) return false;
    }
    return true;
  }

  Point _point(LatLng location) =>
      Point(coordinates: Position(location.longitude, location.latitude));

  void _onMapCreated(MapboxMap mapboxMap) {
    _mapboxMap = mapboxMap;
  }

  void _onStyleLoaded(StyleLoadedEventData event) {
    unawaited(_initializeStyle());
  }

  Future<void> _initializeStyle() async {
    final mapboxMap = _mapboxMap;
    if (mapboxMap == null) return;

    try {
      await mapboxMap.style.setStyleImportConfigProperty(
        'basemap',
        'show3dObjects',
        true,
      );
      final pointAnnotationManager = await mapboxMap.annotations
          .createPointAnnotationManager(id: 'ride-radar-marker-points');
      _pointAnnotationManager = pointAnnotationManager;
      _polylineAnnotationManager = await mapboxMap.annotations
          .createPolylineAnnotationManager(
            id: 'ride-radar-route-lines',
            below: pointAnnotationManager.id,
          );
      await _pointAnnotationManager!.setIconAllowOverlap(true);
      _styleLoaded = true;
      await _loadMarkerImages();
      await _syncAnnotations();
      await _updateCamera(immediate: true);
    } on PlatformException catch (error, stackTrace) {
      _showMapError('Não foi possível preparar o mapa 3D.', error, stackTrace);
    } on FlutterError catch (error, stackTrace) {
      _showMapError(
        'Não foi possível preparar os ícones do mapa.',
        error,
        stackTrace,
      );
    } on FormatException catch (error, stackTrace) {
      _showMapError(
        'Não foi possível preparar os ícones do mapa.',
        error,
        stackTrace,
      );
    }
  }

  Future<void> _loadMarkerImages() async {
    final passenger = await _renderMarkerAsset(widget.passengerMarkerAsset);
    final target = widget.isDelivery || widget.isMotorcycle
        ? await _renderMarkerImage(
            background: AppAppearance.paletteWhite,
            foreground: BrandColors.primary,
            borderColor: widget.targetMarkerColor,
            icon: widget.isDelivery
                ? Icons.delivery_dining_rounded
                : Icons.two_wheeler_rounded,
            assetPath: widget.isDelivery
                ? null
                : 'assets/icon/icone2/motorcycle.webp',
          )
        : (await _loadCarMarkerImages())[widget.targetMarkerAsset];
    final resolvedTarget =
        target ?? await _renderMarkerAsset(widget.targetMarkerAsset);
    if (!mounted) return;
    _passengerMarkerImage = passenger;
    _targetMarkerImage = resolvedTarget;
  }

  Future<Map<String, Uint8List>> _loadCarMarkerImages() {
    if (_carMarkerImages.length == _carMarkerAssets.length) {
      return Future.value(_carMarkerImages);
    }
    return _carMarkerImagesLoading ??= _renderCarMarkerImages();
  }

  Future<Map<String, Uint8List>> _renderCarMarkerImages() async {
    try {
      final images = await Future.wait(
        _carMarkerAssets.map(_renderMarkerAsset),
      );
      final result = Map<String, Uint8List>.fromIterables(
        _carMarkerAssets,
        images,
      );
      _carMarkerImages = result;
      return result;
    } finally {
      _carMarkerImagesLoading = null;
    }
  }

  Future<Uint8List> _renderMarkerAsset(String assetPath) async {
    final assetData = await rootBundle.load(assetPath);
    final codec = await ui.instantiateImageCodec(
      assetData.buffer.asUint8List(),
      targetWidth: 224,
      targetHeight: 448,
    );
    try {
      final image = (await codec.getNextFrame()).image;
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        if (bytes == null) {
          throw FlutterError(
            'Não foi possível converter a imagem do marcador.',
          );
        }
        return bytes.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    } finally {
      codec.dispose();
    }
  }

  Future<void> _refreshMarkerImages({bool recreateTargetMarker = false}) async {
    try {
      await _loadMarkerImages();
      await _syncMarkerAnnotations(recreateTargetMarker: recreateTargetMarker);
    } on FlutterError catch (error, stackTrace) {
      _showMapError(
        'Não foi possível preparar os ícones do mapa.',
        error,
        stackTrace,
      );
    } on FormatException catch (error, stackTrace) {
      _showMapError(
        'Não foi possível preparar os ícones do mapa.',
        error,
        stackTrace,
      );
    }
  }

  Future<Uint8List> _renderMarkerImage({
    required Color background,
    required Color foreground,
    required IconData icon,
    Color? borderColor,
    Color? glowColor,
    String? assetPath,
  }) async {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    final center = const Offset(_markerCanvasSize / 2, _markerCanvasSize / 2);
    final radius = _markerCanvasSize / 2 - 7;
    final outline = borderColor ?? AppAppearance.paletteWhite;

    if (glowColor != null) {
      canvas.drawCircle(
        center,
        radius + 3,
        Paint()
          ..color = glowColor.withValues(alpha: .2)
          ..maskFilter = const ui.MaskFilter.blur(ui.BlurStyle.normal, 5),
      );
      canvas.drawCircle(
        center,
        radius + 2,
        Paint()
          ..color = glowColor.withValues(alpha: .45)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
    }
    canvas.drawCircle(
      center,
      radius + 3,
      Paint()..color = outline.withValues(alpha: .22),
    );
    canvas.drawCircle(center, radius, Paint()..color = background);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = outline
        ..style = PaintingStyle.stroke
        ..strokeWidth = 5,
    );

    if (assetPath != null) {
      final assetData = await rootBundle.load(assetPath);
      final codec = await ui.instantiateImageCodec(
        assetData.buffer.asUint8List(),
        targetWidth: _markerCanvasSize.round(),
        targetHeight: _markerCanvasSize.round(),
      );
      final assetImage = (await codec.getNextFrame()).image;
      codec.dispose();
      final iconSize = radius * 1.45;
      canvas.drawImageRect(
        assetImage,
        Rect.fromLTWH(
          0,
          0,
          assetImage.width.toDouble(),
          assetImage.height.toDouble(),
        ),
        Rect.fromCenter(center: center, width: iconSize, height: iconSize),
        Paint()..filterQuality = FilterQuality.high,
      );
      assetImage.dispose();
    } else {
      final iconPainter = TextPainter(
        text: TextSpan(
          text: String.fromCharCode(icon.codePoint),
          style: TextStyle(
            color: foreground,
            fontSize: AppAppearance.rideRadarMapVehicleIconFontSize,
            fontFamily: icon.fontFamily,
            package: icon.fontPackage,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      iconPainter.paint(
        canvas,
        center - Offset(iconPainter.width / 2, iconPainter.height / 2),
      );
    }

    final image = await recorder.endRecording().toImage(
      _markerCanvasSize.round(),
      _markerCanvasSize.round(),
    );
    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    if (byteData == null) {
      throw StateError('Não foi possível gerar o ícone do mapa.');
    }
    return byteData.buffer.asUint8List(
      byteData.offsetInBytes,
      byteData.lengthInBytes,
    );
  }

  void _onMapLoaded(MapLoadedEventData _) {
    if (!mounted || _errorMessage != null) return;
    setState(() {
      _loading = false;
      _errorMessage = null;
    });
  }

  void _onMapLoadError(MapLoadingErrorEventData event) {
    AppLogger.error(
      'RideRadarMap',
      'Falha ao carregar o mapa Mapbox.',
      error: event.message,
    );
    if (!mounted || !_loading) return;
    setState(() {
      _loading = false;
      _errorMessage =
          'O mapa 3D não carregou. Verifique a conexão e o token Mapbox.';
    });
  }

  void _showMapError(String message, Object error, StackTrace stackTrace) {
    AppLogger.error('RideRadarMap', message, error: error, stack: stackTrace);
    if (!mounted) return;
    setState(() {
      _loading = false;
      _errorMessage = message;
    });
  }

  void _scheduleCameraUpdate() {
    _cameraUpdateTimer?.cancel();
    _cameraUpdateTimer = Timer(_cameraUpdateInterval, () {
      _cameraUpdateTimer = null;
      unawaited(_updateCamera());
    });
  }

  Future<void> _updateCamera({bool immediate = false}) async {
    final mapboxMap = _mapboxMap;
    if (!mounted || !_styleLoaded || mapboxMap == null) return;

    final center = widget.cameraCenter ?? widget.initialCenter;
    final padding = widget.cameraPadding;
    final cameraOptions = CameraOptions(
      center: _point(center),
      padding: MbxEdgeInsets(
        top: padding.top,
        left: padding.left,
        bottom: padding.bottom,
        right: padding.right,
      ),
      zoom: widget.initialZoom,
      bearing: widget.cameraHeading ?? 0,
      pitch: widget.pitch,
    );

    try {
      if (!_cameraInitialized || immediate) {
        await mapboxMap.setCamera(cameraOptions);
        _cameraInitialized = true;
        return;
      }
      await mapboxMap.easeTo(
        cameraOptions,
        MapAnimationOptions(duration: _cameraAnimationDuration),
      );
    } on PlatformException catch (error, stackTrace) {
      _showMapError(
        'Não foi possível atualizar a câmera do mapa.',
        error,
        stackTrace,
      );
    }
  }

  Future<void> _syncAnnotations() async {
    await _syncMarkerAnnotations();
    await _updateRouteGeometry();
  }

  Future<void> _syncMarkerAnnotations({bool recreateTargetMarker = false}) {
    final generation = _overlayGeneration;
    return _annotationOperationQueue.run(() async {
      final pointManager = _pointAnnotationManager;
      if (!mounted ||
          generation != _overlayGeneration ||
          !_styleLoaded ||
          pointManager == null) {
        return;
      }

      try {
        _passengerMarkerAnnotation = await _upsertMarkerAnnotation(
          manager: pointManager,
          annotation: _passengerMarkerAnnotation,
          location: widget.passengerLocation,
          image: _passengerMarkerImage,
          iconSize: .5,
          iconOffset: const [0.0, -54.0],
        );
        if (!mounted || generation != _overlayGeneration) return;

        final targetIsCustomMarker = widget.isDelivery || widget.isMotorcycle;
        final previousTargetAnnotation = _targetMarkerAnnotation;
        if (recreateTargetMarker) {
          _targetMarkerAnnotation = await _createMarkerAnnotation(
            manager: pointManager,
            location: widget.targetLocation,
            image: _targetMarkerImage,
            iconSize: targetIsCustomMarker ? .72 * 2 : .5,
            iconOffset: targetIsCustomMarker ? null : const [0.0, -54.0],
          );
          if (previousTargetAnnotation != null) {
            await pointManager.delete(previousTargetAnnotation);
          }
        } else {
          _targetMarkerAnnotation = await _upsertMarkerAnnotation(
            manager: pointManager,
            annotation: previousTargetAnnotation,
            location: widget.targetLocation,
            image: _targetMarkerImage,
            iconSize: targetIsCustomMarker ? .72 * 2 : .5,
            iconOffset: targetIsCustomMarker ? null : const [0.0, -54.0],
          );
        }
      } on PlatformException catch (error, stackTrace) {
        if (mounted && generation == _overlayGeneration) {
          _showMapError(
            'Não foi possível atualizar os marcadores do mapa.',
            error,
            stackTrace,
          );
        }
      }
    });
  }

  Future<PointAnnotation?> _upsertMarkerAnnotation({
    required PointAnnotationManager manager,
    required PointAnnotation? annotation,
    required LatLng? location,
    required Uint8List? image,
    required double iconSize,
    required List<double?>? iconOffset,
  }) async {
    if (location == null || image == null) {
      if (annotation != null) await manager.delete(annotation);
      return null;
    }

    if (annotation == null) {
      return _createMarkerAnnotation(
        manager: manager,
        location: location,
        image: image,
        iconSize: iconSize,
        iconOffset: iconOffset,
      );
    }

    annotation
      ..geometry = _point(location)
      ..image = image
      ..iconSize = iconSize
      ..iconAnchor = IconAnchor.CENTER
      ..iconOffset = iconOffset;
    await manager.update(annotation);
    return annotation;
  }

  Future<PointAnnotation?> _createMarkerAnnotation({
    required PointAnnotationManager manager,
    required LatLng? location,
    required Uint8List? image,
    required double iconSize,
    required List<double?>? iconOffset,
  }) {
    if (location == null || image == null) return Future.value(null);
    return manager.create(
      PointAnnotationOptions(
        geometry: _point(location),
        image: image,
        iconSize: iconSize,
        iconAnchor: IconAnchor.CENTER,
        iconOffset: iconOffset,
      ),
    );
  }

  void _scheduleRouteGeometryUpdate() {
    _routeGeometryUpdatePending = true;
    if (_routeGeometryUpdateInProgress) return;
    unawaited(_flushRouteGeometryUpdates());
  }

  Future<void> _flushRouteGeometryUpdates() async {
    _routeGeometryUpdateInProgress = true;
    try {
      while (_routeGeometryUpdatePending) {
        _routeGeometryUpdatePending = false;
        await _updateRouteGeometry();
      }
    } finally {
      _routeGeometryUpdateInProgress = false;
      if (_routeGeometryUpdatePending) _scheduleRouteGeometryUpdate();
    }
  }

  Future<void> _updateRouteGeometry() =>
      _annotationOperationQueue.run(() async {
        final generation = _overlayGeneration;
        final lineManager = _polylineAnnotationManager;
        if (!mounted ||
            generation != _overlayGeneration ||
            !_styleLoaded ||
            lineManager == null) {
          return;
        }

        try {
          final routePoints = widget.routePoints;
          if (routePoints.length < 2) {
            for (final annotation in [
              _routeHaloAnnotation,
              _routeOutlineAnnotation,
              _routeCoreAnnotation,
            ]) {
              if (annotation != null) await lineManager.delete(annotation);
              if (!mounted || generation != _overlayGeneration) return;
            }
            _routeHaloAnnotation = null;
            _routeOutlineAnnotation = null;
            _routeCoreAnnotation = null;
            return;
          }

          final geometry = LineString(
            coordinates: routePoints
                .map((point) => Position(point.longitude, point.latitude))
                .toList(growable: false),
          );
          final color = widget.routeColor.toARGB32();

          final halo = _routeHaloAnnotation;
          if (halo == null) {
            _routeHaloAnnotation = await lineManager.create(
              PolylineAnnotationOptions(
                geometry: geometry,
                lineColor: color,
                lineOpacity: .2,
                lineWidth: 16,
                lineJoin: LineJoin.ROUND,
              ),
            );
          } else {
            halo
              ..geometry = geometry
              ..lineColor = color
              ..lineOpacity = .2
              ..lineWidth = 16;
            await lineManager.update(halo);
          }
          if (!mounted || generation != _overlayGeneration) return;

          final outline = _routeOutlineAnnotation;
          if (outline == null) {
            _routeOutlineAnnotation = await lineManager.create(
              PolylineAnnotationOptions(
                geometry: geometry,
                lineColor: AppAppearance.paletteWhite.toARGB32(),
                lineWidth: 10,
                lineJoin: LineJoin.ROUND,
              ),
            );
          } else {
            outline
              ..geometry = geometry
              ..lineWidth = 10;
            await lineManager.update(outline);
          }
          if (!mounted || generation != _overlayGeneration) return;

          final core = _routeCoreAnnotation;
          if (core == null) {
            _routeCoreAnnotation = await lineManager.create(
              PolylineAnnotationOptions(
                geometry: geometry,
                lineColor: color,
                lineWidth: 6,
                lineJoin: LineJoin.ROUND,
              ),
            );
          } else {
            core
              ..geometry = geometry
              ..lineColor = color
              ..lineWidth = 6;
            await lineManager.update(core);
          }
        } on PlatformException catch (error, stackTrace) {
          if (mounted && generation == _overlayGeneration) {
            _showMapError(
              'Não foi possível atualizar o traçado do mapa.',
              error,
              stackTrace,
            );
          }
        }
      });

  Future<void> _updateRouteColor() => _annotationOperationQueue.run(() async {
    final generation = _overlayGeneration;
    final lineManager = _polylineAnnotationManager;
    final halo = _routeHaloAnnotation;
    final core = _routeCoreAnnotation;
    if (!mounted || lineManager == null || halo == null || core == null) return;

    try {
      final color = widget.routeColor.toARGB32();
      halo.lineColor = color;
      core.lineColor = color;
      await lineManager.update(halo);
      if (!mounted || generation != _overlayGeneration) return;
      await lineManager.update(core);
    } on PlatformException catch (error, stackTrace) {
      if (mounted && generation == _overlayGeneration) {
        _showMapError(
          'Não foi possível atualizar a cor da orientação.',
          error,
          stackTrace,
        );
      }
    }
  });

  void _scheduleRouteColorUpdate() {
    _routeColorUpdatePending = true;
    if (_routeColorUpdateInProgress) return;
    unawaited(_flushRouteColorUpdates());
  }

  Future<void> _flushRouteColorUpdates() async {
    _routeColorUpdateInProgress = true;
    try {
      while (_routeColorUpdatePending) {
        _routeColorUpdatePending = false;
        await _updateRouteColor();
      }
    } finally {
      _routeColorUpdateInProgress = false;
      if (_routeColorUpdatePending) _scheduleRouteColorUpdate();
    }
  }

  void _retryMap() {
    setState(() {
      _overlayGeneration++;
      _mapWidgetKey = UniqueKey();
      _mapboxMap = null;
      _pointAnnotationManager = null;
      _polylineAnnotationManager = null;
      _passengerMarkerAnnotation = null;
      _targetMarkerAnnotation = null;
      _routeHaloAnnotation = null;
      _routeOutlineAnnotation = null;
      _routeCoreAnnotation = null;
      _styleLoaded = false;
      _cameraInitialized = false;
      _loading = true;
      _errorMessage = null;
      _initialViewport = _createInitialViewport(widget);
    });
  }

  Widget _statusCard({required String message, bool canRetry = false}) =>
      Center(
        child: Container(
          margin: const EdgeInsets.all(24),
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: AppAppearance.paletteWhite.withValues(alpha: .96),
            borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
            boxShadow: const [AppAppearance.componentShadow18],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.map_outlined,
                color: BrandColors.primary,
                size: 32,
              ),
              const SizedBox(height: 10),
              Text(message, textAlign: TextAlign.center),
              if (canRetry) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: _retryMap,
                  child: const Text('Tentar novamente'),
                ),
              ],
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    if (!widget.showMap) {
      return const ColoredBox(color: AppAppearance.rideRadarMapFallbackSurface);
    }
    if (!ApiConfig.hasMapboxToken) {
      return _statusCard(
        message:
            'Mapa 3D indisponível. Configure MAPBOX_PUBLIC_TOKEN no build do aplicativo.',
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        MapWidget(
          key: _mapWidgetKey,
          styleUri: MapboxStyles.STANDARD,
          viewport: _initialViewport,
          onMapCreated: _onMapCreated,
          onStyleLoadedListener: _onStyleLoaded,
          onMapLoadedListener: _onMapLoaded,
          onMapLoadErrorListener: _onMapLoadError,
        ),
        if (_loading && _errorMessage == null)
          IgnorePointer(
            child: Container(
              color: AppAppearance.paletteWhite.withValues(alpha: .34),
              alignment: Alignment.center,
              child: const CircularProgressIndicator(),
            ),
          ),
        if (_errorMessage case final message?)
          _statusCard(message: message, canRetry: true),
      ],
    );
  }
}
