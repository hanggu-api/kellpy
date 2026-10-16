import 'dart:async';

import 'package:flutter/material.dart';

import '../constants/api_config.dart';
import '../services/maps_service.dart';
import '../services/learning_service.dart';
import '../theme/brand_theme.dart';
import '../utils/address_format.dart';
import 'place_router.dart';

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
  late final TextEditingController _textCtrl;
  late final FocusNode _focusNode;

  Timer? _debounce;
  int _querySeq = 0;
  bool _loading = false;
  bool _resolving = false;
  bool _suppressSearchOnTextChange = false;
  bool _selectionLocked = false;
  String? _selectedText;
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

  // Informações NLP vindas do backend
  String? _nlpKind;
  String? _nlpCategory;
  bool _nlpOpenNow = false;
  double _nlpConfidence = 0.0;
  String? _nlpCorrectedQuery;
  String? _nlpNotice;

  @override
  void initState() {
    super.initState();
    _maps = MapsService(tokenProvider: widget.tokenProvider);
    _textCtrl = widget.controller ?? TextEditingController();
    _focusNode = FocusNode();
    _textCtrl.addListener(_onControllerChanged);
    if (_textCtrl.text.trim().length >= 3) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scheduleAnalysis(_textCtrl.text);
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
    super.dispose();
  }

  void _onControllerChanged() {
    widget.onChanged?.call(_textCtrl.text);
    if (_suppressSearchOnTextChange) return;
    if (_selectionLocked) {
      if (_textCtrl.text == _selectedText) return;
      _selectionLocked = false;
      _selectedText = null;
    }
    _scheduleAnalysis(_textCtrl.text);
  }

  void _scheduleAnalysis(String query) {
    if (_selectionLocked) return;
    _debounce?.cancel();
    final normalized = query.trim().toLowerCase();
    if (normalized == _lastQuery &&
        (_options.isNotEmpty || _places.isNotEmpty || _products.isNotEmpty)) {
      return;
    }

    _querySeq++;
    if (normalized.length < 3) {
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
          _loading = false;
        });
      }
      return;
    }

    _hasMorePlaces = false;
    _loadingMorePlaces = false;
    _nextPlaceOffset = 0;
    if (mounted) setState(() => _loading = true);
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

    try {
      final allResults = await _maps.searchPlaces(
        query,
        language: 'pt-BR',
        biasLat: widget.biasLat,
        biasLng: widget.biasLng,
        radiusMeters: MapsService.defaultSearchRadiusMeters,
        placeOffset: 0,
      );
      if (!mounted || seq != _querySeq || _selectionLocked) return;

      // Classifica pelo campo `kind` retornado pelo backend
      List<PlacePrediction> addresses = allResults
          .where((p) => p.kind == PlacePredictionKind.address)
          .take(5)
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
      setState(() {
        _lastQuery = normalized;
        _options = addresses;
        _places = placesFallback;
        _nextPlaceOffset = _maps.lastPlaceOffset + _maps.lastPlaceCount;
        _hasMorePlaces = _maps.lastHasMorePlaces;
        _loadingMorePlaces = false;
        _products = prods;
        _nlpKind = nlp?['kind'] as String?;
        _nlpCategory = nlp?['category'] as String?;
        _nlpOpenNow = nlp?['openNow'] as bool? ?? false;
        _nlpConfidence = (nlp?['confidence'] as num?)?.toDouble() ?? 0.0;
        _nlpCorrectedQuery = nlp?['correctedQuery'] as String?;
        _nlpNotice = nlp?['notice'] as String?;
        _loading = false;
      });
    } catch (_) {
      if (!mounted || seq != _querySeq || _selectionLocked) return;
      setState(() {
        _options = const [];
        _places = const [];
        _nextPlaceOffset = 0;
        _hasMorePlaces = false;
        _loadingMorePlaces = false;
        _products = const [];
        _loading = false;
      });
    }
  }

  Future<void> _loadMorePlaces() async {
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
    _debounce?.cancel();
    _querySeq++;
    _selectionLocked = true;
    _selectedText = prediction.description;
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
    setState(() => _resolving = false);
    if (details != null) {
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
      widget.onPlaceSelected?.call(details);
    }
  }

  /// Ao selecionar estabelecimento/produto: abre a página do grupo
  /// (Parte 2: comida → Cardápio, farmácia → Farmácia, posto → Posto,
  /// hotel → Hotel, resto → PlacePage). Mesmo layout por grupo,
  /// mudando só o banco. Se não houver coordenadas, ignora o toque.
  void _onPlaceOrProductSelected(PlacePrediction place) {
    final lat = (place.meta?['lat'] as num?)?.toDouble();
    final lng = (place.meta?['lng'] as num?)?.toDouble();
    if (lat == null || lng == null) return;

    _focusNode.unfocus();
    Navigator.of(context).push(
      placeGroupRoute(
        prediction: place,
        tokenProvider: widget.tokenProvider,
        onRideHere: (selected, rideLat, rideLng) {
          Navigator.pop(context); // fecha a página do grupo
          _selectAsDestination(selected, rideLat, rideLng);
        },
      ),
    );
  }

  void _selectAsDestination(PlacePrediction place, double lat, double lng) {
    final name = place.mainText ?? '';
    final address = place.description;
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
      PlaceLocation(lat: lat, lng: lng, formattedAddress: formatted),
    );
  }

  String _categoryToLabel(String cat) => switch (cat.toLowerCase()) {
    'dentist' => 'DENTISTAS PRÓXIMOS',
    'hospital' => 'HOSPITAIS E PRONTO-SOCORROS',
    'doctor' => 'MÉDICOS E CLÍNICAS',
    'pharmacy' => 'FARMÁCIAS',
    'restaurant' => 'RESTAURANTES',
    'food' => 'RESTAURANTES E LANCHONETES',
    'pet_store' => 'PET SHOPS',
    'beauty_salon' => 'SALÕES DE BELEZA',
    'gym' => 'ACADEMIAS',
    'supermarket' => 'SUPERMERCADOS',
    'school' => 'ESCOLAS E CURSOS',
    'bank' => 'BANCOS E CAIXAS',
    _ => 'ESTABELECIMENTOS PRÓXIMOS',
  };

  @override
  Widget build(BuildContext context) {
    final prefixIconData = switch (_nlpKind) {
      'place' => Icons.storefront_rounded,
      'product' => Icons.shopping_bag_rounded,
      'service' => Icons.handyman_rounded,
      _ => Icons.place_outlined,
    };
    final prefixIconColor = switch (_nlpKind) {
      'place' => const Color(0xFF1565C0),
      'product' => const Color(0xFFE65100),
      'service' => BrandColors.ink,
      _ => BrandColors.primary,
    };

    final field = TextField(
      controller: _textCtrl,
      focusNode: _focusNode,
      autofocus: widget.autofocus,
      decoration: InputDecoration(
        labelText: widget.label,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        hintText: widget.hint ?? 'O que deseja ou para onde vai?',
        prefixIcon: Icon(prefixIconData, color: prefixIconColor),
        suffixIcon: _resolving || _loading
            ? const SizedBox(
                width: 20,
                height: 20,
                child: Padding(
                  padding: EdgeInsets.all(10),
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            : widget.suffixIcon,
      ),
      onTap: () {
        widget.onTap?.call();
        _scheduleAnalysis(_textCtrl.text);
      },
    );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        field,

        // ── Chip de IA: mostra intenção detectada pelo Cloudflare AI ──
        if (_nlpKind != null &&
            _nlpKind != 'address' &&
            _nlpCategory != null &&
            _nlpCategory!.isNotEmpty &&
            !_loading) ...[
          const SizedBox(height: 8),
          _AiIntentChip(
            kind: _nlpKind!,
            category: _nlpCategory!,
            openNow: _nlpOpenNow,
            confidence: _nlpConfidence,
            correctedQuery: _nlpCorrectedQuery,
          ),
        ],

        // Aviso quando IA não está disponível
        if (_nlpNotice != null && _nlpNotice!.isNotEmpty) ...[
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Text(
              _nlpNotice!,
              style: const TextStyle(fontSize: 12, color: Colors.orange),
            ),
          ),
        ],

        // ── Seção: Estabelecimentos (kind=place) ──
        if (_places.isNotEmpty) ...[
          _SectionHeader(
            icon: Icons.storefront_rounded,
            label: _nlpCategory != null && _nlpCategory!.isNotEmpty
                ? _categoryToLabel(_nlpCategory!)
                : 'ESTABELECIMENTOS PRÓXIMOS',
            color: const Color(0xFF1565C0),
          ),
          _ResultList(
            items: _places,
            borderColor: const Color(0xFFBBDEFB),
            onTap: _onPlaceOrProductSelected,
            onScrollNearEnd: _loadMorePlaces,
          ),
          if (_loadingMorePlaces)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
            )
          else if (_hasMorePlaces)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
              child: Text(
                'Role para carregar mais estabelecimentos',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: BrandColors.muted,
                ),
              ),
            ),
          const SizedBox(height: 8),
        ],

        // ── Seção: Produtos e Serviços (kind=product|service) ──
        if (_products.isNotEmpty) ...[
          _SectionHeader(
            icon: Icons.shopping_bag_outlined,
            label: 'PRODUTOS E SERVIÇOS',
            color: const Color(0xFFE65100),
          ),
          _ResultList(
            items: _products,
            borderColor: const Color(0xFFFFCCBC),
            onTap: _onPlaceOrProductSelected,
          ),
          const SizedBox(height: 8),
        ],

        // ── Seção: Endereços (kind=address) ──
        if (_options.isNotEmpty) ...[
          const Padding(
            padding: EdgeInsets.fromLTRB(4, 14, 4, 6),
            child: Text(
              'DESTINOS SUGERIDOS',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.0,
                color: BrandColors.muted,
              ),
            ),
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 430),
            child: ListView.builder(
              padding: EdgeInsets.zero,
              shrinkWrap: true,
              itemCount: _options.length + 1,
              itemBuilder: (context, index) {
                if (index == _options.length) {
                  return _LocateOnMap(onTap: widget.onLocateOnMap);
                }
                final option = _options[index];
                return InkWell(
                  onTap: () => _onSelected(option),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 9),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _PlaceIcon(types: option.types),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                option.mainText ?? option.description,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF20232B),
                                ),
                              ),
                              if (option.secondaryText != null)
                                Text(
                                  option.secondaryText!,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 12,
                                    height: 1.35,
                                    color: Colors.blueGrey,
                                  ),
                                ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  if (option.metaLabel.isNotEmpty)
                                    Expanded(
                                      child: Text(
                                        option.metaLabel,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: Colors.blueGrey,
                                        ),
                                      ),
                                    ),
                                  _VehicleFare(
                                    icon: Icons.directions_car_filled_rounded,
                                    label: option.fareLabel(motorcycle: false),
                                    color: const Color(0xFFE97917),
                                  ),
                                  const SizedBox(width: 8),
                                  _VehicleFare(
                                    icon: Icons.two_wheeler_rounded,
                                    label: option.fareLabel(motorcycle: true),
                                    color: BrandColors.success,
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
              },
            ),
          ),
        ] else if (_loading)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (_textCtrl.text.trim().length >= 3 &&
            _places.isEmpty &&
            _products.isEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 18, 4, 10),
                child: Text(
                  'Nenhum lugar encontrado nesta região.',
                  style: TextStyle(fontSize: 13, color: Colors.blueGrey),
                ),
              ),
              _LocateOnMap(onTap: widget.onLocateOnMap),
            ],
          ),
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
              padding: const EdgeInsets.only(top: 4, left: 12),
              child: Text(
                state.errorText!,
                style: const TextStyle(color: Colors.red, fontSize: 12),
              ),
            ),
        ],
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Widgets auxiliares
// ─────────────────────────────────────────────────────────────────────────────

