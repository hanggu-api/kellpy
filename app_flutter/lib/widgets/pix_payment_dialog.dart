import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class PixPaymentDialog extends StatelessWidget {
  final String? qrCodeBase64;
  final String qrCodeText;
  final double amount;
  final VoidCallback onPaymentConfirmed;

  const PixPaymentDialog({
    super.key,
    this.qrCodeBase64,
    required this.qrCodeText,
    required this.amount,
    required this.onPaymentConfirmed,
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
              child: qrCodeBase64 == null || qrCodeBase64!.isEmpty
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
            const SizedBox(height: 10),
            OutlinedButton(
              onPressed: () {
                Navigator.of(context).pop();
                onPaymentConfirmed();
              },
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(44),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: const Text('Já fiz o pagamento'),
            ),
          ],
        ),
      ),
    );
  }
}
