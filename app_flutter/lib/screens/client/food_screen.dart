import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/food_service.dart';
import '../../theme/brand_theme.dart';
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
  String _screenTitle = 'Comer em Imperatriz';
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
          if (place != null) _details(place);
        },
        'navigation.client.home': (_) async => context.go('/client/home'),
      },
      child: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            TextField(
              controller: _search,
              maxLength: 100,
              decoration: const InputDecoration(
                labelText: 'Buscar nome, bairro ou culinária',
                prefixIcon: Icon(Icons.search),
                counterText: '',
              ),
              onChanged: (_) {
                _debounce?.cancel();
                ++_request;
                _debounce = Timer(const Duration(milliseconds: 350), _load);
              },
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final category in foodCategories.entries)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(category.value),
                        selected: _category == category.key,
                        onSelected: (_) {
                          _debounce?.cancel();
                          setState(() => _category = category.key);
                          _load();
                        },
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _fallback
                  ? 'Sem GPS: distâncias a partir do centro de Imperatriz.'
                  : 'Mais próximos primeiro • distância em linha reta • raio de 30 km',
            ),
            const SizedBox(height: 12),
            if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_error != null) ...[
              Text(_error!),
              TextButton(
                onPressed: _load,
                child: const Text('Tentar novamente'),
              ),
            ] else if (_places.isEmpty)
              const Text(
                'Nenhum estabelecimento cadastrado corresponde aos filtros nesta região.',
              )
            else
              for (final place in _places) _card(place),
            const SizedBox(height: 16),
            const Text(
              '© Colaboradores do OpenStreetMap • ODbL 1.0\n'
              'Diretório parcial. Cadastro não confirma funcionamento atual nem disponibilidade de produtos.',
              style: TextStyle(fontSize: 12),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _card(FoodPlace place) {
    final image = place.text('logoUrl') ?? place.text('imageUrl');
    return Card(
      child: ListTile(
        leading: image == null
            ? Icon(_icon(place), size: 36)
            : Image.network(
                image,
                width: 48,
                height: 48,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => Icon(_icon(place), size: 36),
              ),
        title: Text(place.name),
        subtitle: Text(
          '${place.category}\n${place.text('address') ?? ''}'
          '${place.text('neighborhood') == null ? '' : ' • ${place.text('neighborhood')}'}',
        ),
        trailing: Text(place.distanceLabel),
        isThreeLine: true,
        onTap: () => _details(place),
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