/// Chip que exibe a intenção reconhecida pela IA do backend.
class _AiIntentChip extends StatelessWidget {
  final String kind;
  final String category;
  final bool openNow;
  final double confidence;
  final String? correctedQuery;

  const _AiIntentChip({
    required this.kind,
    required this.category,
    required this.openNow,
    required this.confidence,
    this.correctedQuery,
  });

  IconData get _icon => switch (kind) {
    'place' => Icons.storefront_rounded,
    'product' => Icons.shopping_bag_rounded,
    'service' => Icons.handyman_rounded,
    _ => Icons.auto_awesome,
  };

  Color get _color => switch (kind) {
    'place' => const Color(0xFF1565C0),
    'product' => const Color(0xFFE65100),
    'service' => Colors.white,
    _ => Colors.white,
  };

  @override
  Widget build(BuildContext context) {
    final foregroundColor = kind == 'place' || kind == 'product'
        ? Colors.white
        : BrandColors.ink;
    final label = correctedQuery != null && correctedQuery!.isNotEmpty
        ? 'IA: $correctedQuery'
        : 'IA: $category';
    return Row(
      children: [
        Chip(
          avatar: Icon(_icon, size: 16, color: foregroundColor),
          label: Text(
            label,
            style: TextStyle(
              color: foregroundColor,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          backgroundColor: _color,
          side: BorderSide(color: BrandColors.inputBorder),
          padding: const EdgeInsets.symmetric(horizontal: 6),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        if (openNow) ...[
          const SizedBox(width: 8),
          const Chip(
            avatar: Icon(
              Icons.check_circle,
              size: 14,
              color: Color(0xFF2E7D32),
            ),
            label: Text(
              'Abertos agora',
              style: TextStyle(
                color: Color(0xFF2E7D32),
                fontSize: 11,
                fontWeight: FontWeight.w700,
              ),
            ),
            backgroundColor: Color(0xFFE8F5E9),
            padding: EdgeInsets.symmetric(horizontal: 4),
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
        ],
      ],
    );
  }
}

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
    padding: const EdgeInsets.fromLTRB(4, 16, 4, 8),
    child: Row(
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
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
  final Future<void> Function()? onScrollNearEnd;

  const _ResultList({
    required this.items,
    required this.borderColor,
    required this.onTap,
    this.onScrollNearEnd,
  });

  @override
  Widget build(BuildContext context) {
    final resultList = ListView.separated(
      padding: EdgeInsets.zero,
      shrinkWrap: true,
      physics: onScrollNearEnd == null
          ? const NeverScrollableScrollPhysics()
          : null,
      itemCount: items.length,
      separatorBuilder: (_, _) => const Divider(height: 1, indent: 56),
      itemBuilder: (context, i) =>
          _PlaceCard(place: items[i], onTap: () => onTap(items[i])),
    );
    final results = onScrollNearEnd == null
        ? resultList
        : ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 430),
            child: NotificationListener<ScrollNotification>(
              onNotification: (notification) {
                if ((notification is ScrollUpdateNotification ||
                        notification is ScrollEndNotification) &&
                    notification.metrics.axis == Axis.vertical &&
                    notification.metrics.extentAfter <= 300) {
                  unawaited(onScrollNearEnd?.call());
                }
                return false;
              },
              child: resultList,
            ),
          );

    return ClipRRect(
      borderRadius: BorderRadius.circular(14),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          border: Border.all(color: borderColor),
          borderRadius: BorderRadius.circular(14),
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

  const _PlaceCard({required this.place, required this.onTap});

  String? get _profileImageUrl {
    const smilleFoodsId = '3bbfe186-65f1-4a6a-bd2a-a0498825171a';
    final name = place.mainText?.trim().toLowerCase();
    if (place.placeId != 'catalog:place:$smilleFoodsId' &&
        name != 'restaurante smille foods' &&
        name != 'smille foods') {
      return null;
    }
    return '${ApiConfig.edgeApiBaseUrl}/geo/places/menu/photo/smille_foods_profile.png';
  }

  Widget _buildAvatar() {
    final imageUrl = _profileImageUrl;
    if (imageUrl == null) return _PlaceIcon(types: place.types);
    return ClipOval(
      child: Image.network(
        imageUrl,
        width: 40,
        height: 40,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => _PlaceIcon(types: place.types),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: BrandColors.surfaceLow,
            child: _buildAvatar(),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  place.mainText ?? place.description,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF1A1A2E),
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  place.secondaryText ?? place.description,
                  style: TextStyle(fontSize: 13, color: BrandColors.muted),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (place.distanceLabel.isNotEmpty ||
                    place.openStatusLabel != null ||
                    place.group != PlaceGroup.generic)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (place.group != PlaceGroup.generic)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: BrandColors.primary.withValues(
                                alpha: 0.10,
                              ),
                              borderRadius: BorderRadius.circular(10),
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
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: BrandColors.primary,
                              ),
                            ),
                          ),
                        if (place.distanceLabel.isNotEmpty) ...[
                          Icon(
                            Icons.near_me,
                            size: 12,
                            color: BrandColors.muted.withValues(alpha: 0.7),
                          ),
                          const SizedBox(width: 3),
                          Text(
                            place.distanceLabel,
                            style: TextStyle(
                              fontSize: 12,
                              color: BrandColors.muted.withValues(alpha: 0.7),
                            ),
                          ),
                          const SizedBox(width: 8),
                        ],
                        if (place.openStatusLabel != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: place.openNow == true
                                  ? const Color(0xFFE8F5E9)
                                  : const Color(0xFFFFEBEE),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              place.openStatusLabel!,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: place.openNow == true
                                    ? const Color(0xFF2E7D32)
                                    : const Color(0xFFC62828),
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
            padding: EdgeInsets.only(left: 8),
            child: Icon(Icons.chevron_right, color: Colors.blueGrey, size: 20),
          ),
        ],
      ),
    ),
  );
}

class _LocateOnMap extends StatelessWidget {
  final VoidCallback? onTap;
  const _LocateOnMap({this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: const Padding(
      padding: EdgeInsets.fromLTRB(0, 14, 0, 16),
      child: Row(
        children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: Colors.white,
            child: Icon(Icons.map_rounded, color: BrandColors.ink),
          ),
          SizedBox(width: 12),
          Text(
            'Localizar no mapa',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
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
    return Icon(icon, size: 21, color: BrandColors.primary);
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
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.10),
      borderRadius: BorderRadius.circular(8),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 19, color: color),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w900,
            color: color,
          ),
        ),
      ],
    ),
  );
}
