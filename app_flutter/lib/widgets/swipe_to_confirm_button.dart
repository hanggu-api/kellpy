import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../theme/brand_theme.dart';

class SwipeToConfirmButton extends StatefulWidget {
  const SwipeToConfirmButton({
    required this.label,
    required this.onConfirmed,
    this.enabled = true,
    this.disabledHint = 'Comando temporariamente bloqueado',
    super.key,
  });

  final String label;
  final VoidCallback onConfirmed;
  final bool enabled;
  final String disabledHint;

  @override
  State<SwipeToConfirmButton> createState() => _SwipeToConfirmButtonState();
}

class _SwipeToConfirmButtonState extends State<SwipeToConfirmButton> {
  static const double _thumbSize = 52;
  static const double _edgePadding = 4;
  static const double _completionThreshold = 0.92;

  /// Cor do trilho e do punho conforme o dedo avança: verde parado, amarelo
  /// no meio do caminho e preto quando a ação está confirmada. O degradê é
  /// feito em dois trechos porque `Color.lerp` só interpola um par por vez.
  static const Color _idleColor = BrandColors.primary;
  static const Color _midColor = Color(0xFFEAB308);
  static const Color _doneColor = Colors.black87;

  static Color _progressColor(double progress) {
    if (progress <= 0.5) {
      return Color.lerp(_idleColor, _midColor, progress * 2)!;
    }
    return Color.lerp(_midColor, _doneColor, (progress - 0.5) * 2)!;
  }

  /// Texto claro sobre trilho escuro (preto no fim), escuro sobre trilho claro.
  static Color _labelColor(Color background) {
    return background.computeLuminance() < 0.45 ? Colors.white : Colors.black87;
  }

  double _progress = 0;
  bool _dragging = false;
  bool _confirmed = false;

  /// Marca o trecho do degradê já percorrido, para dar um pulso só ao cruzar.
  int _lastStep = 0;

  void _startDrag(DragStartDetails details) {
    if (!widget.enabled ||
        _confirmed ||
        details.localPosition.dx > _thumbSize + 16) {
      return;
    }
    setState(() => _dragging = true);
  }

  void _updateDrag(DragUpdateDetails details, double travel) {
    if (!_dragging || !widget.enabled || _confirmed) return;
    setState(() {
      _progress = (_progress + details.delta.dx / travel).clamp(0.0, 1.0);
    });
    _tickHaptics();
  }

  /// Um pulso por trecho (verde -> amarelo -> preto), para o dedo "sentir" que
  /// avançou sem precisar olhar para a tela.
  void _tickHaptics() {
    final step = _progress >= 1 ? 3 : (_progress >= 0.5 ? 2 : 1);
    if (step == _lastStep) return;
    _lastStep = step;
    if (step == 2) {
      HapticFeedback.selectionClick();
    } else if (step == 3) {
      HapticFeedback.mediumImpact();
    }
  }

  void _endDrag() {
    if (!_dragging) return;
    if (!widget.enabled || _confirmed) {
      _cancelDrag();
      return;
    }
    setState(() => _dragging = false);
    if (_progress >= _completionThreshold) {
      _confirm();
    } else {
      setState(() => _progress = 0);
      _lastStep = 0;
    }
  }

  void _cancelDrag() {
    if (!_dragging) return;
    setState(() {
      _dragging = false;
      _progress = 0;
    });
    _lastStep = 0;
  }

  void _adjustSemantics(double amount) {
    if (!widget.enabled || _confirmed) return;
    setState(() => _progress = (_progress + amount).clamp(0.0, 1.0));
    _tickHaptics();
    if (_progress >= 1) _confirm();
  }

  void _confirm() {
    if (_confirmed) return;
    setState(() {
      _progress = 1;
      _dragging = false;
      _confirmed = true;
    });
    HapticFeedback.mediumImpact();
    widget.onConfirmed();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final enabled = widget.enabled && !_confirmed;
    return LayoutBuilder(
      builder: (context, constraints) {
        final travel = (constraints.maxWidth - _thumbSize - _edgePadding * 2)
            .clamp(1.0, double.infinity)
            .toDouble();
        final accent = _progressColor(_progress);
        // Parado o trilho fica branco para o texto escuro ler; ao mover, ele
        // assume a cor do degradê para que o botão "aqueça" junto.
        final trackColor = enabled
            ? Color.lerp(Colors.white, accent, _progress * 0.92)!
            : colors.surfaceContainerHighest;
        final thumbColor = enabled ? accent : colors.outline;
        final labelColor = enabled ? _labelColor(trackColor) : colors.onSurfaceVariant;

        return Semantics(
          slider: true,
          label: widget.label,
          value: '${(_progress * 100).round()}%',
          increasedValue:
              '${((_progress + 0.34).clamp(0.0, 1.0) * 100).round()}%',
          decreasedValue:
              '${((_progress - 0.34).clamp(0.0, 1.0) * 100).round()}%',
          hint: enabled
              ? 'Deslize da esquerda para a direita para confirmar'
              : widget.disabledHint,
          onIncrease: enabled ? () => _adjustSemantics(0.34) : null,
          onDecrease: enabled ? () => _adjustSemantics(-0.34) : null,
          child: ExcludeSemantics(
            child: SizedBox(
              height: 64,
              width: double.infinity,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: _startDrag,
                onHorizontalDragUpdate: (details) =>
                    _updateDrag(details, travel),
                onHorizontalDragEnd: (_) => _endDrag(),
                onHorizontalDragCancel: _cancelDrag,
                child: AnimatedContainer(
                  duration: _dragging
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  decoration: BoxDecoration(
                    color: trackColor,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      Positioned.fill(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(18),
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: FractionallySizedBox(
                              widthFactor: _progress,
                              child: ColoredBox(
                                color: accent.withValues(alpha: 0.32),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 62),
                          child: Text(
                            enabled ? widget.label : widget.disabledHint,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: labelColor,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: _edgePadding + travel * _progress,
                        child: Container(
                          key: const Key('swipe-confirm-thumb'),
                          width: _thumbSize,
                          height: _thumbSize,
                          decoration: BoxDecoration(
                            color: thumbColor,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Icon(
                            enabled
                                ? Icons.chevron_right_rounded
                                : Icons.lock_outline_rounded,
                            color: enabled
                                ? _labelColor(thumbColor)
                                : colors.onPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
