import type { D1Database, R2Bucket } from "@cloudflare/workers-types";
import { handleStoreManagementRequest } from "./storeManagementWorker";
import { handleStoreAppointmentsRequest } from "./storeAppointmentsWorker";
import { handleStoreMerchantInsightsRequest } from "./storeMerchantInsightsWorker";
import {
  calculateStoreDeliveryFee,
  type StoreDeliveryFeeMode,
} from "./storeDeliveryPricing";
import {
  canCustomerCancelStoreOrder,
  handleCustomerStoreOrderCancellation,
  handleStoreMercadoPagoManagementRequest,
  handleStoreOrderPaymentRequest,
} from "./storeMercadoPagoWorker";
import {
  handleStoreMercadoPagoPointManagementRequest,
  handleStoreOrderPointPaymentRequest,
  handleStoreStandalonePointChargeRequest,
} from "./storeMercadoPagoPointWorker";

type StorefrontEnvironment = {
  DB: D1Database;
  ASSETS_BUCKET?: R2Bucket;
  JWT_SECRET?: string;
  MAPBOX_ACCESS_TOKEN?: string;
  MERCADOPAGO_CLIENT_ID?: string;
  MERCADOPAGO_CLIENT_SECRET?: string;
  MERCADOPAGO_REDIRECT_URI?: string;
  MERCADOPAGO_ENCRYPTION_KEY?: string;
  MERCADOPAGO_ONLINE_WEBHOOK_SECRET?: string;
  MERCADOPAGO_ONLINE_WEBHOOK_URL?: string;
  MERCADOPAGO_POINT_CLIENT_ID?: string;
  MERCADOPAGO_POINT_CLIENT_SECRET?: string;
  MERCADOPAGO_POINT_REDIRECT_URI?: string;
  MERCADOPAGO_POINT_WEBHOOK_SECRET?: string;
  MERCADOPAGO_POINT_ENVIRONMENT?: string;
};

type DishIllustration = {
  imageUrl: string;
  title: string;
  artist: string;
  license: string;
  licenseUrl: string;
  sourceUrl: string;
};

type CommonsMetadataValue = { value?: string };
type CommonsImageInfo = {
  url?: string;
  thumburl?: string;
  descriptionurl?: string;
  mime?: string;
  extmetadata?: Record<string, CommonsMetadataValue | undefined>;
};

type CommonsSearchResponse = {
  query?: {
    pages?: Record<string, { title?: string; imageinfo?: CommonsImageInfo[] }>;
  };
};

const genericIllustrationSearchTerms = new Map([
  ["destaque", "food"],
  ["destaques", "food"],
  ["featured", "food"],
  ["highlights", "food"],
  ["geral", "food"],
  ["outro", "food"],
  ["outros", "food"],
  ["comida", "food"],
  ["comidas", "food"],
  ["alimento", "food"],
  ["alimentos", "food"],
  ["bebida", "beverage"],
  ["bebidas", "beverage"],
]);

type StorefrontUser = {
  id: string;
  role: string;
};

type StoreCartDocument = {
  storeKey: string;
  storeSlug: string;
  storeName: string;
  storePhone: string | null;
  lines: Array<{
    product: Record<string, unknown>;
    selectedOptions: Array<Record<string, unknown>>;
    quantity: number;
    note: string;
  }>;
};

type StorefrontJson = (body: unknown, status?: number) => Response;
type StorefrontNotification = {
  type: string;
  title: string;
  body: string;
  serviceId: string;
  dedupeKey: string;
  metadata: Record<string, unknown>;
  extraData: Record<string, string>;
};
type StorefrontNotificationHandler = (
  userId: string,
  notification: StorefrontNotification,
) => Promise<void>;

type StoreRow = {
  id: string;
  slug: string;
  type: string;
  status: string;
  name: string;
  description: string | null;
  whatsapp: string | null;
  deliveryEnabled: number | boolean;
  deliveryFeeCents: number;
  deliveryFeeMode: StoreDeliveryFeeMode;
  deliveryFreeDistanceMeters: number;
  openingHours: string | null;
  openNow: boolean | number | null;
  bookingEnabled: number | boolean;
  brandColor: string;
  logoImage: string | null;
  heroImage: string | null;
  coverImage: string | null;
  ratingAvg: number | null;
  ratingCount: number;
  lat: number | null;
  lng: number | null;
  address: string;
  neighborhood: string | null;
  city: string;
  state: string;
  phone: string | null;
  website: string | null;
  instagram: string | null;
  facebook: string | null;
  placeWhatsapp: string | null;
};

type CategoryRow = {
  id: string;
  storeId: string;
  name: string;
  slug: string;
  order: number;
  imageUrl: string | null;
  imageCredit: string | null;
  imageLicense: string | null;
  imageLicenseUrl: string | null;
  imageSourceUrl: string | null;
};

type ProductRow = {
  id: string;
  name: string;
  description: string | null;
  priceCents: number;
  compareAtPriceCents: number | null;
  promotionId: string | null;
  promotionName: string | null;
  promotionEndsAt: string | null;
  imageUrl: string | null;
  featured: number | boolean;
  categoryId: string | null;
  category: string | null;
  ratingAvg: number | null;
  ratingCount: number;
};

type ExplorePlaceRow = {
  id: string;
  name: string;
  description: string | null;
  address: string;
  neighborhood: string | null;
  city: string;
  state: string;
  lat: number | null;
  lng: number | null;
  category: string | null;
  categoryName: string | null;
  active: number | boolean;
  phone: string | null;
  website: string | null;
  whatsapp: string | null;
  imageUrl: string | null;
  totalScore: number | null;
  reviewsCount: number | null;
  storeStatus: string | null;
  storeDescription: string | null;
  brandColor: string | null;
  logoImage: string | null;
  heroImage: string | null;
  coverImage: string | null;
  deliveryEnabled: number | boolean | null;
  bookingEnabled: number | boolean | null;
};

const explorePlaceColumnsByDatabase = new WeakMap<D1Database, Set<string>>();
const exploreStoreColumnsByDatabase = new WeakMap<D1Database, Set<string>>();

async function getExploreTableColumns(
  database: D1Database,
  table: "ImportedPlace" | "Store",
): Promise<Set<string>> {
  const cache =
    table === "ImportedPlace"
      ? explorePlaceColumnsByDatabase
      : exploreStoreColumnsByDatabase;
  const cachedColumns = cache.get(database);
  if (cachedColumns) return cachedColumns;

  const { results = [] } = await database
    .prepare(`PRAGMA table_info("${table}")`)
    .all<{ name: string }>();
  const columns = new Set(results.map(({ name }) => name));
  cache.set(database, columns);
  return columns;
}

type ServiceRow = {
  id: string;
  name: string;
  description: string | null;
  priceCents: number;
  durationMinutes: number;
  professionalId: string | null;
  professionalName: string | null;
  professionalRole: string | null;
  professionalPhotoUrl: string | null;
};

type AvailabilityRow = {
  id: string;
  date: string;
  startTime: string;
  endTime: string;
  status: string;
  professionalId: string | null;
  professionalName: string | null;
  professionalRole: string | null;
  serviceId: string | null;
  serviceName: string | null;
  servicePriceCents: number | null;
};

type OrderLineInput = {
  productId: string;
  quantity: number;
  notes: string | null;
};

type PlatformDeliveryPricing = {
  pricePerKmCents: number;
  maxFeeCents: number;
};

type DeliveryRoute = {
  distanceMeters: number;
  durationSeconds: number;
  destinationLat: number;
  destinationLng: number;
};

class DeliveryQuoteError extends Error {
  constructor(
    message: string,
    readonly status: number,
  ) {
    super(message);
  }
}

const storeSelect = `
  SELECT s."id",s."slug",s."type",
         CASE
           WHEN s."status"='active' AND p."active"=0 THEN 'inactive'
           ELSE s."status"
         END AS "status",
         s."name",s."description",
         s."whatsapp",s."deliveryEnabled",s."deliveryFeeCents",s."bookingEnabled",
         s."brandColor",s."logoImage",
         s."deliveryFeeMode",s."deliveryFreeDistanceMeters",
         p."openingHours",p."openNow",
         COALESCE(NULLIF(TRIM(s."heroImage"),''),NULLIF(TRIM(p."imageUrl"),'')) AS "heroImage",
         COALESCE(NULLIF(TRIM(s."coverImage"),''),NULLIF(TRIM(s."heroImage"),''),NULLIF(TRIM(p."imageUrl"),'')) AS "coverImage",
         p."lat",p."lng",p."address",
         (SELECT ROUND(AVG(r."rating"),1) FROM "StoreReview" r
          WHERE r."storeId"=s."id") AS "ratingAvg",
         (SELECT COUNT(*) FROM "StoreReview" r
          WHERE r."storeId"=s."id") AS "ratingCount",
         p."neighborhood",p."city",p."state",p."phone",p."website",
         NULL AS "instagram",NULL AS "facebook",
         NULL AS "placeWhatsapp"
  FROM "Store" s
  JOIN "ImportedPlace" p ON p."id"=s."placeId"
`;

function jsonResponse(
  json: StorefrontJson,
  body: unknown,
  status = 200,
): Response {
  const response = json(body, status);
  response.headers.set("Cache-Control", "private, no-store");
  return response;
}

function bool(value: number | boolean): boolean {
  return value === true || Number(value) === 1;
}

function parseNumber(params: URLSearchParams, name: string): number | null {
  const values = params.getAll(name);
  if (values.length > 1 || (values.length === 1 && values[0]?.trim() === "")) {
    return Number.NaN;
  }
  if (values.length === 0) return null;
  const value = Number(values[0]);
  return Number.isFinite(value) ? value : Number.NaN;
}

function parseOptionalString(
  params: URLSearchParams,
  name: string,
  maxLength: number,
): string | null | undefined {
  const values = params.getAll(name);
  if (values.length > 1) return undefined;
  const value = values[0]?.trim();
  if (!value) return null;
  return value.length <= maxLength ? value : undefined;
}

function validCoordinatePair(lat: number | null, lng: number | null): boolean {
  return (
    !Number.isNaN(lat) &&
    !Number.isNaN(lng) &&
    ((lat === null && lng === null) ||
      (lat !== null &&
        lng !== null &&
        lat >= -90 &&
        lat <= 90 &&
        lng >= -180 &&
        lng <= 180))
  );
}

function distanceKm(
  lat1: number,
  lng1: number,
  lat2: number,
  lng2: number,
): number {
  const radians = (degrees: number) => (degrees * Math.PI) / 180;
  const latDelta = radians(lat2 - lat1);
  const lngDelta = radians(lng2 - lng1);
  const value =
    Math.sin(latDelta / 2) ** 2 +
    Math.cos(radians(lat1)) *
      Math.cos(radians(lat2)) *
      Math.sin(lngDelta / 2) ** 2;
  return 6371 * 2 * Math.atan2(Math.sqrt(value), Math.sqrt(1 - value));
}

function serializeLocation(store: StoreRow) {
  return {
    lat: store.lat,
    lng: store.lng,
    address: store.address,
    neighborhood: store.neighborhood,
    city: store.city,
    state: store.state,
    phone: store.phone,
    whatsapp: store.whatsapp ?? store.placeWhatsapp,
    website: store.website,
    instagram: store.instagram,
    facebook: store.facebook,
  };
}

function serializeStore(store: StoreRow, categories: CategoryRow[]) {
  return {
    id: store.id,
    slug: store.slug,
    type: store.type,
    status: store.status,
    name: store.name,
    description: store.description,
    heroImage: store.heroImage,
    coverImage: store.coverImage,
    ratingAvg:
      store.ratingCount > 0 && store.ratingAvg !== null
        ? Number(store.ratingAvg)
        : null,
    ratingCount: Number(store.ratingCount ?? 0),
    deliveryEnabled: bool(store.deliveryEnabled),
    deliveryFeeCents: store.deliveryFeeCents,
    deliveryFeeMode: store.deliveryFeeMode,
    deliveryFreeDistanceMeters: store.deliveryFreeDistanceMeters,
    openingHours: store.openingHours,
    openNow: store.openNow == null ? null : bool(store.openNow),
    bookingEnabled: bool(store.bookingEnabled),
    brandColor: store.brandColor,
    logoImage: store.logoImage,
    whatsapp: store.whatsapp ?? store.placeWhatsapp,
    location: serializeLocation(store),
    categories: categories.map((category) => ({
      id: category.id,
      name: category.name,
      slug: category.slug,
      order: category.order,
      active: true,
      imageUrl: category.imageUrl,
      imageCredit: category.imageCredit,
      imageLicense: category.imageLicense,
      imageLicenseUrl: category.imageLicenseUrl,
      imageSourceUrl: category.imageSourceUrl,
    })),
  };
}

function serializeProduct(product: ProductRow) {
  return {
    id: product.id,
    name: product.name,
    description: product.description ?? "",
    priceCents: product.priceCents,
    compareAtPriceCents: product.compareAtPriceCents,
    promotionId: product.promotionId,
    promotionName: product.promotionName,
    promotionEndsAt: product.promotionEndsAt,
    imageUrl: product.imageUrl,
    featured: bool(product.featured),
    active: true,
    categoryId: product.categoryId,
    category: product.category,
    ratingAvg:
      product.ratingCount > 0 && product.ratingAvg !== null
        ? Number(product.ratingAvg)
        : null,
    ratingCount: Number(product.ratingCount ?? 0),
  };
}

function serializeService(service: ServiceRow) {
  return {
    id: service.id,
    name: service.name,
    description: service.description ?? "",
    priceCents: service.priceCents,
    durationMinutes: service.durationMinutes,
    active: true,
    professionalId: service.professionalId,
    professional: service.professionalId
      ? {
          id: service.professionalId,
          name: service.professionalName ?? "",
          role: service.professionalRole ?? "",
          photoUrl: service.professionalPhotoUrl,
        }
      : null,
  };
}

function serializeAvailability(slot: AvailabilityRow) {
  return {
    id: slot.id,
    date: slot.date,
    startTime: slot.startTime,
    endTime: slot.endTime,
    status: slot.status,
    professionalId: slot.professionalId,
    serviceId: slot.serviceId,
    professional: slot.professionalId
      ? {
          id: slot.professionalId,
          name: slot.professionalName ?? "",
          role: slot.professionalRole ?? "",
        }
      : null,
    service: slot.serviceId
      ? {
          id: slot.serviceId,
          name: slot.serviceName ?? "",
          priceCents: slot.servicePriceCents,
        }
      : null,
  };
}

async function findStore(
  env: StorefrontEnvironment,
  slug: string,
  { includeInactive = false }: { includeInactive?: boolean } = {},
): Promise<StoreRow | null> {
  const activeFilter = includeInactive
    ? ""
    : `AND s."status"='active' AND p."active"=1`;
  return env.DB.prepare(
    `${storeSelect}
     WHERE (s."slug"=? OR s."id"=? OR s."placeId"=?)
      ${activeFilter}
     LIMIT 1`,
  )
    .bind(slug, slug, slug)
    .first<StoreRow>();
}

