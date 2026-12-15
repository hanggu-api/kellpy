import 'dart:async';

import 'package:flutter/material.dart';
import '../../theme/app_appearance.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../models/store.dart';
import '../../services/food_service.dart';
import '../../services/maps_service.dart';
import '../../theme/brand_theme.dart';
import '../../utils/infinite_pagination.dart';
import '../../widgets/place_router.dart';
import '../../widgets/app_ui/app_dialog.dart';
import '../../widgets/fresh_buyer_search_overlay.dart';
import '../../widgets/place_distance_time_metrics.dart';
import '../../widgets/screen_layout_body.dart';
import 'client_explore_screen.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/app_ui/app_status_view.dart';

class FoodScreen extends StatefulWidget {
  const FoodScreen({super.key});
  @override
  State<FoodScreen> createState() => _FoodScreenState();
}

class _FoodScreenState extends State<FoodScreen> {
  final _search = TextEditingController();
  final _placesScrollController = ScrollController();
  final _searchResultsScrollController = ScrollController();
  final InfiniteListWindow _placesWindow = InfiniteListWindow();
  final InfiniteListWindow _searchResultsWindow = InfiniteListWindow();
  late final LocationProvider _location;
  late final bool _ownsLocation;
  final Completer<void> _locationReady = Completer<void>();
  late final FoodService _service;
  List<FoodPlace> _places = [];
  String _category = '';
  String? _error;
  String _screenTitle = 'Lojas e cardápios';
  bool _loading = true, _fallback = false, _locating = true;
  int _request = 0;
  double _lat = -5.5266, _lng = -47.4777;

  @override
  void initState() {
    super.initState();
    final sharedLocation = context.read<LocationProvider?>();
    _location = sharedLocation ?? LocationProvider();
    _ownsLocation = sharedLocation == null;
    _placesScrollController.addListener(_revealMorePlaces);
    _searchResultsScrollController.addListener(_revealMoreSearchResults);
    _service = FoodService(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
  }

  Future<void> _locate() async {
    _locating = false;
    if (!_locationReady.isCompleted) _locationReady.complete();
    if (mounted) await _load();
    try {
      final position = (await _location.getCurrentLocation()).position;
      if (!mounted) return;
      final changed =
          (position.latitude - _lat).abs() > 0.01 ||
          (position.longitude - _lng).abs() > 0.01;
      _lat = position.latitude;
      _lng = position.longitude;
      _fallback = false;
      if (changed) await _load();
    } catch (_) {
      _fallback = true;
    }
  }

  Future<void> _load() async {
    if (_locating || !mounted) return;
    final request = ++_request;
    _placesWindow.reset();
    _searchResultsWindow.reset();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final places = await _service.nearby(
        lat: _lat,
        lng: _lng,
        category: _category,
        query: _search.text,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _places = places;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || request != _request) return;
      setState(() {
        _error =
            'Não foi possível carregar. Verifique sua conexão e tente novamente.';
        _loading = false;
      });
    }
  }

  void _revealMorePlaces() {
    if (!_placesScrollController.hasClients ||
        _placesScrollController.position.extentAfter > 300) {
      return;
    }
    if (_placesWindow.revealNext(_places.length)) setState(() {});
  }

  void _revealMoreSearchResults() {
    if (!_searchResultsScrollController.hasClients ||
        _searchResultsScrollController.position.extentAfter > 300) {
      return;
    }
    if (_searchResultsWindow.revealNext(_places.length)) setState(() {});
  }

