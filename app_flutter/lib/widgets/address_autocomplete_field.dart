import 'dart:async';

import 'package:flutter/material.dart';

import '../constants/api_config.dart';
import '../models/store.dart';
import '../services/client_recent_history_service.dart';
import '../services/learning_service.dart';
import '../services/maps_service.dart';
import '../services/store_service.dart';
import '../theme/app_appearance.dart';
import '../theme/brand_theme.dart';
import '../utils/address_format.dart';
import '../utils/app_logger.dart';
import '../utils/infinite_pagination.dart';
import '../utils/known_place_profile_image.dart';
import '../screens/client/client_food_social_feed_screen.dart';
import '../utils/food_store_policy.dart';
import 'backend_storefront_page.dart';
import 'demo_store_data.dart';
import 'optimized_network_image.dart';
import 'place_router.dart';
import 'place_distance_time_metrics.dart';
import 'store_listing_card.dart';
import 'skeleton.dart';

enum _DestinationPlaceFilter {
  all('Todos'),
  nearest('Mais próximos'),
  restaurants('Restaurantes'),
  markets('Mercados');

  const _DestinationPlaceFilter(this.label);

  final String label;
}

/// Campo de busca inteligente — usa a IA do backend (Cloudflare AI) para
/// entender intenções em linguagem natural e exibe seções dinâmicas por tipo.
class AddressAutocompleteField extends StatefulWidget {
  final String label;
  final String? hint;
  final ValueChanged<PlaceLocation>? onPlaceSelected;
  final VoidCallback? onSelectionStarted;
  final TextEditingController? controller;
  final Widget? suffixIcon;
  final String? Function(String?)? validator;
  final VoidCallback? onTap;
  final VoidCallback? onLocateOnMap;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  final bool expandPlaceResults;
  final bool showInput;
  final bool showRecentHistory;
  final bool showDemoStores;
  final bool searchBackendStores;
  final bool addressOnly;
  final bool destinationSearchLayout;
  final bool searchOnProgrammaticTextChanges;
  final Widget? emptyResultsContent;
  final TokenProvider? tokenProvider;
  final double? biasLat;
  final double? biasLng;

  const AddressAutocompleteField({
    super.key,
    required this.label,
    this.hint,
    this.onPlaceSelected,
    this.onSelectionStarted,
    this.controller,
    this.suffixIcon,
    this.validator,
    this.onTap,
    this.onLocateOnMap,
    this.onChanged,
    this.autofocus = false,
    this.expandPlaceResults = false,
    this.showInput = true,
    this.showRecentHistory = false,
    this.showDemoStores = false,
    this.searchBackendStores = false,
    this.addressOnly = false,
    this.destinationSearchLayout = false,
    this.searchOnProgrammaticTextChanges = true,
    this.emptyResultsContent,
    this.tokenProvider,
    this.biasLat,
    this.biasLng,
  });

  @override
  State<AddressAutocompleteField> createState() =>
      _AddressAutocompleteFieldState();
}

class _AddressAutocompleteFieldState extends State<AddressAutocompleteField> {
  late final MapsService _maps;
  late final StoreService _stores;
  late final ClientRecentHistoryService _recentHistoryService;
  late final TextEditingController _textCtrl;
  late final FocusNode _focusNode;

  Timer? _debounce;
  int _querySeq = 0;
  bool _loading = false;
  bool _resolving = false;
  String? _searchError;
  bool _suppressSearchOnTextChange = false;
  bool _selectionLocked = false;
  String? _selectedText;
  String? _selectionError;
  PlacePrediction? _failedSelection;
  String _lastQuery = '';

  // Resultados por tipo (classificados pelo backend via IA)
  List<PlacePrediction> _options = const []; // endereços (kind=address)
  List<PlacePrediction> _places = const []; // estabelecimentos (kind=place)
  List<PlacePrediction> _products =
      const []; // produtos/serviços (kind=product|service)

  // Próximas páginas de estabelecimentos só são buscadas perto do fim da lista.
  int _nextPlaceOffset = 0;
  bool _hasMorePlaces = false;
  bool _loadingMorePlaces = false;
  final InfiniteListWindow _placesWindow = InfiniteListWindow();

  // Informações NLP vindas do backend
  String? _nlpKind;
  String? _nlpCategory;
  String? _nlpNotice;
  List<ClientRecentSearch> _recentSearches = const [];
  List<ClientRecentStore> _recentStores = const [];
  bool _recentHistoryLoading = false;
  String? _recentHistoryError;
  _DestinationPlaceFilter _destinationPlaceFilter = _DestinationPlaceFilter.all;

