import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/pagarme_payment_service.dart';
import '../../theme/app_appearance.dart';

class PagarmeRecipientOnboardingScreen extends StatefulWidget {
  const PagarmeRecipientOnboardingScreen({super.key});

  @override
  State<PagarmeRecipientOnboardingScreen> createState() =>
      _PagarmeRecipientOnboardingScreenState();
}

class _PagarmeRecipientOnboardingScreenState
    extends State<PagarmeRecipientOnboardingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _controllers = <String, TextEditingController>{
    for (final key in const [
      'name',
      'email',
      'cpf',
      'birthdate',
      'monthlyIncome',
      'occupation',
      'phoneDdd',
      'phoneNumber',
      'street',
      'streetNumber',
      'complement',
      'neighborhood',
      'city',
      'state',
      'zipCode',
      'holderName',
      'bankCode',
      'branchNumber',
      'branchCheckDigit',
      'accountNumber',
      'accountCheckDigit',
    ])
      key: TextEditingController(),
  };
  late final PagarmePaymentService _payments;
  bool _loading = true;
  bool _saving = false;
  bool _available = false;
  bool _termsAccepted = false;
  bool _connected = false;
  bool _transactable = false;
  String? _status;
  String? _error;
  String _accountType = 'checking';

  TextEditingController _field(String key) => _controllers[key]!;

  @override
  void initState() {
    super.initState();
    _payments = PagarmePaymentService(() => context.read<AuthProvider>().token);
    unawaited(_load());
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    _payments.close();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final config = await _payments.publicConfig();
      if (config['enabled'] != true) {
        throw const PagarmePaymentException(
          'O recebimento por cartão ainda não está configurado.',
        );
      }
      final result = await _payments.recipientStatus();
      if (!mounted) return;
      setState(() {
        _available = true;
        _connected = result['connected'] == true;
        _transactable = result['transactable'] == true;
        _status = result['status'] is String
            ? result['status'] as String
            : null;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString().replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  String _digits(String key) => _field(key).text.replaceAll(RegExp(r'\D'), '');

  String? _required(String? value) =>
      (value?.trim().isNotEmpty ?? false) ? null : 'Campo obrigatório.';

  String? _validateCpf(String? value) =>
      _digits('cpf').length == 11 ? null : 'Informe um CPF válido.';

  String? _validateBirthdate(String? value) {
    final match = RegExp(r'^(\d{2})/(\d{2})/(\d{4})$').firstMatch(value ?? '');
    if (match == null) return 'Use o formato DD/MM/AAAA.';
    final day = int.parse(match.group(1)!);
    final month = int.parse(match.group(2)!);
    final year = int.parse(match.group(3)!);
    final date = DateTime(year, month, day);
    final adultCutoff = DateTime.now();
    final cutoffYear = adultCutoff.year - 18;
    final cutoff = DateTime(cutoffYear, adultCutoff.month, adultCutoff.day);
    if (date.year != year ||
        date.month != month ||
        date.day != day ||
        date.isAfter(cutoff)) {
      return 'Informe uma data válida. O titular deve ter 18 anos ou mais.';
    }
    return null;
  }

  String? _validateMonthlyIncome(String? value) {
    final amount = _monthlyIncomeCents();
    return amount != null && amount > 0
        ? null
        : 'Informe a renda mensal em reais.';
  }

  int? _monthlyIncomeCents() {
    final normalized = _field('monthlyIncome').text
        .replaceAll('.', '')
        .replaceAll(',', '.')
        .replaceAll(RegExp(r'[^0-9.]'), '');
    final amount = double.tryParse(normalized);
    return amount == null ? null : (amount * 100).round();
  }

  String? _validatePhone(String? value) =>
      _digits('phoneNumber').length >= 8 ? null : 'Telefone inválido.';

  String? _validateZip(String? value) =>
      _digits('zipCode').length == 8 ? null : 'CEP inválido.';

  String? _validateBankCode(String? value) => _digits('bankCode').length == 3
      ? null
      : 'Use o código bancário de 3 dígitos.';

  String? _validateAccountDigit(String? value) =>
      _digits('accountCheckDigit').isNotEmpty
      ? null
      : 'Informe o dígito da conta.';

  String _birthdateIso() {
    final parts = _field('birthdate').text.split('/');
    return '${parts[2]}-${parts[1]}-${parts[0]}';
  }

  String? _firstNameRequired(String? value) {
    if (value == null || value.trim().length < 2) {
      return 'Informe pelo menos 2 caracteres.';
    }
    return null;
  }

  Future<void> _submit() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    if (!_termsAccepted) {
      setState(
        () => _error = 'Aceite o compartilhamento dos dados para continuar.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final address = {
      'street': _field('street').text.trim(),
      'number': _field('streetNumber').text.trim(),
      'complement': _field('complement').text.trim(),
      'neighborhood': _field('neighborhood').text.trim(),
      'city': _field('city').text.trim(),
      'state': _field('state').text.trim().toUpperCase(),
      'zipCode': _digits('zipCode'),
    };
    final bankAccount = {
      'holderName': _field('holderName').text.trim(),
      'bankCode': _digits('bankCode'),
      'branchNumber': _digits('branchNumber'),
      'branchCheckDigit': _digits('branchCheckDigit'),
      'accountNumber': _digits('accountNumber'),
      'accountCheckDigit': _digits('accountCheckDigit'),
      'type': _accountType,
    };
    try {
      final result = await _payments.createRecipient({
        'name': _field('name').text.trim(),
        'email': _field('email').text.trim(),
        'cpf': _digits('cpf'),
        'birthdate': _birthdateIso(),
        'monthlyIncomeCents': _monthlyIncomeCents(),
        'occupation': _field('occupation').text.trim(),
        'phoneDdd': _digits('phoneDdd'),
        'phoneNumber': _digits('phoneNumber'),
        'address': address,
        'bankAccount': bankAccount,
        'termsAccepted': true,
      });
      if (!mounted) return;
      setState(() {
        _connected = result['connected'] == true;
        _transactable = result['transactable'] == true;
        _status = result['status'] is String
            ? result['status'] as String
            : null;
        _saving = false;
      });
      for (final controller in _controllers.values) {
        controller.clear();
      }
      setState(() => _termsAccepted = false);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Widget _textField(
    String key,
    String label, {
    String? Function(String?)? validator,
    TextInputType? keyboardType,
    List<TextInputFormatter>? formatters,
    int? maxLength,
    String? hint,
    bool required = true,
  }) {
    return TextFormField(
      controller: _field(key),
      validator: validator ?? (required ? _required : null),
      keyboardType: keyboardType,
      inputFormatters: formatters,
      maxLength: maxLength,
      textCapitalization: TextCapitalization.words,
      decoration: InputDecoration(labelText: label, hintText: hint),
    );
  }

  Widget _sectionTitle(String title) => Padding(
    padding: const EdgeInsets.only(
      top: AppAppearance.spacing20,
      bottom: AppAppearance.spacing8,
    ),
    child: Text(title, style: Theme.of(context).textTheme.titleMedium),
  );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Recebimentos Pagar.me'),
        leading: IconButton(
          tooltip: 'Voltar',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.pop(),
        ),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: EdgeInsets.fromLTRB(
                AppAppearance.pageGutter(context),
                AppAppearance.spacing16,
                AppAppearance.pageGutter(context),
                AppAppearance.spacing32,
              ),
              children: [
                if (_error != null)
                  Card(
                    color: AppAppearance.ridePaymentFailedSurface,
                    child: Padding(
                      padding: const EdgeInsets.all(AppAppearance.spacing16),
                      child: Text(_error!),
                    ),
                  ),
                if (!_available)
                  OutlinedButton.icon(
                    onPressed: () {
                      setState(() {
                        _loading = true;
                        _error = null;
                      });
                      unawaited(_load());
                    },
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Tentar novamente'),
                  )
                else if (_connected)
                  Card(
                    child: ListTile(
                      leading: Icon(
                        _transactable
                            ? Icons.check_circle_outline_rounded
                            : Icons.hourglass_top_rounded,
                        color: _transactable
                            ? AppAppearance.paletteGreen
                            : AppAppearance.paletteOrange,
                      ),
                      title: Text(
                        _transactable
                            ? 'Cadastro de recebimento ativo'
                            : 'Cadastro em análise no Pagar.me',
                      ),
                      subtitle: Text('Status: ${_status ?? 'indisponível'}'),
                    ),
                  )
                else ...[
                  const Text(
                    'Os dados cadastrais e bancários serão enviados diretamente ao Pagar.me para habilitar o recebimento das corridas pagas com cartão. O aplicativo não armazenará esses dados.',
                  ),
                  Form(
                    key: _formKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _sectionTitle('Dados pessoais'),
                        _textField(
                          'name',
                          'Nome completo',
                          validator: _firstNameRequired,
                        ),
                        _textField(
                          'email',
                          'E-mail',
                          keyboardType: TextInputType.emailAddress,
                          validator: (value) =>
                              value != null &&
                                  RegExp(
                                    r'^[^\s@]+@[^\s@]+\.[^\s@]+$',
                                  ).hasMatch(value)
                              ? null
                              : 'Informe um e-mail válido.',
                        ),
                        _textField(
                          'cpf',
                          'CPF',
                          keyboardType: TextInputType.number,
                          formatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(11),
                          ],
                          maxLength: 11,
                          validator: _validateCpf,
                        ),
                        _textField(
                          'birthdate',
                          'Data de nascimento',
                          keyboardType: TextInputType.datetime,
                          formatters: [
                            FilteringTextInputFormatter.allow(RegExp(r'[\d/]')),
                            LengthLimitingTextInputFormatter(10),
                          ],
                          hint: 'DD/MM/AAAA',
                          validator: _validateBirthdate,
                        ),
                        _textField(
                          'monthlyIncome',
                          'Renda mensal (R\$)',
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          validator: _validateMonthlyIncome,
                        ),
                        _textField('occupation', 'Ocupação'),
                        _sectionTitle('Contato'),
                        Row(
                          children: [
                            Expanded(
                              flex: 1,
                              child: _textField(
                                'phoneDdd',
                                'DDD',
                                keyboardType: TextInputType.phone,
                                formatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(2),
                                ],
                                maxLength: 2,
                              ),
                            ),
                            const SizedBox(width: AppAppearance.layoutSize12),
                            Expanded(
                              flex: 3,
                              child: _textField(
                                'phoneNumber',
                                'Celular',
                                keyboardType: TextInputType.phone,
                                formatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(9),
                                ],
                                maxLength: 9,
                                validator: _validatePhone,
                              ),
                            ),
                          ],
                        ),
                        _sectionTitle('Endereço'),
                        _textField(
                          'zipCode',
                          'CEP',
                          keyboardType: TextInputType.number,
                          formatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(8),
                          ],
                          maxLength: 8,
                          validator: _validateZip,
                        ),
                        _textField('street', 'Rua / avenida'),
                        _textField('streetNumber', 'Número'),
                        _textField(
                          'complement',
                          'Complemento',
                          required: false,
                        ),
                        _textField('neighborhood', 'Bairro'),
                        _textField('city', 'Cidade'),
                        _textField(
                          'state',
                          'UF',
                          formatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'[A-Za-z]'),
                            ),
                            LengthLimitingTextInputFormatter(2),
                          ],
                          validator: (value) =>
                              value != null &&
                                  RegExp(r'^[A-Za-z]{2}$').hasMatch(value)
                              ? null
                              : 'Informe a UF com duas letras.',
                        ),
                        _sectionTitle('Conta para recebimento'),
                        _textField('holderName', 'Nome do titular da conta'),
                        _textField(
                          'bankCode',
                          'Código do banco',
                          keyboardType: TextInputType.number,
                          formatters: [
                            FilteringTextInputFormatter.digitsOnly,
                            LengthLimitingTextInputFormatter(3),
                          ],
                          maxLength: 3,
                          validator: _validateBankCode,
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: _textField(
                                'branchNumber',
                                'Agência',
                                keyboardType: TextInputType.number,
                                formatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                              ),
                            ),
                            const SizedBox(width: AppAppearance.layoutSize12),
                            SizedBox(
                              width: AppAppearance.layoutSize90,
                              child: _textField(
                                'branchCheckDigit',
                                'Dígito',
                                keyboardType: TextInputType.number,
                                formatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(2),
                                ],
                                required: false,
                              ),
                            ),
                          ],
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: _textField(
                                'accountNumber',
                                'Número da conta',
                                keyboardType: TextInputType.number,
                                formatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                ],
                              ),
                            ),
                            const SizedBox(width: AppAppearance.layoutSize12),
                            SizedBox(
                              width: AppAppearance.layoutSize90,
                              child: _textField(
                                'accountCheckDigit',
                                'Dígito',
                                keyboardType: TextInputType.number,
                                formatters: [
                                  FilteringTextInputFormatter.digitsOnly,
                                  LengthLimitingTextInputFormatter(2),
                                ],
                                validator: _validateAccountDigit,
                              ),
                            ),
                          ],
                        ),
                        DropdownButtonFormField<String>(
                          initialValue: _accountType,
                          decoration: const InputDecoration(
                            labelText: 'Tipo de conta',
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: 'checking',
                              child: Text('Conta corrente'),
                            ),
                            DropdownMenuItem(
                              value: 'savings',
                              child: Text('Poupança'),
                            ),
                          ],
                          onChanged: _saving
                              ? null
                              : (value) {
                                  if (value != null) {
                                    setState(() => _accountType = value);
                                  }
                                },
                        ),
                        const SizedBox(height: AppAppearance.layoutSize8),
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          value: _termsAccepted,
                          onChanged: _saving
                              ? null
                              : (value) => setState(
                                  () => _termsAccepted = value ?? false,
                                ),
                          title: const Text(
                            'Autorizo o envio dos meus dados ao Pagar.me para análise e recebimento dos pagamentos.',
                          ),
                          controlAffinity: ListTileControlAffinity.leading,
                        ),
                        const SizedBox(height: AppAppearance.layoutSize12),
                        SizedBox(
                          height: AppAppearance.layoutSize52,
                          child: FilledButton.icon(
                            onPressed: _saving ? null : _submit,
                            icon: _saving
                                ? const SizedBox.square(
                                    dimension: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: AppAppearance.layoutSize2,
                                    ),
                                  )
                                : const Icon(Icons.lock_outline_rounded),
                            label: Text(
                              _saving
                                  ? 'Enviando cadastro...'
                                  : 'Enviar cadastro seguro',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
    );
  }
}
