import 'package:flutter_test/flutter_test.dart';
import 'package:flowai/utils/address_format.dart';

void main() {
  group('normalizeAddressText', () {
    test('expande abreviacoes e mostra via, numero, bairro e CEP', () {
      expect(
        normalizeAddressText(
          'Laboratorio De Analises Clinicas Antoniolli, '
          'Laboratory De Analises Clinicas Antoniolli, R. Duque de Cxaias, '
          '310 - Vila Lobão, Imperatriz - MA, 65910-150',
        ),
        'Laboratorio De Analises Clinicas Antoniolli, Rua Duque de Cxaias, '
        '310 - Vila Lobão, 65910-150',
      );
    });

    test('formata endereco de corrida sem nome do estabelecimento', () {
      expect(
        normalizeAddressText(
          'Laboratorio de Analises Clinicas Antoniolli, '
          'Laboratorio De Analises Clinicas Antoniolli, R. Duque de Caxias, '
          '310 - Vila Lobão, Imperatriz - MA, 65910-150',
          includePlaceName: false,
        ),
        'Rua Duque de Caxias, 310 - Vila Lobão, 65910-150',
      );
    });

    test('separa o numero colado ao logradouro', () {
      expect(
        normalizeAddressText(
          'Rodovia Pedro Neiva de Santana 220, Imperatriz - '
          'Maranhão, 65914-730, Brasil',
        ),
        'Rodovia Pedro Neiva de Santana, 220, 65914-730',
      );
    });

    test('remove o pais e normaliza CEP sem mascara', () {
      expect(
        normalizeAddressText(
          'Av. Brasil, 1500, Imperatriz - MA, 65910 150, Brasil',
        ),
        'Avenida Brasil, 1500, 65910-150',
      );
    });

    test('nao confunde bairro com cidade quando nao ha sigla', () {
      expect(
        normalizeAddressText('Rua das Acacias, 45 - Vila Nova, Imperatriz'),
        'Rua das Acacias, 45 - Vila Nova',
      );
    });

    test('descarta o trecho depois do logradouro (cidade)', () {
      expect(normalizeAddressText('Rua Teste, Imperatriz'), 'Rua Teste');
    });

    test('omite cidade e estado, mantendo o bairro', () {
      // O app atende uma unica cidade: dentro dela, cidade e estado so
      // poluem a leitura. O bairro continua aparecendo.
      expect(
        normalizeAddressText(
          'R. Duque de Cxaias, 310 - Vila Lobão, Imperatriz - MA, 65910-150',
        ),
        'Rua Duque de Cxaias, 310 - Vila Lobão, 65910-150',
      );
      expect(
        normalizeAddressText('Rua Sem Bairro, 90, Imperatriz'),
        'Rua Sem Bairro, 90',
      );
    });

    test('inclui cidade e omite CEP para o cartão do destino', () {
      expect(
        normalizeAddressText(
          'Laboratorio Antoniolli, R. Duque de Caxias, '
          '310 - Vila Lobão, Imperatriz - MA, 65910-150, Brasil',
          includePlaceName: false,
          includePostalCode: false,
          includeCity: true,
        ),
        'Rua Duque de Caxias, 310 - Vila Lobão, Imperatriz',
      );
    });

    test('omite estado separado e ainda mostra a cidade', () {
      expect(
        normalizeAddressText(
          'Rua Central, 45, Centro, Imperatriz, MA, 65910-150, Brasil',
          includePlaceName: false,
          includePostalCode: false,
          includeCity: true,
        ),
        'Rua Central, 45 - Centro, Imperatriz',
      );
    });

    test('usa a cidade original quando o endereço do mapa não a traz', () {
      expect(
        normalizeAddressText(
          'Rua Central, 45 - Centro',
          includePlaceName: false,
          includePostalCode: false,
          includeCity: true,
          fallbackCity: 'Imperatriz',
        ),
        'Rua Central, 45 - Centro, Imperatriz',
      );
    });

    test('trata o trecho antes do logradouro como nome do POI', () {
      expect(
        normalizeAddressText('Padaria do Ze, Rua Teste'),
        'Padaria do Ze, Rua Teste',
      );
    });

    test('mantem texto sem partes reconheciveis', () {
      expect(
        normalizeAddressText('Minha localizacao atual'),
        'Minha localizacao atual',
      );
      expect(normalizeAddressText(''), '');
      expect(normalizeAddressText(null), '');
    });
  });

  group('helpers', () {
    test('normaliza estado', () {
      expect(normalizeState('Maranhão'), 'MA');
      expect(normalizeState('ma'), 'MA');
      expect(normalizeState(null), '');
    });

    test('expande apenas abreviacoes de via', () {
      expect(expandStreetType('r. Pedro Neiva'), 'Rua Pedro Neiva');
      expect(expandStreetType('Av. Standards'), 'Avenida Standards');
      expect(expandStreetType('Avstandards 5'), 'Avstandards 5');
    });

    test('formata CEP', () {
      expect(formatPostalCode('65910150'), '65910-150');
      expect(formatPostalCode('65910-150'), '65910-150');
    });

    test('omite partes vazias sem separador pendurado', () {
      expect(
        formatAddressParts(street: 'Rua A', neighborhood: 'Centro'),
        'Rua A - Centro',
      );
      expect(
        formatAddressParts(street: 'Rua A', number: '10', city: 'Imperatriz'),
        'Rua A, 10',
      );
      expect(formatAddressParts(), '');
    });
  });
}
