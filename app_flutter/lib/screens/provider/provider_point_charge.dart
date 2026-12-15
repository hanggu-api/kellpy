import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import '../../theme/app_appearance.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../providers/auth_provider.dart';
import '../../services/provider_api.dart';
import '../../theme/provider_theme.dart';
import '../../utils/brazilian_currency_input_formatter.dart';
import '../../utils/perf_monitor.dart';
import '../../widgets/app_ui/app_dialog.dart';
import '../../widgets/app_ui/point_tender_selection_page.dart';
import '../../widgets/payment_method_info.dart';
import 'provider_home_bottom_nav.dart';

class ProviderPointChargeScreen extends StatefulWidget {
  final ProviderApi? api;
  final String? chargeId;

  const ProviderPointChargeScreen({super.key, this.api, this.chargeId});

  @override
  State<ProviderPointChargeScreen> createState() =>
      _ProviderPointChargeScreenState();
}

class _ProviderPointChargeScreenState extends State<ProviderPointChargeScreen> {
  static const _pendingChargeConflictMessage =
      'Já existe uma cobrança aguardando pagamento na maquininha.';
  final _amountController = TextEditingController(text: '0,00');
  final _descriptionController = TextEditingController();
  late final ProviderApi _api;
  late final bool _ownsApi;
  Timer? _pollTimer;
  Map<String, dynamic>? _charge;
  String? _error;
  String? _idempotencyKey;
  int? _submittedAmountCents;
  String? _submittedDescription;
  String? _submittedPointTender;
  bool _busy = false;
  bool _loadingExistingCharge = false;
  bool _pointReadinessLoading = false;
  bool _pointReadinessRequestInFlight = false;
  bool _pointReady = false;
  String _pointReadinessMessage = 'Verificando a configuração da maquininha...';
  String? _pointReadinessError;
  bool _paidSoundPlayed = false;

