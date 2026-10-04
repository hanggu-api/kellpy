import 'dotenv/config';

const API_BASE_URL = (process.env.SIM_API_BASE_URL ?? 'http://localhost:3001/api/v1').replace(/\/$/, '');
const PASSENGER_COUNT = Number(process.env.SIM_PASSENGER_COUNT ?? 10);
const REQUEST_INTERVAL_MS = Number(process.env.SIM_REQUEST_INTERVAL_MS ?? 30000);
const PASSWORD = process.env.SIM_PASSWORD ?? 'simulacao123';
const IMPERATRIZ = { lat: -5.5058, lng: -47.4537 };

type Point = { lat: number; lng: number };
type AuthResponse = { token: string; user: { id: string } };

function randomPoint(radiusKm: number): Point {
  const angle = Math.random() * Math.PI * 2;
  const distance = Math.sqrt(Math.random()) * radiusKm;
  return {
    lat: IMPERATRIZ.lat + (distance * Math.cos(angle)) / 111,
    lng: IMPERATRIZ.lng + (distance * Math.sin(angle)) / (111 * Math.cos(IMPERATRIZ.lat * Math.PI / 180)),
  };
}

async function request<T>(path: string, init: RequestInit = {}): Promise<T> {
  const response = await fetch(`${API_BASE_URL}${path}`, {
    ...init,
    headers: { 'content-type': 'application/json', ...(init.headers ?? {}) },
  });
  const body = await response.json().catch(() => ({}));
  if (!response.ok) throw new Error(`${response.status} ${path}: ${JSON.stringify(body)}`);
  return body as T;
}

async function loginOrRegister(index: number): Promise<AuthResponse> {
  const email = `sim-passageiro-${index}@velodireto.local`;
  try {
    return await request<AuthResponse>('/auth/login', {
      method: 'POST',
      body: JSON.stringify({ identifier: email, password: PASSWORD }),
    });
  } catch {
    return request<AuthResponse>('/auth/register', {
      method: 'POST',
      body: JSON.stringify({ name: `SIM Passageiro ${String(index).padStart(2, '0')}`, email, password: PASSWORD, role: 'CLIENT' }),
    });
  }
}

async function createRequest(token: string, index: number): Promise<void> {
  const origin = randomPoint(3.5);
  const destination = randomPoint(3.5);
  const category = Math.random() < 0.5 ? 'carro' : 'moto';
  const result = await request<{ id: string; status: string }>('/services', {
    method: 'POST',
    headers: { authorization: `Bearer ${token}` },
    body: JSON.stringify({
      title: `Corrida simulada ${index}`,
      category,
      originAddress: 'Localização simulada, Imperatriz - MA',
      originLat: origin.lat,
      originLng: origin.lng,
      destAddress: 'Destino simulado, Imperatriz - MA',
      destLat: destination.lat,
      destLng: destination.lng,
    }),
  });
  console.log(`[passenger-sim] passageiro ${index} pediu ${category}: ${result.id.slice(0, 8)} (${result.status})`);
}

async function main(): Promise<void> {
  if (process.env.ALLOW_PASSENGER_SIMULATOR !== 'true') {
    throw new Error(
      'Simulador de passageiros desativado (defina ALLOW_PASSENGER_SIMULATOR=true somente em ambiente de teste)',
    );
  }
  const passengers = await Promise.all(
    Array.from({ length: PASSENGER_COUNT }, (_, i) => loginOrRegister(i + 1)),
  );
  console.log(`[passenger-sim] ${PASSENGER_COUNT} passageiros prontos em ${API_BASE_URL}.`);

  let cursor = 0;
  const cycle = async () => {
    const index = (cursor++ % passengers.length);
    try {
      await createRequest(passengers[index].token, index + 1);
    } catch (error) {
      console.error('[passenger-sim] pedido falhou:', error);
    }
  };

  await cycle();
  setInterval(cycle, REQUEST_INTERVAL_MS);
}

main().catch((error) => {
  console.error('[passenger-sim] erro fatal:', error);
  process.exit(1);
});
