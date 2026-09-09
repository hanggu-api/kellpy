import 'dart:async';

import 'package:flutter/material.dart';

import '../services/maps_service.dart';

/// Campo de destino com resultados integrados ao fluxo da tela.
///
/// A busca observa o controller para funcionar tambem quando um atalho
/// preenche o campo programaticamente.
class AddressAutocompleteField extends StatefulWidget {
  final String label;
  final String? hint;
  final ValueChanged<PlaceLocation>? onPlaceSelected;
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
  String _lastQuery = '';
  List<PlacePrediction> _options = const [];

  @override
  void initState() {
    super.initState();
    _maps = MapsService(tokenProvider: widget.tokenProvider);
    _textCtrl = widget.controller ?? TextEditingController();
    _focusNode = FocusNode();
    _textCtrl.addListener(_onControllerChanged);
    if (_textCtrl.text.trim().length >= 3) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scheduleSearch(_textCtrl.text);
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
    _scheduleSearch(_textCtrl.text);
  }

  void _scheduleSearch(String query) {
    _debounce?.cancel();
    final normalized = query.trim().toLowerCase();
    if (normalized.length < 3) {
      if (mounted && (_options.isNotEmpty || _loading)) {
        setState(() {
          _options = const [];
          _loading = false;
        });
      }
      return;
    }
    if (normalized == _lastQuery && _options.isNotEmpty) return;
    if (mounted) setState(() => _loading = true);
    _debounce = Timer(const Duration(milliseconds: 250), () {
      _search(query, normalized);
    });
  }

  Future<void> _search(String query, String normalized) async {
    final seq = ++_querySeq;
    try {
      final results = await _maps.searchPlaces(
        query,
        language: 'pt-BR',
        biasLat: widget.biasLat,
        biasLng: widget.biasLng,
        radiusMeters: 50000,
      );
      if (!mounted || seq != _querySeq) return;
      setState(() {
        _lastQuery = normalized;
        _options = results.take(5).toList(growable: false);
        _loading = false;
      });
    } catch (_) {
      if (!mounted || seq != _querySeq) return;
      setState(() {
        _options = const [];
        _loading = false;
      });
    }
  }

  Future<void> _onSelected(PlacePrediction prediction) async {
    _focusNode.unfocus();
    setState(() {
      _resolving = true;
      _options = const [];
    });
    final details = await _maps.getPlaceDetails(prediction.placeId);
    if (!mounted) return;
    setState(() => _resolving = false);
    if (details != null) {
      _textCtrl.text = details.formattedAddress ?? prediction.description;
      widget.onPlaceSelected?.call(details);
    }
  }

  @override
  Widget build(BuildContext context) {
    final field = TextField(
      controller: _textCtrl,
      focusNode: _focusNode,
      autofocus: widget.autofocus,
      decoration: InputDecoration(
        labelText: widget.label,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        hintText: widget.hint,
        prefixIcon: const Icon(Icons.place_outlined),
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
        _scheduleSearch(_textCtrl.text);
      },
    );

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        field,
        if (_options.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 430),
            child: ListView.builder(
              padding: const EdgeInsets.only(top: 8),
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
                              const SizedBox(height: 4),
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
                                    color: const Color(0xFF168A55),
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
          )
        else if (_loading)
          const Padding(
            padding: EdgeInsets.all(20),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (_textCtrl.text.trim().length >= 3)
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(4, 18, 4, 10),
                child: Text(
                  'Nenhum lugar encontrado nesta regiao.',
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
            backgroundColor: Color(0xFFEAF0FF),
            child: Icon(Icons.map_rounded, color: Color(0xFF1455D9)),
          ),
          SizedBox(width: 12),
          Text(
            'Localizar no mapa',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: Color(0xFF1455D9),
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
        : type.contains('supermarket') || type.contains('grocery')
        ? Icons.shopping_cart_rounded
        : type.contains('bank')
        ? Icons.account_balance_rounded
        : type.contains('school')
        ? Icons.school_rounded
        : type.contains('gas_station')
        ? Icons.local_gas_station_rounded
        : type.contains('route') || type.contains('street_address')
        ? Icons.route_rounded
        : type.contains('establishment') || type.contains('point_of_interest')
        ? Icons.storefront_rounded
        : Icons.place_outlined;
    return CircleAvatar(
      radius: 20,
      backgroundColor: const Color(0xFFEAF0FF),
      child: Icon(icon, size: 21, color: const Color(0xFF1455D9)),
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
      Icon(icon, size: 15, color: color),
      const SizedBox(width: 3),
      Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          color: color,
        ),
      ),
    ],
  );
}
