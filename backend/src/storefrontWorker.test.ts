import { describe, expect, it, vi } from "vitest";
import type { Ai, D1Database } from "@cloudflare/workers-types";
import { handleStorefrontRequest } from "./storefrontWorker";

const store = {
  id: "store-1",
  placeId: "place-1",
  slug: "smille-foods",
  type: "food",
  businessCategoryId: null as string | null,
  status: "active",
  name: "Smille Foods",
  description: "Comida caseira",
  whatsapp: "9999999999",
  deliveryEnabled: 1,
  pickupEnabled: 1,
  bookingEnabled: 0,
  deliveryFeeCents: 500,
  deliveryFeeMode: "FIXED",
  deliveryFreeDistanceMeters: 0,
  openingHours: "Mo-Su 09:00-18:00",
  openNow: 1,
  heroImage: null,
  coverImage: null,
  ratingAvg: null,
  ratingCount: 0,
  lat: -5.52,
  lng: -47.48,
  address: "Centro",
  neighborhood: "Centro",
  city: "Imperatriz",
  state: "MA",
  phone: null,
  website: null,
  instagram: null,
  facebook: null,
  placeWhatsapp: null,
};

function createEnvironment(
  options: {
    stores?: Array<typeof store>;
    storeStatus?: string;
    placeActive?: boolean;
    categories?: Array<Record<string, unknown>>;
    products?: Array<Record<string, unknown>>;
    productOptions?: Array<Record<string, unknown>>;
    order?: Record<string, unknown> | null;
    storeAdmins?: Array<{ userId: string }>;
    storeImageUrl?: string | null;
    deliveryQuote?: Record<string, unknown> | null;
    platformPricing?: Record<string, unknown> | null;
    clientDeliveryCoordinates?: {
      latitude: number | null;
      longitude: number | null;
    } | null;
    storePixConnected?: boolean;
    storePointConnected?: boolean;
    diningTable?: { tableId: string; label: string; sessionId: string } | null;
    guestOrder?: { sessionId: string; expiresAt: string } | null;
    jwtSecret?: string;
    waiterAccess?: boolean;
    mapboxToken?: string;
    pharmacyProducts?: Array<Record<string, unknown>>;
    foodProducts?: Array<Record<string, unknown>>;
    ai?: Ai;
    storeSearchNoExactMatches?: boolean;
    productSearchNoExactQuery?: string;
    explorePlaces?: Array<Record<string, unknown>>;
    dishIllustrationCache?: string;
    dishIllustrationCacheKey?: string;
  } = {},
) {
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  const queries: string[] = [];
  const bindings: Array<{ sql: string; values: unknown[] }> = [];
  let dishIllustrationCache = options.dishIllustrationCache ?? null;
  const illustrationSearchCounts = new Map<string, number>();
  const database = {
    prepare(sql: string) {
      queries.push(sql);
      const statement = {
        sql,
        values: [] as unknown[],
        bind(...values: unknown[]) {
          statement.values = values;
          bindings.push({ sql, values });
          return statement;
        },
        async first() {
          if (sql.includes('FROM "DishIllustrationCache"')) {
            if (
              options.dishIllustrationCacheKey &&
              statement.values[0] !== options.dishIllustrationCacheKey
            ) {
              return null;
            }
            return dishIllustrationCache == null
              ? null
              : { resultsJson: dishIllustrationCache };
          }
          if (sql.includes('INSERT INTO "DishIllustrationSearchRateLimit"')) {
            const clientKey = String(statement.values[0]);
            const count = (illustrationSearchCounts.get(clientKey) ?? 0) + 1;
            illustrationSearchCounts.set(clientKey, count);
            return { requestCount: count };
          }
          if (sql.includes('FROM "StoreProduct" selected')) {
            const selectedProduct = options.products?.find(
              (product) => product.id === statement.values[0],
            );
            return selectedProduct
              ? { storeId: selectedProduct.storeId ?? store.id }
              : null;
          }
          if (sql.includes('FROM "StoreDiningTable" t')) {
            return options.diningTable ?? null;
          }
          if (sql.includes('FROM "StoreDiningGuestOrder"')) {
            return options.guestOrder ?? null;
          }
          if (sql.includes('FROM "StoreStaff"')) {
            return options.waiterAccess ? { allowed: 1 } : null;
          }
          if (sql.includes('FROM "Store" s')) {
            const result = options.stores?.[0] ?? store;
            const resolvedStatus =
              options.storeStatus ??
              (options.placeActive === false ? "inactive" : result.status);
            if (
              sql.includes(`AND s."status"='active'`) &&
              resolvedStatus !== "active"
            ) {
              return null;
            }
            return {
              ...result,
              status:
                resolvedStatus === "active" && options.placeActive === false
                  ? "inactive"
                  : resolvedStatus,
              heroImage: result.heroImage ?? options.storeImageUrl ?? null,
              coverImage:
                result.coverImage ??
                result.heroImage ??
                options.storeImageUrl ??
                null,
            };
          }
          if (sql.includes('FROM "StoreDeliveryPlatformConfig"')) {
            return options.platformPricing ?? null;
          }
          if (sql.includes('FROM "ClientStoreDeliveryAddress"')) {
            return options.clientDeliveryCoordinates ?? null;
          }
          if (sql.includes('FROM "StoreDeliveryQuote"')) {
            return options.deliveryQuote ?? null;
          }
          if (sql.includes('FROM "StoreMercadoPagoConnection"')) {
            return options.storePixConnected ? { connected: 1 } : null;
          }
          if (sql.includes('FROM "StoreMercadoPagoPointConnection"')) {
            return options.storePointConnected ? { connected: 1 } : null;
          }
          if (
            sql.includes('FROM "StoreOrder"') &&
            sql.includes('"idempotencyKey"')
          ) {
            return {
              id: "order-1",
              status: "PENDING",
              totalCents: 5000,
              deliveryMethod: "PICKUP",
              paymentMethod: "CONTACT_STORE",
              paymentStatus: "UNPAID",
              createdAt: "2026-11-07T12:00:00.000Z",
              orderChannel: "STORE",
              diningTableId: null,
              diningSessionId: null,
              tableLabel: null,
              ...(options.order ?? {}),
            };
          }
          return null;
        },
        async all() {
          if (sql === 'PRAGMA table_info("ImportedPlace")') {
            return {
              results: [
                "description",
                "categoryName",
                "openingHours",
                "imageUrl",
                "totalScore",
                "reviewsCount",
                "neighborhood",
                "phone",
              ].map((name) => ({ name })),
            };
          }
          if (sql === 'PRAGMA table_info("Store")') {
            return {
              results: ["brandColor", "logoImage", "pickupEnabled"].map(
                (name) => ({ name }),
              ),
            };
          }
          if (sql.includes('FROM "ImportedPlace" p')) {
            const places = options.explorePlaces ?? [];
            if (sql.includes('p."id" IN (')) {
              const selectedIds = new Set(statement.values.map(String));
              return {
                results: places.filter((place) =>
                  selectedIds.has(String(place.id)),
                ),
              };
            }
            return {
              results: places.map(({ id, name, lat, lng }) => ({
                id,
                name,
                lat,
                lng,
              })),
            };
          }
          if (sql.includes('FROM "StoreProduct" product')) {
            const products = sql.includes(
              `store."type" IN ('food','restaurant')`,
            )
              ? options.foodProducts
              : options.pharmacyProducts;
            if (
              options.productSearchNoExactQuery &&
              sql.includes("INSTR(LOWER(") &&
              statement.values
                .slice(-3)
                .every((value) => value === options.productSearchNoExactQuery)
            ) {
              return { results: [] };
            }
            return { results: products ?? [] };
          }
          if (sql.includes('FROM "StoreAdmin"')) {
            return { results: options.storeAdmins ?? [] };
          }
          if (sql.includes('FROM "Store" s')) {
            if (
              options.storeSearchNoExactMatches &&
              sql.includes('lower(s."name") LIKE lower(?)')
            ) {
              return { results: [] };
            }
            return { results: options.stores ?? [store] };
          }
          if (sql.includes('FROM "StoreCategory"')) {
            return { results: options.categories ?? [] };
          }
          if (sql.includes('FROM "StoreProductMedia"')) {
            if (statement.values.length > 100) {
              throw new Error("too many SQL variables");
            }
            return { results: [] };
          }
          if (sql.includes('FROM "StoreProductOption"')) {
            return { results: options.productOptions ?? [] };
          }
          if (sql.includes('FROM "StoreProduct"')) {
            return {
              results: options.products ?? [
                {
                  id: "product-1",
                  name: "Combo",
                  description: "",
                  priceCents: 2500,
                  originalPriceCents: 2500,
                  promotionId: null,
                  imageUrl: null,
                  featured: 1,
                  categoryId: null,
                  category: null,
                },
              ],
            };
          }
          return { results: [] };
        },
        async run() {
          statements.push({ sql, values: statement.values });
          if (sql.includes('INSERT INTO "DishIllustrationCache"')) {
            dishIllustrationCache = String(statement.values[1]);
          }
          return { meta: { changes: 1 } };
        },
      };
      return statement;
    },
    async batch(batchStatements: Array<{ sql: string; values: unknown[] }>) {
      statements.push(
        ...batchStatements.map((statement) => ({
          sql: statement.sql,
          values: statement.values,
        })),
      );
      return [{ meta: { changes: 1 } }];
    },
  };
  return {
    env: {
      DB: database as unknown as D1Database,
      AI: options.ai,
      MAPBOX_ACCESS_TOKEN: options.mapboxToken,
      JWT_SECRET: options.jwtSecret ?? "test-dining-secret",
    },
    statements,
    queries,
    bindings,
  };
}

function createStoreAdminEnvironment(
  options: {
    managedStore?: Record<string, unknown> | null;
    orderStatus?: string | null;
    orderPaymentMethod?: string;
    orderPaymentStatus?: string;
  } = {},
) {
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  const queries: string[] = [];
  const managedStore = options.managedStore
    ? {
        deliveryFeeMode: "FIXED",
        deliveryFreeDistanceMeters: 0,
        ...options.managedStore,
      }
    : null;
  const database = {
    prepare(sql: string) {
      queries.push(sql);
      const statement = {
        sql,
        values: [] as unknown[],
        bind(...values: unknown[]) {
          statement.values = values;
          return statement;
        },
        async first() {
          if (sql.includes('JOIN "StoreAdmin"')) {
            return managedStore;
          }
          if (sql.includes('FROM "StoreOrder"')) {
            return options.orderStatus
              ? {
                  userId: "client-1",
                  status: options.orderStatus,
                  paymentMethod: options.orderPaymentMethod ?? "CONTACT_STORE",
                  paymentStatus: options.orderPaymentStatus ?? "UNPAID",
                }
              : null;
          }
          return null;
        },
        async all() {
          if (sql.includes('JOIN "StoreAdmin"')) {
            return { results: managedStore ? [managedStore] : [] };
          }
          return { results: [] };
        },
        async run() {
          statements.push({ sql, values: statement.values });
          return { meta: { changes: 1 } };
        },
      };
      return statement;
    },
    async batch(batchStatements: Array<{ sql: string; values: unknown[] }>) {
      statements.push(
        ...batchStatements.map((statement) => ({
          sql: statement.sql,
          values: statement.values,
        })),
      );
      return batchStatements.map(() => ({ meta: { changes: 1 } }));
    },
  };
  return {
    env: { DB: database as unknown as D1Database },
    statements,
    queries,
  };
}

function createCustomerTrackingEnvironment(
  options: {
    order?: Record<string, unknown> | null;
    orders?: Array<Record<string, unknown>>;
    items?: Array<Record<string, unknown>>;
  } = {},
) {
  const queries: Array<{ sql: string; values: unknown[] }> = [];
  const database = {
    prepare(sql: string) {
      const statement = {
        sql,
        values: [] as unknown[],
        bind(...values: unknown[]) {
          statement.values = values;
          return statement;
        },
        async first() {
          queries.push({ sql, values: statement.values });
          return options.order ?? null;
        },
        async all() {
          queries.push({ sql, values: statement.values });
          return {
            results: sql.includes('FROM "StoreOrderItem"')
              ? (options.items ?? [])
              : (options.orders ?? []),
          };
        },
      };
      return statement;
    },
  };
  return { env: { DB: database as unknown as D1Database }, queries };
}

function createClientCartEnvironment(
  initialCart: {
    storeId: string | null;
    cartJson: string | null;
    revision: number;
    updatedAt: string;
  } | null = null,
) {
  let cart = initialCart;
  const events: Array<{ sql: string; values: unknown[] }> = [];
  const database = {
    prepare(sql: string) {
      const statement = {
        sql,
        values: [] as unknown[],
        bind(...values: unknown[]) {
          statement.values = values;
          return statement;
        },
        async first() {
          if (sql.includes('FROM "ClientStoreCart"')) return cart;
          if (sql.includes('FROM "Store" s')) return store;
          return null;
        },
        async all() {
          return { results: [] };
        },
      };
      return statement;
    },
    async batch(statements: Array<{ sql: string; values: unknown[] }>) {
      const [write, event] = statements;
      if (!write || !event) throw new Error("Expected cart and audit writes.");
      const values = write.values;
      let changes = 0;
      if (write.sql.startsWith('UPDATE "ClientStoreCart"')) {
        if (cart?.revision === values[5]) {
          cart = {
            storeId: values[0] as string | null,
            cartJson: values[1] as string | null,
            revision: values[2] as number,
            updatedAt: values[3] as string,
          };
          changes = 1;
        }
      } else if (write.sql.startsWith('INSERT INTO "ClientStoreCart"')) {
        if (cart === null) {
          cart = {
            storeId: values[1] as string | null,
            cartJson: values[2] as string | null,
            revision: values[3] as number,
            updatedAt: values[4] as string,
          };
          changes = 1;
        }
      }
      if (changes === 1) events.push({ sql: event.sql, values: event.values });
      return [
        { meta: { changes } },
        { meta: { changes: changes === 1 ? 1 : 0 } },
      ];
    },
  };
  return {
    env: { DB: database as unknown as D1Database },
    events,
    current: () => cart,
  };
}

