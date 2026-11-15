import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import 'package:flowai/providers/auth_provider.dart';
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
  });

  final String currentLocation;
  final Widget? checkoutAction;
  final bool? hasActiveStoreOrder;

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
  bool _hasActiveStoreOrder = false;
  int _orderRequest = 0;

  Uri get _currentUri =>
      Uri.tryParse(widget.currentLocation) ?? Uri.parse(widget.currentLocation);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _configureOrderPolling();
  }

  @override
  void didUpdateWidget(covariant ClientSectionNavigationBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hasActiveStoreOrder != widget.hasActiveStoreOrder ||
        oldWidget.checkoutAction != widget.checkoutAction) {
      _configureOrderPolling();
    }
  }

  @override
  void dispose() {
    _orderRefreshTimer?.cancel();
    _storeService?.dispose();
    super.dispose();
  }

  void _configureOrderPolling() {
    if (widget.hasActiveStoreOrder != null || widget.checkoutAction != null) {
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
    if (clearStatus && _hasActiveStoreOrder) {
      setState(() => _hasActiveStoreOrder = false);
    }
  }

  Future<void> _refreshActiveOrder() async {
    final service = _storeService;
    if (service == null) return;
    final request = ++_orderRequest;
    try {
      final orders = await service.getCustomerStoreOrders();
      if (!mounted || request != _orderRequest) return;
      setState(
        () => _hasActiveStoreOrder = orders.any((order) => order.isActive),
      );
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

  int _selectedIndex(bool hasActiveStoreOrder) {
    final uri = _currentUri;
    final path = uri.path;
    final rideRequest = uri.queryParameters['rideRequest'];

    if (path.startsWith('/client/explore')) return 1;
    if (path == '/client/home' && rideRequest == 'carro') return 2;
    if (path.startsWith('/client/store-orders')) {
      return hasActiveStoreOrder ? 3 : 0;
    }
    if (path.startsWith('/client/pharmacies')) {
      return hasActiveStoreOrder ? 0 : 3;
    }
    if (path.startsWith('/client/food')) return 4;
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final hasActiveStoreOrder =
        widget.hasActiveStoreOrder ?? _hasActiveStoreOrder;
    final isAccountRoute = _currentUri.path.startsWith('/client/profile');
    final routes = [
      '/client/home',
      '/client/explore',
      '/client/home?rideRequest=carro',
      hasActiveStoreOrder ? '/client/store-orders' : '/client/pharmacies',
      '/client/food',
    ];
    final colorScheme = Theme.of(context).colorScheme;
    final selectedIndex = _selectedIndex(hasActiveStoreOrder);
    double scale(int i) => i == selectedIndex ? 1.5 : 0.8;
    if (widget.checkoutAction != null) {
      return Theme(
        data: Theme.of(context).copyWith(
          colorScheme: colorScheme.copyWith(
            primary: AppAppearance.colorFF6B3FA0,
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
                    SizedBox(
                      width: AppAppearance.layoutSize68,
                      height: AppAppearance.layoutSize64,
                      child: InkWell(
                        key: const ValueKey('client-home-shortcut'),
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusLarge,
                        ),
                        onTap: () => context.go('/client/home'),
                        child: const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(
                              Icons.home_rounded,
                              color: AppAppearance.colorFF6B3FA0,
                            ),
                            SizedBox(height: AppAppearance.layoutSize2),
                            Text(
                              'Início',
                              style: TextStyle(
                                color: AppAppearance.colorFF6B3FA0,
                                fontSize: AppAppearance.fontSizeCaption,
                                fontWeight: AppAppearance.fontWeightSemiBold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(width: AppAppearance.layoutSize8),
                    Expanded(child: widget.checkoutAction!),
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
          primary: isAccountRoute
              ? colorScheme.onSurfaceVariant
              : AppAppearance.colorFF6B3FA0,
          secondaryContainer: AppAppearance.colorFFF2EAF8,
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
                  backgroundColor: AppAppearance.paletteWhite,
                  elevation: AppAppearance.layoutSize0,
                  indicatorColor: isAccountRoute
                      ? Colors.transparent
                      : AppAppearance.colorFFF2EAF8,
                  selectedIndex: _selectedIndex(hasActiveStoreOrder),
                  onDestinationSelected: (index) {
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
                        isAccountRoute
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
                      icon: hasActiveStoreOrder
                          ? const Icon(Icons.receipt_long_outlined)
                          : _medicineIcon(scale: scale(3)),
                      selectedIcon: hasActiveStoreOrder
                          ? const Icon(Icons.receipt_long_rounded)
                          : _medicineIcon(scale: scale(3)),
                      label: hasActiveStoreOrder ? 'Pedidos' : 'Pedir remédio',
                    ),
                    NavigationDestination(
                      icon: _foodIcon(scale: scale(4)),
                      selectedIcon: _foodIcon(scale: scale(4)),
                      label: 'Comida rápida',
                    ),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                key: const ValueKey('client-overflow-menu'),
                tooltip: 'Mais opções',
                onSelected: (value) {
                  if (value == 'account') context.go('/client/profile');
                },
                itemBuilder: (context) => const [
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

  Widget _medicineIcon({double scale = 1.0}) => RemoteAssetImage(
    assetPath: 'assets/icon/remedio.png',
    width: 41.0 * scale,
    height: 41.0 * scale,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
  );

  Widget _foodIcon({double scale = 1.0}) => RemoteAssetImage(
    assetPath: 'assets/icon/comida-rapida.png',
    width: 48.0 * scale,
    height: 48.0 * scale,
    fit: BoxFit.contain,
    excludeFromSemantics: true,
  );

  Widget _requestCarIcon({double scale = 1.0}) => ClipRect(
    child: SizedBox(
      width: 73.0 * scale,
      height: 52.0 * scale,
      child: OverflowBox(
        alignment: Alignment.center,
        minWidth: 73.0 * scale * 3,
        maxWidth: 73.0 * scale * 3,
        minHeight: 52.0 * scale,
        maxHeight: 52.0 * scale,
        child: RemoteAssetImage(
          assetPath: 'assets/icon/image_9965be09.jpg',
          width: 73.0 * scale * 3,
          height: 52.0 * scale,
          fit: BoxFit.fill,
          excludeFromSemantics: true,
        ),
      ),
    ),
  );
}
