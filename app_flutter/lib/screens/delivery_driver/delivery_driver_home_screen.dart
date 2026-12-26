import 'dart:async';

import '../../widgets/skeleton.dart';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/auth_provider.dart';
import '../../services/maps_service.dart';
import '../../services/last_visited_route_service.dart';
import '../../services/push_service.dart';
import '../../services/store_service.dart';
import '../../services/live_location_session.dart';
import '../../services/driver_offer_voice_assistant.dart';
import '../../services/driver_offer_notification.dart';
import '../../services/ride_offer_voice_scripts.dart';
import '../../services/tts_service.dart';
import '../../services/gps_tracking_service.dart';
import '../../services/ws_service.dart';
import '../../theme/app_appearance.dart';
import '../../theme/provider_theme.dart';
import '../../utils/app_logger.dart';
import '../../utils/perf_monitor.dart';
import '../../utils/geo_distance.dart';
import '../../widgets/app_ui/app_dialog.dart';
import '../../widgets/app_ui/point_tender_selection_page.dart';
import '../../widgets/osm_map.dart';
import '../../widgets/optimized_network_image.dart';
import '../../widgets/driver_navigation_bar.dart';
import '../../widgets/swipe_to_confirm_button.dart';
import '../../widgets/store_order_chat_screen.dart';

class DeliveryDriverHomeScreen extends StatefulWidget {
  const DeliveryDriverHomeScreen({
    super.key,
    this.showMapTiles = true,
    this.initialVoiceOrderId,
  });

  final bool showMapTiles;
  final String? initialVoiceOrderId;

  @override
  State<DeliveryDriverHomeScreen> createState() =>
      _DeliveryDriverHomeScreenState();
}

