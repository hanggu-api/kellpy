import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/service_provider.dart';
import '../../models/service_model.dart';
import 'package:go_router/go_router.dart';
import '../../theme/brand_theme.dart';
import '../../providers/auth_provider.dart';
import '../../widgets/screen_layout_body.dart';
import '../../utils/avatar_image.dart';

/// Formulário reutilizável de avaliação de viagem.
///
/// Usado na tela cheia ([RideRatingScreen]) quando a viagem termina.
class RideRatingForm extends StatefulWidget {
  final String serviceId;
  final bool forPassenger;
  final AssignedDriver? assignedDriver;

  /// Callback chamado após a avaliação ser enviada com sucesso.
  /// Quem chamar é responsável por navegar para outra rota.
  final VoidCallback? onRatingSubmitted;

  const RideRatingForm({
    super.key,
    required this.serviceId,
    this.forPassenger = false,
    this.assignedDriver,
    this.onRatingSubmitted,
  });

  @override
  State<RideRatingForm> createState() => _RideRatingFormState();
}

class _RideRatingFormState extends State<RideRatingForm> {
  int _rating = 5;
  final _commentCtrl = TextEditingController();
  final Set<String> _selectedQuickResponses = {};
  bool _submitting = false;

  List<String> get _quickResponses {
    if (widget.forPassenger) {
      return _rating >= 4
          ? const [
              'Passageiro educado',
              'Pontual',
              'Boa comunicação',
              'Local fácil de encontrar',
            ]
          : const [
              'Atrasou no embarque',
              'Comunicação difícil',
              'Local difícil de encontrar',
              'Comportamento inadequado',
            ];
    }
    return _rating >= 4
        ? const [
            'Motorista educado',
            'Chegou no horário',
            'Veículo limpo',
            'Direção segura',
            'Boa comunicação',
          ]
        : const [
            'Atraso na chegada',
            'Veículo precisava de limpeza',
            'Direção desconfortável',
            'Comunicação difícil',
          ];
  }

  void _selectRating(int rating) {
    setState(() {
      _rating = rating;
      _selectedQuickResponses.removeWhere(
        (response) => !_quickResponses.contains(response),
      );
    });
  }

  @override
  void dispose() {
    _commentCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_submitting) return;
    final service = context.read<ServiceProvider>();
    final messenger = ScaffoldMessenger.maybeOf(context);
    setState(() => _submitting = true);
    try {
      final comment = [
        ..._selectedQuickResponses,
        if (_commentCtrl.text.trim().isNotEmpty) _commentCtrl.text.trim(),
      ].join('. ');
      await service.submitReview(
        widget.serviceId,
        _rating,
        comment,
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
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Widget _driverSummary(AssignedDriver driver) {
    final isMoto = driver.vehicleType.toLowerCase() == 'moto';
    final vehicleType = isMoto ? 'Moto' : 'Carro';
    final avatar = avatarImageProvider(driver.avatarUrl);
    final vehicleDetails =
        [
              driver.vehicleBrand,
              driver.vehicleModel,
              driver.vehicleColor,
              driver.vehicleYear,
            ]
            .whereType<String>()
            .map((value) => value.trim())
            .where((value) => value.isNotEmpty)
            .toList();

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFFF7F9FD),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFDCE5F4)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 26,
            backgroundColor: BrandColors.primary.withValues(alpha: 0.12),
            backgroundImage: avatar,
            child: avatar == null
                ? Icon(
                    isMoto
                        ? Icons.two_wheeler_rounded
                        : Icons.directions_car_filled_rounded,
                    color: BrandColors.primary,
                  )
                : null,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  driver.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: BrandColors.ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  [vehicleType, ...vehicleDetails].join(' • '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: BrandColors.muted,
                    fontSize: 12,
                  ),
                ),
                if (driver.vehiclePlate?.trim().isNotEmpty == true)
                  Text(
                    'Placa ${driver.vehiclePlate}',
                    style: const TextStyle(
                      color: BrandColors.ink,
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final quickResponses = _quickResponses;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.forPassenger && widget.assignedDriver != null) ...[
          _driverSummary(widget.assignedDriver!),
          const SizedBox(height: 20),
        ],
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
                tooltip: 'Nota ${i + 1}',
                padding: const EdgeInsets.symmetric(horizontal: 4),
                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                icon: Icon(
                  filled ? Icons.star : Icons.star_border,
                  size: 38,
                  // Amarelo Mercado Livre (#FFE600), igual ao tema.
                  color: filled
                      ? const Color(0xFFFFE600)
                      : const Color(0xFF9AA0A6),
                ),
                onPressed: () => _selectRating(i + 1),
              );
            }),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'Respostas rápidas',
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: BrandColors.ink,
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: quickResponses.map((response) {
            final selected = _selectedQuickResponses.contains(response);
            return ChoiceChip(
              label: Text(response),
              selected: selected,
              onSelected: (value) => setState(() {
                if (value) {
                  _selectedQuickResponses.add(response);
                } else {
                  _selectedQuickResponses.remove(response);
                }
              }),
            );
          }).toList(),
        ),
        const SizedBox(height: 12),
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
          onPressed: _submitting ? null : _submit,
          icon: _submitting
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Icon(Icons.send_rounded),
          style: FilledButton.styleFrom(
            backgroundColor: BrandColors.primary,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(54),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(18),
            ),
          ),
          label: Text(_submitting ? 'Enviando...' : 'Enviar avaliação'),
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
  AssignedDriver? _assignedDriver;
  bool _driverLoading = true;
  String? _driverLoadError;

  @override
  void initState() {
    super.initState();
    final services = context.read<ServiceProvider>();
    final cachedRequest = services.requests
        .where((request) => request.id == widget.serviceId)
        .firstOrNull;
    _assignedDriver = cachedRequest?.assignedDriver;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadAssignedDriver();
    });
  }

  Future<void> _loadAssignedDriver() async {
    try {
      final request = await context.read<ServiceProvider>().refreshService(
        widget.serviceId,
      );
      if (!mounted) return;
      setState(() {
        _assignedDriver = request?.assignedDriver ?? _assignedDriver;
        _driverLoading = false;
        _driverLoadError = _assignedDriver == null
            ? 'Não foi possível carregar os dados do motorista.'
            : null;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _driverLoading = false;
        if (_assignedDriver == null) {
          _driverLoadError = 'Falha ao carregar os dados do motorista.';
        }
      });
    }
  }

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
          'navigation.client.home': (_) async =>
              context.go('/client/home?ratingDone=1'),
        },
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_driverLoading && _assignedDriver == null)
                const Padding(
                  padding: EdgeInsets.only(bottom: 16),
                  child: LinearProgressIndicator(),
                ),
              if (_driverLoadError != null && _assignedDriver == null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Row(
                    children: [
                      Expanded(child: Text(_driverLoadError!)),
                      IconButton(
                        tooltip: 'Tentar novamente',
                        onPressed: _loadAssignedDriver,
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                ),
              RideRatingForm(
                serviceId: widget.serviceId,
                assignedDriver: _assignedDriver,
                onRatingSubmitted: () =>
                    context.go('/client/home?ratingDone=1'),
              ),
              const SizedBox(height: 12),
              TextButton(
                onPressed: () => context.go('/client/home?ratingDone=1'),
                child: const Text('Pular avaliação'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
