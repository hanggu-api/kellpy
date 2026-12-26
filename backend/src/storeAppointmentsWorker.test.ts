import type { D1Database } from '@cloudflare/workers-types';
import { describe, expect, it } from 'vitest';
import { handleStoreAppointmentsRequest } from './storeAppointmentsWorker';

function createEnvironment(options: {
  appointment?: Record<string, unknown> | null;
  slotUpdateChanges?: number;
} = {}) {
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  const store = {
    id: 'store-1',
    placeId: 'place-1',
    slug: 'smille-foods',
    name: 'Smille Foods',
    status: 'active',
    bookingEnabled: 1,
  };
  const appointment = options.appointment ?? {
    id: 'appointment-1',
    userId: 'customer-1',
    slotId: 'slot-1',
    status: 'PENDING',
  };
  const database = {
    prepare(sql: string) {
      const statement = {
        values: [] as unknown[],
        bind(...values: unknown[]) {
          statement.values = values;
          return statement;
        },
        async first() {
          if (sql.includes('FROM "Store" s')) return store;
          if (sql.includes('FROM "StoreAvailabilitySlot" a')) {
            return {
              id: 'slot-1',
              storeId: 'store-1',
              date: new Date(Date.now() + 86_400_000).toISOString().slice(0, 10),
              startTime: '09:00',
              endTime: '09:30',
              status: 'AVAILABLE',
              professionalId: 'professional-1',
              professionalName: 'Ana',
              serviceId: 'service-1',
              serviceName: 'Corte',
              priceCents: 2500,
              durationMinutes: 30,
            };
          }
          if (sql.includes('FROM "StoreAppointment"')) return appointment;
          if (sql.includes('FROM "StoreAdmin"')) return { userId: 'owner-1' };
          if (sql.includes('FROM "User"')) return { name: 'Cliente de teste' };
          return null;
        },
        async all() {
          return { results: [] };
        },
        async run() {
          statements.push({ sql, values: statement.values });
          return {
            meta: {
              changes:
                sql.includes('UPDATE "StoreAvailabilitySlot"')
                  ? options.slotUpdateChanges ?? 1
                  : 1,
            },
          };
        },
      };
      return statement;
    },
  };
  return {
    env: { DB: database as unknown as D1Database },
    statements,
  };
}

const json = (body: unknown, status = 200) =>
  Response.json(body, { status });

describe('Cloudflare store appointment routes', () => {
  it('confirms a customer appointment and books its slot automatically', async () => {
    const environment = createEnvironment();
    const notifications: string[] = [];
    const response = await handleStoreAppointmentsRequest(
      new Request('https://api.example/api/v1/stores/smille-foods/appointments', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ slotId: 'slot-1', customerNote: 'Sem pressa' }),
      }),
      environment.env,
      '/stores/smille-foods/appointments',
      { id: 'customer-1', role: 'CLIENT' },
      json,
      async (userId, notification) => {
        notifications.push(`${userId}:${notification.type}`);
      },
    );

    expect(response?.status).toBe(201);
    expect(await response!.json()).toMatchObject({
      storeId: 'store-1',
      serviceName: 'Corte',
      professionalName: 'Ana',
      status: 'CONFIRMED',
      customerNote: 'Sem pressa',
    });
    expect(environment.statements).toHaveLength(2);
    expect(environment.statements[0]?.sql).toContain(
      `"status"='BOOKED'`,
    );
    expect(environment.statements[1]?.sql).toContain("'CONFIRMED'");
    expect(notifications).toEqual([
      'owner-1:STORE_APPOINTMENT_REQUEST',
      'customer-1:STORE_APPOINTMENT_STATUS',
    ]);
  });

  it('rejects a slot claimed concurrently before creating an appointment', async () => {
    const environment = createEnvironment({ slotUpdateChanges: 0 });
    const response = await handleStoreAppointmentsRequest(
      new Request('https://api.example/api/v1/stores/smille-foods/appointments', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ slotId: 'slot-1', customerNote: null }),
      }),
      environment.env,
      '/stores/smille-foods/appointments',
      { id: 'customer-1', role: 'CLIENT' },
      json,
    );

    expect(response?.status).toBe(409);
    expect(environment.statements).toHaveLength(1);
    expect(environment.statements[0]?.sql).toContain(`"status"='BOOKED'`);
  });

  it('accepts a booking when the optional customer note is omitted', async () => {
    const environment = createEnvironment();
    const response = await handleStoreAppointmentsRequest(
      new Request('https://api.example/api/v1/stores/smille-foods/appointments', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ slotId: 'slot-1' }),
      }),
      environment.env,
      '/stores/smille-foods/appointments',
      { id: 'customer-1', role: 'CLIENT' },
      json,
    );

    expect(response?.status).toBe(201);
    expect(await response!.json()).toMatchObject({
      status: 'CONFIRMED',
      customerNote: null,
    });
  });

  it('confirms a pending request and reserves its slot', async () => {
    const environment = createEnvironment();
    const notifications: string[] = [];
    const response = await handleStoreAppointmentsRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/store-1/appointments/appointment-1',
        {
          method: 'PATCH',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ status: 'CONFIRMED', merchantNote: 'Até breve' }),
        },
      ),
      environment.env,
      '/provider/stores/store-1/appointments/appointment-1',
      { id: 'provider-1', role: 'PROVIDER' },
      json,
      async (userId, notification) => {
        notifications.push(`${userId}:${notification.type}`);
      },
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      id: 'appointment-1',
      status: 'CONFIRMED',
      merchantNote: 'Até breve',
    });
    expect(environment.statements).toHaveLength(2);
    expect(environment.statements[1]?.values[0]).toBe('BOOKED');
    expect(notifications).toEqual(['customer-1:STORE_APPOINTMENT_STATUS']);
  });

  it('rejects appointment management for clients before querying the store', async () => {
    const environment = createEnvironment();
    const response = await handleStoreAppointmentsRequest(
      new Request(
        'https://api.example/api/v1/provider/stores/store-1/appointments',
      ),
      environment.env,
      '/provider/stores/store-1/appointments',
      { id: 'client-1', role: 'CLIENT' },
      json,
    );

    expect(response?.status).toBe(403);
    expect(environment.statements).toHaveLength(0);
  });
});