  @override
  void initState() {
    super.initState();
    _maps = MapsService(tokenProvider: widget.tokenProvider);
    _stores = StoreService(tokenProvider: widget.tokenProvider);
    _recentHistoryService = ClientRecentHistoryService(
      tokenProvider: widget.tokenProvider,
    );
    _textCtrl = widget.controller ?? TextEditingController();
    _focusNode = FocusNode();
    _textCtrl.addListener(_onControllerChanged);
    if (widget.searchOnProgrammaticTextChanges &&
        _textCtrl.text.trim().length >= 3) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scheduleAnalysis(_textCtrl.text);
      });
    }
    if (widget.showRecentHistory) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_loadRecentHistory());
      });
    }
  }

  @override
  void dispose() {
    _querySeq++;
    _debounce?.cancel();
    _textCtrl.removeListener(_onControllerChanged);
    _focusNode.dispose();
    if (widget.controller == null) _textCtrl.dispose();
    _maps.dispose();
    _stores.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (mounted) setState(() {});
    widget.onChanged?.call(_textCtrl.text);
    if (_suppressSearchOnTextChange) return;
    if (_selectionLocked) {
      if (_textCtrl.text == _selectedText) return;
      _selectionLocked = false;
      _selectedText = null;
    }
    if (widget.searchOnProgrammaticTextChanges) {
      _scheduleAnalysis(_textCtrl.text);
    }
  }

  void _scheduleAnalysis(String query) {
    if (_selectionLocked) return;
    _debounce?.cancel();
    final normalized = query.trim().toLowerCase();
    if (normalized != _lastQuery) {
      _destinationPlaceFilter = _DestinationPlaceFilter.all;
      _selectionError = null;
      _failedSelection = null;
    }
    if (normalized == _lastQuery &&
        (_options.isNotEmpty || _places.isNotEmpty || _products.isNotEmpty)) {
      return;
    }

    _querySeq++;
    _placesWindow.reset();
    if (normalized.length < 3) {
      _lastQuery = '';
      if (mounted &&
          (_options.isNotEmpty ||
              _places.isNotEmpty ||
              _products.isNotEmpty ||
              _loading)) {
        setState(() {
          _options = const [];
          _places = const [];
          _products = const [];
          _nextPlaceOffset = 0;
          _hasMorePlaces = false;
          _loadingMorePlaces = false;
          _nlpKind = null;
          _nlpCategory = null;
          _nlpNotice = null;
          _searchError = null;
          _loading = false;
        });
      }
      return;
    }

    _hasMorePlaces = false;
    _loadingMorePlaces = false;
    _nextPlaceOffset = 0;
    if (mounted) {
      setState(() {
        _loading = true;
        _searchError = null;
      });
    }
    _debounce = Timer(const Duration(milliseconds: 350), () async {
      final seq = ++_querySeq;
      final currentText = _textCtrl.text;
      if (!mounted || seq != _querySeq || _selectionLocked) return;
      await _searchWithAI(currentText, normalized);
    });
  }

  /// Motor de busca: chama o backend que usa Cloudflare AI para interpretar a
  /// intenção (sem detecção local de palavras-chave).
  Future<void> _searchWithAI(String query, String normalized) async {
    if (_selectionLocked) return;
    final seq = ++_querySeq;
    String? placesSearchError;

    Future<List<PlacePrediction>> searchPlaces() async {
      try {
        final predictions = await _maps.searchPlaces(
          query,
          language: 'pt-BR',
          biasLat: widget.biasLat,
          biasLng: widget.biasLng,
          radiusMeters: MapsService.defaultSearchRadiusMeters,
          placeOffset: 0,
          addressOnly: widget.addressOnly,
        );
        placesSearchError = _maps.lastSearchError;
        return predictions;
      } catch (error, stack) {
        placesSearchError =
            'Não foi possível conectar à busca de endereços. Tente novamente.';
        AppLogger.warn(
          'StoreAutocomplete',
          'Busca de locais falhou: $error',
          error: error,
          stack: stack,
        );
        return const [];
      }
    }

    Future<List<PlacePrediction>> searchStores() async {
      if (!widget.searchBackendStores) return const [];
      try {
        return (await _stores.searchStores(
          query: query,
          lat: widget.biasLat,
          lng: widget.biasLng,
          limit: 20,
        )).map((store) => store.toPrediction()).toList(growable: false);
      } catch (error, stack) {
        AppLogger.warn(
          'StoreAutocomplete',
          'Busca de lojas cadastradas falhou: $error',
          error: error,
          stack: stack,
        );
        return const [];
      }
    }

    final results = await Future.wait([searchPlaces(), searchStores()]);
    final allResults = results[0];
    final stores = results[1];
    if (!mounted || seq != _querySeq || _selectionLocked) return;

    // Classifica pelo campo `kind` retornado pelo backend
    List<PlacePrediction> addresses = allResults
        .where((p) => p.kind == PlacePredictionKind.address)
        .take(10)
        .toList(growable: false);
    final places = allResults
        .where((p) => p.kind == PlacePredictionKind.place)
        .toList(growable: false);
    final prods = allResults
        .where(
          (p) =>
              p.kind == PlacePredictionKind.product ||
              p.kind == PlacePredictionKind.service,
        )
        .take(4)
        .toList(growable: false);

    // Fallback: se o backend enviou resultados mas a filtragem estrita por kind não separou nenhum,
    // exibe os resultados na lista de estabelecimentos ou endereços para a tela nunca ficar em branco.
    var placesFallback = places;
    if (allResults.isNotEmpty &&
        addresses.isEmpty &&
        places.isEmpty &&
        prods.isEmpty) {
      placesFallback = allResults.toList(growable: false);
    }

    final nlp = _maps.lastNlp;
    final demoPlaces = widget.showDemoStores
        ? findDemoStorePredictions(query)
        : const <PlacePrediction>[];
    final localPlaces = <PlacePrediction>[];
    final localPlaceIds = <String>{};
    final localPlaceNames = <String>{};
    final localCandidates = [
      ...stores,
      ...placesFallback.where(
        (place) => place.placeId.startsWith('catalog:place:'),
      ),
    ];
    for (final place in localCandidates) {
      if (localPlaces.length == 2) break;
      final id = place.placeId.trim();
      final name = (place.mainText ?? '').trim().toLowerCase();
      if ((id.isNotEmpty && localPlaceIds.contains(id)) ||
          (name.isNotEmpty && localPlaceNames.contains(name))) {
        continue;
      }
      localPlaces.add(place);
      if (id.isNotEmpty) localPlaceIds.add(id);
      if (name.isNotEmpty) localPlaceNames.add(name);
    }

    final externalPlaces = placesFallback
        .where((place) {
          final name = (place.mainText ?? '').trim().toLowerCase();
          return !place.placeId.startsWith('catalog:place:') &&
              !localPlaceIds.contains(place.placeId) &&
              (name.isEmpty || !localPlaceNames.contains(name));
        })
        .toList(growable: false);
    final seenPlaceIds = {
      ...localPlaceIds,
      ...externalPlaces.map((place) => place.placeId),
    };
    final seenPlaceNames = {
      ...localPlaceNames,
      ...externalPlaces.map(
        (place) => (place.mainText ?? '').trim().toLowerCase(),
      ),
    };
    final remainingDemoPlaces = demoPlaces.where((place) {
      final id = place.placeId.trim();
      final name = (place.mainText ?? '').trim().toLowerCase();
      if ((id.isNotEmpty && seenPlaceIds.contains(id)) ||
          (name.isNotEmpty && seenPlaceNames.contains(name))) {
        return false;
      }
      if (id.isNotEmpty) seenPlaceIds.add(id);
      if (name.isNotEmpty) seenPlaceNames.add(name);
      return true;
    });
    final combinedPlaces = [
      ...localPlaces,
      ...externalPlaces,
      ...remainingDemoPlaces,
    ];
    setState(() {
      _lastQuery = normalized;
      _options = addresses;
      _places = combinedPlaces;
      _nextPlaceOffset = _maps.lastPlaceOffset + _maps.lastPlaceCount;
      _hasMorePlaces = _maps.lastHasMorePlaces;
      _loadingMorePlaces = false;
      _products = prods;
      _nlpKind = nlp?['kind'] as String?;
      _nlpCategory = nlp?['category'] as String?;
      _nlpNotice = nlp?['notice'] as String?;
      _searchError = placesSearchError;
      _loading = false;
    });
  }

  Widget _buildNoResultsState() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(
            AppAppearance.spacing4,
            AppAppearance.spacing18,
            AppAppearance.spacing4,
            AppAppearance.spacing10,
          ),
          child: Text(
            _searchError ?? 'Nenhum lugar encontrado nesta região.',
            style: TextStyle(
              fontSize: AppAppearance.fontSizeSmall,
              color: _searchError == null
                  ? BrandColors.muted
                  : AppAppearance.error,
            ),
          ),
        ),
        if (_searchError != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('address-autocomplete-retry'),
              onPressed: () => _scheduleAnalysis(_textCtrl.text),
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Tentar novamente'),
            ),
          ),
      ],
    );
  }

  Widget? _buildLocateOnMapAction() {
    final onLocateOnMap = widget.onLocateOnMap;
    if (_textCtrl.text.trim().length < 3 || onLocateOnMap == null) {
      return null;
    }
    return _LocateOnMap(onTap: onLocateOnMap);
  }

  Future<void> _loadMorePlaces() async {
    if (_placesWindow.revealNext(_filteredPlaces.length)) {
      if (mounted) setState(() {});
      return;
    }
    if (!_hasMorePlaces ||
        _loadingMorePlaces ||
        _loading ||
        _selectionLocked ||
        _lastQuery.isEmpty) {
      return;
    }

    final sequence = _querySeq;
    final query = _textCtrl.text;
    final offset = _nextPlaceOffset;
    setState(() => _loadingMorePlaces = true);

    try {
      final results = await _maps.searchPlaces(
        query,
        language: 'pt-BR',
        biasLat: widget.biasLat,
        biasLng: widget.biasLng,
        radiusMeters: MapsService.defaultSearchRadiusMeters,
        placeOffset: offset,
      );
      if (!mounted || sequence != _querySeq || _selectionLocked) return;

      final placeIds = _places.map((place) => place.placeId).toSet();
      final nextPlaces = results
          .where(
            (place) =>
                place.kind == PlacePredictionKind.place &&
                placeIds.add(place.placeId),
          )
          .toList(growable: false);
      setState(() {
        _places = [..._places, ...nextPlaces];
        _placesWindow.revealNext(_filteredPlaces.length);
        _nextPlaceOffset = _maps.lastPlaceOffset + _maps.lastPlaceCount;
        _hasMorePlaces = _maps.lastHasMorePlaces;
      });
    } finally {
      if (mounted && sequence == _querySeq) {
        setState(() => _loadingMorePlaces = false);
      }
    }
  }

  Future<void> _onSelected(PlacePrediction prediction) async {
    if (_resolving) return;
    _debounce?.cancel();
    _querySeq++;
    _selectionLocked = true;
    _selectedText = prediction.description;
    _selectionError = null;
    _failedSelection = null;
    _focusNode.unfocus();
    if (mounted) {
      setState(() {
        _options = const [];
        _places = const [];
        _products = const [];
        _hasMorePlaces = false;
        _loadingMorePlaces = false;
        _loading = false;
        _resolving = true;
      });
    }

    // Coordenadas já embutidas? Resolve localmente sem chamada extra
    final inline = prediction.location;
    if (inline != null) {
      _maps.endSearchSession();
      final selectedText = normalizeAddressText(
        inline.formattedAddress ?? prediction.description,
      );
      _selectedText = selectedText;
      setState(() {
        _loading = false;
        _resolving = false;
      });
      _suppressSearchOnTextChange = true;
      _textCtrl.value = TextEditingValue(
        text: selectedText,
        selection: TextSelection.collapsed(offset: selectedText.length),
      );
      _suppressSearchOnTextChange = false;
      LearningService.instance.registerSelection(
        query: _lastQuery.isNotEmpty ? _lastQuery : _textCtrl.text,
        intent: _nlpCategory ?? '',
        label: inline.formattedAddress ?? prediction.description,
        tokenProvider: widget.tokenProvider,
      );
      widget.onSelectionStarted?.call();
      widget.onPlaceSelected?.call(inline);
      return;
    }

    setState(() {
      _resolving = true;
      _options = const [];
    });
    final sessionToken = prediction.meta?['sessionToken'] as String?;
    final details = await _maps.getPlaceDetails(
      prediction.placeId,
      sessionToken: sessionToken,
    );
    if (!mounted) return;
    if (details == null) {
      setState(() {
        _resolving = false;
        _selectionLocked = false;
        _failedSelection = prediction;
        _selectionError =
            'Não foi possível localizar este endereço. Verifique a conexão e tente novamente.';
      });
      return;
    }

    setState(() => _resolving = false);
    final selectedText = normalizeAddressText(
      details.formattedAddress ?? prediction.description,
    );
    _selectedText = selectedText;
    _suppressSearchOnTextChange = true;
    _textCtrl.value = TextEditingValue(
      text: selectedText,
      selection: TextSelection.collapsed(offset: selectedText.length),
    );
    _suppressSearchOnTextChange = false;
    if (sessionToken == null) {
      LearningService.instance.registerSelection(
        query: _lastQuery.isNotEmpty ? _lastQuery : _textCtrl.text,
        intent: _nlpCategory ?? '',
        label: details.formattedAddress ?? prediction.description,
        tokenProvider: widget.tokenProvider,
      );
    }
    widget.onSelectionStarted?.call();
    widget.onPlaceSelected?.call(
      PlaceLocation(
        lat: details.lat,
        lng: details.lng,
        formattedAddress: details.formattedAddress,
        addressForDisplay: prediction.description,
        placeName: prediction.kind == PlacePredictionKind.place
            ? prediction.mainText
            : null,
        businessType: prediction.kind == PlacePredictionKind.place
            ? prediction.category
            : null,
        city: extractAddressCity(prediction.description),
      ),
    );
  }

  Widget _buildSelectionFailure() {
    final error = _selectionError;
    final failedSelection = _failedSelection;
    if (error == null || failedSelection == null) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppAppearance.spacing8,
        vertical: AppAppearance.spacing8,
      ),
      child: Row(
        children: [
          const Icon(
            Icons.error_outline_rounded,
            color: AppAppearance.paletteRed,
            size: AppAppearance.layoutSize20,
          ),
          const SizedBox(width: AppAppearance.spacing8),
          Expanded(
            child: Text(
              error,
              style: const TextStyle(
                color: AppAppearance.paletteRed,
                fontSize: AppAppearance.fontSizeSmall,
              ),
            ),
          ),
          TextButton(
            key: const Key('address-autocomplete-selection-retry'),
            style: AppAppearance.textButtonStyle(
              minimumSize: const Size(96, 48),
              padding: const EdgeInsets.symmetric(
                horizontal: AppAppearance.spacing8,
              ),
            ),
            onPressed: _resolving
                ? null
                : () => unawaited(_onSelected(failedSelection)),
            child: const Text('Tentar novamente'),
          ),
        ],
      ),
    );
  }

  /// Ao selecionar estabelecimento/produto: abre a vitrine única do app.
  void _onPlaceOrProductSelected(PlacePrediction place) {
    final storeSlug = place.meta?['storeSlug'] as String?;
    if (storeSlug != null && storeSlug.isNotEmpty) {
      _saveRecentStoreSelection(place);
      widget.onSelectionStarted?.call();
      _focusNode.unfocus();
      final store = storeDataFromPlacePrediction(place);
      if (place.group == PlaceGroup.food || isFoodMenuStore(store)) {
        Navigator.of(context).push(
          placeGroupRoute(
            prediction: place,
            tokenProvider: widget.tokenProvider,
            storeService: _stores,
            initialProductId: place.meta?['productId'] as String?,
          ),
        );
        return;
      }
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => BackendStorefrontPage(
            slug: storeSlug,
            tokenProvider: widget.tokenProvider,
            loadingWidget: const ClientScreenSkeleton(itemCount: 3),
          ),
        ),
      );
      return;
    }

    unawaited(_openRegisteredStoreOrPlace(place));
  }

  Future<void> _openRegisteredStoreOrPlace(PlacePrediction place) async {
    final name = (place.mainText ?? place.description).trim();
    if (name.isNotEmpty) {
      try {
        final lat = (place.meta?['lat'] as num?)?.toDouble();
        final lng = (place.meta?['lng'] as num?)?.toDouble();
        final matches = await _stores.searchStores(
          query: name,
          lat: lat,
          lng: lng,
          limit: 20,
        );
        if (!mounted) return;
        final normalizedName = name.toLowerCase();
        final store = matches
            .where(
              (candidate) =>
                  candidate.name.trim().toLowerCase() == normalizedName ||
                  candidate.slug.trim().toLowerCase() ==
                      normalizedName.replaceAll(' ', '-'),
            )
            .firstOrNull;
        if (store != null) {
          _saveRecentStoreSelection(place);
          widget.onSelectionStarted?.call();
          _focusNode.unfocus();
          await Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => isFoodMenuStore(store)
                  ? ClientFoodSocialFeedScreen(
                      restaurantPlaceId: store.placeId ?? store.id,
                      restaurantName: store.name,
                      restaurantStore: store,
                      initialProductId: place.meta?['productId'] as String?,
                      storeService: _stores,
                    )
                  : BackendStorefrontPage(
                      slug: store.slug,
                      initialStore: store,
                      tokenProvider: widget.tokenProvider,
                      loadingWidget: const ClientScreenSkeleton(itemCount: 3),
                    ),
            ),
          );
          return;
        }
      } catch (_) {
        // Mantém o fallback de estabelecimento público sem bloquear a navegação.
      }
    }

    final demoStoreId = place.meta?['demoStoreId'] as String?;
    if (demoStoreId != null) {
      final store = demoStoreById(demoStoreId);
      if (store == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Loja demonstrativa não encontrada.')),
        );
        return;
      }
      _saveRecentStoreSelection(place);
      widget.onSelectionStarted?.call();
      _focusNode.unfocus();
      final demoStoreData = StoreData(
        id: 'demo:${store.id}',
        slug: store.name
            .toLowerCase()
            .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
            .replaceAll(RegExp(r'^-+|-+$'), ''),
        name: store.name,
        type: switch (store.group) {
          PlaceGroup.food => 'restaurant',
          PlaceGroup.pharmacy => 'pharmacy',
          PlaceGroup.fuel => 'fuel',
          PlaceGroup.hotel => 'hotel',
          PlaceGroup.generic => 'generic',
        },
        categoryName: store.category,
        description: store.description,
        location: const StoreLocation(
          lat: null,
          lng: null,
          address: 'Imperatriz - MA',
        ),
      );
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => store.group == PlaceGroup.food
              ? ClientFoodSocialFeedScreen(
                  restaurantPlaceId: demoStoreData.id,
                  restaurantName: demoStoreData.name,
                  restaurantStore: demoStoreData,
                  storeService: _stores,
                )
              : BackendStorefrontPage(
                  slug: demoStoreData.slug,
                  initialStore: demoStoreData,
                  tokenProvider: widget.tokenProvider,
                  loadingWidget: const ClientScreenSkeleton(itemCount: 3),
                ),
        ),
      );
      return;
    }

    final lat = (place.meta?['lat'] as num?)?.toDouble();
    final lng = (place.meta?['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return;

    _saveRecentStoreSelection(place);
    _focusNode.unfocus();
    Navigator.of(context).push(
      placeGroupRoute(
        prediction: place,
        tokenProvider: widget.tokenProvider,
        storeService: _stores,
        onRideHere: (selected, rideLat, rideLng) {
          Navigator.pop(context); // fecha a página do grupo
          _selectAsDestination(selected, rideLat, rideLng);
        },
      ),
    );
  }

  void _selectAsDestination(
    PlacePrediction place,
    double lat,
    double lng, {
    String? addressOverride,
  }) {
    final name = place.mainText ?? '';
    final address = addressOverride ?? place.description;
    // Alguns provedores já repetem o nome do POI dentro do endereço; o
    // normalizador remove a duplicata e padroniza logradouro/bairro/CEP.
    final formatted = normalizeAddressText(
      name.isEmpty || address.startsWith(name) ? address : '$name, $address',
    );
    _selectionLocked = true;
    _selectedText = formatted;
    _suppressSearchOnTextChange = true;
    _textCtrl.value = TextEditingValue(
      text: name.isNotEmpty ? name : address,
      selection: TextSelection.collapsed(
        offset: (name.isNotEmpty ? name : address).length,
      ),
    );
    _suppressSearchOnTextChange = false;
    setState(() {
      _places = const [];
      _products = const [];
      _options = const [];
      _hasMorePlaces = false;
      _loadingMorePlaces = false;
    });
    LearningService.instance.registerSelection(
      query: _lastQuery,
      intent: _nlpCategory ?? '',
      label: formatted,
      tokenProvider: widget.tokenProvider,
    );
    widget.onSelectionStarted?.call();
    widget.onPlaceSelected?.call(
      PlaceLocation(
        lat: lat,
        lng: lng,
        formattedAddress: formatted,
        addressForDisplay: address,
        placeName: place.kind == PlacePredictionKind.place ? name : null,
        businessType: place.kind == PlacePredictionKind.place
            ? place.category
            : null,
        city: extractAddressCity(address),
      ),
    );
  }

  Future<void> _goThere(PlacePrediction place) async {
    final lat = (place.meta?['lat'] as num?)?.toDouble();
    final lng = (place.meta?['lng'] as num?)?.toDouble();
    if (lat != null && lng != null) {
      _selectAsDestination(place, lat, lng);
      return;
    }

    setState(() => _resolving = true);
    try {
      final location = await _maps.getPlaceDetails(
        place.placeId,
        sessionToken: place.meta?['sessionToken'] as String?,
      );
      if (!mounted) return;
      if (location == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível localizar este lugar.'),
          ),
        );
        return;
      }
      _selectAsDestination(
        place,
        location.lat,
        location.lng,
        addressOverride: location.formattedAddress,
      );
    } catch (error, stack) {
      AppLogger.warn(
        'AddressAutocomplete',
        'Falha ao localizar estabelecimento: $error',
        error: error,
        stack: stack,
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível localizar este lugar.'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _resolving = false);
    }
  }

  void _clearSearch() {
    _textCtrl.clear();
    _focusNode.unfocus();
  }

  Future<void> _loadRecentHistory() async {
    final token = widget.tokenProvider?.call();
    if (token == null || token.isEmpty) {
      if (mounted) {
        setState(() {
          _recentHistoryLoading = false;
          _recentHistoryError = null;
        });
      }
      return;
    }
    if (mounted) {
      setState(() {
        _recentHistoryLoading = true;
        _recentHistoryError = null;
      });
    }
    try {
      final history = await _recentHistoryService.load();
      if (!mounted) return;
      setState(() {
        _recentSearches = history.searches;
        _recentStores = history.stores;
        _recentHistoryLoading = false;
      });
    } catch (error, stack) {
      AppLogger.warn(
        'RecentSearch',
        'Falha ao carregar o histórico recente: $error',
        error: error,
        stack: stack,
      );
      if (!mounted) return;
      setState(() {
        _recentHistoryLoading = false;
        _recentHistoryError = 'Não foi possível carregar o histórico.';
      });
    }
  }

  void _saveRecentStoreSelection(PlacePrediction place) {
    if (!widget.showRecentHistory) return;
    unawaited(() async {
      try {
        await _recentHistoryService.recordSelection(
          query: _lastQuery,
          place: place,
        );
        if (mounted) await _loadRecentHistory();
      } catch (error, stack) {
        AppLogger.warn(
          'RecentSearch',
          'Falha ao salvar busca/loja recente: $error',
          error: error,
          stack: stack,
        );
      }
    }());
  }

  Widget _buildRecentHistory() {
    if (_recentHistoryLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: AppAppearance.spacing12),
        child: Center(
          child: CircularProgressIndicator(
            strokeWidth: AppAppearance.layoutSize2,
          ),
        ),
      );
    }
    if (_recentHistoryError != null) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => unawaited(_loadRecentHistory()),
          icon: const Icon(Icons.refresh_rounded),
          label: Text(_recentHistoryError!),
        ),
      );
    }
    if (_recentSearches.isEmpty && _recentStores.isEmpty) {
      return const SizedBox.shrink();
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: AppAppearance.spacing12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (_recentSearches.isNotEmpty) ...[
            _recentHistoryHeading('BUSCAS RECENTES'),
            for (final search in _recentSearches)
              Material(
                color: AppAppearance.paletteWhite,
                child: ListTile(
                  minTileHeight: 52,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.history_rounded),
                  title: Text(
                    search.query,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    'Selecionado: ${search.selectedName}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(
                    Icons.north_west_rounded,
                    size: AppAppearance.layoutSize18,
                  ),
                  onTap: () {
                    _textCtrl.value = TextEditingValue(
                      text: search.query,
                      selection: TextSelection.collapsed(
                        offset: search.query.length,
                      ),
                    );
                    _focusNode.requestFocus();
                  },
                ),
              ),
          ],
          if (_recentStores.isNotEmpty) ...[
            _recentHistoryHeading('LOJAS ACESSADAS'),
            for (final store in _recentStores)
              Material(
                color: AppAppearance.paletteWhite,
                child: ListTile(
                  key: ValueKey('recent-store-${store.placeId}'),
                  minTileHeight: 52,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.storefront_rounded),
                  title: Text(
                    store.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  subtitle: Text(
                    store.address,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  trailing: const Icon(
                    Icons.north_west_rounded,
                    size: AppAppearance.layoutSize18,
                  ),
                  onTap: () => _onPlaceOrProductSelected(store.toPrediction()),
                ),
              ),
          ],
          const SizedBox(height: AppAppearance.layoutSize8),
        ],
      ),
    );
  }

  Widget get _emptyQueryContent => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (widget.showRecentHistory && _textCtrl.text.trim().isEmpty)
        _buildRecentHistory(),
      if (widget.emptyResultsContent != null) widget.emptyResultsContent!,
    ],
  );

  Widget _recentHistoryHeading(String title) => Padding(
    padding: const EdgeInsets.only(
      top: AppAppearance.spacing8,
      bottom: AppAppearance.spacing4,
    ),
    child: Text(
      title,
      style: const TextStyle(
        fontSize: AppAppearance.fontSizeCaptionSmall,
        fontWeight: AppAppearance.fontWeightExtraBold,
        color: BrandColors.muted,
      ),
    ),
  );

  Widget? get _suffixIcon {
    if (_textCtrl.text.isNotEmpty) {
      return IconButton(
        key: const Key('address-autocomplete-clear'),
        tooltip: 'Limpar busca',
        onPressed: _clearSearch,
        icon: const Icon(Icons.close_rounded),
      );
    }
    if (_resolving || _loading) {
      return const SizedBox(
        width: AppAppearance.layoutSize20,
        height: AppAppearance.layoutSize20,
        child: Padding(
          padding: EdgeInsets.all(AppAppearance.spacing10),
          child: CircularProgressIndicator(
            strokeWidth: AppAppearance.layoutSize2,
          ),
        ),
      );
    }
    return widget.suffixIcon;
  }

  Widget _buildDestinationQuickFilters() {
    final chips = [
      for (final filter in _DestinationPlaceFilter.values.where(
        (f) => f != _DestinationPlaceFilter.markets,
      ))
        ChoiceChip(
          label: Text(filter.label),
          selected: _destinationPlaceFilter == filter,
          showCheckmark: false,
          materialTapTargetSize: MaterialTapTargetSize.padded,
          visualDensity: VisualDensity.compact,
          backgroundColor: AppAppearance.paletteWhite,
          selectedColor: AppAppearance.destinationFilterSelectedBackground,
          side: BorderSide(
            color: _destinationPlaceFilter == filter
                ? BrandColors.primary
                : AppAppearance.destinationFilterBorder,
          ),
          labelStyle: TextStyle(
            color: _destinationPlaceFilter == filter
                ? BrandColors.primary
                : BrandColors.ink,
            fontSize: AppAppearance.fontSizeCaption,
            fontWeight: AppAppearance.fontWeightMedium,
          ),
          onSelected: (_) {
            setState(() => _destinationPlaceFilter = filter);
          },
        ),
    ];

    return Padding(
      padding: const EdgeInsets.only(
        top: AppAppearance.spacing8,
        bottom: AppAppearance.spacing8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Filtros Rápidos',
            style: TextStyle(
              color: BrandColors.ink,
              fontSize: AppAppearance.fontSizeSmall,
              fontWeight: AppAppearance.fontWeightSemiBold,
            ),
          ),
          const SizedBox(height: AppAppearance.layoutSize4),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final chip in chips)
                  Padding(
                    padding: const EdgeInsets.only(
                      right: AppAppearance.spacing6,
                    ),
                    child: chip,
                  ),
                // Botão "Mercados" separado dos chips (idêntico à imagem)
                Padding(
                  padding: const EdgeInsets.only(right: AppAppearance.spacing6),
                  child: ChoiceChip(
                    label: const Text(
                      'Mercados',
                      style: TextStyle(
                        color: BrandColors.ink,
                        fontSize: AppAppearance.fontSizeCaption,
                        fontWeight: AppAppearance.fontWeightMedium,
                      ),
                    ),
                    selected:
                        _destinationPlaceFilter ==
                        _DestinationPlaceFilter.markets,
                    showCheckmark: false,
                    materialTapTargetSize: MaterialTapTargetSize.padded,
                    visualDensity: VisualDensity.compact,
                    backgroundColor: AppAppearance.paletteWhite,
                    selectedColor:
                        AppAppearance.destinationFilterSelectedBackground,
                    side: BorderSide(
                      color:
                          _destinationPlaceFilter ==
                              _DestinationPlaceFilter.markets
                          ? BrandColors.primary
                          : AppAppearance.destinationFilterBorder,
                    ),
                    onSelected: (_) {
                      setState(
                        () => _destinationPlaceFilter =
                            _DestinationPlaceFilter.markets,
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<PlacePrediction> get _filteredPlaces {
    if (!widget.destinationSearchLayout) return _places;

    switch (_destinationPlaceFilter) {
      case _DestinationPlaceFilter.all:
        return _places;
      case _DestinationPlaceFilter.nearest:
        return _places.toList()..sort((a, b) {
          final aDistance = a.distanceMeters;
          final bDistance = b.distanceMeters;
          if (aDistance == null) return bDistance == null ? 0 : 1;
          if (bDistance == null) return -1;
          return aDistance.compareTo(bDistance);
        });
      case _DestinationPlaceFilter.restaurants:
        return _places.where(_isRestaurant).toList();
      case _DestinationPlaceFilter.markets:
        return _places.where(_isMarket).toList();
    }
  }

  bool _isRestaurant(PlacePrediction place) {
    final category = [
      place.category,
      place.meta?['category']?.toString() ?? '',
      place.meta?['businessCategoryName']?.toString() ?? '',
      ...place.types,
    ].join(' ').toLowerCase();
    return place.group == PlaceGroup.food ||
        category.contains('restaurant') ||
        category.contains('restaurante') ||
        category.contains('food') ||
        category.contains('comida');
  }

  bool _isMarket(PlacePrediction place) {
    final category = [
      place.category,
      place.meta?['category']?.toString() ?? '',
      place.meta?['businessCategoryName']?.toString() ?? '',
      ...place.types,
    ].join(' ').toLowerCase();
    return category.contains('supermarket') ||
        category.contains('grocery') ||
        category.contains('mercado') ||
        category.contains('supermercado');
  }

  @override
  Widget build(BuildContext context) {
    final prefixIconData = switch (_nlpKind) {
      'place' => Icons.storefront_rounded,
      'product' => Icons.shopping_bag_rounded,
      'service' => Icons.handyman_rounded,
      _ => Icons.place_outlined,
    };
    const prefixIconColor = BrandColors.primary;

    final field = TextField(
      controller: _textCtrl,
      focusNode: _focusNode,
      autofocus: widget.autofocus,
      decoration: widget.destinationSearchLayout
          ? InputDecoration(
              labelText: widget.label.isEmpty ? null : widget.label,
              floatingLabelBehavior: widget.label.isEmpty
                  ? null
                  : FloatingLabelBehavior.always,
              hintText: widget.hint ?? 'Digite o destino',
              prefixIcon: Icon(prefixIconData, color: prefixIconColor),
              suffixIcon: _suffixIcon,
              isDense: true,
              filled: true,
              fillColor: AppAppearance.paletteWhite,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppAppearance.spacing12,
                vertical: AppAppearance.spacing10,
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
                borderSide: const BorderSide(
                  color: AppAppearance.destinationSearchInputBorder,
                ),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
                borderSide: const BorderSide(
                  color: AppAppearance.destinationSearchInputBorder,
                ),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
                borderSide: const BorderSide(
                  color: BrandColors.primary,
                  width: 1.5,
                ),
              ),
            )
          : InputDecoration(
              labelText: widget.label,
              floatingLabelBehavior: FloatingLabelBehavior.always,
              hintText: widget.hint ?? 'O que deseja ou para onde vai?',
              prefixIcon: Icon(prefixIconData, color: prefixIconColor),
              suffixIcon: _suffixIcon,
            ),
      onTap: () {
        widget.onTap?.call();
        if (widget.searchOnProgrammaticTextChanges) {
          _scheduleAnalysis(_textCtrl.text);
        }
      },
      onChanged: widget.searchOnProgrammaticTextChanges
          ? null
          : _scheduleAnalysis,
    );

    final resultSections = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.showRecentHistory && _textCtrl.text.trim().isEmpty)
          _buildRecentHistory(),
        if (_selectionError != null) _buildSelectionFailure(),
        if (widget.destinationSearchLayout &&
            !widget.addressOnly &&
            _textCtrl.text.trim().length >= 3)
          _buildDestinationQuickFilters(),
        // ── Seção: Estabelecimentos (kind=place) ──
        if (widget.destinationSearchLayout && _places.isNotEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(
              AppAppearance.spacing4,
              AppAppearance.spacing6,
              AppAppearance.spacing4,
              AppAppearance.spacing8,
            ),
            child: Text(
              'Locais e Estabelecimentos na região',
              style: TextStyle(
                color: BrandColors.ink,
                fontSize: AppAppearance.fontSizeBodyCompact,
                fontWeight: AppAppearance.fontWeightBold,
              ),
            ),
          ),
        if (_places.isNotEmpty && _visiblePlaces.isNotEmpty) ...[
          _ResultList(
            items: _visiblePlaces,
            borderColor: AppAppearance.colorFFBBDEFB,
            onTap: widget.destinationSearchLayout
                ? (place) => unawaited(_onSelected(place))
                : _onPlaceOrProductSelected,
            onGoThere: (place) => unawaited(_goThere(place)),
            onScrollNearEnd: _loadMorePlaces,
            destinationSearchCards: widget.destinationSearchLayout,
          ),
          if (_loadingMorePlaces)
            const Padding(
              padding: EdgeInsets.all(AppAppearance.spacing12),
              child: Center(
                child: CircularProgressIndicator(
                  strokeWidth: AppAppearance.layoutSize2,
                ),
              ),
            ),
          const SizedBox(height: AppAppearance.layoutSize8),
        ] else if (widget.destinationSearchLayout &&
            _places.isNotEmpty &&
            _filteredPlaces.isEmpty)
          const Padding(
            padding: EdgeInsets.fromLTRB(
              AppAppearance.spacing4,
              AppAppearance.spacing4,
              AppAppearance.spacing4,
              AppAppearance.spacing8,
            ),
            child: Text(
              'Nenhum estabelecimento encontrado para este filtro.',
              style: TextStyle(
                color: BrandColors.muted,
                fontSize: AppAppearance.fontSizeSmall,
              ),
            ),
          ),

        // ── Seção: Produtos e Serviços (kind=product|service) ──
        if (_products.isNotEmpty) ...[
          _SectionHeader(
            icon: Icons.shopping_bag_outlined,
            label: 'PRODUTOS E SERVIÇOS',
            color: AppAppearance.colorFFE65100,
          ),
          _ResultList(
            items: _products,
            borderColor: AppAppearance.colorFFFFCCBC,
            onTap: _onPlaceOrProductSelected,
          ),
          const SizedBox(height: AppAppearance.layoutSize8),
        ],

        // ── Seção: Endereços (kind=address) ──
        if (_options.isNotEmpty)
          _buildAddressResults()
        else if (_loading)
          const Padding(
            padding: EdgeInsets.all(AppAppearance.spacing20),
            child: Center(
              child: CircularProgressIndicator(
                strokeWidth: AppAppearance.layoutSize2,
              ),
            ),
          )
        else if (_selectionError == null &&
            _textCtrl.text.trim().length >= 3 &&
            _places.isEmpty &&
            _products.isEmpty)
          _buildNoResultsState(),
      ],
    );

    final expandedResults = _places.isNotEmpty
        ? _ResultList(
            items: _visiblePlaces,
            borderColor: AppAppearance.colorFFBBDEFB,
            onTap: widget.destinationSearchLayout
                ? (place) => unawaited(_onSelected(place))
                : _onPlaceOrProductSelected,
            onGoThere: (place) => unawaited(_goThere(place)),
            onScrollNearEnd: _loadMorePlaces,
            expandToAvailableSpace: true,
            compactBusinessCards: true,
            destinationSearchCards: widget.destinationSearchLayout,
            footer: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_loadingMorePlaces)
                  const Padding(
                    padding: EdgeInsets.all(AppAppearance.spacing12),
                    child: Center(
                      child: CircularProgressIndicator(
                        strokeWidth: AppAppearance.layoutSize2,
                      ),
                    ),
                  ),
                if (_products.isNotEmpty) ...[
                  _SectionHeader(
                    icon: Icons.shopping_bag_outlined,
                    label: 'PRODUTOS E SERVIÇOS',
                    color: AppAppearance.colorFFE65100,
                  ),
                  _ResultList(
                    items: _products,
                    borderColor: AppAppearance.colorFFFFCCBC,
                    onTap: _onPlaceOrProductSelected,
                  ),
                  const SizedBox(height: AppAppearance.layoutSize8),
                ],
                if (_options.isNotEmpty) _buildAddressResults(),
              ],
            ),
          )
        : ListView(
            padding: EdgeInsets.zero,
            children: [
              if (_selectionError != null) _buildSelectionFailure(),
              if (_products.isNotEmpty) ...[
                _SectionHeader(
                  icon: Icons.shopping_bag_outlined,
                  label: 'PRODUTOS E SERVIÇOS',
                  color: AppAppearance.colorFFE65100,
                ),
                _ResultList(
                  items: _products,
                  borderColor: AppAppearance.colorFFFFCCBC,
                  onTap: _onPlaceOrProductSelected,
                ),
              ],
              if (_options.isNotEmpty) _buildAddressResults(),
              if (_textCtrl.text.trim().length >= 3 &&
                  _products.isEmpty &&
                  _options.isEmpty)
                _buildNoResultsState()
              else if (_textCtrl.text.trim().length < 3)
                _emptyQueryContent,
            ],
          );

    final locateOnMapAction = _buildLocateOnMapAction();
    final content = widget.expandPlaceResults
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.showInput) field,
              if (_nlpNotice != null && _nlpNotice!.isNotEmpty) ...[
                const SizedBox(height: AppAppearance.layoutSize6),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing4,
                  ),
                  child: Text(
                    _nlpNotice!,
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeCaption,
                      color: AppAppearance.paletteOrange,
                    ),
                  ),
                ),
              ],
              if (widget.destinationSearchLayout &&
                  !widget.addressOnly &&
                  _textCtrl.text.trim().length >= 3)
                _buildDestinationQuickFilters(),
              if (widget.destinationSearchLayout && _places.isNotEmpty)
                const Padding(
                  padding: EdgeInsets.fromLTRB(
                    AppAppearance.spacing4,
                    AppAppearance.spacing6,
                    AppAppearance.spacing4,
                    AppAppearance.spacing8,
                  ),
                  child: Text(
                    'Locais e Estabelecimentos na região',
                    style: TextStyle(
                      color: BrandColors.ink,
                      fontSize: AppAppearance.fontSizeBodyCompact,
                      fontWeight: AppAppearance.fontWeightBold,
                    ),
                  ),
                ),
              Expanded(
                child: _loading && _places.isEmpty && _products.isEmpty
                    ? const Center(
                        child: CircularProgressIndicator(
                          strokeWidth: AppAppearance.layoutSize2,
                        ),
                      )
                    : expandedResults,
              ),
              ?locateOnMapAction,
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.showInput) field,
              if (_nlpNotice != null && _nlpNotice!.isNotEmpty) ...[
                const SizedBox(height: AppAppearance.layoutSize6),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppAppearance.spacing4,
                  ),
                  child: Text(
                    _nlpNotice!,
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeCaption,
                      color: AppAppearance.paletteOrange,
                    ),
                  ),
                ),
              ],
              ...resultSections.children,
              ?locateOnMapAction,
            ],
          );

    if (widget.validator == null) return content;
    return FormField<String>(
      validator: widget.validator,
      builder: (state) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          content,
          if (state.hasError)
            Padding(
              padding: const EdgeInsets.only(
                top: AppAppearance.spacing4,
                left: AppAppearance.spacing12,
              ),
              child: Text(
                state.errorText!,
                style: const TextStyle(
                  color: AppAppearance.paletteRed,
                  fontSize: AppAppearance.fontSizeCaption,
                ),
              ),
            ),
        ],
      ),
    );
  }

  List<PlacePrediction> get _visiblePlaces => _filteredPlaces
      .take(_placesWindow.countFor(_filteredPlaces.length))
      .toList(growable: false);

  Widget _buildAddressResults() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      const Padding(
        padding: EdgeInsets.fromLTRB(
          AppAppearance.spacing4,
          AppAppearance.spacing14,
          AppAppearance.spacing4,
          AppAppearance.spacing6,
        ),
        child: Text(
          'DESTINOS SUGERIDOS',
          style: TextStyle(
            fontSize: AppAppearance.fontSizeCaptionSmall,
            fontWeight: AppAppearance.fontWeightExtraBold,
            letterSpacing: AppAppearance.letterSpacing1,
            color: BrandColors.muted,
          ),
        ),
      ),
      ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 430),
        child: ListView.builder(
          padding: EdgeInsets.zero,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          itemCount: _options.length,
          itemBuilder: (context, index) {
            final option = _options[index];
            return InkWell(
              onTap: () => _onSelected(option),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  vertical: AppAppearance.spacing9,
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _PlaceIcon(types: option.types),
                    const SizedBox(width: AppAppearance.layoutSize14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            option.mainText ?? option.description,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: AppAppearance.fontSizeBody,
                              fontWeight: AppAppearance.fontWeightBold,
                              color: AppAppearance.placeStrongInk,
                            ),
                          ),
                          if (option.secondaryText != null)
                            Text(
                              option.secondaryText!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: AppAppearance.fontSizeCaption,
                                height: AppAppearance.layoutSize1_35,
                                color: BrandColors.muted,
                              ),
                            ),
                          if (option.category.isNotEmpty ||
                              option.distanceLabel.isNotEmpty ||
                              option.durationLabel.isNotEmpty) ...[
                            const SizedBox(height: AppAppearance.layoutSize6),
                            Row(
                              children: [
                                Expanded(
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      if (option.category.isNotEmpty)
                                        Text(
                                          option.category,
                                          style: const TextStyle(
                                            fontSize: AppAppearance
                                                .fontSizeCaptionSmall,
                                            color: BrandColors.muted,
                                          ),
                                        ),
                                      PlaceDistanceTimeMetrics(
                                        distanceLabel: option.distanceLabel,
                                        durationLabel: option.durationLabel,
                                        fontSize:
                                            AppAppearance.fontSizeCaptionSmall,
                                        iconSize: 14,
                                        spacing: 8,
                                      ),
                                    ],
                                  ),
                                ),
                                _VehicleFare(
                                  icon: Icons.directions_car_filled_rounded,
                                  label: option.fareLabel(motorcycle: false),
                                  color: AppAppearance.colorFFE97917,
                                ),
                                const SizedBox(
                                  width: AppAppearance.layoutSize8,
                                ),
                                _VehicleFare(
                                  icon: Icons.two_wheeler_rounded,
                                  label: option.fareLabel(motorcycle: true),
                                  color: BrandColors.positive,
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    ],
  );
}