async function getCategories(
  env: StorefrontEnvironment,
  storeIds: string[],
): Promise<CategoryRow[]> {
  if (storeIds.length === 0) return [];
  const placeholders = storeIds.map(() => "?").join(",");
  const result = await env.DB.prepare(
    `SELECT "id","storeId","name","slug","order","imageUrl",
            "imageCredit","imageLicense","imageLicenseUrl","imageSourceUrl"
     FROM "StoreCategory"
     WHERE "active"=1 AND "storeId" IN (${placeholders})
     ORDER BY "storeId","order" ASC,"name" ASC`,
  )
    .bind(...storeIds)
    .all<CategoryRow>();
  return result.results ?? [];
}

async function getProducts(
  env: StorefrontEnvironment,
  storeId: string,
  category?: string | null,
): Promise<ProductRow[]> {
  const categoryFilter = category ? 'AND c."slug"=?' : "";
  const pricingTimestamp = new Date().toISOString();
  const statement = env.DB.prepare(
    `SELECT p."id",p."name",p."description",
            CASE
              WHEN m."id" IS NULL THEN p."priceCents"
              WHEN m."discountType"='PERCENT'
                THEN MAX(p."priceCents"-CAST(p."priceCents"*m."discountValue"/100 AS INTEGER),0)
              ELSE MAX(p."priceCents"-m."discountValue",0)
            END AS "priceCents",
            CASE WHEN m."id" IS NULL THEN NULL ELSE p."priceCents" END
              AS "compareAtPriceCents",
            m."id" AS "promotionId",
            m."name" AS "promotionName",m."endsAt" AS "promotionEndsAt",
            p."imageUrl",
            p."featured",p."categoryId",c."name" AS "category",
            (SELECT ROUND(AVG(r."rating"),1) FROM "StoreProductReview" r
             WHERE r."productId"=p."id") AS "ratingAvg",
            (SELECT COUNT(*) FROM "StoreProductReview" r
             WHERE r."productId"=p."id") AS "ratingCount"
     FROM "StoreProduct" p
     LEFT JOIN "StorePromotion" m ON m."id"=(
       SELECT active."id" FROM "StorePromotion" active
       WHERE active."productId"=p."id" AND active."active"=1
         AND active."deletedAt" IS NULL
         AND active."startsAt"<=? AND active."endsAt">?
       ORDER BY active."startsAt" DESC LIMIT 1
     )
     LEFT JOIN "StoreCategory" c
       ON c."id"=p."categoryId" AND c."active"=1
     WHERE p."storeId"=? AND p."active"=1 ${categoryFilter}
     ORDER BY p."featured" DESC,p."name" ASC`,
  );
  const result = category
    ? await statement
        .bind(pricingTimestamp, pricingTimestamp, storeId, category)
        .all<ProductRow>()
    : await statement
        .bind(pricingTimestamp, pricingTimestamp, storeId)
        .all<ProductRow>();
  return result.results ?? [];
}

async function getClientFavorites(
  env: StorefrontEnvironment,
  user: StorefrontUser,
  json: StorefrontJson,
): Promise<Response> {
  if (user.role !== "CLIENT") {
    return jsonResponse(
      json,
      { error: "Apenas clientes podem consultar favoritos." },
      403,
    );
  }

  const storesResult = await env.DB.prepare(
    `${storeSelect}
     JOIN "ClientFavoriteStore" f ON f."storeId"=s."id"
     WHERE f."userId"=? AND s."status"='active' AND p."active"=1
     ORDER BY f."createdAt" DESC`,
  )
    .bind(user.id)
    .all<StoreRow>();
  const stores = storesResult.results ?? [];
  const categories = await getCategories(
    env,
    stores.map((store) => store.id),
  );
  const categoriesByStore = new Map<string, CategoryRow[]>();
  for (const category of categories) {
    const items = categoriesByStore.get(category.storeId) ?? [];
    items.push(category);
    categoriesByStore.set(category.storeId, items);
  }

  const pricingTimestamp = new Date().toISOString();
  const productsResult = await env.DB.prepare(
    `SELECT p."id",p."name",p."description",
            CASE
              WHEN m."id" IS NULL THEN p."priceCents"
              WHEN m."discountType"='PERCENT'
                THEN MAX(p."priceCents"-CAST(p."priceCents"*m."discountValue"/100 AS INTEGER),0)
              ELSE MAX(p."priceCents"-m."discountValue",0)
            END AS "priceCents",
            CASE WHEN m."id" IS NULL THEN NULL ELSE p."priceCents" END
              AS "compareAtPriceCents",
            m."name" AS "promotionName",m."endsAt" AS "promotionEndsAt",
            p."imageUrl",
            p."featured",p."categoryId",c."name" AS "category",
            (SELECT ROUND(AVG(r."rating"),1) FROM "StoreProductReview" r
             WHERE r."productId"=p."id") AS "ratingAvg",
            (SELECT COUNT(*) FROM "StoreProductReview" r
             WHERE r."productId"=p."id") AS "ratingCount",
            s."id" AS "storeId",s."slug" AS "storeSlug",
            s."type" AS "storeType",s."name" AS "storeName",
            s."heroImage" AS "storeHeroImage",s."coverImage" AS "storeCoverImage"
     FROM "ClientFavoriteProduct" f
     JOIN "StoreProduct" p ON p."id"=f."productId"
     JOIN "Store" s ON s."id"=p."storeId" AND s."status"='active'
     JOIN "ImportedPlace" place ON place."id"=s."placeId" AND place."active"=1
     LEFT JOIN "StorePromotion" m ON m."id"=(
       SELECT active."id" FROM "StorePromotion" active
       WHERE active."productId"=p."id" AND active."active"=1
         AND active."deletedAt" IS NULL
         AND active."startsAt"<=? AND active."endsAt">?
       ORDER BY active."startsAt" DESC LIMIT 1
     )
     LEFT JOIN "StoreCategory" c
       ON c."id"=p."categoryId" AND c."active"=1
     WHERE f."userId"=? AND p."active"=1
     ORDER BY f."createdAt" DESC`,
  )
    .bind(pricingTimestamp, pricingTimestamp, user.id)
    .all<
      ProductRow & {
        storeId: string;
        storeSlug: string;
        storeType: string;
        storeName: string;
        storeHeroImage: string | null;
        storeCoverImage: string | null;
      }
    >();

  return jsonResponse(json, {
    stores: stores.map((store) =>
      serializeStore(store, categoriesByStore.get(store.id) ?? []),
    ),
    products: (productsResult.results ?? []).map((product) => ({
      product: serializeProduct(product),
      store: {
        id: product.storeId,
        slug: product.storeSlug,
        type: product.storeType,
        name: product.storeName,
        heroImage: product.storeHeroImage,
        coverImage: product.storeCoverImage,
      },
    })),
  });
}

async function setClientFavorite(
  env: StorefrontEnvironment,
  user: StorefrontUser,
  kind: "stores" | "products",
  id: string,
  favorite: boolean,
  json: StorefrontJson,
): Promise<Response> {
  if (user.role !== "CLIENT") {
    return jsonResponse(
      json,
      { error: "Apenas clientes podem atualizar favoritos." },
      403,
    );
  }
  if (!id || id.length > 200) {
    return jsonResponse(json, { error: "Identificador inválido." }, 400);
  }

  if (favorite) {
    const target =
      kind === "stores"
        ? await env.DB.prepare(
            `SELECT s."id" FROM "Store" s
           JOIN "ImportedPlace" p ON p."id"=s."placeId"
           WHERE s."id"=? AND s."status"='active' AND p."active"=1
           LIMIT 1`,
          )
            .bind(id)
            .first<{ id: string }>()
        : await env.DB.prepare(
            `SELECT p."id" FROM "StoreProduct" p
           JOIN "Store" s ON s."id"=p."storeId" AND s."status"='active'
           JOIN "ImportedPlace" place ON place."id"=s."placeId" AND place."active"=1
           WHERE p."id"=? AND p."active"=1
           LIMIT 1`,
          )
            .bind(id)
            .first<{ id: string }>();
    if (!target) {
      return jsonResponse(
        json,
        {
          error:
            kind === "stores"
              ? "Loja não encontrada."
              : "Produto não encontrado.",
        },
        404,
      );
    }

    const table =
      kind === "stores" ? "ClientFavoriteStore" : "ClientFavoriteProduct";
    const column = kind === "stores" ? "storeId" : "productId";
    await env.DB.prepare(
      `INSERT OR IGNORE INTO "${table}" ("userId","${column}") VALUES (?,?)`,
    )
      .bind(user.id, id)
      .run();
    return jsonResponse(json, { id, kind: kind.slice(0, -1), favorited: true });
  }

  const table =
    kind === "stores" ? "ClientFavoriteStore" : "ClientFavoriteProduct";
  const column = kind === "stores" ? "storeId" : "productId";
  await env.DB.prepare(
    `DELETE FROM "${table}" WHERE "userId"=? AND "${column}"=?`,
  )
    .bind(user.id, id)
    .run();
  return jsonResponse(json, { id, kind: kind.slice(0, -1), favorited: false });
}

async function getServices(
  env: StorefrontEnvironment,
  storeId: string,
  category?: string | null,
): Promise<ServiceRow[]> {
  const categoryFilter = category ? 'AND lower(s."name") LIKE lower(?)' : "";
  const statement = env.DB.prepare(
    `SELECT s."id",s."name",s."description",s."priceCents",
            s."durationMinutes",s."professionalId",
            p."name" AS "professionalName",p."role" AS "professionalRole",
            p."photoUrl" AS "professionalPhotoUrl"
     FROM "StoreService" s
     LEFT JOIN "StoreProfessional" p
       ON p."id"=s."professionalId" AND p."active"=1
     WHERE s."storeId"=? AND s."active"=1 ${categoryFilter}
     ORDER BY s."name" ASC`,
  );
  const result = category
    ? await statement.bind(storeId, `%${category}%`).all<ServiceRow>()
    : await statement.bind(storeId).all<ServiceRow>();
  return result.results ?? [];
}

async function getAvailability(
  env: StorefrontEnvironment,
  storeId: string,
  date?: string,
): Promise<AvailabilityRow[]> {
  const dateFilter = date ? 'AND substr(a."date",1,10)=?' : "";
  const statement = env.DB.prepare(
    `SELECT a."id",a."date",a."startTime",a."endTime",a."status",
            a."professionalId",p."name" AS "professionalName",
            p."role" AS "professionalRole",a."serviceId",
            s."name" AS "serviceName",s."priceCents" AS "servicePriceCents"
     FROM "StoreAvailabilitySlot" a
     LEFT JOIN "StoreProfessional" p
       ON p."id"=a."professionalId" AND p."active"=1
     LEFT JOIN "StoreService" s
       ON s."id"=a."serviceId" AND s."active"=1
     WHERE a."storeId"=? AND a."status"='AVAILABLE' ${dateFilter}
     ORDER BY a."date" ASC,a."startTime" ASC
     LIMIT 60`,
  );
  const result = date
    ? await statement.bind(storeId, date).all<AvailabilityRow>()
    : await statement.bind(storeId).all<AvailabilityRow>();
  return result.results ?? [];
}

function decodedPathPart(value: string): string | null {
  try {
    return decodeURIComponent(value);
  } catch {
    return null;
  }
}

function escapeLike(value: string): string {
  return value.replace(/[!%_]/g, "!$&");
}

const exploreCategories: Record<string, string[]> = {
  pharmacy: ["pharmacy", "drugstore"],
  market: ["grocery", "supermarket", "convenience", "market"],
  food: [
    "restaurant",
    "fast_food",
    "burger",
    "pizza",
    "cafe",
    "bakery",
    "ice_cream",
    "pub_&_bar",
    "food_court",
    "acai",
    "espetinho",
  ],
  beauty: [
    "beauty",
    "beauty salon",
    "beauty_salon",
    "barber",
    "barbershop",
    "barber shop",
    "barber_shop",
    "hair care",
    "hair_care",
    "hair salon",
    "hair_salon",
    "nail salon",
    "nail_salon",
    "spa",
    "esthetician",
    "esthetics",
    "barbearia",
    "salão de beleza",
    "salao de beleza",
    "estética",
    "estetica",
    "beleza e estética",
    "beleza e estetica",
  ],
  pet: ["pet_store", "pet_shop", "veterinary", "veterinary_care"],
  health: [
    "pharmacy",
    "hospital",
    "clinic",
    "doctor",
    "dentist",
    "health",
    "physiotherapist",
  ],
  retail: [
    "store",
    "clothing_store",
    "shopping_mall",
    "department_store",
    "electronics_store",
  ],
  fuel: ["fuel", "gas_station"],
};

