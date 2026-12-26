import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../providers/service_provider.dart';
import '../../theme/app_appearance.dart';
import '../../widgets/ride_debt_pix_payment_dialog.dart';

Future<bool?> openClientRideDebtPaymentScreen({
  required BuildContext context,
  required ServiceProvider service,
  bool returnHomeOnCompletion = false,
}) async {
  final snapshot = await service.getRideDebts();
  if (!context.mounted) return null;
  final debts = snapshot['debts'];
  if (debts is! List) {
    throw const FormatException(
      'Não foi possível verificar as taxas de cancelamento.',
    );
  }
  if (debts.isEmpty) return true;

  return Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => ClientRideDebtPaymentScreen(
        service: service,
        initialSnapshot: snapshot,
        returnHomeOnCompletion: returnHomeOnCompletion,
      ),
    ),
  );
}

class ClientRideDebtPaymentScreen extends StatefulWidget {
  const ClientRideDebtPaymentScreen({
    super.key,
    required this.service,
    required this.initialSnapshot,
    this.returnHomeOnCompletion = false,
  });

  final ServiceProvider service;
  final Map<String, dynamic> initialSnapshot;
  final bool returnHomeOnCompletion;

  @override
  State<ClientRideDebtPaymentScreen> createState() =>
      _ClientRideDebtPaymentScreenState();
}

