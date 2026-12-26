// ── Cliente HTTP com logs verbosos (causa de erros sempre visível) ──

const API_BASE = "/api/v1";
const TOKEN_KEY = "vd_token";

function log(level: "debug" | "info" | "error", tag: string, msg: string) {
  if (import.meta.env.PROD && level === "debug") return;
  const ts = new Date().toISOString();
  const prefix = level === "error" ? "❌" : level === "info" ? "ℹ️" : "🔍";
  // eslint-disable-next-line no-console
  console.log(`[${ts}] ${prefix} [${tag}] ${msg}`);
}

function safeBody(body: unknown): string {
  if (body === undefined) return "";
  try {
    const value = JSON.parse(
      JSON.stringify(body, (key, current) => {
        if (/password|token|secret|authorization/i.test(key))
          return "[REDACTED]";
        return current;
      }),
    );
    const serialized = JSON.stringify(value);
    return serialized.length > 1000
      ? `${serialized.slice(0, 1000)}...`
      : serialized;
  } catch {
    return "[unserializable body]";
  }
}

export function getToken(): string | null {
  return localStorage.getItem(TOKEN_KEY);
}

export function getTokenRole(): string | null {
  const token = getToken();
  if (!token) return null;
  try {
    const payload = token.split(".")[1];
    const decoded = JSON.parse(
      atob(payload.replace(/-/g, "+").replace(/_/g, "/")),
    );
    return typeof decoded.role === "string" ? decoded.role : null;
  } catch {
    return null;
  }
}

export function setToken(token: string | null) {
  if (token) localStorage.setItem(TOKEN_KEY, token);
  else localStorage.removeItem(TOKEN_KEY);
}

export class ApiError extends Error {
  status: number;
  details?: Record<string, unknown>;
  constructor(
    status: number,
    message: string,
    details?: Record<string, unknown>,
  ) {
    super(message);
    this.status = status;
    this.details = details;
  }
}

interface RequestOptions {
  clearTokenOnUnauthorized?: boolean;
  timeoutMs?: number;
}

async function request<T>(
  method: string,
  path: string,
  body?: unknown,
  extraHeaders: Record<string, string> = {},
  options: RequestOptions = {},
): Promise<T> {
  const url = `${API_BASE}${path}`;
  const sw = performance.now();
  log("debug", "API", `→ ${method} ${url} ${safeBody(body)}`);

  const token = getToken();
  const controller = new AbortController();
  const timeout = window.setTimeout(
    () => controller.abort(),
    options.timeoutMs ?? (method === "GET" ? 15_000 : 30_000),
  );
  let resp: Response;
  try {
    resp = await fetch(url, {
      method,
      headers: {
        "Content-Type": "application/json",
        ...extraHeaders,
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
      },
      body: body !== undefined ? JSON.stringify(body) : undefined,
      signal: controller.signal,
    });
  } catch (e) {
    if (e instanceof DOMException && e.name === "AbortError") {
      throw new ApiError(
        408,
        "A solicitação excedeu o tempo limite. Tente novamente.",
      );
    }
    log(
      "error",
      "API",
      `← ${method} ${url} → FALHA DE REDE após ${(performance.now() - sw).toFixed(0)}ms: ${e}`,
    );
    throw new ApiError(
      0,
      "Falha de conexão com o backend. Ele está rodando em :3001?",
    );
  } finally {
    window.clearTimeout(timeout);
  }

  const ms = (performance.now() - sw).toFixed(0);
  const text = await resp.text();

  if (!resp.ok) {
    let errorBody: Record<string, unknown> | undefined;
    try {
      const parsed: unknown = JSON.parse(text);
      if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
        errorBody = parsed as Record<string, unknown>;
      }
    } catch {
      /* mantém o texto da resposta */
    }
    const msg = typeof errorBody?.error === "string" ? errorBody.error : text;
    log(
      "error",
      "API",
      `← ${method} ${url} → ${resp.status} (${ms}ms) | body: ${text.slice(0, 500)}`,
    );
    if (resp.status === 401 && options.clearTokenOnUnauthorized !== false)
      setToken(null);
    throw new ApiError(resp.status, msg, errorBody);
  }

  log(
    "debug",
    "API",
    `← ${method} ${url} → ${resp.status} (${ms}ms) | ${text.length} bytes`,
  );
  return text ? JSON.parse(text) : (undefined as T);
}

