import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/widgets/hours_section.dart';

Widget wrap(List<String> hours, {bool? openNow}) => MaterialApp(
      home: Scaffold(body: HoursSection(openingHours: hours, openNow: openNow)),
    );

void main() {
  testWidgets('lista do Google: expande e mostra os dias', (t) async {
    await t.pumpWidget(wrap(const [
      'segunda-feira: 08:00 – 18:00',
      'terça-feira: 08:00 – 18:00',
      'domingo: Fechado',
    ], openNow: true));
    // Resumo estilo Google com status + horario de hoje.
    expect(find.textContaining('Aberto'), findsOneWidget);
    expect(find.byIcon(Icons.expand_more_rounded), findsOneWidget);
    // Antes de expandir, os dias nao aparecem.
    expect(find.text('domingo'), findsNothing);
    await t.tap(find.byType(InkWell));
    await t.pump();
    expect(find.text('domingo'), findsOneWidget);
    expect(find.text('Fechado'), findsOneWidget);
  });

  testWidgets('string unica do catalogo com ";" e achatada', (t) async {
    await t.pumpWidget(wrap(const [
      'segunda-feira: 08:00 - 18:00; terça-feira: 08:00 - 18:00',
    ]));
    await t.tap(find.byType(InkWell));
    await t.pump();
    expect(find.text('segunda-feira'), findsOneWidget);
    expect(find.text('terça-feira'), findsOneWidget);
  });
}