class _DeliveryDriverHomeScreenState extends State<DeliveryDriverHomeScreen>
    with WidgetsBindingObserver {
  late final StoreService _service;
  late final MapsService _maps;
  final LiveLocationSession _liveLocationSession = LiveLocationSession();
  final Map<String, WsService> _deliveryLocationSockets = {};
  final MapController _mapController = MapController();
  final MapController _offerMapController = MapController();
  final AudioPlayer _offerAudioPlayer = AudioPlayer();
  final AudioPlayer _voicePromptPlayer = AudioPlayer();
  final DriverOfferVoiceAssistant _offerVoiceAssistant =
      DriverOfferVoiceAssistant();
  final Set<String> _voiceAnnouncementStartedIds = {};
  Timer? _offerExpiryTimer;
  Timer? _locationTimer;
  Duration _locationPollingInterval = const Duration(seconds: 20);
  Timer? _gpsSimulationTimer;
  Timer? _refreshTimer;
  bool _locationSyncing = false;
  bool _simulatingGps = false;
  bool _hasCenteredOnDriver = false;
  bool _deliveryRouteLoading = false;
  String? _manuallyMovedDeliveryAssignmentId;
  int _deliveryRouteGeneration = 0;
  List<LatLng> _deliveryRoute = const [];
  LatLng? _deliveryRouteOrigin;
  String? _deliveryRouteStageKey;
  StreamSubscription<Map<String, dynamic>>? _storeDeliveryOfferSubscription;
  List<Map<String, dynamic>> _invitations = const [];
  List<Map<String, dynamic>> _deliveries = const [];
  final Set<String> _seenDeliveryOfferIds = {};
  Map<String, dynamic>? _pendingDeliveryOffer;
  Map<String, dynamic>? _profile;
  Map<String, dynamic> _earnings = const {};
  LatLng? _currentLocation;
  String? _simulatedGpsHoldAssignmentId;
  bool _available = false;
  bool _loading = true;
  bool _refreshing = false;
  bool _refreshRequested = false;
  bool _dynamicIslandExpanded = false;
  bool _deliveryOfferResponding = false;
  bool _offerAudioReady = false;
  String? _pointPaymentLoadingAssignmentId;
  String? _offerSoundAssignmentId;
  String? _voiceTargetOrderId;
  String? _activeVoiceAssignmentId;
  String? _offerVoiceStatusAssignmentId;
  String? _offerVoiceStatus;
  String? _focusedDeliveryStageKey;
  int _selectedTab = 0;
  String? _error;
  String? _earningsError;
  bool _startupRouteRestoreChecked = false;

  @override
  void initState() {
    super.initState();
    _voiceTargetOrderId = widget.initialVoiceOrderId?.trim();
    if (_voiceTargetOrderId?.isEmpty == true) _voiceTargetOrderId = null;
    WidgetsBinding.instance.addObserver(this);
    _service = StoreService(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    _maps = MapsService(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    _storeDeliveryOfferSubscription = PushService.storeDeliveryOfferEvents
        .listen((_) => unawaited(_refreshInvitationsAndDeliveries()));
    unawaited(_load());
    _refreshTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      PerfMonitor.countEvent('timer.delivery.refresh_tick');
      unawaited(_refreshInvitationsAndDeliveries());
    });
    _locationTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      PerfMonitor.countEvent('timer.delivery.location_tick');
      _syncLocation();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _storeDeliveryOfferSubscription?.cancel();
    _locationTimer?.cancel();
    _gpsSimulationTimer?.cancel();
    _refreshTimer?.cancel();
    _offerExpiryTimer?.cancel();
    for (final socket in _deliveryLocationSockets.values) {
      socket.dispose();
    }
    _mapController.dispose();
    _offerMapController.dispose();
    unawaited(_offerAudioPlayer.dispose());
    unawaited(_voicePromptPlayer.dispose());
    unawaited(_offerVoiceAssistant.dispose());
    unawaited(TtsService.instance.stop());
    _maps.dispose();
    _service.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant DeliveryDriverHomeScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialVoiceOrderId != oldWidget.initialVoiceOrderId) {
      _voiceTargetOrderId = widget.initialVoiceOrderId?.trim();
      if (_voiceTargetOrderId?.isEmpty == true) _voiceTargetOrderId = null;
      _pendingDeliveryOffer = null;
      unawaited(_stopDeliveryOfferSound());
      if (_voiceTargetOrderId?.isNotEmpty == true) {
        unawaited(_refreshInvitationsAndDeliveries());
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _refreshTimer ??= Timer.periodic(const Duration(seconds: 30), (_) {
        PerfMonitor.countEvent('timer.delivery.refresh_tick');
        unawaited(_refreshInvitationsAndDeliveries());
      });
      _locationTimer ??= Timer.periodic(_locationPollingInterval, (_) {
        PerfMonitor.countEvent('timer.delivery.location_tick');
        _syncLocation();
      });
      unawaited(_refreshInvitationsAndDeliveries());
      unawaited(_syncLocation());
    } else {
      _refreshTimer?.cancel();
      _refreshTimer = null;
      _locationTimer?.cancel();
      _locationTimer = null;
      if ((state == AppLifecycleState.paused ||
              state == AppLifecycleState.detached) &&
          _activeVoiceAssignmentId != null) {
        final assignmentId = _activeVoiceAssignmentId!;
        _activeVoiceAssignmentId = null;
        _offerVoiceStatusAssignmentId = assignmentId;
        _offerVoiceStatus = 'Voz pausada. Use os botões da oferta.';
        unawaited(_offerVoiceAssistant.stop());
        unawaited(TtsService.instance.stop());
      }
      unawaited(_offerAudioPlayer.pause());
    }
  }

  Future<void> _load() async {
    await _refresh(includeAvailability: true, showLoading: true);
  }

  Future<void> _refreshInvitationsAndDeliveries() async {
    await _refresh();
  }

  void _syncLocationPolling() {
    final interval = _deliveries.any((item) => item['status'] == 'PICKED_UP')
        ? const Duration(seconds: 5)
        : const Duration(seconds: 20);
    if (_locationPollingInterval == interval) return;
    _locationTimer?.cancel();
    _locationPollingInterval = interval;
    _locationTimer = Timer.periodic(interval, (_) {
      PerfMonitor.countEvent('timer.delivery.location_tick');
      _syncLocation();
    });
  }

  Future<void> _refresh({
    bool includeAvailability = false,
    bool showLoading = false,
  }) async {
    if (_refreshing) {
      _refreshRequested = true;
      return;
    }
    _refreshing = true;
    if (showLoading) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final invitationsFuture = _service.getDeliveryDriverInvitations();
      final deliveriesFuture = _service.getDeliveryDriverDeliveries();
      final earningsFuture = _loadTodayEarnings();
      final availabilityFuture = includeAvailability
          ? _service.getDeliveryDriverAvailability()
          : null;
      final profileFuture = includeAvailability
          ? _service.getDeliveryDriverProfile()
          : null;
      await Future.wait<Object?>([
        invitationsFuture,
        deliveriesFuture,
        earningsFuture,
        ?availabilityFuture,
        ?profileFuture,
      ]);
      final invitations = await invitationsFuture;
      final deliveries = await deliveriesFuture;
      final earnings = await earningsFuture;
      final available = availabilityFuture == null
          ? null
          : await availabilityFuture;
      final profile = profileFuture == null ? null : await profileFuture;
      if (!mounted) return;
      final activeDelivery = _findActiveDelivery(deliveries);
      final activeDeliveryStageKey = activeDelivery == null
          ? null
          : '${activeDelivery['assignmentId']}:${activeDelivery['status']}';
      final deliveryStageChanged =
          activeDeliveryStageKey != _focusedDeliveryStageKey;
      final focusActiveDelivery =
          activeDeliveryStageKey != null &&
          activeDeliveryStageKey != _focusedDeliveryStageKey;
      setState(() {
        _invitations = invitations;
        _deliveries = deliveries;
        final offeredAssignmentIds = deliveries
            .where((delivery) => delivery['status'] == 'OFFERED')
            .map((delivery) => delivery['assignmentId']?.toString())
            .whereType<String>()
            .toSet();
        _voiceAnnouncementStartedIds.removeWhere(
          (assignmentId) => !offeredAssignmentIds.contains(assignmentId),
        );
        if (deliveryStageChanged) {
          _deliveryRoute = const [];
          _deliveryRouteOrigin = null;
          _deliveryRouteStageKey = null;
        }
        if (activeDelivery != null) _selectedTab = 0;
        if (earnings.value != null) _earnings = earnings.value!;
        _earningsError = earnings.error;
        if (available != null) _available = available;
        if (profile != null) _profile = profile;
        _loading = false;
        _error = null;
      });
      _syncLocationPolling();
      _syncDeliveryLocationSockets();
      _focusedDeliveryStageKey = activeDeliveryStageKey;
      if (deliveryStageChanged) {
        _deliveryRouteGeneration++;
        _deliveryRouteLoading = false;
      }
      if (focusActiveDelivery) _focusActiveDelivery();
      final currentLocation = _currentLocation;
      if (deliveryStageChanged &&
          activeDelivery != null &&
          currentLocation != null) {
        unawaited(_refreshDeliveryRoute(currentLocation));
      }
      if (_available && _verified) unawaited(_syncLocation());
      _showNextDeliveryOffer();
      if (_deliveries.any((item) => item['status'] == 'PICKED_UP')) {
        await _syncLocation();
      }
      if (!mounted) return;
      if (!_startupRouteRestoreChecked) {
        _startupRouteRestoreChecked = true;
        unawaited(
          LastVisitedRouteService.instance.restoreAtHome(
            context,
            hasActiveOperation:
                _error != null ||
                activeDelivery != null ||
                _pendingDeliveryOffer != null,
          ),
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    } finally {
      _refreshing = false;
      if (_refreshRequested && mounted) {
        _refreshRequested = false;
        unawaited(_refreshInvitationsAndDeliveries());
      }
    }
  }

  Future<({Map<String, dynamic>? value, String? error})>
  _loadTodayEarnings() async {
    final now = DateTime.now();
    final dayStart = DateTime(now.year, now.month, now.day);
    final dayEnd = DateTime(now.year, now.month, now.day + 1);
    try {
      return (
        value: await _service.getDeliveryDriverEarnings(
          dayStart: dayStart,
          dayEnd: dayEnd,
        ),
        error: null,
      );
    } catch (error) {
      return (value: null, error: error.toString());
    }
  }

  Future<void> _setAvailability(bool available) async {
    final previous = _available;
    setState(() => _available = available);
    try {
      await _service.setDeliveryDriverAvailability(available);
      if (available) await _syncLocation();
      if (mounted && !available) await _refresh();
    } catch (error) {
      if (!mounted) return;
      setState(() => _available = previous);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(error.toString())));
    }
  }

  Future<void> _syncLocation() async {
    final hasPickedUpDelivery = _pickedUpDelivery != null;
    final activeAssignmentId = _activeDelivery?['assignmentId']?.toString();
    if (_simulatingGps ||
        (_simulatedGpsHoldAssignmentId != null &&
            _simulatedGpsHoldAssignmentId == activeAssignmentId) ||
        _locationSyncing ||
        !(_available && _verified) && !hasPickedUpDelivery) {
      return;
    }
    _locationSyncing = true;
    try {
      final permission = await GpsTrackingService.shared
          .requestPermissionIfDenied();
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        throw StateError(
          'Permissão de localização necessária para ficar online.',
        );
      }
      final position = await GpsTrackingService.shared.getCurrentPosition();
      if (_simulatingGps) return;
      final location = LatLng(position.latitude, position.longitude);
      final shouldCenterMap = !_hasCenteredOnDriver;
      if (mounted) {
        setState(() => _currentLocation = location);
      } else {
        _currentLocation = location;
      }
      if (shouldCenterMap) {
        _hasCenteredOnDriver = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          try {
            _mapController.move(location, 15);
          } catch (error, stack) {
            AppLogger.warn(
              'DeliveryDriver',
              'Não foi possível centralizar o mapa na localização atual.',
              error: error,
              stack: stack,
            );
          }
        });
      }
      unawaited(_refreshDeliveryRoute(location));
      await _publishDeliveryLocation(
        lat: position.latitude,
        lng: position.longitude,
        capturedAt: position.timestamp,
        accuracyM: position.accuracy,
        speedMps: position.speed,
        headingDeg: position.heading,
      );
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = 'Não foi possível atualizar sua localização: $error',
        );
      }
    } finally {
      _locationSyncing = false;
    }
  }

  List<Map<String, dynamic>> get _pickedUpDeliveries => _deliveries
      .where((delivery) => delivery['status'] == 'PICKED_UP')
      .toList(growable: false);

  void _syncDeliveryLocationSockets() {
    final orderIds = _pickedUpDeliveries
        .map((delivery) => delivery['orderId']?.toString())
        .whereType<String>()
        .where((orderId) => orderId.isNotEmpty)
        .toSet();
    for (final entry in _deliveryLocationSockets.entries.toList()) {
      if (!orderIds.contains(entry.key)) {
        entry.value.dispose();
        _deliveryLocationSockets.remove(entry.key);
      }
    }

    final auth = context.read<AuthProvider>();
    for (final orderId in orderIds) {
      if (_deliveryLocationSockets.containsKey(orderId)) continue;
      final socket = WsService(
        tokenProvider: () => auth.token,
        serviceId: orderId,
        scopeType: 'STORE_DELIVERY',
      );
      _deliveryLocationSockets[orderId] = socket;
      socket.connect();
    }
  }

  Map<String, dynamic>? get _pickedUpDelivery {
    final deliveries = _pickedUpDeliveries;
    return deliveries.isEmpty ? null : deliveries.first;
  }

  Future<void> _publishDeliveryLocation({
    required double lat,
    required double lng,
    required DateTime capturedAt,
    double accuracyM = 100,
    double? speedMps,
    double? headingDeg,
  }) async {
    final sample = _liveLocationSession.createSample(
      lat: lat,
      lng: lng,
      capturedAt: capturedAt,
      accuracyM: accuracyM,
      speedMps: speedMps,
      headingDeg: headingDeg,
    );
    final activeDeliveries = _pickedUpDeliveries;
    if (activeDeliveries.isNotEmpty) {
      _syncDeliveryLocationSockets();
      for (final delivery in activeDeliveries) {
        final orderId = delivery['orderId']?.toString();
        final socket = orderId == null
            ? null
            : _deliveryLocationSockets[orderId];
        if (socket == null || !socket.sendLocation(sample)) {
          throw StateError(
            'WebSocket da entrega indisponível para enviar GPS.',
          );
        }
      }
      return;
    }

    await _service.updateDeliveryDriverLocation(
      lat,
      lng,
      locationMetadata: sample,
    );
  }

  Future<void> _refreshDeliveryRoute(LatLng origin) async {
    final delivery = _activeDelivery;
    final target = _mapTarget;
    if (delivery == null || target == null || _deliveryRouteLoading) return;

    final assignmentId = delivery['assignmentId']?.toString();
    final status = delivery['status']?.toString();
    if (assignmentId == null || status == null) return;
    final stageKey = '$assignmentId:$status';
    if (_deliveryRouteStageKey == stageKey &&
        _deliveryRouteOrigin != null &&
        distanceBetweenMeters(_deliveryRouteOrigin!, origin) < 150) {
      return;
    }

    _deliveryRouteLoading = true;
    final generation = ++_deliveryRouteGeneration;
    try {
      final points = await _maps.getRoute(
        originLat: origin.latitude,
        originLng: origin.longitude,
        destLat: target.latitude,
        destLng: target.longitude,
      );
      final route = points
          .map((point) => LatLng(point.lat, point.lng))
          .toList();
      if (!mounted || generation != _deliveryRouteGeneration) return;
      setState(() {
        _deliveryRoute = route.length >= 2 ? route : [origin, target];
        _deliveryRouteOrigin = origin;
        _deliveryRouteStageKey = stageKey;
      });
    } catch (error, stack) {
      AppLogger.warn(
        'DeliveryDriver',
        'Não foi possível atualizar a rota da entrega.',
        error: error,
        stack: stack,
      );
      if (mounted && generation == _deliveryRouteGeneration) {
        setState(() {
          _deliveryRoute = [origin, target];
          _deliveryRouteOrigin = origin;
          _deliveryRouteStageKey = stageKey;
        });
      }
    } finally {
      if (generation == _deliveryRouteGeneration) {
        _deliveryRouteLoading = false;
      }
    }
  }

  Future<void> _startGpsSimulation(Map<String, dynamic> delivery) async {
    if (!kDebugMode || _simulatingGps) return;
    final status = delivery['status']?.toString();
    if (status != 'ASSIGNED' && status != 'PICKED_UP') return;

    final assignmentId = delivery['assignmentId']?.toString();
    final destinationLat = status == 'ASSIGNED'
        ? delivery['storeLat']
        : delivery['destinationLat'];
    final destinationLng = status == 'ASSIGNED'
        ? delivery['storeLng']
        : delivery['destinationLng'];
    if (assignmentId == null ||
        destinationLat is! num ||
        destinationLng is! num) {
      return;
    }

    if (_currentLocation == null) await _syncLocation();
    final origin = _currentLocation;
    if (origin == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Ative sua localização para iniciar a simulação.'),
          ),
        );
      }
      return;
    }

    final destination = LatLng(
      destinationLat.toDouble(),
      destinationLng.toDouble(),
    );
    setState(() {
      _simulatingGps = true;
      _simulatedGpsHoldAssignmentId = null;
    });

    List<MapPoint> routePoints;
    try {
      routePoints = await _maps.getRoute(
        originLat: origin.latitude,
        originLng: origin.longitude,
        destLat: destination.latitude,
        destLng: destination.longitude,
      );
    } catch (error) {
      if (mounted) {
        setState(() {
          _simulatingGps = false;
          _error = 'Não foi possível carregar a rota: $error';
        });
      }
      return;
    }
    var route = routePoints
        .map((point) => LatLng(point.lat, point.lng))
        .toList();
    if (route.length < 2) route = [origin, destination];
    if (!mounted) return;

    final stillActive = _deliveries.any(
      (item) =>
          item['assignmentId']?.toString() == assignmentId &&
          item['status'] == status,
    );
    if (!stillActive) {
      setState(() => _simulatingGps = false);
      return;
    }

    const interval = Duration(milliseconds: 100);
    const speedKmH = 240.0;
    final advanceMeters = speedKmH / 3.6 * interval.inMilliseconds / 1000;
    var segmentIndex = 0;
    var traveledMeters = 0.0;
    var syncing = false;
    var reachedDestination = false;
    DateTime? lastSyncAt;
    LatLng? pendingLocation;
    late final Timer timer;

    Future<void> syncSimulatedLocation(LatLng location) async {
      if (syncing) {
        pendingLocation = location;
        return;
      }
      syncing = true;
      var nextLocation = location;
      try {
        while (true) {
          pendingLocation = null;
          await _publishDeliveryLocation(
            lat: nextLocation.latitude,
            lng: nextLocation.longitude,
            capturedAt: DateTime.now().toUtc(),
          );
          final queuedLocation = pendingLocation;
          if (queuedLocation == null) break;
          nextLocation = queuedLocation;
        }
      } catch (error) {
        timer.cancel();
        if (mounted) {
          setState(() {
            _simulatingGps = false;
            _error = 'Não foi possível enviar a localização simulada: $error';
          });
        }
      } finally {
        syncing = false;
        if (reachedDestination && mounted && _simulatingGps) {
          setState(() => _simulatingGps = false);
        }
      }
    }

    _gpsSimulationTimer?.cancel();
    timer = Timer.periodic(interval, (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final stillInStage = _deliveries.any(
        (item) =>
            item['assignmentId']?.toString() == assignmentId &&
            item['status'] == status,
      );
      if (!stillInStage) {
        timer.cancel();
        setState(() => _simulatingGps = false);
        return;
      }

      traveledMeters += advanceMeters;
      while (segmentIndex < route.length - 2) {
        final segmentLength = distanceBetweenMeters(
          route[segmentIndex],
          route[segmentIndex + 1],
        );
        if (traveledMeters < segmentLength) break;
        traveledMeters -= segmentLength;
        segmentIndex++;
      }
      final from = route[segmentIndex];
      final to = route[segmentIndex + 1];
      final segmentLength = distanceBetweenMeters(from, to);
      final progress = segmentLength == 0
          ? 1.0
          : (traveledMeters / segmentLength).clamp(0.0, 1.0).toDouble();
      final reached = segmentIndex == route.length - 2 && progress >= 1;
      final location = reached
          ? route.last
          : LatLng(
              from.latitude + (to.latitude - from.latitude) * progress,
              from.longitude + (to.longitude - from.longitude) * progress,
            );
      setState(() {
        _currentLocation = location;
        if (reached) {
          _simulatedGpsHoldAssignmentId = assignmentId;
        }
      });
      _mapController.move(location, 16);

      final now = DateTime.now();
      if (reached ||
          lastSyncAt == null ||
          now.difference(lastSyncAt!) >= const Duration(seconds: 1)) {
        lastSyncAt = now;
        unawaited(syncSimulatedLocation(location));
      }
      if (reached) {
        reachedDestination = true;
        timer.cancel();
      }
    });
    _gpsSimulationTimer = timer;
  }

  Future<void> _act(
    String assignmentId,
    String action, {
    bool needsPin = false,
  }) async {
    String? pin;
    if (needsPin) {
      pin = await showAppFullscreenModal<String>(
        context: context,
        builder: (_) => _DeliveryPinDialog(action: action),
      );
      if (pin == null) return;
    }
    try {
      await _service.updateDeliveryAssignment(assignmentId, action, pin: pin);
      await _refresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _requestStorePointPayment(Map<String, dynamic> delivery) async {
    final assignmentId = delivery['assignmentId']?.toString() ?? '';
    if (assignmentId.isEmpty || _pointPaymentLoadingAssignmentId != null) {
      return;
    }
    final pointTender = await showPointTenderSelectionPage(context: context);
    if (pointTender == null || !mounted) return;
    setState(() => _pointPaymentLoadingAssignmentId = assignmentId);
    try {
      final result = await _service.requestDeliveryDriverPointPayment(
        assignmentId,
        pointTender: pointTender,
      );
      final paymentStatus = result['paymentStatus'] as String;
      if (!mounted) return;
      setState(() {
        _deliveries = [
          for (final existing in _deliveries)
            if (existing['assignmentId'] == assignmentId)
              {
                ...existing,
                'paymentStatus': paymentStatus,
                'pointTender': pointTender,
              }
            else
              existing,
        ];
      });
      final tenderLabel = switch (pointTender) {
        'DEBIT' => 'débito',
        'CREDIT' => 'crédito',
        _ => 'Pix',
      };
      final message = switch (paymentStatus) {
        'PAID' => 'Pagamento confirmado na maquininha Point.',
        'FAILED' => 'Cobrança não aprovada. Você pode tentar novamente.',
        _ =>
          'Cobrança enviada via $tenderLabel. Aguarde o pagamento na maquininha.',
      };
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
      await _refresh();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _pointPaymentLoadingAssignmentId = null);
    }
  }

  Future<void> _answerInvitation(
    Map<String, dynamic> invitation,
    bool accept,
  ) async {
    final confirmed = await showAppFullscreenModal<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(accept ? 'Aceitar convite?' : 'Recusar convite?'),
        content: Text(
          accept
              ? 'Deseja vincular-se à loja ${invitation['storeName'] ?? 'Loja'} '
                    'e receber ofertas de entrega?'
              : 'Tem certeza de que deseja recusar o convite da loja '
                    '${invitation['storeName'] ?? 'Loja'}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Voltar'),
          ),
          if (accept)
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Confirmar'),
            )
          else
            TextButton(
              style: AppAppearance.dangerTextButtonStyle(context),
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Recusar convite'),
            ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _service.answerDeliveryInvitation(
        invitation['id'] as String,
        accept,
      );
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  void _showNextDeliveryOffer() {
    if (!mounted) return;
    final targetOrderId = _voiceTargetOrderId;
    if (targetOrderId != null) {
      for (final delivery in _deliveries) {
        if (delivery['status'] == 'OFFERED' &&
            delivery['orderId']?.toString() == targetOrderId) {
          _voiceTargetOrderId = null;
          _openDeliveryOffer(delivery);
          return;
        }
      }
      // Mantém o pedido da notificação até ele aparecer ou expirar.
      // Não seleciona automaticamente outra entrega com o ID errado.
      return;
    }
    final currentAssignmentId = _pendingDeliveryOffer?['assignmentId']
        ?.toString();
    if (currentAssignmentId != null) {
      Map<String, dynamic>? refreshedOffer;
      for (final delivery in _deliveries) {
        if (delivery['assignmentId']?.toString() == currentAssignmentId &&
            delivery['status'] == 'OFFERED') {
          refreshedOffer = delivery;
          break;
        }
      }
      if (refreshedOffer != null) {
        _pendingDeliveryOffer = refreshedOffer;
        unawaited(_syncDeliveryOfferSound());
        return;
      }
      _pendingDeliveryOffer = null;
      unawaited(_stopDeliveryOfferSound());
    }

    Map<String, dynamic>? nextOffer;
    for (final delivery in _deliveries) {
      final assignmentId = delivery['assignmentId']?.toString();
      if (delivery['status'] == 'OFFERED' &&
          assignmentId != null &&
          !_seenDeliveryOfferIds.contains(assignmentId)) {
        nextOffer = delivery;
        _seenDeliveryOfferIds.add(assignmentId);
        break;
      }
    }
    if (nextOffer == null) return;
    setState(() => _pendingDeliveryOffer = nextOffer);
    _watchDeliveryOfferExpiry(nextOffer);
    unawaited(_syncDeliveryOfferSound());
  }

  void _watchDeliveryOfferExpiry(Map<String, dynamic> offer) {
    _offerExpiryTimer?.cancel();
    final assignmentId = offer['assignmentId']?.toString();
    final expiry = DateTime.tryParse(offer['offerExpiresAt']?.toString() ?? '');
    if (assignmentId == null || expiry == null) return;
    _offerExpiryTimer = Timer.periodic(const Duration(seconds: 2), (timer) {
      if (!mounted ||
          _pendingDeliveryOffer?['assignmentId']?.toString() != assignmentId) {
        timer.cancel();
        return;
      }
      if (_deliveryOfferResponding || expiry.isAfter(DateTime.now())) return;
      timer.cancel();
      setState(() => _pendingDeliveryOffer = null);
      _activeVoiceAssignmentId = null;
      _offerVoiceStatusAssignmentId = null;
      _offerVoiceStatus = null;
      unawaited(_stopDeliveryOfferSound());
      unawaited(_offerVoiceAssistant.stop());
      unawaited(TtsService.instance.stop());
      _activeVoiceAssignmentId = null;
      unawaited(_refreshInvitationsAndDeliveries());
    });
  }

  Future<void> _syncDeliveryOfferSound() async {
    final offer = _pendingDeliveryOffer;
    final assignmentId = offer?['assignmentId']?.toString();
    if (assignmentId == null || _deliveryOfferResponding) {
      await _stopDeliveryOfferSound();
      return;
    }
    final expiry = DateTime.tryParse(
      offer?['offerExpiresAt']?.toString() ?? '',
    );
    if (expiry != null && !expiry.isAfter(DateTime.now())) {
      _offerExpiryTimer?.cancel();
      await _stopDeliveryOfferSound();
      await _offerVoiceAssistant.stop();
      await TtsService.instance.stop();
      _activeVoiceAssignmentId = null;
      if (mounted) {
        setState(() => _pendingDeliveryOffer = null);
        unawaited(_refreshInvitationsAndDeliveries());
      }
      return;
    }
    if (_activeVoiceAssignmentId == assignmentId) {
      _offerSoundAssignmentId = assignmentId;
      await _stopDeliveryOfferSound();
      return;
    }
    if (_offerSoundAssignmentId == assignmentId && _offerAudioPlayer.playing) {
      return;
    }
    _offerSoundAssignmentId = assignmentId;
    if (_voiceAnnouncementStartedIds.add(assignmentId)) {
      _activeVoiceAssignmentId = assignmentId;
      await _announceDeliveryOfferAndListen(offer!);
      return;
    }
    try {
      if (!_offerAudioReady) {
        await _offerAudioPlayer.setAsset('assets/notificacao.mp3');
        await _offerAudioPlayer.setLoopMode(LoopMode.one);
        _offerAudioReady = true;
      }
      if (!mounted ||
          _pendingDeliveryOffer?['assignmentId']?.toString() != assignmentId) {
        return;
      }
      await _offerAudioPlayer.play();
    } catch (error) {
      if (mounted) {
        AppLogger.warn(
          'DeliveryDriverHome',
          'Não foi possível tocar alerta da entrega: $error',
        );
      }
    }
  }

  Future<void> _stopDeliveryOfferSound() async {
    _offerSoundAssignmentId = null;
    await _offerAudioPlayer.pause();
  }

  Future<void> _playDeliveryVoicePromptBeep() async {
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
        'DeliveryDriverHome',
        'Não foi possível tocar o bip de comando de voz.',
        error: error,
      );
    }
  }

  Future<void> _announceDeliveryOfferAndListen(
    Map<String, dynamic> offer,
  ) async {
    final assignmentId = offer['assignmentId']?.toString() ?? '';
    if (assignmentId.isEmpty) return;
    _offerVoiceStatusAssignmentId = assignmentId;
    _offerVoiceStatus = 'Lendo os dados da oferta...';
    if (mounted) setState(() {});
    await _offerVoiceAssistant.stop();
    await _stopDeliveryOfferSound();

    final feeValue = offer['courierFeeCents'];
    final distanceValue = offer['deliveryDistanceMeters'];
    final announcement = RideOfferVoiceScripts.deliveryAnnouncement(
      fee: feeValue is num ? feeValue.toDouble() / 100 : null,
      distanceKm: distanceValue is num ? distanceValue.toDouble() / 1000 : null,
      pickupAddress: offer['storeAddress']?.toString() ?? '',
    );
    try {
      await TtsService.instance.speakAndWait(announcement);
    } catch (error) {
      AppLogger.warn(
        'DeliveryDriverHome',
        'Não foi possível ler a oferta de entrega em voz alta.',
        error: error,
      );
      if (mounted &&
          _pendingDeliveryOffer?['assignmentId']?.toString() == assignmentId) {
        setState(() {
          _offerVoiceStatus = 'Não foi possível ler. Use os botões da oferta.';
        });
      }
    }
    if (!mounted ||
        _activeVoiceAssignmentId != assignmentId ||
        _pendingDeliveryOffer?['assignmentId']?.toString() != assignmentId) {
      return;
    }
    if (mounted) {
      setState(() {
        _offerVoiceStatus = 'Sinal: diga “aceitar” ou “recusar”.';
      });
    }
    await _playDeliveryVoicePromptBeep();
    if (!mounted ||
        _activeVoiceAssignmentId != assignmentId ||
        _pendingDeliveryOffer?['assignmentId']?.toString() != assignmentId) {
      return;
    }
    final listening = await _offerVoiceAssistant.listenForCommand(
      onStatus: (status) {
        if (!mounted ||
            _pendingDeliveryOffer?['assignmentId']?.toString() !=
                assignmentId) {
          return;
        }
        setState(() => _offerVoiceStatus = status);
        if (status.startsWith('Tempo de escuta encerrado') ||
            status.startsWith('Não foi possível ouvir') ||
            status.startsWith('Microfone indisponível') ||
            status.startsWith('Reconhecimento em português') ||
            status.startsWith('Comando de voz indisponível')) {
          _activeVoiceAssignmentId = null;
          unawaited(_syncDeliveryOfferSound());
        }
      },
      onCommand: (action) async {
        final accept = action == DriverOfferAction.accept;
        if (accept && !_deliveryItemsAreVerifiable(offer)) {
          if (mounted &&
              _pendingDeliveryOffer?['assignmentId']?.toString() ==
                  assignmentId) {
            _activeVoiceAssignmentId = null;
            setState(() {
              _offerVoiceStatus =
                  'Confira os itens do pedido antes de aceitar.';
            });
            unawaited(_syncDeliveryOfferSound());
          }
          return;
        }
        await _respondToDeliveryOffer(assignmentId, accept: accept);
      },
    );
    if (!listening &&
        mounted &&
        _activeVoiceAssignmentId == assignmentId &&
        _pendingDeliveryOffer?['assignmentId']?.toString() == assignmentId) {
      _activeVoiceAssignmentId = null;
      unawaited(_syncDeliveryOfferSound());
    }
  }

  void _openDeliveryOffer(Map<String, dynamic> offer) {
    if (offer['status'] != 'OFFERED' || _deliveryOfferResponding) return;
    final assignmentId = offer['assignmentId']?.toString();
    if (assignmentId == null || assignmentId.isEmpty) return;
    _seenDeliveryOfferIds.add(assignmentId);
    setState(() => _pendingDeliveryOffer = offer);
    _watchDeliveryOfferExpiry(offer);
    unawaited(_syncDeliveryOfferSound());
  }

  List<Map<String, dynamic>> _deliveryItems(Map<String, dynamic> delivery) {
    final rawItems = delivery['items'];
    if (rawItems is! List) return const [];
    return rawItems
        .whereType<Map>()
        .map((item) => Map<String, dynamic>.from(item))
        .toList(growable: false);
  }

  bool _deliveryItemsAreVerifiable(Map<String, dynamic> delivery) {
    final items = _deliveryItems(delivery);
    return items.isNotEmpty &&
        items.every((item) {
          final name = item['productName']?.toString().trim() ?? '';
          final quantity = item['quantity'];
          return name.isNotEmpty &&
              name != 'Produto indisponível' &&
              (quantity is num && quantity > 0);
        });
  }

  Widget _deliveryItemsSection(Map<String, dynamic> delivery) {
    final items = _deliveryItems(delivery);
    final itemCount = items.fold<int>(0, (total, item) {
      final quantity = item['quantity'];
      return total + (quantity is num && quantity > 0 ? quantity.toInt() : 0);
    });
    final canVerify = _deliveryItemsAreVerifiable(delivery);
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width - 32;
        return SizedBox(
          width: width,
          child: Container(
            margin: const EdgeInsets.only(top: AppAppearance.spacing12),
            padding: const EdgeInsets.all(AppAppearance.spacing14),
            decoration: BoxDecoration(
              color: canVerify
                  ? DriverColors.surfaceHigh
                  : Theme.of(context).colorScheme.errorContainer,
              borderRadius: BorderRadius.circular(
                AppAppearance.radiusCardSmall,
              ),
              border: Border.all(
                color: canVerify
                    ? DriverColors.inputBorder
                    : Theme.of(context).colorScheme.error,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      canVerify
                          ? Icons.inventory_2_outlined
                          : Icons.warning_amber,
                      color: canVerify
                          ? DriverColors.primary
                          : Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(width: AppAppearance.spacing8),
                    Expanded(
                      child: Text(
                        canVerify
                            ? 'ITENS DO PEDIDO'
                            : 'NÃO ACEITE SEM CONFERIR OS ITENS',
                        style: TextStyle(
                          color: canVerify
                              ? DriverColors.ink
                              : Theme.of(context).colorScheme.onErrorContainer,
                          fontWeight: AppAppearance.fontWeightExtraBold,
                        ),
                      ),
                    ),
                    if (canVerify)
                      Text(
                        '$itemCount ${itemCount == 1 ? 'unidade' : 'unidades'}',
                        style: const TextStyle(
                          color: DriverColors.muted,
                          fontWeight: AppAppearance.fontWeightBold,
                        ),
                      ),
                  ],
                ),
                if (!canVerify) ...[
                  const SizedBox(height: AppAppearance.spacing8),
                  Text(
                    items.isEmpty
                        ? 'A lista do pedido não foi carregada. Peça à loja para confirmar os itens antes de aceitar.'
                        : 'Há itens sem identificação ou quantidade válida. Peça à loja para corrigir o pedido antes de aceitar.',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onErrorContainer,
                    ),
                  ),
                ] else ...[
                  const SizedBox(height: AppAppearance.spacing8),
                  ListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final item = items[index];
                      final imageUrl =
                          item['imageUrl']?.toString().trim() ?? '';
                      final quantity = (item['quantity'] as num).toInt();
                      final name = item['productName']?.toString() ?? '';
                      final variantName = item['variantName']
                          ?.toString()
                          .trim();
                      final notes = item['notes']?.toString().trim();
                      return Padding(
                        padding: EdgeInsets.only(
                          top: index == AppAppearance.spacing0
                              ? AppAppearance.spacing0
                              : AppAppearance.spacing10,
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            ClipRRect(
                              borderRadius: BorderRadius.circular(
                                AppAppearance.radiusTight,
                              ),
                              child: SizedBox(
                                width: AppAppearance.deliveryItemImageSize,
                                height: AppAppearance.deliveryItemImageSize,
                                child: imageUrl.isEmpty
                                    ? const ColoredBox(
                                        color: AppAppearance.background,
                                        child: Icon(
                                          Icons.shopping_bag_outlined,
                                          color: DriverColors.muted,
                                        ),
                                      )
                                    : OptimizedNetworkImage.network(
                                        imageUrl,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) =>
                                            const ColoredBox(
                                              color: AppAppearance.background,
                                              child: Icon(
                                                Icons.shopping_bag_outlined,
                                                color: DriverColors.muted,
                                              ),
                                            ),
                                      ),
                              ),
                            ),
                            const SizedBox(width: AppAppearance.spacing10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '$quantity × $name',
                                    style: const TextStyle(
                                      color: DriverColors.ink,
                                      fontWeight: AppAppearance.fontWeightBold,
                                    ),
                                  ),
                                  if (variantName?.isNotEmpty == true)
                                    Text(
                                      'Opção: $variantName',
                                      style: const TextStyle(
                                        color: DriverColors.muted,
                                      ),
                                    ),
                                  if (notes?.isNotEmpty == true)
                                    Text(
                                      'Observação: $notes',
                                      style: const TextStyle(
                                        color: DriverColors.ink,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _respondToDeliveryOffer(
    String assignmentId, {
    required bool accept,
  }) async {
    if (_deliveryOfferResponding) return;
    if (assignmentId.isEmpty) return;
    final pickupAddress =
        _pendingDeliveryOffer?['storeAddress']?.toString().trim() ?? '';
    setState(() => _deliveryOfferResponding = true);
    _activeVoiceAssignmentId = null;
    _offerVoiceStatusAssignmentId = null;
    _offerVoiceStatus = null;
    _offerExpiryTimer?.cancel();
    await _offerVoiceAssistant.stop();
    await TtsService.instance.stop();
    await _stopDeliveryOfferSound();
    try {
      await _service.updateDeliveryAssignment(
        assignmentId,
        accept ? 'accept' : 'decline',
      );
      if (!mounted) return;
      setState(() => _pendingDeliveryOffer = null);
      if (accept) {
        await TtsService.instance.speakAndWait(
          pickupAddress.isEmpty
              ? 'Entrega aceita. Dirija até o endereço de retirada.'
              : 'Entrega aceita. Dirija até o endereço de retirada: $pickupAddress.',
        );
      }
      await _refreshInvitationsAndDeliveries();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) {
        setState(() => _deliveryOfferResponding = false);
        final pendingOffer = _pendingDeliveryOffer;
        if (pendingOffer != null) _watchDeliveryOfferExpiry(pendingOffer);
        unawaited(_syncDeliveryOfferSound());
      }
    }
  }

  Widget _deliveryOfferVoiceStatusIndicator(
    String status, {
    required bool listening,
  }) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: AppAppearance.spacing14,
        vertical: AppAppearance.spacing12,
      ),
      decoration: BoxDecoration(
        color: listening
            ? DriverColors.primary.withValues(alpha: 0.10)
            : DriverColors.inputBackground,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCardSmall),
        border: Border.all(
          color: listening
              ? DriverColors.primary.withValues(alpha: 0.55)
              : DriverColors.inputBorder,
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
              color: listening
                  ? DriverColors.primary
                  : DriverColors.surfaceHigh,
              shape: BoxShape.circle,
              border: listening
                  ? Border.all(
                      color: DriverColors.primary.withValues(alpha: 0.25),
                      width: 8,
                    )
                  : null,
            ),
            alignment: Alignment.center,
            child: Icon(
              listening ? Icons.mic_rounded : Icons.record_voice_over_rounded,
              color: listening
                  ? AppAppearance.paletteWhite
                  : DriverColors.primary,
              size: listening ? 38 : 30,
            ),
          ),
          const SizedBox(height: AppAppearance.spacing8),
          Text(
            status,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: listening ? DriverColors.primary : DriverColors.ink,
              fontSize: AppAppearance.fontSizeSmall,
              fontWeight: listening
                  ? AppAppearance.fontWeightExtraBold
                  : AppAppearance.fontWeightMedium,
            ),
          ),
        ],
      ),
    );
  }

  Widget _deliveryOfferOverlay(Map<String, dynamic> offer) {
    final storeLat = offer['storeLat'];
    final storeLng = offer['storeLng'];
    final storePoint = storeLat is num && storeLng is num
        ? LatLng(storeLat.toDouble(), storeLng.toDouble())
        : _currentLocation ??
              _firstLinkedStoreLocation ??
              const LatLng(-5.526, -47.477);
    final assignmentId = offer['assignmentId']?.toString() ?? '';
    final storeName = offer['storeName']?.toString().trim();
    final storeAddress = offer['storeAddress']?.toString().trim();
    final courierFeeCents = offer['courierFeeCents'];
    final deliveryDistanceMeters = offer['deliveryDistanceMeters'];
    final canVerifyItems = _deliveryItemsAreVerifiable(offer);
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: Column(
        children: [
          Expanded(
            flex: 4,
            child: OsmMap(
              key: ValueKey('delivery-offer-map-$assignmentId'),
              controller: _offerMapController,
              initialCenter: storePoint,
              initialZoom: homeMapZoom,
              showTiles: widget.showMapTiles,
              myLocationEnabled: true,
              myLocation: _currentLocation,
              markers: [
                homeMapPin(point: storePoint, semanticLabel: 'Estabelecimento'),
              ],
            ),
          ),
          Expanded(
            flex: 6,
            child: Column(
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(
                      AppAppearance.spacing16,
                      AppAppearance.spacing16,
                      AppAppearance.spacing16,
                      AppAppearance.spacing8,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            const Icon(
                              Icons.delivery_dining,
                              color: DriverColors.primary,
                              size: AppAppearance.layoutSize28,
                            ),
                            const SizedBox(width: AppAppearance.spacing10),
                            Expanded(
                              child: Text(
                                'Nova entrega disponível',
                                style: Theme.of(context).textTheme.titleLarge
                                    ?.copyWith(
                                      color: DriverColors.ink,
                                      fontWeight:
                                          AppAppearance.fontWeightExtraBold,
                                    ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppAppearance.spacing16),
                        if (_offerVoiceStatusAssignmentId == assignmentId &&
                            _offerVoiceStatus != null)
                          _deliveryOfferVoiceStatusIndicator(
                            _offerVoiceStatus!,
                            listening: _offerVoiceStatus!.startsWith('Ouvindo'),
                          ),
                        if (_offerVoiceStatusAssignmentId == assignmentId &&
                            _offerVoiceStatus != null)
                          const SizedBox(height: AppAppearance.spacing10),
                        if (courierFeeCents is num)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppAppearance.spacing16,
                              vertical: AppAppearance.spacing14,
                            ),
                            decoration: BoxDecoration(
                              color: DriverColors.primary,
                              borderRadius: BorderRadius.circular(
                                AppAppearance.radiusCardSmall,
                              ),
                            ),
                            child: Row(
                              children: [
                                const Expanded(
                                  child: Text(
                                    'Valor da entrega',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: AppAppearance.background,
                                      fontWeight: AppAppearance.fontWeightBold,
                                    ),
                                  ),
                                ),
                                Flexible(
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerRight,
                                    child: Text(
                                      NumberFormat.currency(
                                        locale: 'pt_BR',
                                        symbol: 'R\$',
                                      ).format(courierFeeCents / 100),
                                      style: const TextStyle(
                                        color: AppAppearance.background,
                                        fontSize: AppAppearance
                                            .deliveryOfferAmountFontSize,
                                        fontWeight:
                                            AppAppearance.fontWeightBlack,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (courierFeeCents is num)
                          const SizedBox(height: AppAppearance.spacing10),
                        Container(
                          padding: const EdgeInsets.all(
                            AppAppearance.spacing16,
                          ),
                          decoration: BoxDecoration(
                            color: DriverColors.surfaceHigh,
                            borderRadius: BorderRadius.circular(
                              AppAppearance.radiusCardSmall,
                            ),
                            border: Border.all(color: DriverColors.inputBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                storeName?.isNotEmpty == true
                                    ? storeName!
                                    : 'Loja',
                                style: const TextStyle(
                                  color: DriverColors.ink,
                                  fontSize: AppAppearance
                                      .deliveryOfferStoreNameFontSize,
                                  fontWeight: AppAppearance.fontWeightExtraBold,
                                ),
                              ),
                              const SizedBox(height: AppAppearance.spacing12),
                              const Text(
                                'RETIRADA',
                                style: TextStyle(
                                  color: DriverColors.primary,
                                  fontSize: AppAppearance.fontSizeCaptionSmall,
                                  fontWeight: AppAppearance.fontWeightExtraBold,
                                ),
                              ),
                              const SizedBox(height: AppAppearance.spacing4),
                              Text(
                                storeAddress?.isNotEmpty == true
                                    ? storeAddress!
                                    : 'Endereço da loja',
                                style: const TextStyle(
                                  color: DriverColors.ink,
                                  fontSize: AppAppearance.fontSizeBody,
                                ),
                              ),
                              if (deliveryDistanceMeters is num) ...[
                                const SizedBox(height: AppAppearance.spacing12),
                                Text(
                                  'Distância: ${(deliveryDistanceMeters / 1000).toStringAsFixed(1)} km',
                                  style: const TextStyle(
                                    color: DriverColors.ink,
                                    fontWeight: AppAppearance.fontWeightBold,
                                  ),
                                ),
                              ],
                              const SizedBox(height: AppAppearance.spacing12),
                              const Text(
                                'Confira os dados da entrega antes de aceitar.',
                                style: TextStyle(color: DriverColors.muted),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: AppAppearance.spacing12),
                        _deliveryItemsSection(offer),
                      ],
                    ),
                  ),
                ),
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppAppearance.spacing16,
                    AppAppearance.spacing4,
                    AppAppearance.spacing16,
                    AppAppearance.spacing12 +
                        MediaQuery.paddingOf(context).bottom,
                  ),
                  child: Row(
                    children: [
                      SizedBox(
                        width: AppAppearance.deliveryDeclineOfferWidth,
                        height: AppAppearance.deliveryDeclineOfferHeight,
                        child: OutlinedButton(
                          onPressed: _deliveryOfferResponding
                              ? null
                              : () => _respondToDeliveryOffer(
                                  assignmentId,
                                  accept: false,
                                ),
                          style:
                              AppAppearance.deliveryDeclineOfferButtonStyle(),
                          child: const Text(
                            'Recusar',
                            style: AppAppearance.deliveryActionTextStyle,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppAppearance.spacing12),
                      Expanded(
                        child: SizedBox(
                          height: AppAppearance.deliveryOfferAcceptSwipeHeight,
                          child: SwipeToConfirmButton(
                            key: const Key('delivery-offer-accept-swipe'),
                            label: 'Deslize para aceitar',
                            enabled:
                                !_deliveryOfferResponding && canVerifyItems,
                            disabledHint:
                                'Confira os itens do pedido com a loja',
                            idleTrackColor: AppAppearance.deslizar,
                            idleThumbColor: AppAppearance.ridePaymentText,
                            onConfirmed: () => _respondToDeliveryOffer(
                              assignmentId,
                              accept: true,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _invitationCard(Map<String, dynamic> invitation) {
    final pending = invitation['status'] == 'PENDING';
    return SoftCard(
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppAppearance.spacing16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.storefront_outlined),
                const SizedBox(width: AppAppearance.spacing12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        invitation['storeName']?.toString() ?? 'Loja',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: AppAppearance.spacing4),
                      Text(
                        '${invitation['address'] ?? ''} ${invitation['city'] ?? ''}',
                      ),
                      Text('Vínculo: ${invitation['status'] ?? ''}'),
                    ],
                  ),
                ),
              ],
            ),
            if (pending) ...[
              const SizedBox(height: AppAppearance.spacing12),
              Row(
                children: [
                  TextButton(
                    style: AppAppearance.dangerTextButtonStyle(
                      context,
                      minimumSize:
                          AppAppearance.deliveryInvitationRejectMinimumSize,
                    ),
                    onPressed: () => _answerInvitation(invitation, false),
                    child: const Text('Recusar'),
                  ),
                  const SizedBox(width: AppAppearance.spacing8),
                  Expanded(
                    child: FilledButton(
                      style:
                          AppAppearance.deliveryAcceptInvitationButtonStyle(),
                      onPressed: () => _answerInvitation(invitation, true),
                      child: const Text('Aceitar convite'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _deliveryCard(Map<String, dynamic> delivery) {
    final status = delivery['status']?.toString() ?? '';
    final assignmentId = delivery['assignmentId'] as String;
    final orderId = delivery['orderId']?.toString();
    final isStorePointOrder = delivery['paymentMethod'] == 'CARD_ON_DELIVERY';
    final pointPaymentStatus =
        delivery['paymentStatus']?.toString() ?? 'UNPAID';
    final pointPaymentConfirmed = pointPaymentStatus == 'PAID';
    final actions = <Widget>[];
    if (status == 'OFFERED') {
      actions.add(
        FilledButton(
          style: AppAppearance.deliveryOfferButtonStyle(),
          onPressed: () => _openDeliveryOffer(delivery),
          child: const Text('Ver oferta'),
        ),
      );
    } else if (status == 'ASSIGNED') {
      actions.add(
        OutlinedButton(
          onPressed: _simulatingGps
              ? null
              : () => _act(assignmentId, 'release'),
          child: const Text('Liberar'),
        ),
      );
      actions.add(
        FilledButton(
          onPressed: _simulatingGps
              ? null
              : () => _act(assignmentId, 'pickup', needsPin: true),
          child: const Text('Confirmar retirada'),
        ),
      );
    } else if (status == 'PICKED_UP') {
      if (orderId != null && orderId.isNotEmpty) {
        actions.add(
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => StoreOrderChatScreen(
                  service: _service,
                  orderId: orderId,
                  channel: 'courier',
                  title: 'Conversa com cliente',
                ),
              ),
            ),
            icon: const Icon(Icons.chat_bubble_outline_rounded),
            label: const Text('Conversar com cliente'),
          ),
        );
      }
      if (isStorePointOrder) {
        actions.add(
          FilledButton.icon(
            onPressed: _pointPaymentLoadingAssignmentId == assignmentId
                ? null
                : () => _requestStorePointPayment(delivery),
            icon: _pointPaymentLoadingAssignmentId == assignmentId
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: StoreListingCardSkeletonList(itemCount: 2),
                  )
                : const Icon(Icons.point_of_sale_outlined),
            label: Text(
              _pointPaymentLoadingAssignmentId == assignmentId
                  ? 'Consultando...'
                  : pointPaymentStatus == 'PENDING'
                  ? 'Consultar maquininha'
                  : pointPaymentStatus == 'FAILED'
                  ? 'Tentar cobrança novamente'
                  : 'Cobrar na maquininha',
            ),
          ),
        );
      }
      actions.add(
        FilledButton(
          onPressed:
              _simulatingGps || (isStorePointOrder && !pointPaymentConfirmed)
              ? null
              : () => _act(assignmentId, 'complete', needsPin: true),
          child: const Text('Confirmar entrega'),
        ),
      );
    }
    final destinationLat = status == 'PICKED_UP'
        ? delivery['destinationLat']
        : delivery['storeLat'];
    final destinationLng = status == 'PICKED_UP'
        ? delivery['destinationLng']
        : delivery['storeLng'];
    if (status != 'DELIVERED' &&
        destinationLat is num &&
        destinationLng is num) {
      if (kDebugMode && (status == 'ASSIGNED' || status == 'PICKED_UP')) {
        actions.add(
          OutlinedButton.icon(
            onPressed: _simulatingGps
                ? null
                : () => unawaited(_startGpsSimulation(delivery)),
            icon: Icon(
              _simulatingGps
                  ? Icons.directions_run_rounded
                  : Icons.navigation_rounded,
            ),
            label: Text(
              _simulatingGps
                  ? 'Simulando movimento GPS...'
                  : status == 'ASSIGNED'
                  ? 'Simular até o restaurante'
                  : 'Simular até o cliente',
            ),
          ),
        );
      }
      actions.add(
        OutlinedButton.icon(
          onPressed: _simulatingGps
              ? null
              : () async {
                  final uri = Uri.https('www.google.com', '/maps/dir/', {
                    'api': '1',
                    'destination': '$destinationLat,$destinationLng',
                  });
                  if (!await launchUrl(
                        uri,
                        mode: LaunchMode.externalApplication,
                      ) &&
                      mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text('Não foi possível abrir a navegação.'),
                      ),
                    );
                  }
                },
          icon: const Icon(Icons.navigation_outlined),
          label: const Text('Navegar'),
        ),
      );
    }
    return SoftCard(
      padding: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(AppAppearance.spacing16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              delivery['storeName']?.toString() ?? 'Entrega',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: AppAppearance.spacing8),
            Text('Retirada: ${delivery['storeAddress'] ?? 'Endereço da loja'}'),
            Text(
              'Destino: ${delivery['deliveryAddress'] ?? 'Endereço do cliente'}',
            ),
            if (status == 'ASSIGNED')
              const Text(
                'Etapa atual: ir até o restaurante e confirmar a retirada.',
              )
            else if (status == 'PICKED_UP')
              const Text(
                'Etapa atual: levar o pedido ao cliente e confirmar a entrega.',
              ),
            if (status == 'PICKED_UP' && isStorePointOrder) ...[
              const SizedBox(height: AppAppearance.spacing8),
              Text(
                'Total na maquininha: ${NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$').format(((delivery['totalCents'] as num?)?.toDouble() ?? 0) / 100)}',
              ),
              Text(
                'Pagamento Point: ${switch (pointPaymentStatus) {
                  'PAID' => 'confirmado',
                  'PENDING' => 'aguardando no terminal',
                  'FAILED' => 'não aprovado',
                  _ => 'ainda não iniciado',
                }}',
              ),
              if (!pointPaymentConfirmed)
                const Text(
                  'Confirme o pagamento na maquininha antes de concluir a entrega.',
                ),
            ],
            if (status == 'DELIVERED')
              Text(
                delivery['settlementStatus'] == 'PAID'
                    ? 'Acerto do frete: confirmado pela loja'
                    : 'Acerto do frete: aguardando confirmação da loja',
              ),
            Text('Situação: $status'),
            _deliveryItemsSection(delivery),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: AppAppearance.spacing12),
              Wrap(spacing: 8, runSpacing: 8, children: actions),
            ],
          ],
        ),
      ),
    );
  }

  bool get _verified =>
      _profile?['identityVerificationStatus'] == 'APPROVED' &&
      _profile?['vehicleVerificationStatus'] == 'APPROVED';

  List<Map<String, dynamic>> get _newInvitations => _invitations
      .where((invitation) => invitation['status'] == 'PENDING')
      .toList(growable: false);

  List<Map<String, dynamic>> get _linkedStores => _invitations
      .where((invitation) => invitation['status'] == 'ACCEPTED')
      .toList(growable: false);

  double get _confirmedEarningsCents =>
      (_earnings['confirmedCents'] as num?)?.toDouble() ?? 0;

  int get _confirmedDeliveries =>
      (_earnings['confirmedDeliveries'] as num?)?.toInt() ?? 0;

  String get _formattedConfirmedEarnings => _earningsError == null
      ? NumberFormat.currency(
          locale: 'pt_BR',
          symbol: 'R\$',
        ).format(_confirmedEarningsCents / 100)
      : 'R\$ --';

  Map<String, dynamic>? get _activeDelivery {
    return _findActiveDelivery(_deliveries);
  }

  Map<String, dynamic>? _findActiveDelivery(
    List<Map<String, dynamic>> deliveries,
  ) {
    for (final delivery in deliveries) {
      if (delivery['status'] == 'PICKED_UP' ||
          delivery['status'] == 'ASSIGNED') {
        return delivery;
      }
    }
    return null;
  }

  void _focusActiveDelivery() {
    final target = _mapTarget;
    if (target == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      try {
        _mapController.move(target, 15);
      } catch (error, stack) {
        AppLogger.warn(
          'DeliveryDriver',
          'Não foi possível centralizar o mapa na próxima etapa da entrega.',
          error: error,
          stack: stack,
        );
      }
    });
  }

  LatLng? get _mapTarget {
    final delivery = _activeDelivery;
    if (delivery == null) return null;
    final pickedUp = delivery['status'] == 'PICKED_UP';
    final lat = delivery[pickedUp ? 'destinationLat' : 'storeLat'];
    final lng = delivery[pickedUp ? 'destinationLng' : 'storeLng'];
    return lat is num && lng is num
        ? LatLng(lat.toDouble(), lng.toDouble())
        : null;
  }

  LatLng? get _firstLinkedStoreLocation {
    for (final store in _linkedStores) {
      final lat = store['lat'];
      final lng = store['lng'];
      if (lat is num && lng is num) {
        return LatLng(lat.toDouble(), lng.toDouble());
      }
    }
    return null;
  }

  bool? _storeIsOpen(Map<String, dynamic> store) {
    final value = store['openNow'];
    if (value is bool) return value;
    if (value is num) return value == 1;
    if (value is String) {
      if (value == '1' || value.toLowerCase() == 'true') return true;
      if (value == '0' || value.toLowerCase() == 'false') return false;
    }
    return null;
  }

  IconData _storeTypeIcon(Map<String, dynamic> store) {
    final type = (store['storeType'] ?? store['category'] ?? '')
        .toString()
        .toLowerCase();
    if (type.contains('pharm')) return Icons.local_pharmacy_rounded;
    if (type.contains('market') || type.contains('grocery')) {
      return Icons.local_grocery_store_rounded;
    }
    if (type.contains('bakery') || type.contains('padaria')) {
      return Icons.bakery_dining_rounded;
    }
    if (type.contains('restaurant') ||
        type.contains('food') ||
        type.contains('comida')) {
      return Icons.restaurant_rounded;
    }
    if (type.contains('cafe') || type.contains('café')) {
      return Icons.local_cafe_rounded;
    }
    return Icons.storefront_rounded;
  }

  String _storeTypeLabel(Map<String, dynamic> store) {
    final type = (store['storeType'] ?? store['category'] ?? '')
        .toString()
        .toLowerCase();
    if (type.contains('pharm')) return 'Farmácia';
    if (type.contains('market') || type.contains('grocery')) {
      return 'Mercado';
    }
    if (type.contains('bakery') || type.contains('padaria')) return 'Padaria';
    if (type.contains('restaurant') || type.contains('food')) return 'Comida';
    if (type.contains('cafe')) return 'Cafeteria';
    return 'Loja';
  }

  Marker? _storeMarker(Map<String, dynamic> store) {
    final lat = store['lat'];
    final lng = store['lng'];
    if (lat is! num || lng is! num) return null;
    final open = _storeIsOpen(store);
    final opacity = open == false ? 0.5 : 1.0;
    final name = store['storeName']?.toString() ?? 'Loja';
    final openLabel = open == null
        ? 'horário não informado'
        : open
        ? 'aberta'
        : 'fechada';
    return Marker(
      point: LatLng(lat.toDouble(), lng.toDouble()),
      width: 52,
      height: 58,
      alignment: Alignment.bottomCenter,
      child: Semantics(
        key: Key('delivery-store-marker-${store['storeId']}'),
        button: true,
        label: '$name, ${_storeTypeLabel(store)}, $openLabel',
        child: Opacity(
          opacity: opacity,
          child: Material(
            color: AppAppearance.paletteTransparent,
            child: InkWell(
              onTap: () => _showStoreDetails(store),
              child: homeMapPinImage(
                width: 52,
                height: 58,
                excludeFromSemantics: true,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _showStoreDetails(Map<String, dynamic> store) =>
      showAppFullScreenBottomSheet<void>(
        context: context,
        builder: (context) {
          final open = _storeIsOpen(store);
          final status = open == null
              ? 'Horário não informado'
              : open
              ? 'Aberta agora'
              : 'Fechada agora';
          final address = [store['address'], store['city'], store['state']]
              .whereType<String>()
              .where((part) => part.trim().isNotEmpty)
              .join(', ');
          final hours = store['openingHours']?.toString().trim() ?? '';
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppAppearance.spacing20,
                AppAppearance.spacing8,
                AppAppearance.spacing20,
                AppAppearance.spacing24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        _storeTypeIcon(store),
                        size: AppAppearance.layoutSize28,
                      ),
                      const SizedBox(width: AppAppearance.spacing12),
                      Expanded(
                        child: Text(
                          store['storeName']?.toString() ?? 'Loja',
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppAppearance.spacing12),
                  Text('${_storeTypeLabel(store)} • $status'),
                  if (address.isNotEmpty) ...[
                    const SizedBox(height: AppAppearance.spacing8),
                    Text(address),
                  ],
                  if (hours.isNotEmpty) ...[
                    const SizedBox(height: AppAppearance.spacing8),
                    Text('Horário: $hours'),
                  ],
                ],
              ),
            ),
          );
        },
      );

  Widget _availabilityIsland() {
    final isOnline = _available && _verified;
    final background = isOnline
        ? DriverColors.primary
        : AppAppearance.background;
    final foreground = isOnline ? AppAppearance.background : DriverColors.error;
    final border = isOnline
        ? DriverColors.positive.withValues(alpha: 0.35)
        : DriverColors.error.withValues(alpha: 0.35);
    final status = !_verified
        ? 'PERFIL PENDENTE'
        : isOnline
        ? 'ONLINE PARA ENTREGAS'
        : 'FICAR DISPONÍVEL';
    return AnimatedContainer(
      key: const Key('delivery-driver-earnings-island'),
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeOutBack,
      width: _dynamicIslandExpanded
          ? MediaQuery.sizeOf(context).width - 32
          : AppAppearance.deliveryIslandWidth,
      height: _dynamicIslandExpanded
          ? AppAppearance.deliveryIslandExpandedHeight
          : AppAppearance.deliveryIslandCollapsedHeight,
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(
          _dynamicIslandExpanded
              ? AppAppearance.deliveryIslandExpandedRadius
              : AppAppearance.deliveryIslandCollapsedRadius,
        ),
        border: Border.all(
          color: border,
          width: AppAppearance.deliveryIslandBorderWidth,
        ),
        boxShadow: const [AppAppearance.componentShadow09],
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppAppearance.spacing8,
          vertical: AppAppearance.deliveryIslandVerticalPadding,
        ),
        child: Column(
          children: [
            SizedBox(
              height: AppAppearance.deliveryIslandBalanceBadgeSize,
              child: Row(
                children: [
                  Container(
                    width: AppAppearance.deliveryIslandBalanceBadgeSize,
                    height: AppAppearance.deliveryIslandBalanceBadgeSize,
                    padding: const EdgeInsets.all(
                      AppAppearance.deliveryIslandBalanceBadgePadding,
                    ),
                    decoration: const BoxDecoration(
                      color: AppAppearance.background,
                      shape: BoxShape.circle,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text(
                          'R\$',
                          style: TextStyle(
                            color: DriverColors.ink,
                            fontSize:
                                AppAppearance.deliveryIslandCurrencyFontSize,
                            height: AppAppearance.deliveryIslandTextLineHeight,
                            fontWeight: AppAppearance.fontWeightBold,
                          ),
                        ),
                        const SizedBox(height: AppAppearance.spacing2),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            _earningsError == null
                                ? (_confirmedEarningsCents / 100)
                                      .toStringAsFixed(2)
                                      .replaceAll('.', ',')
                                : '--',
                            style: const TextStyle(
                              color: DriverColors.ink,
                              fontSize: AppAppearance.fontSizeSmall,
                              height:
                                  AppAppearance.deliveryIslandTextLineHeight,
                              fontWeight: AppAppearance.fontWeightBlack,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: AppAppearance.spacing8),
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(
                        AppAppearance.deliveryIslandTapRadius,
                      ),
                      onTap: () {
                        if (_verified) {
                          _setAvailability(!_available);
                        } else {
                          context.push('/delivery-driver/profile');
                        }
                      },
                      child: Row(
                        children: [
                          Container(
                            width:
                                AppAppearance.deliveryIslandStatusIndicatorSize,
                            height:
                                AppAppearance.deliveryIslandStatusIndicatorSize,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: AppAppearance.background,
                            ),
                            alignment: Alignment.center,
                            child: Container(
                              width: AppAppearance.deliveryIslandStatusDotSize,
                              height: AppAppearance.deliveryIslandStatusDotSize,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: isOnline
                                    ? DriverColors.positive
                                    : DriverColors.positive.withValues(
                                        alpha: 0.5,
                                      ),
                              ),
                            ),
                          ),
                          const SizedBox(
                            width: AppAppearance.deliveryIslandStatusGap,
                          ),
                          Flexible(
                            child: Text(
                              status,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: foreground,
                                fontSize: AppAppearance.fontSizeCaptionSmall,
                                fontWeight: AppAppearance.fontWeightBlack,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: _dynamicIslandExpanded
                        ? 'Recolher resumo'
                        : 'Ver ganhos confirmados',
                    onPressed: () => setState(
                      () => _dynamicIslandExpanded = !_dynamicIslandExpanded,
                    ),
                    icon: Icon(
                      _dynamicIslandExpanded
                          ? Icons.keyboard_arrow_up
                          : Icons.keyboard_arrow_down,
                      color: foreground,
                    ),
                  ),
                ],
              ),
            ),
            if (_dynamicIslandExpanded) ...[
              const SizedBox(height: AppAppearance.spacing8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _earningsError == null
                          ? 'Acertos confirmados hoje'
                          : 'Não foi possível carregar os ganhos confirmados',
                      style: const TextStyle(
                        color: DriverColors.ink,
                        fontWeight: AppAppearance.fontWeightExtraBold,
                      ),
                    ),
                    const SizedBox(height: AppAppearance.spacing6),
                    Text(
                      _earningsError == null
                          ? '$_formattedConfirmedEarnings • $_confirmedDeliveries entregas'
                          : _earningsError!,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: DriverColors.muted),
                    ),
                    const Spacer(),
                    Text(
                      _verified
                          ? 'Toque no status para ficar ${_available ? 'offline' : 'online'}.'
                          : 'Conclua sua verificação para receber entregas.',
                      style: const TextStyle(
                        color: DriverColors.muted,
                        fontSize: AppAppearance.fontSizeCaptionSmall,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(
        body: Center(child: StoreListingCardSkeletonList(itemCount: 1)),
      );
    }
    final target = _mapTarget;
    final activeDelivery = _activeDelivery;
    final activeAssignmentId = activeDelivery?['assignmentId']?.toString();
    final mapFollowPaused =
        activeAssignmentId != null &&
        activeAssignmentId == _manuallyMovedDeliveryAssignmentId;
    final otherDeliveries = _deliveries
        .where(
          (delivery) =>
              !identical(delivery, activeDelivery) &&
              (activeAssignmentId == null ||
                  delivery['assignmentId']?.toString() != activeAssignmentId),
        )
        .toList(growable: false);
    final defaultCenter =
        _currentLocation ??
        target ??
        _firstLinkedStoreLocation ??
        const LatLng(-5.526, -47.477);
    final invitations = _newInvitations;
    final invitationCount = invitations.length;
    final deliveryCount = otherDeliveries.length;
    final showInvitations = _selectedTab == 0 || _selectedTab == 1;
    final showDeliveries = _selectedTab == 2;
    final showContentSheet =
        _error != null ||
        !_verified ||
        activeDelivery != null ||
        (showInvitations && invitationCount > 0) ||
        showDeliveries;
    return Scaffold(
      extendBody: true,
      body: Stack(
        children: [
          Positioned.fill(
            child: OsmMap(
              controller: _mapController,
              initialCenter: defaultCenter,
              initialZoom: homeMapZoom,
              showTiles: widget.showMapTiles,
              routePoints: _deliveryRoute,
              myLocationEnabled: true,
              myLocation: _currentLocation,
              cameraFollowPosition:
                  activeDelivery != null && !_simulatingGps && !mapFollowPaused
                  ? _currentLocation
                  : null,
              onUserInteraction: () {
                if (activeAssignmentId != null &&
                    !_simulatingGps &&
                    !mapFollowPaused) {
                  setState(
                    () =>
                        _manuallyMovedDeliveryAssignmentId = activeAssignmentId,
                  );
                }
              },
              markers: [
                ..._linkedStores.map(_storeMarker).whereType<Marker>(),
                if (target != null)
                  homeMapPin(
                    point: target,
                    semanticLabel: _activeDelivery?['status'] == 'PICKED_UP'
                        ? 'Destino'
                        : 'Estabelecimento',
                  ),
              ],
            ),
          ),
          if (mapFollowPaused)
            Positioned(
              top: MediaQuery.paddingOf(context).top + 72,
              right: AppAppearance.spacing16,
              child: FloatingActionButton.small(
                heroTag: 'delivery_map_follow',
                tooltip: 'Voltar a acompanhar a entrega',
                onPressed: () =>
                    setState(() => _manuallyMovedDeliveryAssignmentId = null),
                child: const Icon(Icons.my_location_rounded),
              ),
            ),
          if (!_dynamicIslandExpanded)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing16,
                    vertical: AppAppearance.spacing8,
                  ),
                  child: Center(child: _availabilityIsland()),
                ),
              ),
            ),
          if (showContentSheet)
            DraggableScrollableSheet(
              initialChildSize: activeDelivery == null ? 0.32 : 0.42,
              minChildSize: activeDelivery == null ? 0.2 : 0.3,
              maxChildSize: 0.9,
              builder: (context, scrollController) => Container(
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surface,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(AppAppearance.radiusDialog),
                  ),
                  boxShadow: const [AppAppearance.componentShadow10],
                ),
                child: CustomScrollView(
                  controller: scrollController,
                  slivers: [
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(
                          AppAppearance.spacing16,
                          AppAppearance.spacing10,
                          AppAppearance.spacing16,
                          AppAppearance.spacing8,
                        ),
                        child: Center(
                          child: Container(
                            key: const Key('delivery-sheet-handle'),
                            width: AppAppearance.deliverySheetDragHandleWidth,
                            height: AppAppearance.deliverySheetDragHandleHeight,
                            decoration: BoxDecoration(
                              color: Theme.of(
                                context,
                              ).colorScheme.outlineVariant,
                              borderRadius: BorderRadius.circular(
                                AppAppearance.radiusTight,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (_error != null)
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppAppearance.spacing12,
                            AppAppearance.spacing0,
                            AppAppearance.spacing12,
                            AppAppearance.spacing8,
                          ),
                          child: Material(
                            color: Theme.of(context).colorScheme.errorContainer,
                            borderRadius: BorderRadius.circular(
                              AppAppearance.radiusMedium,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(
                                AppAppearance.spacing12,
                              ),
                              child: Text(
                                _error!,
                                style: TextStyle(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onErrorContainer,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (!_verified)
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(
                          AppAppearance.spacing16,
                          AppAppearance.spacing0,
                          AppAppearance.spacing16,
                          AppAppearance.spacing8,
                        ),
                        sliver: SliverToBoxAdapter(
                          child: TextButton.icon(
                            onPressed: () =>
                                context.push('/delivery-driver/profile'),
                            icon: const Icon(Icons.verified_user_outlined),
                            label: const Text('Completar perfil e verificação'),
                          ),
                        ),
                      ),
                    if (activeDelivery != null)
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(
                          AppAppearance.spacing12,
                          AppAppearance.spacing4,
                          AppAppearance.spacing12,
                          AppAppearance.spacing8,
                        ),
                        sliver: SliverList(
                          delegate: SliverChildListDelegate([
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                AppAppearance.spacing4,
                                AppAppearance.spacing0,
                                AppAppearance.spacing4,
                                AppAppearance.spacing8,
                              ),
                              child: Text(
                                'Entrega em andamento',
                                style: Theme.of(context).textTheme.titleLarge,
                              ),
                            ),
                            _deliveryCard(activeDelivery),
                          ]),
                        ),
                      ),
                    if (showInvitations && invitationCount > 0)
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppAppearance.spacing12,
                        ),
                        sliver: SliverList(
                          delegate: SliverChildBuilderDelegate(
                            (context, index) =>
                                _invitationCard(invitations[index]),
                            childCount: invitationCount,
                          ),
                        ),
                      ),
                    if (showDeliveries) ...[
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppAppearance.spacing16,
                            AppAppearance.spacing12,
                            AppAppearance.spacing16,
                            AppAppearance.spacing4,
                          ),
                          child: Text(
                            'Entregas',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                        ),
                      ),
                      if (deliveryCount == 0)
                        SliverToBoxAdapter(
                          child: ListTile(
                            title: Text(
                              activeDelivery == null
                                  ? 'Nenhuma entrega disponível no momento.'
                                  : 'Nenhuma outra entrega disponível.',
                            ),
                          ),
                        )
                      else
                        SliverPadding(
                          padding: const EdgeInsets.fromLTRB(
                            AppAppearance.spacing12,
                            AppAppearance.spacing0,
                            AppAppearance.spacing12,
                            AppAppearance.spacing20,
                          ),
                          sliver: SliverList(
                            delegate: SliverChildBuilderDelegate(
                              (context, index) =>
                                  _deliveryCard(otherDeliveries[index]),
                              childCount: deliveryCount,
                            ),
                          ),
                        ),
                    ],
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: AppAppearance.deliverySheetBottomSpacer,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (_pendingDeliveryOffer != null)
            Positioned.fill(
              child: Material(
                elevation: AppAppearance.layoutSize16,
                clipBehavior: Clip.antiAlias,
                child: SizedBox.expand(
                  child: _deliveryOfferOverlay(_pendingDeliveryOffer!),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: _pendingDeliveryOffer != null
          ? null
          : DriverNavigationBar(
              destinations: [
                DriverNavigationDestination(
                  label: 'Radar',
                  icon: Icons.radar,
                  selected: _selectedTab == 0,
                  onTap: () => setState(() => _selectedTab = 0),
                  flex: 4,
                ),
                DriverNavigationDestination(
                  label: 'Lojas',
                  icon: Icons.storefront_outlined,
                  selected: _selectedTab == 1,
                  onTap: () => setState(() => _selectedTab = 1),
                  flex: 4,
                ),
                DriverNavigationDestination(
                  label: 'Entregas',
                  icon: Icons.delivery_dining,
                  selected: _selectedTab == 2,
                  onTap: () => setState(() => _selectedTab = 2),
                  flex: 4,
                ),
                DriverNavigationDestination(
                  label: 'Perfil',
                  icon: Icons.person_outline,
                  selected: false,
                  onTap: _openProfile,
                  flex: 4,
                ),
              ],
            ),
    );
  }

  Future<void> _openProfile() async {
    await context.push('/delivery-driver/profile');
    if (mounted) setState(() => _selectedTab = 0);
  }
}

class _DeliveryPinDialog extends StatefulWidget {
  const _DeliveryPinDialog({required this.action});

  final String action;

  @override
  State<_DeliveryPinDialog> createState() => _DeliveryPinDialogState();
}

class _DeliveryPinDialogState extends State<_DeliveryPinDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      widget.action == 'pickup' ? 'PIN fornecido pela loja' : 'PIN do cliente',
    ),
    content: TextField(
      controller: _controller,
      autofocus: true,
      keyboardType: TextInputType.number,
      maxLength: 6,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      decoration: const InputDecoration(labelText: 'PIN de 6 dígitos'),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _controller.text.trim()),
        child: const Text('Confirmar'),
      ),
    ],
  );
}