export async function logout(): Promise<void> {
  try {
    await request<void>("POST", "/auth/logout");
  } catch {
    // A local logout must still finish when the API is unavailable.
  } finally {
    setToken(null);
  }
}

export const api = {
  get: <T>(path: string) => request<T>("GET", path),
  post: <T>(
    path: string,
    body?: unknown,
    headers?: Record<string, string>,
    options?: RequestOptions,
  ) => request<T>("POST", path, body, headers, options),
  patch: <T>(path: string, body?: unknown) => request<T>("PATCH", path, body),
  put: <T>(path: string, body?: unknown) => request<T>("PUT", path, body),
  delete: <T>(path: string) => request<T>("DELETE", path),
};

export async function uploadAdminAppAsset<T = AdminAppAsset>(
  key: string,
  file: File,
): Promise<T> {
  const url = `${API_BASE}/admin/app-assets/${encodeURIComponent(key)}`;
  const token = getToken();
  log("debug", "API", `→ PUT ${url} [image ${file.type}, ${file.size} bytes]`);
  let response: Response;
  try {
    response = await fetch(url, {
      method: "PUT",
      headers: {
        "Content-Type": file.type,
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
      },
      body: file,
    });
  } catch (cause) {
    log("error", "API", `← PUT ${url} → falha de rede: ${cause}`);
    throw new ApiError(0, "Falha de conexão com o backend.");
  }

  const text = await response.text();
  if (!response.ok) {
    let message = text;
    try {
      const body: unknown = JSON.parse(text);
      if (
        body &&
        typeof body === "object" &&
        "error" in body &&
        typeof body.error === "string"
      ) {
        message = body.error;
      }
    } catch {
      // Keep the response text when it is not JSON.
    }
    if (response.status === 401) setToken(null);
    throw new ApiError(response.status, message);
  }
  return text ? (JSON.parse(text) as T) : (undefined as T);
}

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

export interface AdminStore {
  id: string;
  name: string;
  address: string;
  neighborhood: string | null;
  city: string;
  state: string;
  postcode: string | null;
  lat: number;
  lng: number;
  category: string;
  phone: string | null;
  website: string | null;
  openingHours: string | null;
  openNow: boolean | null;
  active: boolean;
  email: string | null;
  instagram: string | null;
  facebook: string | null;
  whatsapp: string | null;
  social: string | null;
  source: string;
  updatedAt: string;
}

export interface AdminStoresResponse {
  data: AdminStore[];
  pagination: Pagination;
}

export interface AdminStoreLinkRequest {
  id: string;
  userId: string;
  userName: string;
  userEmail: string | null;
  userPhone: string | null;
  storeName: string;
  storeAddress: string;
  storePhone: string;
  status: "PENDING" | "APPROVED" | "REJECTED";
  reviewReason: string | null;
  approvedStoreId: string | null;
  createdAt: string;
  reviewedAt: string | null;
  reviewedBy: string | null;
  requestType: string;
  sourcePlaceId: string | null;
  mapboxPlaceId: string | null;
  latitude: number | null;
  longitude: number | null;
  businessCategoryId: string | null;
  businessCategoryName: string | null;
  capabilitiesJson: string | null;
  businessQuestionsJson: string | null;
  professionCodesJson: string | null;
  professionNames: string | null;
  businessProfileJson: string | null;
  placeCity: string | null;
  placeState: string | null;
  placeNeighborhood: string | null;
  placePostcode: string | null;
  placeCategory: string | null;
}

export interface AdminStoreLinkRequestsResponse {
  data: AdminStoreLinkRequest[];
}

export interface AdminAppAsset {
  key: string;
  contentType: string;
  sizeBytes: number;
  updatedAt: string;
  url: string;
}

export interface AdminAppAssetsResponse {
  assets: AdminAppAsset[];
}

export interface AdminRegionalPriceOffering {
  id: string;
  professionCode: string;
  title: string;
}

export interface AdminRegionalPrice {
  id: string;
  serviceOfferingId: string;
  serviceTitle: string;
  state: string;
  city: string | null;
  multiplier: number;
  basePriceCents: number;
  active: boolean;
  updatedAt: string;
}

export interface AdminRegionalPricesResponse {
  offerings: AdminRegionalPriceOffering[];
  data: AdminRegionalPrice[];
}

export interface AdminProvidersResponse {
  data: AdminProvider[];
  pagination: Pagination;
}

