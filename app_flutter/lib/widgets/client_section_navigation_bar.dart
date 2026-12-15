import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/services/store_cart.dart';
import 'package:flowai/services/store_service.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/utils/app_logger.dart';
import 'package:flowai/utils/perf_monitor.dart';
import 'remote_asset_image.dart';

class ClientSectionNavigationBar extends StatefulWidget {
  const ClientSectionNavigationBar({
    super.key,
    required this.currentLocation,
    this.checkoutAction,
    this.hasActiveStoreOrder,
    this.activeStoreOrderStatus,
    this.compact = false,
    this.hideBagDestination = false,
    this.storeServiceFactory,
  });

  final String currentLocation;
  final Widget? checkoutAction;
  final bool? hasActiveStoreOrder;
  final String? activeStoreOrderStatus;
  final bool compact;
  final bool hideBagDestination;
  final StoreService Function(String? Function())? storeServiceFactory;

  @override
  State<ClientSectionNavigationBar> createState() =>
      _ClientSectionNavigationBarState();
}

class _ClientSectionNavigationBarState
    extends State<ClientSectionNavigationBar>
    with WidgetsBindingObserver {
  static const _orderRefreshInterval = Duration(seconds: 10);

  Timer? _orderRefreshTimer;
  StoreService? _storeService;
  StoreService? _inFlightOrderService;
  final Set<StoreService> _servicesPendingDisposal = {};
  String? _activeUserId;
  String? _activeToken;
  String? _activeOrderStatus;
  String? _activeOrderDeliveryMethod;
  int _orderRequest = 0;
  bool _orderRefreshInProgress = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  Uri get _currentUri =>
      Uri.tryParse(widget.currentLocation) ?? Uri.parse(widget.currentLocation);

  void _goHome() {
    // O destino do ícone Início é sempre a Home. A sacola possui seu
    // próprio botão de ação; usar `activeRoute` aqui fazia o toque parecer
    // inoperante quando a sacola mantinha a loja atual como rota ativa.
    context.go('/client/home');
  }

  void _goToRoute(String route) {
    final routeUri = Uri.tryParse(route) ?? Uri.parse(route);
    final currentUri = GoRouter.of(context).state.uri;
    if (_normalizeRoute(routeUri) != _normalizeRoute(currentUri)) {
      context.go(route);
    }
  }

  void _goToBag(bool hasActiveStoreOrder) {
    if (hasActiveStoreOrder) {
      context.go('/client/store-orders');
      return;
    }
    final cart = context.read<StoreCart?>();
    if (cart == null || cart.isEmpty) {
      context.go('/client/pharmacies');
      return;
    }
    context.go(cart.activeRoute ?? '/cart');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _configureOrderPolling();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _configureOrderPolling();
      unawaited(_refreshActiveOrder());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive) {
      _orderRefreshTimer?.cancel();
      _orderRefreshTimer = null;
    }
  }

  @override
  void didUpdateWidget(covariant ClientSectionNavigationBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hasActiveStoreOrder != widget.hasActiveStoreOrder ||
        oldWidget.activeStoreOrderStatus != widget.activeStoreOrderStatus ||
        oldWidget.checkoutAction != widget.checkoutAction) {
      _configureOrderPolling();
    }
    if (oldWidget.currentLocation != widget.currentLocation &&
        widget.hasActiveStoreOrder == null &&
        widget.activeStoreOrderStatus == null &&
        widget.checkoutAction == null) {
      unawaited(_refreshActiveOrder());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _orderRefreshTimer?.cancel();
    _disposeStoreService(_storeService);
    super.dispose();
  }

  void _configureOrderPolling() {
    if (widget.hasActiveStoreOrder != null ||
        widget.activeStoreOrderStatus != null ||
        widget.checkoutAction != null) {
      _stopOrderPolling(clearStatus: true);
      return;
    }

    final auth = Provider.of<AuthProvider?>(context);
    final user = auth?.user;
    final token = auth?.token;
    if (user?.role != 'CLIENT' ||
        user?.id == null ||
        token == null ||
        token.isEmpty) {
      _stopOrderPolling(clearStatus: true);
      return;
    }
    final userId = user!.id;
    if (_activeUserId == userId && _activeToken == token) return;

    _orderRefreshTimer?.cancel();
    _orderRequest++;
    _disposeStoreService(_storeService);
    _activeUserId = userId;
    _activeToken = token;
    _storeService =
        widget.storeServiceFactory?.call(() => _activeToken) ??
        StoreService(tokenProvider: () => _activeToken);
    unawaited(_refreshActiveOrder());
    _orderRefreshTimer = Timer.periodic(_orderRefreshInterval, (_) {
      PerfMonitor.countEvent('timer.client.active_order_status_tick');
      unawaited(_refreshActiveOrder());
    });
  }

  void _stopOrderPolling({required bool clearStatus}) {
    _orderRefreshTimer?.cancel();
    _orderRefreshTimer = null;
    _orderRequest++;
    _disposeStoreService(_storeService);
    _storeService = null;
    _activeUserId = null;
    _activeToken = null;
    if (clearStatus &&
        (_activeOrderStatus != null || _activeOrderDeliveryMethod != null)) {
      setState(() {
        _activeOrderStatus = null;
        _activeOrderDeliveryMethod = null;
      });
    }
  }

  Future<void> _refreshActiveOrder() async {
    final service = _storeService;
    if (service == null || _orderRefreshInProgress) return;
    _orderRefreshInProgress = true;
    _inFlightOrderService = service;
    final request = ++_orderRequest;
    try {
      final orders = await service.getCustomerStoreOrders();
      if (!mounted || request != _orderRequest) return;
      final activeOrder = orders.where((order) => order.isActive).firstOrNull;
      setState(() {
        _activeOrderStatus = activeOrder?.status;
        _activeOrderDeliveryMethod = activeOrder?.deliveryMethod;
      });
    } catch (error, stack) {
      AppLogger.warn(
        'ClientSectionNavigationBar',
        'Não foi possível atualizar a visibilidade do menu de pedidos.',
        error: error,
        stack: stack,
      );
    } finally {
      _orderRefreshInProgress = false;
      _inFlightOrderService = null;
      if (_servicesPendingDisposal.remove(service)) {
        service.dispose();
      }
      if (mounted && !identical(_storeService, service)) {
        unawaited(_refreshActiveOrder());
      }
    }
  }

  void _disposeStoreService(StoreService? service) {
    if (service == null) return;
    if (identical(service, _inFlightOrderService)) {
      _servicesPendingDisposal.add(service);
      return;
    }
    service.dispose();
  }

  String _normalizeRoute(Uri uri) {
    final params = Map<String, dynamic>.from(uri.queryParameters);
    final entries = params.entries.toList()
      ..sort((a, b) => a.key.compareTo(b.key));
    return Uri(
      path: uri.path,
      queryParameters: {for (final entry in entries) entry.key: entry.value},
    ).toString();
  }

  int _selectedIndex({
    required bool showsPharmacyDestination,
    required bool hidesBagDestination,
  }) {
    final uri = _currentUri;
    final path = uri.path;
    final rideRequest = uri.queryParameters['rideRequest'];

    if (path.startsWith('/client/explore') ||
        path.startsWith('/client/service-professionals')) {
      return 1;
    }
    if (path == '/client/home' && rideRequest == 'carro') return 2;
    if (showsPharmacyDestination && path.startsWith('/client/pharmacies')) {
      return 3;
    }
    if (path.startsWith('/client/store-orders') || path == '/cart') return 3;
    if (path.startsWith('/client/food')) return hidesBagDestination ? 3 : 4;
    return 0;
  }

  String _orderTabLabel(String? status, {String? deliveryMethod}) =>
      switch (status) {
        'CANCELLATION_PENDING' => 'Cancelando',
        'PENDING' => 'Aguardando',
        'ACCEPTED' => 'Aceito',
        'PREPARING' => 'Em preparo',
        'READY_FOR_PICKUP' =>
          deliveryMethod == 'PICKUP'
              ? 'Pronto para retirada'
              : 'Aguardando entregador',
        'OUT_FOR_DELIVERY' => 'A caminho',
        _ => 'Pedido ativo',
      };

  Widget _activeOrderAction(String status) => Semantics(
    button: true,
    label: 'Acompanhar pedido: $status',
    child: SizedBox(
      height: widget.compact
          ? AppAppearance.layoutSize52
          : AppAppearance.layoutSize58,
      child: FilledButton(
        key: const ValueKey('client-active-order-action'),
        style: AppAppearance.filledButtonStyle(
          backgroundColor: AppAppearance.origem,
          foregroundColor: AppAppearance.paletteWhite,
          padding: const EdgeInsets.symmetric(
            horizontal: AppAppearance.spacing8,
          ),
        ),
        onPressed: () => _goToBag(true),
        child: Row(
          children: [
            _bagIcon(size: widget.compact ? 20 : 24),
            const SizedBox(width: AppAppearance.layoutSize8),
            Expanded(
              child: Text(status, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
            const SizedBox(width: AppAppearance.layoutSize4),
            const Icon(Icons.arrow_forward_rounded),
          ],
        ),
      ),
    ),
  );

  Widget _globalCartAction(StoreCart cart) {
    final itemLabel =
        '${cart.itemCount} ${cart.itemCount == 1 ? 'item' : 'itens'}';
    final total = cart.subtotalCents;
    return Semantics(
      button: true,
      label: 'Abrir sacola com $itemLabel',
      child: SizedBox(
        height: AppAppearance.layoutSize58,
        child: FilledButton(
          key: const ValueKey('client-global-cart-action'),
          style: AppAppearance.filledButtonStyle(
            backgroundColor: const Color(0xFFE53935),
            foregroundColor: AppAppearance.paletteWhite,
            padding: const EdgeInsets.symmetric(
              horizontal: AppAppearance.spacing12,
            ),
          ),
          onPressed: () => context.go('/cart'),
          child: Row(
            children: [
              RemoteAssetImage(
                assetPath: 'assets/icon/icone2/sacolas-de-compras.webp',
                width: AppAppearance.layoutSize30,
                height: AppAppearance.layoutSize30,
                fit: BoxFit.contain,
                excludeFromSemantics: true,
                fallbackToLocal: true,
              ),
              const SizedBox(width: AppAppearance.layoutSize8),
              Expanded(
                child: Text(
                  'Ver sacola · $itemLabel',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (total != null) Text(formatStorePrice(total)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _compactShortcut({
    required Key key,
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    final color = selected
        ? AppAppearance.primary
        : Theme.of(context).colorScheme.onSurfaceVariant;
    return SizedBox(
      width: AppAppearance.layoutSize68,
      height: widget.compact
          ? AppAppearance.layoutSize56
          : AppAppearance.layoutSize64,
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color, size: widget.compact ? 20 : 24),
            const SizedBox(height: AppAppearance.layoutSize2),
            Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: widget.compact
                    ? AppAppearance.fontSizeCaptionSmall
                    : AppAppearance.fontSizeCaption,
                fontWeight: AppAppearance.fontWeightSemiBold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final activeOrderStatus =
        widget.activeStoreOrderStatus ?? _activeOrderStatus;
    final hasActiveStoreOrder =
        widget.hasActiveStoreOrder ?? activeOrderStatus != null;
    final cart = context.watch<StoreCart?>();
    final cartIsEmpty = cart == null || cart.isEmpty;
    final showsPharmacyDestination = cartIsEmpty && !hasActiveStoreOrder;
    final hidesBagDestination =
        widget.hideBagDestination &&
        !showsPharmacyDestination &&
        !hasActiveStoreOrder;
    final compactAction = hasActiveStoreOrder
        ? _activeOrderAction(
            _orderTabLabel(
              activeOrderStatus,
              deliveryMethod: widget.activeStoreOrderStatus == null
                  ? _activeOrderDeliveryMethod
                  : null,
            ),
          )
        : widget.checkoutAction ??
              (cartIsEmpty ? null : _globalCartAction(cart));
    final isUnselectedRoute =
        _currentUri.path.startsWith('/client/profile') ||
        (_currentUri.path.startsWith('/client/pharmacies') &&
            !showsPharmacyDestination);
    final routes = <String>[
      '/client/home',
      '/client/explore',
      '/client/home?rideRequest=carro',
    ];
    if (!hidesBagDestination) {
      routes.add(
        hasActiveStoreOrder
            ? '/client/store-orders'
            : cartIsEmpty
            ? '/client/pharmacies'
            : cart.activeRoute ?? '/cart',
      );
    }
    routes.add('/client/food');
    final colorScheme = Theme.of(context).colorScheme;
    final selectedIndex = _selectedIndex(
      showsPharmacyDestination: showsPharmacyDestination,
      hidesBagDestination: hidesBagDestination,
    );
    double scale(int i) => i == selectedIndex ? 1.5 : 0.8;
    double iconSize(
      int index, {
      required double baseSize,
      bool scaleWhenExpanded = true,
    }) {
      if (widget.compact) return index == selectedIndex ? 22 : 18;
      return scaleWhenExpanded ? baseSize * scale(index) : baseSize;
    }

    final overflowDestinations = <({String route, String label, Widget icon})>[
      (
        route: routes[0],
        label: 'Início',
        icon: const Icon(Icons.home_rounded, size: 24),
      ),
      (
        route: routes[1],
        label: 'Explorar',
        icon: const Icon(Icons.explore_rounded, size: 24),
      ),
      (
        route: routes[2],
        label: 'Pedir carro',
        icon: _requestCarIcon(scale: 24 / 36),
      ),
      if (!hidesBagDestination)
        (
          route: routes[3],
          label: showsPharmacyDestination ? 'Remédio' : 'Sacola',
          icon: showsPharmacyDestination
              ? _medicineIcon(size: 24)
              : _bagIcon(size: 24),
        ),
      (route: '/client/food', label: 'Comida', icon: _foodIcon(size: 24)),
      (
        route: '/client/profile',
        label: 'Conta',
        icon: const Icon(Icons.person_outline_rounded, size: 24),
      ),
    ];

    if (compactAction != null) {
      return Theme(
        data: Theme.of(context).copyWith(
          colorScheme: colorScheme.copyWith(primary: AppAppearance.primary),
        ),
        child: Container(
          decoration: BoxDecoration(
            color: AppAppearance.paletteWhite,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(AppAppearance.radiusSheet),
            ),
            border: Border(top: BorderSide(color: AppAppearance.colorFFE7E3EB)),
            boxShadow: [AppAppearance.componentShadow15],
          ),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppAppearance.radiusSheet),
            ),
            child: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppAppearance.spacing12,
                  AppAppearance.spacing8,
                  AppAppearance.spacing12,
                  AppAppearance.spacing8,
                ),
                child: Row(
                  children: [
                    _compactShortcut(
                      key: const ValueKey('client-home-shortcut'),
                      label: 'Início',
                      icon: Icons.home_rounded,
                      selected: _currentUri.path.startsWith('/client/home'),
                      onTap: _goHome,
                    ),
                    const SizedBox(width: AppAppearance.layoutSize8),
                    if (hasActiveStoreOrder) ...[
                      _compactShortcut(
                        key: const ValueKey('client-explore-shortcut'),
                        label: 'Explorar',
                        icon: Icons.explore_rounded,
                        selected: _currentUri.path.startsWith(
                          '/client/explore',
                        ),
                        onTap: () => context.go('/client/explore'),
                      ),
                      const SizedBox(width: AppAppearance.layoutSize8),
                    ],
                    Expanded(child: compactAction),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Theme(
      data: Theme.of(context).copyWith(
        colorScheme: colorScheme.copyWith(
          primary: isUnselectedRoute
              ? colorScheme.onSurfaceVariant
              : AppAppearance.primary,
          secondaryContainer: AppAppearance.neutralSurface,
        ),
      ),
      child: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            color: AppAppearance.paletteWhite,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(AppAppearance.radiusSheet),
            ),
            border: const Border(
              top: BorderSide(color: AppAppearance.colorFFE7E3EB),
            ),
            boxShadow: [AppAppearance.componentShadow15],
          ),
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(AppAppearance.radiusSheet),
            ),
            child: Row(
              children: [
                Expanded(
                  child: NavigationBar(
                    height: widget.compact
                        ? AppAppearance.layoutSize64
                        : AppAppearance.layoutSize76,
                    backgroundColor: AppAppearance.surface,
                    elevation: AppAppearance.layoutSize0,
                    indicatorColor: isUnselectedRoute
                        ? AppAppearance.paletteTransparent
                        : AppAppearance.neutralSurface,
                    selectedIndex: selectedIndex,
                    onDestinationSelected: (index) {
                      if (!hidesBagDestination && index == 3) {
                        _goToBag(hasActiveStoreOrder);
                        return;
                      }
                      final route = routes[index];
                      final routeUri = Uri.tryParse(route) ?? Uri.parse(route);
                      final actualLocation = GoRouter.of(context).state.uri;
                      if (_normalizeRoute(routeUri) !=
                          _normalizeRoute(actualLocation)) {
                        context.go(route);
                      }
                    },
                    destinations: [
                      NavigationDestination(
                        icon: Icon(
                          Icons.home_outlined,
                          size: iconSize(0, baseSize: 31),
                        ),
                        selectedIcon: Icon(
                          isUnselectedRoute
                              ? Icons.home_outlined
                              : Icons.home_rounded,
                          size: iconSize(0, baseSize: 31),
                        ),
                        label: 'Início',
                      ),
                      NavigationDestination(
                        icon: Icon(
                          Icons.explore_outlined,
                          size: iconSize(1, baseSize: 31),
                        ),
                        selectedIcon: Icon(
                          Icons.explore_rounded,
                          size: iconSize(1, baseSize: 31),
                        ),
                        label: 'Explorar',
                      ),
                      NavigationDestination(
                        icon: _requestCarIcon(
                          scale: iconSize(2, baseSize: 36) / 36,
                        ),
                        selectedIcon: _requestCarIcon(
                          scale: iconSize(2, baseSize: 36) / 36,
                        ),
                        label: 'Pedir carro',
                      ),
                      if (!hidesBagDestination)
                        NavigationDestination(
                          icon: showsPharmacyDestination
                              ? _medicineIcon(
                                  size: iconSize(
                                    3,
                                    baseSize: 36,
                                    scaleWhenExpanded: false,
                                  ),
                                )
                              : _bagIcon(
                                  size: iconSize(
                                    3,
                                    baseSize: 36,
                                    scaleWhenExpanded: false,
                                  ),
                                ),
                          selectedIcon: showsPharmacyDestination
                              ? _medicineIcon(
                                  size: iconSize(
                                    3,
                                    baseSize: 36,
                                    scaleWhenExpanded: false,
                                  ),
                                )
                              : _bagIcon(
                                  size: iconSize(
                                    3,
                                    baseSize: 36,
                                    scaleWhenExpanded: false,
                                  ),
                                ),
                          label: hasActiveStoreOrder
                              ? _orderTabLabel(
                                  activeOrderStatus,
                                  deliveryMethod:
                                      widget.activeStoreOrderStatus == null
                                      ? _activeOrderDeliveryMethod
                                      : null,
                                )
                              : showsPharmacyDestination
                              ? 'Remédio'
                              : 'Sacola',
                        ),
                      NavigationDestination(
                        icon: _foodIcon(
                          size: iconSize(routes.length - 1, baseSize: 48),
                        ),
                        selectedIcon: _foodIcon(
                          size: iconSize(routes.length - 1, baseSize: 48),
                        ),
                        label: 'Comida',
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  key: const ValueKey('client-overflow-menu'),
                  tooltip: 'Mais opções',
                  onSelected: _goToRoute,
                  itemBuilder: (context) => [
                    for (final destination in overflowDestinations)
                      PopupMenuItem<String>(
                        key: ValueKey(
                          'client-overflow-item-${destination.route}',
                        ),
                        value: destination.route,
                        child: Row(
                          children: [
                            SizedBox(
                              width: 24,
                              height: 24,
                              child: destination.icon,
                            ),
                            const SizedBox(width: AppAppearance.spacing12),
                            Text(destination.label),
                          ],
                        ),
                      ),
                  ],
                  icon: const Icon(Icons.more_vert),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _foodIcon({required double size}) => RemoteAssetImage(
    assetPath: 'assets/icon/icone2/comida-rapida.webp',
    width: size,
    height: size,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
  );

  Widget _bagIcon({double size = 36}) => RemoteAssetImage(
    assetPath: 'assets/icon/icone2/sacolas-de-compras.webp',
    width: size,
    height: size,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
    fallbackToLocal: false,
  );

  Widget _medicineIcon({required double size}) => RemoteAssetImage(
    assetPath: 'assets/icon/icone2/remedio.webp',
    width: size,
    height: size,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
  );

  Widget _requestCarIcon({double scale = 1}) => RemoteAssetImage(
    assetPath: 'assets/icon/icone2/carro.webp',
    width: AppAppearance.layoutSize36 * scale,
    height: AppAppearance.layoutSize36 * scale,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
  );
}
