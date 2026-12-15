import { describe, expect, it } from 'vitest';

import { placeGroupLabel, resolvePlaceGroup } from './place_groups';

describe('resolvePlaceGroup (Parte 1)', () => {
  it('agrupa comida: restaurante, lanchonete, padaria e outros que vendem comida', () => {
    expect(resolvePlaceGroup(['restaurant'], 'restaurant', 'Restaurante Smille Foods')).toBe('food');
    expect(resolvePlaceGroup(['bakery'], '', 'Padaria Pão Quente')).toBe('food');
    expect(resolvePlaceGroup(['cafe'], '', 'Lanchonete do Centro')).toBe('food');
    expect(resolvePlaceGroup(['fast_food'], '', 'Hamburgueria Top')).toBe('food');
    expect(resolvePlaceGroup(['ice_cream'], '', 'Sorveteria')).toBe('food');
    expect(resolvePlaceGroup(['tea_house'], '', 'Casa de chá')).toBe('food');
  });

  it('não classifica barbearia como estabelecimento de comida', () => {
    expect(resolvePlaceGroup(['barber'], '', 'Barbearia do Centro')).toBe('generic');
  });

  it('agrupa farmácia', () => {
    expect(resolvePlaceGroup(['pharmacy'], 'pharmacy', 'Drogaria Modelo')).toBe('pharmacy');
    expect(resolvePlaceGroup(['establishment'], '', 'Farmácia Preço Baixo')).toBe('pharmacy');
  });

  it('agrupa posto de combustível', () => {
    expect(resolvePlaceGroup(['gas_station'], '', 'Posto Ipiranga')).toBe('fuel');
    expect(resolvePlaceGroup(['establishment'], '', 'Posto de gasolina')).toBe('fuel');
  });

  it('agrupa hotel', () => {
    expect(resolvePlaceGroup(['lodging'], '', 'Hotel Imperial')).toBe('hotel');
    expect(resolvePlaceGroup(['establishment'], '', 'Pousada Boa Vista')).toBe('hotel');
  });

  it('cai no genérico quando não reconhece', () => {
    expect(resolvePlaceGroup(['street_address'], '', 'Rua Teste')).toBe('generic');
    expect(resolvePlaceGroup([], '', '')).toBe('generic');
  });

  it('rotula os grupos em pt-BR', () => {
    expect(placeGroupLabel('food')).toBe('Comida');
    expect(placeGroupLabel('pharmacy')).toBe('Farmácia');
    expect(placeGroupLabel('fuel')).toBe('Posto');
    expect(placeGroupLabel('hotel')).toBe('Hotel');
    expect(placeGroupLabel('generic')).toBe('Local');
  });
});
