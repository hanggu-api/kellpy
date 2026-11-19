import 'package:flutter/material.dart';
import '../theme/app_appearance.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../models/store.dart';
import '../services/maps_service.dart';
import '../services/route_recovery.dart';
import '../services/store_service.dart';
import '../utils/app_logger.dart';
import 'backend_storefront_page.dart';
import 'food_place_page.dart';
import 'fuel_place_page.dart';
import 'hotel_place_page.dart';
import 'pharmacy_place_page.dart';
import 'group_place_page.dart';
import 'skeleton.dart';

class PublicPlaceRoute extends StatefulWidget {
  const PublicPlaceRoute({
    required this.slug,
    this.initialStore,
    this.storeService,
    this.fallbackToClientHome = false,
    super.key,
  });

  final String slug;
  final StoreData? initialStore;
  final StoreService? storeService;
  final bool fallbackToClientHome;

  @override
  State<PublicPlaceRoute> createState() => _PublicPlaceRouteState();
}

class _PublicPlaceRouteState extends State<PublicPlaceRoute> {
  late final MapsService _maps;
  late final StoreService _stores;
  late final bool _ownsStoreService;
  PublicPlaceLinkData? _link;
  StoreData? _store;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _maps = MapsService();
    _ownsStoreService = widget.storeService == null;
    _stores =
        widget.storeService ??
        StoreService(tokenProvider: () => context.read<AuthProvider>().token);
    _load();
  }

  @override
  void dispose() {
    _maps.dispose();
    if (_ownsStoreService) _stores.dispose();
    super.dispose();
  }

  void _returnToClientHome() {
    if (!mounted) return;
    context.go('/client/home?cartCatalogUnavailable=1');
  }

  Future<void> _load() async {
    final initialStore = widget.initialStore;
    if (initialStore != null && initialStore.slug == widget.slug) {
      if (widget.fallbackToClientHome &&
          initialStore.status.trim().toLowerCase() != 'active') {
        _returnToClientHome();
        return;
      }
      if (!mounted) return;
      setState(() {
        _store = initialStore;
        _loading = false;
        _error = null;
      });
      return;
    }

    try {
      final store = await _stores.getStore(widget.slug);
      if (!mounted) return;
      if (widget.fallbackToClientHome &&
          store.status.trim().toLowerCase() != 'active') {
        _returnToClientHome();
        return;
      }
      setState(() {
        _store = store;
        _loading = false;
        _error = null;
      });
      return;
    } on StoreApiException catch (error, stack) {
      if (error.statusCode != 404) {
        AppLogger.warn(
          'PublicPlaceRoute',
          widget.fallbackToClientHome
              ? 'Não foi possível consultar o catálogo ${widget.slug}.'
              : 'Não foi possível consultar a vitrine ${widget.slug}; '
                    'tentando o perfil público do local.',
          error: error,
          stack: stack,
        );
      }
    } catch (error, stack) {
      AppLogger.warn(
        'PublicPlaceRoute',
        'Falha ao consultar a vitrine ${widget.slug}; '
            'tentando o perfil público do local.',
        error: error,
        stack: stack,
      );
    }

    if (widget.fallbackToClientHome) {
      _returnToClientHome();
      return;
    }

    try {
      final link = await _maps.getPublicPlaceLink(widget.slug);
      if (!mounted) return;
      setState(() {
        _link = link;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _requestRide(double lat, double lng) async {
    final auth = context.read<AuthProvider>();
    if (auth.user != null && auth.isProvider) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Entre com uma conta de passageiro para pedir uma corrida.',
          ),
        ),
      );
      return;
    }
    final link = _link!;
    final route = Uri(
      path: '/client/home',
      queryParameters: {
        'rideLat': '$lat',
        'rideLng': '$lng',
        'rideName': link.name,
        'rideAddress': link.address,
      },
    ).toString();
    if (auth.user == null) {
      await RouteRecoveryStorage.save(route);
      if (!mounted) return;
      context.go('/login');
      return;
    }
    if (!auth.isAuthenticated) {
      await RouteRecoveryStorage.save(route);
      if (!mounted) return;
      context.go('/login');
      return;
    }
    if (!mounted) return;
    context.go(route);
  }

  Widget _placePage(PublicPlaceLinkData link) {
    final prediction = link.toPrediction();
    final location = prediction.location;
    final onRide = location == null
        ? null
        : (double lat, double lng) => _requestRide(lat, lng);
    switch (link.group) {
      case PlaceGroup.food:
        return FoodPlacePage(
          prediction: prediction,
          publicSlug: link.slug,
          onRideHere: onRide,
        );
      case PlaceGroup.pharmacy:
        return PharmacyPlacePage(
          prediction: prediction,
          publicSlug: link.slug,
          onRideHere: onRide,
        );
      case PlaceGroup.fuel:
        return FuelPlacePage(
          prediction: prediction,
          publicSlug: link.slug,
          onRideHere: onRide,
        );
      case PlaceGroup.hotel:
        return HotelPlacePage(
          prediction: prediction,
          publicSlug: link.slug,
          onRideHere: onRide,
        );
      case PlaceGroup.generic:
        return GroupPlacePage(
          prediction: prediction,
          group: link.group,
          publicSlug: link.slug,
          onRideHere: location == null
              ? null
              : (lat, lng) => _requestRide(lat, lng),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = _store;
    if (store != null) {
      return BackendStorefrontPage(
        slug: store.slug,
        initialStore: store,
        storeService: _stores,
        fallbackToClientHomeOnLoadError: widget.fallbackToClientHome,
        tokenProvider: () => context.read<AuthProvider>().token,
        loadingWidget: const ClientScreenSkeleton(itemCount: 3),
      );
    }
    if (_loading) {
      return const Scaffold(body: ClientScreenSkeleton(itemCount: 3));
    }
    final link = _link;
    if (_error != null || link == null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppAppearance.spacing24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.store_mall_directory_outlined,
                  size: AppAppearance.layoutSize48,
                ),
                const SizedBox(height: AppAppearance.layoutSize12),
                Text(
                  link == null && _error == null
                      ? 'Esta página de loja não existe.'
                      : 'Não foi possível carregar esta loja.',
                  textAlign: TextAlign.center,
                ),
                if (_error != null) ...[
                  const SizedBox(height: AppAppearance.layoutSize8),
                  Text(
                    'Tente novamente. ${_error.toString()}',
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: AppAppearance.layoutSize16),
                FilledButton(
                  onPressed: _load,
                  child: const Text('Tentar novamente'),
                ),
                TextButton(
                  onPressed: () => context.go('/'),
                  child: const Text('Ir para o início'),
                ),
              ],
            ),
          ),
        ),
      );
    }
    return _placePage(link);
  }
}
