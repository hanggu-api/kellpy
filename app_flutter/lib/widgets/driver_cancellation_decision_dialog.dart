import 'dart:async';

import 'package:flutter/material.dart';

class DriverCancellationDecisionDialog extends StatefulWidget {
  const DriverCancellationDecisionDialog({
    super.key,
    required this.retryAt,
    this.title = 'O motorista cancelou a viagem',
    this.description =
        'Você pode cancelar a viagem ou buscar outro motorista agora.',
    this.pendingFeeCents = 0,
    @visibleForTesting this.now,
  });

  final DateTime retryAt;
  final String title;
  final String description;
  final int pendingFeeCents;
  @visibleForTesting
  final DateTime Function()? now;

  @override
  State<DriverCancellationDecisionDialog> createState() =>
      _DriverCancellationDecisionDialogState();
}

class _DriverCancellationDecisionDialogState
    extends State<DriverCancellationDecisionDialog> {
  late int _remainingSeconds;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _remainingSeconds = _secondsUntilRetry();
    _timer = Timer.periodic(
      const Duration(milliseconds: 250),
      _updateCountdown,
    );
    if (_remainingSeconds == 0) _finishCountdown();
  }

  int _secondsUntilRetry() {
    final milliseconds = widget.retryAt
        .difference(widget.now?.call() ?? DateTime.now())
        .inMilliseconds;
    return milliseconds <= 0 ? 0 : (milliseconds / 1000).ceil();
  }

  void _updateCountdown(Timer timer) {
    final remainingSeconds = _secondsUntilRetry();
    if (remainingSeconds != _remainingSeconds) {
      setState(() => _remainingSeconds = remainingSeconds);
    }
    if (remainingSeconds == 0) _finishCountdown();
  }

  void _finishCountdown() {
    _timer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop(true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: AlertDialog(
        title: Text(widget.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.description),
            if (widget.pendingFeeCents > 0) ...[
              const SizedBox(height: 8),
              Text(
                'A taxa de ausência de R\$ '
                '${(widget.pendingFeeCents / 100).toStringAsFixed(2).replaceAll('.', ',')} '
                'continua pendente mesmo se você encerrar a viagem.',
              ),
            ],
            const SizedBox(height: 16),
            Text(
              'Busca automática em ${_remainingSeconds}s',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ],
        ),
        actions: [
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar viagem'),
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Buscar outro motorista'),
            ),
          ),
        ],
      ),
    );
  }
}