// ─────────────────────────────────────────────────────────────────────────────
// Widgets auxiliares
// ─────────────────────────────────────────────────────────────────────────────

/// Cabeçalho de seção reutilizável.
class _SectionHeader extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _SectionHeader({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(
      AppAppearance.spacing4,
      AppAppearance.spacing16,
      AppAppearance.spacing4,
      AppAppearance.spacing8,
    ),
    child: Row(
      children: [
        Icon(icon, size: AppAppearance.layoutSize14, color: color),
        const SizedBox(width: AppAppearance.layoutSize6),
        Text(
          label,
          style: TextStyle(
            fontSize: AppAppearance.fontSizeCaptionSmall,
            fontWeight: AppAppearance.fontWeightExtraBold,
            color: color,
            letterSpacing: .6,
          ),
        ),
      ],
    ),
  );
}

/// Lista de resultados com card reutilizável (place e product).
class _ResultList extends StatelessWidget {
  final List<PlacePrediction> items;
  final Color borderColor;
  final void Function(PlacePrediction) onTap;
  final ValueChanged<PlacePrediction>? onGoThere;
  final Future<void> Function()? onScrollNearEnd;
  final bool expandToAvailableSpace;
  final bool compactBusinessCards;
  final bool destinationSearchCards;
  final Widget? footer;

