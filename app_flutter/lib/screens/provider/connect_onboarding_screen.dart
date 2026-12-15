import 'package:flutter/material.dart';
import '../../theme/app_appearance.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../providers/auth_provider.dart';
import '../../providers/location_provider.dart';
import '../../services/maps_service.dart';
import '../../services/provider_api.dart';
import '../../theme/provider_theme.dart';
import '../../utils/stripe_requirement_label.dart';
import '../../widgets/app_ui/app_date_time_picker.dart';

List<String> _stringValues(Object? value) => value is List
    ? value.whereType<String>().toList(growable: false)
    : const [];

List<Map<String, dynamic>> _mapValues(Object? value) => value is List
    ? value
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList(growable: false)
    : const [];

class ConnectOnboardingScreen extends StatefulWidget {
  const ConnectOnboardingScreen({super.key, this.api});

  final ProviderApi? api;

  @override
  State<ConnectOnboardingScreen> createState() =>
      _ConnectOnboardingScreenState();
}

class _ConnectOnboardingScreenState extends State<ConnectOnboardingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _givenName = TextEditingController();
  final _surname = TextEditingController();
  final _cpf = TextEditingController();
  final _addressLine = TextEditingController();
  final _addressNumber = TextEditingController();
  final _complement = TextEditingController();
  final _city = TextEditingController();
  final _state = TextEditingController();
  final _postalCode = TextEditingController();
  final _contactPhone = TextEditingController();
  final _bankCode = TextEditingController();
  final _branch = TextEditingController();
  final _accountNumber = TextEditingController();
  final _accountDigit = TextEditingController();
  final _demoPayoutAmount = TextEditingController(text: '50,00');
  late final ProviderApi _api;
  late final LocationProvider _location;
  late final bool _ownsLocation;
  late final MapsService _maps;

  DateTime? _dateOfBirth;
  String? _politicalExposure;
  String? _addressSuggestionMessage;
  bool _consent = false;
  bool _submitting = false;
  bool _locatingAddress = false;
  bool _loadingSavedProfile = true;
  bool _profileLoadFailed = false;
  String? _profileLoadError;
  String? _statusLoadError;
  String? _error;
  String? _onboardingError;
  List<String> _requirementsDue = const [];
  List<String> _requirementsPastDue = const [];
  List<String> _requirementsPendingVerification = const [];
  List<String> _requirementsEventuallyDue = const [];
  List<Map<String, dynamic>> _requirementErrors = const [];
  bool _connected = false;
  bool _transfersEnabled = false;
  bool _demoMode = false;
  bool _demoFaceVerified = false;
  int _pendingConnectPayoutAmountCents = 0;
  int _pendingConnectPayoutCount = 0;
  List<Map<String, dynamic>> _demoPayouts = const [];

  bool get _requiresHostedLiveness =>
      _requirementsDue.length == 1 &&
      _requirementsDue.single ==
          'identity.individual.verification.proof_of_liveness';

  @override
  void initState() {
    super.initState();
    final auth = context.read<AuthProvider>();
    _api = widget.api ?? ProviderApi(token: () => auth.token);
    _contactPhone.text = auth.user?.phone ?? '';
    final sharedLocation = context.read<LocationProvider?>();
    _location =
        sharedLocation ?? LocationProvider(tokenProvider: () => auth.token);
    _ownsLocation = sharedLocation == null;
    _maps = MapsService(tokenProvider: () => auth.token);
    _loadStripeStatus();
  }

  @override
  void dispose() {
    _api.dispose();
    if (_ownsLocation) _location.dispose();
    _maps.dispose();
    _givenName.dispose();
    _surname.dispose();
    _cpf.dispose();
    _addressLine.dispose();
    _addressNumber.dispose();
    _complement.dispose();
    _city.dispose();
    _state.dispose();
    _postalCode.dispose();
    _contactPhone.dispose();
    _bankCode.dispose();
    _branch.dispose();
    _accountNumber.dispose();
    _accountDigit.dispose();
    _demoPayoutAmount.dispose();
    super.dispose();
  }

  String _dateString(DateTime date) =>
      '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  Widget _requirementSection(String title, List<String> requirements) {
    if (requirements.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: AppAppearance.spacing12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontWeight: AppAppearance.fontWeightBold,
              color: DriverColors.ink,
            ),
          ),
          const SizedBox(height: AppAppearance.layoutSize6),
          for (final requirement in requirements)
            Padding(
              padding: const EdgeInsets.only(bottom: AppAppearance.spacing4),
              child: Text(
                '• ${stripeRequirementLabel(requirement)}',
                style: const TextStyle(color: DriverColors.muted),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _loadSavedProfile() async {
    if (mounted) {
      setState(() {
        _loadingSavedProfile = true;
        _profileLoadFailed = false;
        _profileLoadError = null;
      });
    }
    try {
      final result = await _api.request('GET', '/payments/connect/onboard');
      if (result is! Map<String, dynamic>) {
        throw Exception('Resposta inválida ao carregar os dados salvos.');
      }
      final profile = result['profile'];
      if (!mounted) return;
      if (profile is Map) {
        final address = profile['address'];
        final bank = profile['bank'];
        setState(() {
          _givenName.text = profile['givenName'] as String? ?? '';
          _surname.text = profile['surname'] as String? ?? '';
          _cpf.text = profile['cpf'] as String? ?? '';
          final date = DateTime.tryParse(
            profile['dateOfBirth'] as String? ?? '',
          );
          _dateOfBirth = date == null
              ? null
              : DateTime.utc(date.year, date.month, date.day);
          final exposure = profile['politicalExposure'];
          _politicalExposure = exposure == 'none' || exposure == 'existing'
              ? exposure as String
              : null;
          if (address is Map) {
            _addressLine.text = address['line1'] as String? ?? '';
            _addressNumber.text = address['number'] as String? ?? '';
            _complement.text = address['complement'] as String? ?? '';
            _city.text = address['city'] as String? ?? '';
            _state.text = address['state'] as String? ?? '';
            _postalCode.text = address['postalCode'] as String? ?? '';
          }
          if (bank is Map) {
            _bankCode.text = bank['bankCode'] as String? ?? '';
            _branch.text = bank['branchNumber'] as String? ?? '';
            _accountNumber.text = bank['accountNumber'] as String? ?? '';
            _accountDigit.text = bank['accountDigit'] as String? ?? '';
          }
          _consent = result['consentAccepted'] == true;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _profileLoadFailed = true;
          _profileLoadError = error.toString().replaceFirst('Exception: ', '');
        });
      }
    } finally {
      if (mounted) setState(() => _loadingSavedProfile = false);
    }
  }

  Future<void> _loadStripeStatus() async {
    try {
      final result = await _api.request('GET', '/payments/connect/status');
      if (result is! Map<String, dynamic>) {
        throw Exception('Resposta inválida ao consultar o status da Stripe.');
      }
      if (!mounted) return;
      setState(() {
        _demoMode = result['demoMode'] == true;
        _demoFaceVerified = result['faceVerified'] == true;
        _demoPayouts =
            (result['simulatedPayouts'] as List<dynamic>? ?? const [])
                .whereType<Map>()
                .map((item) => Map<String, dynamic>.from(item))
                .toList(growable: false);
        _connected = result['connected'] == true;
        _transfersEnabled = result['transfersEnabled'] == true;
        _requirementsDue = _stringValues(result['requirementsDue']);
        _requirementsPastDue = _stringValues(result['requirementsPastDue']);
        _requirementsPendingVerification = _stringValues(
          result['requirementsPendingVerification'],
        );
        _requirementsEventuallyDue = _stringValues(
          result['requirementsEventuallyDue'],
        );
        _requirementErrors = _mapValues(result['requirementErrors']);
        final onboardingError = result['onboardingError'];
        _onboardingError = onboardingError is Map
            ? onboardingError['message'] as String?
            : null;
        _pendingConnectPayoutAmountCents =
            (result['pendingConnectPayoutAmountCents'] as num?)?.toInt() ?? 0;
        _pendingConnectPayoutCount =
            (result['pendingConnectPayoutCount'] as num?)?.toInt() ?? 0;
        _statusLoadError = null;
      });
      if (!_demoMode) await _loadSavedProfile();
    } catch (error) {
      if (mounted) {
        setState(
          () => _statusLoadError = error.toString().replaceFirst(
            'Exception: ',
            '',
          ),
        );
      }
      await _loadSavedProfile();
    }
  }

  Future<void> _chooseDateOfBirth() async {
    final now = DateTime.now();
    final lastEligibleDate = DateTime(now.year - 18, now.month, now.day);
    final selected = await showAppDatePicker(
      context: context,
      initialDate: _dateOfBirth ?? DateTime(now.year - 30, now.month, now.day),
      firstDate: DateTime(1900),
      lastDate: lastEligibleDate,
      helpText: 'Selecione sua data de nascimento',
    );
    if (selected != null && mounted) {
      setState(() => _dateOfBirth = selected);
    }
  }

  Future<void> _openStripeAgreement() async {
    final uri = Uri.parse('https://stripe.com/br/legal/connect-account');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication) &&
        mounted) {
      setState(() => _error = 'Não foi possível abrir o contrato da Stripe.');
    }
  }

  String? _required(String? value, String label) =>
      (value?.trim().isEmpty ?? true) ? 'Informe $label' : null;

  String? _validateBrazilianPhone(String? value) {
    final raw = (value ?? '').trim();
    var digits = raw.replaceAll(RegExp(r'\D'), '');
    final international = raw.startsWith('+') || digits.startsWith('00');
    if (digits.startsWith('00')) digits = digits.substring(2);
    if (international) {
      if (!digits.startsWith('55')) {
        return 'Informe um telefone brasileiro completo com DDD.';
      }
      digits = digits.substring(2);
    } else if (digits.startsWith('55') &&
        (digits.length == 12 || digits.length == 13)) {
      digits = digits.substring(2);
    }
    final localNumber = digits;
    if (!RegExp(r'^[1-9]\d{9,10}$').hasMatch(localNumber) ||
        int.parse(localNumber.substring(0, 2)) < 11) {
      return 'Informe um telefone brasileiro completo com DDD.';
    }
    return null;
  }

  String? _digits(
    String? value,
    String label, {
    required int min,
    required int max,
  }) {
    final normalized = (value ?? '').replaceAll(RegExp(r'\D'), '');
    return normalized.length < min || normalized.length > max
        ? 'Confira $label'
        : null;
  }

  String? _accountCharacters(
    String? value,
    String label, {
    required int min,
    required int max,
  }) {
    final normalized = (value ?? '').replaceAll(RegExp(r'[^A-Za-z0-9]'), '');
    return normalized.length < min || normalized.length > max
        ? 'Confira $label'
        : null;
  }

  Future<void> _fillAddressFromLocation() async {
    if (_locatingAddress || _submitting) return;
    setState(() {
      _locatingAddress = true;
      _addressSuggestionMessage = null;
      _error = null;
    });
    try {
      final location = await _location.getCurrentLocation(
        reverseGeocode: _maps.reverseGeocodeDetails,
      );
      final address = location.reverseGeocodedAddress;
      if (address == null) {
        throw Exception(
          'Não foi possível localizar o endereço. Você pode preencher os campos manualmente.',
        );
      }
      if (!mounted) return;
      setState(() {
        if (address.street != null) _addressLine.text = address.street!;
        if (address.number != null) _addressNumber.text = address.number!;
        if (address.city != null) _city.text = address.city!;
        if (address.state != null) _state.text = address.state!.toUpperCase();
        if (address.postalCode != null) {
          _postalCode.text = address.postalCode!.replaceAll(RegExp(r'\D'), '');
        }
        _addressSuggestionMessage =
            'Sugestão preenchida pela localização. Confira e corrija o número, CEP e demais dados para informar seu endereço residencial.';
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _locatingAddress = false);
    }
  }

  Future<void> _submit() async {
    if (_submitting ||
        _loadingSavedProfile ||
        _profileLoadFailed ||
        !_formKey.currentState!.validate()) {
      return;
    }
    if (_dateOfBirth == null) {
      setState(() => _error = 'Informe sua data de nascimento.');
      return;
    }
    if (_politicalExposure == null) {
      setState(
        () => _error =
            'Informe se você ou alguém próximo exerce ou já exerceu cargo público importante.',
      );
      return;
    }
    if (!_consent) {
      setState(
        () => _error =
            'É necessário aceitar o contrato da Stripe para continuar.',
      );
      return;
    }
    final auth = context.read<AuthProvider>();
    final currentUser = auth.user;
    if (currentUser == null) {
      setState(
        () => _error = 'Sua sessão expirou. Entre novamente para continuar.',
      );
      return;
    }

    setState(() {
      _submitting = true;
      _error = null;
      _requirementsDue = const [];
      _requirementsPastDue = const [];
      _requirementsPendingVerification = const [];
      _requirementsEventuallyDue = const [];
      _requirementErrors = const [];
    });
    try {
      if (_contactPhone.text.trim() != currentUser.phone) {
        await auth.updateProfile(
          name: currentUser.name,
          phone: _contactPhone.text.trim(),
        );
      }
      final result = await _api.request('POST', '/payments/connect/onboard', {
        'givenName': _givenName.text.trim(),
        'surname': _surname.text.trim(),
        'dateOfBirth': _dateString(_dateOfBirth!),
        'politicalExposure': _politicalExposure,
        'cpf': _cpf.text,
        'address': {
          'line1': _addressLine.text.trim(),
          'number': _addressNumber.text.trim(),
          'complement': _complement.text.trim(),
          'city': _city.text.trim(),
          'state': _state.text.trim().toUpperCase(),
          'postalCode': _postalCode.text,
        },
        'bank': {
          'bankCode': _bankCode.text,
          'branchNumber': _branch.text,
          'accountNumber': _accountNumber.text,
          'accountDigit': _accountDigit.text,
        },
        'consent': _consent,
      });
      if (result is! Map<String, dynamic>) {
        throw Exception(
          'Resposta inválida ao cadastrar sua conta de recebimento.',
        );
      }
      if (!mounted) return;
      setState(() {
        _connected = result['connected'] == true;
        _transfersEnabled = result['transfersEnabled'] == true;
        _requirementsDue = _stringValues(result['requirementsDue']);
        _requirementsPastDue = _stringValues(result['requirementsPastDue']);
        _requirementsPendingVerification = _stringValues(
          result['requirementsPendingVerification'],
        );
        _requirementsEventuallyDue = _stringValues(
          result['requirementsEventuallyDue'],
        );
        _requirementErrors = _mapValues(result['requirementErrors']);
        _onboardingError = null;
        _pendingConnectPayoutAmountCents =
            (result['pendingConnectPayoutAmountCents'] as num?)?.toInt() ?? 0;
        _pendingConnectPayoutCount =
            (result['pendingConnectPayoutCount'] as num?)?.toInt() ?? 0;
        _statusLoadError = null;
      });
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _openLivenessVerification() async {
    if (_submitting || !_requiresHostedLiveness) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final result = await _api.request(
        'POST',
        '/payments/connect/verification-link',
        {},
      );
      if (result is! Map<String, dynamic> || result['url'] is! String) {
        throw Exception('Resposta inválida ao abrir a verificação da Stripe.');
      }

      final uri = Uri.tryParse(result['url'] as String);
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host != 'connect.stripe.com') {
        throw Exception(
          'A Stripe retornou um endereço de verificação inválido.',
        );
      }
      if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
        throw Exception('Não foi possível abrir a verificação da Stripe.');
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _simulateDemoFaceVerification() async {
    if (_submitting || _demoFaceVerified) return;
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final result = await _api.request(
        'POST',
        '/payments/connect/demo/face-verification',
        {},
      );
      if (result is! Map<String, dynamic> || result['simulated'] != true) {
        throw Exception('Resposta inválida da validação demonstrativa.');
      }
      if (!mounted) return;
      setState(() => _demoFaceVerified = result['verified'] == true);
      await _loadStripeStatus();
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _simulateDemoPayout() async {
    if (_submitting || !_demoFaceVerified) return;
    final amount = double.tryParse(
      _demoPayoutAmount.text.trim().replaceAll('.', '').replaceAll(',', '.'),
    );
    final amountCents = amount == null ? 0 : (amount * 100).round();
    if (amountCents < 100 || amountCents > 5000000) {
      setState(
        () => _error = 'Informe um valor entre R\$ 1,00 e R\$ 50.000,00.',
      );
      return;
    }
    setState(() {
      _submitting = true;
      _error = null;
    });
    try {
      final result = await _api.request(
        'POST',
        '/payments/connect/demo/payouts',
        {'amountCents': amountCents},
      );
      if (result is! Map<String, dynamic> || result['simulated'] != true) {
        throw Exception('Resposta inválida ao registrar o repasse simulado.');
      }
      await _loadStripeStatus();
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error.toString().replaceFirst('Exception: ', ''),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  String _demoMoney(Object? cents) {
    final amount = cents is num ? cents.toInt() : 0;
    return 'R\$ ${(amount / 100).toStringAsFixed(2).replaceAll('.', ',')}';
  }

  String _demoDate(Object? value) {
    final date = DateTime.tryParse(value as String? ?? '')?.toLocal();
    if (date == null) return 'Data indisponível';
    return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year} ${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
  }

  Widget _buildDemoExperience() {
    return Scaffold(
      backgroundColor: DriverColors.background,
      appBar: AppBar(
        title: const Text('Recebimentos do motorista'),
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            AppAppearance.pageGutter(context),
            AppAppearance.spacing12,
            AppAppearance.pageGutter(context),
            AppAppearance.spacing28,
          ),
          children: [
            const Text(
              'Demonstração de recebimentos',
              style: TextStyle(
                color: DriverColors.ink,
                fontSize: AppAppearance.fontSizeHeadingLarge,
                fontWeight: AppAppearance.fontWeightBlack,
              ),
            ),
            const SizedBox(height: AppAppearance.layoutSize8),
            const Text(
              'Esta apresentação simula a validação facial e o repasse. Não captura imagem, não confirma sua identidade e não movimenta dinheiro.',
              style: TextStyle(
                color: DriverColors.muted,
                fontSize: AppAppearance.fontSizeBodyCompact,
              ),
            ),
            const SizedBox(height: AppAppearance.layoutSize20),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(AppAppearance.spacing18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(
                      _demoFaceVerified
                          ? Icons.verified_user_outlined
                          : Icons.face_retouching_natural,
                      size: AppAppearance.layoutSize42,
                      color: _demoFaceVerified
                          ? DriverColors.success
                          : DriverColors.primary,
                    ),
                    const SizedBox(height: AppAppearance.layoutSize12),
                    Text(
                      _demoFaceVerified
                          ? 'Etapa facial demonstrativa concluída'
                          : 'Validação facial (demonstração)',
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        color: DriverColors.ink,
                        fontWeight: AppAppearance.fontWeightExtraBold,
                        fontSize: AppAppearance.fontSizeLarge,
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize8),
                    Text(
                      _demoFaceVerified
                          ? 'Nenhuma imagem foi capturada nem enviada.'
                          : 'Toque abaixo para avançar na demonstração. Nenhuma biometria será coletada.',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: DriverColors.muted),
                    ),
                    if (!_demoFaceVerified) ...[
                      const SizedBox(height: AppAppearance.layoutSize16),
                      FilledButton.icon(
                        onPressed: _submitting
                            ? null
                            : _simulateDemoFaceVerification,
                        icon: _submitting
                            ? const SizedBox.square(
                                dimension: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: AppAppearance.layoutSize2,
                                ),
                              )
                            : const Icon(Icons.face_retouching_natural),
                        label: const Text('Simular validação facial'),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            if (_demoFaceVerified) ...[
              const SizedBox(height: AppAppearance.layoutSize16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppAppearance.spacing18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Repasse para demonstração',
                        style: TextStyle(
                          color: DriverColors.ink,
                          fontSize: AppAppearance.fontSizeTitle,
                          fontWeight: AppAppearance.fontWeightExtraBold,
                        ),
                      ),
                      const SizedBox(height: AppAppearance.layoutSize8),
                      const Text(
                        'O registro ficará marcado como simulado e não acionará a Stripe.',
                        style: TextStyle(color: DriverColors.muted),
                      ),
                      const SizedBox(height: AppAppearance.layoutSize12),
                      TextField(
                        controller: _demoPayoutAmount,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Valor do repasse (demonstração)',
                          prefixText: 'R\$ ',
                        ),
                      ),
                      const SizedBox(height: AppAppearance.layoutSize12),
                      FilledButton.icon(
                        onPressed: _submitting ? null : _simulateDemoPayout,
                        icon: const Icon(Icons.account_balance_wallet_outlined),
                        label: Text(
                          _submitting ? 'Registrando...' : 'Simular repasse',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: AppAppearance.layoutSize12),
              _StatusCard(
                icon: Icons.error_outline_rounded,
                message: _error!,
                isError: true,
              ),
            ],
            const SizedBox(height: AppAppearance.layoutSize20),
            const Text(
              'Histórico de demonstração',
              style: TextStyle(
                color: DriverColors.ink,
                fontWeight: AppAppearance.fontWeightExtraBold,
                fontSize: AppAppearance.fontSizeTitle,
              ),
            ),
            const SizedBox(height: AppAppearance.layoutSize8),
            if (_demoPayouts.isEmpty)
              const Text(
                'Nenhum repasse simulado registrado.',
                style: TextStyle(color: DriverColors.muted),
              )
            else
              for (final payout in _demoPayouts)
                Card(
                  child: ListTile(
                    leading: const Icon(
                      Icons.science_outlined,
                      color: DriverColors.primary,
                    ),
                    title: Text(_demoMoney(payout['amountCents'])),
                    subtitle: Text(
                      'Repasse simulado — sem movimentação financeira\n${_demoDate(payout['createdAt'])}',
                    ),
                    isThreeLine: true,
                  ),
                ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_demoMode) return _buildDemoExperience();

    return Scaffold(
      backgroundColor: DriverColors.background,
      appBar: AppBar(
        title: const Text('Recebimentos do motorista'),
        leading: IconButton(
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: EdgeInsets.fromLTRB(
            AppAppearance.pageGutter(context),
            AppAppearance.spacing12,
            AppAppearance.pageGutter(context),
            AppAppearance.spacing28,
          ),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Seus dados para receber pelas corridas',
                      style: TextStyle(
                        color: DriverColors.ink,
                        fontSize: AppAppearance.fontSizeHeadingLarge,
                        fontWeight: AppAppearance.fontWeightBlack,
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize8),
                    const Text(
                      'Preencha aqui no Killpy. A Stripe verifica as informações para habilitar as transferências.',
                      style: TextStyle(
                        color: DriverColors.muted,
                        fontSize: AppAppearance.fontSizeBodyCompact,
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize22),
                    if (_loadingSavedProfile) ...[
                      const LinearProgressIndicator(),
                      const SizedBox(height: AppAppearance.layoutSize12),
                      const Text(
                        'Carregando os dados salvos com segurança...',
                        style: TextStyle(color: DriverColors.muted),
                      ),
                      const SizedBox(height: AppAppearance.layoutSize16),
                    ],
                    if (_profileLoadFailed) ...[
                      _StatusCard(
                        icon: Icons.error_outline_rounded,
                        message:
                            _profileLoadError ??
                            'Não foi possível recuperar seus dados Connect salvos. Tente carregar novamente antes de continuar.',
                        isError: true,
                      ),
                      TextButton.icon(
                        onPressed: _loadingSavedProfile
                            ? null
                            : _loadSavedProfile,
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Carregar dados salvos novamente'),
                      ),
                      const SizedBox(height: AppAppearance.layoutSize12),
                    ],
                    if (_statusLoadError != null) ...[
                      _StatusCard(
                        icon: Icons.warning_amber_rounded,
                        message:
                            'Não foi possível atualizar o status da Stripe. Seus dados salvos foram mantidos; tente atualizar o status novamente.',
                        isError: false,
                      ),
                      TextButton.icon(
                        onPressed: _loadStripeStatus,
                        icon: const Icon(Icons.refresh_rounded),
                        label: const Text('Atualizar status da Stripe'),
                      ),
                      const SizedBox(height: AppAppearance.layoutSize12),
                    ],
                    if (_pendingConnectPayoutCount > 0) ...[
                      _StatusCard(
                        icon: Icons.account_balance_wallet_outlined,
                        message:
                            'Você tem ${_pendingConnectPayoutCount == 1 ? '1 corrida' : '$_pendingConnectPayoutCount corridas'} com R\$ ${(_pendingConnectPayoutAmountCents / 100).toStringAsFixed(2).replaceAll('.', ',')} aguardando a configuração da conta de recebimento Stripe.',
                      ),
                      const SizedBox(height: AppAppearance.layoutSize16),
                    ],
                    if (_error != null) ...[
                      _StatusCard(
                        icon: Icons.error_outline_rounded,
                        message: _error!,
                        isError: true,
                      ),
                      const SizedBox(height: AppAppearance.layoutSize16),
                    ],
                    if (_onboardingError != null) ...[
                      _StatusCard(
                        icon: Icons.error_outline_rounded,
                        message: _onboardingError!,
                        isError: true,
                      ),
                      const SizedBox(height: AppAppearance.layoutSize16),
                    ],
                    if (_connected) ...[
                      _StatusCard(
                        icon: _transfersEnabled
                            ? Icons.check_circle_outline
                            : Icons.hourglass_top_rounded,
                        message: _transfersEnabled
                            ? 'Conta Stripe conectada e pronta para receber transferências.'
                            : 'Conta criada. A Stripe ainda precisa analisar ou receber informações.',
                      ),
                      if (_requirementsDue.isNotEmpty) ...[
                        const SizedBox(height: AppAppearance.layoutSize12),
                        const Text(
                          'Informações ainda pendentes na Stripe:',
                          style: TextStyle(
                            fontWeight: AppAppearance.fontWeightBold,
                            color: DriverColors.ink,
                          ),
                        ),
                        const SizedBox(height: AppAppearance.layoutSize6),
                        for (final requirement in _requirementsDue)
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppAppearance.spacing4,
                            ),
                            child: Text(
                              '• ${stripeRequirementLabel(requirement)}',
                              style: const TextStyle(color: DriverColors.muted),
                            ),
                          ),
                      ],
                      _requirementSection(
                        'Pendências atrasadas',
                        _requirementsPastDue,
                      ),
                      _requirementSection(
                        'Informações em análise pela Stripe',
                        _requirementsPendingVerification,
                      ),
                      _requirementSection(
                        'Informações solicitadas para uma etapa futura',
                        _requirementsEventuallyDue,
                      ),
                      if (_requirementErrors.isNotEmpty) ...[
                        const SizedBox(height: AppAppearance.layoutSize12),
                        const Text(
                          'A Stripe encontrou estes problemas:',
                          style: TextStyle(
                            fontWeight: AppAppearance.fontWeightBold,
                            color: DriverColors.ink,
                          ),
                        ),
                        const SizedBox(height: AppAppearance.layoutSize6),
                        for (final error in _requirementErrors)
                          Padding(
                            padding: const EdgeInsets.only(
                              bottom: AppAppearance.spacing6,
                            ),
                            child: Text(
                              '• ${stripeRequirementLabel(error['requirement'] as String? ?? '')} ${error['reason'] ?? ''}',
                              style: const TextStyle(color: DriverColors.muted),
                            ),
                          ),
                      ],
                      if (_requiresHostedLiveness) ...[
                        const SizedBox(height: AppAppearance.layoutSize12),
                        OutlinedButton.icon(
                          onPressed: _submitting
                              ? null
                              : _openLivenessVerification,
                          icon: const Icon(Icons.face_retouching_natural),
                          label: const Text(
                            'Verificar identidade com a Stripe',
                          ),
                        ),
                        TextButton.icon(
                          onPressed:
                              _submitting ||
                                  _loadingSavedProfile ||
                                  _profileLoadFailed
                              ? null
                              : _submit,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Já concluí; atualizar status'),
                        ),
                      ],
                      const SizedBox(height: AppAppearance.layoutSize16),
                      OutlinedButton.icon(
                        onPressed: () => context.go('/provider/verification'),
                        icon: const Icon(Icons.description_outlined),
                        label: const Text(
                          'Continuar para documentos do motorista',
                        ),
                      ),
                      const SizedBox(height: AppAppearance.layoutSize24),
                    ],
                    const _SectionHeading('Contato para a conta Stripe'),
                    _field(
                      _contactPhone,
                      'Telefone com DDD',
                      keyboardType: TextInputType.phone,
                      validator: _validateBrazilianPhone,
                    ),
                    const _SectionHeading('Identidade'),
                    _field(
                      _givenName,
                      'Nome',
                      validator: (v) => _required(v, 'seu nome'),
                    ),
                    _field(
                      _surname,
                      'Sobrenome',
                      validator: (v) => _required(v, 'seu sobrenome'),
                    ),
                    TextFormField(
                      controller: _cpf,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(11),
                      ],
                      validator: (v) => _digits(v, 'o CPF', min: 11, max: 11),
                      decoration: const InputDecoration(
                        labelText: 'CPF',
                        prefixIcon: Icon(Icons.badge_outlined),
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize12),
                    adaptiveDateTimeField(
                      context: context,
                      label: 'Data de nascimento',
                      value: _dateOfBirth == null
                          ? 'Selecione'
                          : _dateString(_dateOfBirth!),
                      icon: Icons.calendar_month_outlined,
                      onTap: _chooseDateOfBirth,
                      nonAndroidField: OutlinedButton.icon(
                        onPressed: _chooseDateOfBirth,
                        icon: const Icon(Icons.calendar_month_outlined),
                        label: Text(
                          _dateOfBirth == null
                              ? 'Data de nascimento'
                              : _dateString(_dateOfBirth!),
                        ),
                        style: AppAppearance.outlinedButtonStyle(
                          minimumSize: const Size.fromHeight(
                            AppAppearance.layoutSize52,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize20),
                    const _SectionHeading('Exposição política'),
                    const Text(
                      'Você, familiar ou pessoa próxima ocupa ou já ocupou um cargo público importante?',
                      style: TextStyle(
                        color: DriverColors.muted,
                        fontSize: AppAppearance.fontSizeBody,
                      ),
                    ),
                    RadioGroup<String>(
                      groupValue: _politicalExposure,
                      onChanged: (value) {
                        if (!_submitting) {
                          setState(() => _politicalExposure = value);
                        }
                      },
                      child: const Column(
                        children: [
                          RadioListTile<String>(
                            contentPadding: EdgeInsets.zero,
                            value: 'none',
                            title: Text('Não'),
                          ),
                          RadioListTile<String>(
                            contentPadding: EdgeInsets.zero,
                            value: 'existing',
                            title: Text('Sim'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize12),
                    const _SectionHeading('Endereço residencial'),
                    const Text(
                      'Use a localização atual para sugerir o endereço e confira se corresponde à sua residência. Se não estiver em casa, edite os campos ou preencha manualmente.',
                      style: TextStyle(
                        color: DriverColors.muted,
                        fontSize: AppAppearance.fontSizeSmall,
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize8),
                    OutlinedButton.icon(
                      onPressed: _locatingAddress || _submitting
                          ? null
                          : _fillAddressFromLocation,
                      icon: _locatingAddress
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: AppAppearance.layoutSize2,
                              ),
                            )
                          : const Icon(Icons.my_location_rounded),
                      label: Text(
                        _locatingAddress
                            ? 'Localizando endereço...'
                            : 'Preencher pela localização atual',
                      ),
                    ),
                    if (_addressSuggestionMessage != null) ...[
                      const SizedBox(height: AppAppearance.layoutSize4),
                      Text(
                        _addressSuggestionMessage!,
                        style: const TextStyle(
                          color: DriverColors.muted,
                          fontSize: AppAppearance.fontSizeCaption,
                        ),
                      ),
                    ],
                    const SizedBox(height: AppAppearance.layoutSize8),
                    _field(
                      _addressLine,
                      'Rua ou avenida',
                      validator: (v) => _required(v, 'a rua'),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: _field(
                            _addressNumber,
                            'Número',
                            validator: (v) => _required(v, 'o número'),
                          ),
                        ),
                        const SizedBox(width: AppAppearance.layoutSize12),
                        Expanded(
                          child: _field(_complement, 'Complemento (opcional)'),
                        ),
                      ],
                    ),
                    _field(
                      _city,
                      'Cidade',
                      validator: (v) => _required(v, 'a cidade'),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: _field(
                            _state,
                            'UF',
                            maxLength: 2,
                            capitalization: TextCapitalization.characters,
                            validator: (v) => (v?.trim().length ?? 0) != 2
                                ? 'Informe a UF'
                                : null,
                          ),
                        ),
                        const SizedBox(width: AppAppearance.layoutSize12),
                        Expanded(
                          child: _field(
                            _postalCode,
                            'CEP',
                            keyboardType: TextInputType.number,
                            formatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(8),
                            ],
                            validator: (v) =>
                                _digits(v, 'o CEP', min: 8, max: 8),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppAppearance.layoutSize20),
                    const _SectionHeading('Conta bancária no Brasil'),
                    const Text(
                      'A conta deve estar em seu nome. Informe o código do banco, a agência e a conta.',
                      style: TextStyle(
                        color: DriverColors.muted,
                        fontSize: AppAppearance.fontSizeSmall,
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize10),
                    _field(
                      _bankCode,
                      'Código do banco (3 dígitos)',
                      keyboardType: TextInputType.number,
                      formatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(3),
                      ],
                      validator: (v) =>
                          _digits(v, 'o código do banco', min: 3, max: 3),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: _field(
                            _branch,
                            'Agência',
                            keyboardType: TextInputType.number,
                            formatters: [
                              FilteringTextInputFormatter.digitsOnly,
                              LengthLimitingTextInputFormatter(5),
                            ],
                            validator: (v) =>
                                _digits(v, 'a agência', min: 1, max: 5),
                          ),
                        ),
                        const SizedBox(width: AppAppearance.layoutSize12),
                        Expanded(
                          child: _field(
                            _accountNumber,
                            'Conta',
                            keyboardType: TextInputType.text,
                            capitalization: TextCapitalization.characters,
                            formatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'[A-Za-z0-9]'),
                              ),
                              LengthLimitingTextInputFormatter(20),
                            ],
                            validator: (v) => _accountCharacters(
                              v,
                              'o número da conta',
                              min: 1,
                              max: 20,
                            ),
                          ),
                        ),
                        const SizedBox(width: AppAppearance.layoutSize12),
                        SizedBox(
                          width: AppAppearance.layoutSize80,
                          child: _field(
                            _accountDigit,
                            'Dígito',
                            keyboardType: TextInputType.text,
                            capitalization: TextCapitalization.characters,
                            formatters: [
                              FilteringTextInputFormatter.allow(
                                RegExp(r'[A-Za-z0-9]'),
                              ),
                              LengthLimitingTextInputFormatter(2),
                            ],
                            validator: (v) => _accountCharacters(
                              v,
                              'o dígito',
                              min: 1,
                              max: 2,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppAppearance.layoutSize16),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: _consent,
                      onChanged: (value) =>
                          setState(() => _consent = value == true),
                      title: const Text(
                        'Autorizo o envio dos dados preenchidos à Stripe e, somente se ela exigir, de uma cópia dos documentos de identidade para verificar minha conta. Os originais permanecem no armazenamento privado do Killpy. Li e aceito o contrato da Stripe.',
                        style: TextStyle(
                          fontSize: AppAppearance.fontSizeSmall,
                          color: DriverColors.ink,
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
                    const SizedBox(height: AppAppearance.layoutSize16),
                    FilledButton.icon(
                      onPressed: _submitting ? null : _submit,
                      icon: _submitting
                          ? const SizedBox(
                              width: AppAppearance.layoutSize18,
                              height: AppAppearance.layoutSize18,
                              child: CircularProgressIndicator(
                                strokeWidth: AppAppearance.layoutSize2,
                              ),
                            )
                          : const Icon(Icons.lock_outline_rounded),
                      label: Text(
                        _submitting
                            ? 'Enviando com segurança…'
                            : 'Salvar e conectar',
                      ),
                      style: AppAppearance.filledButtonStyle(
                        minimumSize: const Size.fromHeight(
                          AppAppearance.layoutSize54,
                        ),
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize12),
                    const Text(
                      'CPF, endereço e dados bancários são criptografados no servidor. Os documentos enviados para análise ficam no armazenamento privado do Killpy.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: DriverColors.muted,
                        fontSize: AppAppearance.fontSizeCaption,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    String? Function(String?)? validator,
    TextInputType? keyboardType,
    int? maxLength,
    TextCapitalization capitalization = TextCapitalization.none,
    List<TextInputFormatter>? formatters,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: AppAppearance.spacing12),
      child: TextFormField(
        controller: controller,
        validator: validator,
        keyboardType: keyboardType,
        maxLength: maxLength,
        textCapitalization: capitalization,
        inputFormatters: formatters,
        decoration: InputDecoration(labelText: label),
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.title);
  final String title;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: AppAppearance.spacing10),
    child: Text(
      title,
      style: const TextStyle(
        fontSize: AppAppearance.fontSizeLarge,
        fontWeight: AppAppearance.fontWeightExtraBold,
        color: DriverColors.ink,
      ),
    ),
  );
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({
    required this.icon,
    required this.message,
    this.isError = false,
  });
  final IconData icon;
  final String message;
  final bool isError;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppAppearance.spacing14),
    decoration: BoxDecoration(
      color: isError ? DriverColors.errorSurface : DriverColors.surfaceLow,
      borderRadius: BorderRadius.circular(AppAppearance.radiusButton),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: isError ? DriverColors.error : DriverColors.primary),
        const SizedBox(width: AppAppearance.layoutSize10),
        Expanded(
          child: Text(
            message,
            style: TextStyle(
              color: isError ? DriverColors.error : DriverColors.ink,
              fontWeight: AppAppearance.fontWeightSemiBold,
            ),
          ),
        ),
      ],
    ),
  );
}
