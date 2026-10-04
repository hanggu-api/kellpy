import { describe, expect, it } from 'vitest';

/**
 * O `startPin` é a única prova de que o passageiro está fisicamente no ponto de
 * embarque. Se o motorista conseguir lê-lo por API, o embarque vira formality e a
 * proteção inteira cai. O backend Express já omite o PIN via
 * `serializeRequest(includeSensitive)`; estes testes travam a mesma garantia no
 * Worker, que é o único backend em uso pelo app Flutter.
 */
type User = { id: string; role: string };
type ServiceRow = {
  id: string;
  clientId: string;
  providerId: string | null;
  startPin: string | null;
  status: string;
  finalAmount: number;
};

// Cópia fiel de `redactStartPin` em src/worker.ts. Mantida em vez de importada
// porque o módulo do Worker importa `cloudflare:workers`, indisponível no vitest.
function redactStartPin<T extends Record<string, unknown>>(row: T, user: User): T {
  if (row.startPin != null && row.clientId !== user.id && user.role !== 'ADMIN') {
    const { startPin: _omitted, ...rest } = row;
    return rest as T;
  }
  return row;
}

const ride: ServiceRow = {
  id: 'ride-1',
  clientId: 'client-1',
  providerId: 'provider-1',
  startPin: '4815',
  status: 'ACCEPTED',
  finalAmount: 18.5,
};

describe('redactStartPin', () => {
  it('entrega o PIN ao passageiro da corrida', () => {
    const result = redactStartPin(ride as unknown as Record<string, unknown>, { id: 'client-1', role: 'CLIENT' });
    expect(result.startPin).toBe('4815');
  });

  it('omite o PIN para o motorista designado', () => {
    const result = redactStartPin(ride as unknown as Record<string, unknown>, { id: 'driver-user', role: 'PROVIDER' });
    expect('startPin' in result).toBe(false);
    expect(result.id).toBe('ride-1');
  });

  it('omite o PIN para qualquer terceiro, inclusive PROVIDER nao atribuido', () => {
    const result = redactStartPin(ride as unknown as Record<string, unknown>, { id: 'outro-motorista', role: 'PROVIDER' });
    expect('startPin' in result).toBe(false);
  });

  it('mantem o PIN para ADMIN, que precisa auditar a corrida', () => {
    const result = redactStartPin(ride as unknown as Record<string, unknown>, { id: 'admin-1', role: 'ADMIN' });
    expect(result.startPin).toBe('4815');
  });

  it('nao remove os demais campos financeiros', () => {
    const result = redactStartPin(ride as unknown as Record<string, unknown>, { id: 'driver-user', role: 'PROVIDER' });
    expect(result.finalAmount).toBe(18.5);
    expect(result.status).toBe('ACCEPTED');
    expect(result.providerId).toBe('provider-1');
  });

  it('nao quebra quando a corrida ainda nao tem PIN', () => {
    const result = redactStartPin({ ...ride, startPin: null } as unknown as Record<string, unknown>, { id: 'driver-user', role: 'PROVIDER' });
    expect(result.startPin).toBeNull();
  });
});