function createClientDeliveryAddressEnvironment(
  initialAddress: Record<string, unknown> | null = null,
) {
  let savedAddress = initialAddress;
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  const queries: Array<{ sql: string; values: unknown[] }> = [];
  const database = {
    prepare(sql: string) {
      const statement = {
        sql,
        values: [] as unknown[],
        bind(...values: unknown[]) {
          statement.values = values;
          return statement;
        },
        async first() {
          queries.push({ sql, values: statement.values });
          return sql.includes('FROM "ClientStoreDeliveryAddress"')
            ? savedAddress
            : null;
        },
        async run() {
          statements.push({ sql, values: statement.values });
          savedAddress = {
            deliveryAddress: statement.values[1],
            residenceType: statement.values[2],
            complement: statement.values[3],
            latitude: statement.values[4],
            longitude: statement.values[5],
            updatedAt: statement.values[6],
          };
          return { meta: { changes: 1 } };
        },
      };
      return statement;
    },
  };
  return {
    env: { DB: database as unknown as D1Database },
    saved: () => savedAddress,
    statements,
    queries,
  };
}

function respond(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), { status });
}

describe("client store delivery address", () => {
  const client = { id: "client-1", role: "CLIENT" };

  it("loads the saved address only for its authenticated client", async () => {
    const savedAddress = {
      deliveryAddress: "Rua das Flores, 10",
      residenceType: "APARTMENT",
      complement: "Bloco B, apartamento 12",
      latitude: -5.52,
      longitude: -47.48,
    };
    const environment = createClientDeliveryAddressEnvironment(savedAddress);

    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/client/store-delivery-address"),
      environment.env,
      "/client/store-delivery-address",
      client,
      respond,
    );

    expect(response?.status).toBe(200);
    expect(await json(response!)).toMatchObject({
      address: savedAddress.deliveryAddress,
      residenceType: "APARTMENT",
      complement: savedAddress.complement,
      latitude: savedAddress.latitude,
      longitude: savedAddress.longitude,
    });
    expect(environment.queries[0]?.values).toEqual(["client-1"]);

    const forbidden = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/client/store-delivery-address"),
      environment.env,
      "/client/store-delivery-address",
      { id: "provider-1", role: "PROVIDER" },
      respond,
    );
    expect(forbidden?.status).toBe(403);
  });

  it("saves a validated delivery address and residence type", async () => {
    const environment = createClientDeliveryAddressEnvironment();
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/client/store-delivery-address", {
        method: "PUT",
        body: JSON.stringify({
          address: "  Rua das Flores, 10  ",
          residenceType: "APARTMENT",
          complement: "  Bloco B, apartamento 12 ",
          latitude: -5.52,
          longitude: -47.48,
        }),
      }),
      environment.env,
      "/client/store-delivery-address",
      client,
      respond,
    );

    expect(response?.status).toBe(200);
    expect(await json(response!)).toMatchObject({
      address: "Rua das Flores, 10",
      residenceType: "APARTMENT",
      complement: "Bloco B, apartamento 12",
      latitude: -5.52,
      longitude: -47.48,
    });
    expect(environment.saved()).toMatchObject({
      deliveryAddress: "Rua das Flores, 10",
      residenceType: "APARTMENT",
      complement: "Bloco B, apartamento 12",
      latitude: -5.52,
      longitude: -47.48,
    });
    expect(environment.statements[0]?.values[0]).toBe("client-1");
    expect(environment.statements[0]?.sql).toContain(
      'ON CONFLICT("userId") DO UPDATE',
    );
  });

  it("rejects invalid address data without writing it", async () => {
    const environment = createClientDeliveryAddressEnvironment();
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/client/store-delivery-address", {
        method: "PUT",
        body: JSON.stringify({
          address: "Rua das Flores, 10",
          residenceType: "BUILDING",
          latitude: 120,
          longitude: -47.48,
        }),
      }),
      environment.env,
      "/client/store-delivery-address",
      client,
      respond,
    );

    expect(response?.status).toBe(400);
    expect(environment.statements).toHaveLength(0);
  });
});

async function json(response: Response) {
  return response.json() as Promise<Record<string, unknown>>;
}

describe("customer store cart persistence", () => {
  const client = { id: "client-1", role: "CLIENT" };
  const cart = {
    storeKey: store.id,
    storeSlug: store.slug,
    storeName: store.name,
    storePhone: store.whatsapp,
    lines: [
      {
        product: { productKey: "product-1", name: "Combo" },
        selectedOptions: [],
        quantity: 2,
        note: "Sem cebola",
      },
    ],
  };

  it("persists an authenticated cart and writes an audit event", async () => {
    const environment = createClientCartEnvironment();
    const empty = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/client/store-cart"),
      environment.env,
      "/client/store-cart",
      client,
      respond,
    );
    expect(await json(empty!)).toMatchObject({ cart: null, revision: 0 });

    const saved = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/client/store-cart", {
        method: "PUT",
        body: JSON.stringify({ revision: 0, cart }),
      }),
      environment.env,
      "/client/store-cart",
      client,
      respond,
    );

    expect(saved?.status).toBe(200);
    expect(await json(saved!)).toMatchObject({ cart, revision: 1 });
    expect(environment.current()).toMatchObject({
      storeId: store.id,
      cartJson: JSON.stringify(cart),
      revision: 1,
    });
    expect(environment.events).toHaveLength(1);
    expect(environment.events[0]?.values).toContain("CART_CREATED");
    expect(environment.events[0]?.values).toContain(2);
    const auditMetadata = JSON.parse(
      environment.events[0]?.values[6] as string,
    );
    expect(auditMetadata).toEqual({
      items: [{ productId: "product-1", quantity: 2, options: [] }],
    });
    expect(JSON.stringify(auditMetadata)).not.toContain("Sem cebola");

    const restored = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/client/store-cart"),
      environment.env,
      "/client/store-cart",
      client,
      respond,
    );
    expect(await json(restored!)).toMatchObject({ cart, revision: 1 });
  });

  it("rejects malformed option data without saving it", async () => {
    const environment = createClientCartEnvironment();
    const malformedCart = {
      ...cart,
      lines: [
        {
          ...cart.lines[0]!,
          selectedOptions: [null],
        },
      ],
    };
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/client/store-cart", {
        method: "PUT",
        body: JSON.stringify({ revision: 0, cart: malformedCart }),
      }),
      environment.env,
      "/client/store-cart",
      client,
      respond,
    );

    expect(response?.status).toBe(400);
    expect(environment.current()).toBeNull();
    expect(environment.events).toHaveLength(0);
  });

  it("records a clear event when the customer empties their cart", async () => {
    const environment = createClientCartEnvironment({
      storeId: store.id,
      cartJson: JSON.stringify(cart),
      revision: 2,
      updatedAt: "2026-11-12T12:00:00.000Z",
    });
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/client/store-cart", {
        method: "PUT",
        body: JSON.stringify({ revision: 2, cart: null }),
      }),
      environment.env,
      "/client/store-cart",
      client,
      respond,
    );

    expect(response?.status).toBe(200);
    expect(await json(response!)).toMatchObject({ cart: null, revision: 3 });
    expect(environment.events[0]?.values).toContain("CART_CLEARED");
    expect(environment.events[0]?.values).toContain(0);
  });

  it("rejects stale cart revisions without replacing the saved cart", async () => {
    const savedCart = { ...cart, storeName: "Versão atual" };
    const environment = createClientCartEnvironment({
      storeId: store.id,
      cartJson: JSON.stringify(savedCart),
      revision: 4,
      updatedAt: "2026-11-12T12:00:00.000Z",
    });
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/client/store-cart", {
        method: "PUT",
        body: JSON.stringify({ revision: 3, cart }),
      }),
      environment.env,
      "/client/store-cart",
      client,
      respond,
    );

    expect(response?.status).toBe(409);
    expect(await json(response!)).toMatchObject({
      revision: 4,
      cart: savedCart,
    });
    expect(environment.current()?.cartJson).toBe(JSON.stringify(savedCart));
    expect(environment.events).toHaveLength(0);
  });

  it("does not allow non-client roles to read or write a cart", async () => {
    const environment = createClientCartEnvironment();
    for (const method of ["GET", "PUT"] as const) {
      const response = await handleStorefrontRequest(
        new Request("https://api.example/api/v1/client/store-cart", {
          method,
          ...(method === "PUT"
            ? { body: JSON.stringify({ revision: 0, cart }) }
            : {}),
        }),
        environment.env,
        "/client/store-cart",
        { id: "merchant-1", role: "STORE_OWNER" },
        respond,
      );
      expect(response?.status).toBe(403);
    }
    expect(environment.current()).toBeNull();
    expect(environment.events).toHaveLength(0);
  });
});

async function sha256Hex(value: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(value),
  );
  return Array.from(new Uint8Array(digest), (byte) =>
    byte.toString(16).padStart(2, "0"),
  ).join("");
}