  Future<void> _scheduleSearch(String query) async {
    if (_search.text != query) _search.text = query;
    if (_locating) await _locationReady.future;
    if (!mounted || _search.text != query) return;
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!mounted || request != _request) return;
    await _load();
  }

  Future<void> _openFoodSearch() async {
    final selected = await showFreshBuyerSearch<FoodPlace>(
      context: context,
      controller: _search,
      hint: 'Buscar loja ou tipo de comida',
      onChanged: _scheduleSearch,
      resultsBuilder: _foodSearchResults,
    );
    if (selected != null) _openStore(selected);
  }

  Widget _foodSearchResults(
    BuildContext context,
    String query,
    VoidCallback onRetry,
  ) {
    if (_loading) {
      return const Center(
        child: StoreListingCardSkeletonList(itemCount: 3, shrinkWrap: true),
      );
    }
    if (_error != null) {
      return AppStatusView(
        icon: Icons.cloud_off_rounded,
        message: _error!,
        actionLabel: 'Tentar novamente',
        onAction: onRetry,
      );
    }
    if (_places.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppAppearance.spacing24),
          child: Text(
            query.trim().isEmpty
                ? 'Nenhuma loja próxima foi encontrada.'
                : 'Nenhuma loja corresponde à busca nesta região.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    return ListView.separated(
      controller: _searchResultsScrollController,
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: AppAppearance.spacing8),
      itemCount: _searchResultsWindow.countFor(_places.length),
      separatorBuilder: (_, _) =>
          const Divider(height: AppAppearance.layoutSize1, indent: 72),
      itemBuilder: (context, index) {
        final place = _places[index];
        return ListTile(
          minVerticalPadding: 12,
          leading: SizedBox(
            width: 40,
            height: 40,
            child: Icon(_icon(place), color: AppAppearance.foodPrimary),
          ),
          title: Text(
            place.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: AppAppearance.fontWeightBold),
          ),
          subtitle: Text(
            place.category,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () => Navigator.of(context).pop(place),
        );
      },
    );
  }

  @override
  void dispose() {
    _placesScrollController
      ..removeListener(_revealMorePlaces)
      ..dispose();
    _searchResultsScrollController
      ..removeListener(_revealMoreSearchResults)
      ..dispose();
    _search.dispose();
    if (_ownsLocation) _location.dispose();
    _service.dispose();
    super.dispose();
  }

  Future<void> _copy(String value) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Copiado')));
  }

  IconData _icon(FoodPlace place) => switch (place.categoryKey) {
    'pizza' => Icons.local_pizza_rounded,
    'burger' => Icons.lunch_dining_rounded,
    'espetinho' => Icons.outdoor_grill_rounded,
    'acai' => Icons.local_drink_rounded,
    'ice_cream' => Icons.icecream_rounded,
    'fast_food' => Icons.fastfood_rounded,
    'cafe' => Icons.local_cafe_rounded,
    'bakery' => Icons.bakery_dining_rounded,
    'pub' => Icons.local_bar_rounded,
    'food_court' => Icons.storefront_rounded,
    _ => Icons.restaurant_rounded,
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: BrandColors.background,
    appBar: AppBar(title: Text(_screenTitle)),
    body: ScreenLayoutBody(
      screenKey: 'client_food',
      tokenProvider: () => context.read<AuthProvider>().token,
      loadingWidget: const ClientScreenSkeleton(itemCount: 3),
      renderScreenTitle: false,
      onLayoutLoaded: (layout) {
        final title = layout.screenTitle;
        if (mounted && title != null && title != _screenTitle) {
          setState(() => _screenTitle = title);
        }
      },
      controllers: {'query': _search},
      actions: {
        'food.search': (values) async {
          _search.text = values['query']?.toString() ?? _search.text;
          await _load();
        },
        'food.filter': (values) async {
          final category = values['category']?.toString();
          if (category != null) _category = category;
          await _load();
        },
        'food.open_place': (values) async {
          final id = values['placeId']?.toString();
          final place = id == null
              ? null
              : _places.cast<FoodPlace?>().firstWhere(
                  (candidate) => candidate?.text('id') == id,
                  orElse: () => null,
                );
          if (place != null) _openStore(place);
        },
        'navigation.client.home': (_) async => context.go('/client/home'),
      },
      child: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          controller: _placesScrollController,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                AppAppearance.pageGutter(context),
                AppAppearance.spacing12,
                AppAppearance.pageGutter(context),
                AppAppearance.spacing0,
              ),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  Row(
                    children: [
                      const Icon(
                        Icons.location_on_outlined,
                        size: AppAppearance.layoutSize18,
                      ),
                      const SizedBox(width: AppAppearance.layoutSize6),
                      Expanded(
                        child: Text(
                          _fallback
                              ? 'Imperatriz e região'
                              : 'Lojas perto de você',
                          style: const TextStyle(
                            fontWeight: AppAppearance.fontWeightBold,
                          ),
                        ),
                      ),
                      if (_locating)
                        const SizedBox(
                          width: AppAppearance.layoutSize18,
                          height: AppAppearance.layoutSize18,
                          child: CircularProgressIndicator(
                            strokeWidth: AppAppearance.layoutSize2,
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: AppAppearance.layoutSize16),
                  Text(
                    'O que você quer pedir?',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: AppAppearance.fontWeightBlack,
                    ),
                  ),
                  const SizedBox(height: AppAppearance.layoutSize12),
                  TextField(
                    controller: _search,
                    maxLength: 100,
                    readOnly: true,
                    onTap: _openFoodSearch,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Buscar loja ou tipo de comida',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Limpar busca',
                              onPressed: () {
                                _search.clear();
                                _load();
                              },
                              icon: const Icon(Icons.close_rounded),
                            ),
                      counterText: '',
                      filled: true,
                      fillColor: AppAppearance.paletteWhite,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(
                          AppAppearance.radiusCardSmall,
                        ),
                        borderSide: BorderSide.none,
                      ),
                    ),
                  ),
                  const SizedBox(height: AppAppearance.layoutSize18),
                  const Text(
                    'Categorias',
                    style: TextStyle(
                      fontSize: AppAppearance.fontSizeLarge,
                      fontWeight: AppAppearance.fontWeightExtraBold,
                    ),
                  ),
                  const SizedBox(height: AppAppearance.layoutSize8),
                  SizedBox(
                    height: AppAppearance.layoutSize48,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: foodCategories.length,
                      separatorBuilder: (_, _) =>
                          const SizedBox(width: AppAppearance.layoutSize8),
                      itemBuilder: (context, index) {
                        final category = foodCategories.entries.elementAt(
                          index,
                        );
                        return ChoiceChip(
                          avatar: Icon(
                            _categoryIcon(category.key),
                            size: AppAppearance.layoutSize17,
                            color: _category == category.key
                                ? AppAppearance.paletteWhite
                                : AppAppearance.inkDim,
                          ),
                          label: Text(category.value),
                          selected: _category == category.key,
                          selectedColor: AppAppearance.foodPrimary,
                          labelStyle: TextStyle(
                            color: _category == category.key
                                ? AppAppearance.paletteWhite
                                : AppAppearance.ink,
                            fontWeight: AppAppearance.fontWeightBold,
                          ),
                          side: BorderSide(
                            color: _category == category.key
                                ? AppAppearance.foodPrimary
                                : AppAppearance.borderSoft,
                          ),
                          onSelected: (_) {
                            setState(() => _category = category.key);
                            _load();
                          },
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: AppAppearance.layoutSize18),
                  _orderInfoBanner(),
                  const SizedBox(height: AppAppearance.layoutSize22),
                  Text(
                    _search.text.trim().isEmpty
                        ? 'Lojas perto de você'
                        : 'Resultados da busca',
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeTitleLarge,
                      fontWeight: AppAppearance.fontWeightBlack,
                    ),
                  ),
                  const SizedBox(height: AppAppearance.layoutSize4),
                  Text(
                    _fallback
                        ? 'Distâncias a partir do centro de Imperatriz.'
                        : 'Mais próximos primeiro • até 30 km',
                    style: const TextStyle(color: AppAppearance.paletteBlack54),
                  ),
                  const SizedBox(height: AppAppearance.layoutSize10),
                ]),
              ),
            ),
            if (_loading)
              const SliverStoreListingCardSkeletonList(itemCount: 3)
            else if (_error != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      AppAppearance.pageGutter(context),
                      AppAppearance.spacing24,
                      AppAppearance.pageGutter(context),
                      AppAppearance.spacing24,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!, textAlign: TextAlign.center),
                        TextButton(
                          onPressed: _load,
                          child: const Text('Tentar novamente'),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else if (_places.isEmpty)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: EdgeInsets.all(AppAppearance.spacing24),
                    child: Text(
                      'Nenhuma loja corresponde à busca nesta região.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: EdgeInsets.symmetric(
                  horizontal: AppAppearance.pageGutter(context),
                ),
                sliver: SliverList.separated(
                  itemCount: _placesWindow.countFor(_places.length),
                  itemBuilder: (context, index) => _card(_places[index]),
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppAppearance.layoutSize10),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing18,
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing26,
                ),
                child: Text(
                  '© Colaboradores do OpenStreetMap • ODbL 1.0\n'
                  'Confirme preços, horários e disponibilidade diretamente com a loja.',
                  style: TextStyle(
                    fontSize: AppAppearance.fontSizeCaption,
                    color: AppAppearance.paletteBlack54,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _card(FoodPlace place) {
    final imageUrl = place.text('imageUrl')?.trim();
    final image = imageUrl != null && imageUrl.isNotEmpty
        ? imageUrl
        : place.text('logoUrl')?.trim();
    final store = StoreData.fromJson({
      'id': place.id,
      'slug': 'food-place-${place.id}',
      'name': place.name,
      'type': place.categoryKey.isEmpty ? 'food' : place.categoryKey,
      'categoryName': place.category,
      'heroImage': image,
      'distanceKm': place.distanceKm,
      'location': {
        'lat': place.lat,
        'lng': place.lng,
        'address': place.text('address') ?? '',
        'neighborhood': place.text('neighborhood'),
      },
    });
    return StoreDiscoveryCard(
      key: ValueKey('store-discovery-card-${place.id}'),
      store: store,
      homeList: true,
      onDetails: () => _details(place),
      onRequestRide: (_) => _openStore(place),
    );
  }

  Widget _orderInfoBanner() => Container(
    padding: const EdgeInsets.all(AppAppearance.spacing16),
    decoration: BoxDecoration(
      color: AppAppearance.foodPrimarySurface,
      borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
    ),
    child: const Row(
      children: [
        Icon(
          Icons.chat_bubble_outline_rounded,
          size: AppAppearance.layoutSize26,
          color: AppAppearance.foodPrimary,
        ),
        SizedBox(width: AppAppearance.layoutSize12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Prazo e taxa de entrega',
                style: TextStyle(
                  fontSize: AppAppearance.fontSizeBodyLarge,
                  fontWeight: AppAppearance.fontWeightBlack,
                  color: AppAppearance.ink,
                ),
              ),
              SizedBox(height: AppAppearance.layoutSize4),
              Text(
                'A loja informa esses valores pelo WhatsApp.',
                style: TextStyle(color: AppAppearance.inkDim),
              ),
            ],
          ),
        ),
      ],
    ),
  );

  IconData _categoryIcon(String key) => switch (key) {
    'pizza' => Icons.local_pizza_rounded,
    'burger' => Icons.lunch_dining_rounded,
    'espetinho' => Icons.outdoor_grill_rounded,
    'acai' => Icons.local_drink_rounded,
    'ice_cream' => Icons.icecream_rounded,
    'fast_food' => Icons.fastfood_rounded,
    'cafe' => Icons.local_cafe_rounded,
    'bakery' => Icons.bakery_dining_rounded,
    'pub' => Icons.local_bar_rounded,
    'food_court' => Icons.storefront_rounded,
    'restaurant' => Icons.restaurant_rounded,
    _ => Icons.apps_rounded,
  };

  void _openStore(FoodPlace place) {
    if (place.id.isEmpty || place.lat == null || place.lng == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível localizar os dados desta loja.'),
        ),
      );
      return;
    }
    final prediction = PlacePrediction(
      placeId: 'catalog:place:${place.id}',
      description: place.text('address') ?? place.name,
      mainText: place.name,
      group: PlaceGroup.food,
      kind: PlacePredictionKind.place,
      distanceMeters: (place.distanceKm * 1000).round(),
      meta: {'lat': place.lat, 'lng': place.lng},
    );
    Navigator.of(context).push(
      placeGroupRoute(
        prediction: prediction,
        tokenProvider: () => context.read<AuthProvider>().token,
      ),
    );
  }

  void _details(FoodPlace place) {
    showAppFullScreenBottomSheet<void>(
      context: context,
      builder: (context) => _FoodPlaceDetailsSheet(
        place: place,
        service: _service,
        onCopy: _copy,
      ),
    );
  }
}

