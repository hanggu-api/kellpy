import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../providers/auth_provider.dart';
import '../services/maps_service.dart';
import '../services/route_recovery.dart';
import 'food_place_page.dart';
import 'fuel_place_page.dart';
import 'hotel_place_page.dart';
import 'pharmacy_place_page.dart';
import 'place_page.dart';

class PublicPlaceRoute extends StatefulWidget {
  const PublicPlaceRoute({required this.slug, super.key});

  final String slug;

  @override
  State<PublicPlaceRoute> createState() => _PublicPlaceRouteState();
}

class _PublicPlaceRouteState extends State<PublicPlaceRoute> {
  late final MapsService _maps;
  PublicPlaceLinkData? _link;
  Object? _error;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _maps = MapsService();
    _load();
  }

  @override
  void dispose() {
    _maps.dispose();
    super.dispose();
  }

  Future<void> _load() async {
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
        return PlacePage(
          prediction: prediction,
          publicSlug: link.slug,
          onRideHere: location == null
              ? null
              : () => _requestRide(location.lat, location.lng),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final link = _link;
    if (_error != null || link == null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.store_mall_directory_outlined, size: 48),
                const SizedBox(height: 12),
                Text(
                  link == null && _error == null
                      ? 'Esta página de loja não existe.'
                      : 'Não foi possível carregar esta loja.',
                  textAlign: TextAlign.center,
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Tente novamente. ${_error.toString()}',
                    textAlign: TextAlign.center,
                  ),
                ],
                const SizedBox(height: 16),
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
