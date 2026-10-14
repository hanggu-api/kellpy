import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/verification_service.dart';
import '../../data/vehicle_catalog.dart';
import '../../theme/brand_theme.dart';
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
  String _selectedRole = 'CLIENT';
  String? _vehicleType;
  String? _vehicleBrand;
  String? _vehicleModel;
  String? _vehicleColor;
  String? _vehicleYear;
  int _step = 0;

  // Catálogo centralizado (marca → modelo, cores com amostra, anos).
  // Listas locais derivadas do tipo/marca selecionados.
  List<String> get _brands => VehicleCatalog.brandsForType(_vehicleType);
  List<String> get _models =>
      VehicleCatalog.modelsForBrand(_vehicleBrand, type: _vehicleType);
  List<String> get _years => VehicleCatalog.years();

  // Controla a visibilidade da senha no campo de cadastro.
  // Inicia como `true` (obscurecido) para privacidade por padrão.
  bool _obscurePassword = true;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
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
                      const Text(
                        'Escolha como você quer usar o VeloDireto.',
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
                            if (auth.error != null) ...[
                              _ErrorBanner(message: auth.error!),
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
                              decoration: const InputDecoration(
                                labelText: 'Telefone',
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
                            const Text(
                              'Quero usar como',
                              style: TextStyle(
                                color: BrandColors.muted,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 8),
                            SegmentedButton<String>(
                              segments: const [
                                ButtonSegment(
                                  value: 'CLIENT',
                                  label: Text('Cliente'),
                                  icon: Icon(Icons.person_outline_rounded),
                                ),
                                ButtonSegment(
                                  value: 'PROVIDER',
                                  label: Text('Motorista'),
                                  icon: Icon(Icons.directions_car_outlined),
                                ),
                              ],
                              selected: {_selectedRole},
                              onSelectionChanged: (value) {
                                setState(() => _selectedRole = value.first);
                              },
                            ),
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
      },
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
    final role = values['role'];
    if (role != 'CLIENT' && role != 'PROVIDER') {
      throw Exception('Escolha se você vai usar como passageiro ou motorista.');
    }
    _selectedRole = role as String;
    _nameCtrl.text = values['name'] as String? ?? _nameCtrl.text;
    _phoneCtrl.text = values['phone'] as String? ?? _phoneCtrl.text;
    _emailCtrl.text = values['email'] as String? ?? _emailCtrl.text;
    _passwordCtrl.text = values['password'] as String? ?? _passwordCtrl.text;
    _vehicleType = values['vehicleType'] as String? ?? _vehicleType;
    _vehicleBrand = values['vehicleBrand'] as String? ?? _vehicleBrand;
    _vehicleModel = values['vehicleModel'] as String? ?? _vehicleModel;
    _vehicleColor = values['vehicleColor'] as String? ?? _vehicleColor;
    _vehicleYear = values['vehicleYear'] as String? ?? _vehicleYear;
    await _register();
  }

  Future<void> _register() async {
    final auth = context.read<AuthProvider>();
    await auth.register(
      name: _nameCtrl.text.trim(),
      phone: _phoneCtrl.text.trim(),
      email: _emailCtrl.text.trim(),
      password: _passwordCtrl.text,
      role: _selectedRole,
    );
    if (!mounted || auth.user == null) return;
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
      context.go('/provider/home');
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
