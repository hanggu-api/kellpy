import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../models/store_link_request.dart';
import '../services/store_service.dart';
import '../theme/app_appearance.dart';

Future<StoreLinkRequest?> showMerchantOnboardingSheet(
  BuildContext context, {
  required StoreService service,
}) {
  return showModalBottomSheet<StoreLinkRequest>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => FractionallySizedBox(
      heightFactor: 0.94,
      child: MerchantOnboardingSheet(service: service),
    ),
  );
}

class MerchantOnboardingSheet extends StatefulWidget {
  const MerchantOnboardingSheet({super.key, required this.service});

  final StoreService service;

  @override
  State<MerchantOnboardingSheet> createState() =>
      _MerchantOnboardingSheetState();
}

class _MerchantOnboardingSheetState extends State<MerchantOnboardingSheet> {
  final _addressController = TextEditingController();
  final _nameController = TextEditingController();
  final _phoneController = TextEditingController();
  final _categorySearchController = TextEditingController();
  final _professionSearchController = TextEditingController();
  final _sessionToken = const Uuid().v4();

  Timer? _searchTimer;
  Timer? _professionSearchTimer;
  List<Map<String, dynamic>> _suggestions = [];
  List<Map<String, dynamic>> _categories = [];
  List<Map<String, dynamic>> _matches = [];
  List<Map<String, dynamic>> _professionSuggestions = [];
  final List<Map<String, dynamic>> _selectedProfessions = [];
  Map<String, dynamic>? _place;
  Map<String, dynamic>? _selectedMatch;
  String? _confirmedAddress;
  Map<String, dynamic>? _category;
  Set<String> _selectedCapabilities = {};
  final Map<String, Object?> _answers = {};
  int _phase = 0;
  int _searchRevision = 0;
  bool _loadingCatalog = true;
  bool _loadingPlaces = false;
  bool _loadingPlace = false;
  bool _submitting = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadCatalog();
  }

  @override
  void dispose() {
    _searchTimer?.cancel();
    _professionSearchTimer?.cancel();
    _addressController.dispose();
    _nameController.dispose();
    _phoneController.dispose();
    _categorySearchController.dispose();
    _professionSearchController.dispose();
    super.dispose();
  }

  Future<void> _loadCatalog() async {
    try {
      final categories = await widget.service.getStoreOnboardingCatalog();
      if (!mounted) return;
      setState(() {
        _categories = categories;
        _loadingCatalog = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingCatalog = false;
        _error = _errorMessage(error, 'Não foi possível carregar os ramos.');
      });
    }
  }

  void _searchPlaces(String value) {
    _searchTimer?.cancel();
    final revision = ++_searchRevision;
    if (value.trim().length < 3) {
      setState(() {
        _suggestions = [];
        _loadingPlaces = false;
      });
      return;
    }
    _searchTimer = Timer(const Duration(milliseconds: 400), () async {
      setState(() {
        _loadingPlaces = true;
        _error = null;
      });
      try {
        final suggestions = await widget.service.suggestStoreOnboardingPlaces(
          query: value,
          sessionToken: _sessionToken,
        );
        if (!mounted || revision != _searchRevision) return;
        setState(() {
          _suggestions = suggestions;
          _loadingPlaces = false;
        });
      } catch (error) {
        if (!mounted || revision != _searchRevision) return;
        setState(() {
          _suggestions = [];
          _loadingPlaces = false;
          _error = _errorMessage(error, 'Não foi possível buscar o endereço.');
        });
      }
    });
  }

  void _handleAddressChange(String value) {
    if (_place != null && value.trim() != _confirmedAddress) {
      setState(() {
        _place = null;
        _matches = [];
        _selectedMatch = null;
        _confirmedAddress = null;
      });
    }
    _searchPlaces(value);
  }

  Future<void> _selectPlace(Map<String, dynamic> suggestion) async {
    final mapboxPlaceId = suggestion['mapboxPlaceId'];
    if (mapboxPlaceId is! String || mapboxPlaceId.isEmpty) return;
    setState(() {
      _loadingPlace = true;
      _error = null;
      _suggestions = [];
      _selectedMatch = null;
    });
    try {
      final result = await widget.service.retrieveStoreOnboardingPlace(
        mapboxPlaceId: mapboxPlaceId,
        sessionToken: _sessionToken,
      );
      final place = result['place']! as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _place = place;
        _matches = result['matches']! as List<Map<String, dynamic>>;
        _confirmedAddress = _string(place, 'address');
        _addressController.text = _confirmedAddress!;
        _nameController.text = _string(place, 'name');
        _loadingPlace = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loadingPlace = false;
        _error = _errorMessage(error, 'Não foi possível confirmar o endereço.');
      });
    }
  }

  void _selectMatch(Map<String, dynamic>? match) {
    setState(() {
      _selectedMatch = match;
      if (match != null) {
        _nameController.text = _string(match, 'name');
        _confirmedAddress = _string(match, 'address');
        _addressController.text = _confirmedAddress!;
      } else if (_place != null) {
        _nameController.text = _string(_place!, 'name');
        _confirmedAddress = _string(_place!, 'address');
        _addressController.text = _confirmedAddress!;
      }
    });
  }

  void _selectCategory(Map<String, dynamic> category) {
    setState(() {
      _category = category;
      _categorySearchController.text = _string(category, 'name');
      _selectedCapabilities = _string(category, 'id') == 'service_professional'
          ? {'quotes'}
          : {};
      _answers.clear();
      _selectedProfessions.clear();
      _professionSuggestions = [];
      _professionSearchController.clear();
      _error = null;
    });
  }

  void _searchProfessions(String value) {
    _professionSearchTimer?.cancel();
    if (value.trim().length < 2 || _selectedProfessions.length >= 5) {
      setState(() => _professionSuggestions = []);
      return;
    }
    _professionSearchTimer = Timer(const Duration(milliseconds: 250), () async {
      try {
        final suggestions = await widget.service.searchServiceProfessions(
          value,
          provider: true,
        );
        if (!mounted) return;
        setState(() {
          final selectedCodes = _selectedProfessions
              .map((item) => item['code'])
              .toSet();
          _professionSuggestions = suggestions
              .where((item) => !selectedCodes.contains(item['code']))
              .toList(growable: false);
        });
      } catch (error) {
        if (!mounted) return;
        setState(() {
          _professionSuggestions = [];
          _error = _errorMessage(
            error,
            'Não foi possível buscar as profissões.',
          );
        });
      }
    });
  }

  void _addProfession(Map<String, dynamic> profession) {
    if (_selectedProfessions.length >= 5) return;
    setState(() {
      _selectedProfessions.add(profession);
      _professionSuggestions = [];
      _professionSearchController.clear();
      _error = null;
    });
  }

  bool _questionIsRequired(Map<String, dynamic> question) {
    final capability = question['capability'];
    final capabilities = _stringList(question['capabilities']);
    if (capabilities.isNotEmpty) {
      return question['required'] == true &&
          capabilities.any(_selectedCapabilities.contains);
    }
    return question['required'] == true &&
        (capability is! String || _selectedCapabilities.contains(capability));
  }

  Map<String, Object?>? _validatedProfile() {
    final template = _map(_category?['template']);
    final questions = _mapList(template?['questions']);
    final profile = <String, Object?>{};
    for (final question in questions) {
      final key = question['key'];
      final type = question['type'];
      if (key is! String || type is! String) continue;
      final required = _questionIsRequired(question);
      final value = _answers[key];
      if (value == null || value == '') {
        if (required) {
          _error = 'Responda: ${_string(question, 'label')}';
          return null;
        }
        continue;
      }
      if (type == 'number') {
        final number = value is num ? value : num.tryParse('$value');
        final minimum = question['min'] as num?;
        final maximum = question['max'] as num?;
        if (number == null ||
            (minimum != null && number < minimum) ||
            (maximum != null && number > maximum)) {
          _error =
              'Confira o valor informado em "${_string(question, 'label')}".';
          return null;
        }
        profile[key] = number;
      } else if (type == 'text') {
        if (value is! String || value.trim().length > 500) {
          _error = 'Confira a resposta em "${_string(question, 'label')}".';
          return null;
        }
        profile[key] = value.trim();
      } else {
        profile[key] = value;
      }
    }
    if (_selectedCapabilities.contains('emergency') &&
        profile.containsKey('emergency_available') &&
        profile['emergency_available'] != true) {
      _error = 'Confirme que aceita chamados urgentes para ativar essa opção.';
      return null;
    }
    final attendanceModes = profile['attendance_modes'];
    if (_selectedCapabilities.contains('at_home') &&
        attendanceModes is List &&
        !attendanceModes.any(
          (mode) => mode == 'at_home' || mode == 'at_customer',
        )) {
      _error =
          'Inclua atendimento no endereço do cliente nas formas de atendimento.';
      return null;
    }
    return profile;
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final name = _nameController.text.trim();
    final address = _addressController.text.trim();
    final phone = _phoneController.text.trim();
    final category = _category;
    final place = _place;
    if (place == null ||
        name.length < 2 ||
        name.length > 120 ||
        address.length < 5 ||
        address.length > 240 ||
        phone.replaceAll(RegExp(r'\D'), '').length < 8 ||
        phone.replaceAll(RegExp(r'\D'), '').length > 20 ||
        category == null ||
        (category['id'] == 'service_professional' &&
            !_selectedCapabilities.contains('quotes')) ||
        (category['id'] == 'service_professional' &&
            _selectedProfessions.isEmpty) ||
        _selectedCapabilities.isEmpty) {
      setState(() {
        _error = category == null
            ? 'Escolha o tipo do seu negócio.'
            : category['id'] == 'service_professional' &&
                  !_selectedCapabilities.contains('quotes')
            ? 'Ative o recebimento de pedidos de orçamento.'
            : category['id'] == 'service_professional' &&
                  _selectedProfessions.isEmpty
            ? 'Escolha pelo menos uma profissão.'
            : _selectedCapabilities.isEmpty
            ? 'Selecione pelo menos uma forma de atendimento.'
            : 'Confira nome, endereço e telefone do estabelecimento.';
      });
      return;
    }
    final profile = _validatedProfile();
    if (profile == null) {
      setState(() {});
      return;
    }
    final mapboxPlaceId = place['mapboxPlaceId'];
    final latitude = place['latitude'];
    final longitude = place['longitude'];
    final categoryId = category['id'];
    if (mapboxPlaceId is! String ||
        latitude is! num ||
        longitude is! num ||
        categoryId is! String) {
      setState(() => _error = 'Os dados do endereço ou ramo estão inválidos.');
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final result = await widget.service.submitManagedStoreOnboarding(
        storeName: name,
        storeAddress: address,
        storePhone: phone,
        mapboxPlaceId: mapboxPlaceId,
        latitude: latitude.toDouble(),
        longitude: longitude.toDouble(),
        businessCategoryId: categoryId,
        capabilities: _selectedCapabilities.toList(growable: false),
        businessProfile: profile,
        professionCodes: _selectedProfessions
            .map((profession) => _string(profession, 'code'))
            .toList(growable: false),
        sourcePlaceId: _selectedMatch == null
            ? null
            : _string(_selectedMatch!, 'placeId'),
        placeCity: _optionalString(place['city']),
        placeState: _optionalString(place['state']),
        placeNeighborhood: _optionalString(place['neighborhood']),
        placePostcode: _optionalString(place['postcode']),
        placeCategory: _optionalString(place['category']),
      );
      if (mounted) Navigator.of(context).pop(result);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _errorMessage(error, 'Não foi possível enviar o cadastro.');
      });
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _errorMessage(Object error, String fallback) {
    if (error is StoreApiException) return error.message;
    return '$fallback $error';
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final colorScheme = Theme.of(context).colorScheme;
    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppAppearance.spacing20,
        AppAppearance.spacing12,
        AppAppearance.spacing20,
        AppAppearance.spacing16 + bottomInset,
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  _phase == 0
                      ? 'Cadastre seu estabelecimento'
                      : 'Sobre o negócio',
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeTitleLarge,
                    fontWeight: AppAppearance.fontWeightBold,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Fechar',
                onPressed: _submitting
                    ? null
                    : () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              _phase == 0
                  ? '1 de 2 · Primeiro, localize o endereço.'
                  : '2 de 2 · Vamos configurar o atendimento.',
              style: TextStyle(color: colorScheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: AppAppearance.spacing12),
          Expanded(
            child: SingleChildScrollView(
              child: _phase == 0 ? _buildAddressStep() : _buildBusinessStep(),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: AppAppearance.spacing8),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(_error!, style: TextStyle(color: colorScheme.error)),
            ),
          ],
          const SizedBox(height: AppAppearance.spacing12),
          Row(
            children: [
              if (_phase == 1) ...[
                Expanded(
                  child: OutlinedButton(
                    onPressed: _submitting
                        ? null
                        : () => setState(() {
                            _phase = 0;
                            _error = null;
                          }),
                    child: const Text('Voltar'),
                  ),
                ),
                const SizedBox(width: AppAppearance.spacing12),
              ],
              Expanded(
                flex: 2,
                child: FilledButton(
                  onPressed: _submitting || _loadingPlace || _loadingCatalog
                      ? null
                      : _phase == 0
                      ? (_place == null
                            ? null
                            : () => setState(() {
                                _phase = 1;
                                _error = null;
                              }))
                      : _submit,
                  style: AppAppearance.filledButtonStyle(
                    minimumSize: const Size.fromHeight(52),
                  ),
                  child: _submitting
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(_phase == 0 ? 'Continuar' : 'Enviar para análise'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAddressStep() {
    final colorScheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Digite o endereço da loja ou do local onde você atende. '
          'Depois, confirme se encontramos o estabelecimento certo.',
        ),
        const SizedBox(height: AppAppearance.spacing16),
        TextField(
          controller: _addressController,
          textCapitalization: TextCapitalization.words,
          decoration: InputDecoration(
            labelText: 'Endereço ou nome do estabelecimento',
            hintText: 'Ex.: Avenida Central, 120',
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.location_on_outlined),
            suffixIcon: _loadingPlaces
                ? const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  )
                : null,
          ),
          onChanged: _handleAddressChange,
        ),
        if (_suggestions.isNotEmpty) ...[
          const SizedBox(height: AppAppearance.spacing8),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final suggestion in _suggestions)
                  ListTile(
                    leading: const Icon(Icons.place_outlined),
                    title: Text(_string(suggestion, 'name')),
                    subtitle: Text(_string(suggestion, 'address')),
                    onTap: _loadingPlace
                        ? null
                        : () => _selectPlace(suggestion),
                  ),
              ],
            ),
          ),
        ],
        if (_loadingPlace) ...[
          const SizedBox(height: AppAppearance.spacing16),
          const Center(child: CircularProgressIndicator()),
        ],
        if (_place != null && !_loadingPlace) ...[
          const SizedBox(height: AppAppearance.spacing16),
          Text(
            'Endereço confirmado',
            style: TextStyle(
              color: colorScheme.primary,
              fontWeight: AppAppearance.fontWeightBold,
            ),
          ),
          if (_matches.isNotEmpty) ...[
            const SizedBox(height: AppAppearance.spacing8),
            const Text(
              'Encontramos locais próximos. Selecione o seu para reaproveitar '
              'os dados existentes, ou continue sem vínculo.',
            ),
            const SizedBox(height: AppAppearance.spacing8),
            for (final match in _matches) _buildPlaceMatch(match),
            Align(
              alignment: Alignment.centerLeft,
              child: ChoiceChip(
                label: const Text('Não é nenhum desses; começar do zero'),
                selected: _selectedMatch == null,
                onSelected: (_) => _selectMatch(null),
              ),
            ),
          ] else
            const Padding(
              padding: EdgeInsets.only(top: AppAppearance.spacing8),
              child: Text(
                'Não encontramos um estabelecimento próximo no sistema. '
                'Você poderá cadastrar os dados do zero.',
              ),
            ),
        ],
      ],
    );
  }

  Widget _buildPlaceMatch(Map<String, dynamic> match) {
    final alreadyManaged =
        match['alreadyManaged'] == true || match['alreadyManaged'] == 1;
    final selected = _selectedMatch?['placeId'] == match['placeId'];
    return Card(
      child: ListTile(
        leading: Icon(
          selected ? Icons.radio_button_checked : Icons.storefront_outlined,
        ),
        title: Text(_string(match, 'name')),
        subtitle: Text(
          [
            _string(match, 'address'),
            if (alreadyManaged) 'Já possui um comerciante vinculado',
          ].where((part) => part.isNotEmpty).join('\n'),
        ),
        isThreeLine: alreadyManaged,
        enabled: !alreadyManaged,
        onTap: alreadyManaged ? null : () => _selectMatch(match),
        trailing: selected ? const Icon(Icons.check_circle_outline) : null,
      ),
    );
  }

  Widget _buildBusinessStep() {
    final filteredCategories = _categories
        .where((category) {
          final query = _normalizeSearch(_categorySearchController.text.trim());
          if (query.isEmpty) return false;
          final searchable = _normalizeSearch(
            '${_string(category, 'name')} ${_string(category, 'groupName')} '
            '${_string(category, 'searchTerms')}',
          );
          return searchable.contains(query);
        })
        .toList(growable: false);
    final template = _map(_category?['template']);
    final allowedCapabilities = _stringList(template?['capabilities']);
    final questions = _mapList(template?['questions']);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Confirme os dados e escolha o que sua empresa oferece. '
          'A equipe aprovará o cadastro antes de liberar o painel.',
        ),
        const SizedBox(height: AppAppearance.spacing16),
        TextField(
          controller: _nameController,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'Nome do estabelecimento',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: AppAppearance.spacing12),
        TextField(
          controller: _addressController,
          readOnly: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Endereço',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: AppAppearance.spacing12),
        TextField(
          controller: _phoneController,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(
            labelText: 'Telefone com DDD',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: AppAppearance.spacing16),
        TextField(
          controller: _categorySearchController,
          readOnly: _category != null,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: 'Qual é o ramo do negócio?',
            hintText: 'Ex.: restaurante, salão, pedreiro',
            border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.search),
            suffixIcon: _category == null
                ? null
                : IconButton(
                    tooltip: 'Trocar ramo',
                    onPressed: () {
                      setState(() {
                        _category = null;
                        _selectedCapabilities = {};
                        _answers.clear();
                      });
                    },
                    icon: const Icon(Icons.close),
                  ),
          ),
          onChanged: (_) => setState(() {}),
        ),
        if (_category == null && filteredCategories.isNotEmpty)
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final category in filteredCategories.take(8))
                  ListTile(
                    title: Text(_string(category, 'name')),
                    subtitle: Text(_string(category, 'groupName')),
                    onTap: () => _selectCategory(category),
                  ),
              ],
            ),
          ),
        if (_category != null) ...[
          if (_string(_category!, 'id') == 'service_professional') ...[
            const SizedBox(height: AppAppearance.spacing16),
            Text(
              'Quais serviços você presta? Escolha até 5 profissões.',
              style: const TextStyle(fontWeight: AppAppearance.fontWeightBold),
            ),
            Wrap(
              spacing: AppAppearance.spacing8,
              children: [
                for (final profession in _selectedProfessions)
                  InputChip(
                    label: Text(_string(profession, 'title')),
                    onDeleted: () =>
                        setState(() => _selectedProfessions.remove(profession)),
                  ),
              ],
            ),
            if (_selectedProfessions.length < 5) ...[
              TextField(
                controller: _professionSearchController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Buscar profissão',
                  hintText: 'Ex.: pedreiro, carpinteiro, eletricista',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
                onChanged: _searchProfessions,
              ),
              if (_professionSuggestions.isNotEmpty)
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (final profession in _professionSuggestions.take(8))
                        ListTile(
                          dense: true,
                          title: Text(_string(profession, 'title')),
                          subtitle: Text(_string(profession, 'familyName')),
                          onTap: () => _addProfession(profession),
                        ),
                    ],
                  ),
                ),
            ],
          ],
          const SizedBox(height: AppAppearance.spacing12),
          Text(
            'O que você oferece?',
            style: const TextStyle(fontWeight: AppAppearance.fontWeightBold),
          ),
          for (final capability in allowedCapabilities)
            CheckboxListTile(
              value: _selectedCapabilities.contains(capability),
              contentPadding: EdgeInsets.zero,
              title: Text(_capabilityLabel(capability)),
              onChanged: (selected) {
                setState(() {
                  if (selected == true) {
                    _selectedCapabilities.add(capability);
                  } else {
                    _selectedCapabilities.remove(capability);
                  }
                });
              },
            ),
          for (final question in questions) ...[
            const SizedBox(height: AppAppearance.spacing8),
            _buildQuestion(question),
          ],
        ],
      ],
    );
  }

  Widget _buildQuestion(Map<String, dynamic> question) {
    final key = question['key'];
    final type = question['type'];
    if (key is! String || type is! String) return const SizedBox.shrink();
    final label = _string(question, 'label');
    final required = _questionIsRequired(question);
    final options = _mapList(question['options']);
    final selected = _answers[key];
    if (type == 'choice') {
      return DropdownButtonFormField<String>(
        initialValue: selected is String ? selected : null,
        decoration: InputDecoration(
          labelText: required ? '$label *' : label,
          border: const OutlineInputBorder(),
        ),
        items: [
          for (final option in options)
            DropdownMenuItem(
              value: _string(option, 'value'),
              child: Text(_string(option, 'label')),
            ),
        ],
        onChanged: (value) => setState(() => _answers[key] = value),
      );
    }
    if (type == 'multi_choice') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(required ? '$label *' : label),
          for (final option in options)
            CheckboxListTile(
              value: selected is List && selected.contains(option['value']),
              contentPadding: EdgeInsets.zero,
              title: Text(_string(option, 'label')),
              onChanged: (checked) {
                final answers = selected is List
                    ? selected.whereType<String>().toSet()
                    : <String>{};
                if (checked == true && option['value'] is String) {
                  answers.add(option['value'] as String);
                } else {
                  answers.remove(option['value']);
                }
                setState(() => _answers[key] = answers.toList());
              },
            ),
        ],
      );
    }
    if (type == 'boolean') {
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(label),
        value: selected == true,
        onChanged: (value) => setState(() => _answers[key] = value),
      );
    }
    if (type == 'number' || type == 'text') {
      return TextFormField(
        initialValue: selected is String ? selected : null,
        keyboardType: type == 'number'
            ? const TextInputType.numberWithOptions(decimal: true)
            : TextInputType.text,
        decoration: InputDecoration(
          labelText: required ? '$label *' : label,
          border: const OutlineInputBorder(),
        ),
        onChanged: (value) => _answers[key] = value,
      );
    }
    return const SizedBox.shrink();
  }

  String _capabilityLabel(String value) => switch (value) {
    'products' => 'Vender produtos',
    'orders' => 'Receber pedidos',
    'pickup' => 'Oferecer retirada no local',
    'delivery' => 'Fazer entregas',
    'appointments' => 'Aceitar agendamentos',
    'quotes' => 'Enviar orçamentos',
    'at_home' => 'Atender no endereço do cliente',
    'emergency' => 'Aceitar chamados urgentes',
    _ => value,
  };
}

Map<String, dynamic>? _map(dynamic value) =>
    value is Map ? Map<String, dynamic>.from(value) : null;

List<Map<String, dynamic>> _mapList(dynamic value) => value is List
    ? value.whereType<Map>().map(Map<String, dynamic>.from).toList()
    : <Map<String, dynamic>>[];

List<String> _stringList(dynamic value) =>
    value is List ? value.whereType<String>().toList() : <String>[];

String _string(Map<String, dynamic> map, String key) {
  final value = map[key];
  return value is String ? value : '';
}

String? _optionalString(dynamic value) {
  if (value is! String || value.trim().isEmpty) return null;
  return value.trim();
}

String _normalizeSearch(String value) => value
    .toLowerCase()
    .replaceAll(RegExp('[áàâãä]'), 'a')
    .replaceAll(RegExp('[éèêë]'), 'e')
    .replaceAll(RegExp('[íìîï]'), 'i')
    .replaceAll(RegExp('[óòôõö]'), 'o')
    .replaceAll(RegExp('[úùûü]'), 'u')
    .replaceAll('ç', 'c')
    .replaceAll('ñ', 'n');