  @override
  void initState() {
    super.initState();
    _ownsApi = widget.api == null;
    _api =
        widget.api ??
        ProviderApi(token: () => context.read<AuthProvider>().token);
    if (widget.chargeId != null) {
      _loadingExistingCharge = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_loadExistingCharge());
      });
    } else {
      _pointReadinessLoading = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_loadPointReadiness());
      });
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _amountController.dispose();
    _descriptionController.dispose();
    if (_ownsApi) _api.dispose();
    super.dispose();
  }

  int get _amountCents =>
      int.tryParse(_amountController.text.replaceAll(RegExp(r'\D'), '')) ?? 0;

  bool get _terminalStatus =>
      ['PAID', 'FAILED', 'REFUNDED'].contains(_charge?['status']);

  String _errorMessage(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  Future<void> _loadPointReadiness() async {
    if (!mounted || _pointReadinessRequestInFlight) return;
    _pointReadinessRequestInFlight = true;
    setState(() {
      _pointReadinessLoading = true;
      _pointReadinessError = null;
    });
    try {
      final status = await _api.request(
        'GET',
        '/payments/mercadopago-point/provider/status',
      );
      if (status is! Map) {
        throw const FormatException('Resposta inválida da integração Point.');
      }
      if (status['configured'] != true) {
        _setPointNotReady('Integração Point indisponível.');
        return;
      }
      if (status['connected'] != true) {
        _setPointNotReady('Conecte sua conta Mercado Pago.');
        return;
      }

      final response = await _api.request(
        'GET',
        '/payment-accounts/me/terminals?context=driver',
      );
      if (response is! Map || response['devices'] is! List) {
        throw const FormatException('Não foi possível validar a maquininha.');
      }
      final devices = (response['devices'] as List)
          .whereType<Map>()
          .map((device) => Map<String, dynamic>.from(device))
          .toList();
      var selectedDeviceId =
          response['selectedDeviceId'] ?? status['pointDeviceId'];
      if (selectedDeviceId == null && devices.length == 1) {
        final onlyDeviceId = devices.single['id'];
        if (onlyDeviceId is String && onlyDeviceId.isNotEmpty) {
          await _api.request(
            'POST',
            '/payment-accounts/me/terminals/select?context=driver',
            {'deviceId': onlyDeviceId},
          );
          selectedDeviceId = onlyDeviceId;
        }
      }
      if (selectedDeviceId is! String || selectedDeviceId.isEmpty) {
        _setPointNotReady('Selecione uma maquininha Point.');
        return;
      }
      final selectedDevice = devices
          .where((device) => device['id'] == selectedDeviceId)
          .firstOrNull;
      if (selectedDevice == null) {
        _setPointNotReady('Atualize a lista da maquininha.');
        return;
      }
      final ready =
          status['pointReady'] == true &&
          selectedDevice['operatingMode'] == 'PDV';
      if (!ready) {
        _setPointNotReady('Ative o PDV e reinicie a maquininha.');
        return;
      }
      if (mounted) {
        setState(() {
          _pointReady = true;
          _pointReadinessMessage = 'Maquininha pronta para receber pagamentos.';
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _pointReady = false;
          _pointReadinessError = _errorMessage(error);
          _pointReadinessMessage = 'Não foi possível verificar a maquininha.';
        });
      }
    } finally {
      _pointReadinessRequestInFlight = false;
      if (mounted) setState(() => _pointReadinessLoading = false);
    }
  }

  void _setPointNotReady(String message) {
    if (!mounted) return;
    setState(() {
      _pointReady = false;
      _pointReadinessMessage = message;
    });
  }

  Future<void> _openPointSetup() async {
    await context.push('/provider/point');
    await _loadPointReadiness();
  }

  void _onInputChanged(String _) {
    if (_busy || _idempotencyKey == null) return;
    if (_submittedAmountCents != _amountCents ||
        _submittedDescription != _descriptionController.text.trim()) {
      _idempotencyKey = null;
      _submittedAmountCents = null;
      _submittedDescription = null;
      _submittedPointTender = null;
    }
  }

  String _newIdempotencyKey() {
    final random = math.Random.secure().nextInt(0x7fffffff);
    return 'manual-${DateTime.now().microsecondsSinceEpoch}-$random';
  }

  Future<void> _submitCharge() async {
    if (_busy) return;
    final amountCents = _amountCents;
    if (amountCents < 1 || amountCents > 10000000) {
      setState(
        () => _error = 'Informe um valor entre R\$ 0,01 e R\$ 100.000,00.',
      );
      return;
    }
    final selectedTender =
        _submittedPointTender ??
        await showPointTenderSelectionPage(context: context);
    if (selectedTender == null || !mounted) return;
    _idempotencyKey ??= _newIdempotencyKey();
    _submittedAmountCents ??= amountCents;
    _submittedDescription ??= _descriptionController.text.trim();
    _submittedPointTender ??= selectedTender;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _api.request(
        'POST',
        '/payments/mercadopago-point/provider/charges',
        {
          'amountCents': _submittedAmountCents,
          if (_submittedDescription!.isNotEmpty)
            'description': _submittedDescription,
          'pointTender': _submittedPointTender,
        },
        {'Idempotency-Key': _idempotencyKey!},
      );
      if (!mounted || result is! Map) return;
      _applyCharge(Map<String, dynamic>.from(result));
    } catch (error) {
      final message = _errorMessage(error);
      if (message == _pendingChargeConflictMessage) {
        try {
          final history = await _api.request(
            'GET',
            '/payments/mercadopago-point/provider/charges',
          );
          final charges = history is Map && history['charges'] is List
              ? (history['charges'] as List)
              : const [];
          final pendingCharge = charges
              .whereType<Map>()
              .map((item) => Map<String, dynamic>.from(item))
              .where((item) => item['status'] == 'PENDING')
              .firstOrNull;
          if (mounted && pendingCharge != null) {
            _applyCharge(pendingCharge);
            return;
          }
          if (mounted) {
            setState(() {
              _error =
                  '$message Atualize o histórico para localizar e cancelar a cobrança anterior.';
            });
          }
          return;
        } catch (historyError) {
          if (mounted) {
            setState(() {
              _error =
                  '$message Não foi possível recuperar a cobrança pendente: ${_errorMessage(historyError)}';
            });
          }
          return;
        }
      }
      if (message == 'O Mercado Pago recusou a cobrança na maquininha.') {
        _idempotencyKey = null;
        _submittedAmountCents = null;
        _submittedDescription = null;
        _submittedPointTender = null;
      }
      if (mounted) setState(() => _error = message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _applyCharge(Map<String, dynamic> charge) {
    final wasPaid = _charge?['status'] == 'PAID';
    setState(() {
      _charge = charge;
      _error = null;
    });
    if (!wasPaid && charge['status'] == 'PAID' && !_paidSoundPlayed) {
      _paidSoundPlayed = true;
      unawaited(SystemSound.play(SystemSoundType.alert));
    }
    if (_terminalStatus) {
      _pollTimer?.cancel();
      _pollTimer = null;
    } else {
      _startPolling();
    }
  }

  void _startPolling() {
    if (_pollTimer != null) return;
    _pollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
      PerfMonitor.countEvent('timer.payment.provider_point_charge_tick');
      _refreshCharge();
    });
  }

  Future<void> _refreshCharge() async {
    final charge = _charge;
    if (!mounted || _busy || charge == null) return;
    setState(() => _busy = true);
    try {
      final result = await _api.request(
        'GET',
        '/payments/mercadopago-point/provider/charges/${Uri.encodeComponent(charge['id'] as String)}',
      );
      if (mounted && result is Map) {
        _applyCharge(Map<String, dynamic>.from(result));
      }
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _loadExistingCharge() async {
    final chargeId = widget.chargeId;
    if (chargeId == null || !mounted || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _api.request(
        'GET',
        '/payments/mercadopago-point/provider/charges/${Uri.encodeComponent(chargeId)}',
      );
      if (mounted && result is Map) {
        _applyCharge(Map<String, dynamic>.from(result));
      }
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _loadingExistingCharge = false;
        });
      }
    }
  }

  Future<void> _cancelCharge() async {
    final charge = _charge;
    if (charge == null || _busy) return;
    final confirmed = await showAppFullscreenModal<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Cancelar cobrança?'),
        content: const Text(
          'Se a cobrança ainda não chegou à maquininha, o cancelamento é '
          'imediato. Se já chegou, o Mercado Pago pode recusar o cancelamento '
          'na hora; nesse caso, a ordem expira em até 5 minutos após a criação '
          'e o app acompanha até encerrar. Não é preciso desbloquear a '
          'maquininha manualmente.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Continuar aguardando'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const CancelActionLabel(
              'Cancelar cobrança',
              color: AppAppearance.paletteWhite,
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _api.request(
        'POST',
        '/payments/mercadopago-point/provider/charges/${Uri.encodeComponent(charge['id'] as String)}/cancel',
      );
      if (mounted && result is Map) {
        _applyCharge(Map<String, dynamic>.from(result));
      }
    } catch (error) {
      if (mounted) setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _startAnotherCharge() {
    _pollTimer?.cancel();
    setState(() {
      _charge = null;
      _error = null;
      _idempotencyKey = null;
      _submittedAmountCents = null;
      _submittedDescription = null;
      _submittedPointTender = null;
      _paidSoundPlayed = false;
      _amountController.text = '0,00';
      _descriptionController.clear();
    });
  }

  String _money(dynamic value) {
    final amount = num.tryParse('$value') ?? 0;
    final parts = amount.toStringAsFixed(2).split('.');
    final whole = parts[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => '.',
    );
    return 'R\$ $whole,${parts[1]}';
  }

  String _statusLabel(Map<String, dynamic> charge) {
    if (charge['status'] == 'PAID') return 'Pagamento confirmado';
    if (charge['canceledAt'] != null) return 'Cobrança cancelada';
    if (charge['status'] == 'REFUNDED') return 'Pagamento estornado';
    if (charge['status'] == 'FAILED') {
      return 'Pagamento não aprovado ou expirado';
    }
    return 'Aguardando pagamento na maquininha';
  }

  @override
  Widget build(BuildContext context) {
    final charge = _charge;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Cobrança avulsa'),
        leading: IconButton(
          tooltip: 'Voltar',
          onPressed: () => context.pop(),
          icon: const Icon(Icons.arrow_back),
        ),
        actions: [
          if (charge != null && !_terminalStatus)
            IconButton(
              tooltip: 'Atualizar pagamento',
              onPressed: _busy ? null : _refreshCharge,
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: AppAppearance.pageGutter(context),
                vertical: AppAppearance.spacing20,
              ),
              child: charge == null
                  ? widget.chargeId != null
                        ? _buildExistingChargeError(context)
                        : _buildForm(context)
                  : SingleChildScrollView(
                      child: _buildChargeStatus(context, charge),
                    ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: ProviderHomeBottomNav(
        selectedTab: 1,
        pointReady: _pointReady,
        onHomeTap: () => context.go('/provider/home'),
        onSocialTap: () => context.go('/provider/social'),
        onChargeTap: () {},
        onProfileTap: () => context.go('/provider/settings'),
      ),
    );
  }

  Widget _buildExistingChargeError(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_loadingExistingCharge || _busy)
          const Center(child: CircularProgressIndicator())
        else ...[
          _errorMessageCard(
            _error ?? 'Não foi possível consultar esta cobrança.',
          ),
          const SizedBox(height: AppAppearance.layoutSize12),
          FilledButton.icon(
            onPressed: _busy ? null : _loadExistingCharge,
            icon: const Icon(Icons.refresh),
            label: const Text('Tentar novamente'),
          ),
        ],
      ],
    ),
  );

  Widget _buildForm(BuildContext context) {
    if (_pointReadinessLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (!_pointReady) {
      return _buildPointSetupRequired(context);
    }
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PaymentMachineIcon(
            color: DriverColors.ink,
            size: AppAppearance.layoutSize48,
          ),
          const SizedBox(height: AppAppearance.layoutSize12),
          Text(
            'Digite o valor',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: AppAppearance.layoutSize24),
          TextField(
            controller: _amountController,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: const [BrazilianCurrencyInputFormatter()],
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.displaySmall?.copyWith(
              fontWeight: AppAppearance.fontWeightExtraBold,
              color: DriverColors.ink,
            ),
            decoration: const InputDecoration(
              prefixText: 'R\$ ',
              labelText: 'Valor da cobrança',
              border: OutlineInputBorder(),
            ),
            onChanged: _onInputChanged,
          ),
          const SizedBox(height: AppAppearance.layoutSize20),
          TextField(
            controller: _descriptionController,
            maxLength: 250,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Descrição (opcional)',
              hintText: 'Ex.: serviço ou produto',
              border: OutlineInputBorder(),
            ),
            onChanged: _onInputChanged,
          ),
          if (_error != null) ...[
            _errorMessageCard(_error!),
            const SizedBox(height: AppAppearance.layoutSize12),
          ],
          SizedBox(
            height: AppAppearance.layoutSize60,
            child: FilledButton.icon(
              onPressed: _busy ? null : _submitCharge,
              icon: _busy
                  ? const SizedBox(
                      width: AppAppearance.layoutSize20,
                      height: AppAppearance.layoutSize20,
                      child: CircularProgressIndicator(
                        strokeWidth: AppAppearance.layoutSize2,
                      ),
                    )
                  : PaymentMachineIcon(
                      color: Theme.of(context).colorScheme.onPrimary,
                    ),
              label: Text(
                _busy ? 'Enviando para a maquininha...' : 'Enviar cobrança',
              ),
            ),
          ),
          const SizedBox(height: AppAppearance.layoutSize8),
          Text(
            'O pagamento avulso não tem comissão da plataforma.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _buildPointSetupRequired(BuildContext context) =>
      SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: AppAppearance.layoutSize36),
            PaymentMachineIcon(
              color: _pointReadinessError == null
                  ? DriverColors.warning
                  : DriverColors.error,
              size: AppAppearance.layoutSize56,
            ),
            const SizedBox(height: AppAppearance.layoutSize16),
            Text(
              'Ajuste sua maquininha',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: AppAppearance.layoutSize12),
            Text(
              _pointReadinessError ?? _pointReadinessMessage,
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
            const SizedBox(height: AppAppearance.layoutSize24),
            SizedBox(
              height: AppAppearance.layoutSize56,
              child: FilledButton.icon(
                onPressed: _openPointSetup,
                icon: const Icon(Icons.settings),
                label: const Text('Ajustar agora'),
              ),
            ),
            if (_pointReadinessError != null) ...[
              const SizedBox(height: AppAppearance.layoutSize8),
              TextButton.icon(
                onPressed: _pointReadinessLoading ? null : _loadPointReadiness,
                icon: const Icon(Icons.refresh),
                label: const Text('Tentar novamente'),
              ),
            ],
          ],
        ),
      );

  Widget _buildChargeStatus(BuildContext context, Map<String, dynamic> charge) {
    final paid = charge['status'] == 'PAID';
    final canceled = charge['canceledAt'] != null;
    final terminal = _terminalStatus;
    final color = paid
        ? AppAppearance.colorFF168A4A
        : canceled || charge['status'] == 'FAILED'
        ? AppAppearance.appRed
        : DriverColors.primary;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: AppAppearance.layoutSize20),
        if (paid)
          Icon(
            Icons.check_circle,
            size: AppAppearance.layoutSize88,
            color: color,
          )
        else if (canceled)
          Icon(Icons.cancel, size: AppAppearance.layoutSize88, color: color)
        else
          PaymentMachineIcon(color: color, size: AppAppearance.layoutSize88),
        const SizedBox(height: AppAppearance.layoutSize16),
        Text(
          _money(charge['amount']),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.displaySmall?.copyWith(
            fontWeight: AppAppearance.fontWeightBlack,
            color: DriverColors.ink,
          ),
        ),
        if ((charge['description'] as String?)?.isNotEmpty == true) ...[
          const SizedBox(height: AppAppearance.layoutSize8),
          Text(
            charge['description'] as String,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ],
        const SizedBox(height: AppAppearance.layoutSize18),
        Text(
          _statusLabel(charge),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleLarge?.copyWith(
            color: color,
            fontWeight: AppAppearance.fontWeightBold,
          ),
        ),
        if (!terminal) ...[
          const SizedBox(height: AppAppearance.layoutSize14),
          if (paid)
            const Text(
              'A cobrança foi confirmada pelo Mercado Pago.',
              textAlign: TextAlign.center,
            )
          else if (canceled)
            const Text(
              'A maquininha já pode receber uma nova cobrança.',
              textAlign: TextAlign.center,
            )
          else if (charge['status'] == 'REFUNDED')
            const Text(
              'O Mercado Pago confirmou o estorno.',
              textAlign: TextAlign.center,
            )
          else
            _buildPendingGuidance(context),
        ],
        if (!terminal && _error == null) ...[
          const SizedBox(height: AppAppearance.layoutSize12),
          const Center(child: CircularProgressIndicator()),
        ],
        if (_error != null) ...[
          const SizedBox(height: AppAppearance.layoutSize16),
          _errorMessageCard(_error!),
          const SizedBox(height: AppAppearance.layoutSize8),
          OutlinedButton.icon(
            onPressed: _busy ? null : _refreshCharge,
            icon: const Icon(Icons.refresh),
            label: const Text('Tentar atualizar'),
          ),
        ],
        const SizedBox(height: AppAppearance.layoutSize20),
        if (terminal)
          SizedBox(
            height: AppAppearance.layoutSize56,
            child: FilledButton.icon(
              onPressed: _startAnotherCharge,
              icon: const Icon(Icons.add),
              label: const Text('Nova cobrança'),
            ),
          )
        else ...[
          SizedBox(
            height: AppAppearance.layoutSize56,
            child: OutlinedButton.icon(
              onPressed: _busy ? null : _cancelCharge,
              icon: const Icon(Icons.cancel_outlined),
              label: const CancelActionLabel('Cancelar cobrança'),
            ),
          ),
          const SizedBox(height: AppAppearance.layoutSize8),
          TextButton.icon(
            onPressed: _busy ? null : _refreshCharge,
            icon: const Icon(Icons.refresh),
            label: Text(_busy ? 'Atualizando...' : 'Atualizar status'),
          ),
        ],
      ],
    );
  }

  Widget _buildPendingGuidance(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppAppearance.spacing16),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline, color: colors.primary),
          const SizedBox(width: AppAppearance.layoutSize12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Se o cliente desistir',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: AppAppearance.layoutSize4),
                const Text(
                  'Toque em “Cancelar cobrança”. Se a ordem já chegou à '
                  'maquininha, o Mercado Pago pode não cancelá-la na hora: '
                  'ela expira em até 5 minutos após a criação. O app acompanha '
                  'a ordem automaticamente; não é preciso desbloquear a '
                  'maquininha manualmente.',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _errorMessageCard(String message) => Container(
    padding: const EdgeInsets.all(AppAppearance.spacing12),
    decoration: BoxDecoration(
      color: AppAppearance.colorFFFFF0F0,
      borderRadius: BorderRadius.circular(AppAppearance.radiusMedium),
    ),
    child: Text(
      message,
      style: TextStyle(color: AppAppearance.appRed),
      textAlign: TextAlign.center,
    ),
  );
}