export interface AdminLiveDelivery {
  id: string;
  orderId: string;
  storeId: string;
  storeName: string;
  courierId: string;
  courierName: string;
  assignmentStatus: "ASSIGNED" | "PICKED_UP";
  orderStatus: string;
  assignmentUpdatedAt: string;
  lat: number | null;
  lng: number | null;
  locationUpdatedAt: string | null;
  destinationLat: number | null;
  destinationLng: number | null;
}

export interface AdminLiveDeliveriesResponse {
  data: AdminLiveDelivery[];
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
  stripeAccountId: string | null;
  ratingAvg: number | null;
  lat: number | null;
  lng: number | null;
  user: {
    id: string;
    name: string;
    email: string | null;
    phone: string | null;
    active: boolean;
  };
  _count: { requests: number; reviews: number; demoPayouts: number };
}

export interface AdminProviderConnectStatus {
  stripeAccountId: string | null;
  stripeStatus: {
    connected: boolean;
    detailsSubmitted: boolean;
    transfersEnabled: boolean;
    payoutsEnabled: boolean;
    requirementsDue: string[];
    requirementsPastDue: string[];
    requirementsPendingVerification: string[];
    requirementsEventuallyDue: string[];
    requirementErrors: { requirement: string; reason: string; code: string }[];
    disabledReason: string | null;
  };
  lastError: {
    code: string;
    type: string | null;
    param: string | null;
    status: number | null;
    requestId: string | null;
    message: string | null;
    occurredAt: string | null;
  } | null;
}