async function searchExplorePlaces(
  request: Request,
  env: StorefrontEnvironment,
  json: StorefrontJson,
): Promise<Response> {
  const params = new URL(request.url).searchParams;
  const type = parseOptionalString(params, "type", 120);
  const lat = parseNumber(params, "lat");
  const lng = parseNumber(params, "lng");
  const limit = parseNumber(params, "limit") ?? 50;
  const offset = parseNumber(params, "offset") ?? 0;
  if (
    type === undefined ||
    !validCoordinatePair(lat, lng) ||
    Number.isNaN(limit) ||
    !Number.isInteger(limit) ||
    limit < 1 ||
    limit > 50 ||
    Number.isNaN(offset) ||
    !Number.isInteger(offset) ||
    offset < 0 ||
    offset > 100_000 ||
    (type !== null && !exploreCategories[type.toLowerCase()])
  ) {
    return jsonResponse(
      json,
      { error: "Parâmetros inválidos para explorar locais." },
      400,
    );
  }
  if (lat === null || lng === null) {
    return jsonResponse(json, {
      places: [],
      hasMore: false,
      nextOffset: offset,
    });
  }

  const [placeColumns, storeColumns] = await Promise.all([
    getExploreTableColumns(env.DB, "ImportedPlace"),
    getExploreTableColumns(env.DB, "Store"),
  ]);
  const categoryColumns = [
    "category",
    ...(placeColumns.has("categoryName") ? ["categoryName"] : []),
  ];
  const categories = type ? exploreCategories[type.toLowerCase()]! : null;
  const categoryFilter = categories
    ? `AND (${categoryColumns
        .map(
          (column) =>
            `lower(COALESCE(p."${column}",'')) IN (${categories.map(() => "?").join(",")})`,
        )
        .join(" OR ")})`
    : "";
  const optionalPlaceColumn = (column: string) =>
    placeColumns.has(column) ? `p."${column}"` : `NULL AS "${column}"`;
  const optionalStoreColumn = (column: string) =>
    storeColumns.has(column) ? `s."${column}"` : `NULL AS "${column}"`;
  const radiusKm = 20;
  const latitudeDelta = radiusKm / 110.574;
  const minLatitude = Math.max(-90, lat - latitudeDelta);
  const maxLatitude = Math.min(90, lat + latitudeDelta);
  const cosineLatitude = Math.abs(Math.cos((lat * Math.PI) / 180));
  const longitudeDelta =
    cosineLatitude < 1e-12
      ? 180
      : Math.min(180, radiusKm / (110.574 * cosineLatitude));
  let longitudeFilter = "";
  const longitudeBindings: number[] = [];
  if (longitudeDelta < 180) {
    const minLongitude = lng - longitudeDelta;
    const maxLongitude = lng + longitudeDelta;
    if (minLongitude < -180) {
      longitudeFilter = `AND (p."lng">=? OR p."lng"<=?)`;
      longitudeBindings.push(minLongitude + 360, maxLongitude);
    } else if (maxLongitude > 180) {
      longitudeFilter = `AND (p."lng">=? OR p."lng"<=?)`;
      longitudeBindings.push(minLongitude, maxLongitude - 360);
    } else {
      longitudeFilter = `AND p."lng" BETWEEN ? AND ?`;
      longitudeBindings.push(minLongitude, maxLongitude);
    }
  }
  const bindings: (string | number)[] = [
    ...(categories ? categoryColumns.flatMap(() => categories) : []),
    minLatitude,
    maxLatitude,
    ...longitudeBindings,
  ];
  const result = await env.DB.prepare(
    `SELECT p."id",p."name",${optionalPlaceColumn("description")},p."address",p."neighborhood",
            p."city",p."state",p."lat",p."lng",p."category",
            ${optionalPlaceColumn("categoryName")},p."active",p."phone",p."website",
            p."whatsapp",${optionalPlaceColumn("imageUrl")},
            ${optionalPlaceColumn("totalScore")},${optionalPlaceColumn("reviewsCount")},
            s."status" AS "storeStatus",
            s."description" AS "storeDescription",
            ${optionalStoreColumn("brandColor")},${optionalStoreColumn("logoImage")},
            s."heroImage",s."coverImage",
            s."deliveryEnabled",s."bookingEnabled"
     FROM "ImportedPlace" p
     LEFT JOIN "Store" s ON s."placeId"=p."id"
     WHERE 1=1 ${categoryFilter}
       AND p."lat" BETWEEN ? AND ?
       ${longitudeFilter}
     ORDER BY lower(p."name"),p."id"`,
  )
    .bind(...bindings)
    .all<ExplorePlaceRow>();
  const nearbyPlaces = (result.results ?? [])
    .flatMap((place) => {
      if (place.lat === null || place.lng === null) return [];
      const distance = distanceKm(lat, lng, place.lat, place.lng);
      return distance <= radiusKm ? [{ place, distance }] : [];
    })
    .sort(
      (left, right) =>
        left.distance - right.distance ||
        left.place.name.localeCompare(right.place.name) ||
        left.place.id.localeCompare(right.place.id),
    );
  const page = nearbyPlaces.slice(offset, offset + limit + 1);
  const hasMore = page.length > limit;
  const places = page.slice(0, limit).map(({ place, distance }) => ({
    id: place.id,
    slug: place.id,
    type: place.category ?? "generic",
    status:
      place.active && place.storeStatus === "active" ? "active" : "inactive",
    name: place.name,
    description: place.storeDescription ?? place.description,
    brandColor: place.brandColor ?? "#4B67CA",
    logoImage: place.logoImage,
    heroImage: place.heroImage ?? place.imageUrl,
    coverImage: place.coverImage,
    ratingAvg: place.totalScore,
    ratingCount: Number(place.reviewsCount ?? 0),
    categoryName: place.categoryName,
    deliveryEnabled: bool(place.deliveryEnabled ?? false),
    bookingEnabled: bool(place.bookingEnabled ?? false),
    location: {
      lat: place.lat,
      lng: place.lng,
      address: place.address,
      neighborhood: place.neighborhood,
      city: place.city,
      state: place.state,
      phone: place.phone,
      whatsapp: place.whatsapp,
      website: place.website,
    },
    distanceKm: Number(distance.toFixed(3)),
  }));
  return jsonResponse(json, {
    places,
    hasMore,
    nextOffset: offset + places.length,
  });
}

async function searchStores(
  request: Request,
  env: StorefrontEnvironment,
  json: StorefrontJson,
): Promise<Response> {
  const params = new URL(request.url).searchParams;
  const query = parseOptionalString(params, "q", 120);
  const type = parseOptionalString(params, "type", 120);
  const lat = parseNumber(params, "lat");
  const lng = parseNumber(params, "lng");
  const radiusKm = parseNumber(params, "radiusKm") ?? 30;
  const limit = parseNumber(params, "limit") ?? 20;
  if (
    query === undefined ||
    type === undefined ||
    !validCoordinatePair(lat, lng) ||
    Number.isNaN(radiusKm) ||
    radiusKm <= 0 ||
    radiusKm > 100 ||
    Number.isNaN(limit) ||
    !Number.isInteger(limit) ||
    limit < 1 ||
    limit > 50
  ) {
    return jsonResponse(
      json,
      { error: "Parâmetros inválidos para busca de lojas" },
      400,
    );
  }

  const filters = ['s."status"=?', 'p."active"=1'];
  const values: (string | number)[] = ["active"];
  const normalizedType = type?.toLowerCase();
  if (normalizedType === "food" || normalizedType === "restaurant") {
    filters.push('lower(s."type") IN (?,?)');
    values.push("food", "restaurant");
  } else if (normalizedType) {
    filters.push('lower(s."type")=?');
    values.push(normalizedType);
  }
  if (query) {
    const pattern = `%${escapeLike(query)}%`;
    filters.push(
      `(lower(s."name") LIKE lower(?) ESCAPE '!' OR
        lower(coalesce(s."description",'')) LIKE lower(?) ESCAPE '!' OR
        lower(s."slug") LIKE lower(?) ESCAPE '!' OR
        EXISTS (
          SELECT 1 FROM "StoreCategory" c
          WHERE c."storeId"=s."id" AND c."active"=1
            AND lower(c."name") LIKE lower(?) ESCAPE '!'
        ))`,
    );
    values.push(pattern, pattern, pattern, pattern);
  }

  const storesResult = await env.DB.prepare(
    `${storeSelect}
     WHERE ${filters.join(" AND ")}
     ORDER BY s."createdAt" DESC,s."name" ASC
     LIMIT 80`,
  )
    .bind(...values)
    .all<StoreRow>();
  const stores = storesResult.results ?? [];
  const categories = await getCategories(
    env,
    stores.map((store) => store.id),
  );
  const categoriesByStore = new Map<string, CategoryRow[]>();
  for (const category of categories) {
    const items = categoriesByStore.get(category.storeId) ?? [];
    items.push(category);
    categoriesByStore.set(category.storeId, items);
  }

  const rows = stores.map((store) => {
    const distance =
      lat !== null && lng !== null && store.lat !== null && store.lng !== null
        ? distanceKm(lat, lng, store.lat, store.lng)
        : null;
    return {
      ...serializeStore(store, categoriesByStore.get(store.id) ?? []),
      ...(distance === null ? {} : { distanceKm: Number(distance.toFixed(3)) }),
    };
  });
  const nearby =
    lat !== null && lng !== null
      ? rows.filter(
          (store) =>
            store.distanceKm !== undefined && store.distanceKm <= radiusKm,
        )
      : rows;
  nearby.sort(
    (left, right) =>
      (left.distanceKm ?? 0) - (right.distanceKm ?? 0) ||
      left.name.localeCompare(right.name),
  );
  return jsonResponse(json, nearby.slice(0, limit));
}

type StoreProductSearchRow = {
  id: string;
  name: string;
  description: string | null;
  priceCents: number;
  compareAtPriceCents: number | null;
  promotionName: string | null;
  promotionEndsAt: string | null;
  imageUrl: string | null;
  featured: number | boolean;
  categoryId: string | null;
  category: string | null;
  storeId: string;
  storeSlug: string;
  storeType: string;
  storeName: string;
  storeDescription: string | null;
  storeWhatsapp: string | null;
  deliveryEnabled: number | boolean;
  storeLat: number | null;
  storeLng: number | null;
  storeAddress: string;
  storeNeighborhood: string | null;
  storeCity: string;
  storeState: string;
  storePhone: string | null;
};

const searchAccentReplacements = [
  ["Á", "a"],
  ["À", "a"],
  ["Â", "a"],
  ["Ã", "a"],
  ["Ä", "a"],
  ["á", "a"],
  ["à", "a"],
  ["â", "a"],
  ["ã", "a"],
  ["ä", "a"],
  ["É", "e"],
  ["È", "e"],
  ["Ê", "e"],
  ["Ë", "e"],
  ["é", "e"],
  ["è", "e"],
  ["ê", "e"],
  ["ë", "e"],
  ["Í", "i"],
  ["Ì", "i"],
  ["Î", "i"],
  ["Ï", "i"],
  ["í", "i"],
  ["ì", "i"],
  ["î", "i"],
  ["ï", "i"],
  ["Ó", "o"],
  ["Ò", "o"],
  ["Ô", "o"],
  ["Õ", "o"],
  ["Ö", "o"],
  ["ó", "o"],
  ["ò", "o"],
  ["ô", "o"],
  ["õ", "o"],
  ["ö", "o"],
  ["Ú", "u"],
  ["Ù", "u"],
  ["Û", "u"],
  ["Ü", "u"],
  ["ú", "u"],
  ["ù", "u"],
  ["û", "u"],
  ["ü", "u"],
  ["Ç", "c"],
  ["ç", "c"],
] as const;

function normalizedSearchSql(expression: string): string {
  const folded = searchAccentReplacements.reduce(
    (result, [accent, letter]) => `REPLACE(${result},'${accent}','${letter}')`,
    expression,
  );
  return `LOWER(${folded})`;
}

async function searchStoreProducts(
  request: Request,
  env: StorefrontEnvironment,
  json: StorefrontJson,
  storeType: "pharmacy" | "food",
): Promise<Response> {
  const params = new URL(request.url).searchParams;
  const query = parseOptionalString(params, "q", 120);
  const lat = parseNumber(params, "lat");
  const lng = parseNumber(params, "lng");
  const limit = parseNumber(params, "limit") ?? 30;
  const offset = parseNumber(params, "offset") ?? 0;
  const normalizedQuery = query
    ?.normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/\s+/g, " ")
    .trim();

  if (
    query === undefined ||
    normalizedQuery === null ||
    normalizedQuery === undefined ||
    [...normalizedQuery].length < 2 ||
    [...normalizedQuery].length > 120 ||
    lat === null ||
    lng === null ||
    !validCoordinatePair(lat, lng) ||
    Number.isNaN(limit) ||
    !Number.isInteger(limit) ||
    limit < 1 ||
    limit > 50 ||
    Number.isNaN(offset) ||
    !Number.isInteger(offset) ||
    offset < 0 ||
    offset > 10000
  ) {
    return jsonResponse(json, {
      error: `Parâmetros inválidos para busca de ${storeType === "food" ? "pratos" : "medicamentos"}.`,
    }, 400);
  }

  const radiusKm = 20;
  const latitudeDelta = radiusKm / 111;
  const longitudeDelta =
    radiusKm / Math.max(111 * Math.cos((lat * Math.PI) / 180), 0.01);
  const [placeColumns, storeColumns] = await Promise.all([
    getExploreTableColumns(env.DB, "ImportedPlace"),
    getExploreTableColumns(env.DB, "Store"),
  ]);
  const optionalPlaceColumn = (column: string, alias: string) =>
    placeColumns.has(column)
      ? `place."${column}" AS "${alias}"`
      : `NULL AS "${alias}"`;
  const storeDescription = storeColumns.has("description")
    ? 'store."description"'
    : "NULL";
  const pricingTimestamp = new Date().toISOString();
  const productName = normalizedSearchSql('product."name"');
  const productDescription = normalizedSearchSql(
    `COALESCE(product."description",'')`,
  );
  const productCategory = normalizedSearchSql(
    `COALESCE(category."name",'')`,
  );
  const storeName = normalizedSearchSql('store."name"');
  const placeName = normalizedSearchSql('place."name"');
  const productMatches =
    storeType === "food"
      ? [
          `INSTR(${productName},?)>0`,
          `INSTR(${productDescription},?)>0`,
          `INSTR(${productCategory},?)>0`,
        ]
      : [
          `INSTR(${productName},?)>0`,
          `INSTR(${productDescription},?)>0`,
          `INSTR(${storeName},?)>0`,
          `INSTR(${placeName},?)>0`,
        ];
  const storeTypeFilter =
    storeType === "food"
      ? `store."type" IN ('food','restaurant')`
      : `store."type"='pharmacy'`;
  const result = await env.DB.prepare(
    `SELECT product."id",product."name",product."description",
            CASE
              WHEN promotion."id" IS NULL THEN product."priceCents"
              WHEN promotion."discountType"='PERCENT'
                THEN MAX(product."priceCents"-CAST(product."priceCents"*promotion."discountValue"/100 AS INTEGER),0)
              ELSE MAX(product."priceCents"-promotion."discountValue",0)
            END AS "priceCents",
            CASE WHEN promotion."id" IS NULL THEN NULL
                 ELSE product."priceCents" END AS "compareAtPriceCents",
            promotion."name" AS "promotionName",
            promotion."endsAt" AS "promotionEndsAt",
            product."imageUrl",product."featured",product."categoryId",
            category."name" AS "category",
            store."id" AS "storeId",store."slug" AS "storeSlug",
            store."type" AS "storeType",store."name" AS "storeName",
            ${storeDescription} AS "storeDescription",
            store."whatsapp" AS "storeWhatsapp",
            store."deliveryEnabled",place."lat" AS "storeLat",
            place."lng" AS "storeLng",place."address" AS "storeAddress",
            ${optionalPlaceColumn("neighborhood", "storeNeighborhood")},
            place."city" AS "storeCity",place."state" AS "storeState",
            ${optionalPlaceColumn("phone", "storePhone")}
     FROM "StoreProduct" product
     JOIN "Store" store ON store."id"=product."storeId"
     JOIN "ImportedPlace" place ON place."id"=store."placeId"
     LEFT JOIN "StoreCategory" category
       ON category."id"=product."categoryId" AND category."active"=1
     LEFT JOIN "StorePromotion" promotion ON promotion."id"=(
       SELECT active."id" FROM "StorePromotion" active
       WHERE active."productId"=product."id" AND active."active"=1
         AND active."deletedAt" IS NULL
         AND active."startsAt"<=? AND active."endsAt">?
       ORDER BY active."startsAt" DESC LIMIT 1
     )
     WHERE ${storeTypeFilter} AND store."status"='active'
       AND place."active"=1 AND product."active"=1
       AND place."lat" BETWEEN ? AND ? AND place."lng" BETWEEN ? AND ?
       AND (${productMatches.join(" OR ")})
     ORDER BY store."name" ASC,product."name" ASC`,
  )
    .bind(
      pricingTimestamp,
      pricingTimestamp,
      Math.max(-90, lat - latitudeDelta),
      Math.min(90, lat + latitudeDelta),
      Math.max(-180, lng - longitudeDelta),
      Math.min(180, lng + longitudeDelta),
      ...productMatches.map(() => normalizedQuery),
    )
    .all<StoreProductSearchRow>();

  const nearby = (result.results ?? [])
    .flatMap((row) => {
      if (row.storeLat === null || row.storeLng === null) return [];
      const distance = distanceKm(lat, lng, row.storeLat, row.storeLng);
      if (distance > radiusKm) return [];
      return [{ row, distance }];
    })
    .sort(
      (left, right) =>
        left.distance - right.distance ||
        left.row.storeName.localeCompare(right.row.storeName) ||
        left.row.name.localeCompare(right.row.name),
    );
  const page = nearby.slice(offset, offset + limit);
  return jsonResponse(json, {
    products: page.map(({ row, distance }) => ({
      product: {
        id: row.id,
        name: row.name,
        description: row.description ?? "",
        priceCents: row.priceCents,
        compareAtPriceCents: row.compareAtPriceCents,
        promotionName: row.promotionName,
        promotionEndsAt: row.promotionEndsAt,
        imageUrl: row.imageUrl,
        featured: bool(row.featured),
        active: true,
        categoryId: row.categoryId,
        category: row.category,
      },
      store: {
        id: row.storeId,
        slug: row.storeSlug,
        type: row.storeType,
        status: "active",
        name: row.storeName,
        description: row.storeDescription,
        deliveryEnabled: bool(row.deliveryEnabled),
        whatsapp: row.storeWhatsapp,
        location: {
          lat: row.storeLat,
          lng: row.storeLng,
          address: row.storeAddress,
          neighborhood: row.storeNeighborhood,
          city: row.storeCity,
          state: row.storeState,
          phone: row.storePhone,
          whatsapp: row.storeWhatsapp,
        },
      },
      distanceKm: Number(distance.toFixed(3)),
    })),
    hasMore: offset + page.length < nearby.length,
    nextOffset: offset + page.length,
  });
}

