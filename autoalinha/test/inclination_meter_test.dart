import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:autoalinha/inclination_meter.dart';

void main() {
  void feed(InclinationMeter meter, double degrees, {double target = 0}) {
    final radians = degrees * pi / 180;
    for (var i = 0; i < 60; i++) {
      meter.add(9.81 * sin(radians), 9.81 * cos(radians), 0, target);
    }
  }

  test('Exige leitura estável e calibração antes de aceitar alvo', () {
    final meter = InclinationMeter();
    expect(meter.angle, isNull);
    expect(meter.calibrate(), isFalse);
    feed(meter, 0);
    expect(meter.stable, isTrue);
    expect(meter.aligned(0), isFalse);
    expect(meter.calibrate(), isTrue);
    expect(meter.aligned(0), isTrue);
  });

  test('Calcula ângulo assinado e zera referência sem acumular erro', () {
    final meter = InclinationMeter();
    feed(meter, -10);
    expect(meter.angle, closeTo(-10, 0.01));
    meter.calibrate();
    expect(meter.angle, closeTo(0, 0.01));
    meter.calibrate();
    expect(meter.offset, closeTo(-10, 0.01));
    feed(meter, -9);
    expect(meter.angle, closeTo(1, 0.01));
  });

  test('Rejeita aceleração inválida, movimento forte e leitura instável', () {
    final meter = InclinationMeter();
    feed(meter, 0);
    meter.calibrate();
    expect(meter.add(double.nan, 0, 0, 0), isFalse);
    expect(meter.aligned(0), isFalse);
    expect(meter.add(0, 0, 0, 0), isFalse);
    expect(meter.add(30, 0, 0, 0), isFalse);
    for (var i = 0; i < 20; i++) {
      final a = (i.isEven ? 2 : -2) * pi / 180;
      meter.add(9.81 * sin(a), 9.81 * cos(a), 0, 0);
    }
    expect(meter.stable, isFalse);
  });

  test('Detecta aumento do erro e reinicia calibração por montagem', () {
    final meter = InclinationMeter();
    feed(meter, 0);
    meter.calibrate();
    feed(meter, 2);
    final a = 5 * pi / 180;
    meter.add(9.81 * sin(a), 9.81 * cos(a), 0, 0);
    expect(meter.movingAway, isTrue);
    meter.resetReading(resetCalibration: true);
    expect(meter.calibrated, isFalse);
    expect(meter.angle, isNull);
    expect(meter.movingAway, isFalse);
  });
}