export interface AdminDemoPayout {
  id: string;
  amountCents: number;
  currency: string;
  createdAt: string;
  simulated: true;
  label: string;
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

/** Detalhe de uma viagem, devolvido por GET /admin/services/:id. */
export interface AdminServiceDetail extends AdminService {
  description: string | null;
  category: string;
  paymentMethod: string;
  paymentStatus: string;
  finalAmount: string | number | null;
  updatedAt: string;
  cancelledBy: string | null;
  cancellationReason: string | null;
  routeDistanceM: number | null;
  routeDurationS: number | null;
  driverAcceptedAt: string | null;
  driverMovedAt: string | null;
  arrivedAt: string | null;
  pinVerifiedAt: string | null;
  paidAt: string | null;
  client: {
    id: string;
    name: string;
    phone: string | null;
    email: string | null;
    active: boolean;
  };
  provider: {
    id: string;
    available: boolean;
    ratingAvg: number;
    ratingCount: number;
    vehiclePlate: string | null;
    vehicleModel: string | null;
    user: { id: string; name: string; phone: string | null; active: boolean };
  } | null;
  reviews: Array<{
    id: string;
    rating: number;
    comment: string | null;
    createdAt: string;
  }>;
  stops: Array<{
    id: string;
    address: string;
    routeFee: string | number;
    requestedAt: string;
    arrivedAt: string | null;
    completedAt: string | null;
  }>;
  offers: Array<{
    id: string;
    status: string;
    createdAt: string;
    respondedAt: string | null;
    price: string | number;
    provider: { id: string; name: string };
  }>;
  fareAdjustments: Array<{
    id: string;
    type: string;
    amount: string | number;
    reason: string;
    createdAt: string;
  }>;
  paymentTransactions: Array<{
    id: string;
    method: string;
    status: string;
    amount: string | number;
    idempotencyKey: string;
    externalId: string | null;
    createdAt: string;
    updatedAt: string;
  }>;
  incidents: Array<{
    id: string;
    type: string;
    status: string;
    startedAt: string;
    detectedAt: string | null;
    endedAt: string | null;
    reviewedAt: string | null;
    reviewedById: string | null;
    reviewNote: string | null;
    maxDistanceM: number | null;
  }>;
  rideLocations: Array<{
    id: string;
    lat: number;
    lng: number;
    capturedAt: string;
  }>;
  tripLocations: Array<{
    id: string;
    lat: number;
    lng: number;
    capturedAt: string;
  }>;
  plannedRoute: Array<{ lat: number; lng: number }> | null;
  events: Array<{
    id: string;
    actorId: string | null;
    actor: { id: string; name: string; role: string } | null;
    action: string;
    metadata: unknown;
    createdAt: string;
  }>;
  calculated: {
    secondsFromRequestToAcceptance: number | null;
    secondsFromDriverDepartureToPickup: number | null;
    secondsFromArrivalToBoarding: number | null;
    tripDurationSeconds: number | null;
    secondsFromDropoffToPayment: number | null;
    secondsFromDropoffToNextMovement: number | null;
    actualDistanceM: number | null;
    plannedDistanceM: number | null;
    distanceOverPlanRatio: number | null;
    averageTripSpeedKmh: number | null;
    pinAttempts: { total: number; incorrect: number } | null;
    routeDeviationMonitoringAvailable: boolean;
    providerLocationSamples: number;
  };
}

export interface AdminRideOperations {
  days: number;
  since: string;
  activeByStatus: Record<string, number>;
  incidentsToReview: number;
  failedPayments: number;
  completedUnpaid: number;
  cancellations: Array<{
    id: string;
    serviceId: string;
    title: string;
    type: 'PROPOSAL' | 'CANCELLATION';
    status: string;
    serviceStatus: string;
    initiator: 'PASSENGER' | 'DRIVER' | 'OPERATOR' | 'UNKNOWN';
    reason: string | null;
    stage: string;
    activityAt: string;
    clientName: string;
    providerName: string | null;
  }>;
  averages: {
    requestToAcceptance: { seconds: number | null; sampleSize: number };
    driverDepartureToPickup: { seconds: number | null; sampleSize: number };
    pickupWait: { seconds: number | null; sampleSize: number };
    tripDuration: { seconds: number | null; sampleSize: number };
    dropoffToPayment: { seconds: number | null; sampleSize: number };
  };
}

export interface AdminRideIncidentQueue {
  data: Array<{
    id: string;
    type: string;
    status: string;
    startedAt: string;
    detectedAt: string | null;
    maxDistanceM: number | null;
    serviceRequest: {
      id: string;
      title: string;
      status: string;
      originAddress: string;
      destAddress: string | null;
      client: { name: string };
      provider: { user: { name: string } } | null;
    };
  }>;
  total: number;
}

export interface AdminMetrics {
  days: number;
  since: string;
  total: number;
  completed: number;
  cancelled: number;
  active: number;
  revenue: number;
  ticket: number;
  completionRate: number;
  cancellationRate: number;
  ratingAvg: number | null;
  ratingCount: number;
  byStatus: Record<string, number>;
  daily: Array<{ date: string; count: number }>;
}

export interface AdminVerificationCase {
  id: string;
  status: string;
  rejectionReason: string | null;
  reviewedAt: string | null;
  createdAt: string;
  user: {
    name: string;
    email: string | null;
    phone: string | null;
    role: string;
    provider: {
      id: string;
      vehicleType: string | null;
      vehicleBrand: string | null;
      vehicleModel: string | null;
      vehicleColor: string | null;
      vehicleYear: string | null;
      vehiclePlate: string | null;
      vehicleVerificationStatus: string;
      vehicleVerificationRejectionReason: string | null;
      vehicleVerificationReviewedAt: string | null;
    } | null;
    deliveryCourier: {
      id: string;
      vehicleType: string | null;
      vehicleBrand: string | null;
      vehicleModel: string | null;
      vehicleColor: string | null;
      vehicleYear: string | null;
      vehiclePlate: string | null;
      vehicleVerificationStatus: string;
      vehicleVerificationRejectionReason: string | null;
      vehicleVerificationReviewedAt: string | null;
    } | null;
  };
  assets: Array<{
    type: string;
    contentType: string;
    sizeBytes: number;
    createdAt: string;
  }>;
}

// ── Server-Driven UI ────────────────────────────────────────────────────────

export interface LayoutBlock {
  id: string;
  type: string;
  order: number;
  enabled?: boolean;
  title: string | null;
  props: Record<string, unknown>;
  visibleWhen: Record<string, unknown>;
}

export interface HomeLayout {
  key: string;
  title: string;
  version: number;
  schemaVersion?: number;
  minAppVersion?: string;
  // `db` = banco; `default` = padrão embutido; `none` = tela sem layout, o app
  // usa a versão fixa em Dart.
  source: "db" | "default" | "none";
  updatedAt: string | null;
  blocks: LayoutBlock[];
}

export interface ScreenDefinition {
  key: string;
  title: string;
  audience: "PUBLIC" | "CLIENT" | "PROVIDER";
  publicRead: boolean;
  actions: string[];
  bindings?: string[];
  nativeContentRequired?: boolean;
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
  startPin?: string;
  category: string;
  originAddress: string;
  destAddress: string | null;
  suggestedPrice: string | number | null;
  finalAmount?: string | number | null;
  paymentMethod?: string;
  paymentGateway?: string | null;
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
