import 'dart:async';

import 'package:flutter/material.dart';
import '../../theme/app_appearance.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/food_service.dart';
import '../../services/maps_service.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/food_place_page.dart';
import '../../widgets/app_ui/app_dialog.dart';
import '../../widgets/fresh_buyer_search_overlay.dart';
import '../../widgets/place_distance_time_metrics.dart';
import '../../widgets/screen_layout_body.dart';
import '../../widgets/skeleton.dart';

class FoodScreen extends StatefulWidget {
  const FoodScreen({super.key});
  @override
  State<FoodScreen> createState() => _FoodScreenState();
}

class _FoodScreenState extends State<FoodScreen> {
  final _search = TextEditingController();
  final _location = LocationProvider();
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
    _service = FoodService(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) => _locate());
  }

  Future<void> _locate() async {
    try {
      final position = await _location.getCurrentPosition();
      _lat = position.latitude;
      _lng = position.longitude;
    } catch (_) {
      _fallback = true;
    }
    _locating = false;
    if (!_locationReady.isCompleted) _locationReady.complete();
    if (mounted) await _load();
  }

  Future<void> _load() async {
    if (_locating || !mounted) return;
    final request = ++_request;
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
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppAppearance.spacing24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(_error!, textAlign: TextAlign.center),
              TextButton(
                onPressed: onRetry,
                child: const Text('Tentar novamente'),
              ),
            ],
          ),
        ),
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
      padding: const EdgeInsets.symmetric(vertical: AppAppearance.spacing8),
      itemCount: _places.length,
      separatorBuilder: (_, _) =>
          const Divider(height: AppAppearance.layoutSize1, indent: 72),
      itemBuilder: (context, index) {
        final place = _places[index];
        return ListTile(
          minVerticalPadding: 12,
          leading: CircleAvatar(
            backgroundColor: AppAppearance.foodPrimarySurface,
            foregroundColor: AppAppearance.foodPrimary,
            child: Icon(_icon(place)),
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
    _search.dispose();
    _location.dispose();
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
                  itemCount: _places.length,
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
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusCard),
        side: const BorderSide(color: AppAppearance.borderSoft),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openStore(place),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 1.8,
              child: image == null || image.isEmpty
                  ? _placeImageFallback(place)
                  : Image.network(
                      image,
                      fit: BoxFit.cover,
                      cacheWidth: 720,
                      cacheHeight: 400,
                      errorBuilder: (_, _, _) => _placeImageFallback(place),
                    ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppAppearance.spacing14,
                AppAppearance.spacing12,
                AppAppearance.spacing8,
                AppAppearance.spacing14,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              place.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: AppAppearance.fontSizeBodyLarge,
                                fontWeight: AppAppearance.fontWeightExtraBold,
                              ),
                            ),
                            const SizedBox(height: AppAppearance.layoutSize4),
                            Text(
                              place.category,
                              style: const TextStyle(
                                color: AppAppearance.inkDim,
                                fontSize: AppAppearance.fontSizeSmall,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Informações da loja',
                        onPressed: () => _details(place),
                        icon: const Icon(Icons.info_outline_rounded),
                        color: AppAppearance.inkDim,
                      ),
                    ],
                  ),
                  if (place.text('neighborhood')?.isNotEmpty == true) ...[
                    const SizedBox(height: AppAppearance.layoutSize3),
                    Text(
                      place.text('neighborhood')!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppAppearance.inkDim,
                        fontSize: AppAppearance.fontSizeSmall,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppAppearance.layoutSize10),
                  Row(
                    children: [
                      PlaceDistanceMetric(
                        label: place.distanceLabel,
                        color: AppAppearance.ink,
                        fontSize: AppAppearance.fontSizeSmall,
                        iconSize: 18,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _placeImageFallback(FoodPlace place) => ColoredBox(
    color: AppAppearance.foodPrimarySurface,
    child: Center(
      child: Icon(
        _icon(place),
        size: AppAppearance.layoutSize40,
        color: AppAppearance.foodPrimary,
      ),
    ),
  );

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
      MaterialPageRoute<void>(
        builder: (_) => FoodPlacePage(
          prediction: prediction,
          tokenProvider: () => context.read<AuthProvider>().token,
        ),
      ),
    );
  }

  void _details(FoodPlace place) {
    showAppFullScreenBottomSheet<void>(
      context: context,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppAppearance.spacing24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(place.name, style: Theme.of(context).textTheme.titleLarge),
              Row(
                children: [
                  Expanded(child: Text(place.category)),
                  PlaceDistanceMetric(
                    label: place.distanceLabel,
                    color: AppAppearance.inkDim,
                    fontSize: AppAppearance.fontSizeSmall,
                  ),
                ],
              ),
              const SizedBox(height: AppAppearance.layoutSize16),
              for (final entry in const {
                'address': 'Endereço',
                'neighborhood': 'Bairro',
                'zipCode': 'CEP',
                'phone': 'Telefone',
                'whatsapp': 'WhatsApp',
                'website': 'Site',
                'instagram': 'Instagram',
                'openingHours': 'Horário informado na fonte',
                'sourceUrl': 'Fonte OpenStreetMap',
              }.entries)
                if (place.text(entry.key)?.isNotEmpty == true)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(entry.value),
                    subtitle: SelectableText(place.text(entry.key)!),
                    trailing: IconButton(
                      tooltip: 'Copiar ${entry.value}',
                      icon: const Icon(Icons.copy),
                      onPressed: () => _copy(place.text(entry.key)!),
                    ),
                  ),
              const Text(
                'Confirme horários, cardápio, preços e atendimento diretamente com o estabelecimento. '
                'Os dados públicos podem estar desatualizados.',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
