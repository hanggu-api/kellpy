import { describe, expect, it } from 'vitest';
import {
  expandStreetType, formatAddress, formatPostalCode, normalizeAddressText, normalizeState,
} from './addressFormat';

describe('normalizeAddressText', () => {
  it('expande abreviacoes de via, bairro, cidade, estado e CEP', () => {
    expect(normalizeAddressText(
      'Laboratorio De Analises Clinicas Antoniolli, Laboratory De Analises Clinicas Antoniolli, '
      + 'R. Duque de Cxaias, 310 - Vila Lobão, Imperatriz - MA, 65910-150',
    )).toBe(
      'Laboratorio De Analises Clinicas Antoniolli, Rua Duque de Cxaias, '
      + '310 - Vila Lobão, 65910-150',
    );
  });

  it('separa o numero colado ao logradouro e troca estado por sigla', () => {
    expect(normalizeAddressText(
      'Rodovia Pedro Neiva de Santana 220, Imperatriz - Maranhão, 65914-730, Brasil',
    )).toBe('Rodovia Pedro Neiva de Santana, 220, 65914-730');
  });

  it('remove o pais e normaliza CEP sem mascara', () => {
    expect(normalizeAddressText('Av. Brasil, 1500, Imperatriz - MA, 65910 150, Brasil'))
      .toBe('Avenida Brasil, 1500, 65910-150');
  });

  it('nao confunde bairro com cidade quando nao ha sigla', () => {
    expect(normalizeAddressText('Rua das Acacias, 45 - Vila Nova, Imperatriz'))
      .toBe('Rua das Acacias, 45 - Vila Nova');
  });

  it('mantem o texto quando o endereco nao tem partes reconheciveis', () => {
    expect(normalizeAddressText('Minha localizacao atual')).toBe('Minha localizacao atual');
  });

  it('descarta o trecho depois do logradouro (cidade)', () => {
    expect(normalizeAddressText('Rua Teste, Imperatriz')).toBe('Rua Teste');
  });

  it('trata o trecho antes do logradouro como nome do POI', () => {
    expect(normalizeAddressText('Padaria do Ze, Rua Teste'))
      .toBe('Padaria do Ze, Rua Teste');
  });

  it('devolve vazio para entrada vazia', () => {
    expect(normalizeAddressText(null)).toBe('');
    expect(normalizeAddressText('   ')).toBe('');
  });
});

describe('formatAddress', () => {
  it('omite partes vazias sem deixar separador pendurado', () => {
    expect(formatAddress({ street: 'Rua A', neighborhood: 'Centro' }))
      .toBe('Rua A - Centro');
    expect(formatAddress({ street: 'Rua A', number: '10', city: 'Imperatriz' }))
      .toBe('Rua A, 10');
    expect(formatAddress({})).toBe('');
  });

  it('usa o nome do estabelecimento antes do logradouro', () => {
    expect(formatAddress({
      name: 'Padaria do Ze', street: 'av. brasil', number: '1200',
      city: 'Imperatriz', state: 'maranhao', postalCode: '65900000',
    })).toBe('Padaria do Ze, Avenida Brasil, 1200, 65900-000');
  });
});

describe('helpers', () => {
  it('omite cidade e estado, mantendo o bairro', () => {
    // O app atende uma unica cidade: dentro dela, cidade e estado so poluem
    // a leitura. O bairro continua aparecendo.
    expect(normalizeAddressText(
      'R. Duque de Cxaias, 310 - Vila Lobão, Imperatriz - MA, 65910-150',
    )).toBe('Rua Duque de Cxaias, 310 - Vila Lobão, 65910-150');
    expect(normalizeAddressText('Rua Sem Bairro, 90, Imperatriz'))
      .toBe('Rua Sem Bairro, 90');
  });

  it('normaliza estado por extenso e por sigla', () => {
    expect(normalizeState('Maranhão')).toBe('MA');
    expect(normalizeState('ma')).toBe('MA');
    expect(normalizeState(null)).toBe('');
  });

  it('expande apenas abreviacoes de via', () => {
    expect(expandStreetType('r. Pedro Neiva')).toBe('Rua Pedro Neiva');
    expect(expandStreetType('Av. Standards')).toBe('Avenida Standards');
  });

  it('nao expande sigla no meio de outra palavra', () => {
    expect(expandStreetType('Avstandards 5')).toBe('Avstandards 5');
  });

  it('formata CEP', () => {
    expect(formatPostalCode('65910150')).toBe('65910-150');
    expect(formatPostalCode('65910-150')).toBe('65910-150');
  });
});