  const _ResultList({
    required this.items,
    required this.borderColor,
    required this.onTap,
    this.onGoThere,
    this.onScrollNearEnd,
    this.expandToAvailableSpace = false,
    this.compactBusinessCards = false,
    this.destinationSearchCards = false,
    this.footer,
  });

  @override
  Widget build(BuildContext context) {
    final isBusinessList =
        items.isNotEmpty && items.first.kind == PlacePredictionKind.place;
    final resultList = ListView.separated(
      padding: EdgeInsets.zero,
      shrinkWrap: !expandToAvailableSpace,
      physics: expandToAvailableSpace || onScrollNearEnd != null
          ? null
          : const NeverScrollableScrollPhysics(),
      itemCount: items.length + (footer == null ? 0 : 1),
      separatorBuilder: (_, _) => isBusinessList
          ? const SizedBox(height: AppAppearance.layoutSize10)
          : const Divider(height: AppAppearance.layoutSize1, indent: 56),
      itemBuilder: (context, i) {
        if (i == items.length) return footer!;
        return _PlaceCard(
          place: items[i],
          onTap: () => onTap(items[i]),
          onGoThere: onGoThere == null ? null : () => onGoThere!(items[i]),
          compactBusinessCard: compactBusinessCards,
          destinationSearchCard: destinationSearchCards,
        );
      },
    );
    final constrainedList = expandToAvailableSpace
        ? resultList
        : ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 430),
            child: resultList,
          );
    final results = onScrollNearEnd == null
        ? constrainedList
        : NotificationListener<ScrollNotification>(
            onNotification: (notification) {
              if ((notification is ScrollUpdateNotification ||
                      notification is ScrollEndNotification) &&
                  notification.metrics.axis == Axis.vertical &&
                  notification.metrics.extentAfter <= 300) {
                unawaited(onScrollNearEnd?.call());
              }
              return false;
            },
            child: constrainedList,
          );

    if (isBusinessList) return results;
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
      child: Container(
        decoration: BoxDecoration(
          color: AppAppearance.paletteWhite,
          border: Border.all(color: borderColor),
          borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
        ),
        child: results,
      ),
    );
  }
}

