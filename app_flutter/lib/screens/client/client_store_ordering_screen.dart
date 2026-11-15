import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../constants/api_config.dart';
import '../../models/store.dart';
import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/store_service.dart';
import '../../theme/app_appearance.dart';
import '../../utils/app_logger.dart';
import '../../widgets/backend_storefront_page.dart';
import '../../widgets/client_section_navigation_bar.dart';
import '../../widgets/fresh_buyer_storefront_widgets.dart';

class ClientStoreOrderingCopy {
  const ClientStoreOrderingCopy({
    required this.title,
    required this.intro,
    required this.searchHint,
    required this.storePluralTitle,
    required this.storeDescription,
    required this.emptyStoreMessage,
    required this.searchEmptyMessage,
    required this.icon,
  });

  final String title;
  final String intro;
  final String searchHint;
  final String storePluralTitle;
  final String storeDescription;
  final String emptyStoreMessage;
  final String searchEmptyMessage;
  final IconData icon;

  static const food = ClientStoreOrderingCopy(
    title: 'Pedir comida',
    intro: 'Escolha uma loja e monte seu pedido.',
    searchHint: 'Buscar loja ou tipo de lanche',
    storePluralTitle: 'Lojas',
    storeDescription: 'Volte mais tarde para conferir as lojas da sua região.',
    emptyStoreMessage: 'Nenhuma loja disponível por aqui',
    searchEmptyMessage: 'Tente buscar por outro nome ou categoria.',
    icon: Icons.storefront_outlined,
  );

  static const pharmacy = ClientStoreOrderingCopy(
    title: 'Pedir na farmácia',
    intro:
        'Escolha uma farmácia, encontre medicamentos e outros produtos no catálogo e finalize seu pedido.',
    searchHint: 'Buscar farmácia',
    storePluralTitle: 'Farmácias',
    storeDescription:
        'Volte mais tarde para conferir as farmácias da sua região.',
    emptyStoreMessage: 'Nenhuma farmácia disponível por aqui',
    searchEmptyMessage: 'Tente buscar por outro nome ou categoria.',
    icon: Icons.medication_outlined,
  );
}

class ClientStoreOrderingScreen extends StatefulWidget {
  const ClientStoreOrderingScreen({
    super.key,
    required this.storeType,
    required this.copy,
  });

  final String storeType;
  final ClientStoreOrderingCopy copy;

  @override
  State<ClientStoreOrderingScreen> createState() =>
      _ClientStoreOrderingScreenState();
}

class _ClientStoreOrderingScreenState extends State<ClientStoreOrderingScreen> {
  final _searchController = TextEditingController();
  final _location = LocationProvider();
  late final StoreService _stores;

  List<StoreData> _storesList = const [];
  String? _selectedCategory;
  String? _error;
  Timer? _searchDebounce;
  bool _loading = true;
  bool _usingFallbackLocation = true;
  int _request = 0;
  double _lat = -5.5266;
  double _lng = -47.4777;

