import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:flowai/widgets/osm_map.dart';

/// Cobre a inclinação 3D do mapa (`OsmMap.pitch`, usado nas telas de passageiro
/// e de motorista).
///
/// Como o `flutter_map` não tem pitch, a inclinação é uma projeção em
/// perspectiva aplicada sobre a viewport ([mapPitchMatrix]). O ponto crítico é
/// que a projeção **não deixe faixa vazia** nas bordas: todo ponto da viewport
/// precisa vir de dentro do retângulo do mapa.
void main() {
  // Alturas reais das telas: mini-mapa do cartão (220), mapa do passageiro
  // (~400-620) e radar em tela cheia (~900+).
  const heights = [220.0, 400.0, 620.0, 900.0, 1200.0];
  const widths = [320.0, 400.0];
  const pitches = [10.0, 22.0, 30.0, 42.0, 55.0, 65.0, 90.0];

  test('pitch 0 mantém a visão 2D (matriz identidade)', () {
    expect(mapPitchMatrix(pitch: 0, height: 800), equals(Matrix4.identity()));
  });

  test('a projeção inclinada cobre toda a viewport (sem faixa vazia)', () {
    for (final height in heights) {
      for (final pitch in pitches) {
        for (final width in widths) {
          final inverse = mapPitchMatrix(pitch: pitch, height: height)
            ..invert();
          for (final corner in _corners(width, height)) {
            // Pré-imagem do canto da viewport: se cair fora do retângulo do
            // mapa ([-w/2, w/2] x [-h/2, h/2]) sobraria fundo vazio na tela.
            final source = _project(inverse, corner);
            expect(
              source.dx,
              inInclusiveRange(-width / 2 - 0.5, width / 2 + 0.5),
              reason: 'pitch=$pitch h=$height w=$width canto=$corner',
            );
            expect(
              source.dy,
              inInclusiveRange(-height / 2 - 0.5, height / 2 + 0.5),
              reason: 'pitch=$pitch h=$height w=$width canto=$corner',
            );
          }
        }
      }
    }
  });

  test('o topo encolhe e a base cresce (leitura 3D)', () {
    const height = 800.0;
    final matrix = mapPitchMatrix(pitch: 42, height: height);
    final topRow = _rowWidth(matrix, y: -height / 2 + 1);
    final bottomRow = _rowWidth(matrix, y: height / 2 - 1);
    // A base fica sensivelmente maior que o topo — é o que dá a sensação de
    // profundidade (horizonte ao longe).
    expect(bottomRow, greaterThan(topRow * 1.2));
  });

  test('pitch alto continua cobrindo (clamp de 65 graus)', () {
    final low = mapPitchMatrix(pitch: 65, height: 620);
    final high = mapPitchMatrix(pitch: 120, height: 620);
    expect(high, equals(low));
  });
}

List<Offset> _corners(double width, double height) => [
  Offset(-width / 2, -height / 2),
  Offset(width / 2, -height / 2),
  Offset(-width / 2, height / 2),
  Offset(width / 2, height / 2),
];

/// Projeta um ponto do plano do mapa (z = 0) na tela, com a divisão por `w`
/// que a projeção em perspectiva exige.
Offset _project(Matrix4 matrix, Offset point) {
  double mul(int row, double x, double y) =>
      matrix.entry(row, 0) * x + matrix.entry(row, 1) * y + matrix.entry(row, 3);
  final w = mul(3, point.dx, point.dy);
  return Offset(mul(0, point.dx, point.dy) / w, mul(1, point.dx, point.dy) / w);
}

/// Largura (em pixels de tela) de um segmento horizontal do plano em [y].
double _rowWidth(Matrix4 matrix, {required double y}) {
  const half = 100.0;
  final left = _project(matrix, Offset(-half, y));
  final right = _project(matrix, Offset(half, y));
  return (right.dx - left.dx).abs();
}
