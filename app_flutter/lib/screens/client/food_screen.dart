import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/food_service.dart';
import '../../services/maps_service.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/food_place_page.dart';
import '../../widgets/screen_layout_body.dart';

class FoodScreen extends StatefulWidget {
  const FoodScreen({super.key});
  @override
  State<FoodScreen> createState() => _FoodScreenState();
}

class _FoodScreenState extends State<FoodScreen> {
  final _search = TextEditingController();
  final _location = LocationProvider();
  late final FoodService _service;
  Timer? _debounce;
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

  @override
  void dispose() {
    _debounce?.cancel();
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
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  Row(
                    children: [
                      const Icon(Icons.location_on_outlined, size: 18),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _fallback
                              ? 'Imperatriz e região'
                              : 'Lojas perto de você',
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ),
                      if (_locating)
                        const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'O que você quer pedir?',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _search,
                    maxLength: 100,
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
                      fillColor: Colors.white,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(16),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onChanged: (_) {
                      setState(() {});
                      _debounce?.cancel();
                      ++_request;
                      _debounce = Timer(
                        const Duration(milliseconds: 350),
                        _load,
                      );
                    },
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'Categorias',
                    style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 48,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: foodCategories.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final category = foodCategories.entries.elementAt(
                          index,
                        );
                        return ChoiceChip(
                          avatar: Icon(_categoryIcon(category.key), size: 17),
                          label: Text(category.value),
                          selected: _category == category.key,
                          onSelected: (_) {
                            _debounce?.cancel();
                            setState(() => _category = category.key);
                            _load();
                          },
                        );
                      },
                    ),
                  ),
                  const SizedBox(height: 18),
                  _orderInfoBanner(),
                  const SizedBox(height: 22),
                  Text(
                    _search.text.trim().isEmpty
                        ? 'Lojas perto de você'
                        : 'Resultados da busca',
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _fallback
                        ? 'Distâncias a partir do centro de Imperatriz.'
                        : 'Mais próximos primeiro • até 30 km',
                    style: const TextStyle(color: Colors.black54),
                  ),
                  const SizedBox(height: 10),
                ]),
              ),
            ),
            if (_loading)
              const SliverFillRemaining(
                hasScrollBody: false,
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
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
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'Nenhuma loja corresponde à busca nesta região.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                sliver: SliverList.separated(
                  itemCount: _places.length,
                  itemBuilder: (context, index) => _card(_places[index]),
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                ),
              ),
            const SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(16, 18, 16, 26),
                child: Text(
                  '© Colaboradores do OpenStreetMap • ODbL 1.0\n'
                  'Confirme preços, horários e disponibilidade diretamente com a loja.',
                  style: TextStyle(fontSize: 12, color: Colors.black54),
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _card(FoodPlace place) {
    final image = place.text('logoUrl') ?? place.text('imageUrl');
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openStore(place),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(14),
                child: SizedBox(
                  width: 76,
                  height: 76,
                  child: image == null || image.isEmpty
                      ? ColoredBox(
                          color: Colors.black12,
                          child: Icon(_icon(place), size: 36),
                        )
                      : Image.network(
                          image,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => ColoredBox(
                            color: Colors.black12,
                            child: Icon(_icon(place), size: 36),
                          ),
                        ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      place.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${place.category} • ${place.distanceLabel}',
                      style: const TextStyle(color: Colors.black54),
                    ),
                    if (place.text('neighborhood')?.isNotEmpty == true)
                      Text(
                        place.text('neighborhood')!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(color: Colors.black54),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Informações da loja',
                onPressed: () => _details(place),
                icon: const Icon(Icons.info_outline_rounded),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _orderInfoBanner() => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: const Color(0xFFF3D247),
      borderRadius: BorderRadius.circular(18),
    ),
    child: const Row(
      children: [
        Icon(Icons.chat_bubble_outline_rounded, size: 30),
        SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Peça direto para a loja',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w900),
              ),
              SizedBox(height: 4),
              Text('Monte sua sacola e envie o pedido pelo WhatsApp.'),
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
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(place.name, style: Theme.of(context).textTheme.titleLarge),
              Text('${place.category} • ${place.distanceLabel} em linha reta'),
              const SizedBox(height: 16),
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
