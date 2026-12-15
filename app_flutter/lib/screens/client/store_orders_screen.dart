import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:provider/provider.dart';

import '../../models/home_layout.dart';
import '../../models/store.dart';
import '../../providers/auth_provider.dart';
import '../../services/layout_service.dart';
import '../../services/maps_service.dart';
import '../../services/store_service.dart';
import '../../services/ws_service.dart';
import '../../theme/app_appearance.dart';
import '../../utils/app_logger.dart';
import '../../utils/food_store_policy.dart';
import '../../utils/ride_radar_geometry.dart';
import '../../widgets/app_ui/app_dialog.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/app_ui/app_status_view.dart';
import '../../widgets/customer_store_order_summary_card.dart';
import '../../widgets/layout_document_renderer.dart';
import '../../widgets/osm_map.dart';
import '../../widgets/optimized_network_image.dart';
import '../../widgets/payment_method_info.dart';
import '../../widgets/ride_radar_find_button.dart';
import '../../widgets/store_order_progress_timeline.dart';
import '../../widgets/store_order_chat_screen.dart';

class StoreOrdersScreen extends StatefulWidget {
  const StoreOrdersScreen({
    super.key,
    this.storeService,
    this.layoutService,
    this.initialOrderId,
  });

  final StoreService? storeService;
  final LayoutService? layoutService;
  final String? initialOrderId;

  @override
  State<StoreOrdersScreen> createState() => _StoreOrdersScreenState();
}

