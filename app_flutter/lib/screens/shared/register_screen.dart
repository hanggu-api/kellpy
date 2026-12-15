import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../theme/app_appearance.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../data/vehicle_catalog.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';
import '../../utils/brazilian_vehicle_plate.dart';
import '../../utils/contact_input_formatters.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key, this.referralCode});

  final String? referralCode;

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _vehiclePlateCtrl = TextEditingController();
  String _selectedRole = 'CLIENT';
  String? _vehicleType;
  String? _vehicleBrand;
  String? _vehicleModel;
  String? _vehicleColor;
  String? _vehicleYear;
  int _step = 0;
  String? _registrationError;

  // Catálogo centralizado (marca → modelo, cores com amostra, anos).
  // Listas locais derivadas do tipo/marca selecionados.
  List<String> get _brands => VehicleCatalog.brandsForType(_vehicleType);
  List<String> get _models =>
      VehicleCatalog.modelsForBrand(_vehicleBrand, type: _vehicleType);
  List<String> get _years => VehicleCatalog.years();
  String? get _vehiclePlateError =>
      brazilianVehiclePlateFormatError(_vehiclePlateCtrl.text);

  // Controla a visibilidade da senha no campo de cadastro.
  // Inicia como `true` (obscurecido) para privacidade por padrão.
  bool _obscurePassword = true;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _vehiclePlateCtrl.dispose();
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
                padding: EdgeInsets.fromLTRB(
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing8,
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing28,
                ),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const BrandMark(),
                      const SizedBox(height: AppAppearance.layoutSize30),
                      const Text(
                        'Crie sua conta',
                        style: TextStyle(
                          fontSize: AppAppearance.fontSizeDisplayLargeHeading,
                          fontWeight: AppAppearance.fontWeightBlack,
                          color: BrandColors.ink,
                          letterSpacing: AppAppearance.letterSpacingMinus1,
                        ),
                      ),
                      const SizedBox(height: AppAppearance.layoutSize8),
                      Text(
                        switch (_selectedRole) {
                          'PROVIDER' => 'Cadastro de motorista',
                          'STORE_OWNER' => 'Cadastro de comerciante',
                          'DELIVERY_DRIVER' => 'Cadastro de entregador',
                          _ => 'Cadastro de passageiro',
                        },
                        style: TextStyle(
                          fontSize: AppAppearance.fontSizeBodyCompact,
                          color: BrandColors.muted,
                        ),
                      ),
                      const SizedBox(height: AppAppearance.layoutSize22),
                      SoftCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (auth.error != null ||
                                _registrationError != null) ...[
                              _ErrorBanner(
                                message: auth.error ?? _registrationError!,
                              ),
                              const SizedBox(
                                height: AppAppearance.layoutSize14,
                              ),
                            ],
                            TextField(
                              controller: _nameCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Nome completo',
                                prefixIcon: Icon(Icons.badge_outlined),
                              ),
                            ),
                            const SizedBox(height: AppAppearance.layoutSize12),
                            TextField(
                              controller: _phoneCtrl,
                              keyboardType: TextInputType.phone,
                              inputFormatters: const [
                                BrazilianPhoneInputFormatter(),
                              ],
                              autofillHints: const [
                                AutofillHints.telephoneNumber,
                              ],
                              decoration: const InputDecoration(
                                labelText: 'Telefone',
                                hintText: '(99) 99999-9999',
                                helperText:
                                    'O aparelho pode sugerir um número salvo; confira antes de continuar.',
                                prefixIcon: Icon(Icons.phone_outlined),
                              ),
                            ),
                            const SizedBox(height: AppAppearance.layoutSize12),
                            TextField(
                              controller: _emailCtrl,
                              keyboardType: TextInputType.emailAddress,
                              textCapitalization: TextCapitalization.none,
                              inputFormatters: const [
                                EmailAddressInputFormatter(),
                              ],
                              decoration: const InputDecoration(
                                labelText: 'E-mail',
                                prefixIcon: Icon(Icons.alternate_email_rounded),
                              ),
                            ),
                            const SizedBox(height: AppAppearance.layoutSize12),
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
                            const SizedBox(height: AppAppearance.layoutSize12),
                            const SizedBox(height: AppAppearance.layoutSize22),
                            auth.loading
                                ? const Center(
                                    child: CircularProgressIndicator(),
                                  )
                                : FilledButton(
                                    onPressed: _register,
                                    style: AppAppearance.filledButtonStyle(
                                      backgroundColor: BrandColors.primary,
                                      foregroundColor:
                                          AppAppearance.paletteWhite,
                                      minimumSize: const Size.fromHeight(
                                        AppAppearance.layoutSize54,
                                      ),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(
                                          AppAppearance.radiusLarge,
                                        ),
                                      ),
                                    ),
                                    child: const Text('Criar conta'),
                                  ),
                          ],
                        ),
                      ),
                      const SizedBox(height: AppAppearance.layoutSize18),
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
      },
      inputFormatters: const {
        'phone': [BrazilianPhoneInputFormatter()],
        'email': [EmailAddressInputFormatter()],
      },
      validators: {
        'name': (value) =>
            (value?.trim().length ?? 0) < 2 ? 'Informe seu nome' : null,
        'phone': (value) =>
            BrazilianPhoneInputFormatter.digitsOnly(value).length < 8
            ? 'Informe um telefone válido'
            : null,
        'email': (value) => (value?.trim().contains('@') ?? false)
            ? null
            : 'Informe um e-mail válido',
        'password': (value) => (value?.length ?? 0) < 8
            ? 'Use uma senha com pelo menos 8 caracteres'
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
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            AppAppearance.pageGutter(context),
            AppAppearance.spacing12,
            AppAppearance.pageGutter(context),
            AppAppearance.spacing24,
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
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
                const SizedBox(height: AppAppearance.layoutSize16),
                const BrandMark(),
                const SizedBox(height: AppAppearance.layoutSize28),
                const Text(
                  'Como você quer usar o app?',
                  style: TextStyle(
                    fontSize: AppAppearance.fontSize27,
                    fontWeight: AppAppearance.fontWeightBlack,
                    color: BrandColors.ink,
                    letterSpacing: -.8,
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize8),
                const Text(
                  'Escolha uma opção para começar seu cadastro.',
                  style: TextStyle(
                    color: BrandColors.muted,
                    fontSize: AppAppearance.fontSizeBodyCompact,
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize24),
                _roleCard(
                  'CLIENT',
                  Icons.person_rounded,
                  'Cliente',
                  'Peça corridas e acompanhe seus trajetos.',
                ),
                const SizedBox(height: AppAppearance.layoutSize12),
                _roleCard(
                  'PROVIDER',
                  Icons.directions_car_filled_rounded,
                  'Motorista',
                  'Ofereça corridas e receba solicitações.',
                ),
                const SizedBox(height: AppAppearance.layoutSize12),
                _roleCard(
                  'STORE_OWNER',
                  Icons.storefront_rounded,
                  'Comerciante',
                  'Gerencie sua loja e acompanhe os pedidos.',
                ),
                const SizedBox(height: AppAppearance.layoutSize12),
                _roleCard(
                  'DELIVERY_DRIVER',
                  Icons.delivery_dining_rounded,
                  'Entregador',
                  'Receba entregas das lojas às quais estiver vinculado.',
                ),
              ],
            ),
          ),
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
    borderRadius: BorderRadius.circular(AppAppearance.radiusCard),
    onTap: () => setState(() {
      _selectedRole = role;
      _step = role == 'PROVIDER' ? 1 : 3;
    }),
    child: Container(
      padding: const EdgeInsets.all(AppAppearance.spacing18),
      decoration: BoxDecoration(
        color: AppAppearance.paletteWhite,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCard),
        border: Border.all(color: BrandColors.primary.withValues(alpha: .16)),
        boxShadow: const [AppAppearance.componentShadow14],
      ),
      child: Row(
        children: [
          SizedBox(
            width: AppAppearance.layoutSize54,
            height: AppAppearance.layoutSize54,
            child: Icon(
              icon,
              color: BrandColors.primary,
              size: AppAppearance.layoutSize28,
            ),
          ),
          const SizedBox(width: AppAppearance.layoutSize14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeLarge,
                    fontWeight: AppAppearance.fontWeightExtraBold,
                    color: BrandColors.ink,
                  ),
                ),
                const SizedBox(height: AppAppearance.layoutSize4),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeSmall,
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
        padding: EdgeInsets.fromLTRB(
          AppAppearance.pageGutter(context),
          AppAppearance.spacing12,
          AppAppearance.pageGutter(context),
          AppAppearance.spacing32,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              _step == 1
                  ? 'Você vai dirigir com qual veículo?'
                  : 'Conte mais sobre seu veículo',
              style: const TextStyle(
                fontSize: AppAppearance.fontSizeDisplayLarge,
                fontWeight: AppAppearance.fontWeightBlack,
                color: BrandColors.ink,
                letterSpacing: -.8,
              ),
            ),
            const SizedBox(height: AppAppearance.layoutSize8),
            Text(
              _step == 1
                  ? 'Isso ajuda a encontrar as corridas certas para você.'
                  : 'Selecione as informações do carro ou da moto.',
              style: const TextStyle(
                color: BrandColors.muted,
                fontSize: AppAppearance.fontSizeBodyCompact,
              ),
            ),
            const SizedBox(height: AppAppearance.layoutSize24),
            if (_step == 1) ...[
              _vehicleCard(
                'carro',
                Icons.directions_car_filled_rounded,
                'Carro',
                'Corridas para passageiros',
              ),
              const SizedBox(height: AppAppearance.layoutSize14),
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
              const SizedBox(height: AppAppearance.layoutSize14),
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
              const SizedBox(height: AppAppearance.layoutSize14),
              _colorField(),
              const SizedBox(height: AppAppearance.layoutSize14),
              _selectField(
                'Ano',
                _vehicleYear,
                _years,
                (v) => setState(() => _vehicleYear = v),
              ),
              const SizedBox(height: AppAppearance.layoutSize14),
              TextField(
                controller: _vehiclePlateCtrl,
                textCapitalization: TextCapitalization.characters,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9-]')),
                  LengthLimitingTextInputFormatter(8),
                ],
                decoration: InputDecoration(
                  labelText: 'Placa real do veículo',
                  helperText: _vehiclePlateError == null
                      ? 'Informe a placa exatamente como está no veículo. Padrão Mercosul ou antigo.'
                      : null,
                  errorText: _vehiclePlateError,
                  prefixIcon: const Icon(Icons.pin_outlined),
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: AppAppearance.layoutSize18),
              const SoftCard(
                child: Row(
                  children: [
                    Icon(
                      Icons.description_outlined,
                      color: BrandColors.primary,
                    ),
                    SizedBox(width: AppAppearance.layoutSize12),
                    Expanded(
                      child: Text(
                        'A documentação ficará pendente para envio na próxima etapa.',
                        style: TextStyle(
                          color: BrandColors.muted,
                          fontSize: AppAppearance.fontSizeSmall,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppAppearance.layoutSize20),
              FilledButton(
                onPressed:
                    (_vehicleBrand == null ||
                        _vehicleModel == null ||
                        _vehicleColor == null ||
                        _vehicleYear == null ||
                        !isValidBrazilianVehiclePlate(_vehiclePlateCtrl.text))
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
    borderRadius: BorderRadius.circular(AppAppearance.radiusCard),
    child: Container(
      padding: const EdgeInsets.all(AppAppearance.spacing20),
      decoration: BoxDecoration(
        color: AppAppearance.paletteWhite,
        borderRadius: BorderRadius.circular(AppAppearance.radiusCard),
        border: Border.all(color: BrandColors.primary.withValues(alpha: .16)),
      ),
      child: Row(
        children: [
          Icon(
            icon,
            size: AppAppearance.layoutSize38,
            color: BrandColors.primary,
          ),
          const SizedBox(width: AppAppearance.layoutSize16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: AppAppearance.fontSizeTitle,
                    fontWeight: AppAppearance.fontWeightExtraBold,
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
            size: AppAppearance.layoutSize18,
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
                  width: AppAppearance.layoutSize16,
                  height: AppAppearance.layoutSize16,
                  decoration: BoxDecoration(
                    color: c.sample,
                    shape: BoxShape.circle,
                    border: Border.all(color: AppAppearance.color33000000),
                  ),
                ),
                const SizedBox(width: AppAppearance.layoutSize10),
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
    _vehicleType = values['vehicleType'] as String? ?? _vehicleType;
    _vehicleBrand = values['vehicleBrand'] as String? ?? _vehicleBrand;
    _vehicleModel = values['vehicleModel'] as String? ?? _vehicleModel;
    _vehicleColor = values['vehicleColor'] as String? ?? _vehicleColor;
    _vehicleYear = values['vehicleYear'] as String? ?? _vehicleYear;
    _vehiclePlateCtrl.text =
        values['vehiclePlate'] as String? ?? _vehiclePlateCtrl.text;
    await _register();
  }

  Future<void> _register() async {
    final auth = context.read<AuthProvider>();
    final nameParts = _nameCtrl.text.trim().split(RegExp(r'\s+'));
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
      if (_vehicleType == null ||
          _vehicleBrand == null ||
          _vehicleModel == null ||
          _vehicleColor == null ||
          _vehicleYear == null ||
          !isValidBrazilianVehiclePlate(_vehiclePlateCtrl.text)) {
        setState(
          () => _registrationError =
              'Complete os dados do veículo e informe a placa real válida.',
        );
        return;
      }
    }
    setState(() => _registrationError = null);
    await auth.register(
      name: _nameCtrl.text.trim(),
      phone: BrazilianPhoneInputFormatter.digitsOnly(_phoneCtrl.text),
      email: EmailAddressInputFormatter.normalize(_emailCtrl.text.trim()),
      password: _passwordCtrl.text,
      role: _selectedRole,
      vehicleType: _selectedRole == 'PROVIDER' ? _vehicleType : null,
      vehicleBrand: _selectedRole == 'PROVIDER' ? _vehicleBrand : null,
      vehicleModel: _selectedRole == 'PROVIDER' ? _vehicleModel : null,
      vehicleColor: _selectedRole == 'PROVIDER' ? _vehicleColor : null,
      vehicleYear: _selectedRole == 'PROVIDER' ? _vehicleYear : null,
      vehiclePlate: _selectedRole == 'PROVIDER'
          ? normalizeBrazilianVehiclePlate(_vehiclePlateCtrl.text)
          : null,
      referralCode: widget.referralCode,
    );
    if (!mounted || auth.user == null) return;
    if (_selectedRole == 'PROVIDER' && !auth.isProvider) return;
    if (auth.isProvider) {
      if (!mounted) return;
      context.go('/provider/home');
    } else if (auth.isStoreOwner) {
      if (!mounted) return;
      context.go('/store-owner/home');
    } else if (auth.isDeliveryDriver) {
      if (!mounted) return;
      context.go('/delivery-driver/home');
    } else {
      context.go('/client/home');
    }
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.message});
  final String message;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppAppearance.spacing12),
    decoration: BoxDecoration(
      color: BrandColors.errorSurface,
      borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
    ),
    child: Text(
      message,
      style: const TextStyle(
        color: BrandColors.error,
        fontSize: AppAppearance.fontSizeSmall,
        fontWeight: AppAppearance.fontWeightSemiBold,
      ),
    ),
  );
}
