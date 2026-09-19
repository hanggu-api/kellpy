import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:autoalinha/toe_meter.dart';

void main() {
  // Celular encostado na roda: gravidade em +Y (topo para cima).
  // yawDegrees = rotação física do aparelho (positiva = apontando à direita).
  // No referencial do aparelho, o campo gira ao contrário: por isso o sinal
  // negativo em mz.
  void feed(ToeMeter meter, double yawDegrees) {
    final yaw = yawDegrees * pi / 180;
    for (var i = 0; i < 60; i++) {
      meter.add(0, 9.81, 0, 40 * cos(yaw), 0, -40 * sin(yaw), 0);
    }
  }

  test('Zera na traseira e mede diferenca da dianteira', () {
    final meter = ToeMeter();
    expect(meter.relative, isNull);
    feed(meter, 10);
    expect(meter.stable, isTrue);
    expect(meter.aligned(), isFalse);
    expect(meter.calibrate(), isTrue);
    expect(meter.aligned(), isTrue);
    feed(meter, 12);
    expect(meter.relative, closeTo(2, 0.2));
    expect(meter.aligned(), isFalse);
    feed(meter, 8);
    expect(meter.relative, closeTo(-2, 0.2));
  });

  test('Enrola diferenca assinada em [-180, 180]', () {
    expect(ToeMeter.wrapAngle(190), closeTo(-170, 0.0001));
    expect(ToeMeter.wrapAngle(-190), closeTo(170, 0.0001));
    expect(ToeMeter.wrapAngle(360), closeTo(0, 0.0001));
  });

  test('Rejeita celular fora do eixo paralelo a roda', () {
    final meter = ToeMeter();
    // Gravidade deitada no eixo X: celular fora do plano vertical da roda.
    expect(meter.add(9.81, 0, 0, 40, 0, 0, 0), isFalse);
    expect(meter.lastReject, 'inclinacao');
    expect(meter.relative, isNull);
  });

  test('Rejeita interferencia magnetica e movimento', () {
    final meter = ToeMeter();
    feed(meter, 10);
    meter.calibrate();
    expect(meter.add(0, 9.81, 0, 200, 0, 0, 0), isFalse);
    expect(meter.add(30, 0, 0, 40, 0, 0, 0), isFalse);
    expect(meter.add(double.nan, 0, 0, 40, 0, 0, 0), isFalse);
    expect(meter.aligned(), isFalse);
    expect(meter.calibrated, isTrue);
  });
}