async function searchPharmacyProducts(
  request: Request,
  env: StorefrontEnvironment,
  json: StorefrontJson,
): Promise<Response> {
  return searchStoreProducts(request, env, json, "pharmacy");
}

async function searchFoodProducts(
  request: Request,
  env: StorefrontEnvironment,
  json: StorefrontJson,
): Promise<Response> {
  return searchStoreProducts(request, env, json, "food");
}

async function getPlatformDeliveryPricing(
  env: StorefrontEnvironment,
): Promise<PlatformDeliveryPricing | null> {
  return env.DB.prepare(
    `SELECT "pricePerKmCents","maxFeeCents"
     FROM "StoreDeliveryPlatformConfig" WHERE "id"='default' LIMIT 1`,
  ).first<PlatformDeliveryPricing>();
}

async function getDrivingRoute(
  env: StorefrontEnvironment,
  store: StoreRow,
  address: string,
  destination?: { latitude: number; longitude: number },
): Promise<DeliveryRoute> {
  const token = env.MAPBOX_ACCESS_TOKEN?.trim();
  if (!token || store.lat === null || store.lng === null) {
    throw new DeliveryQuoteError(
      "Não foi possível calcular a rota de entrega desta loja.",
      503,
    );
  }

  let center: [number, number] | null = null;
  if (destination) {
    const { latitude, longitude } = destination;
    if (
      !Number.isFinite(latitude) ||
      !Number.isFinite(longitude) ||
      Math.abs(latitude) > 90 ||
      Math.abs(longitude) > 180
    ) {
      throw new DeliveryQuoteError(
        "Não encontramos uma rota para esse endereço.",
        422,
      );
    }
    center = [longitude, latitude];
  } else {
    let geocodeResponse: Response;
    try {
      const geocodeUrl = new URL(
        `https://api.mapbox.com/geocoding/v5/mapbox.places/${encodeURIComponent(address)}.json`,
      );
      geocodeUrl.searchParams.set("access_token", token);
      geocodeUrl.searchParams.set("country", "br");
      geocodeUrl.searchParams.set("language", "pt");
      geocodeUrl.searchParams.set("limit", "1");
      geocodeUrl.searchParams.set("types", "address,place,locality");
      geocodeResponse = await fetch(geocodeUrl, {
        signal: AbortSignal.timeout(8000),
      });
    } catch (error) {
      console.error("Falha ao localizar o endereço de entrega", error);
      throw new DeliveryQuoteError(
        "Não foi possível localizar o endereço. Confira e tente novamente.",
        503,
      );
    }
    if (!geocodeResponse.ok) {
      console.error("Mapbox geocoding respondeu", geocodeResponse.status);
      throw new DeliveryQuoteError(
        "Não foi possível localizar o endereço. Confira e tente novamente.",
        503,
      );
    }

    const geocode = (await geocodeResponse.json()) as {
      features?: Array<{ center?: unknown }>;
    };
    const geocodedCenter = geocode.features?.[0]?.center;
    if (
      !Array.isArray(geocodedCenter) ||
      typeof geocodedCenter[0] !== "number" ||
      typeof geocodedCenter[1] !== "number" ||
      !Number.isFinite(geocodedCenter[0]) ||
      !Number.isFinite(geocodedCenter[1]) ||
      Math.abs(geocodedCenter[0]) > 180 ||
      Math.abs(geocodedCenter[1]) > 90
    ) {
      throw new DeliveryQuoteError(
        "Não encontramos uma rota para esse endereço.",
        422,
      );
    }
    center = [geocodedCenter[0], geocodedCenter[1]];
  }
  if (center === null) {
    throw new DeliveryQuoteError(
      "Não encontramos uma rota para esse endereço.",
      422,
    );
  }

  let directionsResponse: Response;
  try {
    const coordinates = `${store.lng},${store.lat};${center[0]},${center[1]}`;
    const directionsUrl = new URL(
      `https://api.mapbox.com/directions/v5/mapbox/driving/${coordinates}`,
    );
    directionsUrl.searchParams.set("access_token", token);
    directionsUrl.searchParams.set("overview", "false");
    directionsUrl.searchParams.set("alternatives", "false");
    directionsResponse = await fetch(directionsUrl, {
      signal: AbortSignal.timeout(8000),
    });
  } catch (error) {
    console.error("Falha ao calcular a rota de entrega", error);
    throw new DeliveryQuoteError(
      "Não foi possível calcular o preço da entrega agora.",
      503,
    );
  }
  if (!directionsResponse.ok) {
    console.error("Mapbox directions respondeu", directionsResponse.status);
    throw new DeliveryQuoteError(
      "Não foi possível calcular o preço da entrega agora.",
      503,
    );
  }
  const directions = (await directionsResponse.json()) as {
    routes?: Array<{ distance?: unknown; duration?: unknown }>;
  };
  const route = directions.routes?.[0];
  if (
    typeof route?.distance !== "number" ||
    !Number.isFinite(route.distance) ||
    route.distance < 0 ||
    typeof route.duration !== "number" ||
    !Number.isFinite(route.duration) ||
    route.duration < 0
  ) {
    throw new DeliveryQuoteError(
      "Não encontramos uma rota para esse endereço.",
      422,
    );
  }
  return {
    distanceMeters: Math.ceil(route.distance),
    durationSeconds: Math.ceil(route.duration),
    destinationLat: center[1],
    destinationLng: center[0],
  };
}

async function createDeliveryQuote(
  request: Request,
  env: StorefrontEnvironment,
  user: StorefrontUser,
  json: StorefrontJson,
  slug: string,
): Promise<Response> {
  if (user.role !== "CLIENT") {
    return jsonResponse(
      json,
      { error: "Somente clientes podem calcular entregas." },
      403,
    );
  }
  let input: unknown;
  try {
    input = await request.json();
  } catch {
    return jsonResponse(json, { error: "Corpo JSON inválido." }, 400);
  }
  if (!input || typeof input !== "object" || Array.isArray(input)) {
    return jsonResponse(json, { error: "Endereço de entrega inválido." }, 400);
  }
  const values = input as Record<string, unknown>;
  const isPreview = values.preview === true;
  const addressValue = values.deliveryAddress;
  const address = typeof addressValue === "string" ? addressValue.trim() : "";
  const latitude = values.deliveryLat;
  const longitude = values.deliveryLng;
  let destination: { latitude: number; longitude: number } | undefined;
  if (isPreview) {
    if (
      typeof latitude !== "number" ||
      !Number.isFinite(latitude) ||
      Math.abs(latitude) > 90 ||
      typeof longitude !== "number" ||
      !Number.isFinite(longitude) ||
      Math.abs(longitude) > 180
    ) {
      return jsonResponse(
        json,
        { error: "Informe um endereço de entrega válido." },
        400,
      );
    }
    destination = { latitude, longitude };
  } else if (address.length === 0 || address.length > 200) {
    return jsonResponse(
      json,
      { error: "Informe um endereço de entrega válido." },
      400,
    );
  }

  const store = await findStore(env, slug);
  if (!store) return jsonResponse(json, { error: "Loja não encontrada." }, 404);
  if (!bool(store.deliveryEnabled)) {
    return jsonResponse(json, { error: "Esta loja não oferece entrega." }, 422);
  }

  try {
    const deliveryAddress = address || "Localização atual";
    const [route, pricing] = await Promise.all([
      getDrivingRoute(env, store, deliveryAddress, destination),
      store.deliveryFeeMode === "ABSORB_UP_TO_DISTANCE"
        ? getPlatformDeliveryPricing(env)
        : Promise.resolve(null),
    ]);
    const fee = calculateStoreDeliveryFee(
      store.deliveryFeeMode === "FIXED"
        ? {
            mode: "FIXED",
            fixedFeeCents: store.deliveryFeeCents,
          }
        : {
            mode: "ABSORB_UP_TO_DISTANCE",
            fixedFeeCents: store.deliveryFeeCents,
            freeDistanceMeters: store.deliveryFreeDistanceMeters,
            routeDistanceMeters: route?.distanceMeters ?? 0,
            platformPricePerKmCents: pricing?.pricePerKmCents ?? null,
            platformMaxFeeCents: pricing?.maxFeeCents ?? null,
          },
    );
    if (isPreview) {
      return jsonResponse(json, {
        storeId: store.id,
        deliveryAddress,
        deliveryFeeCents: fee.feeCents,
        deliveryDistanceMeters: route.distanceMeters,
        deliveryDurationSeconds: route.durationSeconds,
        deliveryFeeMode: store.deliveryFeeMode,
        destinationLat: route.destinationLat,
        destinationLng: route.destinationLng,
        pricePerKmCents: pricing?.pricePerKmCents ?? null,
        estimate: true,
      });
    }

    const now = new Date();
    const quoteId = crypto.randomUUID();
    const expiresAt = new Date(now.getTime() + 10 * 60_000).toISOString();
    await env.DB.prepare(
      `INSERT INTO "StoreDeliveryQuote"
         ("id","storeId","userId","deliveryAddress","deliveryDistanceMeters",
          "deliveryDurationSeconds","deliveryFeeMode","pricePerKmCents",
         "maxFeeCents","deliveryFeeCents","expiresAt","createdAt",
         "destinationLat","destinationLng")
      VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?,?)`,
    )
      .bind(
        quoteId,
        store.id,
        user.id,
        deliveryAddress,
        route?.distanceMeters ?? null,
        route?.durationSeconds ?? null,
        store.deliveryFeeMode,
        pricing?.pricePerKmCents ?? null,
        pricing?.maxFeeCents ?? null,
        fee.feeCents,
        expiresAt,
        now.toISOString(),
        route.destinationLat,
        route.destinationLng,
      )
      .run();
    return jsonResponse(json, {
      id: quoteId,
      storeId: store.id,
      deliveryAddress,
      deliveryFeeCents: fee.feeCents,
      deliveryDistanceMeters: route?.distanceMeters ?? null,
      deliveryDurationSeconds: route?.durationSeconds ?? null,
      deliveryFeeMode: store.deliveryFeeMode,
      destinationLat: route.destinationLat,
      destinationLng: route.destinationLng,
      pricePerKmCents: pricing?.pricePerKmCents ?? null,
      expiresAt,
    });
  } catch (error) {
    if (error instanceof DeliveryQuoteError) {
      return jsonResponse(json, { error: error.message }, error.status);
    }
    if (
      error instanceof Error &&
      error.message === "A tarifa por distância ainda não está configurada."
    ) {
      return jsonResponse(json, { error: error.message }, 503);
    }
    throw error;
  }
}

async function handlePlatformDeliveryPricing(
  request: Request,
  env: StorefrontEnvironment,
  user: StorefrontUser,
  json: StorefrontJson,
  path: string,
): Promise<Response | null> {
  if (path !== "/admin/store-delivery-pricing") return null;
  if (user.role !== "ADMIN") {
    return jsonResponse(
      json,
      { error: "Apenas administradores podem alterar a tarifa." },
      403,
    );
  }

  if (request.method === "GET") {
    const pricing = await getPlatformDeliveryPricing(env);
    return jsonResponse(json, {
      configured: pricing !== null,
      pricePerKmCents: pricing?.pricePerKmCents ?? null,
      maxFeeCents: pricing?.maxFeeCents ?? null,
    });
  }
  if (request.method !== "PUT") {
    return jsonResponse(json, { error: "Método não permitido." }, 405);
  }

  let input: unknown;
  try {
    input = await request.json();
  } catch {
    return jsonResponse(json, { error: "Corpo JSON inválido." }, 400);
  }
  if (!input || typeof input !== "object" || Array.isArray(input)) {
    return jsonResponse(json, { error: "Configuração inválida." }, 400);
  }
  const body = input as Record<string, unknown>;
  const pricePerKmCents = body.pricePerKmCents;
  const maxFeeCents = body.maxFeeCents;
  if (
    typeof pricePerKmCents !== "number" ||
    !Number.isSafeInteger(pricePerKmCents) ||
    pricePerKmCents < 1 ||
    pricePerKmCents > 100_000 ||
    typeof maxFeeCents !== "number" ||
    !Number.isSafeInteger(maxFeeCents) ||
    maxFeeCents < 1 ||
    maxFeeCents > 100_000_000
  ) {
    return jsonResponse(
      json,
      { error: "Informe um preço por km e um teto válidos." },
      400,
    );
  }

  const updatedAt = new Date().toISOString();
  await env.DB.prepare(
    `INSERT INTO "StoreDeliveryPlatformConfig"
       ("id","pricePerKmCents","maxFeeCents","updatedBy","updatedAt")
     VALUES ('default',?,?,?,?)
     ON CONFLICT("id") DO UPDATE SET
       "pricePerKmCents"=excluded."pricePerKmCents",
       "maxFeeCents"=excluded."maxFeeCents",
       "updatedBy"=excluded."updatedBy",
       "updatedAt"=excluded."updatedAt"`,
  )
    .bind(pricePerKmCents, maxFeeCents, user.id, updatedAt)
    .run();
  return jsonResponse(json, {
    configured: true,
    pricePerKmCents,
    maxFeeCents,
    updatedAt,
  });
}

