import 'package:flutter/material.dart';
import '../theme/app_appearance.dart';
import 'package:flutter/services.dart';
import '../theme/brand_theme.dart';
import '../theme/provider_theme.dart';

class SwipeToConfirmButton extends StatefulWidget {
  const SwipeToConfirmButton({
    required this.label,
    required this.onConfirmed,
    this.enabled = true,
    this.disabledHint = 'Comando temporariamente bloqueado',
    this.idleTrackColor = AppAppearance.rideStatusWhite,
    this.idleThumbColor,
    this.selectedTrackColor,
    this.labelColor,
    super.key,
  });

  final String label;
  final VoidCallback onConfirmed;
  final bool enabled;
  final String disabledHint;
  final Color idleTrackColor;
  final Color? idleThumbColor;
  final Color? selectedTrackColor;
  final Color? labelColor;

  @override
  State<SwipeToConfirmButton> createState() => _SwipeToConfirmButtonState();
}

class _SwipeToConfirmButtonState extends State<SwipeToConfirmButton> {
  static const double _thumbSize = AppAppearance.swipeConfirmThumbSize;
  static const double _edgePadding = AppAppearance.swipeConfirmEdgePadding;
  static const double _completionThreshold =
      AppAppearance.swipeConfirmCompletionThreshold;

  /// Cor do trilho e do punho conforme o dedo avança: amarelo parado, âmbar
  /// no meio do caminho e preto quando a ação está confirmada. O degradê é
  /// feito em dois trechos porque `Color.lerp` só interpola um par por vez.
  static const Color _idleColor = AppAppearance.primary;
  double _progress = 0;
  bool _dragging = false;
  bool _confirmed = false;

  /// Marca o trecho do degradê já percorrido, para dar um pulso só ao cruzar.
  int _lastStep = 0;

  void _startDrag(DragStartDetails details, double travel) {
    final thumbLeft = _edgePadding + travel * _progress;
    final thumbTop = (AppAppearance.layoutSize64 - _thumbSize) / 2;
    final position = details.localPosition;
    if (!widget.enabled ||
        _confirmed ||
        position.dx < thumbLeft ||
        position.dx > thumbLeft + _thumbSize ||
        position.dy < thumbTop ||
        position.dy > thumbTop + _thumbSize) {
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

  /// Um pulso por etapa do gesto para indicar o avanço.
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
    final providerTokens = Theme.of(context).extension<ProviderThemeTokens>();
    final enabled = widget.enabled && !_confirmed;
    return LayoutBuilder(
      builder: (context, constraints) {
        final travel = (constraints.maxWidth - _thumbSize - _edgePadding * 2)
            .clamp(1.0, double.infinity)
            .toDouble();
        final accent =
            widget.selectedTrackColor ??
            AppAppearance.swipeConfirmProgressColor(
              _progress,
              providerTokens?.primary ?? _idleColor,
            );
        // A cor do trilho progride da cor inicial para a cor de seleção.
        final trackColor = enabled
            ? Color.lerp(
                widget.idleTrackColor,
                accent,
                widget.selectedTrackColor == null
                    ? _progress * 0.92
                    : _progress,
              )!
            : colors.surfaceContainerHighest;
        final thumbColor = enabled
            ? (_progress == 0 ? widget.idleThumbColor ?? accent : accent)
            : colors.outline;
        final labelColor = enabled
            ? widget.labelColor ??
                  AppAppearance.swipeConfirmLabelColor(trackColor)
            : colors.onSurfaceVariant;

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
              height: AppAppearance.layoutSize64,
              width: double.infinity,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onHorizontalDragStart: (details) => _startDrag(details, travel),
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
                    borderRadius: BorderRadius.circular(
                      AppAppearance.radiusLarge,
                    ),
                  ),
                  child: Stack(
                    alignment: Alignment.centerLeft,
                    children: [
                      Positioned.fill(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(
                            AppAppearance.radiusLarge,
                          ),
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
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppAppearance.spacing62,
                          ),
                          child: Text(
                            enabled ? widget.label : widget.disabledHint,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: labelColor,
                              fontWeight: AppAppearance.fontWeightExtraBold,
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
                            borderRadius: BorderRadius.circular(
                              AppAppearance.radiusButton,
                            ),
                          ),
                          child: Icon(
                            enabled
                                ? Icons.chevron_right_rounded
                                : Icons.lock_outline_rounded,
                            color: enabled
                                ? AppAppearance.swipeConfirmLabelColor(
                                    thumbColor,
                                  )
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
