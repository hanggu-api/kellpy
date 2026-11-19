import 'package:flowai/widgets/app_ui/app_date_time_picker.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('uses the iOS-style date wheel on Android', (tester) async {
    final initialDate = DateTime(2026, 11, 18);
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: _DateTimePickerHarness(initialDate: initialDate),
      ),
    );

    await tester.tap(find.byType(AppDateTimeField).first);
    await tester.pumpAndSettle();

    final picker = tester.widget<CupertinoDatePicker>(
      find.byType(CupertinoDatePicker),
    );
    expect(picker.mode, CupertinoDatePickerMode.date);
    expect(picker.dateOrder, DatePickerDateOrder.dmy);
    await tester.tap(find.text('Concluído'));
    await tester.pumpAndSettle();

    expect(find.text('Data escolhida: 18/11/2026'), findsOneWidget);
  });

  testWidgets('uses the iOS-style time wheel on Android', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.android),
        home: _DateTimePickerHarness(initialDate: DateTime(2026, 11, 18)),
      ),
    );

    await tester.tap(find.byType(AppDateTimeField).last);
    await tester.pumpAndSettle();

    final picker = tester.widget<CupertinoDatePicker>(
      find.byType(CupertinoDatePicker),
    );
    expect(picker.mode, CupertinoDatePickerMode.time);
    await tester.tap(find.text('Concluído'));
    await tester.pumpAndSettle();

    expect(find.text('Horário escolhido: 17:45'), findsOneWidget);
  });

  testWidgets('keeps the existing Material calendar on iOS', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(platform: TargetPlatform.iOS),
        home: _DateTimePickerHarness(initialDate: DateTime(2026, 11, 18)),
      ),
    );

    await tester.tap(find.byType(AppDateTimeField).first);
    await tester.pumpAndSettle();

    expect(find.byType(CalendarDatePicker), findsOneWidget);
    expect(find.byType(CupertinoDatePicker), findsNothing);
  });
}

class _DateTimePickerHarness extends StatefulWidget {
  const _DateTimePickerHarness({required this.initialDate});

  final DateTime initialDate;

  @override
  State<_DateTimePickerHarness> createState() => _DateTimePickerHarnessState();
}

class _DateTimePickerHarnessState extends State<_DateTimePickerHarness> {
  DateTime? _selectedDate;
  TimeOfDay? _selectedTime;

  Future<void> _pickDate() async {
    final selected = await showAppDatePicker(
      context: context,
      initialDate: widget.initialDate,
      firstDate: DateTime(1900),
      lastDate: DateTime(2100),
    );
    if (selected != null) setState(() => _selectedDate = selected);
  }

  Future<void> _pickTime() async {
    final selected = await showAppTimePicker(
      context: context,
      initialTime: const TimeOfDay(hour: 17, minute: 45),
    );
    if (selected != null) setState(() => _selectedTime = selected);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        AppDateTimeField(
          label: 'Data',
          value: '18/11/2026',
          icon: Icons.calendar_today_outlined,
          onTap: _pickDate,
        ),
        AppDateTimeField(
          label: 'Horário',
          value: '17:45',
          icon: Icons.access_time,
          onTap: _pickTime,
        ),
        if (_selectedDate != null)
          Text(
            'Data escolhida: '
            '${_selectedDate!.day.toString().padLeft(2, '0')}/'
            '${_selectedDate!.month.toString().padLeft(2, '0')}/'
            '${_selectedDate!.year}',
          ),
        if (_selectedTime != null)
          Text(
            'Horário escolhido: '
            '${_selectedTime!.hour.toString().padLeft(2, '0')}:'
            '${_selectedTime!.minute.toString().padLeft(2, '0')}',
          ),
      ],
    ),
  );
}
