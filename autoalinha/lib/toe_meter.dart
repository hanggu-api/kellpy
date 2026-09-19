import 'dart:math';

/// Medidor horizontal experimental (toe/convergência relativa).
///
/// EIXOS (celular encostado no plano da roda, tela para fora, topo para cima):
/// - X do celular = ao longo do carro (frente/trás).
/// - Y do celular = vertical (para cima). É o eixo de rotação do toe.
/// - Z do celular = normal da roda (para fora da roda, lateral do carro).
/// No carro, esse giro vertical equivale ao eixo Z (vertical). Por isso
/// "as rodas usam o eixo Z": o ângulo medido é o giro da normal Z da roda
/// projetado no plano paralelo ao chão (referência = gravidade).
///
/// Procedimento: mesma orientação nas duas rodas, zerar na traseira do mesmo
/// lado e medir a dianteira. Valor = `dianteira - traseira` no plano
/// horizontal. Positivo = dianteira mais para a DIREITA, negativo = mais
/// para a ESQUERDA.
///
/// Não mede cáster, camber, convergência absoluta nem certifica
/// alinhamento. Sensível a metal/motores/imãs próximos.
class ToeMeter {
  ToeMeter({this.stabilityWindow = 1.0, this.tolerance = 0.5});

  /// Janela de estabilidade em graus para as últimas amostras.
  final double stabilityWindow;

  /// Tolerância demonstrativa em graus para considerar "paralela".
  final double tolerance;

  final List<double> _samples = [];
  double? _filteredYaw;
  double? rawYaw;
  double offset = 0;
  bool calibrated = false;
  double? _previousError;
  bool movingAway = false;

  /// Motivo da última rejeição: 'movimento', 'inclinacao', 'magnetico',
  /// 'sinal_fraco' ou 'invalido'. Nulo quando a última amostra foi aceita.
  String? lastReject;

  /// Ângulo relativo assinado em graus, enrolado em [-180, 180].
  /// Positivo = para a direita, negativo = para a esquerda.
  double? get relative => rawYaw == null ? null : wrapAngle(rawYaw! - offset);

  /// Referência traseira guardada no momento do zero (yaw absoluto filtrado).
  double? get rearReference => calibrated ? offset : null;

  /// Leitura atual (yaw absoluto filtrado) da roda sendo medida.
  double? get currentYaw => rawYaw;

  bool get stable {
    if (_samples.length != 15) return false;
    // Amostras circulares: dispersão em torno da primeira amostra para não
    // quebrar no salto -180/+180.
    final base = _samples.first;
    var minDiff = 0.0;
    var maxDiff = 0.0;
    for (final s in _samples) {
      final d = wrapAngle(s - base);
      if (d < minDiff) minDiff = d;
      if (d > maxDiff) maxDiff = d;
    }
    return maxDiff - minDiff <= stabilityWindow;
  }

  /// Funde uma amostra de acelerômetro (m/s², com gravidade) com uma de
  /// magnetômetro (µT). Retorna false quando a amostra é rejeitada.
  void _reject(String reason) {
    lastReject = reason;
    resetReading();
  }

  bool add(
    double ax,
    double ay,
    double az,
    double mx,
    double my,
    double mz, [
    double target = 0,
  ]) {
    if (!ax.isFinite ||
        !ay.isFinite ||
        !az.isFinite ||
        !mx.isFinite ||
        !my.isFinite ||
        !mz.isFinite) {
      _reject('invalido');
      return false;
    }
    final accelMagnitude = sqrt(ax * ax + ay * ay + az * az);
    if (!accelMagnitude.isFinite || (accelMagnitude - 9.81).abs() > 1.2) {
      // Movimento forte ou queda livre: não é só gravidade.
      _reject('movimento');
      return false;
    }
    // Celular fora do plano aprox. vertical: a bússola compensada perde
    // referência com o chão e o ângulo esquerda/direita não é confiável.
    // Exige |gravidade lateral| e |gravidade p/ fora da tela| pequenas.
    final tiltX = ax.abs() / accelMagnitude;
    final tiltZ = az.abs() / accelMagnitude;
    if (tiltX > 0.35 || tiltZ > 0.35) {
      _reject('inclinacao');
      return false;
    }
    final magMagnitude = sqrt(mx * mx + my * my + mz * mz);
    // Campo terrestre típico: ~25-65 µT. Fora disso há grande chance de
    // interferência (metal, motor ligado, imã de suporte, etc.).
    if (!magMagnitude.isFinite || magMagnitude < 20 || magMagnitude > 70) {
      _reject('magnetico');
      return false;
    }

    final pitch = atan2(-ax, sqrt(ay * ay + az * az));
    final roll = atan2(ay, az);
    final cosPitch = cos(pitch);
    final sinPitch = sin(pitch);
    final cosRoll = cos(roll);
    final sinRoll = sin(roll);

    // Projeção do vetor magnético no plano horizontal.
    final xh = mx * cosPitch + mz * sinPitch;
    final yh = mx * sinRoll * sinPitch + my * cosRoll - mz * sinRoll * cosPitch;
    if (!xh.isFinite || !yh.isFinite) {
      _reject('invalido');
      return false;
    }
    if (sqrt(xh * xh + yh * yh) < 10) {
      // Projeção horizontal fraca demais para uma guinada confiável.
      _reject('sinal_fraco');
      return false;
    }

    final instantYaw = atan2(yh, xh) * 180 / pi;
    if (!instantYaw.isFinite) {
      _reject('invalido');
      return false;
    }
    // Interpolação linear simples quebra no salto -180/+180. Interpola no
    // círculo somando apenas a diferença enrolada em [-180, 180].
    _filteredYaw = _filteredYaw == null
        ? instantYaw
        : wrapAngle(
            _filteredYaw! + (wrapAngle(instantYaw - _filteredYaw!)) * 0.2,
          );
    rawYaw = _filteredYaw;
    _samples.add(rawYaw!);
    if (_samples.length > 15) _samples.removeAt(0);
    lastReject = null;

    final error = (relative! - target).abs();
    movingAway =
        _previousError != null &&
        error > tolerance &&
        error - _previousError! > 0.05;
    _previousError = error;
    return true;
  }

  bool aligned([double target = 0]) =>
      calibrated &&
      stable &&
      relative != null &&
      (relative! - target).abs() <= tolerance;

  /// Zera a referência (normalmente na roda traseira do mesmo lado).
  bool calibrate() {
    if (!stable || rawYaw == null) return false;
    offset = rawYaw!;
    calibrated = true;
    _previousError = null;
    movingAway = false;
    return true;
  }

  void resetReading({bool resetCalibration = false}) {
    _samples.clear();
    _filteredYaw = null;
    rawYaw = null;
    _previousError = null;
    movingAway = false;
    if (resetCalibration) {
      calibrated = false;
      offset = 0;
    }
  }

  /// Diferença assinada enrolada em [-180, 180].
  static double wrapAngle(double angle) => ((angle + 540) % 360) - 180;
}