async function createOrder(
  request: Request,
  env: StorefrontEnvironment,
  user: StorefrontUser,
  json: StorefrontJson,
  slug: string,
  notifyUser?: StorefrontNotificationHandler,
): Promise<Response> {
  if (user.role !== "CLIENT") {
    return jsonResponse(
      json,
      { error: "Somente clientes podem fazer pedidos." },
      403,
    );
  }

  const idempotencyKey = request.headers.get("Idempotency-Key")?.trim() ?? "";
  if (!/^[A-Za-z0-9._:-]{8,128}$/.test(idempotencyKey)) {
    return jsonResponse(json, { error: "Chave de pedido inválida." }, 400);
  }

  let input: unknown;
  try {
    input = await request.json();
  } catch {
    return jsonResponse(json, { error: "Corpo JSON inválido." }, 400);
  }
  if (!input || typeof input !== "object" || Array.isArray(input)) {
    return jsonResponse(json, { error: "Dados do pedido inválidos." }, 400);
  }

  const body = input as Record<string, unknown>;
  const deliveryMethod = body.deliveryMethod;
  const paymentMethod =
    typeof body.paymentMethod === "string"
      ? body.paymentMethod
      : "CONTACT_STORE";
  const deliveryAddress =
    typeof body.deliveryAddress === "string" ? body.deliveryAddress.trim() : "";
  const deliveryQuoteId =
    typeof body.deliveryQuoteId === "string" ? body.deliveryQuoteId.trim() : "";
  const orderNote = typeof body.notes === "string" ? body.notes.trim() : "";
  const rawItems = body.items;
  if (
    (deliveryMethod !== "DELIVERY" && deliveryMethod !== "PICKUP") ||
    (body.paymentMethod !== undefined &&
      typeof body.paymentMethod !== "string") ||
    ![
      "CONTACT_STORE",
      "PIX",
      "CASH_ON_DELIVERY",
      "CARD_ON_DELIVERY",
      "CASH_AT_PICKUP",
      "CARD_AT_PICKUP",
    ].includes(paymentMethod) ||
    (deliveryMethod === "DELIVERY" &&
      ["CASH_AT_PICKUP", "CARD_AT_PICKUP"].includes(paymentMethod)) ||
    (deliveryMethod === "PICKUP" &&
      ["CASH_ON_DELIVERY", "CARD_ON_DELIVERY"].includes(paymentMethod)) ||
    (body.notes !== undefined && typeof body.notes !== "string") ||
    (body.deliveryAddress !== undefined &&
      typeof body.deliveryAddress !== "string") ||
    (body.deliveryQuoteId !== undefined &&
      typeof body.deliveryQuoteId !== "string") ||
    (deliveryMethod === "DELIVERY" &&
      (deliveryAddress.length === 0 ||
        deliveryAddress.length > 200 ||
        deliveryQuoteId.length === 0 ||
        deliveryQuoteId.length > 64)) ||
    (deliveryMethod === "PICKUP" && deliveryAddress.length > 200) ||
    (deliveryMethod === "PICKUP" && deliveryQuoteId.length > 0) ||
    orderNote.length > 240 ||
    !Array.isArray(rawItems) ||
    rawItems.length < 1 ||
    rawItems.length > 50
  ) {
    return jsonResponse(
      json,
      { error: "Confira os dados e os itens do pedido." },
      400,
    );
  }

  const items: OrderLineInput[] = [];
  for (const rawItem of rawItems) {
    if (!rawItem || typeof rawItem !== "object" || Array.isArray(rawItem)) {
      return jsonResponse(json, { error: "Item de pedido inválido." }, 400);
    }
    const item = rawItem as Record<string, unknown>;
    const productId =
      typeof item.productId === "string" ? item.productId.trim() : "";
    const quantity = item.quantity;
    const notes = typeof item.notes === "string" ? item.notes.trim() : "";
    if (
      productId.length === 0 ||
      productId.length > 200 ||
      typeof quantity !== "number" ||
      !Number.isSafeInteger(quantity) ||
      quantity < 1 ||
      quantity > 99 ||
      notes.length > 240
    ) {
      return jsonResponse(json, { error: "Item de pedido inválido." }, 400);
    }
    items.push({ productId, quantity, notes: notes || null });
  }

  const store = await findStore(env, slug);
  if (!store) {
    return jsonResponse(json, { error: "Loja não encontrada." }, 404);
  }
  if (deliveryMethod === "DELIVERY" && !bool(store.deliveryEnabled)) {
    return jsonResponse(json, { error: "Esta loja não oferece entrega." }, 422);
  }
  if (paymentMethod === "PIX") {
    const connection = await env.DB.prepare(
      `SELECT 1 AS "connected" FROM "StoreMercadoPagoConnection"
       WHERE "storeId"=? LIMIT 1`,
    )
      .bind(store.id)
      .first<{ connected: number }>();
    if (!connection) {
      return jsonResponse(
        json,
        { error: "A loja ainda não conectou a conta Mercado Pago." },
        409,
      );
    }
  }
  if (paymentMethod === "CARD_ON_DELIVERY") {
    const pointConnection = await env.DB.prepare(
      `SELECT 1 AS "connected" FROM "StoreMercadoPagoPointConnection"
       WHERE "storeId"=? AND "deviceId" IS NOT NULL LIMIT 1`,
    )
      .bind(store.id)
      .first<{ connected: number }>();
    if (!pointConnection) {
      return jsonResponse(
        json,
        { error: "A loja ainda não configurou a conta e a maquininha Point." },
        409,
      );
    }
  }

  const now = new Date().toISOString();
  const deliveryQuote =
    deliveryMethod === "DELIVERY"
      ? await env.DB.prepare(
          `SELECT "id","deliveryAddress","deliveryDistanceMeters",
                "deliveryDurationSeconds","deliveryFeeMode","pricePerKmCents",
                "deliveryFeeCents","destinationLat","destinationLng"
         FROM "StoreDeliveryQuote"
         WHERE "id"=? AND "storeId"=? AND "userId"=?
           AND "deliveryAddress"=? AND "usedAt" IS NULL AND "expiresAt">?
         LIMIT 1`,
        )
          .bind(deliveryQuoteId, store.id, user.id, deliveryAddress, now)
          .first<{
            id: string;
            deliveryAddress: string;
            deliveryDistanceMeters: number | null;
            deliveryDurationSeconds: number | null;
            deliveryFeeMode: StoreDeliveryFeeMode;
            pricePerKmCents: number | null;
            deliveryFeeCents: number;
            destinationLat: number;
            destinationLng: number;
          }>()
      : null;
  if (deliveryMethod === "DELIVERY" && !deliveryQuote) {
    return jsonResponse(
      json,
      {
        error: "O preço da entrega expirou. Calcule novamente para continuar.",
      },
      409,
    );
  }

  const productIds = [...new Set(items.map((item) => item.productId))];
  const placeholders = productIds.map(() => "?").join(",");
  const pricingTimestamp = new Date().toISOString();
  const productsResult = await env.DB.prepare(
    `SELECT p."id",p."name",p."priceCents" AS "originalPriceCents",
            m."id" AS "promotionId",
            CASE
              WHEN m."id" IS NULL THEN p."priceCents"
              WHEN m."discountType"='PERCENT'
                THEN MAX(p."priceCents"-CAST(p."priceCents"*m."discountValue"/100 AS INTEGER),0)
              ELSE MAX(p."priceCents"-m."discountValue",0)
            END AS "priceCents"
     FROM "StoreProduct" p
     LEFT JOIN "StorePromotion" m ON m."id"=(
       SELECT active."id" FROM "StorePromotion" active
       WHERE active."productId"=p."id" AND active."active"=1
         AND active."deletedAt" IS NULL
         AND active."startsAt"<=? AND active."endsAt">?
       ORDER BY active."startsAt" DESC LIMIT 1
     )
     WHERE p."storeId"=? AND p."active"=1 AND p."id" IN (${placeholders})`,
  )
    .bind(pricingTimestamp, pricingTimestamp, store.id, ...productIds)
    .all<{
      id: string;
      name: string;
      priceCents: number;
      originalPriceCents: number;
      promotionId: string | null;
    }>();
  const products = new Map(
    (productsResult.results ?? []).map((product) => [product.id, product]),
  );
  if (products.size !== productIds.length) {
    return jsonResponse(
      json,
      { error: "Um ou mais produtos não estão mais disponíveis nesta loja." },
      409,
    );
  }

  let totalCents = 0;
  const pricedItems = items.map((item) => {
    const product = products.get(item.productId);
    if (
      !product ||
      !Number.isSafeInteger(product.priceCents) ||
      product.priceCents < 0
    ) {
      throw new Error("Preço de produto inválido no catálogo.");
    }
    const lineTotal = product.priceCents * item.quantity;
    if (
      !Number.isSafeInteger(lineTotal) ||
      !Number.isSafeInteger(totalCents + lineTotal)
    ) {
      throw new Error("Total do pedido excede o limite suportado.");
    }
    totalCents += lineTotal;
    return {
      ...item,
      productName: product.name,
      unitPriceCents: product.priceCents,
      originalUnitPriceCents: product.originalPriceCents,
      promotionId: product.promotionId,
    };
  });

  const deliveryFeeCents = deliveryQuote?.deliveryFeeCents ?? 0;
  if (!Number.isSafeInteger(totalCents + deliveryFeeCents)) {
    throw new Error("Total do pedido excede o limite suportado.");
  }
  totalCents += deliveryFeeCents;
  const orderId = crypto.randomUUID();
  const statements = [
    env.DB.prepare(
      `INSERT INTO "StoreOrder"
         ("id","storeId","userId","status","totalCents","notes",
          "createdAt","updatedAt","deliveryMethod","deliveryAddress","idempotencyKey",
          "deliveryFeeCents","deliveryDistanceMeters","deliveryDurationSeconds",
          "deliveryFeeMode","deliveryPricePerKmCents","deliveryQuoteId",
          "paymentMethod","paymentStatus","deliveryDestinationLat",
          "deliveryDestinationLng")
       VALUES (?,?,?,'PENDING',?,?,?,?,?,?,?,?,?,?,?,?,?,?,'UNPAID',?,?)
       ON CONFLICT("userId","idempotencyKey") DO NOTHING`,
    ).bind(
      orderId,
      store.id,
      user.id,
      totalCents,
      orderNote || null,
      now,
      now,
      deliveryMethod,
      deliveryMethod === "DELIVERY" ? deliveryAddress : null,
      idempotencyKey,
      deliveryFeeCents,
      deliveryQuote?.deliveryDistanceMeters ?? null,
      deliveryQuote?.deliveryDurationSeconds ?? null,
      deliveryQuote?.deliveryFeeMode ?? null,
      deliveryQuote?.pricePerKmCents ?? null,
      deliveryQuote?.id ?? null,
      paymentMethod,
      deliveryQuote?.destinationLat ?? null,
      deliveryQuote?.destinationLng ?? null,
    ),
    ...pricedItems.map((item) =>
      env.DB.prepare(
        `INSERT INTO "StoreOrderItem"
           ("id","orderId","productId","serviceId","productName","quantity",
           "unitPriceCents","originalUnitPriceCents","promotionId","notes","createdAt")
        SELECT ?,?,? ,NULL,?,?,?,?,?,?,?
         WHERE EXISTS (SELECT 1 FROM "StoreOrder" WHERE "id"=?)`,
      ).bind(
        crypto.randomUUID(),
        orderId,
        item.productId,
        item.productName,
        item.quantity,
        item.unitPriceCents,
        item.originalUnitPriceCents,
        item.promotionId,
        item.notes,
        now,
        orderId,
      ),
    ),
    ...(deliveryQuote
      ? [
          env.DB.prepare(
            `UPDATE "StoreDeliveryQuote" SET "usedAt"=?
             WHERE "id"=? AND "usedAt" IS NULL`,
          ).bind(now, deliveryQuote.id),
        ]
      : []),
  ];
  const batchResult = await env.DB.batch(statements);
  const order = await env.DB.prepare(
    `SELECT "id","status","totalCents","deliveryMethod","deliveryFeeCents",
            "paymentMethod","paymentStatus","createdAt"
     FROM "StoreOrder" WHERE "userId"=? AND "idempotencyKey"=? LIMIT 1`,
  )
    .bind(user.id, idempotencyKey)
    .first<{
      id: string;
      status: string;
      totalCents: number;
      deliveryMethod: string;
      deliveryFeeCents: number;
      paymentMethod: string;
      paymentStatus: string;
      createdAt: string;
    }>();
  if (!order) {
    return jsonResponse(
      json,
      {
        error:
          "Não foi possível registrar o pedido. Atualize e tente novamente.",
      },
      409,
    );
  }

  const created = Number(batchResult[0]?.meta.changes ?? 0) === 1;
  if (order.paymentMethod !== paymentMethod) {
    return jsonResponse(
      json,
      {
        error:
          "Esta chave de pedido já foi usada com outra forma de pagamento.",
      },
      409,
    );
  }
  if (created && notifyUser) {
    try {
      const storeAdmins = await env.DB.prepare(
        `SELECT sa."userId" FROM "StoreAdmin" sa
         JOIN "Store" s ON s."placeId"=sa."storeId"
         WHERE s."id"=?`,
      )
        .bind(store.id)
        .all<{ userId: string }>();
      await Promise.all(
        (storeAdmins.results ?? []).map(async ({ userId }) => {
          try {
            await notifyUser(userId, {
              type: "STORE_ORDER_NEW",
              title: "Novo pedido recebido",
              body: `Pedido ${order.id.slice(0, 8)} • ${new Intl.NumberFormat(
                "pt-BR",
                {
                  style: "currency",
                  currency: "BRL",
                },
              ).format(totalCents / 100)}`,
              serviceId: order.id,
              dedupeKey: `STORE_ORDER_NEW:${order.id}:${userId}`,
              metadata: { orderId: order.id, storeId: store.id },
              extraData: {
                type: "STORE_ORDER_NEW",
                orderId: order.id,
                storeId: store.id,
              },
            });
          } catch (error) {
            console.error(
              "Não foi possível notificar o lojista sobre o pedido",
              {
                orderId: order.id,
                userId,
                error,
              },
            );
          }
        }),
      );
    } catch (error) {
      console.error("Não foi possível localizar os lojistas do pedido", {
        orderId: order.id,
        storeId: store.id,
        error,
      });
    }
  }
  return jsonResponse(
    json,
    {
      id: order.id,
      status: order.status,
      totalCents: order.totalCents,
      deliveryMethod: order.deliveryMethod,
      deliveryFeeCents: order.deliveryFeeCents,
      paymentMethod: order.paymentMethod,
      paymentStatus: order.paymentStatus,
      createdAt: order.createdAt,
    },
    created ? 201 : 200,
  );
}

async function getCustomerDeliveryPin(
  env: StorefrontEnvironment,
  orderId: string,
  user: StorefrontUser,
  json: StorefrontJson,
): Promise<Response> {
  if (user.role !== "CLIENT") {
    return jsonResponse(
      json,
      { error: "Apenas o cliente pode consultar o PIN." },
      403,
    );
  }
  if (!env.JWT_SECRET) {
    return jsonResponse(
      json,
      { error: "Serviço de entregas indisponível." },
      503,
    );
  }
  const order = await env.DB.prepare(
    `SELECT o."id" FROM "StoreOrder" o
     JOIN "StoreDeliveryAssignment" a ON a."orderId"=o."id"
     WHERE o."id"=? AND o."userId"=? AND o."status"='OUT_FOR_DELIVERY'
       AND a."status"='PICKED_UP' AND o."deliveryPinHash" IS NOT NULL
     LIMIT 1`,
  )
    .bind(orderId, user.id)
    .first<{ id: string }>();
  if (!order) {
    return jsonResponse(
      json,
      { error: "O PIN fica disponível quando o pedido sai para entrega." },
      404,
    );
  }
  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(env.JWT_SECRET),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const digest = new Uint8Array(
    await crypto.subtle.sign(
      "HMAC",
      key,
      new TextEncoder().encode(`customer:${orderId}`),
    ),
  );
  return jsonResponse(json, {
    orderId,
    deliveryPin: String(
      new DataView(digest.buffer).getUint32(0, false) % 1_000_000,
    ).padStart(6, "0"),
  });
}