class _ClientRideDebtPaymentScreenState
    extends State<ClientRideDebtPaymentScreen>
    with WidgetsBindingObserver {
  List<Map<String, dynamic>> _debts = const [];
  Map<String, dynamic>? _currentDebt;
  Map<String, dynamic>? _payment;
  Timer? _pollTimer;
  String? _error;
  String? _cachedQrImageBase64;
  ImageProvider<Object>? _qrImageProvider;
  bool _loading = true;
  bool _creatingPayment = false;
  bool _checkingPayment = false;
  bool _showingPaymentCheck = false;
  bool _paymentComplete = false;
  bool _completionPopScheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_applySnapshot(widget.initialSnapshot));
    });
  }

  @override
  void dispose() {
    _stopPolling();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_payment != null) unawaited(_checkPaymentStatus());
    } else {
      _stopPolling();
    }
  }

  Future<void> _applySnapshot(Map<String, dynamic> snapshot) async {
    try {
      final debts = _parseDebts(snapshot['debts']);
      if (!mounted) return;
      if (debts.isEmpty) {
        _markPaymentComplete();
        return;
      }

      setState(() {
        _debts = debts;
        _currentDebt = debts.first;
        _loading = false;
      });
      await _createPayment(debts.first);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _errorMessage(error);
      });
    }
  }

  List<Map<String, dynamic>> _parseDebts(Object? rawDebts) {
    if (rawDebts is! List) {
      throw const FormatException(
        'Não foi possível ler as taxas de cancelamento.',
      );
    }
    return rawDebts
        .map((rawDebt) {
          if (rawDebt is! Map) {
            throw const FormatException(
              'A resposta das taxas de cancelamento é inválida.',
            );
          }
          final debt = Map<String, dynamic>.from(rawDebt);
          final amountCents = debt['amountCents'];
          if (amountCents is! num || amountCents <= 0) {
            throw const FormatException(
              'O valor da taxa de cancelamento é inválido.',
            );
          }
          return debt;
        })
        .toList(growable: false);
  }

  Future<void> _createPayment(Map<String, dynamic> debt) async {
    if (!mounted || _creatingPayment) return;
    final creditorProviderId = debt['creditorProviderId'];
    if (creditorProviderId is! String || creditorProviderId.isEmpty) {
      setState(() {
        _error = 'Não foi possível identificar o motorista credor da taxa.';
      });
      return;
    }

    setState(() {
      _creatingPayment = true;
      _payment = null;
      _error = null;
    });
    var paidImmediately = false;
    var shouldPoll = false;
    try {
      final response = await widget.service.createRideDebtPixPayment(
        creditorProviderId: creditorProviderId,
        idempotencyKey:
            'ride-debt-client:${DateTime.now().microsecondsSinceEpoch}',
      );
      final rawPayment = response['payment'];
      if (rawPayment is! Map) {
        throw const FormatException('Resposta inválida ao gerar o Pix.');
      }
      final payment = Map<String, dynamic>.from(rawPayment);
      final paymentId = payment['id'];
      if (paymentId is! String || paymentId.isEmpty) {
        throw const FormatException('O pagamento Pix não retornou um ID.');
      }
      final status = payment['status'];
      paidImmediately = status == 'PAID';
      shouldPoll = status == 'PENDING' || status == 'PROCESSING';
      if (!mounted) return;
      setState(() => _payment = payment);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = _errorMessage(error));
    } finally {
      if (mounted) setState(() => _creatingPayment = false);
    }

    if (paidImmediately) {
      await _refreshOutstandingDebts();
    } else if (shouldPoll) {
      _startPolling();
    }
  }

  Future<void> _refreshOutstandingDebts() async {
    if (!mounted || _loading) return;
    _stopPolling();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final response = await widget.service.getRideDebts();
      final debts = _parseDebts(response['debts']);
      if (!mounted) return;
      if (debts.isEmpty) {
        setState(() {
          _debts = const [];
          _currentDebt = null;
          _payment = null;
          _loading = false;
          _paymentComplete = true;
        });
        _scheduleReturnHome();
        return;
      }
      setState(() {
        _debts = debts;
        _currentDebt = debts.first;
        _payment = null;
        _loading = false;
      });
      await _createPayment(debts.first);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = _errorMessage(error);
      });
    }
  }

  void _markPaymentComplete() {
    setState(() {
      _loading = false;
      _paymentComplete = true;
    });
    _scheduleReturnHome();
  }

  void _scheduleReturnHome() {
    if (!widget.returnHomeOnCompletion || _completionPopScheduled) return;
    _completionPopScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop(true);
    });
  }

  void _startPolling() {
    _stopPolling();
    if (WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _pollTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(_checkPaymentStatus()),
    );
  }

  void _stopPolling() {
    _pollTimer?.cancel();
    _pollTimer = null;
  }

  Future<void> _checkPaymentStatus({bool showProgress = false}) async {
    final paymentId = _payment?['id'];
    if (paymentId is! String ||
        paymentId.isEmpty ||
        _checkingPayment ||
        _loading) {
      return;
    }
    _checkingPayment = true;
    if (showProgress) {
      setState(() {
        _showingPaymentCheck = true;
        _error = null;
      });
    }
    var paid = false;
    var shouldStopPolling = false;
    try {
      final response = await widget.service.getRideDebtPayment(paymentId);
      final rawPayment = response['payment'];
      if (rawPayment is! Map) {
        throw const FormatException(
          'Resposta inválida ao consultar o pagamento Pix.',
        );
      }
      final payment = Map<String, dynamic>.from(rawPayment);
      paid = payment['status'] == 'PAID';
      shouldStopPolling =
          payment['status'] == 'FAILED' || payment['status'] == 'REFUNDED';
      if (mounted && !_hasSamePaymentPresentation(_payment, payment)) {
        setState(() => _payment = payment);
      }
    } catch (error) {
      if (!mounted) return;
      final message = _errorMessage(error);
      if (_error != message) setState(() => _error = message);
    } finally {
      _checkingPayment = false;
      if (mounted && showProgress) {
        setState(() => _showingPaymentCheck = false);
      }
    }

    if (paid) {
      await _refreshOutstandingDebts();
    } else if (shouldStopPolling) {
      _stopPolling();
    }
  }

  String _errorMessage(Object error) =>
      error.toString().replaceFirst('Exception: ', '');

  bool _hasSamePaymentPresentation(
    Map<String, dynamic>? current,
    Map<String, dynamic> updated,
  ) {
    if (current == null) return false;
    const visibleFields = [
      'id',
      'status',
      'qrCode',
      'qrCodeBase64',
      'amountCents',
      'expiresAt',
    ];
    return visibleFields.every((field) => current[field] == updated[field]);
  }

  int get _totalOutstandingCents => _debts.fold<int>(
    0,
    (total, debt) => total + (debt['amountCents'] as num).toInt(),
  );

  Widget _buildQrImage() {
    final encoded = _payment?['qrCodeBase64'];
    if (encoded is! String || encoded.isEmpty) {
      _cachedQrImageBase64 = null;
      _qrImageProvider = null;
      return const Icon(Icons.qr_code_2_rounded, size: 176);
    }
    if (_cachedQrImageBase64 != encoded) {
      _cachedQrImageBase64 = encoded;
      try {
        final base64Data = encoded.contains(',')
            ? encoded.substring(encoded.indexOf(',') + 1)
            : encoded;
        _qrImageProvider = MemoryImage(base64Decode(base64Data));
      } on FormatException {
        _qrImageProvider = null;
      }
    }
    final imageProvider = _qrImageProvider;
    if (imageProvider == null) {
      return const Icon(Icons.qr_code_2_rounded, size: 176);
    }
    return Image(
      key: const ValueKey('client-ride-debt-qr-image'),
      image: imageProvider,
      width: 220,
      height: 220,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      errorBuilder: (_, _, _) => const Icon(Icons.qr_code_2_rounded, size: 176),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currentIndex = _currentDebt == null
        ? 0
        : _debts.indexOf(_currentDebt!) + 1;
    final creditorName = _currentDebt?['creditorName'];
    final paymentStatus = _payment?['status'] as String? ?? 'PROCESSING';
    final qrCode = _payment?['qrCode'] as String?;
    final isPaymentFailed =
        paymentStatus == 'FAILED' || paymentStatus == 'REFUNDED';

    return Scaffold(
      key: const ValueKey('client-ride-debt-payment-screen'),
      appBar: AppBar(title: const Text('Taxa de cancelamento')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: _loading && _debts.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : _paymentComplete
                ? _buildCompletedState(context)
                : Column(
                    children: [
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.all(20),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Pague a taxa pendente para pedir outra corrida.',
                                style: theme.textTheme.titleLarge,
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 16),
                              Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    children: [
                                      const Text('Total pendente'),
                                      const SizedBox(height: 4),
                                      Text(
                                        'R\$ ${formatRideDebtAmount(_totalOutstandingCents)}',
                                        key: const ValueKey(
                                          'client-ride-debt-total',
                                        ),
                                        style: theme.textTheme.headlineMedium
                                            ?.copyWith(
                                              fontWeight:
                                                  AppAppearance.fontWeightBold,
                                            ),
                                      ),
                                      if (_debts.length > 1) ...[
                                        const SizedBox(height: 8),
                                        Text(
                                          'Taxa $currentIndex de ${_debts.length}',
                                          style: theme.textTheme.bodyMedium,
                                        ),
                                      ],
                                      if (creditorName is String)
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            top: 4,
                                          ),
                                          child: Text(
                                            'Motorista: $creditorName',
                                            textAlign: TextAlign.center,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 20),
                              if (_creatingPayment || _loading)
                                const Center(
                                  child: Padding(
                                    padding: EdgeInsets.all(24),
                                    child: CircularProgressIndicator(),
                                  ),
                                )
                              else if (_payment != null) ...[
                                Center(child: _buildQrImage()),
                                if (qrCode == null || qrCode.isEmpty)
                                  const Text(
                                    'O código Pix está sendo preparado. O status será atualizado automaticamente.',
                                    textAlign: TextAlign.center,
                                  ),
                                if (qrCode != null && qrCode.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  SelectableText(
                                    qrCode,
                                    key: const ValueKey(
                                      'client-ride-debt-pix-code',
                                    ),
                                    textAlign: TextAlign.center,
                                    maxLines: 4,
                                  ),
                                  const SizedBox(height: 8),
                                  OutlinedButton.icon(
                                    onPressed: () async {
                                      await Clipboard.setData(
                                        ClipboardData(text: qrCode),
                                      );
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(
                                        context,
                                      ).showSnackBar(
                                        const SnackBar(
                                          content: Text('Código Pix copiado.'),
                                        ),
                                      );
                                    },
                                    icon: const Icon(Icons.copy_rounded),
                                    label: const Text('Copiar código Pix'),
                                  ),
                                ],
                                const SizedBox(height: 12),
                                Text(
                                  'Status: ${rideDebtPaymentStatusLabel(paymentStatus)}',
                                  key: const ValueKey(
                                    'client-ride-debt-payment-status',
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                              if (_error != null) ...[
                                const SizedBox(height: 12),
                                Text(
                                  _error!,
                                  key: const ValueKey(
                                    'client-ride-debt-payment-error',
                                  ),
                                  style: TextStyle(
                                    color: theme.colorScheme.error,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                      if (_payment != null || _error != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
                          child: SizedBox(
                            width: double.infinity,
                            height: 52,
                            child: FilledButton(
                              onPressed:
                                  _showingPaymentCheck || _creatingPayment
                                  ? null
                                  : isPaymentFailed
                                  ? _refreshOutstandingDebts
                                  : _payment == null
                                  ? () {
                                      final debt = _currentDebt;
                                      if (debt != null) {
                                        unawaited(_createPayment(debt));
                                      }
                                    }
                                  : () => unawaited(
                                      _checkPaymentStatus(showProgress: true),
                                    ),
                              child: Text(
                                _showingPaymentCheck
                                    ? 'Consultando pagamento...'
                                    : isPaymentFailed
                                    ? 'Gerar novo Pix'
                                    : _payment == null
                                    ? 'Tentar gerar Pix'
                                    : 'Já paguei, consultar',
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildCompletedState(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            Icons.check_circle_rounded,
            size: 72,
            color: theme.colorScheme.primary,
          ),
          const SizedBox(height: 16),
          Text(
            'Taxas pagas',
            style: theme.textTheme.headlineSmall,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 8),
          const Text(
            'Volte ao formulário e toque em “Pedir corrida” para continuar.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: FilledButton(
              key: const ValueKey('client-ride-debt-return-to-request'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Voltar para pedir corrida'),
            ),
          ),
        ],
      ),
    );
  }
}
