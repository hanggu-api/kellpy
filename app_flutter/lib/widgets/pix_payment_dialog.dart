import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class RidePixPrepaymentDialog extends StatefulWidget {
  final String prepaymentId;
  final String? qrCodeBase64;
  final String qrCodeText;
  final double amount;
  final DateTime expiresAt;
  final Future<String> Function(String prepaymentId) checkStatus;

  const RidePixPrepaymentDialog({
    super.key,
    required this.prepaymentId,
    required this.qrCodeText,
    required this.amount,
    required this.expiresAt,
    required this.checkStatus,
    this.qrCodeBase64,
  });

  @override
  State<RidePixPrepaymentDialog> createState() =>
      _RidePixPrepaymentDialogState();
}

class _RidePixPrepaymentDialogState extends State<RidePixPrepaymentDialog>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _checking = false;
  String _message = 'Aguardando confirmação do Pix…';
  MemoryImage? _qrImage;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _qrImage = _decodeQrImage(widget.qrCodeBase64);
    _checkPayment();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _checkPayment());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkPayment();
    }
  }

  @override
  void didUpdateWidget(covariant RidePixPrepaymentDialog oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.qrCodeBase64 != widget.qrCodeBase64) {
      _qrImage = _decodeQrImage(widget.qrCodeBase64);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  MemoryImage? _decodeQrImage(String? encoded) {
    if (encoded == null || encoded.isEmpty) return null;
    try {
      return MemoryImage(
        base64Decode(encoded.contains(',') ? encoded.split(',').last : encoded),
      );
    } on FormatException {
      return null;
    }
  }

  void _setMessage(String message) {
    if (_message != message && mounted) {
      setState(() => _message = message);
    }
  }

  Future<void> _checkPayment() async {
    if (_checking) return;
    _checking = true;
    try {
      final status = await widget.checkStatus(widget.prepaymentId);
      if (!mounted) return;
      if (status == 'PAID') {
        _timer?.cancel();
        Navigator.of(context).pop(true);
      } else if (status == 'FAILED' ||
          status == 'EXPIRED' ||
          status == 'REFUND_PENDING' ||
          status == 'REFUNDED') {
        _timer?.cancel();
        _setMessage(
          status == 'REFUNDED' || status == 'REFUND_PENDING'
              ? 'Este Pix será reembolsado. Gere uma nova cobrança para continuar.'
              : 'O Pix expirou ou foi recusado. Gere uma nova cobrança.',
        );
      }
    } catch (error) {
      _setMessage(
        'Não foi possível consultar agora. Tentaremos novamente: $error',
      );
    } finally {
      _checking = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Row(
              children: [
                Icon(Icons.pix_rounded, color: Color(0xFF32BCAD), size: 28),
                SizedBox(width: 8),
                Text(
                  'Pague para chamar a corrida',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'Valor total: R\$ ${widget.amount.toStringAsFixed(2)}',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 8),
            Text(
              _message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.black87),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.black12),
              ),
              child: _qrImage == null
                  ? const SizedBox(
                      width: 200,
                      height: 200,
                      child: Icon(Icons.qr_code_2_rounded, size: 80),
                    )
                  : Image(
                      image: _qrImage!,
                      width: 200,
                      height: 200,
                      fit: BoxFit.contain,
                      errorBuilder: (_, _, _) => const SizedBox(
                        width: 200,
                        height: 200,
                        child: Icon(Icons.qr_code_2_rounded, size: 80),
                      ),
                    ),
            ),
            const SizedBox(height: 12),
            Text(
              'Escaneie ou copie o código Pix. A corrida só será solicitada depois da confirmação.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 13, color: Colors.black87),
            ),
            const SizedBox(height: 6),
            Text(
              'Válido até ${widget.expiresAt.toLocal().toString().substring(0, 16)}',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: widget.qrCodeText));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Código Pix copiado.')),
                );
              },
              icon: const Icon(Icons.copy_rounded),
              label: const Text('Copiar código Pix'),
              style: ElevatedButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
              ),
            ),
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancelar'),
            ),
          ],
        ),
      ),
    );
  }
}

class PixPaymentDialog extends StatelessWidget {
  final String? qrCodeBase64;
  final String? qrCodeImageUrl;
  final String qrCodeText;
  final double amount;

  const PixPaymentDialog({
    super.key,
    this.qrCodeBase64,
    this.qrCodeImageUrl,
    required this.qrCodeText,
    required this.amount,
  });

  @override
  Widget build(BuildContext context) {
    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Row(
                  children: [
                    Icon(Icons.pix_rounded, color: Color(0xFF32BCAD), size: 28),
                    SizedBox(width: 8),
                    Text(
                      'Pagamento Pix',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Text(
              'Valor total: R\$ ${amount.toStringAsFixed(2)}',
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w900,
                color: Colors.black,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.grey.shade300),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: qrCodeImageUrl != null && qrCodeImageUrl!.isNotEmpty
                  ? Image.network(
                      qrCodeImageUrl!,
                      width: 200,
                      height: 200,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) =>
                          const SizedBox(
                            width: 200,
                            height: 200,
                            child: Icon(Icons.qr_code_2_rounded, size: 80),
                          ),
                    )
                  : qrCodeBase64 == null || qrCodeBase64!.isEmpty
                  ? Container(
                      width: 200,
                      height: 200,
                      color: Colors.grey.shade100,
                      child: const Center(
                        child: Icon(
                          Icons.qr_code_2_rounded,
                          size: 80,
                          color: Color(0xFF32BCAD),
                        ),
                      ),
                    )
                  : Image.memory(
                      base64Decode(
                        qrCodeBase64!.contains(',')
                            ? qrCodeBase64!.split(',').last
                            : qrCodeBase64!,
                      ),
                      width: 200,
                      height: 200,
                      fit: BoxFit.contain,
                      errorBuilder: (context, error, stackTrace) =>
                          const SizedBox(
                            width: 200,
                            height: 200,
                            child: Icon(Icons.qr_code_2_rounded, size: 80),
                          ),
                    ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Escaneie o QR Code acima no app do seu banco ou copie o código Pix abaixo:',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: Colors.black87),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: qrCodeText));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('✓ Código Pix Copia e Cola copiado!'),
                    backgroundColor: Color(0xFF32BCAD),
                  ),
                );
              },
              icon: const Icon(Icons.copy_rounded, size: 18),
              label: const Text('Copiar Código Pix'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF32BCAD),
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