async function getCustomerStoreOrders(
  env: StorefrontEnvironment,
  user: StorefrontUser,
  json: StorefrontJson,
): Promise<Response> {
  if (user.role !== "CLIENT") {
    return jsonResponse(
      json,
      { error: "Apenas clientes podem consultar pedidos." },
      403,
    );
  }

  const orders = await env.DB.prepare(
    `SELECT o."id",o."status",o."totalCents",o."deliveryMethod",
            o."deliveryFeeCents",o."paymentMethod",o."paymentStatus",
            o."createdAt",s."name" AS "storeName",
            r."rating" AS "reviewRating",r."comment" AS "reviewComment"
     FROM "StoreOrder" o
     JOIN "Store" s ON s."id"=o."storeId"
     LEFT JOIN "StoreReview" r ON r."orderId"=o."id"
     WHERE o."userId"=?
     ORDER BY o."createdAt" DESC
     LIMIT 50`,
  )
    .bind(user.id)
    .all<{
      id: string;
      status: string;
      totalCents: number;
      deliveryMethod: string;
      deliveryFeeCents: number;
      paymentMethod: string;
      paymentStatus: string;
      createdAt: string;
      storeName: string;
      reviewRating: number | null;
      reviewComment: string | null;
    }>();

  return jsonResponse(json, orders.results ?? []);
}

async function createCustomerStoreOrderReview(
  request: Request,
  env: StorefrontEnvironment,
  orderId: string,
  user: StorefrontUser,
  json: StorefrontJson,
): Promise<Response> {
  if (user.role !== "CLIENT") {
    return jsonResponse(
      json,
      { error: "Apenas clientes podem avaliar lojas." },
      403,
    );
  }

  let input: unknown;
  try {
    input = await request.json();
  } catch {
    return jsonResponse(json, { error: "Corpo JSON inválido." }, 400);
  }
  if (!input || typeof input !== "object" || Array.isArray(input)) {
    return jsonResponse(json, { error: "Avaliação inválida." }, 400);
  }

  const body = input as Record<string, unknown>;
  const rating = body.rating;
  const rawComment = body.comment;
  if (
    typeof rating !== "number" ||
    !Number.isInteger(rating) ||
    rating < 1 ||
    rating > 5
  ) {
    return jsonResponse(json, { error: "A nota deve ser de 1 a 5." }, 400);
  }
  if (
    rawComment !== undefined &&
    rawComment !== null &&
    typeof rawComment !== "string"
  ) {
    return jsonResponse(json, { error: "Comentário inválido." }, 400);
  }
  const comment = typeof rawComment === "string" ? rawComment.trim() : "";
  if (comment.length > 500) {
    return jsonResponse(
      json,
      { error: "O comentário deve ter até 500 caracteres." },
      400,
    );
  }

  const order = await env.DB.prepare(
    `SELECT "id","storeId","status" FROM "StoreOrder" WHERE "id"=? AND "userId"=? LIMIT 1`,
  )
    .bind(orderId, user.id)
    .first<{ id: string; storeId: string; status: string }>();
  if (!order) {
    return jsonResponse(json, { error: "Pedido não encontrado." }, 404);
  }
  if (order.status !== "COMPLETED") {
    return jsonResponse(
      json,
      { error: "Só é possível avaliar pedidos concluídos." },
      409,
    );
  }

  const createdAt = new Date().toISOString();
  const result = await env.DB.prepare(
    `INSERT INTO "StoreReview"
       ("orderId","storeId","userId","rating","comment","createdAt")
     SELECT o."id",o."storeId",o."userId",?,?,?
     FROM "StoreOrder" o
     WHERE o."id"=? AND o."userId"=? AND o."status"='COMPLETED'
     ON CONFLICT("orderId") DO NOTHING`,
  )
    .bind(rating, comment || null, createdAt, orderId, user.id)
    .run();

  if (result.meta.changes === 0) {
    return jsonResponse(json, { error: "Este pedido já foi avaliado." }, 409);
  }

  return jsonResponse(
    json,
    {
      orderId,
      storeId: order.storeId,
      rating,
      comment: comment || null,
      createdAt,
    },
    201,
  );
}

async function createCustomerStoreProductReview(
  request: Request,
  env: StorefrontEnvironment,
  orderId: string,
  productId: string,
  user: StorefrontUser,
  json: StorefrontJson,
): Promise<Response> {
  if (user.role !== "CLIENT") {
    return jsonResponse(
      json,
      { error: "Apenas clientes podem avaliar produtos." },
      403,
    );
  }

  let input: unknown;
  try {
    input = await request.json();
  } catch {
    return jsonResponse(json, { error: "Corpo JSON inválido." }, 400);
  }
  if (!input || typeof input !== "object" || Array.isArray(input)) {
    return jsonResponse(json, { error: "Avaliação inválida." }, 400);
  }

  const body = input as Record<string, unknown>;
  const rating = body.rating;
  const rawComment = body.comment;
  if (
    typeof rating !== "number" ||
    !Number.isInteger(rating) ||
    rating < 1 ||
    rating > 5
  ) {
    return jsonResponse(json, { error: "A nota deve ser de 1 a 5." }, 400);
  }
  if (
    rawComment !== undefined &&
    rawComment !== null &&
    typeof rawComment !== "string"
  ) {
    return jsonResponse(json, { error: "Comentário inválido." }, 400);
  }
  const comment = typeof rawComment === "string" ? rawComment.trim() : "";
  if (comment.length > 500) {
    return jsonResponse(
      json,
      { error: "O comentário deve ter até 500 caracteres." },
      400,
    );
  }

  const purchasedProduct = await env.DB.prepare(
    `SELECT o."id" FROM "StoreOrder" o
     JOIN "StoreOrderItem" i ON i."orderId"=o."id"
     WHERE o."id"=? AND o."userId"=? AND o."status"='COMPLETED'
       AND i."productId"=?
     LIMIT 1`,
  )
    .bind(orderId, user.id, productId)
    .first<{ id: string }>();
  if (!purchasedProduct) {
    return jsonResponse(
      json,
      {
        error:
          "Só é possível avaliar produtos comprados em pedidos concluídos.",
      },
      409,
    );
  }

  const createdAt = new Date().toISOString();
  const result = await env.DB.prepare(
    `INSERT INTO "StoreProductReview"
       ("id","orderId","productId","userId","rating","comment","createdAt")
     VALUES (?,?,?,?,?,?,?)
     ON CONFLICT("orderId","productId") DO NOTHING`,
  )
    .bind(
      crypto.randomUUID(),
      orderId,
      productId,
      user.id,
      rating,
      comment || null,
      createdAt,
    )
    .run();

  if (result.meta.changes === 0) {
    return jsonResponse(
      json,
      { error: "Este produto já foi avaliado neste pedido." },
      409,
    );
  }

  return jsonResponse(
    json,
    { orderId, productId, rating, comment: comment || null, createdAt },
    201,
  );
}

async function getCustomerStoreOrderTracking(
  env: StorefrontEnvironment,
  orderId: string,
  user: StorefrontUser,
  json: StorefrontJson,
): Promise<Response> {
  if (user.role !== "CLIENT") {
    return jsonResponse(
      json,
      { error: "Apenas clientes podem acompanhar pedidos." },
      403,
    );
  }

  const order = await env.DB.prepare(
    `SELECT o."id",o."status",o."deliveryMethod",o."deliveryAddress",
            o."deliveryDestinationLat",o."deliveryDestinationLng",
            o."totalCents",o."deliveryFeeCents",o."paymentMethod",
            o."paymentStatus",o."notes" AS "orderNotes",
            o."createdAt",o."updatedAt",
            s."name" AS "storeName",s."slug" AS "storeSlug",
            p."address" AS "storeAddress",
            COALESCE(NULLIF(TRIM(s."heroImage"),''),
                     NULLIF(TRIM(s."coverImage"),''),
                     NULLIF(TRIM(p."imageUrl"),'')) AS "storeImageUrl",
            s."type" AS "storeType",a."orderId" AS "pickedUpOrderId",
            p."lat" AS "storeLat",
            p."lng" AS "storeLng",u."name" AS "courierName",
            loc."lat" AS "courierLat",loc."lng" AS "courierLng",
            loc."updatedAt" AS "courierLocationUpdatedAt"
     FROM "StoreOrder" o
     JOIN "Store" s ON s."id"=o."storeId"
     JOIN "ImportedPlace" p ON p."id"=s."placeId"
     LEFT JOIN "StoreDeliveryAssignment" a
       ON a."orderId"=o."id" AND a."status"='PICKED_UP'
     LEFT JOIN "User" u ON u."id"=a."courierId"
     LEFT JOIN "StoreDeliveryCourierLocation" loc
       ON loc."courierId"=a."courierId"
     WHERE o."id"=? AND o."userId"=?
     LIMIT 1`,
  )
    .bind(orderId, user.id)
    .first<{
      id: string;
      status: string;
      deliveryMethod: string;
      deliveryAddress: string | null;
      deliveryDestinationLat: number | null;
      deliveryDestinationLng: number | null;
      totalCents: number;
      deliveryFeeCents: number;
      paymentMethod: string;
      paymentStatus: string;
      orderNotes: string | null;
      createdAt: string;
      updatedAt: string;
      storeName: string;
      storeSlug: string;
      storeAddress: string;
      storeImageUrl: string | null;
      storeType: string;
      pickedUpOrderId: string | null;
      storeLat: number | null;
      storeLng: number | null;
      courierName: string | null;
      courierLat: number | null;
      courierLng: number | null;
      courierLocationUpdatedAt: string | null;
    }>();

  if (!order) {
    return jsonResponse(json, { error: "Pedido não encontrado." }, 404);
  }

  const items = await env.DB.prepare(
    `SELECT COALESCE(i."productName",p."name",svc."name",'Item indisponível')
              AS "productName",
            i."productId",i."quantity",i."unitPriceCents",i."variantName",i."notes",
            COALESCE(p."description",svc."description") AS "description",
            p."imageUrl",r."rating" AS "reviewRating",
            r."comment" AS "reviewComment"
     FROM "StoreOrderItem" i
     LEFT JOIN "StoreProduct" p ON p."id"=i."productId"
     LEFT JOIN "StoreService" svc ON svc."id"=i."serviceId"
     LEFT JOIN "StoreProductReview" r
       ON r."orderId"=i."orderId" AND r."productId"=i."productId"
     WHERE i."orderId"=?
     ORDER BY i."createdAt" ASC`,
  )
    .bind(orderId)
    .all<{
      productName: string;
      productId: string | null;
      quantity: number;
      unitPriceCents: number;
      variantName: string | null;
      notes: string | null;
      description: string | null;
      imageUrl: string | null;
      reviewRating: number | null;
      reviewComment: string | null;
    }>();

  const courier =
    order.status === "OUT_FOR_DELIVERY" &&
    order.courierLat !== null &&
    order.courierLng !== null
      ? {
          name: order.courierName,
          lat: order.courierLat,
          lng: order.courierLng,
          locationUpdatedAt: order.courierLocationUpdatedAt,
        }
      : null;

  return jsonResponse(json, {
    id: order.id,
    status: order.status,
    deliveryMethod: order.deliveryMethod,
    deliveryAddress: order.deliveryAddress,
    destination: {
      lat: order.deliveryDestinationLat,
      lng: order.deliveryDestinationLng,
    },
    totalCents: order.totalCents,
    deliveryFeeCents: order.deliveryFeeCents,
    paymentMethod: order.paymentMethod,
    paymentStatus: order.paymentStatus,
    canCancel: canCustomerCancelStoreOrder({
      status: order.status,
      storeType: order.storeType,
      paymentMethod: order.paymentMethod,
      pickedUp: Boolean(order.pickedUpOrderId),
    }),
    notes: order.orderNotes,
    createdAt: order.createdAt,
    updatedAt: order.updatedAt,
    store: {
      name: order.storeName,
      slug: order.storeSlug,
      lat: order.storeLat,
      lng: order.storeLng,
      address: order.storeAddress,
      imageUrl: order.storeImageUrl,
    },
    items: items.results ?? [],
    courier,
  });
}

function normalizedIllustrationTerm(value: string): string {
  return value
    .normalize("NFD")
    .replace(/\p{Diacritic}/gu, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, " ")
    .trim();
}

async function sha256Hex(value: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(value),
  );
  return Array.from(new Uint8Array(digest), (byte) =>
    byte.toString(16).padStart(2, "0"),
  ).join("");
}

