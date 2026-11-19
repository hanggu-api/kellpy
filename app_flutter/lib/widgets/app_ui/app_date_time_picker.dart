import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../../theme/app_appearance.dart';

Future<DateTime?> showAppDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  String? helpText,
}) {
  if (Theme.of(context).platform != TargetPlatform.android) {
    return showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: firstDate,
      lastDate: lastDate,
      helpText: helpText,
    );
  }

  final selectedDate = initialDate.isBefore(firstDate)
      ? firstDate
      : initialDate.isAfter(lastDate)
      ? lastDate
      : initialDate;
  return _showWheelPicker(
    context: context,
    title: helpText ?? 'Selecione uma data',
    initialDateTime: selectedDate,
    mode: CupertinoDatePickerMode.date,
    minimumDate: firstDate,
    maximumDate: lastDate,
    use24hFormat: false,
  );
}

Future<TimeOfDay?> showAppTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
}) async {
  if (Theme.of(context).platform != TargetPlatform.android) {
    return showTimePicker(context: context, initialTime: initialTime);
  }

  final selectedDateTime = await _showWheelPicker(
    context: context,
    title: 'Selecione um horário',
    initialDateTime: DateTime(2000, 1, 1, initialTime.hour, initialTime.minute),
    mode: CupertinoDatePickerMode.time,
    use24hFormat: MediaQuery.of(context).alwaysUse24HourFormat,
  );
  return selectedDateTime == null
      ? null
      : TimeOfDay.fromDateTime(selectedDateTime);
}

Future<DateTime?> _showWheelPicker({
  required BuildContext context,
  required String title,
  required DateTime initialDateTime,
  required CupertinoDatePickerMode mode,
  required bool use24hFormat,
  DateTime? minimumDate,
  DateTime? maximumDate,
}) => showModalBottomSheet<DateTime>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  backgroundColor: Theme.of(context).colorScheme.surface,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  clipBehavior: Clip.antiAlias,
  builder: (context) => _CupertinoWheelPickerSheet(
    title: title,
    initialDateTime: initialDateTime,
    mode: mode,
    use24hFormat: use24hFormat,
    minimumDate: minimumDate,
    maximumDate: maximumDate,
  ),
);

class _CupertinoWheelPickerSheet extends StatefulWidget {
  const _CupertinoWheelPickerSheet({
    required this.title,
    required this.initialDateTime,
    required this.mode,
    required this.use24hFormat,
    this.minimumDate,
    this.maximumDate,
  });

  final String title;
  final DateTime initialDateTime;
  final CupertinoDatePickerMode mode;
  final bool use24hFormat;
  final DateTime? minimumDate;
  final DateTime? maximumDate;

  @override
  State<_CupertinoWheelPickerSheet> createState() =>
      _CupertinoWheelPickerSheetState();
}

class _CupertinoWheelPickerSheetState
    extends State<_CupertinoWheelPickerSheet> {
  late DateTime _selectedDateTime = widget.initialDateTime;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDatePicker = widget.mode == CupertinoDatePickerMode.date;
    return SafeArea(
      top: false,
      child: SizedBox(
        height: isDatePicker ? 360 : 320,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      widget.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancelar'),
                  ),
                  TextButton(
                    onPressed: () =>
                        Navigator.of(context).pop(_selectedDateTime),
                    child: const Text('Concluído'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: CupertinoTheme(
                data: CupertinoTheme.of(
                  context,
                ).copyWith(primaryColor: theme.colorScheme.primary),
                child: CupertinoDatePicker(
                  mode: widget.mode,
                  initialDateTime: widget.initialDateTime,
                  minimumDate: widget.minimumDate,
                  maximumDate: widget.maximumDate,
                  use24hFormat: widget.use24hFormat,
                  dateOrder: DatePickerDateOrder.dmy,
                  onDateTimeChanged: (value) {
                    setState(() => _selectedDateTime = value);
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Widget adaptiveDateTimeField({
  required BuildContext context,
  required String label,
  required String value,
  required IconData icon,
  required VoidCallback onTap,
  required Widget nonAndroidField,
  bool enabled = true,
}) {
  if (Theme.of(context).platform != TargetPlatform.android) {
    return nonAndroidField;
  }
  return AppDateTimeField(
    label: label,
    value: value,
    icon: icon,
    onTap: onTap,
    enabled: enabled,
  );
}

class AppDateTimeField extends StatelessWidget {
  const AppDateTimeField({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
    this.enabled = true,
  });

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback? onTap;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
      borderSide: BorderSide(color: colorScheme.outlineVariant),
    );
    return Semantics(
      button: true,
      enabled: enabled,
      label: '$label: $value',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(AppAppearance.radiusInput),
          child: InputDecorator(
            isEmpty: false,
            decoration: InputDecoration(
              labelText: label,
              suffixIcon: Icon(icon),
              suffixIconConstraints: const BoxConstraints(
                minWidth: AppAppearance.layoutSize48,
                minHeight: AppAppearance.layoutSize48,
              ),
              filled: true,
              fillColor: AppAppearance.neutralSurface,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: AppAppearance.spacing16,
                vertical: AppAppearance.spacing12,
              ),
              border: border,
              enabledBorder: border,
              disabledBorder: border,
            ),
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
        ),
      ),
    );
  }
}
