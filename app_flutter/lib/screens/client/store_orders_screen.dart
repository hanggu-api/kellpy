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
import '../../widgets/client_section_navigation_bar.dart';
import '../../widgets/osm_map.dart';
import '../../widgets/store_order_progress_timeline.dart';

class StoreOrdersScreen extends StatefulWidget {
  const StoreOrdersScreen({super.key});

  @override
  State<StoreOrdersScreen> createState() => _StoreOrdersScreenState();
}

class _StoreOrdersScreenState extends State<StoreOrdersScreen> {
  late final StoreService _storeService;
  late final MapsService _maps;
  final MapController _mapController = MapController();
  Timer? _refreshTimer;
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
  final Set<String> _submittingReviewIds = {};
  final Set<String> _submittingProductReviewIds = {};

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    _storeService = StoreService(tokenProvider: () => auth.token);
    _maps = MapsService(tokenProvider: () => auth.token);
    unawaited(_loadOrders());
    _syncTrackingPolling();
  }

  @override
  void dispose() {
    _refreshTimer?.cancel();
    _storeService.dispose();
    _maps.dispose();
    _mapController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    await _loadOrders(quiet: true);
    final selectedId = _selectedOrderId;
    if (selectedId != null) await _loadTracking(selectedId, quiet: true);
  }

  Future<void> _loadOrders({bool quiet = false}) async {
    if (_loading && quiet) return;
    try {
      final orders = await _storeService.getCustomerStoreOrders();
      if (!mounted) return;
      final nextSelection =
          _selectedOrderId ??
          orders.where((order) => !_isFinished(order.status)).firstOrNull?.id ??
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

  void _selectOrder(CustomerStoreOrder order) {
    setState(() {
      _selectedOrderId = order.id;
      _tracking = null;
      _trackingRouteGeneration++;
      _trackingRouteKey = null;
      _trackingRoutePoints = const [];
      _deliveryPin = null;
    });
    _syncTrackingPolling();
    unawaited(_loadTracking(order.id));
  }

  Future<void> _reviewOrder(CustomerStoreOrder order) async {
    final commentController = TextEditingController();
    var rating = 5;
    final review = await showModalBottomSheet<Map<String, Object?>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppAppearance.paletteWhite,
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
    final review = await showModalBottomSheet<Map<String, Object?>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: AppAppearance.paletteWhite,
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

  static String _statusLabel(String status) => switch (status) {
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
      markers.add(
        Marker(
          point: store,
          width: AppAppearance.layoutSize44,
          height: AppAppearance.layoutSize48,
          child: const Icon(
            Icons.storefront_rounded,
            color: AppAppearance.origem,
            size: AppAppearance.layoutSize38,
          ),
        ),
      );
    }
    if (destination != null) {
      markers.add(
        Marker(
          point: destination,
          width: AppAppearance.layoutSize44,
          height: AppAppearance.layoutSize48,
          child: const Icon(
            Icons.location_on_rounded,
            color: AppAppearance.destino,
            size: AppAppearance.layoutSize40,
          ),
        ),
      );
    }
    if (courier != null) {
      markers.add(
        Marker(
          point: courier,
          width: AppAppearance.layoutSize48,
          height: AppAppearance.layoutSize48,
          child: const CircleAvatar(
            backgroundColor: AppAppearance.ink,
            child: Icon(
              Icons.delivery_dining,
              color: AppAppearance.paletteWhite,
            ),
          ),
        ),
      );
    }
    return markers;
  }

  Widget _trackingMap(StoreOrderTracking tracking) {
    final outForDelivery = tracking.status == 'OUT_FOR_DELIVERY';
    final courier = _point(tracking.courier);
    final center =
        courier ?? _point(tracking.store) ?? _point(tracking.destination);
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
          initialZoom: 14,
          markers: _markers(tracking),
          routePoints: outForDelivery ? _trackingRoutePoints : const [],
          cameraFollowPosition: courier,
          cameraFollowZoom: 15,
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
            Text(
              tracking.store.name ?? 'Pedido da loja',
              style: const TextStyle(
                fontSize: AppAppearance.fontSizeTitle,
                fontWeight: AppAppearance.fontWeightExtraBold,
              ),
            ),
            const SizedBox(height: AppAppearance.layoutSize6),
            Text(_statusLabel(tracking.status)),
            StoreOrderProgressTimeline(
              status: tracking.status,
              deliveryMethod: tracking.deliveryMethod,
            ),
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
          ? const Center(child: CircularProgressIndicator())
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
              padding: const EdgeInsets.all(AppAppearance.spacing16),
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
                for (final order in _orders)
                  Card(
                    child: Column(
                      children: [
                        ListTile(
                          selected: order.id == _selectedOrderId,
                          leading: const Icon(Icons.receipt_long_outlined),
                          title: Text(order.storeName),
                          subtitle: Text(
                            '${_statusLabel(order.status)} • '
                            '${_formatMoney(order.totalCents)}',
                          ),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _selectOrder(order),
                        ),
                        if (order.status == 'COMPLETED')
                          Align(
                            alignment: Alignment.centerRight,
                            child: Padding(
                              padding: const EdgeInsets.only(
                                right: AppAppearance.spacing12,
                                bottom: AppAppearance.spacing8,
                              ),
                              child: order.reviewRating == null
                                  ? TextButton.icon(
                                      onPressed:
                                          _submittingReviewIds.contains(
                                            order.id,
                                          )
                                          ? null
                                          : () =>
                                                unawaited(_reviewOrder(order)),
                                      icon: const Icon(
                                        Icons.star_outline_rounded,
                                      ),
                                      label: const Text('Avaliar loja'),
                                    )
                                  : Semantics(
                                      label:
                                          'Avaliação enviada: '
                                          '${order.reviewRating} de 5 estrelas',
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
                                            '${order.reviewRating}/5',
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
                      ],
                    ),
                  ),
                if (selected != null) _trackingDetails(selected),
              ],
            ),
      bottomNavigationBar: ClientSectionNavigationBar(
        currentLocation: '/client/store-orders',
        hasActiveStoreOrder: _orders.any((order) => order.isActive),
      ),
    );
  }
}