/// Card individual de estabelecimento ou produto com status aberto/fechado.
class _PlaceCard extends StatelessWidget {
  final PlacePrediction place;
  final VoidCallback onTap;
  final VoidCallback? onGoThere;
  final bool compactBusinessCard;
  final bool destinationSearchCard;

  const _PlaceCard({
    required this.place,
    required this.onTap,
    this.onGoThere,
    this.compactBusinessCard = false,
    this.destinationSearchCard = false,
  });

  String get _detailsLabel => switch (place.group) {
    PlaceGroup.food => 'Saiba mais',
    PlaceGroup.pharmacy => 'Ver farmácia',
    PlaceGroup.fuel => 'Ver posto',
    PlaceGroup.hotel => 'Ver hotel',
    PlaceGroup.generic => 'Ver detalhes',
  };

  bool? get _deliveryEnabled {
    final value = place.meta?['deliveryEnabled'];
    return value is bool ? value : null;
  }

  String? get _profileImageUrl {
    final storeImage = place.meta?['storeImageUrl'];
    if (storeImage is String && storeImage.trim().isNotEmpty) {
      final uri = Uri.tryParse(storeImage.trim());
      if (uri != null) {
        return uri.hasScheme
            ? uri.toString()
            : Uri.parse(
                ApiConfig.baseUrl,
              ).resolve(storeImage.trim()).toString();
      }
    }

    return knownPlaceProfileImageUrl(
      placeId: place.placeId,
      name: place.mainText,
    );
  }

