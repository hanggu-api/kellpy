import 'package:flutter/material.dart';
import '../theme/app_appearance.dart';
import 'package:flutter/services.dart';

class StartTripPinEntry extends StatefulWidget {
  const StartTripPinEntry({
    required this.enabled,
    required this.onSubmit,
    super.key,
  });

  final bool enabled;
  final ValueChanged<String> onSubmit;

  @override
  State<StartTripPinEntry> createState() => _StartTripPinEntryState();
}

class _StartTripPinEntryState extends State<StartTripPinEntry> {
  final _controller = TextEditingController();

  @override
  void initState() {
    super.initState();
    _controller.addListener(_handlePinChanged);
  }

  @override
  void dispose() {
    _controller.removeListener(_handlePinChanged);
    _controller.dispose();
    super.dispose();
  }

  void _handlePinChanged() {
    if (mounted) setState(() {});
  }

  void _submit() {
    final pin = _controller.text.trim();
    if (widget.enabled && pin.length == 4) {
      widget.onSubmit(pin);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canSubmit = widget.enabled && _controller.text.length == 4;
    return TextField(
      key: const Key('start-trip-pin-field'),
      controller: _controller,
      enabled: widget.enabled,
      keyboardType: TextInputType.number,
      textInputAction: TextInputAction.done,
      maxLength: 4,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      onSubmitted: (_) => _submit(),
      decoration: InputDecoration(
        labelText: 'PIN do passageiro',
        hintText: '0000',
        counterText: '',
        border: const OutlineInputBorder(),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppAppearance.spacing12,
          vertical: AppAppearance.spacing10,
        ),
        suffixIconConstraints: const BoxConstraints(
          minWidth: AppAppearance.rideStartPinButtonWidthLimit,
          maxWidth: AppAppearance.rideStartPinButtonMaxWidth,
          minHeight: AppAppearance.rideStartPinButtonMinHeight,
          maxHeight: AppAppearance.rideStartPinButtonMaxHeight,
        ),
        suffixIcon: Padding(
          padding: const EdgeInsets.all(AppAppearance.spacing4),
          child: FilledButton.icon(
            key: const Key('start-trip-pin-submit'),
            onPressed: canSubmit ? _submit : null,
            icon: const Icon(Icons.play_arrow_rounded),
            label: const Text('Iniciar', maxLines: 1, softWrap: false),
            style: AppAppearance.rideStartPinSubmitButtonStyle(),
          ),
        ),
      ),
    );
  }
}
