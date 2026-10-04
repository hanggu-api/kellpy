import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/service_provider.dart';
import 'package:go_router/go_router.dart';
import '../../theme/brand_theme.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/screen_layout_body.dart';

/// Formulário reutilizável de avaliação de viagem.
///
/// Pode ser usado tanto como tela cheia ([RideRatingScreen]) quanto como
/// conteúdo de um modal/dialog dentro da [RideStatusScreen] — quando a
/// viagem termina o modal de avaliação aparece automaticamente.
class RideRatingForm extends StatefulWidget {
  final String serviceId;
  final bool forPassenger;

  /// Callback chamado após a avaliação ser enviada com sucesso.
  /// Quem chamar é responsável por fechar o modal (se aplicável) e/ou
  /// navegar para outra rota.
  final VoidCallback? onRatingSubmitted;

  const RideRatingForm({
    super.key,
    required this.serviceId,
    this.forPassenger = false,
    this.onRatingSubmitted,
  });

  @override
  State<RideRatingForm> createState() => _RideRatingFormState();
}

class _RideRatingFormState extends State<RideRatingForm> {
  int _rating = 5;
  final _commentCtrl = TextEditingController();

  @override
  void dispose() {
    _commentCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final service = context.read<ServiceProvider>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      await service.submitReview(
        widget.serviceId,
        _rating,
        _commentCtrl.text,
        asProvider: widget.forPassenger,
      );
      if (!mounted) return;
      messenger?.showSnackBar(
        const SnackBar(content: Text('Avaliado com sucesso!')),
      );
      widget.onRatingSubmitted?.call();
    } catch (e) {
      if (!mounted) return;
      messenger?.showSnackBar(
        SnackBar(content: Text(e.toString().replaceFirst('Exception: ', ''))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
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
        Text(
          widget.forPassenger
              ? 'Como foi o passageiro?'
              : 'Conte como foi sua viagem',
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w900,
            color: BrandColors.ink,
            letterSpacing: -0.8,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          widget.forPassenger
              ? 'Sua avaliação ajuda a manter viagens melhores.'
              : 'Sua avaliação ajuda a manter a comunidade em movimento.',
          style: TextStyle(fontSize: 14, color: BrandColors.muted),
        ),
        const SizedBox(height: 22),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: List.generate(5, (i) {
              final filled = i < _rating;
              return IconButton(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                constraints: const BoxConstraints(),
                icon: Icon(
                  filled ? Icons.star : Icons.star_border,
                  size: 38,
                  // Amarelo Mercado Livre (#FFE600), igual ao tema.
                  color: filled
                      ? const Color(0xFFFFE600)
                      : const Color(0xFF9AA0A6),
                ),
                onPressed: () => setState(() => _rating = i + 1),
              );
            }),
          ),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _commentCtrl,
          decoration: InputDecoration(
            labelText: 'Comentário (opcional)',
            hintText: widget.forPassenger
                ? 'Como foi a experiência?'
                : 'O que você achou?',
          ),
          maxLines: 3,
        ),
        const SizedBox(height: 24),
        FilledButton.icon(
          onPressed: _submit,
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
    );
  }
}

class RideRatingScreen extends StatefulWidget {
  final String serviceId;
  const RideRatingScreen({super.key, required this.serviceId});

  @override
  State<RideRatingScreen> createState() => _RideRatingScreenState();
}

class _RideRatingScreenState extends State<RideRatingScreen> {
  final _comment = TextEditingController();
  String _screenTitle = 'Avaliar serviço';

  @override
  void dispose() {
    _comment.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(_screenTitle)),
      body: ScreenLayoutBody(
        screenKey: 'client_rating',
        tokenProvider: () => context.read<AuthProvider>().token,
        renderScreenTitle: false,
        onLayoutLoaded: (layout) {
          final title = layout.screenTitle;
          if (mounted && title != null && title != _screenTitle) {
            setState(() => _screenTitle = title);
          }
        },
        controllers: {'comment': _comment},
        actions: {
          'ride.rating.submit': (values) async {
            final rating = int.tryParse(values['rating']?.toString() ?? '');
            if (rating == null || rating < 1 || rating > 5) {
              throw Exception('Escolha uma nota de 1 a 5.');
            }
            await context.read<ServiceProvider>().submitReview(
              widget.serviceId,
              rating,
              values['comment']?.toString() ?? '',
            );
            if (context.mounted) context.go('/client/home?ratingDone=1');
          },
          'navigation.client.home': (_) async => context.go('/client/home'),
        },
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          child: RideRatingForm(
            serviceId: widget.serviceId,
            onRatingSubmitted: () => context.go('/client/home?ratingDone=1'),
          ),
        ),
      ),
    );
  }
}
