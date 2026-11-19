import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/pagarme_payment_service.dart';
import '../../theme/app_appearance.dart';
import '../../theme/brand_theme.dart';
import '../../widgets/screen_layout_body.dart';
import '../../widgets/skeleton.dart';

class PagarmeCardManagementScreen extends StatefulWidget {
  const PagarmeCardManagementScreen({super.key});

  @override
  State<PagarmeCardManagementScreen> createState() =>
      _PagarmeCardManagementScreenState();
}

class _PagarmeCardManagementScreenState
    extends State<PagarmeCardManagementScreen> {
  final _formKey = GlobalKey<FormState>();
  final _number = TextEditingController();
  final _holderName = TextEditingController();
  final _expirationMonth = TextEditingController();
  final _expirationYear = TextEditingController();
  final _securityCode = TextEditingController();
  late final PagarmePaymentService _payments;
  bool _loading = true;
  bool _saving = false;
  bool _removing = false;
  bool _available = false;
  String? _publicKey;
  Map<String, dynamic>? _card;
  String? _error;

  @override
  void initState() {
    super.initState();
    _payments = PagarmePaymentService(() => context.read<AuthProvider>().token);
    unawaited(_load());
  }

  @override
  void dispose() {
    _number.dispose();
    _holderName.dispose();
    _expirationMonth.dispose();
    _expirationYear.dispose();
    _securityCode.dispose();
    _payments.close();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final config = await _payments.publicConfig();
      if (config['enabled'] != true || config['publicKey'] is! String) {
        throw const PagarmePaymentException(
          'O pagamento com cartão ainda não está disponível.',
        );
      }
      final cardResponse = await _payments.getCard();
      final cards = cardResponse['cards'];
      if (!mounted) return;
      setState(() {
        _available = true;
        _publicKey = config['publicKey'] as String;
        _card = cards is List && cards.isNotEmpty && cards.first is Map
            ? Map<String, dynamic>.from(cards.first as Map)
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

  String? _validateNumber(String? value) {
    final digits = (value ?? '').replaceAll(RegExp(r'\D'), '');
    return digits.length >= 13 && digits.length <= 19
        ? null
        : 'Informe o número completo do cartão.';
  }

  String? _validateMonth(String? value) {
    final month = int.tryParse(value ?? '');
    return month != null && month >= 1 && month <= 12 ? null : 'Mês inválido.';
  }

  String? _validateYear(String? value) {
    final year = int.tryParse(value ?? '');
    if (year == null || year < 0 || year > 99) return 'Ano inválido.';
    final month = int.tryParse(_expirationMonth.text);
    final fullYear = 2000 + year;
    final now = DateTime.now();
    if (month != null &&
        DateTime(fullYear, month).isBefore(DateTime(now.year, now.month))) {
      return 'O cartão está vencido.';
    }
    return null;
  }

  Future<void> _saveCard() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final publicKey = _publicKey;
    if (publicKey == null) {
      setState(
        () => _error = 'O cadastro seguro do cartão não está configurado.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final token = await _payments.tokenizeCard(
        publicKey: publicKey,
        number: _number.text.replaceAll(RegExp(r'\D'), ''),
        holderName: _holderName.text.trim(),
        expirationMonth: int.parse(_expirationMonth.text),
        expirationYear: 2000 + int.parse(_expirationYear.text),
        securityCode: _securityCode.text,
      );
      _number.clear();
      _securityCode.clear();
      _holderName.clear();
      _expirationMonth.clear();
      _expirationYear.clear();
      final result = await _payments.saveCard(
        token: token,
        idempotencyKey: 'pagarme-card-${DateTime.now().microsecondsSinceEpoch}',
      );
      final savedCard = result['card'];
      if (!mounted) return;
      setState(() {
        _card = savedCard is Map ? Map<String, dynamic>.from(savedCard) : null;
        _saving = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cartão salvo com segurança.')),
      );
      context.pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = error.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      _securityCode.clear();
    }
  }

  Future<void> _removeCard() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remover cartão?'),
        content: const Text(
          'O cartão será removido da carteira segura deste passageiro.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Manter cartão'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remover'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() {
      _removing = true;
      _error = null;
    });
    try {
      await _payments.removeCard();
      if (!mounted) return;
      setState(() {
        _card = null;
        _removing = false;
      });
      context.pop(true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _removing = false;
        _error = error.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Widget _textField({
    required String label,
    required TextEditingController controller,
    String? Function(String?)? validator,
    TextInputType? keyboardType,
    List<TextInputFormatter>? inputFormatters,
    int? maxLength,
    bool obscureText = false,
    String? hint,
    TextCapitalization textCapitalization = TextCapitalization.words,
  }) {
    return TextFormField(
      controller: controller,
      validator: validator,
      keyboardType: keyboardType,
      inputFormatters: inputFormatters,
      maxLength: maxLength,
      obscureText: obscureText,
      textCapitalization: textCapitalization,
      decoration: InputDecoration(labelText: label, hintText: hint),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: BrandColors.background,
      appBar: AppBar(
        title: const Text('Cartão de crédito'),
        leading: IconButton(
          tooltip: 'Voltar',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => context.pop(),
        ),
      ),
      body: ScreenLayoutBody(
        screenKey: 'client_card_registration',
        tokenProvider: () => context.read<AuthProvider>().token,
        loadingWidget: const ClientScreenSkeleton(itemCount: 1),
        renderScreenTitle: false,
        useChildWhenUnconfigured: true,
        child: _loading
            ? const Center(child: ClientListCardSkeletonList(itemCount: 1))
            : ListView(
                padding: EdgeInsets.fromLTRB(
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing16,
                  AppAppearance.pageGutter(context),
                  AppAppearance.spacing32,
                ),
                children: [
                  if (_error != null) ...[
                    Card(
                      color: AppAppearance.ridePaymentFailedSurface,
                      child: Padding(
                        padding: const EdgeInsets.all(AppAppearance.spacing16),
                        child: Text(_error!),
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize12),
                  ],
                  if (!_available) ...[
                    OutlinedButton.icon(
                      onPressed: _loading
                          ? null
                          : () {
                              setState(() {
                                _loading = true;
                                _error = null;
                              });
                              unawaited(_load());
                            },
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('Tentar novamente'),
                    ),
                  ] else if (_card case final card?) ...[
                    Card(
                      child: ListTile(
                        leading: const Icon(
                          Icons.credit_card_rounded,
                          color: BrandColors.primary,
                        ),
                        title: Text('Cartão •••• ${card['last4'] ?? '----'}'),
                        subtitle: Text(
                          '${card['brand'] ?? 'Crédito'} salvo com segurança',
                        ),
                      ),
                    ),
                    const SizedBox(height: AppAppearance.layoutSize12),
                    FilledButton.icon(
                      onPressed: _removing ? null : _removeCard,
                      icon: _removing
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(
                                strokeWidth: AppAppearance.layoutSize2,
                              ),
                            )
                          : const Icon(Icons.delete_outline_rounded),
                      label: Text(
                        _removing ? 'Removendo...' : 'Remover cartão',
                      ),
                    ),
                  ] else ...[
                    const Text(
                      'Os dados do cartão são tokenizados diretamente pelo Pagar.me. O aplicativo e o servidor não armazenam o número nem o código de segurança.',
                    ),
                    const SizedBox(height: AppAppearance.layoutSize20),
                    Form(
                      key: _formKey,
                      child: AutofillGroup(
                        child: Column(
                          children: [
                            _textField(
                              label: 'Número do cartão',
                              controller: _number,
                              validator: _validateNumber,
                              keyboardType: TextInputType.number,
                              inputFormatters: [
                                FilteringTextInputFormatter.digitsOnly,
                                LengthLimitingTextInputFormatter(19),
                              ],
                              maxLength: 19,
                              hint: 'Apenas números',
                            ),
                            const SizedBox(height: AppAppearance.layoutSize12),
                            _textField(
                              label: 'Nome impresso no cartão',
                              controller: _holderName,
                              validator: (value) =>
                                  (value?.trim().length ?? 0) >= 2
                                  ? null
                                  : 'Informe o nome do titular.',
                              textCapitalization: TextCapitalization.characters,
                              inputFormatters: [
                                FilteringTextInputFormatter.allow(
                                  RegExp(r"[A-Za-zÀ-ÿ\s'-]"),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppAppearance.layoutSize12),
                            Row(
                              children: [
                                Expanded(
                                  child: _textField(
                                    label: 'Mês',
                                    controller: _expirationMonth,
                                    validator: _validateMonth,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                      LengthLimitingTextInputFormatter(2),
                                    ],
                                    maxLength: 2,
                                    hint: 'MM',
                                  ),
                                ),
                                const SizedBox(
                                  width: AppAppearance.layoutSize12,
                                ),
                                Expanded(
                                  child: _textField(
                                    label: 'Ano',
                                    controller: _expirationYear,
                                    validator: _validateYear,
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                      LengthLimitingTextInputFormatter(2),
                                    ],
                                    maxLength: 2,
                                    hint: 'AA',
                                  ),
                                ),
                                const SizedBox(
                                  width: AppAppearance.layoutSize12,
                                ),
                                Expanded(
                                  child: _textField(
                                    label: 'CVV',
                                    controller: _securityCode,
                                    validator: (value) =>
                                        value != null &&
                                            RegExp(r'^\d{3,4}$').hasMatch(value)
                                        ? null
                                        : 'CVV inválido.',
                                    keyboardType: TextInputType.number,
                                    inputFormatters: [
                                      FilteringTextInputFormatter.digitsOnly,
                                      LengthLimitingTextInputFormatter(4),
                                    ],
                                    maxLength: 4,
                                    obscureText: true,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: AppAppearance.layoutSize16),
                            SizedBox(
                              width: double.infinity,
                              height: AppAppearance.layoutSize52,
                              child: FilledButton.icon(
                                onPressed: _saving ? null : _saveCard,
                                icon: _saving
                                    ? const SizedBox.square(
                                        dimension: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth:
                                              AppAppearance.layoutSize2,
                                        ),
                                      )
                                    : const Icon(Icons.lock_outline_rounded),
                                label: Text(
                                  _saving ? 'Validando...' : 'Salvar cartão',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}
