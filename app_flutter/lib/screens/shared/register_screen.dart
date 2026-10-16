import 'package:flutter/material.dart';
import 'package:geocoding/geocoding.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/verification_service.dart';
import '../../data/vehicle_catalog.dart';
import '../../theme/brand_theme.dart';
import '../../utils/address_format.dart';
import '../../utils/provider_registration.dart';
import '../../widgets/screen_layout_body.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});
  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _cpfCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _addressNumberCtrl = TextEditingController();
  final _addressComplementCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _stateCtrl = TextEditingController();
  final _postalCodeCtrl = TextEditingController();
  String _selectedRole = 'CLIENT';
  String? _vehicleType;
  String? _vehicleBrand;
  String? _vehicleModel;
  String? _vehicleColor;
  String? _vehicleYear;
  int _step = 0;
  bool _providerTermsAccepted = false;
  String? _registrationError;

  // Catálogo centralizado (marca → modelo, cores com amostra, anos).
  // Listas locais derivadas do tipo/marca selecionados.
  List<String> get _brands => VehicleCatalog.brandsForType(_vehicleType);
  List<String> get _models =>
      VehicleCatalog.modelsForBrand(_vehicleBrand, type: _vehicleType);
  List<String> get _years => VehicleCatalog.years();

  // Controla a visibilidade da senha no campo de cadastro.
  // Inicia como `true` (obscurecido) para privacidade por padrão.
  bool _obscurePassword = true;
  bool _locatingAddress = false;
  String? _addressSuggestionMessage;
  final LocationProvider _location = LocationProvider();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _cpfCtrl.dispose();
    _addressCtrl.dispose();
    _addressNumberCtrl.dispose();
    _addressComplementCtrl.dispose();
    _cityCtrl.dispose();
    _stateCtrl.dispose();
    _postalCodeCtrl.dispose();
    _location.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final auth = context.watch<AuthProvider>();
    final nativeScreen = _step == 0
        ? _buildRoleChoice()
        : _selectedRole == 'PROVIDER' && _step < 3
        ? _buildVehicleWizard()
        : Scaffold(
            backgroundColor: BrandColors.background,
            appBar: AppBar(
              leading: IconButton(
                onPressed: context.pop,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
            ),
            body: SafeArea(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 28),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 440),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const BrandMark(),
                      const SizedBox(height: 30),
                      const Text(
                        'Crie sua conta',
                        style: TextStyle(
                          fontSize: 30,
                          fontWeight: FontWeight.w900,
                          color: BrandColors.ink,
                          letterSpacing: -1,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _selectedRole == 'PROVIDER'
                            ? 'Cadastro de motorista'
                            : 'Cadastro de passageiro',
                        style: TextStyle(
                          fontSize: 15,
                          color: BrandColors.muted,
                        ),
                      ),
                      const SizedBox(height: 22),
                      SoftCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (auth.error != null ||
                                _registrationError != null) ...[
                              _ErrorBanner(
                                message: auth.error ?? _registrationError!,
                              ),
                              const SizedBox(height: 14),
                            ],
                            TextField(
                              controller: _nameCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Nome completo',
                                prefixIcon: Icon(Icons.badge_outlined),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _phoneCtrl,
                              keyboardType: TextInputType.phone,
                              autofillHints: const [
                                AutofillHints.telephoneNumber,
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Telefone',
                                helperText:
                                    'O aparelho pode sugerir um número salvo; confira antes de continuar.',
                                prefixIcon: Icon(Icons.phone_outlined),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _emailCtrl,
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(
                                labelText: 'E-mail',
                                prefixIcon: Icon(Icons.alternate_email_rounded),
                              ),
                            ),
                            const SizedBox(height: 12),
                            TextField(
                              controller: _passwordCtrl,
                              obscureText: _obscurePassword,
                              decoration: InputDecoration(
                                labelText: 'Senha',
                                prefixIcon: const Icon(
                                  Icons.lock_outline_rounded,
                                ),
                                // Ícone de olho para alternar visibilidade da senha
                                suffixIcon: IconButton(
                                  icon: Icon(
                                    _obscurePassword
                                        ? Icons.visibility_off_outlined
                                        : Icons.visibility_outlined,
                                  ),
                                  onPressed: () {
                                    setState(() {
                                      _obscurePassword = !_obscurePassword;
                                    });
                                  },
                                ),
                              ),
                            ),
                            const SizedBox(height: 12),
                            if (_selectedRole == 'PROVIDER') ...[
                              TextField(
                                controller: _cpfCtrl,
                                keyboardType: TextInputType.number,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'CPF',
                                  prefixIcon: Icon(Icons.credit_card_outlined),
                                ),
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                onPressed: _locatingAddress
                                    ? null
                                    : _fillAddressFromLocation,
                                icon: _locatingAddress
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.my_location_rounded),
                                label: Text(
                                  _locatingAddress
                                      ? 'Localizando endereço...'
                                      : 'Preencher pelo local atual',
                                ),
                              ),
                              if (_addressSuggestionMessage != null) ...[
                                const SizedBox(height: 8),
                                Text(
                                  _addressSuggestionMessage!,
                                  style: TextStyle(
                                    color:
                                        _addressSuggestionMessage!.startsWith(
                                          'Não foi',
                                        )
                                        ? BrandColors.error
                                        : BrandColors.muted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                              const SizedBox(height: 8),
                              TextField(
                                controller: _addressCtrl,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Rua ou avenida',
                                  prefixIcon: Icon(Icons.home_outlined),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _addressNumberCtrl,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Número',
                                  prefixIcon: Icon(Icons.pin_outlined),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _addressComplementCtrl,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Complemento (opcional)',
                                  prefixIcon: Icon(Icons.home_work_outlined),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextField(
                                controller: _cityCtrl,
                                textInputAction: TextInputAction.next,
                                decoration: const InputDecoration(
                                  labelText: 'Cidade',
                                  prefixIcon: Icon(
                                    Icons.location_city_outlined,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextField(
                                      controller: _stateCtrl,
                                      textCapitalization:
                                          TextCapitalization.characters,
                                      textInputAction: TextInputAction.next,
                                      maxLength: 2,
                                      decoration: const InputDecoration(
                                        labelText: 'UF',
                                        counterText: '',
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextField(
                                      controller: _postalCodeCtrl,
                                      keyboardType: TextInputType.number,
                                      textInputAction: TextInputAction.next,
                                      decoration: const InputDecoration(
                                        labelText: 'CEP',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              CheckboxListTile(
                                contentPadding: EdgeInsets.zero,
                                value: _providerTermsAccepted,
                                onChanged: (value) => setState(
                                  () => _providerTermsAccepted = value == true,
                                ),
                                controlAffinity:
                                    ListTileControlAffinity.leading,
                                title: const Text(
                                  'Aceito o Contrato de Conta Conectada da Stripe e autorizo o envio dos meus dados para criar minha conta de recebimento.',
                                  style: TextStyle(
                                    color: BrandColors.ink,
                                    fontSize: 13,
                                  ),
                                ),
                              ),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton(
                                  onPressed: _openStripeAgreement,
                                  child: const Text('Ler contrato da Stripe'),
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                            const SizedBox(height: 22),
                            auth.loading
                                ? const Center(
                                    child: CircularProgressIndicator(),
                                  )
                                : FilledButton(
                                    onPressed: _register,
                                    style: FilledButton.styleFrom(
                                      backgroundColor: BrandColors.primary,
                                      foregroundColor: Colors.white,
                                      minimumSize: const Size.fromHeight(54),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(18),
                                      ),
                                    ),
                                    child: const Text('Criar conta'),
                                  ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Center(
                        child: TextButton(
                          onPressed: context.pop,
                          child: const Text('Ja tenho uma conta'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
    return ScreenLayoutBody(
      screenKey: 'register',
      tokenProvider: () => context.read<AuthProvider>().token,
      controllers: {
        'name': _nameCtrl,
        'phone': _phoneCtrl,
        'email': _emailCtrl,
        'password': _passwordCtrl,
        'cpf': _cpfCtrl,
        'addressLine1': _addressCtrl,
        'addressNumber': _addressNumberCtrl,
        'addressComplement': _addressComplementCtrl,
        'city': _cityCtrl,
        'state': _stateCtrl,
        'postalCode': _postalCodeCtrl,
      },
      validators: {
        'name': (value) =>
            (value?.trim().length ?? 0) < 2 ? 'Informe seu nome' : null,
        'phone': (value) => (value?.trim().length ?? 0) < 8
            ? 'Informe um telefone válido'
            : null,
        'email': (value) => (value?.trim().contains('@') ?? false)
            ? null
            : 'Informe um e-mail válido',
        'password': (value) => (value?.length ?? 0) < 8
            ? 'Use uma senha com pelo menos 8 caracteres'
            : null,
        'cpf': (value) =>
            _selectedRole == 'PROVIDER' &&
                (value?.replaceAll(RegExp(r'\D'), '').length ?? 0) != 11
            ? 'Informe um CPF com 11 dígitos'
            : null,
        'addressLine1': (value) =>
            _selectedRole == 'PROVIDER' && (value?.trim().length ?? 0) < 2
            ? 'Informe sua rua ou avenida'
            : null,
        'addressNumber': (value) =>
            _selectedRole == 'PROVIDER' && (value?.trim().isEmpty ?? true)
            ? 'Informe o número do endereço'
            : null,
        'city': (value) =>
            _selectedRole == 'PROVIDER' && (value?.trim().length ?? 0) < 2
            ? 'Informe sua cidade'
            : null,
        'state': (value) =>
            _selectedRole == 'PROVIDER' && (value?.trim().length ?? 0) != 2
            ? 'Informe a UF'
            : null,
        'postalCode': (value) =>
            _selectedRole == 'PROVIDER' &&
                (value?.replaceAll(RegExp(r'\D'), '').length ?? 0) != 8
            ? 'Informe um CEP com 8 dígitos'
            : null,
      },
      hiddenFields: const {'role'},
      actions: {
        'auth.register': (values) => _registerFromLayout(values),
        'navigation.login': (_) async => context.go('/login'),
      },
      child: nativeScreen,
    );
  }

  Widget _buildRoleChoice() => Scaffold(
    backgroundColor: BrandColors.background,
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                onPressed: context.pop,
                icon: const Icon(Icons.arrow_back_rounded),
              ),
            ),
            const SizedBox(height: 24),
            const BrandMark(),
            const SizedBox(height: 34),
            const Text(
              'Como você quer usar o app?',
              style: TextStyle(
                fontSize: 27,
                fontWeight: FontWeight.w900,
                color: BrandColors.ink,
                letterSpacing: -.8,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Escolha uma opção para começar seu cadastro.',
              style: TextStyle(color: BrandColors.muted, fontSize: 15),
            ),
            const SizedBox(height: 28),
            _roleCard(
              'CLIENT',
              Icons.person_rounded,
              'Cliente',
              'Peça corridas e acompanhe seus trajetos.',
            ),
            const SizedBox(height: 14),
            _roleCard(
              'PROVIDER',
              Icons.directions_car_filled_rounded,
              'Motorista',
              'Ofereça corridas e receba solicitações.',
            ),
          ],
        ),
      ),
    ),
  );

  Widget _roleCard(
    String role,
    IconData icon,
    String title,
    String subtitle,
  ) => InkWell(
    borderRadius: BorderRadius.circular(22),
    onTap: () => setState(() {
      _selectedRole = role;
      _step = role == 'CLIENT' ? 3 : 1;
    }),
    child: Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: BrandColors.primary.withValues(alpha: .16)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x100B1C30),
            blurRadius: 18,
            offset: Offset(0, 8),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 54,
            height: 54,
            decoration: BoxDecoration(
              color: BrandColors.surfaceLow,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Icon(icon, color: BrandColors.primary, size: 28),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: BrandColors.ink,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: 13,
                    color: BrandColors.muted,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: BrandColors.primary),
        ],
      ),
    ),
  );

  Widget _buildVehicleWizard() => Scaffold(
    backgroundColor: BrandColors.background,
    appBar: AppBar(
      leading: IconButton(
        onPressed: () => setState(() => _step = _step == 1 ? 0 : 1),
        icon: const Icon(Icons.arrow_back_rounded),
      ),
      title: Text(_step == 1 ? 'Seu veículo' : 'Dados do veículo'),
    ),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _step == 1
                  ? 'Você vai dirigir com qual veículo?'
                  : 'Conte mais sobre seu veículo',
              style: const TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w900,
                color: BrandColors.ink,
                letterSpacing: -.8,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _step == 1
                  ? 'Isso ajuda a encontrar as corridas certas para você.'
                  : 'Selecione as informações do carro ou da moto.',
              style: const TextStyle(color: BrandColors.muted, fontSize: 15),
            ),
            const SizedBox(height: 24),
            if (_step == 1) ...[
              _vehicleCard(
                'carro',
                Icons.directions_car_filled_rounded,
                'Carro',
                'Corridas para passageiros',
              ),
              const SizedBox(height: 14),
              _vehicleCard(
                'moto',
                Icons.two_wheeler_rounded,
                'Moto',
                'Corridas rápidas e econômicas',
              ),
            ] else ...[
              _selectField(
                'Marca',
                _vehicleBrand,
                _brands,
                (v) => setState(() {
                  _vehicleBrand = v;
                  _vehicleModel = null;
                }),
              ),
              const SizedBox(height: 14),
              _selectField(
                'Modelo',
                _vehicleModel,
                _models,
                (v) => setState(() => _vehicleModel = v),
                enabled: _vehicleBrand != null,
                hint: _vehicleBrand == null
                    ? 'Escolha a marca primeiro'
                    : _models.isEmpty
                    ? 'Sem modelos para esta marca'
                    : null,
              ),
              const SizedBox(height: 14),
              _colorField(),
              const SizedBox(height: 14),
              _selectField(
                'Ano',
                _vehicleYear,
                _years,
                (v) => setState(() => _vehicleYear = v),
              ),
              const SizedBox(height: 18),
              const SoftCard(
                child: Row(
                  children: [
                    Icon(
                      Icons.description_outlined,
                      color: BrandColors.primary,
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'A documentação ficará pendente para envio na próxima etapa.',
                        style: TextStyle(
                          color: BrandColors.muted,
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed:
                    (_vehicleBrand == null ||
                        _vehicleModel == null ||
                        _vehicleColor == null ||
                        _vehicleYear == null)
                    ? null
                    : () => setState(() => _step = 3),
                child: const Text('Continuar para seus dados'),
              ),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _vehicleCard(
    String value,
    IconData icon,
    String title,
    String subtitle,
  ) => InkWell(
    onTap: () => setState(() {
      _vehicleType = value;
      // Marca/modelo dependem do tipo — limpa para não misturar carro/moto.
      _vehicleBrand = null;
      _vehicleModel = null;
      _step = 2;
    }),
    borderRadius: BorderRadius.circular(22),
    child: Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: BrandColors.primary.withValues(alpha: .16)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 38, color: BrandColors.primary),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  subtitle,
                  style: const TextStyle(color: BrandColors.muted),
                ),
              ],
            ),
          ),
          const Icon(
            Icons.arrow_forward_ios_rounded,
            size: 18,
            color: BrandColors.primary,
          ),
        ],
      ),
    ),
  );

  Widget _selectField(
    String label,
    String? value,
    List<String> values,
    ValueChanged<String?> onChanged, {
    bool enabled = true,
    String? hint,
  }) => DropdownButtonFormField<String>(
    initialValue: values.contains(value) ? value : null,
    decoration: InputDecoration(labelText: label, helperText: hint),
    items: values
        .map((v) => DropdownMenuItem(value: v, child: Text(v)))
        .toList(),
    onChanged: enabled ? onChanged : null,
  );

  /// Cor com nome + bolinha de amostra (inclui verde, amarelo, marrom...).
  Widget _colorField() => DropdownButtonFormField<String>(
    initialValue: VehicleCatalog.colorNames.contains(_vehicleColor)
        ? _vehicleColor
        : null,
    decoration: const InputDecoration(labelText: 'Cor'),
    items: VehicleCatalog.colors
        .map(
          (c) => DropdownMenuItem(
            value: c.name,
            child: Row(
              children: [
                Container(
                  width: 16,
                  height: 16,
                  decoration: BoxDecoration(
                    color: c.sample,
                    shape: BoxShape.circle,
                    border: Border.all(color: const Color(0x33000000)),
                  ),
                ),
                const SizedBox(width: 10),
                Text(c.name),
              ],
            ),
          ),
        )
        .toList(),
    onChanged: (v) => setState(() => _vehicleColor = v),
  );

  Future<void> _registerFromLayout(Map<String, dynamic> values) async {
    _nameCtrl.text = values['name'] as String? ?? _nameCtrl.text;
    _phoneCtrl.text = values['phone'] as String? ?? _phoneCtrl.text;
    _emailCtrl.text = values['email'] as String? ?? _emailCtrl.text;
    _passwordCtrl.text = values['password'] as String? ?? _passwordCtrl.text;
    _cpfCtrl.text = values['cpf'] as String? ?? _cpfCtrl.text;
    _addressCtrl.text = values['addressLine1'] as String? ?? _addressCtrl.text;
    _addressNumberCtrl.text =
        values['addressNumber'] as String? ?? _addressNumberCtrl.text;
    _addressComplementCtrl.text =
        values['addressComplement'] as String? ?? _addressComplementCtrl.text;
    _cityCtrl.text = values['city'] as String? ?? _cityCtrl.text;
    _stateCtrl.text = values['state'] as String? ?? _stateCtrl.text;
    _postalCodeCtrl.text =
        values['postalCode'] as String? ?? _postalCodeCtrl.text;
    _providerTermsAccepted =
        values['connectConsent'] as bool? ?? _providerTermsAccepted;
    _vehicleType = values['vehicleType'] as String? ?? _vehicleType;
    _vehicleBrand = values['vehicleBrand'] as String? ?? _vehicleBrand;
    _vehicleModel = values['vehicleModel'] as String? ?? _vehicleModel;
    _vehicleColor = values['vehicleColor'] as String? ?? _vehicleColor;
    _vehicleYear = values['vehicleYear'] as String? ?? _vehicleYear;
    await _register();
  }

  Future<void> _fillAddressFromLocation() async {
    if (_locatingAddress) return;
    setState(() {
      _locatingAddress = true;
      _addressSuggestionMessage = null;
    });
    try {
      final position = await _location.getCurrentPosition();
      final placemarks = await Geocoding(
        locale: const Locale('pt', 'BR'),
      ).placemarkFromCoordinates(position.latitude, position.longitude);
      if (placemarks.isEmpty) {
        throw Exception('Não foi possível encontrar um endereço neste local.');
      }
      final place = placemarks.first;
      if (!mounted) return;
      setState(() {
        final street = place.thoroughfare?.trim();
        final name = place.name?.trim();
        if (street != null && street.isNotEmpty) {
          _addressCtrl.text = street;
        } else if (name != null && name.isNotEmpty) {
          _addressCtrl.text = name;
        }
        final number = place.subThoroughfare?.trim();
        if (number != null && number.isNotEmpty) {
          _addressNumberCtrl.text = number;
        }
        final city = place.locality?.trim().isNotEmpty == true
            ? place.locality!.trim()
            : place.subAdministrativeArea?.trim();
        if (city != null && city.isNotEmpty) _cityCtrl.text = city;
        final state = normalizeState(place.administrativeArea);
        if (state.length == 2) {
          _stateCtrl.text = state;
        }
        final postalCode = place.postalCode?.replaceAll(RegExp(r'\D'), '');
        if (postalCode != null && postalCode.isNotEmpty) {
          _postalCodeCtrl.text = postalCode;
        }
        _addressSuggestionMessage =
            'Endereço sugerido pela localização. Confira e complete os dados antes de continuar.';
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _addressSuggestionMessage =
              'Não foi possível preencher o endereço: ${error.toString().replaceFirst('Exception: ', '')}',
        );
      }
    } finally {
      if (mounted) setState(() => _locatingAddress = false);
    }
  }

  Future<void> _register() async {
    final auth = context.read<AuthProvider>();
    final nameParts = _nameCtrl.text.trim().split(RegExp(r'\s+'));
    final cpf = _cpfCtrl.text.replaceAll(RegExp(r'\D'), '');
    final postalCode = _postalCodeCtrl.text.replaceAll(RegExp(r'\D'), '');
    if (_selectedRole == 'PROVIDER') {
      if (nameParts.length < 2) {
        setState(() => _registrationError = 'Informe seu nome completo.');
        return;
      }
      if (_phoneCtrl.text.replaceAll(RegExp(r'\D'), '').length < 8) {
        setState(() => _registrationError = 'Informe um telefone válido.');
        return;
      }
      if (!_emailCtrl.text.trim().contains('@')) {
        setState(() => _registrationError = 'Informe um e-mail válido.');
        return;
      }
      if (cpf.length != 11 ||
          _addressCtrl.text.trim().length < 2 ||
          _addressNumberCtrl.text.trim().isEmpty ||
          _cityCtrl.text.trim().length < 2 ||
          _stateCtrl.text.trim().length != 2 ||
          postalCode.length != 8) {
        setState(
          () => _registrationError =
              'Confira o CPF e preencha todos os campos obrigatórios do endereço.',
        );
        return;
      }
      if (!_providerTermsAccepted) {
        setState(
          () => _registrationError =
              'Aceite o contrato da Stripe para criar a conta de recebimento.',
        );
        return;
      }
    }
    setState(() => _registrationError = null);
    await auth.register(
      name: _nameCtrl.text.trim(),
      phone: _phoneCtrl.text.trim(),
      email: _emailCtrl.text.trim(),
      password: _passwordCtrl.text,
      role: _selectedRole,
      connectProfile: _selectedRole == 'PROVIDER'
          ? buildProviderConnectProfile(
              fullName: _nameCtrl.text,
              cpf: cpf,
              addressLine1: _addressCtrl.text.trim(),
              addressNumber: _addressNumberCtrl.text.trim(),
              addressComplement: _addressComplementCtrl.text.trim(),
              city: _cityCtrl.text.trim(),
              state: _stateCtrl.text.trim().toUpperCase(),
              postalCode: postalCode,
              consent: _providerTermsAccepted,
            )
          : null,
    );
    if (!mounted || auth.user == null) return;
    if (_selectedRole == 'PROVIDER' && !auth.isProvider) return;
    if (auth.isProvider) {
      try {
        final verification = VerificationService(
          tokenProvider: () => auth.token,
        );
        await verification.updateProviderVehicle(
          vehicleType: _vehicleType,
          vehicleBrand: _vehicleBrand,
          vehicleModel: _vehicleModel,
          vehicleColor: _vehicleColor,
          vehicleYear: _vehicleYear,
        );
        verification.dispose();
      } catch (_) {
        // O cadastro continua; os dados/documentos podem ser concluídos
        // na tela de verificação com status pendente.
      }
      if (!mounted) return;
      context.go('/provider/connect-onboarding');
    } else {
      context.go('/client/home');
    }
  }

  Future<void> _openStripeAgreement() async {
    final uri = Uri.parse('https://stripe.com/br/legal/connect-account');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        mounted) {
      setState(
        () =>
            _registrationError = 'Não foi possível abrir o contrato da Stripe.',
      );
    }
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: BrandColors.errorSurface,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Text(
      message,
      style: const TextStyle(
        color: BrandColors.error,
        fontSize: 13,
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}
