import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/widgets/hours_section.dart';

Widget wrap(List<String> hours, {bool? openNow}) => MaterialApp(
  home: Scaffold(
    body: HoursSection(openingHours: hours, openNow: openNow),
  ),
);

void main() {
  testWidgets('lista do Google: expande e mostra os dias', (t) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HoursSection(
            openingHours: const [
              'segunda-feira: 08:00 – 18:00',
              'terça-feira: 08:00 – 18:00',
              'domingo: Fechado',
            ],
            openNow: true,
            now: DateTime(2026, 10, 20, 12, 22),
          ),
        ),
      ),
    );
    // Resumo estilo Google com status + horario de hoje.
    expect(find.text('Aberta - Fecha 18:00'), findsOneWidget);
    expect(find.byIcon(Icons.expand_more_rounded), findsOneWidget);
    // Antes de expandir, os dias nao aparecem.
    expect(find.text('domingo'), findsNothing);
    await t.tap(find.byType(InkWell));
    await t.pump();
    expect(find.text('domingo'), findsOneWidget);
    expect(find.text('Fechado'), findsOneWidget);
  });

  testWidgets('string unica do catalogo com ";" e achatada', (t) async {
    await t.pumpWidget(
      wrap(const ['segunda-feira: 08:00 - 18:00; terça-feira: 08:00 - 18:00']),
    );
    await t.tap(find.byType(InkWell));
    await t.pump();
    expect(find.text('segunda-feira'), findsOneWidget);
    expect(find.text('terça-feira'), findsOneWidget);
  });

  test('horario prevalece sobre status remoto desatualizado', () {
    final status = BusinessHoursSchedule.resolve(
      const ['terça-feira: 07:00 - 22:00'],
      now: DateTime(2026, 10, 20, 12, 22),
      fallbackOpenNow: false,
    );

    expect(status.isOpen, isTrue);
    expect(status.label, 'Aberta - Fecha 22:00');
  });

  test('intervalo de almoço mostra o proximo horario de abertura', () {
    final status = BusinessHoursSchedule.resolve(
      const ['terça-feira: 07:00 - 12:00, 13:00 - 22:00'],
      now: DateTime(2026, 10, 20, 12, 22),
      fallbackOpenNow: true,
    );

    expect(status.isOpen, isFalse);
    expect(status.label, 'Fechada - Abre 13:00');
  });

  test('considera uma faixa noturna iniciada no dia anterior', () {
    final status = BusinessHoursSchedule.resolve(
      const ['terça-feira: 22:00 - 02:00', 'quarta-feira: 22:00 - 02:00'],
      now: DateTime(2026, 10, 21, 1),
      fallbackOpenNow: false,
    );

    expect(status.isOpen, isTrue);
    expect(status.label, 'Aberta - Fecha 02:00');
  });

  test('horario fechado prevalece sobre status remoto aberto', () {
    final status = BusinessHoursSchedule.resolve(
      const ['terça-feira: Fechado'],
      now: DateTime(2026, 10, 20, 12),
      fallbackOpenNow: true,
    );

    expect(status.isOpen, isFalse);
    expect(status.label, 'Fechada hoje');
  });

  test(
    'interpreta horários semanais no formato OSM e conta até a abertura',
    () {
      final status = BusinessHoursSchedule.resolve(const [
        'Mo-Su 08:00-18:00',
      ], now: DateTime(2026, 10, 20, 7));

      expect(status.isOpen, isFalse);
      expect(status.minutesUntilChange, 60);
    },
  );

  test('interpreta intervalos OSM que atravessam a meia-noite', () {
    final status = BusinessHoursSchedule.resolve(const [
      'Mo-Su 15:00-02:00',
    ], now: DateTime(2026, 10, 21, 1));

    expect(status.isOpen, isTrue);
    expect(status.minutesUntilChange, 60);
  });

  test('interpreta faixas de dias da semana e horários com h', () {
    final status = BusinessHoursSchedule.resolve(const [
      'Seg-Sex: 8h-18h',
    ], now: DateTime(2026, 10, 20, 12, 22));

    expect(status.isOpen, isTrue);
    expect(status.minutesUntilChange, 338);
  });
}
