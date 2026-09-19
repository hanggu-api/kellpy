// ── Cliente HTTP com logs verbosos (causa de erros sempre visível) ──

const API_BASE = '/api/v1';
const TOKEN_KEY = 'vd_token';

function log(level: 'debug' | 'info' | 'error', tag: string, msg: string) {
  const ts = new Date().toISOString();
  const prefix = level === 'error' ? '❌' : level === 'info' ? 'ℹ️' : '🔍';
  // eslint-disable-next-line no-console
  console.log(`[${ts}] ${prefix} [${tag}] ${msg}`);
}

function safeBody(body: unknown): string {
  if (body === undefined) return '';
  try {
    const value = JSON.parse(JSON.stringify(body, (key, current) => {
      if (/password|token|secret|authorization/i.test(key)) return '[REDACTED]';
      return current;
    }));
    const serialized = JSON.stringify(value);
    return serialized.length > 1000 ? `${serialized.slice(0, 1000)}...` : serialized;
  } catch {
    return '[unserializable body]';
  }
}

export function getToken(): string | null {
  return localStorage.getItem(TOKEN_KEY);
}

export function setToken(token: string | null) {
  if (token) localStorage.setItem(TOKEN_KEY, token);
  else localStorage.removeItem(TOKEN_KEY);
}

export class ApiError extends Error {
  status: number;
  constructor(status: number, message: string) {
    super(message);
    this.status = status;
  }
}

async function request<T>(
  method: string,
  path: string,
  body?: unknown,
): Promise<T> {
  const url = `${API_BASE}${path}`;
  const sw = performance.now();
  log('debug', 'API', `→ ${method} ${url} ${safeBody(body)}`);

  const token = getToken();
  let resp: Response;
  try {
    resp = await fetch(url, {
      method,
      headers: {
        'Content-Type': 'application/json',
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
      },
      body: body !== undefined ? JSON.stringify(body) : undefined,
    });
  } catch (e) {
    log('error', 'API', `← ${method} ${url} → FALHA DE REDE após ${(performance.now() - sw).toFixed(0)}ms: ${e}`);
    throw new ApiError(0, 'Falha de conexão com o backend. Ele está rodando em :3001?');
  }

  const ms = (performance.now() - sw).toFixed(0);
  const text = await resp.text();

  if (!resp.ok) {
    let msg = text;
    try { msg = JSON.parse(text).error ?? text; } catch { /* mantém texto */ }
    log('error', 'API', `← ${method} ${url} → ${resp.status} (${ms}ms) | body: ${text.slice(0, 500)}`);
    if (resp.status === 401) setToken(null);
    throw new ApiError(resp.status, msg);
  }

  log('debug', 'API', `← ${method} ${url} → ${resp.status} (${ms}ms) | ${text.length} bytes`);
  return text ? JSON.parse(text) : (undefined as T);
}

export const api = {
  get: <T>(path: string) => request<T>('GET', path),
  post: <T>(path: string, body?: unknown) => request<T>('POST', path, body),
  patch: <T>(path: string, body?: unknown) => request<T>('PATCH', path, body),
  put: <T>(path: string, body?: unknown) => request<T>('PUT', path, body),
};

// ── Tipos ──

export interface Pagination {
  page: number;
  take: number;
  total: number;
  hasMore: boolean;
}

export interface AdminUsersResponse {
  data: AdminUser[];
  pagination: Pagination;
}

export interface AdminProvidersResponse {
  data: AdminProvider[];
  pagination: Pagination;
}

export interface AdminServicesResponse {
  data: AdminService[];
  pagination: Pagination;
}

export interface AdminUser {
  id: string;
  name: string;
  email: string | null;
  phone: string | null;
  role: string;
  active: boolean;
  createdAt: string;
  provider?: { available: boolean; ratingAvg: number | null } | null;
}

export interface AdminProvider {
  id: string;
  available: boolean;
  ratingAvg: number | null;
  lat: number | null;
  lng: number | null;
  user: { id: string; name: string; email: string | null; phone: string | null; active: boolean };
  _count: { requests: number; reviews: number };
}

export interface AdminService {
  id: string;
  title: string;
  status: string;
  suggestedPrice: string | number | null;
  originAddress: string;
  destAddress: string | null;
  createdAt: string;
  client: { name: string };
  provider: { user: { name: string } } | null;
}

export interface DashboardData {
  users: number;
  providers: number;
  services: number;
  inProgress: number;
  completed: number;
  recent: Array<{
    id: string;
    title: string;
    status: string;
    client: string;
    provider: string | null;
    createdAt: string;
  }>;
}

export interface ServiceRequestPage {
  id: string;
  title: string;
  status: string;
  category: string;
  originAddress: string;
  destAddress: string | null;
  suggestedPrice: string | number | null;
  paymentStatus: string;
  assignedDriver: {
    name: string;
    lat: number | null;
    lng: number | null;
    vehicleType: string | null;
    vehicleModel: string | null;
    vehiclePlate: string | null;
  } | null;
}

export interface ProviderProfile {
  id: string;
  userId: string;
  bio: string | null;
  serviceAreaRadiusKm: number;
  ratingAvg: number;
  ratingCount: number;
  vehicleType: string | null;
  vehicleModel: string | null;
  vehicleColor: string | null;
  vehiclePlate: string | null;
  available: boolean;
  active: boolean;
  createdAt: string;
  updatedAt: string;
  user: {
    id: string;
    name: string;
    email: string | null;
    phone: string | null;
    active: boolean;
  };
}

export interface Earnings {
  received: number;
  pending: number;
  completedTrips: number;
  method: string;
}

export interface AuditLog {
  id: string;
  action: string;
  entityType: string | null;
  entityId: string | null;
  actorId: string | null;
  metadata: unknown;
  ip: string | null;
  createdAt: string;
}