describe("Cloudflare D1 storefront routes", () => {
  it("returns active-offer and pickup availability for places", async () => {
    const explorePlaces = [
      {
        id: "place-1",
        name: "Loja com oferta",
        description: null,
        address: "Rua A",
        neighborhood: "Centro",
        city: "Imperatriz",
        state: "MA",
        lat: -5.52,
        lng: -47.48,
        category: "food",
        categoryName: "Restaurante",
        openingHours:
          "segunda-feira: Atendimento 24 horas; terça-feira: Atendimento 24 horas",
        active: 1,
        phone: null,
        website: null,
        whatsapp: null,
        imageUrl: null,
        totalScore: null,
        reviewsCount: 0,
        storeStatus: "active",
        storeDescription: null,
        brandColor: null,
        logoImage: null,
        heroImage: null,
        coverImage: null,
        deliveryEnabled: 1,
        pickupEnabled: 1,
        bookingEnabled: 0,
        hasActiveOffer: 1,
      },
      {
        id: "place-2",
        name: "Loja sem oferta ou retirada",
        description: null,
        address: "Rua B",
        neighborhood: "Centro",
        city: "Imperatriz",
        state: "MA",
        lat: -5.521,
        lng: -47.481,
        category: "food",
        categoryName: "Restaurante",
        active: 1,
        phone: null,
        website: null,
        whatsapp: null,
        imageUrl: null,
        totalScore: null,
        reviewsCount: 0,
        storeStatus: "active",
        storeDescription: null,
        brandColor: null,
        logoImage: null,
        heroImage: null,
        coverImage: null,
        deliveryEnabled: 1,
        pickupEnabled: 0,
        bookingEnabled: 0,
        hasActiveOffer: 0,
      },
    ];
    const environment = createEnvironment({ explorePlaces });
    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/places/explore?lat=-5.52&lng=-47.48",
      ),
      environment.env,
      "/places/explore",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(200);
    const body = await json(response!);
    expect(body.places).toEqual([
      expect.objectContaining({
        name: "Loja com oferta",
        pickupEnabled: true,
        hasActiveOffer: true,
        openingHours: [
          "segunda-feira: Atendimento 24 horas",
          "terça-feira: Atendimento 24 horas",
        ],
      }),
      expect.objectContaining({
        name: "Loja sem oferta ou retirada",
        pickupEnabled: false,
        hasActiveOffer: false,
      }),
    ]);
    const candidateQuery = environment.queries.find(
      (query) =>
        query.includes('FROM "ImportedPlace" p') &&
        !query.includes('p."id" IN ('),
    );
    const detailsQuery = environment.queries.find((query) =>
      query.includes('p."id" IN ('),
    );
    expect(candidateQuery).toContain(
      'SELECT p."id",p."name",p."lat",p."lng"',
    );
    expect(candidateQuery).not.toContain('StorePromotion');
    expect(detailsQuery).toContain('offer."active"=1');
    expect(detailsQuery).toContain('offer."deletedAt" IS NULL');
    expect(detailsQuery).toContain('offer."startsAt"<=?');
    expect(detailsQuery).toContain('offer."endsAt">?');
    expect(detailsQuery).toContain('p."openingHours"');
  });

  it("loads detailed place data only for the nearest page", async () => {
    const environment = createEnvironment({
      explorePlaces: [
        {
          id: "closest-place",
          name: "Mais perto",
          address: "Rua A",
          city: "Imperatriz",
          state: "MA",
          lat: -5.52,
          lng: -47.48,
          category: "food",
          active: 1,
          storeStatus: "active",
        },
        {
          id: "farther-place",
          name: "Mais longe",
          address: "Rua B",
          city: "Imperatriz",
          state: "MA",
          lat: -5.53,
          lng: -47.48,
          category: "food",
          active: 1,
          storeStatus: "active",
        },
      ],
    });
    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/places/explore?lat=-5.52&lng=-47.48&limit=1",
      ),
      environment.env,
      "/places/explore",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(200);
    await expect(response!.json()).resolves.toMatchObject({
      places: [expect.objectContaining({ id: "closest-place" })],
      hasMore: true,
      nextOffset: 1,
    });
    const candidateQuery = environment.queries.find(
      (query) =>
        query.includes('FROM "ImportedPlace" p') &&
        !query.includes('p."id" IN ('),
    );
    const detailsQuery = environment.queries.find((query) =>
      query.includes('p."id" IN ('),
    );
    expect(candidateQuery).not.toContain('p."description"');
    expect(candidateQuery).not.toContain('StorePromotion');
    expect(detailsQuery).toContain('p."id" IN (?)');
    const detailsBindings = environment.bindings.find(
      ({ sql }) => sql === detailsQuery,
    );
    expect(detailsBindings?.values.slice(-1)).toEqual(["closest-place"]);
  });

  it("searches Wikimedia Commons for reusable dish photos and caches results", async () => {
    const environment = createEnvironment();
    const fetchMock = vi.fn().mockResolvedValue(
      new Response(
        JSON.stringify({
          query: {
            pages: {
              1: {
                pageid: 1,
                title: "File:Batata frita.jpg",
                imageinfo: [
                  {
                    thumburl: "https://upload.wikimedia.org/fries.jpg",
                    descriptionurl:
                      "https://commons.wikimedia.org/wiki/File:Batata_frita.jpg",
                    extmetadata: {
                      LicenseShortName: { value: "CC BY-SA 4.0" },
                      LicenseUrl: {
                        value:
                          "https://creativecommons.org/licenses/by-sa/4.0/",
                      },
                      Artist: { value: '<a href="/wiki/Autor">Autor</a>' },
                    },
                  },
                ],
              },
              2: {
                pageid: 2,
                title: "File:No license.jpg",
                imageinfo: [
                  {
                    thumburl: "https://upload.wikimedia.org/no-license.jpg",
                    descriptionurl:
                      "https://commons.wikimedia.org/wiki/File:No_license.jpg",
                    extmetadata: {
                      LicenseShortName: { value: "CC BY-NC 4.0" },
                      LicenseUrl: {
                        value:
                          "https://creativecommons.org/licenses/by-nc/4.0/",
                      },
                      Artist: { value: "Autor" },
                    },
                  },
                ],
              },
            },
          },
        }),
        { status: 200 },
      ),
    );
    vi.stubGlobal("fetch", fetchMock);

    try {
      const request = () =>
        handleStorefrontRequest(
          new Request(
            "https://api.example/api/v1/dish-illustrations?name=Batata%20frita&category=Lanches",
            { headers: { "CF-Connecting-IP": "192.0.2.1" } },
          ),
          environment.env,
          "/dish-illustrations",
          { id: "", role: "PUBLIC" },
          respond,
        );
      const firstResponse = await request();
      const firstBody = await json(firstResponse!);
      expect(firstResponse?.status).toBe(200);
      expect(firstBody.images).toEqual([
        {
          pageId: 1,
          imageUrl: "https://upload.wikimedia.org/fries.jpg",
          title: "Batata frita.jpg",
          artist: "Autor",
          license: "CC BY-SA 4.0",
          licenseUrl: "https://creativecommons.org/licenses/by-sa/4.0/",
          sourceUrl: "https://commons.wikimedia.org/wiki/File:Batata_frita.jpg",
        },
      ]);

      const cachedResponse = await request();
      expect(await json(cachedResponse!)).toEqual(firstBody);
      expect(fetchMock).toHaveBeenCalledTimes(1);
      expect(
        environment.statements.some((statement) =>
          statement.sql.includes('INSERT INTO "DishIllustrationCache"'),
        ),
      ).toBe(true);
    } finally {
      vi.unstubAllGlobals();
    }
  });

  it("finds broad food images for generic categories and accepts current Commons thumbnails", async () => {
    const oldCacheKey = await sha256Hex("destaques|food");
    const environment = createEnvironment({
      dishIllustrationCache: "[]",
      dishIllustrationCacheKey: oldCacheKey,
    });
    const pages = Object.fromEntries(
      Array.from({ length: 30 }, (_, index) => [
        `${index + 1}`,
        {
          pageid: index + 1,
          title: `File:Food ${index + 1}.jpg`,
          imageinfo: [
            {
              thumburl: `https://thumb.wikimedia.org/food-${index + 1}.jpg`,
              descriptionurl: `https://commons.wikimedia.org/wiki/File:Food_${index + 1}.jpg`,
              extmetadata: {
                LicenseShortName: { value: "CC BY 4.0" },
                LicenseUrl: {
                  value: "https://creativecommons.org/licenses/by/4.0/",
                },
                Artist: { value: `Author ${index + 1}` },
              },
            },
          ],
        },
      ]),
    );
    const fetchMock = vi
      .fn()
      .mockResolvedValue(
        new Response(JSON.stringify({ query: { pages } }), { status: 200 }),
      );
    vi.stubGlobal("fetch", fetchMock);

    try {
      const response = await handleStorefrontRequest(
        new Request(
          "https://api.example/api/v1/dish-illustrations?name=Destaques&category=food",
          { headers: { "CF-Connecting-IP": "192.0.2.2" } },
        ),
        environment.env,
        "/dish-illustrations",
        { id: "", role: "PUBLIC" },
        respond,
      );
      const body = await json(response!);
      const images = body.images as Array<Record<string, unknown>>;

      expect(response?.status).toBe(200);
      expect(images).toHaveLength(20);
      expect(images[0]).toMatchObject({
        imageUrl: "https://thumb.wikimedia.org/food-1.jpg",
        license: "CC BY 4.0",
      });
      expect(fetchMock).toHaveBeenCalledTimes(1);
      const requestUrl = new URL(fetchMock.mock.calls[0]![0] as string);
      expect(requestUrl.searchParams.get("gsrsearch")).toBe(
        "food filetype:bitmap",
      );
      expect(requestUrl.searchParams.get("gsrlimit")).toBe("50");
    } finally {
      vi.unstubAllGlobals();
    }
  });

  it("rejects invalid dish illustration queries before contacting Commons", async () => {
    const environment = createEnvironment();
    const fetchMock = vi.fn();
    vi.stubGlobal("fetch", fetchMock);

    try {
      const response = await handleStorefrontRequest(
        new Request("https://api.example/api/v1/dish-illustrations?name=x"),
        environment.env,
        "/dish-illustrations",
        { id: "", role: "PUBLIC" },
        respond,
      );
      expect(response?.status).toBe(400);
      expect(fetchMock).not.toHaveBeenCalled();
    } finally {
      vi.unstubAllGlobals();
    }
  });

  it("searches and returns active stores with coordinates and category data", async () => {
    const environment = createEnvironment({
      stores: [store],
      categories: [
        {
          id: "category-1",
          storeId: store.id,
          name: "Lanches",
          slug: "lanches",
          order: 0,
        },
      ],
    });

    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/search?q=Smille&lat=-5.52&lng=-47.48",
      ),
      environment.env,
      "/stores/search",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(200);
    expect(response?.headers.get("Cache-Control")).toBe("private, no-store");
    const results = await response!.json();
    expect(results).toHaveLength(1);
    expect(results[0]).toMatchObject({
      id: "store-1",
      name: "Smille Foods",
      distanceKm: 0,
      openingHours: "Mo-Su 09:00-18:00",
      openNow: true,
      categories: [{ name: "Lanches", slug: "lanches" }],
      location: { lat: -5.52, lng: -47.48, city: "Imperatriz" },
    });
    expect(environment.queries[0]).toContain(
      `COALESCE(s."businessCategoryId",'')<>'service_professional'`,
    );
    expect(environment.queries[0]).not.toContain('p."imageUrl"');
  });

  it("hides a professional's precise location in public store details", async () => {
    const professionalStore = {
      ...store,
      businessCategoryId: "service_professional",
      address: "Rua privada, 123",
      neighborhood: "Bairro privado",
      lat: -5.53,
      lng: -47.49,
    };
    const environment = createEnvironment({ stores: [professionalStore] });
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/store-1"),
      environment.env,
      "/stores/store-1",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(200);
    const result = await response!.json();
    expect(result.location).toMatchObject({
      lat: null,
      lng: null,
      address: "Imperatriz, MA",
      neighborhood: null,
      city: "Imperatriz",
      state: "MA",
    });
    expect(JSON.stringify(result)).not.toContain("Rua privada");
    expect(JSON.stringify(result)).not.toContain("-5.53");
  });

  it("finds a nearby store when its name has a small spelling error", async () => {
    const environment = createEnvironment({
      stores: [store],
      storeSearchNoExactMatches: true,
    });

    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/search?q=smolle&lat=-5.52&lng=-47.48",
      ),
      environment.env,
      "/stores/search",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject([
      { id: "store-1", name: "Smille Foods", distanceKm: 0 },
    ]);
    expect(environment.queries.some((query) => query.includes("LIMIT 500"))).toBe(
      true,
    );
  });

  it("matches food searches to both food and restaurant store types", async () => {
    const restaurantStore = {
      ...store,
      id: "restaurant-store",
      slug: "restaurant-store",
      type: "restaurant",
      name: "Restaurante Smille",
    };
    const environment = createEnvironment({
      stores: [store, restaurantStore],
    });

    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/search?type=food&lat=-5.52&lng=-47.48",
      ),
      environment.env,
      "/stores/search",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(200);
    expect(environment.queries[0]).toContain('lower(s."type") IN (?,?)');
    expect(environment.queries[0]).toContain('"businessCategoryId"');
    expect(environment.queries[0]).toContain('s."hasPreparedFoodMenu"=1');
    expect(environment.queries[0]).toContain("'fast_food'");
    const results = await response!.json();
    expect(results).toHaveLength(2);
    expect(results.map((result: { type: string }) => result.type)).toEqual([
      "restaurant",
      "food",
    ]);
    expect(environment.queries[0]).toContain(
      `COALESCE(s."businessCategoryId",'')<>'service_professional'`,
    );
  });

  it("searches active pharmacy products by accent-insensitive name within 20 km", async () => {
    const nearbyProduct = {
      id: "medicine-1",
      name: "Dipirona 500mg",
      description: "Caixa com 10 comprimidos",
      priceCents: 1290,
      compareAtPriceCents: 1500,
      promotionName: "Oferta",
      promotionEndsAt: "2026-11-20T00:00:00.000Z",
      imageUrl: null,
      featured: 1,
      categoryId: "category-1",
      category: "Medicamentos",
      storeId: "pharmacy-1",
      storeSlug: "farmacia-central",
      storeType: "pharmacy",
      storeName: "Farmácia Central",
      storeDescription: null,
      storeWhatsapp: null,
      deliveryEnabled: 1,
      pickupEnabled: 1,
      storeLat: -5.52,
      storeLng: -47.48,
      storeAddress: "Rua das Flores, 10",
      storeNeighborhood: "Centro",
      storeCity: "Imperatriz",
      storeState: "MA",
      storePhone: "9999999999",
    };
    const environment = createEnvironment({
      pharmacyProducts: [
        nearbyProduct,
        {
          ...nearbyProduct,
          id: "far-product",
          storeId: "far-pharmacy",
          storeName: "Farmácia distante",
          storeLng: -47.18,
        },
      ],
    });

    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/pharmacy-products/search?q=Farmácia&lat=-5.52&lng=-47.48",
      ),
      environment.env,
      "/stores/pharmacy-products/search",
      { id: "", role: "PUBLIC" },
      respond,
    );

    expect(response?.status).toBe(200);
    const body = await json(response!);
    expect(body).toMatchObject({
      products: [
        {
          product: {
            id: "medicine-1",
            priceCents: 1290,
            compareAtPriceCents: 1500,
          },
          store: {
            id: "pharmacy-1",
            name: "Farmácia Central",
            deliveryEnabled: true,
            pickupEnabled: true,
            location: {
              address: "Rua das Flores, 10",
              phone: "9999999999",
            },
          },
        },
      ],
      hasMore: false,
      nextOffset: 1,
    });
    expect(environment.bindings[0]?.values.slice(6)).toEqual([
      "farmacia",
      "farmacia",
      "farmacia",
      "farmacia",
    ]);
    const searchQuery = environment.queries.find((query) =>
      query.includes('FROM "StoreProduct" product'),
    );
    expect(searchQuery).toContain("store.\"status\"='active'");
    expect(searchQuery).toContain('place."active"=1');
    expect(searchQuery).toContain('product."active"=1');
    expect(searchQuery).toContain('store."pickupEnabled"');
    expect(searchQuery).toContain("INSTR(");
  });

  it("rejects pharmacy product searches shorter than two characters", async () => {
    const environment = createEnvironment();
    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/pharmacy-products/search?q=a&lat=-5.52&lng=-47.48",
      ),
      environment.env,
      "/stores/pharmacy-products/search",
      { id: "", role: "PUBLIC" },
      respond,
    );

    expect(response?.status).toBe(400);
    expect(environment.queries).toHaveLength(0);
  });

  it("searches nearby active food dishes as separate restaurant offers", async () => {
    const environment = createEnvironment({
      foodProducts: [
        {
          id: "dish-1",
          name: "X-tudo",
          description: "Carne, queijo e salada",
          priceCents: 2500,
          compareAtPriceCents: null,
          promotionName: null,
          promotionEndsAt: null,
          imageUrl: null,
          featured: 1,
          categoryId: "category-1",
          category: "Lanches",
          storeId: store.id,
          storePlaceId: store.placeId,
          storeSlug: store.slug,
          storeType: store.type,
          storeName: store.name,
          storeDescription: store.description,
          storeWhatsapp: store.whatsapp,
          deliveryEnabled: store.deliveryEnabled,
          pickupEnabled: store.pickupEnabled,
          storeLat: store.lat,
          storeLng: store.lng,
          storeAddress: store.address,
          storeNeighborhood: store.neighborhood,
          storeCity: store.city,
          storeState: store.state,
          storePhone: store.phone,
        },
      ],
    });

    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/food-products/search?q=X-tudo&lat=-5.52&lng=-47.48",
      ),
      environment.env,
      "/stores/food-products/search",
      { id: "", role: "PUBLIC" },
      respond,
    );

    expect(response?.status).toBe(200);
    const body = await json(response!);
    expect(body.products).toHaveLength(1);
    expect(body.products[0]).toMatchObject({
      product: { id: "dish-1", name: "X-tudo", category: "Lanches" },
      store: {
        id: "store-1",
        placeId: "place-1",
        name: "Smille Foods",
        type: "food",
        deliveryEnabled: true,
        pickupEnabled: true,
      },
      distanceKm: 0,
    });
    const searchQuery = environment.queries.find((query) =>
      query.includes('FROM "StoreProduct" product'),
    );
    expect(searchQuery).toContain(`store."type" IN ('food','restaurant')`);
    expect(searchQuery).toContain('product."active"=1');
    expect(searchQuery).toContain('store."pickupEnabled"');
    expect(searchQuery).toContain("INSTR(LOWER(");
    const searchBinding = environment.bindings.find((binding) =>
      binding.sql.includes('FROM "StoreProduct" product'),
    );
    expect(searchBinding?.values.slice(-3)).toEqual([
      "x-tudo",
      "x-tudo",
      "x-tudo",
    ]);
  });

  it("finds food products with a typo and suggests the catalog name", async () => {
    const environment = createEnvironment({
      productSearchNoExactQuery: "piza",
      foodProducts: [
        {
          id: "dish-pizza",
          name: "Pizza de Calabresa",
          description: "Queijo e calabresa",
          priceCents: 4200,
          compareAtPriceCents: null,
          promotionName: null,
          promotionEndsAt: null,
          imageUrl: null,
          featured: 0,
          categoryId: "category-pizza",
          category: "Pizzas",
          storeId: store.id,
          storeSlug: store.slug,
          storeType: "food",
          storeName: store.name,
          storeDescription: store.description,
          storeWhatsapp: store.whatsapp,
          deliveryEnabled: store.deliveryEnabled,
          storeLat: store.lat,
          storeLng: store.lng,
          storeAddress: store.address,
          storeNeighborhood: store.neighborhood,
          storeCity: store.city,
          storeState: store.state,
          storePhone: store.phone,
        },
      ],
    });

    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/food-products/search?q=piza&lat=-5.52&lng=-47.48",
      ),
      environment.env,
      "/stores/food-products/search",
      { id: "", role: "PUBLIC" },
      respond,
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      products: [{ product: { id: "dish-pizza", name: "Pizza de Calabresa" } }],
      suggestedQuery: "Pizza de Calabresa",
    });
  });

  it("uses Workers AI to suggest a corrected catalog query after no exact matches", async () => {
    const ai = {
      run: vi.fn().mockResolvedValue({
        response: JSON.stringify({
          correctedQuery: "pizza",
          alternatives: [],
        }),
      }),
    } as unknown as Ai;
    const environment = createEnvironment({ ai, foodProducts: [] });

    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/food-products/search?q=pizzz&lat=-5.52&lng=-47.48",
      ),
      environment.env,
      "/stores/food-products/search",
      { id: "", role: "PUBLIC" },
      respond,
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      products: [],
      suggestedQuery: "pizza",
    });
    expect(ai.run).toHaveBeenCalledTimes(1);
  });

  it("recommends only products from the selected dish's active store catalog", async () => {
    const products = [
      {
        id: "dish-burger",
        name: "Hambúrguer artesanal",
        description: "Pão, carne e queijo",
        priceCents: 2200,
        imageUrl: null,
        featured: 1,
        categoryId: "food",
        category: "Hambúrgueres",
      },
      {
        id: "drink-cola",
        name: "Refrigerante de cola",
        description: "Lata 350 ml",
        priceCents: 600,
        imageUrl: "https://example.test/cola.webp",
        featured: 0,
        categoryId: "drinks",
        category: "Bebidas",
      },
      {
        id: "side-fries",
        name: "Batata frita",
        description: "Porção individual",
        priceCents: 900,
        imageUrl: null,
        featured: 0,
        categoryId: "sides",
        category: "Acompanhamentos",
      },
    ];
    const ai = {
      run: vi.fn().mockResolvedValue({
        response: {
          beverages: [
            { id: "dish-burger", reason: "Não deve repetir o prato." },
            { id: "drink-cola", reason: "Combina com hambúrguer." },
            { id: "made-up-product", reason: "Produto inventado." },
          ],
          accompaniments: [
            { id: "side-fries", reason: "Um acompanhamento clássico." },
            { id: "drink-cola", reason: "Não deve aparecer duas vezes." },
          ],
        },
      }),
    } as unknown as Ai;
    const environment = createEnvironment({ ai, products });

    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/food-products/dish-burger/combo-recommendations",
      ),
      environment.env,
      "/stores/food-products/dish-burger/combo-recommendations",
      { id: "", role: "PUBLIC" },
      respond,
    );

    expect(response?.status).toBe(200);
    expect(await json(response!)).toMatchObject({
      beverages: [
        {
          product: {
            id: "drink-cola",
            name: "Refrigerante de cola",
            priceCents: 600,
            imageUrl: "https://example.test/cola.webp",
          },
          reason: "Combina com hambúrguer.",
        },
      ],
      accompaniments: [
        {
          product: { id: "side-fries", name: "Batata frita", priceCents: 900 },
          reason: "Um acompanhamento clássico.",
        },
      ],
    });
    expect(ai.run).toHaveBeenCalledTimes(1);
    expect(ai.run).toHaveBeenCalledWith(
      "@cf/meta/llama-3.3-70b-instruct-fp8-fast",
      expect.objectContaining({
        response_format: expect.objectContaining({ type: "json_schema" }),
      }),
    );
    const selectedProductQuery = environment.queries.find((query) =>
      query.includes('FROM "StoreProduct" selected'),
    );
    expect(selectedProductQuery).toContain('selected."active"=1');
    expect(selectedProductQuery).toContain('s."status"=\'active\'');
    expect(selectedProductQuery).toContain('place."active"=1');
  });

  it("keeps AI pairing suggestions in their menu role", async () => {
    const products = [
      {
        id: "dish-hot-dog",
        name: "Cachorro Quente Completo",
        description: "Pão, salsicha e molho.",
        priceCents: 1400,
        featured: 1,
        category: "Lanches",
      },
      {
        id: "drink-cola",
        name: "Coca-Cola lata",
        description: "Lata gelada",
        priceCents: 500,
        featured: 0,
        category: "Bebidas",
      },
      {
        id: "side-fries",
        name: "Batata frita",
        description: "Porção individual",
        priceCents: 800,
        featured: 0,
        category: "Batatas Crocantes",
      },
      {
        id: "duplicate-hot-dog",
        name: "Cachorro Quente Completo",
        description: "Mesmo prato em outra categoria",
        priceCents: 1400,
        featured: 0,
        category: "A moda da casa",
      },
      {
        id: "combo-hot-dog-cola",
        name: "Combo Cachorro Quente + Coca-Cola",
        description: "Prato e bebida juntos",
        priceCents: 1900,
        featured: 0,
        category: "Combos",
      },
      {
        id: "dessert-acai",
        name: "Creme de Açaí",
        description: "Sobremesa cremosa",
        priceCents: 1200,
        featured: 0,
        category: "Açaís e Cremes",
      },
    ];
    const run = vi.fn().mockResolvedValue({
      response: JSON.stringify({
        beverages: [
          { id: "combo-hot-dog-cola", reason: "Combo completo." },
          { id: "side-fries", reason: "Batata frita." },
          {
            id: "drink-cola",
            reason: "Prioriza refrigerante ou guaraná gelado quando houver",
          },
        ],
        accompaniments: [
          { id: "duplicate-hot-dog", reason: "Outro cachorro-quente." },
          { id: "dessert-acai", reason: "Creme para acompanhar." },
          {
            id: "side-fries",
            reason: "Priorize batata frita como acompanhamento quando houver",
          },
        ],
      }),
    });
    const ai = { run } as unknown as Ai;
    const environment = createEnvironment({ ai, products });

    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/food-products/dish-hot-dog/combo-recommendations",
      ),
      environment.env,
      "/stores/food-products/dish-hot-dog/combo-recommendations",
      { id: "", role: "PUBLIC" },
      respond,
    );

    expect(response?.status).toBe(200);
    expect(await json(response!)).toMatchObject({
      beverages: [
        {
          product: { id: "drink-cola" },
          reason: "Uma bebida para acompanhar Cachorro Quente Completo.",
        },
      ],
      accompaniments: [
        {
          product: { id: "side-fries" },
          reason: "Um acompanhamento para completar Cachorro Quente Completo.",
        },
      ],
    });
    const request = run.mock.calls[0]?.[1] as {
      messages: Array<{ role: string; content: string }>;
    };
    const promptData = JSON.parse(request.messages[1]!.content);
    expect(request.messages[0]!.content).toContain(
      "Para hambúrgueres e cachorro-quente",
    );
    expect(request.messages[0]!.content).toContain(
      "Para saladas, priorize água com gás",
    );
    expect(
      promptData.beverageCandidates.map(
        (product: { id: string }) => product.id,
      ),
    ).toEqual(["drink-cola"]);
    expect(
      promptData.accompanimentCandidates.map(
        (product: { id: string }) => product.id,
      ),
    ).toEqual(["side-fries"]);
  });

  it("does not offer soda instead of water with a salad", async () => {
    const products = [
      {
        id: "dish-salad",
        name: "Salada verde",
        description: "Folhas, tomate e cenoura.",
        priceCents: 1600,
        featured: 1,
        category: "Saladas",
      },
      {
        id: "drink-cola",
        name: "Refrigerante Coca-Cola",
        description: "Lata 350ml",
        priceCents: 500,
        featured: 0,
        category: "Bebidas",
      },
      {
        id: "side-fries",
        name: "Batata frita",
        description: "Porção individual",
        priceCents: 800,
        featured: 0,
        category: "Acompanhamentos",
      },
    ];
    const run = vi.fn().mockResolvedValue({
      response: JSON.stringify({
        beverages: [{ id: "drink-cola", reason: "Bebida gelada." }],
        accompaniments: [{ id: "side-fries", reason: "Porção crocante." }],
      }),
    });
    const ai = { run } as unknown as Ai;
    const environment = createEnvironment({ ai, products });

    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/food-products/dish-salad/combo-recommendations",
      ),
      environment.env,
      "/stores/food-products/dish-salad/combo-recommendations",
      { id: "", role: "PUBLIC" },
      respond,
    );

    expect(response?.status).toBe(200);
    expect(await json(response!)).toMatchObject({
      beverages: [],
      accompaniments: [{ product: { id: "side-fries" } }],
    });
    const request = run.mock.calls[0]?.[1] as {
      messages: Array<{ role: string; content: string }>;
    };
    const promptData = JSON.parse(request.messages[1]!.content);
    expect(promptData.beverageCandidates).toEqual([]);
  });

  it("offers sparkling water to salads only when it is on the menu", async () => {
    const products = [
      {
        id: "dish-salad",
        name: "Salada verde",
        description: "Folhas, tomate e cenoura.",
        priceCents: 1600,
        featured: 1,
        category: "Saladas",
      },
      {
        id: "drink-cola",
        name: "Refrigerante Coca-Cola",
        description: "Lata 350ml",
        priceCents: 500,
        featured: 0,
        category: "Bebidas",
      },
      {
        id: "drink-water",
        name: "Água mineral com gás",
        description: "Garrafa 500ml",
        priceCents: 450,
        featured: 0,
        category: "Bebidas",
      },
    ];
    const ai = {
      run: vi.fn().mockResolvedValue({
        response: JSON.stringify({
          beverages: [
            { id: "drink-cola", reason: "Bebida gelada." },
            { id: "drink-water", reason: "Água com gás refrescante." },
          ],
          accompaniments: [],
        }),
      }),
    } as unknown as Ai;
    const environment = createEnvironment({ ai, products });

    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/food-products/dish-salad/combo-recommendations",
      ),
      environment.env,
      "/stores/food-products/dish-salad/combo-recommendations",
      { id: "", role: "PUBLIC" },
      respond,
    );

    expect(response?.status).toBe(200);
    expect(await json(response!)).toMatchObject({
      beverages: [{ product: { id: "drink-water" } }],
      accompaniments: [],
    });
  });

  it("reports unavailable AI instead of returning invented pairings", async () => {
    const environment = createEnvironment({
      products: [
        {
          id: "dish-burger",
          name: "Hambúrguer artesanal",
          priceCents: 2200,
          featured: 1,
          ratingCount: 0,
        },
        {
          id: "drink-cola",
          name: "Refrigerante de cola",
          priceCents: 600,
          featured: 0,
          ratingCount: 0,
        },
      ],
    });

    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/food-products/dish-burger/combo-recommendations",
      ),
      environment.env,
      "/stores/food-products/dish-burger/combo-recommendations",
      { id: "", role: "PUBLIC" },
      respond,
    );

    expect(response?.status).toBe(503);
    expect(await json(response!)).toMatchObject({
      error: "As sugestões inteligentes estão temporariamente indisponíveis.",
    });
  });

  describe("Customer store-order tracking routes", () => {
    it("exposes cancellation for pharmacy orders until courier pickup", async () => {
      const environment = createCustomerTrackingEnvironment({
        order: {
          id: "order-1",
          status: "PENDING",
          deliveryMethod: "DELIVERY",
          totalCents: 3200,
          deliveryFeeCents: 700,
          paymentMethod: "CARD_ON_DELIVERY",
          paymentStatus: "UNPAID",
          createdAt: "2026-11-09T12:00:00.000Z",
          storeName: "Farmácia",
          storeSlug: "farmacia-central",
          storeType: "pharmacy",
          pickedUpOrderId: null,
          storeLat: null,
          storeLng: null,
          courierName: null,
          courierLat: null,
          courierLng: null,
          courierLocationUpdatedAt: null,
        },
      });

      const response = await handleStorefrontRequest(
        new Request(
          "https://api.example/api/v1/client/store-orders/order-1/tracking",
        ),
        environment.env,
        "/client/store-orders/order-1/tracking",
        { id: "client-1", role: "CLIENT" },
        respond,
      );

      expect(response?.status).toBe(200);
      expect(await json(response!)).toMatchObject({
        status: "PENDING",
        canCancel: true,
        store: { slug: "farmacia-central" },
      });
    });

    it("keeps cancellation visible for restaurant orders after courier pickup", async () => {
      const environment = createCustomerTrackingEnvironment({
        order: {
          id: "order-1",
          status: "OUT_FOR_DELIVERY",
          deliveryMethod: "DELIVERY",
          totalCents: 3200,
          deliveryFeeCents: 700,
          paymentMethod: "CASH_ON_DELIVERY",
          paymentStatus: "UNPAID",
          createdAt: "2026-11-09T12:00:00.000Z",
          storeName: "Smille Foods",
          storeSlug: "smille-foods",
          storeType: "food",
          pickedUpOrderId: "order-1",
          storeLat: null,
          storeLng: null,
          courierName: "Entregador Teste",
          courierLat: null,
          courierLng: null,
          courierLocationUpdatedAt: null,
        },
      });

      const response = await handleStorefrontRequest(
        new Request(
          "https://api.example/api/v1/client/store-orders/order-1/tracking",
        ),
        environment.env,
        "/client/store-orders/order-1/tracking",
        { id: "client-1", role: "CLIENT" },
        respond,
      );

      expect(response?.status).toBe(200);
      expect(await json(response!)).toMatchObject({
        status: "OUT_FOR_DELIVERY",
        paymentMethod: "CASH_ON_DELIVERY",
        canCancel: true,
      });
    });

    it("reports when a cancellation is waiting for store approval", async () => {
      const environment = createCustomerTrackingEnvironment({
        order: {
          id: "order-1",
          status: "CANCELLATION_PENDING",
          deliveryMethod: "DELIVERY",
          totalCents: 3200,
          deliveryFeeCents: 700,
          paymentMethod: "CASH_ON_DELIVERY",
          paymentStatus: "UNPAID",
          cancellationApprovalRequired: 1,
          createdAt: "2026-11-09T12:00:00.000Z",
          storeName: "Smille Foods",
          storeSlug: "smille-foods",
          storeType: "food",
          pickedUpOrderId: "order-1",
          storeLat: null,
          storeLng: null,
          courierName: "Entregador Teste",
          courierLat: null,
          courierLng: null,
          courierLocationUpdatedAt: null,
        },
      });

      const response = await handleStorefrontRequest(
        new Request(
          "https://api.example/api/v1/client/store-orders/order-1/tracking",
        ),
        environment.env,
        "/client/store-orders/order-1/tracking",
        { id: "client-1", role: "CLIENT" },
        respond,
      );

      expect(response?.status).toBe(200);
      expect(await json(response!)).toMatchObject({
        status: "CANCELLATION_PENDING",
        canCancel: true,
        cancellationApprovalRequired: true,
      });
    });

    it("returns a client order with the assigned courier location", async () => {
      const tracking = {
        id: "order-1",
        status: "OUT_FOR_DELIVERY",
        deliveryMethod: "DELIVERY",
        deliveryAddress: "Rua das Flores, 10",
        deliveryDestinationLat: -5.53,
        deliveryDestinationLng: -47.49,
        totalCents: 3200,
        deliveryFeeCents: 700,
        paymentMethod: "CASH_ON_DELIVERY",
        paymentStatus: "UNPAID",
        createdAt: "2026-11-09T12:00:00.000Z",
        updatedAt: "2026-11-09T12:20:00.000Z",
        storeName: "Smille Foods",
        storeSlug: "smille-foods",
        storeLat: -5.52,
        storeLng: -47.48,
        courierName: "Entregador Teste",
        courierLat: -5.525,
        courierLng: -47.485,
        courierLocationUpdatedAt: "2026-11-09T12:21:00.000Z",
      };
      const environment = createCustomerTrackingEnvironment({
        order: tracking,
      });

      const response = await handleStorefrontRequest(
        new Request(
          "https://api.example/api/v1/client/store-orders/order-1/tracking",
        ),
        environment.env,
        "/client/store-orders/order-1/tracking",
        { id: "client-1", role: "CLIENT" },
        respond,
      );

      expect(response?.status).toBe(200);
      expect(await json(response!)).toMatchObject({
        id: "order-1",
        status: "OUT_FOR_DELIVERY",
        store: {
          name: "Smille Foods",
          slug: "smille-foods",
          lat: -5.52,
          lng: -47.48,
        },
        courier: {
          name: "Entregador Teste",
          lat: -5.525,
          lng: -47.485,
          locationUpdatedAt: "2026-11-09T12:21:00.000Z",
        },
      });
      expect(environment.queries[0]?.values).toEqual(["order-1", "client-1"]);
      expect(environment.queries[0]?.sql).toContain('o."userId"=?');
    });

    it("returns order items, product image, notes and store image for the customer", async () => {
      const environment = createCustomerTrackingEnvironment({
        order: {
          id: "order-1",
          status: "PREPARING",
          deliveryMethod: "DELIVERY",
          deliveryAddress: "Rua das Flores, 10",
          totalCents: 3200,
          deliveryFeeCents: 700,
          paymentMethod: "CASH_ON_DELIVERY",
          paymentStatus: "UNPAID",
          orderNotes: "Sem cebola",
          createdAt: "2026-11-09T12:00:00.000Z",
          storeName: "Smille Foods",
          storeAddress: "Rua Central, 20",
          storeImageUrl: "https://example.com/store.jpg",
          storeLat: -5.52,
          storeLng: -47.48,
          courierName: null,
          courierLat: null,
          courierLng: null,
          courierLocationUpdatedAt: null,
        },
        items: [
          {
            productName: "Hambúrguer",
            quantity: 2,
            unitPriceCents: 1250,
            variantName: "Duplo",
            notes: "Bem passado",
            description: "Hambúrguer artesanal",
            imageUrl: "https://example.com/burger.jpg",
          },
          {
            productName: "Consulta clínica",
            quantity: 1,
            unitPriceCents: 8000,
            variantName: null,
            notes: null,
            description: "Atendimento com profissional",
            imageUrl: null,
          },
        ],
      });

      const response = await handleStorefrontRequest(
        new Request(
          "https://api.example/api/v1/client/store-orders/order-1/tracking",
        ),
        environment.env,
        "/client/store-orders/order-1/tracking",
        { id: "client-1", role: "CLIENT" },
        respond,
      );

      expect(response?.status).toBe(200);
      expect(await json(response!)).toMatchObject({
        notes: "Sem cebola",
        store: {
          imageUrl: "https://example.com/store.jpg",
        },
        items: [
          {
            productName: "Hambúrguer",
            quantity: 2,
            variantName: "Duplo",
            description: "Hambúrguer artesanal",
            imageUrl: "https://example.com/burger.jpg",
          },
          {
            productName: "Consulta clínica",
            quantity: 1,
            unitPriceCents: 8000,
            description: "Atendimento com profissional",
          },
        ],
      });
      expect(environment.queries[1]?.values).toEqual(["order-1"]);
      expect(environment.queries[1]?.sql).toContain(
        'LEFT JOIN "StoreService" svc',
      );
      expect(environment.queries[0]?.sql).toMatch(
        /COALESCE\(NULLIF\(TRIM\(s\."heroImage"\),''\),\s*NULLIF\(TRIM\(s\."coverImage"\),''\)\) AS "storeImageUrl"/,
      );
    });

    it("does not disclose tracking to a different customer or role", async () => {
      const environment = createCustomerTrackingEnvironment();

      const otherClientResponse = await handleStorefrontRequest(
        new Request(
          "https://api.example/api/v1/client/store-orders/order-1/tracking",
        ),
        environment.env,
        "/client/store-orders/order-1/tracking",
        { id: "other-client", role: "CLIENT" },
        respond,
      );
      const providerResponse = await handleStorefrontRequest(
        new Request(
          "https://api.example/api/v1/client/store-orders/order-1/tracking",
        ),
        environment.env,
        "/client/store-orders/order-1/tracking",
        { id: "provider-1", role: "PROVIDER" },
        respond,
      );

      expect(otherClientResponse?.status).toBe(404);
      expect(providerResponse?.status).toBe(403);
      expect(environment.queries).toHaveLength(1);
    });

    it("lists only the authenticated customer’s store orders", async () => {
      const environment = createCustomerTrackingEnvironment({
        orders: [
          { id: "order-1", status: "PENDING", storeName: "Smille Foods" },
        ],
      });

      const response = await handleStorefrontRequest(
        new Request("https://api.example/api/v1/client/store-orders"),
        environment.env,
        "/client/store-orders",
        { id: "client-1", role: "CLIENT" },
        respond,
      );

      expect(response?.status).toBe(200);
      expect(await response!.json()).toEqual([
        { id: "order-1", status: "PENDING", storeName: "Smille Foods" },
      ]);
      expect(environment.queries[0]?.values).toEqual(["client-1"]);
      expect(environment.queries[0]?.sql).toContain('o."userId"=?');
    });
  });

  it("rejects invalid search coordinates without querying D1", async () => {
    const environment = createEnvironment();
    const prepare = vi.spyOn(environment.env.DB, "prepare");

    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/search?q=loja&lat=91&lng=0",
      ),
      environment.env,
      "/stores/search",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(400);
    expect(prepare).not.toHaveBeenCalled();
  });

  it("creates pending orders with server-calculated product prices", async () => {
    const environment = createEnvironment({
      storeAdmins: [{ userId: "merchant-1" }],
    });
    const notifications: Array<{ userId: string; type: string }> = [];

    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/orders", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "checkout-12345678",
        },
        body: JSON.stringify({
          deliveryMethod: "PICKUP",
          items: [{ productId: "product-1", quantity: 2 }],
        }),
      }),
      environment.env,
      "/stores/smille-foods/orders",
      { id: "client-1", role: "CLIENT" },
      respond,
      async (userId, notification) => {
        notifications.push({ userId, type: notification.type });
      },
    );

    expect(response?.status).toBe(201);
    expect(response?.headers.get("Cache-Control")).toBe("private, no-store");
    expect(await json(response!)).toMatchObject({
      id: "order-1",
      status: "PENDING",
      totalCents: 5000,
      deliveryMethod: "PICKUP",
    });

    expect(environment.statements).toHaveLength(2);
    expect(environment.statements[0]?.values).toContain(5000);
    expect(environment.statements[0]?.values).toContain("checkout-12345678");
    expect(environment.statements[1]?.values).toContain(2500);
    expect(notifications).toEqual([
      { userId: "merchant-1", type: "STORE_ORDER_NEW" },
    ]);
  });

  it("creates QR table orders only for a live dining session", async () => {
    const environment = createEnvironment({
      diningTable: {
        tableId: "table-1",
        label: "Mesa 1",
        sessionId: "session-1",
      },
      order: {
        orderChannel: "QR",
        diningTableId: "table-1",
        diningSessionId: "session-1",
        tableLabel: "Mesa 1",
      },
    });
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/orders", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "dine-in-qr-123456",
        },
        body: JSON.stringify({
          orderChannel: "QR",
          tablePublicId: "fixed-public-table-id",
          deliveryMethod: "PICKUP",
          items: [{ productId: "product-1", quantity: 1 }],
        }),
      }),
      environment.env,
      "/stores/smille-foods/orders",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(201);
    expect(await json(response!)).toMatchObject({
      orderChannel: "QR",
      tableLabel: "Mesa 1",
    });
    expect(environment.statements[0]?.values).toContain("session-1");
    expect(environment.statements[0]?.values).toContain("table-1");
  });

  it("creates a guest QR order with a token-bound receipt and no account history", async () => {
    const expiresAt = new Date(Date.now() + 60 * 60 * 1000).toISOString();
    const environment = createEnvironment({
      diningTable: {
        tableId: "table-1",
        label: "Mesa 1",
        sessionId: "session-1",
      },
      guestOrder: { sessionId: "session-1", expiresAt },
      order: {
        paymentMethod: "CASH_AT_PICKUP",
        orderChannel: "QR",
        diningTableId: "table-1",
        diningSessionId: "session-1",
        tableLabel: "Mesa 1",
      },
    });
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/orders", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "dine-in-guest-123",
        },
        body: JSON.stringify({
          orderChannel: "QR",
          tablePublicId: "fixed-public-table-id",
          deliveryMethod: "PICKUP",
          paymentMethod: "CASH_AT_PICKUP",
          items: [{ productId: "product-1", quantity: 1 }],
        }),
      }),
      environment.env,
      "/stores/smille-foods/orders",
      { id: "", role: "PUBLIC" },
      respond,
    );

    const body = await json(response!);
    expect(response?.status).toBe(201);
    expect(body).toMatchObject({
      orderChannel: "QR",
      tableLabel: "Mesa 1",
      guestAccessToken: expect.stringMatching(/^[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+$/),
    });
    expect(environment.statements.some((statement) =>
      statement.sql.includes('INSERT INTO "StoreDiningGuestOrder"'),
    )).toBe(true);
    expect(environment.statements[0]?.values).toContain("flowai-dining-guest");
    expect(environment.statements[0]?.values.at(-1)).toBeNull();
  });

  it("does not allow anonymous storefront or waiter orders", async () => {
    const environment = createEnvironment();
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/orders", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "dine-in-guest-456",
        },
        body: JSON.stringify({
          orderChannel: "STORE",
          deliveryMethod: "PICKUP",
          paymentMethod: "CASH_AT_PICKUP",
          items: [{ productId: "product-1", quantity: 1 }],
        }),
      }),
      environment.env,
      "/stores/smille-foods/orders",
      { id: "", role: "PUBLIC" },
      respond,
    );

    expect(response?.status).toBe(403);
    expect(await json(response!)).toMatchObject({
      error: "Visitantes só podem pedir pelo QR de uma mesa ativa.",
    });
    expect(environment.statements).toHaveLength(0);
  });

  it("requires active store staff for waiter-created table orders", async () => {
    const environment = createEnvironment({
      diningTable: {
        tableId: "table-1",
        label: "Mesa 1",
        sessionId: "session-1",
      },
    });
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/orders", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "dine-in-waiter-123",
        },
        body: JSON.stringify({
          orderChannel: "WAITER",
          tablePublicId: "fixed-public-table-id",
          deliveryMethod: "PICKUP",
          items: [{ productId: "product-1", quantity: 1 }],
        }),
      }),
      environment.env,
      "/stores/smille-foods/orders",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(403);
    expect(await json(response!)).toMatchObject({
      error: "Você não tem acesso de garçom ativo nesta loja.",
    });
    expect(environment.statements).toHaveLength(0);
  });

  it("rejects orders for a closed food store and reports its next opening", async () => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date("2026-12-05T05:00:00.000Z"));
    try {
      const environment = createEnvironment({
        stores: [{ ...store, openNow: 0 }],
      });
      const response = await handleStorefrontRequest(
        new Request("https://api.example/api/v1/stores/smille-foods/orders", {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "Idempotency-Key": "checkout-closed-store",
          },
          body: JSON.stringify({
            deliveryMethod: "PICKUP",
            items: [{ productId: "product-1", quantity: 1 }],
          }),
        }),
        environment.env,
        "/stores/smille-foods/orders",
        { id: "client-1", role: "CLIENT" },
        respond,
      );

      expect(response?.status).toBe(409);
      expect(await json(response!)).toEqual({
        error: "Esta loja está fechada. Abre em 7 horas.",
      });
      expect(environment.statements).toHaveLength(0);
    } finally {
      vi.useRealTimers();
    }
  });

  it("uses the schedule when a food store has no explicit open status", async () => {
    vi.useFakeTimers();
    vi.setSystemTime(new Date("2026-12-05T05:00:00.000Z"));
    try {
      const environment = createEnvironment({
        stores: [{ ...store, openNow: null }],
      });
      const response = await handleStorefrontRequest(
        new Request("https://api.example/api/v1/stores/smille-foods/orders", {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "Idempotency-Key": "checkout-schedule-fallback",
          },
          body: JSON.stringify({
            deliveryMethod: "PICKUP",
            items: [{ productId: "product-1", quantity: 1 }],
          }),
        }),
        environment.env,
        "/stores/smille-foods/orders",
        { id: "client-1", role: "CLIENT" },
        respond,
      );

      expect(response?.status).toBe(409);
      expect(await json(response!)).toMatchObject({
        error: "Esta loja está fechada. Abre em 7 horas.",
      });
      expect(environment.statements).toHaveLength(0);
    } finally {
      vi.useRealTimers();
    }
  });

  it("rejects food orders when opening hours and open status are unknown", async () => {
    const environment = createEnvironment({
      stores: [{ ...store, openNow: null, openingHours: null }],
    });
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/orders", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "checkout-unknown-hours",
        },
        body: JSON.stringify({
          deliveryMethod: "PICKUP",
          items: [{ productId: "product-1", quantity: 1 }],
        }),
      }),
      environment.env,
      "/stores/smille-foods/orders",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(409);
    expect(await json(response!)).toEqual({
      error:
        "Não foi possível confirmar o horário da loja. O pedido está indisponível.",
    });
    expect(environment.statements).toHaveLength(0);
  });

  it("adds validated server-priced menu options to each order line", async () => {
    const environment = createEnvironment({
      productOptions: [
        {
          productId: "product-1",
          id: "0:0:0:0",
          groupId: "0:0:0",
          groupName: "Adicionais",
          name: "Queijo extra",
          price: "R$ 5,00",
          required: 1,
          maxSelections: 2,
          groupPosition: 0,
          position: 0,
        },
      ],
      order: {
        id: "order-1",
        status: "PENDING",
        totalCents: 3000,
        deliveryMethod: "PICKUP",
        paymentMethod: "CONTACT_STORE",
        paymentStatus: "UNPAID",
        createdAt: "2026-11-07T12:00:00.000Z",
      },
    });

    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/orders", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "checkout-with-options",
        },
        body: JSON.stringify({
          deliveryMethod: "PICKUP",
          items: [
            {
              productId: "product-1",
              quantity: 1,
              optionIds: ["0:0:0:0"],
              notes: "Sem cebola",
            },
          ],
        }),
      }),
      environment.env,
      "/stores/smille-foods/orders",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(201);
    expect(environment.statements[0]?.values).toContain(3000);
    expect(environment.statements[1]?.values).toContain(3000);
    expect(environment.statements[1]?.values).toContain(
      "Opções: Queijo extra\nObservação: Sem cebola",
    );
  });

  it("rejects unknown menu option IDs before creating an order", async () => {
    const environment = createEnvironment({
      productOptions: [
        {
          productId: "product-1",
          id: "0:0:0:0",
          groupId: "0:0:0",
          groupName: "Adicionais",
          name: "Queijo extra",
          price: "R$ 5,00",
          required: 0,
          maxSelections: 2,
        },
      ],
    });

    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/orders", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "checkout-unknown-option",
        },
        body: JSON.stringify({
          deliveryMethod: "PICKUP",
          items: [
            {
              productId: "product-1",
              quantity: 1,
              optionIds: ["not-in-this-menu"],
            },
          ],
        }),
      }),
      environment.env,
      "/stores/smille-foods/orders",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(409);
    expect(await json(response!)).toEqual({
      error:
        "As opções ou os preços de um dos produtos mudaram. Revise o pedido.",
    });
    expect(environment.statements).toHaveLength(0);
  });

  it("rejects selected menu options with invalid prices", async () => {
    const environment = createEnvironment({
      productOptions: [
        {
          productId: "product-1",
          id: "0:0:0:0",
          groupId: "0:0:0",
          groupName: "Adicionais",
          name: "Queijo extra",
          price: "preço inválido",
          required: 0,
          maxSelections: 1,
        },
      ],
    });

    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/orders", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "checkout-invalid-option-price",
        },
        body: JSON.stringify({
          deliveryMethod: "PICKUP",
          items: [
            {
              productId: "product-1",
              quantity: 1,
              optionIds: ["0:0:0:0"],
            },
          ],
        }),
      }),
      environment.env,
      "/stores/smille-foods/orders",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(409);
    expect(await json(response!)).toMatchObject({
      error:
        "As opções ou os preços de um dos produtos mudaram. Revise o pedido.",
    });
    expect(environment.statements).toHaveLength(0);
  });

  it("rejects orders missing a required menu option group", async () => {
    const environment = createEnvironment({
      productOptions: [
        {
          productId: "product-1",
          id: "0:0:0:0",
          groupId: "0:0:0",
          groupName: "Tamanho",
          name: "Grande",
          price: "R$ 0,00",
          required: 1,
          maxSelections: 1,
        },
      ],
    });

    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/orders", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "checkout-required-option",
        },
        body: JSON.stringify({
          deliveryMethod: "PICKUP",
          items: [{ productId: "product-1", quantity: 1 }],
        }),
      }),
      environment.env,
      "/stores/smille-foods/orders",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(409);
    expect(environment.statements).toHaveLength(0);
  });

  it("rejects selections that exceed a menu option group's limit", async () => {
    const environment = createEnvironment({
      productOptions: [
        {
          productId: "product-1",
          id: "0:0:0:0",
          groupId: "0:0:0",
          groupName: "Adicionais",
          name: "Queijo",
          price: "R$ 1,00",
          required: 0,
          maxSelections: 1,
        },
        {
          productId: "product-1",
          id: "0:0:0:1",
          groupId: "0:0:0",
          groupName: "Adicionais",
          name: "Bacon",
          price: "R$ 2,00",
          required: 0,
          maxSelections: 1,
        },
      ],
    });

    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/orders", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "checkout-option-limit",
        },
        body: JSON.stringify({
          deliveryMethod: "PICKUP",
          items: [
            {
              productId: "product-1",
              quantity: 1,
              optionIds: ["0:0:0:0", "0:0:0:1"],
            },
          ],
        }),
      }),
      environment.env,
      "/stores/smille-foods/orders",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(409);
    expect(environment.statements).toHaveLength(0);
  });

  it("rejects pickup orders when the store has disabled pickup", async () => {
    const environment = createEnvironment({
      stores: [{ ...store, pickupEnabled: 0 }],
    });
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/orders", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "checkout-pickup-disabled",
        },
        body: JSON.stringify({
          deliveryMethod: "PICKUP",
          items: [{ productId: "product-1", quantity: 1 }],
        }),
      }),
      environment.env,
      "/stores/smille-foods/orders",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(422);
    expect(await json(response!)).toEqual({
      error: "Esta loja não oferece retirada.",
    });
    expect(environment.statements).toHaveLength(0);
  });

  it("rejects orders with an empty cart", async () => {
    const environment = createEnvironment();
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/orders", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "checkout-empty-cart",
        },
        body: JSON.stringify({
          deliveryMethod: "PICKUP",
          items: [],
        }),
      }),
      environment.env,
      "/stores/smille-foods/orders",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(400);
    expect(await json(response!)).toMatchObject({
      error: "Confira os dados e os itens do pedido.",
    });
    expect(environment.statements).toHaveLength(0);
  });

  it("persists the promotion that discounted each purchased item", async () => {
    const environment = createEnvironment({
      products: [
        {
          id: "product-1",
          name: "Combo",
          priceCents: 2000,
          originalPriceCents: 2500,
          promotionId: "promotion-1",
        },
      ],
      order: {
        id: "order-1",
        status: "PENDING",
        totalCents: 2000,
        deliveryMethod: "PICKUP",
        paymentMethod: "CONTACT_STORE",
        paymentStatus: "UNPAID",
        createdAt: "2026-11-07T12:00:00.000Z",
      },
    });

    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/orders", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "checkout-promotion-1",
        },
        body: JSON.stringify({
          deliveryMethod: "PICKUP",
          items: [{ productId: "product-1", quantity: 1 }],
        }),
      }),
      environment.env,
      "/stores/smille-foods/orders",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(201);
    expect(environment.statements[0]?.values).toContain(2000);
    expect(environment.statements[1]?.sql).toContain('"promotionId"');
    expect(environment.statements[1]?.values).toContain("promotion-1");
    expect(environment.statements[1]?.values).toContain(2500);
    expect(
      environment.queries.some((sql) =>
        sql.includes('active."deletedAt" IS NULL'),
      ),
    ).toBe(true);
  });

  it("creates Pix orders only for stores with a Mercado Pago connection", async () => {
    const environment = createEnvironment({
      storePixConnected: true,
      order: {
        id: "order-1",
        status: "PENDING",
        totalCents: 2500,
        deliveryMethod: "PICKUP",
        deliveryFeeCents: 0,
        paymentMethod: "PIX",
        paymentStatus: "UNPAID",
        createdAt: "2026-11-07T12:00:00.000Z",
      },
    });

    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/orders", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "checkout-pix-1234",
        },
        body: JSON.stringify({
          deliveryMethod: "PICKUP",
          paymentMethod: "PIX",
          items: [{ productId: "product-1", quantity: 1 }],
        }),
      }),
      environment.env,
      "/stores/smille-foods/orders",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(201);
    expect(await json(response!)).toMatchObject({
      paymentMethod: "PIX",
      paymentStatus: "UNPAID",
    });
    expect(environment.statements[0]?.values).toContain("PIX");
  });

  it("adds a valid delivery quote to the immutable order total", async () => {
    const environment = createEnvironment({
      deliveryQuote: {
        id: "quote-1",
        deliveryAddress: "Rua das Flores, 12",
        deliveryDistanceMeters: 4250,
        deliveryDurationSeconds: 720,
        deliveryFeeMode: "FIXED",
        pricePerKmCents: null,
        deliveryFeeCents: 500,
        destinationLat: -5.51,
        destinationLng: -47.46,
      },
      order: {
        id: "order-1",
        status: "PENDING",
        totalCents: 5500,
        deliveryMethod: "DELIVERY",
        deliveryFeeCents: 500,
        paymentMethod: "CONTACT_STORE",
        paymentStatus: "UNPAID",
        createdAt: "2026-11-07T12:00:00.000Z",
      },
    });

    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/orders", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "checkout-delivery-123",
        },
        body: JSON.stringify({
          deliveryMethod: "DELIVERY",
          deliveryAddress: "Rua das Flores, 12",
          deliveryQuoteId: "quote-1",
          items: [{ productId: "product-1", quantity: 2 }],
        }),
      }),
      environment.env,
      "/stores/smille-foods/orders",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(201);
    expect(await json(response!)).toMatchObject({
      totalCents: 5500,
      deliveryFeeCents: 500,
      deliveryMethod: "DELIVERY",
    });
    expect(environment.statements[0]?.values).toContain(5500);
    expect(environment.statements[0]?.values).toContain("quote-1");
    expect(environment.statements[1]?.values).toContain("Combo");
    expect(environment.statements).toHaveLength(3);
  });

  it("rejects delivery orders whose quote has no valid destination coordinates", async () => {
    const environment = createEnvironment({
      deliveryQuote: {
        id: "quote-1",
        deliveryAddress: "Rua das Flores, 12",
        deliveryDistanceMeters: 4250,
        deliveryDurationSeconds: 720,
        deliveryFeeMode: "FIXED",
        pricePerKmCents: null,
        deliveryFeeCents: 500,
        destinationLat: null,
        destinationLng: null,
      },
    });
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/orders", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "checkout-delivery-no-gps",
        },
        body: JSON.stringify({
          deliveryMethod: "DELIVERY",
          deliveryAddress: "Rua das Flores, 12",
          deliveryQuoteId: "quote-1",
          items: [{ productId: "product-1", quantity: 1 }],
        }),
      }),
      environment.env,
      "/stores/smille-foods/orders",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(409);
    expect(await json(response!)).toMatchObject({
      error:
        "A cotação não contém um ponto de entrega válido. Calcule novamente.",
    });
    expect(environment.statements).toHaveLength(0);
  });

  it("rejects delivery orders without an active quote", async () => {
    const environment = createEnvironment();
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/orders", {
        method: "POST",
        headers: {
          "Content-Type": "application/json",
          "Idempotency-Key": "checkout-delivery-456",
        },
        body: JSON.stringify({
          deliveryMethod: "DELIVERY",
          deliveryAddress: "Rua das Flores, 12",
          deliveryQuoteId: "missing-quote",
          items: [{ productId: "product-1", quantity: 1 }],
        }),
      }),
      environment.env,
      "/stores/smille-foods/orders",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(409);
    expect(environment.statements).toHaveLength(0);
  });

  it("only advertises Pix when the store has a Mercado Pago connection", async () => {
    const disconnected = createEnvironment();
    const disconnectedResponse = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/smille-foods/payment-options",
      ),
      disconnected.env,
      "/stores/smille-foods/payment-options",
      { id: "client-1", role: "CLIENT" },
      respond,
    );
    expect(await disconnectedResponse.json()).toMatchObject({
      pixAvailable: false,
      pointAvailable: false,
    });

    const connected = createEnvironment({ storePixConnected: true });
    const connectedResponse = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/smille-foods/payment-options",
      ),
      connected.env,
      "/stores/smille-foods/payment-options",
      { id: "client-1", role: "CLIENT" },
      respond,
    );
    expect(await connectedResponse.json()).toMatchObject({
      pixAvailable: true,
      paymentMethods: expect.arrayContaining(["PIX"]),
    });
  });

  it("only offers card-on-delivery when the store has a selected Point terminal", async () => {
    const disconnected = createEnvironment();
    const disconnectedResponse = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/smille-foods/payment-options",
      ),
      disconnected.env,
      "/stores/smille-foods/payment-options",
      { id: "client-1", role: "CLIENT" },
      respond,
    );
    const disconnectedBody = (await disconnectedResponse.json()) as {
      paymentMethods: string[];
    };
    expect(disconnectedBody.paymentMethods).not.toContain("CARD_ON_DELIVERY");

    const connected = createEnvironment({ storePointConnected: true });
    const connectedResponse = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/smille-foods/payment-options",
      ),
      connected.env,
      "/stores/smille-foods/payment-options",
      { id: "client-1", role: "CLIENT" },
      respond,
    );
    const connectedBody = (await connectedResponse.json()) as {
      pointAvailable: boolean;
      paymentMethods: string[];
    };
    expect(connectedBody).toMatchObject({ pointAvailable: true });
    expect(connectedBody.paymentMethods).toContain("CARD_ON_DELIVERY");
  });

  it("creates a delivery quote with the store configured fixed fee", async () => {
    const environment = createEnvironment({ mapboxToken: "pk.test-token" });
    const fetchMock = vi.fn().mockResolvedValue(
      new Response(
        JSON.stringify({
          routes: [{ distance: 4250, duration: 720 }],
        }),
      ),
    );
    vi.stubGlobal("fetch", fetchMock);
    try {
      const response = await handleStorefrontRequest(
        new Request(
          "https://api.example/api/v1/stores/smille-foods/delivery-quotes",
          {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({
              deliveryAddress: "Rua das Flores, 12",
              deliveryLat: -5.51,
              deliveryLng: -47.46,
            }),
          },
        ),
        environment.env,
        "/stores/smille-foods/delivery-quotes",
        { id: "client-1", role: "CLIENT" },
        respond,
      );

      expect(response?.status).toBe(200);
      expect(await json(response!)).toMatchObject({
        storeId: store.id,
        deliveryAddress: "Rua das Flores, 12",
        deliveryFeeCents: 500,
        deliveryDistanceMeters: 4250,
        destinationLat: -5.51,
        destinationLng: -47.46,
      });
      expect(environment.statements[0]?.values).toContain(500);
      expect(fetchMock).toHaveBeenCalledTimes(1);
    } finally {
      vi.unstubAllGlobals();
    }
  });

  it("uses the supplied client GPS coordinates for a delivery quote", async () => {
    const deliveryAddress = "Rua Eldorado, 9, 65915-766";
    const environment = createEnvironment({
      mapboxToken: "pk.test-token",
    });
    const fetchMock = vi.fn().mockResolvedValue(
      new Response(
        JSON.stringify({
          routes: [{ distance: 820, duration: 180 }],
        }),
      ),
    );
    vi.stubGlobal("fetch", fetchMock);
    try {
      const response = await handleStorefrontRequest(
        new Request(
          "https://api.example/api/v1/stores/smille-foods/delivery-quotes",
          {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({
              deliveryAddress,
              deliveryLat: -5.5058106,
              deliveryLng: -47.4537421,
            }),
          },
        ),
        environment.env,
        "/stores/smille-foods/delivery-quotes",
        { id: "client-1", role: "CLIENT" },
        respond,
      );

      expect(response?.status).toBe(200);
      expect(await json(response!)).toMatchObject({
        deliveryAddress,
        deliveryDistanceMeters: 820,
        destinationLat: -5.5058106,
        destinationLng: -47.4537421,
      });
      expect(fetchMock).toHaveBeenCalledTimes(1);
      expect(String(fetchMock.mock.calls[0]?.[0])).toContain("/directions/");
      expect(
        environment.bindings.some((binding) =>
          binding.sql.includes('FROM "ClientStoreDeliveryAddress"'),
        ),
      ).toBe(false);
    } finally {
      vi.unstubAllGlobals();
    }
  });

  it("uses the client's saved coordinates for an exact delivery address", async () => {
    const deliveryAddress = "Rua Eldorado, 9, 65915-766";
    const environment = createEnvironment({
      clientDeliveryCoordinates: {
        latitude: -5.5058106,
        longitude: -47.4537421,
      },
      mapboxToken: "pk.test-token",
    });
    const fetchMock = vi.fn().mockResolvedValue(
      new Response(
        JSON.stringify({
          routes: [{ distance: 820, duration: 180 }],
        }),
      ),
    );
    vi.stubGlobal("fetch", fetchMock);
    try {
      const response = await handleStorefrontRequest(
        new Request(
          "https://api.example/api/v1/stores/smille-foods/delivery-quotes",
          {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({ deliveryAddress }),
          },
        ),
        environment.env,
        "/stores/smille-foods/delivery-quotes",
        { id: "client-1", role: "CLIENT" },
        respond,
      );

      expect(response?.status).toBe(200);
      expect(await json(response!)).toMatchObject({
        deliveryAddress,
        deliveryDistanceMeters: 820,
        destinationLat: -5.5058106,
        destinationLng: -47.4537421,
      });
      expect(fetchMock).toHaveBeenCalledTimes(1);
      expect(String(fetchMock.mock.calls[0]?.[0])).toContain("/directions/");
      expect(environment.bindings).toContainEqual(
        expect.objectContaining({
          sql: expect.stringContaining('FROM "ClientStoreDeliveryAddress"'),
          values: ["client-1", deliveryAddress],
        }),
      );
    } finally {
      vi.unstubAllGlobals();
    }
  });

  it("rejects a delivery quote with only one destination coordinate", async () => {
    const environment = createEnvironment();
    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/smille-foods/delivery-quotes",
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            deliveryAddress: "Rua Eldorado, 9, 65915-766",
            deliveryLat: -5.5058106,
          }),
        },
      ),
      environment.env,
      "/stores/smille-foods/delivery-quotes",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(400);
    expect(await json(response!)).toMatchObject({
      error: "Informe um endereço de entrega válido.",
    });
  });

  it("rejects a delivery quote without GPS or saved destination coordinates", async () => {
    const environment = createEnvironment({ mapboxToken: "pk.test-token" });
    const fetchMock = vi.fn();
    vi.stubGlobal("fetch", fetchMock);
    try {
      const response = await handleStorefrontRequest(
        new Request(
          "https://api.example/api/v1/stores/smille-foods/delivery-quotes",
          {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({
              deliveryAddress: "Rua das Flores, 12",
            }),
          },
        ),
        environment.env,
        "/stores/smille-foods/delivery-quotes",
        { id: "client-1", role: "CLIENT" },
        respond,
      );

      expect(response?.status).toBe(422);
      expect(await json(response!)).toMatchObject({
        error: "Selecione o ponto de entrega pelo GPS ou no mapa.",
      });
      expect(fetchMock).not.toHaveBeenCalled();
      expect(environment.statements).toHaveLength(0);
    } finally {
      vi.unstubAllGlobals();
    }
  });

  it("uses the server driving route and caps the excess-distance fee", async () => {
    const environment = createEnvironment({
      stores: [
        {
          ...store,
          deliveryFeeMode: "ABSORB_UP_TO_DISTANCE",
          deliveryFreeDistanceMeters: 3000,
        },
      ],
      platformPricing: { pricePerKmCents: 200, maxFeeCents: 1000 },
      mapboxToken: "pk.test-token",
    });
    const fetchMock = vi.fn().mockResolvedValue(
      new Response(
        JSON.stringify({
          routes: [{ distance: 14_000, duration: 720 }],
        }),
      ),
    );
    vi.stubGlobal("fetch", fetchMock);
    try {
      const response = await handleStorefrontRequest(
        new Request(
          "https://api.example/api/v1/stores/smille-foods/delivery-quotes",
          {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({
              deliveryAddress: "Rua das Flores, 12",
              deliveryLat: -5.51,
              deliveryLng: -47.46,
            }),
          },
        ),
        environment.env,
        "/stores/smille-foods/delivery-quotes",
        { id: "client-1", role: "CLIENT" },
        respond,
      );

      expect(response?.status).toBe(200);
      expect(await json(response!)).toMatchObject({
        deliveryFeeCents: 1000,
        deliveryDistanceMeters: 14_000,
        deliveryDurationSeconds: 720,
        pricePerKmCents: 200,
      });
      expect(fetchMock).toHaveBeenCalledTimes(1);
    } finally {
      vi.unstubAllGlobals();
    }
  });

  it("previews a GPS-based delivery estimate without saving a quote", async () => {
    const environment = createEnvironment({
      stores: [
        {
          ...store,
          deliveryFeeMode: "ABSORB_UP_TO_DISTANCE",
          deliveryFreeDistanceMeters: 3000,
        },
      ],
      platformPricing: { pricePerKmCents: 200, maxFeeCents: 1000 },
      mapboxToken: "pk.test-token",
    });
    const fetchMock = vi.fn().mockResolvedValue(
      new Response(
        JSON.stringify({
          routes: [{ distance: 14_000, duration: 901 }],
        }),
      ),
    );
    vi.stubGlobal("fetch", fetchMock);
    try {
      const response = await handleStorefrontRequest(
        new Request(
          "https://api.example/api/v1/stores/smille-foods/delivery-quotes",
          {
            method: "POST",
            headers: { "Content-Type": "application/json" },
            body: JSON.stringify({
              preview: true,
              deliveryLat: -5.51,
              deliveryLng: -47.46,
            }),
          },
        ),
        environment.env,
        "/stores/smille-foods/delivery-quotes",
        { id: "client-1", role: "CLIENT" },
        respond,
      );

      expect(response?.status).toBe(200);
      expect(await json(response!)).toMatchObject({
        storeId: store.id,
        deliveryAddress: "Localização atual",
        deliveryFeeCents: 1000,
        deliveryDistanceMeters: 14_000,
        deliveryDurationSeconds: 901,
        deliveryFeeMode: "ABSORB_UP_TO_DISTANCE",
        destinationLat: -5.51,
        destinationLng: -47.46,
        estimate: true,
      });
      expect(fetchMock).toHaveBeenCalledTimes(1);
      expect(environment.statements).not.toContainEqual(
        expect.objectContaining({
          sql: expect.stringContaining('INSERT INTO "StoreDeliveryQuote"'),
        }),
      );
    } finally {
      vi.unstubAllGlobals();
    }
  });

  it("lets administrators configure the R$2/km rate and R$10 maximum", async () => {
    const environment = createEnvironment();
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/admin/store-delivery-pricing", {
        method: "PUT",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ pricePerKmCents: 200, maxFeeCents: 1000 }),
      }),
      environment.env,
      "/admin/store-delivery-pricing",
      { id: "admin-1", role: "ADMIN" },
      respond,
    );

    expect(response?.status).toBe(200);
    expect(await json(response!)).toMatchObject({
      configured: true,
      pricePerKmCents: 200,
      maxFeeCents: 1000,
    });
    expect(environment.statements[0]?.values).toEqual([
      200,
      1000,
      "admin-1",
      expect.any(String),
    ]);
  });

  it("only lets administrators read or change platform delivery pricing", async () => {
    const environment = createEnvironment();
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/admin/store-delivery-pricing"),
      environment.env,
      "/admin/store-delivery-pricing",
      { id: "provider-1", role: "PROVIDER" },
      respond,
    );

    expect(response?.status).toBe(403);
    expect(environment.statements).toHaveLength(0);
  });

  it("only lets clients create orders", async () => {
    const environment = createEnvironment();
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/orders", {
        method: "POST",
      }),
      environment.env,
      "/stores/smille-foods/orders",
      { id: "provider-1", role: "PROVIDER" },
      respond,
    );

    expect(response?.status).toBe(403);
    expect(environment.statements).toHaveLength(0);
  });

  it("only exposes seller management routes to providers", async () => {
    const environment = createStoreAdminEnvironment();
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/provider/stores"),
      environment.env,
      "/provider/stores",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(403);
    expect(environment.statements).toHaveLength(0);
  });

  it("lists the assigned store without querying unavailable social-profile columns", async () => {
    const environment = createStoreAdminEnvironment({
      managedStore: {
        id: "store-1",
        placeId: "place-1",
        slug: "smille-foods",
        type: "food",
        status: "active",
        name: "Smille Foods",
        description: null,
        whatsapp: null,
        deliveryEnabled: 1,
        deliveryFeeCents: 500,
        address: "Centro",
        city: "Imperatriz",
        state: "MA",
        website: "https://example.com",
        instagram: null,
        facebook: null,
      },
    });
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/provider/stores"),
      environment.env,
      "/provider/stores",
      { id: "provider-1", role: "STORE_OWNER" },
      respond,
    );

    expect(response?.status).toBe(200);
    expect(await json(response!)).toMatchObject([
      {
        id: "store-1",
        website: "https://example.com",
        instagram: null,
        facebook: null,
        deliveryEnabled: true,
      },
    ]);
    expect(environment.queries[0]).not.toMatch(/p\."(?:instagram|facebook)"/);
  });

  it("loads public store details without querying missing ImportedPlace contact columns", async () => {
    const environment = createEnvironment();
    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/smille-foods/payment-options",
      ),
      environment.env,
      "/stores/smille-foods/payment-options",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(200);
    expect(environment.queries[0]).not.toMatch(
      /p\."(?:whatsapp|instagram|facebook)"/,
    );
  });

  it("uses store images without depending on an undeclared place image column", async () => {
    const environment = createEnvironment({
      storeImageUrl: "https://images.example/store.jpg",
    });
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods"),
      environment.env,
      "/stores/smille-foods",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(200);
    expect(await json(response!)).toMatchObject({
      placeId: "place-1",
      heroImage: "https://images.example/store.jpg",
      coverImage: "https://images.example/store.jpg",
    });
    expect(environment.queries[0]).toContain(
      'COALESCE(NULLIF(TRIM(s."coverImage"),\'\'),NULLIF(TRIM(s."heroImage"),\'\')) AS "coverImage"',
    );
    expect(environment.queries[0]).not.toContain('p."imageUrl"');
  });

  it("loads large store catalogs without exceeding D1's SQL variable limit", async () => {
    const productCount = 1442;
    const products = Array.from({ length: productCount }, (_, index) => ({
      id: `product-${index}`,
      name: `Product ${index}`,
      priceCents: 500,
      featured: 0,
      categoryId: null,
      category: null,
      imageUrl: null,
      ratingAvg: null,
      ratingCount: 0,
    }));
    const environment = createEnvironment({ products });
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods"),
      environment.env,
      "/stores/smille-foods",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(200);
    const body = await json(response!);
    expect(body.products).toHaveLength(productCount);
    const mediaBatchBindings = environment.bindings
      .filter((binding) => binding.sql.includes('FROM "StoreProductMedia"'))
      .map((binding) => binding.values.length);
    expect(mediaBatchBindings.length).toBeGreaterThan(1);
    expect(mediaBatchBindings.reduce((total, count) => total + count, 0)).toBe(
      productCount,
    );
    expect(mediaBatchBindings.every((count) => count <= 100)).toBe(true);
  });

  it("lets customers browse inactive stores and their public catalog", async () => {
    const environment = createEnvironment({
      storeStatus: "inactive",
      placeActive: false,
    });
    const detailsResponse = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods"),
      environment.env,
      "/stores/smille-foods",
      { id: "client-1", role: "CLIENT" },
      respond,
    );
    const catalogResponse = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/catalog"),
      environment.env,
      "/stores/smille-foods/catalog",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(detailsResponse?.status).toBe(200);
    expect(await json(detailsResponse!)).toMatchObject({ status: "inactive" });
    expect(catalogResponse?.status).toBe(200);
    expect(
      environment.queries
        .filter((query) => query.includes('FROM "Store" s'))
        .every((query) => !query.includes(`AND s."status"='active'`)),
    ).toBe(true);
  });

  it("uses valid SQL for fixed-value product promotions in the catalog", async () => {
    const environment = createEnvironment();
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/smille-foods/catalog"),
      environment.env,
      "/stores/smille-foods/catalog",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(200);
    const productsQuery = environment.queries.find((query) =>
      query.includes('FROM "StoreProduct" p'),
    );
    expect(productsQuery).toContain('MAX(p."priceCents"-m."discountValue",0)');
  });

  it("keeps payment options unavailable for inactive stores", async () => {
    const environment = createEnvironment({
      storeStatus: "inactive",
      placeActive: false,
    });
    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/stores/smille-foods/payment-options",
      ),
      environment.env,
      "/stores/smille-foods/payment-options",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(404);
  });

  it("finds a public store by its associated place ID", async () => {
    const environment = createEnvironment();
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/stores/place-1"),
      environment.env,
      "/stores/place-1",
      { id: "client-1", role: "CLIENT" },
      respond,
    );

    expect(response?.status).toBe(200);
    expect(environment.bindings[0]).toMatchObject({
      values: ["place-1", "place-1", "place-1"],
    });
    expect(environment.queries[0]).toContain('s."placeId"=?');
  });

  it("does not expose a store to a provider without an owner assignment", async () => {
    const environment = createStoreAdminEnvironment();
    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/products",
      ),
      environment.env,
      "/provider/stores/store-1/products",
      { id: "provider-1", role: "PROVIDER" },
      respond,
    );

    expect(response?.status).toBe(404);
    expect(environment.statements).toHaveLength(0);
  });

  it("creates a product and its variants only for the assigned store owner", async () => {
    const environment = createStoreAdminEnvironment({
      managedStore: {
        id: "store-1",
        placeId: "place-1",
        slug: "smille-foods",
        name: "Smille Foods",
        status: "active",
        deliveryEnabled: 1,
        deliveryFeeCents: 500,
      },
    });
    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/products",
        {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({
            name: "Moletom",
            description: "Moletom unissex",
            priceCents: 8990,
            stockQuantity: 10,
            trackInventory: true,
            variants: [
              { name: "P", priceCents: 8990, stockQuantity: 2 },
              { name: "M", priceCents: 8990, stockQuantity: 4 },
            ],
          }),
        },
      ),
      environment.env,
      "/provider/stores/store-1/products",
      { id: "provider-1", role: "PROVIDER" },
      respond,
    );

    expect(response?.status).toBe(201);
    expect(await json(response!)).toMatchObject({
      name: "Moletom",
      priceCents: 8990,
      stockQuantity: 10,
      trackInventory: true,
      variants: [{ name: "P" }, { name: "M" }],
    });
    expect(environment.statements).toHaveLength(3);
  });

  it("lets the assigned provider advance an order through allowed statuses", async () => {
    const environment = createStoreAdminEnvironment({
      managedStore: {
        id: "store-1",
        placeId: "place-1",
        slug: "smille-foods",
        name: "Smille Foods",
        status: "active",
        deliveryEnabled: 1,
        deliveryFeeCents: 500,
      },
      orderStatus: "PENDING",
    });
    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/orders/order-1",
        {
          method: "PATCH",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ status: "ACCEPTED" }),
        },
      ),
      environment.env,
      "/provider/stores/store-1/orders/order-1",
      { id: "provider-1", role: "PROVIDER" },
      respond,
      async (userId, notification) => {
        expect(userId).toBe("client-1");
        expect(notification).toMatchObject({
          type: "STORE_ORDER_STATUS",
          serviceId: "order-1",
          extraData: { status: "ACCEPTED" },
        });
      },
    );

    expect(response?.status).toBe(200);
    expect(await json(response!)).toEqual({
      id: "order-1",
      status: "ACCEPTED",
    });
    expect(environment.statements).toHaveLength(1);
  });

  it("lets the store confirm direct payment after completing an order", async () => {
    const environment = createStoreAdminEnvironment({
      managedStore: {
        id: "store-1",
        placeId: "place-1",
        slug: "smille-foods",
        name: "Smille Foods",
        status: "active",
        deliveryEnabled: 1,
        deliveryFeeCents: 500,
      },
      orderStatus: "COMPLETED",
      orderPaymentMethod: "CASH_ON_DELIVERY",
      orderPaymentStatus: "UNPAID",
    });
    const notifications: string[] = [];
    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/orders/order-1/payment",
        { method: "PATCH" },
      ),
      environment.env,
      "/provider/stores/store-1/orders/order-1/payment",
      { id: "provider-1", role: "PROVIDER" },
      respond,
      async (userId, notification) => {
        expect(userId).toBe("client-1");
        notifications.push(notification.type);
      },
    );

    expect(response?.status).toBe(200);
    expect(await json(response!)).toEqual({
      id: "order-1",
      paymentStatus: "PAID",
    });
    expect(environment.statements).toHaveLength(1);
    expect(notifications).toEqual(["STORE_ORDER_PAYMENT"]);
  });

  it("does not let the store mark Pix or unfinished orders as directly paid", async () => {
    const environment = createStoreAdminEnvironment({
      managedStore: {
        id: "store-1",
        placeId: "place-1",
        slug: "smille-foods",
        name: "Smille Foods",
        status: "active",
        deliveryEnabled: 1,
        deliveryFeeCents: 500,
      },
      orderStatus: "COMPLETED",
      orderPaymentMethod: "PIX",
      orderPaymentStatus: "PENDING",
    });
    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/orders/order-1/payment",
        { method: "PATCH" },
      ),
      environment.env,
      "/provider/stores/store-1/orders/order-1/payment",
      { id: "provider-1", role: "PROVIDER" },
      respond,
    );

    expect(response?.status).toBe(409);
    expect(environment.statements).toHaveLength(0);
  });

  it("does not let the store manually confirm a Point card payment", async () => {
    const environment = createStoreAdminEnvironment({
      managedStore: {
        id: "store-1",
        placeId: "place-1",
        slug: "smille-foods",
        name: "Smille Foods",
        status: "active",
        deliveryEnabled: 1,
        deliveryFeeCents: 500,
      },
      orderStatus: "COMPLETED",
      orderPaymentMethod: "CARD_ON_DELIVERY",
      orderPaymentStatus: "UNPAID",
    });
    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/orders/order-1/payment",
        { method: "PATCH" },
      ),
      environment.env,
      "/provider/stores/store-1/orders/order-1/payment",
      { id: "provider-1", role: "PROVIDER" },
      respond,
    );

    expect(response?.status).toBe(409);
    expect(environment.statements).toHaveLength(0);
  });

  it("does not let the store accept an unpaid Pix order", async () => {
    const environment = createStoreAdminEnvironment({
      managedStore: {
        id: "store-1",
        placeId: "place-1",
        slug: "smille-foods",
        name: "Smille Foods",
        status: "active",
        deliveryEnabled: 1,
        deliveryFeeCents: 500,
      },
      orderStatus: "PENDING",
      orderPaymentMethod: "PIX",
      orderPaymentStatus: "PENDING",
    });
    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/orders/order-1",
        {
          method: "PATCH",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ status: "ACCEPTED" }),
        },
      ),
      environment.env,
      "/provider/stores/store-1/orders/order-1",
      { id: "provider-1", role: "PROVIDER" },
      respond,
    );

    expect(response?.status).toBe(409);
    expect(environment.statements).toHaveLength(0);
  });

  it("does not let the store cancel a paid order before refunding it", async () => {
    const environment = createStoreAdminEnvironment({
      managedStore: {
        id: "store-1",
        placeId: "place-1",
        slug: "smille-foods",
        name: "Smille Foods",
        status: "active",
        deliveryEnabled: 1,
        deliveryFeeCents: 500,
      },
      orderStatus: "PENDING",
      orderPaymentMethod: "PIX",
      orderPaymentStatus: "PAID",
    });
    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/orders/order-1",
        {
          method: "PATCH",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ status: "CANCELLED" }),
        },
      ),
      environment.env,
      "/provider/stores/store-1/orders/order-1",
      { id: "provider-1", role: "PROVIDER" },
      respond,
    );

    expect(response?.status).toBe(409);
    expect(environment.statements).toHaveLength(0);
  });

  it("rejects invalid seller order status transitions", async () => {
    const environment = createStoreAdminEnvironment({
      managedStore: {
        id: "store-1",
        placeId: "place-1",
        slug: "smille-foods",
        name: "Smille Foods",
        status: "active",
        deliveryEnabled: 1,
        deliveryFeeCents: 500,
      },
      orderStatus: "PENDING",
    });
    const response = await handleStorefrontRequest(
      new Request(
        "https://api.example/api/v1/provider/stores/store-1/orders/order-1",
        {
          method: "PATCH",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ status: "COMPLETED" }),
        },
      ),
      environment.env,
      "/provider/stores/store-1/orders/order-1",
      { id: "provider-1", role: "PROVIDER" },
      respond,
    );

    expect(response?.status).toBe(409);
    expect(environment.statements).toHaveLength(0);
  });

  it("returns the updated seller store with its metadata intact", async () => {
    const managedStore = {
      id: "store-1",
      placeId: "place-1",
      slug: "smille-foods",
      type: "food",
      name: "Smille Foods",
      status: "active",
      description: "Comida caseira",
      whatsapp: "9999999999",
      deliveryEnabled: 1,
      deliveryFeeCents: 500,
      address: "Centro",
      city: "Imperatriz",
      state: "MA",
      website: null,
      instagram: null,
      facebook: null,
    };
    const environment = createStoreAdminEnvironment({ managedStore });
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/provider/stores/store-1", {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          name: "Smille Foods Centro",
          whatsapp: "+5599999999999",
          deliveryEnabled: true,
          deliveryFeeCents: 700,
          website: "https://smille.example",
          instagram: "https://instagram.com/smille",
          facebook: "https://facebook.com/smille",
        }),
      }),
      environment.env,
      "/provider/stores/store-1",
      { id: "provider-1", role: "PROVIDER" },
      respond,
    );

    expect(response?.status).toBe(200);
    const result = await json(response!);
    expect(result).toMatchObject({
      id: "store-1",
      slug: "smille-foods",
      type: "food",
      status: "active",
      name: "Smille Foods Centro",
      address: "Centro",
      deliveryEnabled: true,
      deliveryFeeCents: 700,
    });
    expect(environment.statements).toHaveLength(2);
    expect(environment.statements[1]?.sql).toMatch(
      /"whatsapp"[\s\S]*"website"/,
    );
  });

  it("rejects enabling fixed-fee delivery without a positive fee", async () => {
    const environment = createStoreAdminEnvironment({
      managedStore: {
        id: "store-1",
        placeId: "place-1",
        slug: "smille-foods",
        type: "food",
        name: "Smille Foods",
        status: "active",
        description: "Comida caseira",
        whatsapp: "9999999999",
        deliveryEnabled: 0,
        deliveryFeeCents: 0,
        deliveryFeeMode: "FIXED",
        deliveryFreeDistanceMeters: 0,
        website: null,
        instagram: null,
        facebook: null,
      },
    });
    const response = await handleStorefrontRequest(
      new Request("https://api.example/api/v1/provider/stores/store-1", {
        method: "PATCH",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({
          name: "Smille Foods",
          whatsapp: "9999999999",
          deliveryEnabled: true,
          deliveryFeeCents: 0,
          deliveryFeeMode: "FIXED",
          deliveryFreeDistanceMeters: 0,
        }),
      }),
      environment.env,
      "/provider/stores/store-1",
      { id: "provider-1", role: "PROVIDER" },
      respond,
    );

    expect(response?.status).toBe(400);
    expect(environment.statements).toHaveLength(0);
  });
});