  Widget _buildAvatar({Widget? fallback}) {
    final imageUrl = _profileImageUrl;
    final fallbackWidget = fallback ?? _PlaceIcon(types: place.types);
    if (imageUrl == null) return fallbackWidget;
    return ClipOval(
      child: OptimizedNetworkImage.network(
        imageUrl,
        width: AppAppearance.layoutSize40,
        height: AppAppearance.layoutSize40,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallbackWidget,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => place.kind == PlacePredictionKind.place
      ? destinationSearchCard
            ? _destinationBusinessCard()
            : compactBusinessCard
            ? _compactBusinessCard()
            : _businessCard()
      : _suggestionCard();

  Widget _destinationBusinessCard() {
    final name = place.mainText ?? place.description;
    final address = normalizeAddressText(
      place.secondaryText,
      includePlaceName: false,
      includePostalCode: false,
    );

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppAppearance.spacing10,
          vertical: AppAppearance.spacing8,
        ),
        decoration: BoxDecoration(
          color: AppAppearance.paletteWhite,
          border: Border.all(color: AppAppearance.colorFFE7E3EB),
          borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
        ),
        child: Row(
          children: [
            CircleAvatar(
              radius: AppAppearance.layoutSize18,
              backgroundColor: BrandColors.primary.withValues(alpha: 0.10),
              child: _buildAvatar(
                fallback: const Icon(
                  Icons.location_on_rounded,
                  size: AppAppearance.layoutSize20,
                  color: BrandColors.primary,
                ),
              ),
            ),
            const SizedBox(width: AppAppearance.layoutSize8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: AppAppearance.fontSizeBodyCompact,
                      fontWeight: AppAppearance.fontWeightExtraBold,
                      color: BrandColors.ink,
                    ),
                  ),
                  if (address.isNotEmpty) ...[
                    const SizedBox(height: AppAppearance.layoutSize2),
                    Text(
                      address,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: AppAppearance.fontSizeBody,
                        color: BrandColors.muted,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppAppearance.layoutSize4),
                  Wrap(
                    spacing: AppAppearance.layoutSize6,
                    runSpacing: AppAppearance.layoutSize4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (place.distanceLabel.isNotEmpty ||
                          place.durationLabel.isNotEmpty)
                        PlaceDistanceTimeMetrics(
                          distanceLabel: place.distanceLabel,
                          durationLabel: place.durationLabel,
                          color: BrandColors.muted,
                          fontSize: AppAppearance.fontSizeSmall,
                          iconSize: AppAppearance.layoutSize16,
                          spacing: AppAppearance.layoutSize8,
                        ),
                      _VehicleFare(
                        icon: Icons.directions_car_filled_rounded,
                        label: place.fareLabel(motorcycle: false),
                        color: BrandColors.primary,
                      ),
                      _VehicleFare(
                        icon: Icons.two_wheeler_rounded,
                        label: place.fareLabel(motorcycle: true),
                        color: BrandColors.positive,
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

  Widget _compactBusinessCard() {
    final imageUrl = _profileImageUrl;
    final category = (place.meta?['category'] as String?)?.trim();
    final categoryLabel = category?.isNotEmpty == true
        ? category!
        : place.category.isNotEmpty
        ? place.category
        : 'Estabelecimento';
    final address = normalizeAddressText(
      place.secondaryText,
      includePlaceName: false,
    );
    return StoreListingCard(
      name: place.mainText ?? place.description,
      category: categoryLabel,
      address: address,
      imageUrl: imageUrl,
      deliveryEnabled: _deliveryEnabled,
      detailsLabel: _detailsLabel,
      imageAsset: storeListingImageAsset(
        place.mainText ?? place.description,
        identity: place.placeId,
      ),
      distanceLabel: place.distanceLabel,
      durationLabel: place.durationLabel,
      imageFallback: _PlaceIcon(types: place.types),
      detailsKey: const Key('address-autocomplete-place-details'),
      goThereKey: const Key('address-autocomplete-go-there'),
      onDetails: onTap,
      onGoThere: onGoThere,
    );
  }

  Widget _suggestionCard() => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppAppearance.spacing12,
        vertical: AppAppearance.spacing10,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: BrandColors.surfaceLow,
            child: _buildAvatar(),
          ),
          const SizedBox(width: AppAppearance.layoutSize12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  place.mainText ?? place.description,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeBodyCompact,
                    fontWeight: AppAppearance.fontWeightSemiBold,
                    color: AppAppearance.colorFF1A1A2E,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: AppAppearance.layoutSize3),
                Text(
                  place.secondaryText ?? place.description,
                  style: TextStyle(
                    fontSize: AppAppearance.fontSizeSmall,
                    color: BrandColors.muted,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (place.meta?['demoStoreId'] != null ||
                    place.distanceLabel.isNotEmpty ||
                    place.durationLabel.isNotEmpty ||
                    place.openStatusLabel != null ||
                    place.group != PlaceGroup.generic ||
                    place.meta?['deliveryEnabled'] is bool)
                  Padding(
                    padding: const EdgeInsets.only(top: AppAppearance.spacing4),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (place.meta?['demoStoreId'] != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppAppearance.spacing7,
                              vertical: AppAppearance.spacing2,
                            ),
                            decoration: BoxDecoration(
                              color: AppAppearance.colorFFFFF3E0,
                              borderRadius: BorderRadius.circular(
                                AppAppearance.radiusSmall,
                              ),
                            ),
                            child: const Text(
                              'Demonstração',
                              style: TextStyle(
                                fontSize: AppAppearance.fontSizeCaptionSmall,
                                fontWeight: AppAppearance.fontWeightExtraBold,
                                color: AppAppearance.colorFF9A4D00,
                              ),
                            ),
                          ),
                        if (place.group != PlaceGroup.generic)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppAppearance.spacing7,
                              vertical: AppAppearance.spacing2,
                            ),
                            decoration: BoxDecoration(
                              color: BrandColors.primary.withValues(
                                alpha: 0.10,
                              ),
                              borderRadius: BorderRadius.circular(
                                AppAppearance.radiusSmall,
                              ),
                            ),
                            child: Text(
                              switch (place.group) {
                                PlaceGroup.food => 'Cardápio',
                                PlaceGroup.pharmacy => 'Farmácia',
                                PlaceGroup.fuel => 'Posto',
                                PlaceGroup.hotel => 'Hotel',
                                PlaceGroup.generic => '',
                              },
                              style: const TextStyle(
                                fontSize: AppAppearance.fontSizeCaptionSmall,
                                fontWeight: AppAppearance.fontWeightExtraBold,
                                color: BrandColors.primary,
                              ),
                            ),
                          ),
                        if (place.meta?['deliveryEnabled'] is bool)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppAppearance.spacing7,
                              vertical: AppAppearance.spacing2,
                            ),
                            decoration: BoxDecoration(
                              color: place.meta!['deliveryEnabled'] == true
                                  ? AppAppearance.colorFFE8F5E9
                                  : BrandColors.surfaceLow,
                              borderRadius: BorderRadius.circular(
                                AppAppearance.radiusSmall,
                              ),
                            ),
                            child: Text(
                              place.meta!['deliveryEnabled'] == true
                                  ? 'Faz entrega'
                                  : 'Não faz entrega',
                              style: TextStyle(
                                fontSize: AppAppearance.fontSizeCaptionSmall,
                                fontWeight: AppAppearance.fontWeightBold,
                                color: place.meta!['deliveryEnabled'] == true
                                    ? AppAppearance.colorFF2E7D32
                                    : BrandColors.muted,
                              ),
                            ),
                          ),
                        if (place.distanceLabel.isNotEmpty ||
                            place.durationLabel.isNotEmpty)
                          PlaceDistanceTimeMetrics(
                            distanceLabel: place.distanceLabel,
                            durationLabel: place.durationLabel,
                            color: BrandColors.muted.withValues(alpha: 0.7),
                            fontSize: AppAppearance.fontSizeCaption,
                            iconSize: 14,
                            spacing: 8,
                          ),
                        if (place.openStatusLabel != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: AppAppearance.spacing7,
                              vertical: AppAppearance.spacing2,
                            ),
                            decoration: BoxDecoration(
                              color: place.openNow == true
                                  ? AppAppearance.colorFFE8F5E9
                                  : AppAppearance.colorFFFFEBEE,
                              borderRadius: BorderRadius.circular(
                                AppAppearance.radiusSmall,
                              ),
                            ),
                            child: Text(
                              place.openStatusLabel!,
                              style: TextStyle(
                                fontSize: AppAppearance.fontSizeCaptionSmall,
                                fontWeight: AppAppearance.fontWeightBold,
                                color: place.openNow == true
                                    ? AppAppearance.colorFF2E7D32
                                    : AppAppearance.colorFFC62828,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          // Indica que o toque abre a mini página do negócio
          const Padding(
            padding: EdgeInsets.only(left: AppAppearance.spacing8),
            child: Icon(
              Icons.chevron_right,
              color: BrandColors.muted,
              size: AppAppearance.layoutSize20,
            ),
          ),
        ],
      ),
    ),
  );

  Widget _businessCard() {
    final category = (place.meta?['category'] as String?)?.trim();
    final categoryLabel = category?.isNotEmpty == true
        ? category!
        : place.category.isNotEmpty
        ? place.category
        : 'Estabelecimento';
    final imageUrl = _profileImageUrl;
    final address = normalizeAddressText(
      place.secondaryText,
      includePlaceName: false,
    );
    return StoreListingCard(
      name: place.mainText ?? place.description,
      category: categoryLabel,
      address: address,
      imageUrl: imageUrl,
      deliveryEnabled: _deliveryEnabled,
      detailsLabel: _detailsLabel,
      imageAsset: storeListingImageAsset(
        place.mainText ?? place.description,
        identity: place.placeId,
      ),
      distanceLabel: place.distanceLabel,
      durationLabel: place.durationLabel,
      statusLabel: place.openStatusLabel,
      imageFallback: _PlaceIcon(types: place.types),
      detailsKey: const Key('address-autocomplete-place-details'),
      goThereKey: const Key('address-autocomplete-go-there'),
      onDetails: onTap,
      onGoThere: onGoThere,
    );
  }
}

class _LocateOnMap extends StatelessWidget {
  final VoidCallback onTap;
  const _LocateOnMap({required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: const Padding(
      padding: EdgeInsets.fromLTRB(
        AppAppearance.spacing0,
        AppAppearance.spacing14,
        AppAppearance.spacing0,
        AppAppearance.spacing16,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            height: 40,
            child: Icon(Icons.map_rounded, color: BrandColors.ink),
          ),
          SizedBox(width: AppAppearance.layoutSize12),
          Text(
            'Adicionar local no mapa',
            style: TextStyle(
              fontSize: AppAppearance.fontSizeBody,
              fontWeight: AppAppearance.fontWeightExtraBold,
              color: BrandColors.ink,
            ),
          ),
        ],
      ),
    ),
  );
}

class _PlaceIcon extends StatelessWidget {
  final List<String> types;
  const _PlaceIcon({required this.types});