const _foodPlaceDetailLabels = {
  'address': 'Endereço',
  'neighborhood': 'Bairro',
  'zipCode': 'CEP',
  'phone': 'Telefone',
  'whatsapp': 'WhatsApp',
  'website': 'Site',
  'instagram': 'Instagram',
  'openingHours': 'Horário informado na fonte',
  'sourceUrl': 'Fonte OpenStreetMap',
};

class _FoodPlaceDetailsSheet extends StatefulWidget {
  const _FoodPlaceDetailsSheet({
    required this.place,
    required this.service,
    required this.onCopy,
  });

  final FoodPlace place;
  final FoodService service;
  final ValueChanged<String> onCopy;

  @override
  State<_FoodPlaceDetailsSheet> createState() => _FoodPlaceDetailsSheetState();
}

class _FoodPlaceDetailsSheetState extends State<_FoodPlaceDetailsSheet> {
  late Future<Map<String, dynamic>> _details;

  @override
  void initState() {
    super.initState();
    _details = widget.service.details(widget.place.id);
  }

  void _retry() {
    setState(() {
      _details = widget.service.details(widget.place.id);
    });
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: FutureBuilder<Map<String, dynamic>>(
        future: _details,
        builder: (context, snapshot) {
          final metadata = snapshot.data;
          return SingleChildScrollView(
            padding: const EdgeInsets.all(AppAppearance.spacing24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.place.name,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                Row(
                  children: [
                    Expanded(child: Text(widget.place.category)),
                    PlaceDistanceMetric(
                      label: widget.place.distanceLabel,
                      color: AppAppearance.inkDim,
                      fontSize: AppAppearance.fontSizeSmall,
                    ),
                  ],
                ),
                const SizedBox(height: AppAppearance.layoutSize16),
                if (snapshot.connectionState == ConnectionState.waiting)
                  const LinearProgressIndicator(),
                if (snapshot.hasError)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Não foi possível carregar os detalhes. Verifique sua conexão e tente novamente.',
                      ),
                      TextButton(
                        onPressed: _retry,
                        child: const Text('Tentar novamente'),
                      ),
                    ],
                  ),
                ..._foodPlaceDetailLabels.entries.map((entry) {
                  final value = metadata?[entry.key];
                  if (value is! String || value.isEmpty) {
                    return const SizedBox.shrink();
                  }
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(entry.value),
                    subtitle: SelectableText(value),
                    trailing: IconButton(
                      tooltip: 'Copiar ${entry.value}',
                      icon: const Icon(Icons.copy),
                      onPressed: () => widget.onCopy(value),
                    ),
                  );
                }),
                const Text(
                  'Confirme horários, cardápio, preços e atendimento diretamente com o estabelecimento. '
                  'Os dados públicos podem estar desatualizados.',
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
