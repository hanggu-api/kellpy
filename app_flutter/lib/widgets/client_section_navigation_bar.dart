import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'package:flowai/providers/auth_provider.dart';
import 'package:flowai/services/store_cart.dart';
import 'package:flowai/services/store_service.dart';
import 'package:flowai/theme/app_appearance.dart';
import 'package:flowai/utils/app_logger.dart';
import 'remote_asset_image.dart';

class ClientSectionNavigationBar extends StatefulWidget {
  const ClientSectionNavigationBar({
    super.key,
    required this.currentLocation,
    this.checkoutAction,
    this.hasActiveStoreOrder,
    this.activeStoreOrderStatus,
  });

  final String currentLocation;
  final Widget? checkoutAction;
  final bool? hasActiveStoreOrder;
  final String? activeStoreOrderStatus;

  @override
  State<ClientSectionNavigationBar> createState() =>
      _ClientSectionNavigationBarState();
}

class _ClientSectionNavigationBarState
    extends State<ClientSectionNavigationBar> {
  static const _orderRefreshInterval = Duration(seconds: 30);

  Timer? _orderRefreshTimer;
  StoreService? _storeService;
  String? _activeUserId;
  String? _activeToken;
  String? _activeOrderStatus;
  int _orderRequest = 0;

  Uri get _currentUri =>
      Uri.tryParse(widget.currentLocation) ?? Uri.parse(widget.currentLocation);

  void _goHome() {
    final cart = context.read<StoreCart?>();
    context.go(cart?.activeRoute ?? '/client/home');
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
    _orderRefreshTimer?.cancel();
    _storeService?.dispose();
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
    _storeService?.dispose();
    _activeUserId = userId;
    _activeToken = token;
    _storeService = StoreService(tokenProvider: () => _activeToken);
    unawaited(_refreshActiveOrder());
    _orderRefreshTimer = Timer.periodic(
      _orderRefreshInterval,
      (_) => unawaited(_refreshActiveOrder()),
    );
  }

  void _stopOrderPolling({required bool clearStatus}) {
    _orderRefreshTimer?.cancel();
    _orderRefreshTimer = null;
    _orderRequest++;
    _storeService?.dispose();
    _storeService = null;
    _activeUserId = null;
    _activeToken = null;
    if (clearStatus && _activeOrderStatus != null) {
      setState(() => _activeOrderStatus = null);
    }
  }

  Future<void> _refreshActiveOrder() async {
    final service = _storeService;
    if (service == null) return;
    final request = ++_orderRequest;
    try {
      final orders = await service.getCustomerStoreOrders();
      if (!mounted || request != _orderRequest) return;
      final activeOrder = orders.where((order) => order.isActive).firstOrNull;
      setState(() => _activeOrderStatus = activeOrder?.status);
    } catch (error, stack) {
      AppLogger.warn(
        'ClientSectionNavigationBar',
        'Não foi possível atualizar a visibilidade do menu de pedidos.',
        error: error,
        stack: stack,
      );
    }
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

  int _selectedIndex({required bool showsPharmacyDestination}) {
    final uri = _currentUri;
    final path = uri.path;
    final rideRequest = uri.queryParameters['rideRequest'];

    if (path.startsWith('/client/explore')) return 1;
    if (path == '/client/home' && rideRequest == 'carro') return 2;
    if (showsPharmacyDestination && path.startsWith('/client/pharmacies')) {
      return 3;
    }
    if (path.startsWith('/client/store-orders') || path == '/cart') return 3;
    if (path.startsWith('/client/food')) return 4;
    return 0;
  }

  String _orderTabLabel(String? status) => switch (status) {
    'CANCELLATION_PENDING' => 'Cancelando',
    'PENDING' => 'Aguardando',
    'ACCEPTED' => 'Aceito',
    'PREPARING' => 'Em preparo',
    'READY_FOR_PICKUP' => 'Pronto',
    'OUT_FOR_DELIVERY' => 'A caminho',
    _ => 'Pedido ativo',
  };

  Widget _activeOrderAction(String status) => Semantics(
    button: true,
    label: 'Acompanhar pedido: $status',
    child: SizedBox(
      height: AppAppearance.layoutSize58,
      child: FilledButton(
        key: const ValueKey('client-active-order-action'),
        style: FilledButton.styleFrom(
          backgroundColor: AppAppearance.origem,
          foregroundColor: AppAppearance.paletteWhite,
          padding: const EdgeInsets.symmetric(
            horizontal: AppAppearance.spacing8,
          ),
        ),
        onPressed: () => _goToBag(true),
        child: Row(
          children: [
            _bagIcon(size: 24),
            const SizedBox(width: AppAppearance.layoutSize8),
            Expanded(
              child: Text(status, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    ),
  );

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
      height: AppAppearance.layoutSize64,
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
        onTap: onTap,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: color),
            const SizedBox(height: AppAppearance.layoutSize2),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: AppAppearance.fontSizeCaption,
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
    final compactAction = hasActiveStoreOrder
        ? _activeOrderAction(_orderTabLabel(activeOrderStatus))
        : widget.checkoutAction;
    final isUnselectedRoute =
        _currentUri.path.startsWith('/client/profile') ||
        (_currentUri.path.startsWith('/client/pharmacies') &&
            !showsPharmacyDestination);
    final routes = [
      '/client/home',
      '/client/explore',
      '/client/home?rideRequest=carro',
      hasActiveStoreOrder
          ? '/client/store-orders'
          : cartIsEmpty
          ? '/client/pharmacies'
          : cart.activeRoute ?? '/cart',
      '/client/food',
    ];
    final colorScheme = Theme.of(context).colorScheme;
    final selectedIndex = _selectedIndex(
      showsPharmacyDestination: showsPharmacyDestination,
    );
    double scale(int i) => i == selectedIndex ? 1.5 : 0.8;
    if (compactAction != null) {
      return Theme(
        data: Theme.of(context).copyWith(
          colorScheme: colorScheme.copyWith(
            primary: AppAppearance.primary,
          ),
        ),
        child: Container(
          decoration: const BoxDecoration(
            color: AppAppearance.paletteWhite,
            borderRadius: BorderRadius.vertical(
              top: Radius.circular(AppAppearance.radiusSheet),
            ),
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
      child: Container(
        decoration: const BoxDecoration(
          color: AppAppearance.paletteWhite,
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppAppearance.radiusSheet),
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
                  height: AppAppearance.layoutSize76,
                  backgroundColor: AppAppearance.surface,
                  elevation: AppAppearance.layoutSize0,
                  indicatorColor: isUnselectedRoute
                      ? Colors.transparent
                      : AppAppearance.neutralSurface,
                  selectedIndex: selectedIndex,
                  onDestinationSelected: (index) {
                    if (index == 3) {
                      _goToBag(hasActiveStoreOrder);
                      return;
                    }
                    final route = routes[index];
                    final routeUri = Uri.tryParse(route) ?? Uri.parse(route);
                    if (_normalizeRoute(routeUri) !=
                        _normalizeRoute(_currentUri)) {
                      context.go(route);
                    }
                  },
                  destinations: [
                    NavigationDestination(
                      icon: Icon(Icons.home_outlined, size: 31.0 * scale(0)),
                      selectedIcon: Icon(
                        isUnselectedRoute
                            ? Icons.home_outlined
                            : Icons.home_rounded,
                        size: 31.0 * scale(0),
                      ),
                      label: 'Início',
                    ),
                    NavigationDestination(
                      icon: Icon(Icons.explore_outlined, size: 31.0 * scale(1)),
                      selectedIcon: Icon(
                        Icons.explore_rounded,
                        size: 31.0 * scale(1),
                      ),
                      label: 'Explorar',
                    ),
                    NavigationDestination(
                      icon: _requestCarIcon(scale: scale(2)),
                      selectedIcon: _requestCarIcon(scale: scale(2)),
                      label: 'Pedir carro',
                    ),
                    NavigationDestination(
                      icon: showsPharmacyDestination
                          ? _medicineIcon()
                          : _bagIcon(),
                      selectedIcon: showsPharmacyDestination
                          ? _medicineIcon()
                          : _bagIcon(),
                      label: hasActiveStoreOrder
                          ? _orderTabLabel(activeOrderStatus)
                          : showsPharmacyDestination
                          ? 'Remédio'
                          : 'Sacola',
                    ),
                    NavigationDestination(
                      icon: _foodIcon(scale: scale(4)),
                      selectedIcon: _foodIcon(scale: scale(4)),
                      label: 'Comida',
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                key: const ValueKey('client-overflow-menu'),
                tooltip: 'Mais opções',
                onSelected: (value) {
                  if (value == 'pharmacy') context.go('/client/pharmacies');
                  if (value == 'account') context.go('/client/profile');
                },
                itemBuilder: (context) => const [
                  PopupMenuItem(
                    value: 'pharmacy',
                    child: Row(
                      children: [
                        Icon(Icons.medical_services_outlined),
                        SizedBox(width: AppAppearance.spacing12),
                        Text('Pedir remédio'),
                      ],
                    ),
                  ),
                  PopupMenuItem(
                    value: 'account',
                    child: Row(
                      children: [
                        Icon(Icons.person_outline_rounded),
                        SizedBox(width: AppAppearance.spacing12),
                        Text('Conta'),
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
    );
  }

  Widget _foodIcon({double scale = 1.0}) => RemoteAssetImage(
    assetPath: 'assets/icon/comida-rapida.png',
    width: 48.0 * scale,
    height: 48.0 * scale,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
    fallbackToLocal: false,
  );

  Widget _bagIcon({double size = 36}) => RemoteAssetImage(
    assetPath: 'assets/icon/sacolas-de-compras.webp',
    width: size,
    height: size,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
    fallbackToLocal: false,
  );

  Widget _medicineIcon() => Image.asset(
    'assets/icon/remedio.webp',
    width: AppAppearance.layoutSize36,
    height: AppAppearance.layoutSize36,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
  );

  Widget _requestCarIcon({double scale = 1}) => Image.asset(
    'assets/icon/gps_14397514.png',
    width: AppAppearance.layoutSize36 * scale,
    height: AppAppearance.layoutSize36 * scale,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
  );
}