  @override
  void initState() {
    super.initState();
    _stores = StoreService(
      tokenProvider: () => context.read<AuthProvider>().token,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_load());
      unawaited(_locate());
    });
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchController.dispose();
    _location.dispose();
    _stores.dispose();
    super.dispose();
  }

  Future<void> _locate() async {
    try {
      final position = await _location.getCurrentPosition().timeout(
        const Duration(seconds: 3),
      );
      if (!mounted) return;
      _lat = position.latitude;
      _lng = position.longitude;
      setState(() => _usingFallbackLocation = false);
      await _load();
    } catch (error, stack) {
      _usingFallbackLocation = true;
      AppLogger.warn(
        'ClientFoodOrdering',
        'Localização indisponível; usando a região padrão: $error',
        error: error,
        stack: stack,
      );
    }
  }

  Future<void> _load() async {
    if (!mounted) return;
    final request = ++_request;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final stores = await _stores.searchStores(
        query: _searchController.text,
        lat: _lat,
        lng: _lng,
        type: widget.storeType,
        limit: 30,
      );
      if (!mounted || request != _request) return;
      setState(() {
        _storesList = stores;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || request != _request) return;
      setState(() {
        _error =
            'Não foi possível carregar as lojas. Verifique a conexão e tente novamente.';
        _loading = false;
      });
    }
  }

  void _onSearchChanged() {
    setState(() {});
    _searchDebounce?.cancel();
    _searchDebounce = Timer(
      const Duration(milliseconds: 350),
      () => unawaited(_load()),
    );
  }

  List<StoreCategory> get _categories {
    final categories = <String, StoreCategory>{};
    for (final store in _storesList) {
      for (final category in store.categories) {
        categories.putIfAbsent(category.slug, () => category);
      }
    }
    final result = categories.values.toList()
      ..sort((left, right) => left.order.compareTo(right.order));
    return result;
  }

  List<StoreData> get _visibleStores {
    final category = _selectedCategory;
    if (category == null) return _storesList;
    return _storesList
        .where((store) => store.categories.any((item) => item.slug == category))
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) => FreshBuyerStorefrontTheme.wrap(
    context,
    Scaffold(
      appBar: AppBar(title: Text(widget.copy.title)),
      body: RefreshIndicator(
        onRefresh: _load,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(
                AppAppearance.spacing20,
                AppAppearance.spacing12,
                AppAppearance.spacing20,
                AppAppearance.spacing20,
              ),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  Text(
                    widget.copy.intro,
                    style: TextStyle(
                      fontSize: AppAppearance.fontSizeDisplaySmall,
                      fontWeight: AppAppearance.fontWeightExtraBold,
                    ),
                  ),
                  const SizedBox(height: AppAppearance.layoutSize8),
                  Text(
                    _usingFallbackLocation
                        ? '${widget.copy.storePluralTitle} próximas ao centro de Imperatriz.'
                        : '${widget.copy.storePluralTitle} próximas de você.',
                    style: const TextStyle(
                      color: FreshBuyerStorefrontTheme.muted,
                    ),
                  ),
                  const SizedBox(height: AppAppearance.layoutSize18),
                  TextField(
                    controller: _searchController,
                    maxLength: 100,
                    textInputAction: TextInputAction.search,
                    onChanged: (_) => _onSearchChanged(),
                    onSubmitted: (_) => _load(),
                    decoration: InputDecoration(
                      hintText: widget.copy.searchHint,
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _searchController.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Limpar busca',
                              onPressed: () {
                                _searchController.clear();
                                _onSearchChanged();
                              },
                              icon: const Icon(Icons.close_rounded),
                            ),
                      counterText: '',
                    ),
                  ),
                  if (_categories.isNotEmpty) ...[
                    const SizedBox(height: AppAppearance.layoutSize18),
                    const FreshBuyerSectionTitle('Categorias'),
                    const SizedBox(height: AppAppearance.layoutSize10),
                    SizedBox(
                      height: AppAppearance.layoutSize44,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          Padding(
                            padding: const EdgeInsets.only(
                              right: AppAppearance.spacing8,
                            ),
                            child: ChoiceChip(
                              label: const Text('Todas'),
                              selected: _selectedCategory == null,
                              onSelected: (_) =>
                                  setState(() => _selectedCategory = null),
                            ),
                          ),
                          for (final category in _categories)
                            Padding(
                              padding: const EdgeInsets.only(
                                right: AppAppearance.spacing8,
                              ),
                              child: ChoiceChip(
                                label: Text(category.name),
                                selected: _selectedCategory == category.slug,
                                onSelected: (_) => setState(
                                  () => _selectedCategory =
                                      _selectedCategory == category.slug
                                      ? null
                                      : category.slug,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: AppAppearance.layoutSize20),
                  FreshBuyerSectionTitle(
                    '${widget.copy.storePluralTitle} disponíveis',
                  ),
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
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing20,
                  ),
                  child: FreshBuyerEmptyState(
                    title: 'Não foi possível carregar as lojas',
                    message: _error!,
                    icon: Icons.cloud_off_outlined,
                  ),
                ),
              )
            else if (_visibleStores.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing20,
                  ),
                  child: FreshBuyerEmptyState(
                    title: _searchController.text.trim().isEmpty
                        ? widget.copy.emptyStoreMessage
                        : '${widget.copy.storePluralTitle} não encontradas',
                    message: _searchController.text.trim().isEmpty
                        ? widget.copy.storeDescription
                        : widget.copy.searchEmptyMessage,
                    icon: widget.copy.icon,
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(
                  AppAppearance.spacing20,
                  AppAppearance.spacing0,
                  AppAppearance.spacing20,
                  AppAppearance.spacing28,
                ),
                sliver: SliverList.separated(
                  itemCount: _visibleStores.length,
                  itemBuilder: (context, index) =>
                      _storeTile(_visibleStores[index]),
                  separatorBuilder: (_, _) =>
                      const SizedBox(height: AppAppearance.layoutSize10),
                ),
              ),
          ],
        ),
      ),
      bottomNavigationBar: const ClientSectionNavigationBar(
        currentLocation: '/client/food',
      ),
    ),
  );

  Widget _storeTile(StoreData store) {
    final image = _imageUrl(store.heroImage ?? store.coverImage);
    final categories = store.categories
        .map((category) => category.name)
        .where((name) => name.trim().isNotEmpty)
        .take(2)
        .join(' • ');
    final address = [
      store.location.address,
      store.location.neighborhood,
      store.location.city,
      store.location.state,
    ].whereType<String>().where((part) => part.trim().isNotEmpty).join(', ');

    final actionLabel = store.bookingEnabled
        ? 'Agendar'
        : switch (store.type.toLowerCase()) {
            'food' => 'Ver cardápio',
            'pharmacy' => 'Ver produtos',
            'fuel' => 'Ver combustíveis',
            'hotel' => 'Ver hospedagem',
            _ => 'Ver estabelecimento',
          };
    final distanceLabel = store.distanceKm == null
        ? null
        : '${store.distanceKm!.toStringAsFixed(1).replaceAll('.', ',')} km';

    return Card(
      margin: EdgeInsets.zero,
      color: AppAppearance.paletteWhite,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppAppearance.radiusLarge),
        side: const BorderSide(color: FreshBuyerStorefrontTheme.border),
      ),
      child: InkWell(
        onTap: () => _openStore(store),
        child: Padding(
          padding: const EdgeInsets.all(AppAppearance.spacing12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusInput,
                    ),
                    child: SizedBox(
                      width: AppAppearance.layoutSize78,
                      height: AppAppearance.layoutSize78,
                      child: image == null
                          ? const ColoredBox(
                              color: FreshBuyerStorefrontTheme.canvas,
                              child: Icon(
                                Icons.storefront_outlined,
                                size: AppAppearance.layoutSize30,
                              ),
                            )
                          : Image.network(
                              image,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => const ColoredBox(
                                color: FreshBuyerStorefrontTheme.canvas,
                                child: Icon(
                                  Icons.storefront_outlined,
                                  size: AppAppearance.layoutSize30,
                                ),
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(width: AppAppearance.layoutSize12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          store.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: AppAppearance.fontSizeLarge,
                            fontWeight: AppAppearance.fontWeightExtraBold,
                          ),
                        ),
                        if (categories.isNotEmpty) ...[
                          const SizedBox(height: AppAppearance.layoutSize4),
                          Text(
                            categories,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: FreshBuyerStorefrontTheme.muted,
                            ),
                          ),
                        ],
                        if (distanceLabel != null) ...[
                          const SizedBox(height: AppAppearance.layoutSize6),
                          Row(
                            children: [
                              const Icon(
                                Icons.near_me_outlined,
                                size: AppAppearance.layoutSize15,
                                color: FreshBuyerStorefrontTheme.muted,
                              ),
                              const SizedBox(width: AppAppearance.layoutSize4),
                              Text(
                                distanceLabel,
                                style: const TextStyle(
                                  fontSize: AppAppearance.fontSizeCaption,
                                  color: FreshBuyerStorefrontTheme.muted,
                                  fontWeight: AppAppearance.fontWeightBold,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              if (address.isNotEmpty) ...[
                const SizedBox(height: AppAppearance.layoutSize10),
                Text(
                  address,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: FreshBuyerStorefrontTheme.muted,
                    fontSize: AppAppearance.fontSizeCaption,
                  ),
                ),
              ],
              const SizedBox(height: AppAppearance.layoutSize10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _storeBadge(
                    store.deliveryEnabled ? 'Faz entrega' : 'Somente retirada',
                    store.deliveryEnabled
                        ? Icons.delivery_dining_outlined
                        : Icons.storefront_outlined,
                    positive: store.deliveryEnabled,
                  ),
                  if (store.bookingEnabled)
                    _storeBadge('Agendamento', Icons.calendar_month_outlined),
                ],
              ),
              const SizedBox(height: AppAppearance.layoutSize12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () => _openStore(store),
                  icon: Icon(
                    store.bookingEnabled
                        ? Icons.calendar_month_outlined
                        : Icons.arrow_forward_rounded,
                  ),
                  label: Text(actionLabel),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _storeBadge(String label, IconData icon, {bool positive = false}) =>
      Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppAppearance.spacing9,
          vertical: AppAppearance.spacing6,
        ),
        decoration: BoxDecoration(
          color: positive
              ? FreshBuyerStorefrontTheme.positiveSurface
              : FreshBuyerStorefrontTheme.canvas,
          borderRadius: BorderRadius.circular(AppAppearance.radiusXLarge),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: AppAppearance.layoutSize15,
              color: positive
                  ? FreshBuyerStorefrontTheme.positive
                  : FreshBuyerStorefrontTheme.muted,
            ),
            const SizedBox(width: AppAppearance.layoutSize5),
            Text(
              label,
              style: TextStyle(
                fontSize: AppAppearance.fontSizeCaption,
                fontWeight: AppAppearance.fontWeightBold,
                color: positive
                    ? FreshBuyerStorefrontTheme.positive
                    : FreshBuyerStorefrontTheme.muted,
              ),
            ),
          ],
        ),
      );

  String? _imageUrl(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final uri = Uri.tryParse(value);
    if (uri == null) return null;
    return uri.hasScheme
        ? uri.toString()
        : Uri.parse(ApiConfig.baseUrl).resolve(value).toString();
  }

  void _openStore(StoreData store) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BackendStorefrontPage(
          slug: store.slug,
          tokenProvider: () => context.read<AuthProvider>().token,
        ),
      ),
    );
  }
}
