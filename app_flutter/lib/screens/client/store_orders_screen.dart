import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../models/store.dart';
import '../../providers/auth_provider.dart';
import '../../services/maps_service.dart';
import '../../services/store_service.dart';
import '../../theme/app_appearance.dart';
import '../../utils/app_logger.dart';
import '../../widgets/app_ui/app_dialog.dart';
import '../../widgets/client_section_navigation_bar.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/customer_store_order_summary_card.dart';
import '../../widgets/osm_map.dart';
import '../../widgets/store_order_progress_timeline.dart';

class StoreOrdersScreen extends StatefulWidget {
  const StoreOrdersScreen({super.key, this.storeService});

  final StoreService? storeService;

  @override
  State<StoreOrdersScreen> createState() => _StoreOrdersScreenState();
}

class _StoreOrdersScreenState extends State<StoreOrdersScreen> {
  late final StoreService _storeService;
  late final bool _ownsStoreService;
  late final MapsService _maps;
  final MapController _mapController = MapController();
  Timer? _refreshTimer;
  Timer? _storeReturnTimer;
  final ValueNotifier<int?> _storeReturnCountdown = ValueNotifier(null);
  Duration? _trackingPollingInterval;
  List<CustomerStoreOrder> _orders = const [];
  List<LatLng> _trackingRoutePoints = const [];
  StoreOrderTracking? _tracking;
  String? _selectedOrderId;
  String? _trackingRouteKey;
  int _trackingRouteGeneration = 0;
  String? _deliveryPin;
  String? _error;
  bool _loading = true;
  bool _refreshingTracking = false;
  String? _cancellingOrderId;
  String? _returnStoreSlug;
  bool _returningToStore = false;
  final Set<String> _submittingReviewIds = {};
  final Set<String> _submittingProductReviewIds = {};

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    _ownsStoreService = widget.storeService == null;
    _storeService =
        widget.storeService ?? StoreService(tokenProvider: () => auth.token);
    _maps = MapsService(tokenProvider: () => auth.token);
    unawaited(_loadOrders());
    _syncTrackingPolling();
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _storeReturnTimer?.cancel();
    _storeReturnCountdown.dispose();
    if (_ownsStoreService) _storeService.dispose();
    _maps.dispose();
    _mapController.dispose();
    super.dispose();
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
            ? 'O pedido será cancelado e o estorno integral do Pix será solicitado.'
            : pendingPix
            ? 'O pedido será cancelado e o Pix pendente será invalidado.'
            : 'A loja ainda não retirou o pedido. Deseja mesmo cancelar?',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Voltar'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          style: TextButton.styleFrom(foregroundColor: AppAppearance.appRed),
          child: const Text('Cancelar pedido'),
        ),
      ],
    );
    if (shouldCancel != true || !mounted) return;

    setState(() => _cancellingOrderId = tracking.id);
    try {
      final status = await _storeService.cancelCustomerStoreOrder(tracking.id);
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
      }
      await _refresh();
      if (!mounted) return;
      if (status == 'CANCELLATION_PENDING') {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Cancelamento solicitado. Aguardando confirmação do pagamento.',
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
    final interval = _tracking?.status == 'OUT_FOR_DELIVERY'
        ? const Duration(seconds: 5)
        : const Duration(seconds: 20);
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
    if (tracking.status != 'PENDING') return false;
    final storeName = tracking.store.name?.toLowerCase() ?? '';
    return storeName.contains('farm') || storeName.contains('drogaria');
  }

  static String _statusLabel(String status) => switch (status) {
    'CANCELLATION_PENDING' => 'Cancelamento em andamento',
    'ACCEPTED' => 'Aceito pela loja',
    'PREPARING' => 'Em preparo',
    'READY_FOR_PICKUP' => 'Aguardando entregador',
    'OUT_FOR_DELIVERY' => 'Saiu para entrega',
    'COMPLETED' => 'Entregue',
    'CANCELLED' => 'Cancelado',
    _ => 'Aguardando a loja',
  };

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
      markers.add(homeMapPin(point: store, semanticLabel: 'Estabelecimento'));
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
    final center = courier ?? store ?? destination;
    if (center == null) {
      return const Padding(
        padding: EdgeInsets.all(AppAppearance.spacing16),
        child: Text('O mapa ficará disponível quando a loja informar a rota.'),
      );
    }
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
      child: SizedBox(
        height: AppAppearance.layoutSize250,
        child: OsmMap(
          key: ValueKey(tracking.id),
          controller: _mapController,
          initialCenter: center,
          initialZoom: homeMapZoom,
          fitPoints: outForDelivery && store != null && destination != null
              ? [store, destination]
              : const [],
          markers: _markers(tracking),
          routePoints: outForDelivery ? _trackingRoutePoints : const [],
          cameraFollowPosition: courier,
          cameraFollowZoom: homeMapFollowZoom,
        ),
      ),
    );
  }

  Widget _storeProfileCard(StoreOrderTracking tracking) {
    final imageUrl = tracking.store.imageUrl?.trim();
    final address = tracking.store.address?.trim();
    final storeName = tracking.store.name?.trim();
    return Card(
      margin: const EdgeInsets.only(top: AppAppearance.spacing12),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 180,
            child: imageUrl == null || imageUrl.isEmpty
                ? _storeProfileImageFallback()
                : Image.network(
                    imageUrl,
                    fit: BoxFit.cover,
                    cacheWidth: 1200,
                    errorBuilder: (_, _, _) => _storeProfileImageFallback(),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(AppAppearance.spacing16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  storeName == null || storeName.isEmpty
                      ? 'Loja do pedido'
                      : storeName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeHeadingSmall,
                    fontWeight: AppAppearance.fontWeightExtraBold,
                  ),
                ),
                if (address != null && address.isNotEmpty) ...[
                  const SizedBox(height: AppAppearance.layoutSize8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(
                        Icons.location_on_outlined,
                        size: AppAppearance.layoutSize18,
                        color: AppAppearance.paletteBlack54,
                      ),
                      const SizedBox(width: AppAppearance.layoutSize4),
                      Expanded(
                        child: Text(
                          address,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: AppAppearance.paletteBlack54,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _storeProfileImageFallback() => const DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [AppAppearance.freshBuyerBrand, AppAppearance.colorFF321071],
      ),
    ),
    child: Center(
      child: Icon(
        Icons.storefront_rounded,
        size: AppAppearance.layoutSize72,
        color: AppAppearance.paletteWhite,
      ),
    ),
  );

  Widget _trackingStatusCard(StoreOrderTracking tracking) {
    if (tracking.status == 'CANCELLED') {
      return Card(
        margin: const EdgeInsets.only(top: AppAppearance.spacing12),
        child: Padding(
          padding: const EdgeInsets.all(AppAppearance.spacing20),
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
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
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
                        style: OutlinedButton.styleFrom(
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
        ),
      );
    }

    return Card(
      margin: const EdgeInsets.only(top: AppAppearance.spacing12),
      child: Padding(
        padding: const EdgeInsets.all(AppAppearance.spacing16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_statusLabel(tracking.status)),
            StoreOrderProgressTimeline(
              status: tracking.status,
              deliveryMethod: tracking.deliveryMethod,
              showCurrentAndNextOnly: true,
            ),
            if (_canShowCancellationAction(tracking)) ...[
              const SizedBox(height: AppAppearance.layoutSize12),
              TextButton.icon(
                onPressed: _cancellingOrderId == tracking.id
                    ? null
                    : () => unawaited(_cancelOrder(tracking)),
                style: TextButton.styleFrom(
                  foregroundColor: AppAppearance.appRed,
                  minimumSize: const Size.fromHeight(48),
                ),
                icon: _cancellingOrderId == tracking.id
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          color: AppAppearance.appRed,
                          strokeWidth: 2,
                        ),
                      )
                    : const Icon(Icons.cancel_outlined),
                label: Text(
                  tracking.status == 'CANCELLATION_PENDING'
                      ? 'Tentar cancelamento novamente'
                      : 'Cancelar pedido',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _trackingDetails(StoreOrderTracking tracking) {
    final outForDelivery = tracking.status == 'OUT_FOR_DELIVERY';
    final reviewableItems = tracking.status == 'COMPLETED'
        ? tracking.items.where((item) => item.productId != null).toList()
        : const <StoreOrderItemSummary>[];
    return Card(
      margin: const EdgeInsets.only(top: AppAppearance.spacing12),
      child: Padding(
        padding: const EdgeInsets.all(AppAppearance.spacing16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (tracking.deliveryAddress?.isNotEmpty == true)
              Text(
                tracking.deliveryAddress!,
                style: const TextStyle(color: AppAppearance.paletteBlack54),
              ),
            const SizedBox(height: AppAppearance.layoutSize12),
            _trackingMap(tracking),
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
                  borderRadius: BorderRadius.circular(
                    AppAppearance.radiusInput,
                  ),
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
            const SizedBox(height: AppAppearance.layoutSize12),
            Text(
              'Total ${_formatMoney(tracking.totalCents)} • '
              '${tracking.paymentMethod == 'CASH_ON_DELIVERY' ? 'Pague ao receber' : tracking.paymentStatus}',
              style: const TextStyle(fontWeight: AppAppearance.fontWeightBold),
            ),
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
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = _tracking;
    final selectedOrder = _orders
        .where((order) => order.id == _selectedOrderId)
        .firstOrNull;
    final activeOrder = _orders.where((order) => order.isActive).firstOrNull;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Meus pedidos'),
        actions: [
          IconButton(
            tooltip: 'Atualizar pedidos',
            onPressed: () => unawaited(_refresh()),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: ClientListCardSkeletonList(itemCount: 3))
          : _orders.isEmpty
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(
                    Icons.receipt_long_outlined,
                    size: AppAppearance.layoutSize54,
                  ),
                  const SizedBox(height: AppAppearance.layoutSize12),
                  const Text('Você ainda não fez pedidos.'),
                  TextButton(
                    onPressed: () => context.go('/client/home'),
                    child: const Text('Voltar ao início'),
                  ),
                ],
              ),
            )
          : ListView(
              padding: EdgeInsets.fromLTRB(
                AppAppearance.pageGutter(context),
                AppAppearance.spacing16,
                AppAppearance.pageGutter(context),
                AppAppearance.spacing16,
              ),
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(
                      bottom: AppAppearance.spacing10,
                    ),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: AppAppearance.paletteRed),
                    ),
                  ),
                if (selected != null) ...[
                  _storeProfileCard(selected),
                  _trackingStatusCard(selected),
                  Padding(
                    padding: const EdgeInsets.only(
                      top: AppAppearance.spacing12,
                    ),
                    child: CustomerStoreOrderSummaryCard(
                      order: selected,
                      storeName: selected.store.name ?? 'Loja do pedido',
                      statusLabel: _statusLabel(selected.status),
                      deliveryAddress: selected.deliveryAddress,
                      initiallyExpanded: false,
                    ),
                  ),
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
                                onPressed:
                                    _submittingReviewIds.contains(
                                      selectedOrder.id,
                                    )
                                    ? null
                                    : () => unawaited(
                                        _reviewOrder(selectedOrder),
                                      ),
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
                                    const SizedBox(
                                      width: AppAppearance.layoutSize4,
                                    ),
                                    Text(
                                      '${selectedOrder.reviewRating}/5',
                                      style: const TextStyle(
                                        fontWeight:
                                            AppAppearance.fontWeightBold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                    ),
                  _trackingDetails(selected),
                ],
              ],
            ),
      bottomNavigationBar: ClientSectionNavigationBar(
        currentLocation: '/client/store-orders',
        hasActiveStoreOrder: activeOrder != null,
        activeStoreOrderStatus: activeOrder?.status,
      ),
    );
  }
}
