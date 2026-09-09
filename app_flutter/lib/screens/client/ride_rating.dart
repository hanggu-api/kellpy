import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/service_provider.dart';
import 'package:go_router/go_router.dart';
import '../../theme/brand_theme.dart';

class RideRatingScreen extends StatefulWidget {
  final String serviceId;
  const RideRatingScreen({super.key, required this.serviceId});

  @override
  State<RideRatingScreen> createState() => _RideRatingScreenState();
}

class _RideRatingScreenState extends State<RideRatingScreen> {
  int _rating = 5;
  final _commentCtrl = TextEditingController();

  @override
  Widget build(BuildContext context) {
    final service = context.read<ServiceProvider>();
    return Scaffold(
      appBar: AppBar(title: const Text('Avaliar serviço')),
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'COMO FOI?',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 1.2,
                color: BrandColors.primary,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'Conte como foi sua viagem',
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w900,
                color: BrandColors.ink,
                letterSpacing: -0.8,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Sua avaliação ajuda a manter a comunidade em movimento.',
              style: TextStyle(fontSize: 14, color: BrandColors.muted),
            ),
            const SizedBox(height: 22),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(5, (i) {
                final filled = i < _rating;
                return IconButton(
                  icon: Icon(
                    filled ? Icons.star : Icons.star_border,
                    size: 40,
                    color: BrandColors.accent,
                  ),
                  onPressed: () => setState(() => _rating = i + 1),
                );
              }),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _commentCtrl,
              decoration: const InputDecoration(
                labelText: 'Comentário (opcional)',
                hintText: 'O que você achou?',
              ),
              maxLines: 3,
            ),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: () async {
                try {
                  await service.submitReview(
                    widget.serviceId,
                    _rating,
                    _commentCtrl.text,
                  );
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Avaliado com sucesso!')),
                  );
                  context.go('/client/home');
                } catch (e) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        e.toString().replaceFirst('Exception: ', ''),
                      ),
                    ),
                  );
                }
              },
              icon: const Icon(Icons.send_rounded),
              style: FilledButton.styleFrom(
                backgroundColor: BrandColors.primary,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(54),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(18),
                ),
              ),
              label: const Text('Enviar avaliação'),
            ),
          ],
        ),
      ),
    );
  }
}
