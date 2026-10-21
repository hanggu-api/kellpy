import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../constants/api_config.dart';
import '../services/maps_service.dart';
import 'place_detail_scaffold.dart';
import 'place_group_config.dart';

/// Base das 4 páginas por grupo (Parte 2).
///
/// Busca perfil + cardápio genérico no backend e monta o scaffold.
/// Cada grupo passa o `group` e a seção específica; o layout é o mesmo,
/// mudando só o banco (Farmácia A/B, Comida A/B).
class GroupPlacePage extends StatefulWidget {
  final PlacePrediction prediction;
  final PlaceGroup group;
  final TokenProvider? tokenProvider;
  final String? publicSlug;
  final void Function(double lat, double lng)? onRideHere;
  final Widget Function(
    PlaceProfileData? profile,
    List<PlaceCatalogItem> catalog,
    bool loading,
    bool catalogLoadFailed,
  )?
  sectionBuilder;

  const GroupPlacePage({
    super.key,
    required this.prediction,
    required this.group,
    this.tokenProvider,
    this.publicSlug,
    this.onRideHere,
    this.sectionBuilder,
  });

  @override
  State<GroupPlacePage> createState() => _GroupPlacePageState();
}

class _GroupPlacePageState extends State<GroupPlacePage> {
  late final MapsService _maps;
  PlaceProfileData? _profile;
  List<PlaceCatalogItem> _catalog = const [];
  bool _loading = true;
  bool _catalogLoadFailed = false;

  @override
  void initState() {
    super.initState();
    _maps = MapsService(tokenProvider: widget.tokenProvider);
    _load();
  }

  @override
  void dispose() {
    _maps.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final loc = widget.prediction.location;
    try {
      final results = await Future.wait([
        _maps.getPlaceProfile(
          placeId: widget.prediction.placeId,
          name: widget.prediction.mainText,
          address: widget.prediction.description,
          lat: loc?.lat,
          lng: loc?.lng,
          publicSlug: widget.publicSlug,
        ),
        _maps
            .getPlaceMenu(
              placeId: widget.prediction.placeId,
              name: widget.prediction.mainText,
              lat: loc?.lat,
              lng: loc?.lng,
              publicSlug: widget.publicSlug,
            )
            .catchError((Object _) => null),
      ]);
      if (!mounted) return;
      final profile = results[0] as PlaceProfileData?;
      final menu = results[1] as PlaceMenuData?;
      setState(() {
        _profile = profile;
        _catalog = [
          for (final cat in menu?.categories ?? const <PlaceMenuCategoryData>[])
            for (final item in cat.items)
              PlaceCatalogItem(
                productKey: item.productKey,
                name: item.name,
                description: item.description,
                image: item.imageUrl == null
                    ? ''
                    : '${ApiConfig.baseUrl}${item.imageUrl}',
                price: item.price,
                priceOriginal: item.priceOriginal,
                category: cat.name,
                priceCents: item.priceCents,
                optionGroups: item.optionGroups,
              ),
        ];
        _catalogLoadFailed = menu == null;
        _loading = false;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _catalogLoadFailed = true;
          _loading = false;
        });
      }
    }
  }

  Future<void> _sharePlace() async {
    try {
      final slug =
          widget.publicSlug ??
          (await _maps.createPublicPlaceLink(widget.prediction)).slug;
      final url = '${ApiConfig.publicWebBaseUrl}/$slug';
      await SharePlus.instance.share(
        ShareParams(
          text:
              'Confira ${widget.prediction.mainText ?? widget.prediction.description}: $url',
        ),
      );
    } catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível compartilhar a loja: $error')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.prediction;
    final loc = p.location;
    return PlaceDetailScaffold(
      group: widget.group,
      title: p.mainText ?? p.description,
      category: p.category.isNotEmpty ? p.category : null,
      rating: _profile?.ratingLabel,
      ratingCount: _profile?.userRatingsTotal,
      openLabel: _profile?.openStatusLabel ?? p.openStatusLabel,
      openNow: _profile?.openNow ?? p.openNow,
      coverUrl: _profile?.coverUrl,
      infoAddress: _profile?.address.isNotEmpty == true
          ? _profile!.address
          : p.description,
      infoPhone: _profile?.phone,
      directionsUrl: _profile?.directionsUrl.isNotEmpty == true
          ? _profile!.directionsUrl
          : 'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(p.description)}',
      openingHours: _profile?.openingHours ?? const [],
      groupSection: widget.sectionBuilder?.call(
        _profile,
        _catalog,
        _loading,
        _catalogLoadFailed,
      ),
      onShare: _sharePlace,
      storeKey:
          widget.group == PlaceGroup.food || widget.group == PlaceGroup.pharmacy
          ? (_profile?.placeId.isNotEmpty == true
                ? _profile!.placeId
                : widget.prediction.placeId)
          : null,
      onRideHere: widget.onRideHere != null && loc != null
          ? () => widget.onRideHere!(loc.lat, loc.lng)
          : null,
      showPlaceActions: widget.group == PlaceGroup.pharmacy,
      showInfoCard: widget.group != PlaceGroup.pharmacy,
    );
  }
}