function plainCommonsText(value: string | undefined): string {
  return (value ?? "")
    .replace(/<[^>]*>/g, " ")
    .replace(/&amp;/gi, "&")
    .replace(/&quot;/gi, '"')
    .replace(/&#0?39;|&apos;/gi, "'")
    .replace(/&lt;/gi, "<")
    .replace(/&gt;/gi, ">")
    .replace(/&#(\d+);/g, (_, code: string) =>
      String.fromCodePoint(Number(code)),
    )
    .replace(/&#x([0-9a-f]+);/gi, (_, code: string) =>
      String.fromCodePoint(Number.parseInt(code, 16)),
    )
    .replace(/\s+/g, " ")
    .trim()
    .slice(0, 240);
}

function allowedCommonsLicense(
  license: string,
  licenseUrl: string,
  artist: string,
): boolean {
  const normalizedLicense = license.trim().toLowerCase();
  if (/\b(?:nc|nd)\b|non.?commercial|no.?derivatives/.test(normalizedLicense)) {
    return false;
  }
  if (/^(?:public domain|pdm)\b/.test(normalizedLicense)) return true;
  const isCreativeCommons = /^(?:cc0|cc by(?:-sa)?\s*[1-4](?:\.\d)?\b)/.test(
    normalizedLicense,
  );
  let parsedLicenseUrl: URL;
  try {
    parsedLicenseUrl = new URL(licenseUrl);
  } catch {
    return false;
  }
  return (
    isCreativeCommons &&
    artist.length > 0 &&
    parsedLicenseUrl.protocol === "https:" &&
    parsedLicenseUrl.hostname === "creativecommons.org"
  );
}

function commonsImages(response: CommonsSearchResponse): DishIllustration[] {
  const images: DishIllustration[] = [];
  for (const page of Object.values(response.query?.pages ?? {})) {
    const info = page.imageinfo?.[0];
    if (
      !info?.thumburl ||
      !info.descriptionurl ||
      !["image/jpeg", "image/png", "image/webp"].includes(info.mime ?? "")
    ) {
      continue;
    }

    let imageUrl: URL;
    let sourceUrl: URL;
    try {
      imageUrl = new URL(info.thumburl);
      sourceUrl = new URL(info.descriptionurl);
    } catch {
      continue;
    }
    if (
      imageUrl.protocol !== "https:" ||
      !["thumb.wikimedia.org", "upload.wikimedia.org"].includes(
        imageUrl.hostname,
      ) ||
      sourceUrl.protocol !== "https:" ||
      sourceUrl.hostname !== "commons.wikimedia.org"
    ) {
      continue;
    }

    const metadata = info.extmetadata ?? {};
    const license = plainCommonsText(metadata.LicenseShortName?.value);
    const licenseUrl = plainCommonsText(metadata.LicenseUrl?.value);
    const artist = plainCommonsText(metadata.Artist?.value);
    if (!allowedCommonsLicense(license, licenseUrl, artist)) continue;

    images.push({
      imageUrl: imageUrl.toString(),
      title: plainCommonsText(
        page.title?.replace(/^File:/i, "").replaceAll("_", " "),
      ),
      artist,
      license,
      licenseUrl,
      sourceUrl: sourceUrl.toString(),
    });
    if (images.length === 20) break;
  }
  return images;
}

async function dishIllustrations(
  request: Request,
  env: StorefrontEnvironment,
  json: StorefrontJson,
): Promise<Response> {
  const params = new URL(request.url).searchParams;
  const names = params.getAll("name");
  const categories = params.getAll("category");
  const name = names[0]?.trim() ?? "";
  const category = categories[0]?.trim() ?? "";
  if (
    names.length !== 1 ||
    categories.length > 1 ||
    name.length < 2 ||
    name.length > 120 ||
    category.length > 120
  ) {
    return jsonResponse(json, { error: "Nome ou categoria inválidos." }, 400);
  }

  const normalizedName = normalizedIllustrationTerm(name);
  const normalizedCategory = normalizedIllustrationTerm(category);
  if (normalizedName.length < 2) {
    return jsonResponse(json, { error: "Nome de prato inválido." }, 400);
  }

  const cacheKeyInput = `v2|${normalizedName}|${normalizedCategory}`;
  const cacheKey = await sha256Hex(cacheKeyInput);
  const cached = await env.DB.prepare(
    `SELECT "resultsJson" FROM "DishIllustrationCache"
     WHERE "cacheKey"=? AND datetime("expiresAt")>datetime('now')`,
  )
    .bind(cacheKey)
    .first<{ resultsJson: string }>();
  if (cached) {
    return jsonResponse(json, {
      images: JSON.parse(cached.resultsJson) as DishIllustration[],
    });
  }

  const today = new Date().toISOString().slice(0, 10);
  const clientIp = request.headers.get("CF-Connecting-IP") ?? "unknown";
  const clientKey = await sha256Hex(clientIp);
  await env.DB.prepare(
    `DELETE FROM "DishIllustrationSearchRateLimit" WHERE "windowStart"<?`,
  )
    .bind(today)
    .run();
  const rateLimit = await env.DB.prepare(
    `INSERT INTO "DishIllustrationSearchRateLimit"
       ("clientKey","windowStart","requestCount")
     VALUES (?,?,1)
     ON CONFLICT("clientKey") DO UPDATE SET
       "requestCount"=CASE
         WHEN "windowStart"=excluded."windowStart"
           THEN MIN("requestCount"+1,301)
         ELSE 1
       END,
       "windowStart"=excluded."windowStart"
     RETURNING "requestCount"`,
  )
    .bind(clientKey, today)
    .first<{ requestCount: number }>();
  if ((rateLimit?.requestCount ?? 0) > 300) {
    const limited = jsonResponse(
      json,
      { error: "Limite diário de busca de imagens atingido." },
      429,
    );
    limited.headers.set("Retry-After", "86400");
    return limited;
  }

  const searchTerm =
    genericIllustrationSearchTerms.get(normalizedName) ??
    [name, category].filter(Boolean).join(" ");
  const commonsUrl = new URL("https://commons.wikimedia.org/w/api.php");
  commonsUrl.search = new URLSearchParams({
    action: "query",
    generator: "search",
    gsrsearch: `${searchTerm} filetype:bitmap`,
    gsrnamespace: "6",
    gsrlimit: "50",
    prop: "imageinfo",
    iiprop: "url|extmetadata",
    iiurlwidth: "640",
    format: "json",
    origin: "*",
  }).toString();

  let response: Response;
  try {
    response = await fetch(commonsUrl, {
      headers: {
        "User-Agent": "VeloDiretoApp/1.0 (https://velodireto.com.br)",
      },
      signal: AbortSignal.timeout(8000),
    });
  } catch (error) {
    console.error("Falha ao consultar imagens do Wikimedia Commons", error);
    return jsonResponse(
      json,
      { error: "Não foi possível buscar imagens ilustrativas." },
      503,
    );
  }
  if (!response.ok) {
    console.error("Wikimedia Commons respondeu com erro", response.status);
    return jsonResponse(
      json,
      { error: "Não foi possível buscar imagens ilustrativas." },
      503,
    );
  }

  let commonsResponse: CommonsSearchResponse;
  try {
    commonsResponse = (await response.json()) as CommonsSearchResponse;
  } catch (error) {
    console.error("Resposta inválida do Wikimedia Commons", error);
    return jsonResponse(
      json,
      { error: "Não foi possível buscar imagens ilustrativas." },
      503,
    );
  }
  const results = commonsImages(commonsResponse);
  const now = new Date();
  const expiresAt = new Date(
    now.getTime() + (results.length ? 90 : 7) * 24 * 60 * 60 * 1000,
  ).toISOString();
  await env.DB.prepare(
    `DELETE FROM "DishIllustrationCache"
     WHERE datetime("expiresAt")<=datetime('now')`,
  ).run();
  await env.DB.prepare(
    `INSERT INTO "DishIllustrationCache"
       ("cacheKey","resultsJson","expiresAt","updatedAt")
     VALUES (?,?,?,?)
     ON CONFLICT("cacheKey") DO UPDATE SET
       "resultsJson"=excluded."resultsJson",
       "expiresAt"=excluded."expiresAt",
       "updatedAt"=excluded."updatedAt"`,
  )
    .bind(cacheKey, JSON.stringify(results), expiresAt, now.toISOString())
    .run();

  return jsonResponse(json, { images: results });
}

function validStoreCart(value: unknown): value is StoreCartDocument {
  if (!value || typeof value !== "object" || Array.isArray(value)) return false;
  const cart = value as Record<string, unknown>;
  if (
    typeof cart.storeKey !== "string" ||
    cart.storeKey.length < 1 ||
    cart.storeKey.length > 128 ||
    typeof cart.storeSlug !== "string" ||
    cart.storeSlug.length < 1 ||
    cart.storeSlug.length > 128 ||
    typeof cart.storeName !== "string" ||
    cart.storeName.length < 1 ||
    cart.storeName.length > 200 ||
    (cart.storePhone !== null &&
      cart.storePhone !== undefined &&
      (typeof cart.storePhone !== "string" || cart.storePhone.length > 40)) ||
    !Array.isArray(cart.lines) ||
    cart.lines.length < 1 ||
    cart.lines.length > 100
  ) {
    return false;
  }
  return cart.lines.every((value) => {
    if (!value || typeof value !== "object" || Array.isArray(value)) {
      return false;
    }
    const line = value as Record<string, unknown>;
    const product = line.product;
    if (
      !Number.isInteger(line.quantity) ||
      Number(line.quantity) < 1 ||
      Number(line.quantity) > 99 ||
      typeof line.note !== "string" ||
      line.note.length > 500 ||
      !Array.isArray(line.selectedOptions) ||
      line.selectedOptions.length > 50 ||
      !product ||
      typeof product !== "object" ||
      Array.isArray(product)
    ) {
      return false;
    }
    const productData = product as Record<string, unknown>;
    return (
      typeof productData.productKey === "string" &&
      productData.productKey.length > 0 &&
      productData.productKey.length <= 128 &&
      typeof productData.name === "string" &&
      productData.name.length > 0 &&
      productData.name.length <= 200 &&
      line.selectedOptions.every((option) => {
        if (!option || typeof option !== "object" || Array.isArray(option)) {
          return false;
        }
        const selectedOption = option as Record<string, unknown>;
        return (
          typeof selectedOption.id === "string" &&
          selectedOption.id.length <= 128 &&
          typeof selectedOption.name === "string" &&
          selectedOption.name.length <= 200 &&
          Number.isSafeInteger(selectedOption.priceCents) &&
          Number(selectedOption.priceCents) >= 0
        );
      })
    );
  });
}

function cartItemCount(cart: StoreCartDocument | null): number {
  return cart?.lines.reduce((count, line) => count + line.quantity, 0) ?? 0;
}

function cartAuditMetadata(cart: StoreCartDocument | null): string {
  return JSON.stringify({
    items: cart?.lines.map((line) => ({
      productId: line.product.productKey,
      quantity: line.quantity,
      options: line.selectedOptions
        .map((option) => option.id)
        .filter((id): id is string => typeof id === "string"),
    })),
  });
}

function cartEventType(
  previous: StoreCartDocument | null,
  current: StoreCartDocument | null,
): "CART_CREATED" | "CART_UPDATED" | "STORE_CHANGED" | "CART_CLEARED" {
  if (current === null) return "CART_CLEARED";
  if (previous === null) return "CART_CREATED";
  return previous.storeSlug === current.storeSlug
    ? "CART_UPDATED"
    : "STORE_CHANGED";
}

async function getClientStoreCart(
  env: StorefrontEnvironment,
  user: StorefrontUser,
  json: StorefrontJson,
): Promise<Response> {
  if (user.role !== "CLIENT") {
    return jsonResponse(
      json,
      { error: "Apenas clientes podem consultar a sacola." },
      403,
    );
  }
  const row = await env.DB.prepare(
    `SELECT "storeId","cartJson","revision","updatedAt"
     FROM "ClientStoreCart" WHERE "userId"=? LIMIT 1`,
  )
    .bind(user.id)
    .first<{
      storeId: string | null;
      cartJson: string | null;
      revision: number;
      updatedAt: string;
    }>();
  const cart = row?.cartJson ? JSON.parse(row.cartJson) : null;
  if (cart !== null && !validStoreCart(cart)) {
    throw new Error("A sacola salva do cliente está inválida.");
  }
  return jsonResponse(json, {
    cart,
    revision: row?.revision ?? 0,
    updatedAt: row?.updatedAt ?? null,
  });
}

async function getClientStoreDeliveryAddress(
  env: StorefrontEnvironment,
  user: StorefrontUser,
  json: StorefrontJson,
): Promise<Response> {
  if (user.role !== "CLIENT") {
    return jsonResponse(
      json,
      { error: "Apenas clientes podem consultar o endereço salvo." },
      403,
    );
  }
  const address = await env.DB.prepare(
    `SELECT "deliveryAddress","residenceType","complement","latitude","longitude"
     FROM "ClientStoreDeliveryAddress" WHERE "userId"=? LIMIT 1`,
  )
    .bind(user.id)
    .first<{
      deliveryAddress: string;
      residenceType: "HOUSE" | "APARTMENT";
      complement: string | null;
      latitude: number | null;
      longitude: number | null;
    }>();
  return jsonResponse(json, {
    address: address?.deliveryAddress ?? null,
    residenceType: address?.residenceType ?? null,
    complement: address?.complement ?? null,
    latitude: address?.latitude ?? null,
    longitude: address?.longitude ?? null,
  });
}

async function saveClientStoreDeliveryAddress(
  request: Request,
  env: StorefrontEnvironment,
  user: StorefrontUser,
  json: StorefrontJson,
): Promise<Response> {
  if (user.role !== "CLIENT") {
    return jsonResponse(
      json,
      { error: "Apenas clientes podem salvar o endereço de entrega." },
      403,
    );
  }
  let payload: unknown;
  try {
    const body = await request.text();
    if (body.length > 4096) {
      return jsonResponse(
        json,
        { error: "Os dados do endereço excedem o limite permitido." },
        413,
      );
    }
    payload = JSON.parse(body);
  } catch {
    return jsonResponse(
      json,
      { error: "Conteúdo inválido para o endereço de entrega." },
      400,
    );
  }
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
    return jsonResponse(json, { error: "Endereço de entrega inválido." }, 400);
  }
  const body = payload as Record<string, unknown>;
  const deliveryAddress =
    typeof body.address === "string" ? body.address.trim() : "";
  const residenceType = body.residenceType;
  const complement =
    typeof body.complement === "string" ? body.complement.trim() : "";
  const latitude = body.latitude;
  const longitude = body.longitude;
  if (
    deliveryAddress.length === 0 ||
    deliveryAddress.length > 200 ||
    (residenceType !== "HOUSE" && residenceType !== "APARTMENT") ||
    (body.complement !== undefined &&
      body.complement !== null &&
      typeof body.complement !== "string") ||
    complement.length > 120 ||
    (latitude === null || latitude === undefined) !==
      (longitude === null || longitude === undefined) ||
    (latitude !== null &&
      latitude !== undefined &&
      (typeof latitude !== "number" ||
        !Number.isFinite(latitude) ||
        latitude < -90 ||
        latitude > 90)) ||
    (longitude !== null &&
      longitude !== undefined &&
      (typeof longitude !== "number" ||
        !Number.isFinite(longitude) ||
        longitude < -180 ||
        longitude > 180))
  ) {
    return jsonResponse(
      json,
      { error: "Dados inválidos para salvar o endereço." },
      400,
    );
  }
  const normalizedComplement =
    residenceType === "APARTMENT" && complement.length > 0 ? complement : null;
  const updatedAt = new Date().toISOString();
  await env.DB.prepare(
    `INSERT INTO "ClientStoreDeliveryAddress"
       ("userId","deliveryAddress","residenceType","complement",
        "latitude","longitude","updatedAt")
     VALUES (?,?,?,?,?,?,?)
     ON CONFLICT("userId") DO UPDATE SET
       "deliveryAddress"=excluded."deliveryAddress",
       "residenceType"=excluded."residenceType",
       "complement"=excluded."complement",
       "latitude"=excluded."latitude",
       "longitude"=excluded."longitude",
       "updatedAt"=excluded."updatedAt"`,
  )
    .bind(
      user.id,
      deliveryAddress,
      residenceType,
      normalizedComplement,
      latitude ?? null,
      longitude ?? null,
      updatedAt,
    )
    .run();
  return jsonResponse(json, {
    address: deliveryAddress,
    residenceType,
    complement: normalizedComplement,
    latitude: latitude ?? null,
    longitude: longitude ?? null,
    updatedAt,
  });
}