  @override
  Widget build(BuildContext context) {
    final type = types.join(' ');
    final icon = type.contains('restaurant') || type.contains('food')
        ? Icons.restaurant_rounded
        : type.contains('pharmacy')
        ? Icons.local_pharmacy_rounded
        : type.contains('hospital') || type.contains('doctor')
        ? Icons.local_hospital_rounded
        : type.contains('dentist')
        ? Icons.medical_services_rounded
        : type.contains('pet')
        ? Icons.pets_rounded
        : type.contains('supermarket') || type.contains('grocery')
        ? Icons.shopping_cart_rounded
        : type.contains('bank')
        ? Icons.account_balance_rounded
        : type.contains('school')
        ? Icons.school_rounded
        : type.contains('gas_station')
        ? Icons.local_gas_station_rounded
        : type.contains('beauty') || type.contains('hair')
        ? Icons.face_retouching_natural_rounded
        : type.contains('gym') || type.contains('sports')
        ? Icons.fitness_center_rounded
        : type.contains('route') || type.contains('street_address')
        ? Icons.route_rounded
        : type.contains('establishment') || type.contains('point_of_interest')
        ? Icons.storefront_rounded
        : Icons.place_outlined;
    return Icon(
      icon,
      size: AppAppearance.layoutSize21,
      color: BrandColors.primary,
    );
  }
}

class _VehicleFare extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color color;

  const _VehicleFare({
    required this.icon,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, size: AppAppearance.layoutSize20, color: color),
      const SizedBox(width: AppAppearance.layoutSize4),
      Flexible(
        child: Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: AppAppearance.fontSizeBodyLarge,
            fontWeight: AppAppearance.fontWeightBlack,
            color: BrandColors.ink,
          ),
        ),
      ),
    ],
  );
}