class _StoreOrdersScreenState extends State<StoreOrdersScreen>
    with WidgetsBindingObserver {
  static const double _trackingSheetInitialSize = 0.48;

  late final StoreService _storeService;
  late final bool _ownsStoreService;
  late final LayoutService _layoutService;
  late final bool _ownsLayoutService;
  late final MapsService _maps;
  final MapController _mapController = MapController();
  Timer? _refreshTimer;
  Timer? _storeReturnTimer;
  WsService? _trackingWs;
  String? _trackingWsOrderId;
  final ValueNotifier<int?> _storeReturnCountdown = ValueNotifier(null);
  Duration? _trackingPollingInterval;
  List<CustomerStoreOrder> _orders = const [];
  List<LatLng> _trackingRoutePoints = const [];
  StoreOrderTracking? _tracking;
  HomeLayout? _screenLayout;
  String? _selectedOrderId;
  String? _trackingRouteKey;
  int _trackingRouteGeneration = 0;
  String? _deliveryPin;
  String? _error;
  bool _loading = true;
  bool _refreshingTracking = false;
  bool _mapUserInteracted = false;
  String? _cancellingOrderId;
  String? _returnStoreSlug;
  bool _returningToStore = false;
  final Set<String> _submittingReviewIds = {};
  final Set<String> _submittingProductReviewIds = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _selectedOrderId = widget.initialOrderId;
    final auth = context.read<AuthProvider>();
    _ownsStoreService = widget.storeService == null;
    _storeService =
        widget.storeService ?? StoreService(tokenProvider: () => auth.token);
    _ownsLayoutService = widget.layoutService == null;
    _layoutService =
        widget.layoutService ??
        LayoutService(http.Client(), tokenProvider: () => auth.token);
    _maps = MapsService(tokenProvider: () => auth.token);
    unawaited(_loadScreenLayout());
    unawaited(_loadOrders());
    _syncTrackingPolling();
  }

  Future<void> _loadScreenLayout() async {
    try {
      final layout = await _layoutService.loadScreen('client_store_orders');
      if (!mounted) return;
      setState(() => _screenLayout = layout);
    } catch (error) {
      AppLogger.warn('StoreOrders', 'Falha ao carregar layout remoto: $error');
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _refreshTimer?.cancel();
    _storeReturnTimer?.cancel();
    _trackingWs?.dispose();
    _storeReturnCountdown.dispose();
    if (_ownsStoreService) _storeService.dispose();
    if (_ownsLayoutService) _layoutService.dispose();
    _maps.dispose();
    _mapController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _syncTrackingPolling();
      unawaited(_refresh());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _refreshTimer?.cancel();
      _refreshTimer = null;
    }
  }

  Future<void> _refresh() async {
    await _loadOrders(quiet: true);
    final selectedId = _selectedOrderId;
    if (selectedId != null) await _loadTracking(selectedId, quiet: true);
  }

  void _startStoreReturnCountdown(String? storeSlug) {
    final slug = storeSlug?.trim();
    if (slug == null || slug.isEmpty) {
      AppLogger.warn(
        'StoreOrders',
        'O pedido cancelado não informou o slug da loja.',
      );
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível abrir a loja deste pedido.'),
        ),
      );
      return;
    }

    _storeReturnTimer?.cancel();
    _returnStoreSlug = slug;
    _returningToStore = false;
    _storeReturnCountdown.value = 5;
    _storeReturnTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      final remaining = _storeReturnCountdown.value;
      if (remaining == null || remaining <= 1) {
        _storeReturnCountdown.value = 0;
        timer.cancel();
        _returnToStore();
      } else {
        _storeReturnCountdown.value = remaining - 1;
      }
    });
  }

  void _returnToStore() {
    if (_returningToStore) return;
    final slug = _returnStoreSlug;
    if (slug == null || slug.isEmpty) return;
    _returningToStore = true;
    _storeReturnTimer?.cancel();
    _storeReturnCountdown.value = null;
    context.go('/loja/${Uri.encodeComponent(slug)}');
  }

  Future<void> _cancelOrder(StoreOrderTracking tracking) async {
    if (_cancellingOrderId != null || !_canShowCancellationAction(tracking)) {
      return;
    }
    final paidPix =
        tracking.paymentMethod == 'PIX' && tracking.paymentStatus == 'PAID';
    final pendingPix =
        tracking.paymentMethod == 'PIX' && tracking.paymentStatus == 'PENDING';
    final shouldCancel = await showAppDialog<bool>(
      context: context,
      title: const Text('Cancelar pedido?'),
      content: Text(
        paidPix
            ? 'Se a loja aprovar, será solicitado o estorno integral do Pix.'
            : pendingPix
            ? 'O Pix pendente será invalidado quando o cancelamento for confirmado.'
            : 'O cancelamento poderá depender da aprovação da loja, conforme a etapa do pedido.',
      ),
      actions: [
        Builder(
          builder: (dialogContext) => TextButton(
            onPressed: () =>
                Navigator.of(dialogContext, rootNavigator: true).pop(false),
            child: const Text('Voltar'),
          ),
        ),
        Builder(
          builder: (dialogContext) => TextButton(
            onPressed: () =>
                Navigator.of(dialogContext, rootNavigator: true).pop(true),
            style: AppAppearance.textButtonStyle(
              foregroundColor: AppAppearance.appRed,
            ),
            child: const Text('Cancelar pedido'),
          ),
        ),
      ],
    );
    if (shouldCancel != true || !mounted) return;

    setState(() => _cancellingOrderId = tracking.id);
    try {
      final result = await _storeService.cancelCustomerStoreOrder(tracking.id);
      final status = result.status;
      if (status == 'CANCELLED' && mounted) {
        setState(() {
          _tracking = tracking.copyWith(status: status);
          _orders = [
            for (final order in _orders)
              if (order.id == tracking.id)
                order.copyWith(status: status)
              else
                order,
          ];
        });
        _startStoreReturnCountdown(tracking.store.slug);
      } else if (status == 'CANCELLATION_PENDING' && mounted) {
        setState(() {
          _tracking = tracking.copyWith(
            status: status,
            canCancel: true,
            cancellationApprovalRequired: result.storeApprovalRequired,
          );
        });
      }
      await _refresh();
      if (!mounted) return;
      if (status == 'CANCELLATION_PENDING') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              result.storeApprovalRequired
                  ? 'Solicitação enviada à loja. Aguardando aprovação.'
                  : 'Cancelamento solicitado. Aguardando confirmação.',
            ),
          ),
        );
      }
    } catch (error, stack) {
      AppLogger.warn(
        'StoreOrders',
        'Não foi possível cancelar o pedido.',
        error: error,
        stack: stack,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível cancelar o pedido: $error')),
      );
    } finally {
      if (mounted) setState(() => _cancellingOrderId = null);
    }
  }

  Future<void> _loadOrders({bool quiet = false}) async {
    if (_loading && quiet) return;
    try {
      final orders = await _storeService.getCustomerStoreOrders();
      if (!mounted) return;
      final nextSelection = orders.any((order) => order.id == _selectedOrderId)
          ? _selectedOrderId
          : orders
                    .where((order) => !_isFinished(order.status))
                    .firstOrNull
                    ?.id ??
                orders.firstOrNull?.id;
      setState(() {
        _orders = orders;
        _selectedOrderId = nextSelection;
        _loading = false;
        _error = null;
      });
      if (nextSelection != null && _tracking?.id != nextSelection) {
        await _loadTracking(nextSelection, quiet: true);
      }
    } catch (error) {
      if (!mounted || quiet) return;
      setState(() {
        _loading = false;
        _error = 'Não foi possível carregar seus pedidos: $error';
      });
    }
  }

  Future<void> _loadTracking(String orderId, {bool quiet = false}) async {
    if (_refreshingTracking) return;
    _refreshingTracking = true;
    try {
      final tracking = await _storeService.getCustomerStoreOrderTracking(
        orderId,
      );
      if (!mounted || orderId != _selectedOrderId) return;
      setState(() {
        if (_tracking?.id != tracking.id) _mapUserInteracted = false;
        _tracking = tracking;
        _orders = [
          for (final order in _orders)
            if (order.id == tracking.id)
              order.copyWith(status: tracking.status)
            else
              order,
        ];
        _error = null;
      });
      _syncTrackingSocket(tracking);
      _syncTrackingPolling();
      if (tracking.status == 'OUT_FOR_DELIVERY') {
        unawaited(_loadTrackingRoute(tracking));
      } else if (_trackingRouteKey != null) {
        _trackingRouteGeneration++;
        _trackingRouteKey = null;
        setState(() => _trackingRoutePoints = const []);
      }
      if (tracking.status == 'OUT_FOR_DELIVERY' && _deliveryPin == null) {
        try {
          final pin = await _storeService.getCustomerDeliveryPin(orderId);
          if (mounted && orderId == _selectedOrderId) {
            setState(() => _deliveryPin = pin);
          }
        } catch (error) {
          debugPrint('Não foi possível carregar o PIN de entrega: $error');
        }
      } else if (tracking.status != 'OUT_FOR_DELIVERY' &&
          _deliveryPin != null) {
        setState(() => _deliveryPin = null);
      }
    } catch (error) {
      if (!mounted || quiet) return;
      setState(
        () => _error = 'Não foi possível atualizar o acompanhamento: $error',
      );
    } finally {
      _refreshingTracking = false;
    }
  }

  void _syncTrackingPolling() {
    const interval = Duration(seconds: 30);
    if (_refreshTimer != null && _trackingPollingInterval == interval) return;
    _refreshTimer?.cancel();
    _trackingPollingInterval = interval;
    _refreshTimer = Timer.periodic(interval, (_) {
      final orderId = _selectedOrderId;
      if (_tracking?.status == 'OUT_FOR_DELIVERY' && orderId != null) {
        unawaited(_loadTracking(orderId, quiet: true));
      } else {
        unawaited(_refresh());
      }
    });
  }

  void _syncTrackingSocket(StoreOrderTracking tracking) {
    final orderId = tracking.status == 'OUT_FOR_DELIVERY' ? tracking.id : null;
    if (_trackingWsOrderId == orderId) return;
    _trackingWs?.dispose();
    _trackingWs = null;
    _trackingWsOrderId = orderId;
    if (orderId == null) return;

    final auth = context.read<AuthProvider>();
    final socket = WsService(
      tokenProvider: () => auth.token,
      serviceId: orderId,
      scopeType: 'STORE_DELIVERY',
    );
    _trackingWs = socket;
    socket.listen('location:update', (data) {
      _applyLiveCourierLocation(data, orderId);
    });
    socket.listen('location:snapshot', (data) {
      final locations = data['locations'];
      if (locations is! List) return;
      for (final location in locations.whereType<Map>()) {
        _applyLiveCourierLocation(Map<String, dynamic>.from(location), orderId);
      }
    });
    socket.listen('session:invalid', (_) => _forceLogout());
    socket.connect();
  }

  void _applyLiveCourierLocation(Map<String, dynamic> data, String orderId) {
    final eventOrderId =
        data['orderId'] ?? data['serviceId'] ?? data['trackingId'];
    final lat = data['lat'];
    final lng = data['lng'];
    if (data['role'] != 'DELIVERY_DRIVER' ||
        eventOrderId != orderId ||
        lat is! num ||
        lng is! num ||
        !lat.isFinite ||
        !lng.isFinite ||
        lat < -90 ||
        lat > 90 ||
        lng < -180 ||
        lng > 180) {
      return;
    }
    final tracking = _tracking;
    if (!mounted || tracking?.id != orderId) return;
    final capturedAt = DateTime.tryParse(
      data['capturedAt']?.toString() ?? data['receivedAt']?.toString() ?? '',
    );
    setState(() {
      _tracking = tracking!.copyWith(
        courier: (tracking.courier ?? const StoreTrackingLocation()).copyWith(
          lat: lat.toDouble(),
          lng: lng.toDouble(),
          locationUpdatedAt: capturedAt,
        ),
      );
    });
  }

  Future<void> _forceLogout() async {
    if (!mounted) return;
    await context.read<AuthProvider>().logout();
    if (mounted && context.mounted) context.go('/login');
  }

  Future<void> _loadTrackingRoute(StoreOrderTracking tracking) async {
    final store = _point(tracking.store);
    final destination = _point(tracking.destination);
    if (store == null || destination == null) return;
    final key =
        '${tracking.id}:${store.latitude},${store.longitude}:'
        '${destination.latitude},${destination.longitude}';
    if (_trackingRouteKey == key) return;

    final generation = ++_trackingRouteGeneration;
    _trackingRouteKey = key;
    setState(() => _trackingRoutePoints = [store, destination]);
    try {
      final points = await _maps.getRoute(
        originLat: store.latitude,
        originLng: store.longitude,
        destLat: destination.latitude,
        destLng: destination.longitude,
      );
      if (!mounted ||
          generation != _trackingRouteGeneration ||
          _tracking?.id != tracking.id ||
          _tracking?.status != 'OUT_FOR_DELIVERY') {
        return;
      }
      if (points.length >= 2) {
        setState(
          () => _trackingRoutePoints = points
              .map((point) => LatLng(point.lat, point.lng))
              .toList(growable: false),
        );
      }
    } catch (error, stack) {
      AppLogger.warn(
        'StoreOrders',
        'Não foi possível carregar a rota do pedido.',
        error: error,
        stack: stack,
      );
    }
  }

  Future<void> _reviewOrder(CustomerStoreOrder order) async {
    final commentController = TextEditingController();
    var rating = 5;
    final review = await showAppFullScreenBottomSheet<Map<String, Object?>>(
      context: context,
      backgroundColor: AppAppearance.surface,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            AppAppearance.spacing20,
            AppAppearance.spacing20,
            AppAppearance.spacing20,
            MediaQuery.viewInsetsOf(context).bottom + AppAppearance.spacing20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Avalie ${order.storeName}',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: AppAppearance.fontWeightExtraBold,
                ),
              ),
              const SizedBox(height: AppAppearance.layoutSize8),
              const Text('Sua avaliação ajuda outras pessoas a escolher.'),
              const SizedBox(height: AppAppearance.layoutSize12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var value = 1; value <= 5; value++)
                    IconButton(
                      tooltip: '$value estrelas',
                      onPressed: () => setSheetState(() => rating = value),
                      icon: Icon(
                        value <= rating
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        size: AppAppearance.layoutSize34,
                        color: AppAppearance.colorFFE0A100,
                      ),
                    ),
                ],
              ),
              TextField(
                controller: commentController,
                maxLength: 500,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Comentário (opcional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: AppAppearance.layoutSize8),
              FilledButton(
                onPressed: () => Navigator.of(sheetContext).pop({
                  'rating': rating,
                  'comment': commentController.text.trim(),
                }),
                style: AppAppearance.filledButtonStyle(
                  minimumSize: const Size.fromHeight(
                    AppAppearance.layoutSize52,
                  ),
                ),
                child: const Text('Enviar avaliação'),
              ),
            ],
          ),
        ),
      ),
    );
    commentController.dispose();
    if (review == null) return;

    setState(() => _submittingReviewIds.add(order.id));
    try {
      await _storeService.createCustomerStoreOrderReview(
        orderId: order.id,
        rating: review['rating']! as int,
        comment: review['comment']! as String,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Avaliação enviada. Obrigado!')),
      );
      await _loadOrders(quiet: true);
    } catch (error, stack) {
      AppLogger.warn(
        'ClientStoreReview',
        'Não foi possível enviar a avaliação do pedido.',
        error: error,
        stack: stack,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível enviar a avaliação: $error')),
      );
    } finally {
      if (mounted) setState(() => _submittingReviewIds.remove(order.id));
    }
  }

  Future<void> _reviewProduct(
    StoreOrderTracking order,
    StoreOrderItemSummary item,
  ) async {
    final productId = item.productId;
    if (productId == null) return;
    final reviewKey = '${order.id}:$productId';
    final commentController = TextEditingController();
    var rating = 5;
    final review = await showAppFullScreenBottomSheet<Map<String, Object?>>(
      context: context,
      backgroundColor: AppAppearance.surface,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            AppAppearance.spacing20,
            AppAppearance.spacing20,
            AppAppearance.spacing20,
            MediaQuery.viewInsetsOf(context).bottom + AppAppearance.spacing20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Avalie ${item.productName}',
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  fontWeight: AppAppearance.fontWeightExtraBold,
                ),
              ),
              const SizedBox(height: AppAppearance.layoutSize8),
              const Text('A avaliação fica vinculada ao produto comprado.'),
              const SizedBox(height: AppAppearance.layoutSize12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var value = 1; value <= 5; value++)
                    IconButton(
                      tooltip: '$value estrelas',
                      onPressed: () => setSheetState(() => rating = value),
                      icon: Icon(
                        value <= rating
                            ? Icons.star_rounded
                            : Icons.star_outline_rounded,
                        size: AppAppearance.layoutSize34,
                        color: AppAppearance.colorFFE0A100,
                      ),
                    ),
                ],
              ),
              TextField(
                controller: commentController,
                maxLength: 500,
                maxLines: 3,
                decoration: const InputDecoration(
                  labelText: 'Comentário (opcional)',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: AppAppearance.layoutSize8),
              FilledButton(
                onPressed: () => Navigator.of(sheetContext).pop({
                  'rating': rating,
                  'comment': commentController.text.trim(),
                }),
                style: AppAppearance.filledButtonStyle(
                  minimumSize: const Size.fromHeight(
                    AppAppearance.layoutSize52,
                  ),
                ),
                child: const Text('Enviar avaliação'),
              ),
            ],
          ),
        ),
      ),
    );
    commentController.dispose();
    if (review == null) return;

    setState(() => _submittingProductReviewIds.add(reviewKey));
    try {
      await _storeService.createCustomerStoreProductReview(
        orderId: order.id,
        productId: productId,
        rating: review['rating']! as int,
        comment: review['comment']! as String,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Avaliação do produto enviada.')),
      );
      await _loadTracking(order.id, quiet: true);
    } catch (error, stack) {
      AppLogger.warn(
        'ClientStoreProductReview',
        'Não foi possível enviar a avaliação do produto.',
        error: error,
        stack: stack,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível avaliar o produto: $error')),
      );
    } finally {
      if (mounted) {
        setState(() => _submittingProductReviewIds.remove(reviewKey));
      }
    }
  }

  static bool _isFinished(String status) =>
      const {'COMPLETED', 'CANCELLED'}.contains(status);

  static bool _canShowCancellationAction(StoreOrderTracking tracking) {
    if (tracking.canCancel) return true;
    return const {
      'PENDING',
      'ACCEPTED',
      'PREPARING',
      'READY_FOR_PICKUP',
      'OUT_FOR_DELIVERY',
      'CANCELLATION_PENDING',
    }.contains(tracking.status);
  }

  static String _statusLabel(StoreOrderTracking tracking) =>
      switch (tracking.status) {
        'CANCELLATION_PENDING' => 'Cancelamento em andamento',
        'ACCEPTED' => 'Pedido recebido',
        'PREPARING' => 'Pedido em preparação',
        'READY_FOR_PICKUP' =>
          tracking.deliveryMethod == 'PICKUP'
              ? 'Pronto para retirada'
              : 'Pedido pronto para envio',
        'OUT_FOR_DELIVERY' => 'Pedido a caminho',
        'COMPLETED' => 'Pedido entregue',
        'CANCELLED' => 'Cancelado',
        _ => 'Aguardando resposta da ${_storeKindLabel(tracking)}',
      };

  static String _storeKindLabel(StoreOrderTracking tracking) {
    final type = tracking.store.type?.trim().toLowerCase();
    if (type == 'pharmacy' || type == 'drugstore') return 'farmácia';
    if (type != null && isFoodMenuType(type)) return 'restaurante';
    return 'loja';
  }

  static String _formatMoney(int cents) =>
      'R\$ ${(cents / 100).toStringAsFixed(2).replaceAll('.', ',')}';

  LatLng? _point(StoreTrackingLocation? location) {
    final lat = location?.lat;
    final lng = location?.lng;
    if (lat == null || lng == null) return null;
    return LatLng(lat, lng);
  }

  String _courierLocationLabel(StoreTrackingLocation courier) {
    final updatedAt = courier.locationUpdatedAt;
    if (updatedAt == null) {
      return 'Sinal do GPS atrasado • horário da posição indisponível';
    }
    final time = TimeOfDay.fromDateTime(updatedAt.toLocal()).format(context);
    return courier.isLocationStale
        ? 'Sinal do GPS atrasado • última posição às $time'
        : 'Localização ao vivo • atualizada às $time';
  }

  List<Marker> _markers(StoreOrderTracking tracking) {
    final markers = <Marker>[];
    final store = _point(tracking.store);
    final destination = _point(tracking.destination);
    final courier = _point(tracking.courier);
    if (store != null) {
      final storeName = tracking.store.name?.trim();
      markers.add(
        homeMapStoreIdentityCard(
          point: store,
          storeName: storeName == null || storeName.isEmpty
              ? 'Loja do pedido'
              : storeName,
          imageUrl: tracking.store.imageUrl,
        ),
      );
    }
    if (destination != null) {
      markers.add(homeMapPin(point: destination, semanticLabel: 'Destino'));
    }
    if (courier != null) {
      markers.add(homeMapPin(point: courier, semanticLabel: 'Entregador'));
    }
    return markers;
  }

  Widget _trackingMap(StoreOrderTracking tracking) {
    final outForDelivery = tracking.status == 'OUT_FOR_DELIVERY';
    final courier = _point(tracking.courier);
    final store = _point(tracking.store);
    final destination = _point(tracking.destination);
    final center = outForDelivery
        ? courier ?? store ?? destination
        : store ?? destination;
    if (center == null) {
      return const ColoredBox(
        color: AppAppearance.background,
        child: Center(
          child: Text(
            'Aguardando a localização da loja para exibir o mapa.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    final cameraPosition = outForDelivery ? courier : center;
    final hasDeliveryRoute =
        outForDelivery && store != null && destination != null;
    final mapPadding = EdgeInsets.fromLTRB(
      AppAppearance.layoutSize48,
      120,
      AppAppearance.layoutSize48,
      MediaQuery.sizeOf(context).height * _trackingSheetInitialSize,
    );
    return OsmMap(
      key: ValueKey(tracking.id),
      controller: _mapController,
      initialCenter: center,
      initialZoom: homeMapZoom,
      fitPoints: hasDeliveryRoute
          ? [store, destination]
          : cameraPosition == null
          ? [center]
          : const [],
      fitPadding: mapPadding,
      markers: _markers(tracking),
      routePoints: outForDelivery ? _trackingRoutePoints : const [],
      cameraFollowPosition: _mapUserInteracted ? null : cameraPosition,
      cameraFollowZoom: outForDelivery ? homeMapFollowZoom : homeMapMaxZoom,
      cameraFollowPadding: mapPadding,
      onUserInteraction: () {
        if (!_mapUserInteracted) setState(() => _mapUserInteracted = true);
      },
    );
  }

  Widget _storeProfileCard(StoreOrderTracking tracking) {
    final imageUrl = tracking.store.imageUrl?.trim();
    final address = tracking.store.address?.trim();
    final storeName = tracking.store.name?.trim();
    final paymentMethod = switch (tracking.paymentMethod) {
      'CASH_ON_DELIVERY' => 'Dinheiro',
      'CASH_AT_PICKUP' => 'Dinheiro',
      'MERCADOPAGO_PIX' || 'PIX' => 'Pix',
      'CARD_ON_DELIVERY' ||
      'CARD_AT_PICKUP' ||
      'MERCADOPAGO_CARD' ||
      'CARD' => 'Maquininha',
      'CONTACT_STORE' => 'Combinado com a loja',
      _ => 'Pagamento',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppAppearance.spacing12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ClipOval(
                child: SizedBox(
                  width: AppAppearance.layoutSize52,
                  height: AppAppearance.layoutSize52,
                  child: imageUrl == null || imageUrl.isEmpty
                      ? _storeProfileImageFallback()
                      : OptimizedNetworkImage.network(
                          imageUrl,
                          fit: BoxFit.cover,
                          cacheWidth: 180,
                          errorBuilder: (_, _, _) =>
                              _storeProfileImageFallback(),
                        ),
                ),
              ),
              const SizedBox(width: AppAppearance.spacing12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      storeName == null || storeName.isEmpty
                          ? 'Loja do pedido'
                          : storeName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeBodyLarge,
                        fontWeight: AppAppearance.fontWeightExtraBold,
                      ),
                    ),
                    if (address != null && address.isNotEmpty) ...[
                      const SizedBox(height: AppAppearance.layoutSize4),
                      Text(
                        address,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: AppAppearance.paletteBlack54,
                          fontSize: AppAppearance.fontSizeCaption,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppAppearance.spacing16),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Valor ${_formatMoney(tracking.totalCents)}',
                  style: const TextStyle(
                    color: AppAppearance.paletteGreen,
                    fontSize: AppAppearance.fontSizeBodyLarge,
                    fontWeight: AppAppearance.fontWeightExtraBold,
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (tracking.paymentMethod == 'CASH_ON_DELIVERY' ||
                      tracking.paymentMethod == 'CASH_AT_PICKUP')
                    const Icon(
                      Icons.payments_rounded,
                      color: BrandColors.primary,
                    )
                  else if (tracking.paymentMethod == 'MERCADOPAGO_PIX' ||
                      tracking.paymentMethod == 'PIX')
                    const Icon(Icons.pix_rounded, color: BrandColors.primary)
                  else if (const {
                    'CARD_ON_DELIVERY',
                    'CARD_AT_PICKUP',
                    'MERCADOPAGO_CARD',
                    'CARD',
                  }.contains(tracking.paymentMethod))
                    const PaymentMachineIcon(
                      color: BrandColors.primary,
                      size: 24,
                    )
                  else
                    const Icon(
                      Icons.receipt_long_outlined,
                      color: BrandColors.primary,
                    ),
                  const SizedBox(width: AppAppearance.spacing8),
                  Text(
                    paymentMethod,
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppAppearance.ink,
                      fontWeight: AppAppearance.fontWeightBold,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _storeProfileImageFallback() => const DecoratedBox(
    decoration: BoxDecoration(color: AppAppearance.foodPrimarySurface),
    child: Center(
      child: Icon(
        Icons.storefront_rounded,
        size: AppAppearance.layoutSize28,
        color: BrandColors.primary,
      ),
    ),
  );

  Widget _trackingStatusCard(StoreOrderTracking tracking) {
    if (tracking.status == 'CANCELLED') {
      return Padding(
        padding: const EdgeInsets.only(top: AppAppearance.spacing12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Icon(
              Icons.check_circle_rounded,
              size: AppAppearance.layoutSize64,
              color: AppAppearance.paletteGreen,
            ),
            const SizedBox(height: AppAppearance.spacing8),
            const Text(
              'CANCELADO',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: AppAppearance.paletteGreen,
                fontSize: AppAppearance.fontSizeDisplayExtraLarge,
                fontWeight: AppAppearance.fontWeightExtraBold,
              ),
            ),
            const SizedBox(height: AppAppearance.spacing8),
            const Text(
              'Este pedido foi cancelado.',
              textAlign: TextAlign.center,
            ),
            ValueListenableBuilder<int?>(
              valueListenable: _storeReturnCountdown,
              builder: (context, seconds, _) {
                if (seconds == null) return const SizedBox.shrink();
                return Column(
                  children: [
                    const SizedBox(height: AppAppearance.spacing12),
                    Text('Voltando para a loja em $seconds s'),
                    const SizedBox(height: AppAppearance.spacing8),
                    OutlinedButton.icon(
                      onPressed: _returningToStore ? null : _returnToStore,
                      style: AppAppearance.outlinedButtonStyle(
                        foregroundColor: AppAppearance.appRed,
                        minimumSize: const Size.fromHeight(48),
                      ),
                      icon: const Icon(Icons.storefront_outlined),
                      label: const Text('Voltar para loja agora'),
                    ),
                  ],
                );
              },
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.only(top: AppAppearance.spacing12),
      child: StoreOrderProgressTimeline(
        status: tracking.status,
        deliveryMethod: tracking.deliveryMethod,
        showCurrentAndNextOnly: true,
      ),
    );
  }

  Widget _cancelOrderButton(StoreOrderTracking tracking, {Key? key}) {
    final cancelling = _cancellingOrderId == tracking.id;
    return TextButton(
      key: key ?? const ValueKey('store-order-cancel-button'),
      onPressed: cancelling || tracking.cancellationApprovalRequired
          ? null
          : () => unawaited(_cancelOrder(tracking)),
      style: AppAppearance.textButtonStyle(
        foregroundColor: AppAppearance.appRed,
        minimumSize: const Size.fromHeight(40),
        padding: EdgeInsets.zero,
      ),
      child: Text(
        cancelling
            ? 'Cancelando pedido…'
            : tracking.cancellationApprovalRequired
            ? 'Aguardando decisão da loja'
            : tracking.status == 'CANCELLATION_PENDING'
            ? 'Tentar cancelamento novamente'
            : 'Cancelar pedido',
      ),
    );
  }

  Widget _trackingDetails(StoreOrderTracking tracking) {
    final outForDelivery = canOfferDeliveryRadar(
      deliveryMethod: tracking.deliveryMethod,
      status: tracking.status,
    );
    final reviewableItems = tracking.status == 'COMPLETED'
        ? tracking.items.where((item) => item.productId != null).toList()
        : const <StoreOrderItemSummary>[];
    return Padding(
      padding: const EdgeInsets.only(top: AppAppearance.spacing12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (outForDelivery) ...[
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const ValueKey('store-order-locate-courier'),
                onPressed: () => unawaited(
                  context.push('/client/store-delivery-radar/${tracking.id}'),
                ),
                icon: const RideRadarLocateIcon(),
                label: const Text('Localizar entrega'),
                style: OutlinedButton.styleFrom(
                  backgroundColor: Colors.transparent,
                  foregroundColor: BrandColors.primary,
                  side: const BorderSide(
                    color: BrandColors.primary,
                    width: 1.5,
                  ),
                  minimumSize: const Size.fromHeight(54),
                  textStyle: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w800,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusLarge,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppAppearance.spacing8),
          ],
          if (tracking.deliveryAddress?.isNotEmpty == true)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.location_on_outlined),
              title: const Text('Endereço de entrega'),
              subtitle: Text(tracking.deliveryAddress!),
            ),
          if (outForDelivery && tracking.courier == null)
            const Padding(
              padding: EdgeInsets.only(top: AppAppearance.spacing10),
              child: Text('Aguardando a primeira localização do entregador…'),
            ),
          if (tracking.courier != null)
            Padding(
              padding: const EdgeInsets.only(top: AppAppearance.spacing8),
              child: Text(
                _courierLocationLabel(tracking.courier!),
                style: const TextStyle(
                  color: AppAppearance.paletteBlack54,
                  fontSize: AppAppearance.fontSizeCaption,
                ),
              ),
            ),
          if (_deliveryPin != null) ...[
            const SizedBox(height: AppAppearance.layoutSize14),
            Container(
              padding: const EdgeInsets.all(AppAppearance.spacing14),
              decoration: BoxDecoration(
                color: AppAppearance.colorFFF2F6F0,
                borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
              ),
              child: Column(
                children: [
                  const Text('Informe este PIN ao entregador'),
                  const SizedBox(height: AppAppearance.layoutSize4),
                  Text(
                    _deliveryPin!,
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeDisplayHeading,
                      fontWeight: AppAppearance.fontWeightBlack,
                      letterSpacing: AppAppearance.letterSpacing5,
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (reviewableItems.isNotEmpty) ...[
            const SizedBox(height: AppAppearance.layoutSize16),
            const Text(
              'Avalie os produtos deste pedido',
              style: TextStyle(fontWeight: AppAppearance.fontWeightExtraBold),
            ),
            for (final item in reviewableItems)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  item.productName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: item.reviewRating == null
                    ? null
                    : Text('${item.reviewRating}/5 estrelas'),
                trailing: item.reviewRating == null
                    ? TextButton(
                        onPressed:
                            _submittingProductReviewIds.contains(
                              '${tracking.id}:${item.productId}',
                            )
                            ? null
                            : () => unawaited(_reviewProduct(tracking, item)),
                        child: const Text('Avaliar'),
                      )
                    : const Icon(
                        Icons.star_rounded,
                        color: AppAppearance.colorFFE0A100,
                      ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _orderChatCard(StoreOrderTracking tracking) {
    final readOnly = const {'COMPLETED', 'CANCELLED'}.contains(tracking.status);
    final canChatWithCourier =
        tracking.deliveryMethod == 'DELIVERY' &&
        tracking.status == 'OUT_FOR_DELIVERY';

    Widget chatAction({
      required String label,
      required String channel,
      required IconData icon,
    }) => SizedBox(
      width: double.infinity,
      child: TextButton(
        key: ValueKey('store-order-chat-$channel'),
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => StoreOrderChatScreen(
              service: _storeService,
              orderId: tracking.id,
              channel: channel,
              title: tracking.store.name?.trim().isNotEmpty == true
                  ? tracking.store.name!.trim()
                  : 'Loja do pedido',
              subtitle: 'Chat do pedido',
            ),
          ),
        ),
        style: AppAppearance.textButtonStyle(
          minimumSize: const Size.fromHeight(48),
          padding: const EdgeInsets.symmetric(
            vertical: AppAppearance.spacing12,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: BrandColors.primary),
            const SizedBox(width: AppAppearance.spacing8),
            Flexible(
              child: Text(
                label,
                style: const TextStyle(
                  color: BrandColors.ink,
                  fontSize: AppAppearance.fontSizeBodyLarge,
                  fontWeight: AppAppearance.fontWeightBold,
                ),
              ),
            ),
          ],
        ),
      ),
    );

    return Padding(
      padding: const EdgeInsets.only(top: AppAppearance.spacing8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          chatAction(
            label: readOnly ? 'Ver conversa' : 'Conversar com a loja',
            channel: 'store',
            icon: Icons.chat_bubble_outline_rounded,
          ),
          if (canChatWithCourier)
            chatAction(
              label: 'Conversar com o entregador',
              channel: 'courier',
              icon: Icons.delivery_dining_rounded,
            ),
          if (!readOnly && _canShowCancellationAction(tracking)) ...[
            const SizedBox(height: AppAppearance.spacing8),
            _cancelOrderButton(tracking),
          ],
        ],
      ),
    );
  }

  Widget _trackingHeader() => Positioned(
    top: 0,
    left: 0,
    right: 0,
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppAppearance.spacing12,
          AppAppearance.spacing8,
          AppAppearance.spacing12,
          0,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Tooltip(
              message: 'Início · o acompanhamento do pedido continua ativo',
              child: Material(
                color: AppAppearance.surface,
                elevation: 4,
                borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
                child: InkWell(
                  key: const ValueKey('store-order-tracking-home'),
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusLarge,
                  ),
                  onTap: () => context.go('/client/home'),
                  child: const SizedBox(
                    height: AppAppearance.layoutSize48,
                    child: Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: AppAppearance.spacing12,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.home_rounded),
                          SizedBox(width: AppAppearance.layoutSize4),
                          Icon(
                            Icons.arrow_forward_rounded,
                            size: AppAppearance.layoutSize18,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (_mapUserInteracted)
              Material(
                color: AppAppearance.surface,
                elevation: 4,
                shape: const CircleBorder(),
                child: IconButton(
                  tooltip: 'Centralizar mapa',
                  onPressed: () => setState(() => _mapUserInteracted = false),
                  icon: const Icon(Icons.my_location_rounded),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _trackingLayout(
    StoreOrderTracking tracking,
    CustomerStoreOrder? selectedOrder,
  ) {
    final document = _screenLayout?.document;
    const requiredSlots = {
      'store_order_status',
      'store_order_summary',
      'store_profile',
      'store_order_conversations',
      'store_order_details',
    };
    if (document == null || !document.nativeSlots.containsAll(requiredSlots)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _trackingStatusCard(tracking),
          _orderSummaryCard(tracking),
          _storeProfileCard(tracking),
          _orderChatCard(tracking),
          _trackingReviewAndDetails(tracking, selectedOrder),
        ],
      );
    }
    return LayoutDocumentRenderer(
      document: document,
      nativeSlots: {
        'store_order_status': (_, _) => _trackingStatusCard(tracking),
        'store_order_summary': (_, _) => _orderSummaryCard(tracking),
        'store_profile': (_, _) => _storeProfileCard(tracking),
        'store_order_conversations': (_, _) => _orderChatCard(tracking),
        'store_order_details': (_, _) =>
            _trackingReviewAndDetails(tracking, selectedOrder),
      },
    );
  }

  Widget _trackingReviewAndDetails(
    StoreOrderTracking tracking,
    CustomerStoreOrder? selectedOrder,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (selectedOrder?.status == 'COMPLETED')
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.only(
              top: AppAppearance.spacing4,
              right: AppAppearance.spacing8,
            ),
            child: selectedOrder!.reviewRating == null
                ? TextButton.icon(
                    onPressed: _submittingReviewIds.contains(selectedOrder.id)
                        ? null
                        : () => unawaited(_reviewOrder(selectedOrder)),
                    icon: const Icon(Icons.star_outline_rounded),
                    label: const Text('Avaliar loja'),
                  )
                : Semantics(
                    label:
                        'Avaliação enviada: '
                        '${selectedOrder.reviewRating} de 5 estrelas',
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          color: AppAppearance.colorFFE0A100,
                        ),
                        const SizedBox(width: AppAppearance.layoutSize4),
                        Text(
                          '${selectedOrder.reviewRating}/5',
                          style: const TextStyle(
                            fontWeight: AppAppearance.fontWeightBold,
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
        ),
      _trackingDetails(tracking),
    ],
  );

  Widget _trackingSheet(
    StoreOrderTracking tracking,
    CustomerStoreOrder? selectedOrder,
  ) => Positioned.fill(
    child: DraggableScrollableSheet(
      initialChildSize: _trackingSheetInitialSize,
      minChildSize: 0.2,
      maxChildSize: 0.88,
      snap: true,
      snapSizes: const [_trackingSheetInitialSize, 0.88],
      builder: (context, scrollController) => Material(
        color: AppAppearance.surface,
        elevation: 8,
        borderRadius: const BorderRadius.vertical(
          top: Radius.circular(AppAppearance.radiusLargePlus),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListView(
          controller: scrollController,
          padding: EdgeInsets.fromLTRB(
            AppAppearance.spacing16,
            AppAppearance.spacing8,
            AppAppearance.spacing16,
            MediaQuery.paddingOf(context).bottom + AppAppearance.spacing24,
          ),
          children: [
            Center(
              child: Container(
                width: AppAppearance.layoutSize40,
                height: AppAppearance.layoutSize4,
                decoration: BoxDecoration(
                  color: AppAppearance.paletteBlack26,
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusSmall,
                  ),
                ),
              ),
            ),
            const SizedBox(height: AppAppearance.spacing12),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: AppAppearance.spacing12),
                child: Text(
                  _error!,
                  style: const TextStyle(color: AppAppearance.paletteRed),
                ),
              ),
            _trackingLayout(tracking, selectedOrder),
          ],
        ),
      ),
    ),
  );

  Widget _orderSummaryCard(StoreOrderTracking tracking) => Padding(
    padding: const EdgeInsets.only(top: AppAppearance.spacing12),
    child: CustomerStoreOrderSummaryCard(
      order: tracking,
      storeName: tracking.store.name ?? 'Loja do pedido',
      statusLabel: _statusLabel(tracking),
      deliveryAddress: tracking.deliveryAddress,
      initiallyExpanded: false,
      flat: true,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final selected = _tracking;
    final selectedOrder = _orders
        .where((order) => order.id == _selectedOrderId)
        .firstOrNull;
    return Scaffold(
      extendBodyBehindAppBar: selected != null,
      appBar: selected == null && !_loading && _selectedOrderId == null
          ? AppBar(
              title: const Text('Acompanhamento do pedido'),
              actions: [
                IconButton(
                  tooltip: 'Atualizar pedido',
                  onPressed: () => unawaited(_refresh()),
                  icon: const Icon(Icons.refresh),
                ),
              ],
            )
          : null,
      body: (_loading || _selectedOrderId != null) && selected == null
          ? const Center(child: ClientListCardSkeletonList(itemCount: 3))
          : selected == null
          ? AppStatusView(
              icon: Icons.receipt_long_outlined,
              message:
                  _error ?? 'Você ainda não tem um pedido para acompanhar.',
              actionLabel: 'Tentar novamente',
              onAction: () => unawaited(_refresh()),
            )
          : Stack(
              children: [
                Positioned.fill(child: _trackingMap(selected)),
                _trackingSheet(selected, selectedOrder),
                _trackingHeader(),
              ],
            ),
    );
  }
}