async function saveClientStoreCart(
  request: Request,
  env: StorefrontEnvironment,
  user: StorefrontUser,
  json: StorefrontJson,
): Promise<Response> {
  if (user.role !== "CLIENT") {
    return jsonResponse(
      json,
      { error: "Apenas clientes podem atualizar a sacola." },
      403,
    );
  }

  let payload: unknown;
  try {
    const body = await request.text();
    if (body.length > 131_072) {
      return jsonResponse(
        json,
        { error: "A sacola excede o tamanho permitido." },
        413,
      );
    }
    payload = JSON.parse(body);
  } catch {
    return jsonResponse(
      json,
      { error: "Conteúdo inválido para a sacola." },
      400,
    );
  }
  if (!payload || typeof payload !== "object" || Array.isArray(payload)) {
    return jsonResponse(
      json,
      { error: "Conteúdo inválido para a sacola." },
      400,
    );
  }
  const body = payload as Record<string, unknown>;
  const expectedRevision = body.revision;
  const cartValue = body.cart;
  if (
    !Number.isSafeInteger(expectedRevision) ||
    Number(expectedRevision) < 0 ||
    (cartValue !== null && !validStoreCart(cartValue))
  ) {
    return jsonResponse(
      json,
      { error: "Dados inválidos para atualizar a sacola." },
      400,
    );
  }
  const cart = cartValue as StoreCartDocument | null;
  let storeId: string | null = null;
  if (cart !== null) {
    const store = await findStore(env, cart.storeSlug, {
      includeInactive: true,
    });
    if (!store || store.id !== cart.storeKey) {
      return jsonResponse(
        json,
        { error: "A loja da sacola não foi encontrada." },
        409,
      );
    }
    storeId = store.id;
  }

  const current = await env.DB.prepare(
    `SELECT "storeId","cartJson","revision"
     FROM "ClientStoreCart" WHERE "userId"=? LIMIT 1`,
  )
    .bind(user.id)
    .first<{
      storeId: string | null;
      cartJson: string | null;
      revision: number;
    }>();
  const currentRevision = current?.revision ?? 0;
  if (Number(expectedRevision) !== currentRevision) {
    return jsonResponse(
      json,
      {
        error: "A sacola foi atualizada em outro dispositivo.",
        revision: currentRevision,
        cart: current?.cartJson ? JSON.parse(current.cartJson) : null,
      },
      409,
    );
  }

  const previousCart = current?.cartJson
    ? (JSON.parse(current.cartJson) as StoreCartDocument)
    : null;
  const serializedCart = cart === null ? null : JSON.stringify(cart);
  const revision = currentRevision + 1;
  const now = new Date().toISOString();
  const eventType = cartEventType(previousCart, cart);
  const statements = [
    current
      ? env.DB.prepare(
          `UPDATE "ClientStoreCart"
           SET "storeId"=?,"cartJson"=?,"revision"=?,"updatedAt"=?
           WHERE "userId"=? AND "revision"=?`,
        ).bind(storeId, serializedCart, revision, now, user.id, currentRevision)
      : env.DB.prepare(
          `INSERT INTO "ClientStoreCart"
             ("userId","storeId","cartJson","revision","updatedAt")
             VALUES (?,?,?,?,?)
             ON CONFLICT("userId") DO NOTHING`,
        ).bind(user.id, storeId, serializedCart, revision, now),
    env.DB.prepare(
      `INSERT INTO "ClientStoreCartEvent"
         ("id","userId","storeId","revision","eventType","itemCount",
          "metadataJson","createdAt")
       SELECT ?,?,?,?,?,?,?,?
       WHERE EXISTS (
         SELECT 1 FROM "ClientStoreCart"
         WHERE "userId"=? AND "revision"=? AND "cartJson" IS ?
       )`,
    ).bind(
      crypto.randomUUID(),
      user.id,
      storeId,
      revision,
      eventType,
      cartItemCount(cart),
      cartAuditMetadata(cart),
      now,
      user.id,
      revision,
      serializedCart,
    ),
  ];
  const results = await env.DB.batch(statements);
  if (Number(results[0]?.meta.changes ?? 0) !== 1) {
    const latest = await env.DB.prepare(
      `SELECT "cartJson","revision"
       FROM "ClientStoreCart" WHERE "userId"=? LIMIT 1`,
    )
      .bind(user.id)
      .first<{ cartJson: string | null; revision: number }>();
    return jsonResponse(
      json,
      {
        error: "A sacola foi atualizada em outro dispositivo.",
        revision: latest?.revision ?? 0,
        cart: latest?.cartJson ? JSON.parse(latest.cartJson) : null,
      },
      409,
    );
  }
  return jsonResponse(json, { cart, revision, updatedAt: now });
}

export async function handleStorefrontRequest(
  request: Request,
  env: StorefrontEnvironment,
  path: string,
  user: StorefrontUser,
  json: StorefrontJson,
  notifyUser?: StorefrontNotificationHandler,
): Promise<Response | null> {
  if (path === "/dish-illustrations" && request.method === "GET") {
    return dishIllustrations(request, env, json);
  }

  if (path === "/places/explore" && request.method === "GET") {
    return searchExplorePlaces(request, env, json);
  }

  if (path === "/client/favorites" && request.method === "GET") {
    return getClientFavorites(env, user, json);
  }

  if (path === "/client/store-delivery-address" && request.method === "GET") {
    return getClientStoreDeliveryAddress(env, user, json);
  }
  if (path === "/client/store-delivery-address" && request.method === "PUT") {
    return saveClientStoreDeliveryAddress(request, env, user, json);
  }

  if (path === "/client/store-cart" && request.method === "GET") {
    return getClientStoreCart(env, user, json);
  }
  if (path === "/client/store-cart" && request.method === "PUT") {
    return saveClientStoreCart(request, env, user, json);
  }

  const favoriteMatch = path.match(
    /^\/client\/favorites\/(stores|products)\/([^/]+)$/,
  );
  if (
    favoriteMatch &&
    (request.method === "PUT" || request.method === "DELETE")
  ) {
    const id = decodedPathPart(favoriteMatch[2]!);
    if (!id) {
      return jsonResponse(json, { error: "Identificador inválido." }, 400);
    }
    return setClientFavorite(
      env,
      user,
      favoriteMatch[1] as "stores" | "products",
      id,
      request.method === "PUT",
      json,
    );
  }

  const customerProductReviewMatch = path.match(
    /^\/client\/store-orders\/([^/]+)\/products\/([^/]+)\/review$/,
  );
  if (customerProductReviewMatch && request.method === "POST") {
    const orderId = decodedPathPart(customerProductReviewMatch[1]!);
    const productId = decodedPathPart(customerProductReviewMatch[2]!);
    if (!orderId || !productId) {
      return jsonResponse(json, { error: "Identificador inválido." }, 400);
    }
    return createCustomerStoreProductReview(
      request,
      env,
      orderId,
      productId,
      user,
      json,
    );
  }

  const customerOrderReviewMatch = path.match(
    /^\/client\/store-orders\/([^/]+)\/review$/,
  );
  if (customerOrderReviewMatch && request.method === "POST") {
    const orderId = decodedPathPart(customerOrderReviewMatch[1]!);
    if (!orderId) {
      return jsonResponse(
        json,
        { error: "Identificador de pedido inválido." },
        400,
      );
    }
    return createCustomerStoreOrderReview(request, env, orderId, user, json);
  }

  const customerOrderTrackingMatch = path.match(
    /^\/client\/store-orders\/([^/]+)\/tracking$/,
  );
  if (customerOrderTrackingMatch && request.method === "GET") {
    const orderId = decodedPathPart(customerOrderTrackingMatch[1]!);
    if (!orderId) {
      return jsonResponse(
        json,
        { error: "Identificador de pedido inválido." },
        400,
      );
    }
    return getCustomerStoreOrderTracking(env, orderId, user, json);
  }

  const customerOrderCancellationResponse =
    await handleCustomerStoreOrderCancellation(request, env, path, user, json);
  if (customerOrderCancellationResponse)
    return customerOrderCancellationResponse;

  if (path === "/client/store-orders" && request.method === "GET") {
    return getCustomerStoreOrders(env, user, json);
  }

  const deliveryPinMatch = path.match(/^\/orders\/([^/]+)\/delivery-pin$/);
  if (deliveryPinMatch && request.method === "GET") {
    return getCustomerDeliveryPin(
      env,
      decodeURIComponent(deliveryPinMatch[1]!),
      user,
      json,
    );
  }

  const paymentManagementResponse =
    await handleStoreMercadoPagoManagementRequest(
      request,
      env,
      path,
      user,
      json,
    );
  if (paymentManagementResponse) return paymentManagementResponse;

  const pointManagementResponse =
    await handleStoreMercadoPagoPointManagementRequest(
      request,
      env,
      path,
      user,
      json,
    );
  if (pointManagementResponse) return pointManagementResponse;

  const standalonePointChargeResponse =
    await handleStoreStandalonePointChargeRequest(
      request,
      env,
      path,
      user,
      json,
    );
  if (standalonePointChargeResponse) return standalonePointChargeResponse;

  const pointOrderPaymentResponse = await handleStoreOrderPointPaymentRequest(
    request,
    env,
    path,
    user,
    json,
  );
  if (pointOrderPaymentResponse) return pointOrderPaymentResponse;

  const orderPaymentResponse = await handleStoreOrderPaymentRequest(
    request,
    env,
    path,
    user,
    json,
  );
  if (orderPaymentResponse) return orderPaymentResponse;

  const platformPricingResponse = await handlePlatformDeliveryPricing(
    request,
    env,
    user,
    json,
    path,
  );
  if (platformPricingResponse) return platformPricingResponse;

  const appointmentResponse = await handleStoreAppointmentsRequest(
    request,
    env,
    path,
    user,
    json,
    notifyUser,
  );
  if (appointmentResponse) return appointmentResponse;

  const insightsResponse = await handleStoreMerchantInsightsRequest(
    request,
    env,
    path,
    user,
    json,
  );
  if (insightsResponse) return insightsResponse;

  const managementResponse = await handleStoreManagementRequest(
    request,
    env,
    path,
    user,
    json,
    notifyUser,
  );
  if (managementResponse) return managementResponse;

  if (path === "/stores/search" && request.method === "GET") {
    return searchStores(request, env, json);
  }

  if (path === "/stores/pharmacy-products/search" && request.method === "GET") {
    return searchPharmacyProducts(request, env, json);
  }

  if (path === "/stores/food-products/search" && request.method === "GET") {
    return searchFoodProducts(request, env, json);
  }

  const deliveryQuoteMatch = path.match(/^\/stores\/([^/]+)\/delivery-quotes$/);
  if (deliveryQuoteMatch && request.method === "POST") {
    const slug = decodedPathPart(deliveryQuoteMatch[1]!);
    if (!slug)
      return jsonResponse(
        json,
        { error: "Identificador de loja inválido." },
        400,
      );
    return createDeliveryQuote(request, env, user, json, slug);
  }

  const paymentOptionsMatch = path.match(
    /^\/stores\/([^/]+)\/payment-options$/,
  );
  if (paymentOptionsMatch && request.method === "GET") {
    if (user.role !== "CLIENT") {
      return jsonResponse(
        json,
        { error: "Somente clientes podem consultar pagamentos." },
        403,
      );
    }
    const slug = decodedPathPart(paymentOptionsMatch[1]!);
    if (!slug)
      return jsonResponse(
        json,
        { error: "Identificador de loja inválido." },
        400,
      );
    const store = await findStore(env, slug);
    if (!store)
      return jsonResponse(json, { error: "Loja não encontrada." }, 404);
    const connection = await env.DB.prepare(
      `SELECT 1 AS "connected" FROM "StoreMercadoPagoConnection"
       WHERE "storeId"=? LIMIT 1`,
    )
      .bind(store.id)
      .first<{ connected: number }>();
    const pointConnection = await env.DB.prepare(
      `SELECT 1 AS "connected" FROM "StoreMercadoPagoPointConnection"
       WHERE "storeId"=? AND "deviceId" IS NOT NULL LIMIT 1`,
    )
      .bind(store.id)
      .first<{ connected: number }>();
    return jsonResponse(json, {
      pixAvailable: Boolean(connection),
      pointAvailable: Boolean(pointConnection),
      paymentMethods: [
        "CASH_ON_DELIVERY",
        ...(pointConnection ? ["CARD_ON_DELIVERY"] : []),
        "CASH_AT_PICKUP",
        "CARD_AT_PICKUP",
        ...(connection ? ["PIX"] : []),
      ],
    });
  }

  const orderMatch = path.match(/^\/stores\/([^/]+)\/orders$/);
  if (orderMatch && request.method === "POST") {
    const slug = decodedPathPart(orderMatch[1]!);
    if (!slug)
      return jsonResponse(
        json,
        { error: "Identificador de loja inválido." },
        400,
      );
    return createOrder(request, env, user, json, slug, notifyUser);
  }

  const availabilityMatch = path.match(/^\/stores\/([^/]+)\/availability$/);
  if (availabilityMatch && request.method === "GET") {
    const slug = decodedPathPart(availabilityMatch[1]!);
    if (!slug)
      return jsonResponse(
        json,
        { error: "Identificador de loja inválido." },
        400,
      );
    const params = new URL(request.url).searchParams;
    const dateValues = params.getAll("date");
    const date = dateValues[0]?.trim() ?? "";
    if (
      dateValues.length > 1 ||
      (date !== "" &&
        (!/^\d{4}-\d{2}-\d{2}$/.test(date) ||
          Number.isNaN(Date.parse(`${date}T00:00:00Z`)) ||
          new Date(`${date}T00:00:00Z`).toISOString().slice(0, 10) !== date))
    ) {
      return jsonResponse(json, { error: "Data inválida." }, 400);
    }
    const store = await findStore(env, slug, { includeInactive: true });
    if (!store)
      return jsonResponse(json, { error: "Loja não encontrada." }, 404);
    const slots = await getAvailability(env, store.id, date || undefined);
    return jsonResponse(json, {
      storeId: store.id,
      date: date ? `${date}T00:00:00.000Z` : new Date().toISOString(),
      slots: slots.map(serializeAvailability),
    });
  }

  const catalogMatch = path.match(/^\/stores\/([^/]+)\/catalog$/);
  if (catalogMatch && request.method === "GET") {
    const slug = decodedPathPart(catalogMatch[1]!);
    if (!slug)
      return jsonResponse(
        json,
        { error: "Identificador de loja inválido." },
        400,
      );
    const params = new URL(request.url).searchParams;
    const category = parseOptionalString(params, "category", 120);
    if (category === undefined) {
      return jsonResponse(json, { error: "Categoria inválida." }, 400);
    }
    const store = await findStore(env, slug, { includeInactive: true });
    if (!store)
      return jsonResponse(json, { error: "Loja não encontrada." }, 404);
    const [categories, products, services] = await Promise.all([
      getCategories(env, [store.id]),
      getProducts(env, store.id, category),
      getServices(env, store.id, category),
    ]);
    return jsonResponse(json, {
      storeId: store.id,
      slug: store.slug,
      name: store.name,
      type: store.type,
      categories: categories.map(({ id, name, slug: categorySlug, order }) => ({
        id,
        name,
        slug: categorySlug,
        order,
      })),
      products: products.map(serializeProduct),
      services: services.map(serializeService),
    });
  }

  const storeMatch = path.match(/^\/stores\/([^/]+)$/);
  if (storeMatch && request.method === "GET") {
    const slug = decodedPathPart(storeMatch[1]!);
    if (!slug)
      return jsonResponse(
        json,
        { error: "Identificador de loja inválido." },
        400,
      );
    const store = await findStore(env, slug, { includeInactive: true });
    if (!store)
      return jsonResponse(json, { error: "Loja não encontrada." }, 404);
    const [categories, products, services, professionals, availability] =
      await Promise.all([
        getCategories(env, [store.id]),
        getProducts(env, store.id),
        getServices(env, store.id),
        env.DB.prepare(
          `SELECT "id","name","role","bio","photoUrl"
           FROM "StoreProfessional"
           WHERE "storeId"=? AND "active"=1 ORDER BY "name" ASC`,
        )
          .bind(store.id)
          .all<{
            id: string;
            name: string;
            role: string;
            bio: string | null;
            photoUrl: string | null;
          }>(),
        getAvailability(env, store.id),
      ]);
    return jsonResponse(json, {
      ...serializeStore(store, categories),
      products: products.map(serializeProduct),
      services: services.map(serializeService),
      professionals: (professionals.results ?? []).map((professional) => ({
        ...professional,
        active: true,
      })),
      availability: availability.map(serializeAvailability),
    });
  }

  if (path.startsWith("/stores/")) {
    return jsonResponse(json, { error: "Rota de loja não encontrada." }, 404);
  }
  return null;
}
