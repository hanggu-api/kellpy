import type { D1Database } from '@cloudflare/workers-types';

type StoreInsightsEnvironment = { DB: D1Database };
type StoreInsightsUser = { id: string; role: string };
type JsonResponse = (body: unknown, status?: number) => Response;
type ManagedStore = { id: string; placeId: string; name: string };

function response(json: JsonResponse, body: unknown, status = 200): Response {
  const result = json(body, status);
  result.headers.set('Cache-Control', 'private, no-store');
  return result;
}

function decodedPathPart(value: string): string | null {
  try {
    return decodeURIComponent(value);
  } catch {
    return null;
  }
}

function brazilDate(date: Date): string {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'America/Sao_Paulo',
    year: 'numeric',
    month: '2-digit',
    day: '2-digit',
  }).formatToParts(date);
  const part = (type: string) =>
    parts.find((item) => item.type === type)?.value;
  const year = part('year');
  const month = part('month');
  const day = part('day');
  if (!year || !month || !day) {
    throw new Error('Não foi possível calcular a data local da loja.');
  }
  return `${year}-${month}-${day}`;
}

function dateOffset(date: string, days: number): string {
  const [year, month, day] = date.split('-').map(Number);
  return new Date(Date.UTC(year!, month! - 1, day! + days))
    .toISOString()
    .slice(0, 10);
}

async function managedStore(
  env: StoreInsightsEnvironment,
  storeId: string,
  user: StoreInsightsUser,
): Promise<ManagedStore | null> {
  return env.DB.prepare(
    `SELECT s."id",s."placeId",s."name" FROM "Store" s
     JOIN "StoreAdmin" sa ON sa."storeId"=s."placeId"
     WHERE s."id"=? AND sa."userId"=? LIMIT 1`,
  )
    .bind(storeId, user.id)
    .first<ManagedStore>();
}

async function recordStoreView(
  env: StoreInsightsEnvironment,
  slug: string,
  user: StoreInsightsUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'CLIENT') {
    return response(
      json,
      { error: 'Somente clientes podem registrar visualizações.' },
      403,
    );
  }
  const store = await env.DB.prepare(
    `SELECT s."id",s."placeId" FROM "Store" s
     JOIN "ImportedPlace" p ON p."id"=s."placeId"
     WHERE (s."slug"=? OR s."id"=? OR s."placeId"=?)
       AND s."status"='active' AND p."active"=1 LIMIT 1`,
  )
    .bind(slug, slug, slug)
    .first<{ id: string; placeId: string }>();
  if (!store) return response(json, { error: 'Loja não encontrada.' }, 404);
  await env.DB.prepare(
    `INSERT INTO "StoreAnalyticsEvent" ("id","storeId","eventType","createdAt")
     VALUES (?,?, 'STORE_VIEW', ?)`,
  )
    .bind(crypto.randomUUID(), store.placeId, new Date().toISOString())
    .run();
  return response(json, { recorded: true }, 201);
}

async function recordPromotionEvent(
  request: Request,
  env: StoreInsightsEnvironment,
  slug: string,
  promotionId: string,
  user: StoreInsightsUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'CLIENT') {
    return response(
      json,
      { error: 'Somente clientes podem registrar interações.' },
      403,
    );
  }
  let input: Record<string, unknown> | null;
  try {
    const body: unknown = await request.json();
    input =
      body !== null && typeof body === 'object' && !Array.isArray(body)
        ? (body as Record<string, unknown>)
        : null;
  } catch (error) {
    if (error instanceof SyntaxError) {
      return response(json, { error: 'Interação de promoção inválida.' }, 400);
    }
    throw error;
  }
  const eventType = input?.eventType;
  if (eventType !== 'VIEW' && eventType !== 'CLICK') {
    return response(json, { error: 'Use VIEW ou CLICK.' }, 400);
  }
  const store = await env.DB.prepare(
    `SELECT p."id" FROM "StorePromotion" p
     JOIN "Store" s ON s."id"=p."storeId"
     JOIN "ImportedPlace" place ON place."id"=s."placeId"
     WHERE p."id"=? AND (s."slug"=? OR s."id"=? OR s."placeId"=?)
       AND p."active"=1 AND p."deletedAt" IS NULL
       AND p."startsAt"<=? AND p."endsAt">?
       AND s."status"='active' AND place."active"=1
     LIMIT 1`,
  )
    .bind(
      promotionId,
      slug,
      slug,
      slug,
      new Date().toISOString(),
      new Date().toISOString(),
    )
    .first<{ id: string }>();
  if (!store) return response(json, { error: 'Promoção não encontrada.' }, 404);
  const now = new Date().toISOString();
  const result = await env.DB.prepare(
    `INSERT INTO "StorePromotionAnalyticsEvent"
       ("id","promotionId","userId","eventType","createdAt")
     SELECT ?,?,?,?,?
     WHERE NOT EXISTS (
       SELECT 1 FROM "StorePromotionAnalyticsEvent"
       WHERE "promotionId"=? AND "userId"=? AND "eventType"=?
         AND date("createdAt",'-3 hours')=date(?,'-3 hours')
     )`,
  )
    .bind(
      crypto.randomUUID(),
      promotionId,
      user.id,
      eventType,
      now,
      promotionId,
      user.id,
      eventType,
      now,
    )
    .run();
  const recorded = Number(result.meta.changes ?? 0) > 0;
  return response(
    json,
    { recorded, deduplicated: !recorded },
    recorded ? 201 : 200,
  );
}

async function storeAnalytics(
  request: Request,
  env: StoreInsightsEnvironment,
  store: ManagedStore,
  json: JsonResponse,
): Promise<Response> {
  const params = new URL(request.url).searchParams;
  const values = params.getAll('period');
  const period = values[0] ?? '7d';
  const days =
    period === '7d' ? 7 : period === '30d' ? 30 : period === '90d' ? 90 : null;
  if (values.length > 1 || days === null) {
    return response(
      json,
      { error: 'Período inválido. Use 7d, 30d ou 90d.' },
      400,
    );
  }

  const today = brazilDate(new Date());
  const from = dateOffset(today, -(days - 1));
  const [
    todaySummary,
    summary,
    todayViews,
    views,
    ratings,
    salesByDay,
    topProducts,
    peakHours,
    appointments,
  ] = await Promise.all([
    env.DB.prepare(
      `SELECT COUNT(*) AS "orders",
                COALESCE(SUM(CASE WHEN "paymentStatus"='PAID'
                                  THEN "totalCents" ELSE 0 END),0) AS "revenueCents",
                COUNT(CASE WHEN "paymentStatus"='PAID' THEN 1 END) AS "paidOrders"
         FROM "StoreOrder"
         WHERE "storeId"=? AND "status"<>'CANCELLED'
           AND date("createdAt",'-3 hours')=?`,
    )
      .bind(store.id, today)
      .first<{ orders: number; revenueCents: number; paidOrders: number }>(),
    env.DB.prepare(
      `SELECT COUNT(*) AS "orders",
                COALESCE(SUM(CASE WHEN "paymentStatus"='PAID'
                                  THEN "totalCents" ELSE 0 END),0) AS "revenueCents",
                COUNT(CASE WHEN "paymentStatus"='PAID' THEN 1 END) AS "paidOrders"
         FROM "StoreOrder"
         WHERE "storeId"=? AND "status"<>'CANCELLED'
           AND date("createdAt",'-3 hours') BETWEEN ? AND ?`,
    )
      .bind(store.id, from, today)
      .first<{ orders: number; revenueCents: number; paidOrders: number }>(),
    env.DB.prepare(
      `SELECT COUNT(*) AS "views" FROM "StoreAnalyticsEvent"
         WHERE "storeId"=? AND "eventType"='STORE_VIEW'
           AND date("createdAt",'-3 hours')=?`,
    )
      .bind(store.placeId, today)
      .first<{ views: number }>(),
    env.DB.prepare(
      `SELECT COUNT(*) AS "views" FROM "StoreAnalyticsEvent"
         WHERE "storeId"=? AND "eventType"='STORE_VIEW'
           AND date("createdAt",'-3 hours') BETWEEN ? AND ?`,
    )
      .bind(store.placeId, from, today)
      .first<{ views: number }>(),
    env.DB.prepare(
      `SELECT ROUND(AVG("rating"),1) AS "ratingAvg",COUNT(*) AS "ratingCount"
         FROM "StoreReview" WHERE "storeId"=?`,
    )
      .bind(store.id)
      .first<{ ratingAvg: number | null; ratingCount: number }>(),
    env.DB.prepare(
      `SELECT date("createdAt",'-3 hours') AS "date",COUNT(*) AS "orders",
                COALESCE(SUM(CASE WHEN "paymentStatus"='PAID'
                                  THEN "totalCents" ELSE 0 END),0) AS "revenueCents"
         FROM "StoreOrder"
         WHERE "storeId"=? AND "status"<>'CANCELLED'
           AND date("createdAt",'-3 hours') BETWEEN ? AND ?
         GROUP BY date("createdAt",'-3 hours') ORDER BY "date" ASC`,
    )
      .bind(store.id, from, today)
      .all(),
    env.DB.prepare(
      `SELECT i."productId",COALESCE(p."name",i."productName") AS "name",
                SUM(i."quantity") AS "quantity",
                SUM(i."unitPriceCents"*i."quantity") AS "revenueCents"
         FROM "StoreOrderItem" i
         JOIN "StoreOrder" o ON o."id"=i."orderId"
         LEFT JOIN "StoreProduct" p ON p."id"=i."productId"
         WHERE o."storeId"=? AND o."status"<>'CANCELLED'
           AND o."paymentStatus"='PAID'
           AND date(o."createdAt",'-3 hours') BETWEEN ? AND ?
         GROUP BY i."productId",COALESCE(p."name",i."productName")
         ORDER BY "quantity" DESC,"revenueCents" DESC LIMIT 10`,
    )
      .bind(store.id, from, today)
      .all(),
    env.DB.prepare(
      `SELECT strftime('%H',datetime("createdAt",'-3 hours')) AS "hour",
                COUNT(*) AS "orders"
         FROM "StoreOrder"
         WHERE "storeId"=? AND "status"<>'CANCELLED'
           AND date("createdAt",'-3 hours') BETWEEN ? AND ?
         GROUP BY strftime('%H',datetime("createdAt",'-3 hours'))
         ORDER BY "orders" DESC,"hour" ASC LIMIT 5`,
    )
      .bind(store.id, from, today)
      .all(),
    env.DB.prepare(
      `SELECT "status",COUNT(*) AS "count" FROM "StoreAppointment"
         WHERE "storeId"=? AND date("date") BETWEEN ? AND ?
         GROUP BY "status"`,
    )
      .bind(store.id, from, today)
      .all(),
  ]);

  const revenueCents = Number(summary?.revenueCents ?? 0);
  const paidOrders = Number(summary?.paidOrders ?? 0);
  return response(json, {
    period,
    from,
    through: today,
    today: {
      orders: Number(todaySummary?.orders ?? 0),
      revenueCents: Number(todaySummary?.revenueCents ?? 0),
      views: Number(todayViews?.views ?? 0),
      ratingAvg: ratings?.ratingAvg == null ? null : Number(ratings.ratingAvg),
      ratingCount: Number(ratings?.ratingCount ?? 0),
    },
    summary: {
      orders: Number(summary?.orders ?? 0),
      paidOrders,
      revenueCents,
      averageTicketCents:
        paidOrders > 0 ? Math.round(revenueCents / paidOrders) : 0,
      views: Number(views?.views ?? 0),
    },
    salesByDay: salesByDay.results ?? [],
    topProducts: topProducts.results ?? [],
    peakHours: peakHours.results ?? [],
    appointments: Object.fromEntries(
      (appointments.results ?? []).map((item) => [
        String(item.status),
        Number(item.count),
      ]),
    ),
  });
}

async function storePromotionAnalytics(
  request: Request,
  env: StoreInsightsEnvironment,
  store: ManagedStore,
  json: JsonResponse,
): Promise<Response> {
  const params = new URL(request.url).searchParams;
  const values = params.getAll('period');
  const period = values[0] ?? '7d';
  const days =
    period === '7d' ? 7 : period === '30d' ? 30 : period === '90d' ? 90 : null;
  if (values.length > 1 || days === null) {
    return response(
      json,
      { error: 'Período inválido. Use 7d, 30d ou 90d.' },
      400,
    );
  }
  const today = brazilDate(new Date());
  const from = dateOffset(today, -(days - 1));
  const [promotions, summary] = await Promise.all([
    env.DB.prepare(
      `WITH event_metrics AS (
         SELECT e."promotionId",
                SUM(CASE WHEN e."eventType"='VIEW' THEN 1 ELSE 0 END) AS "views",
                SUM(CASE WHEN e."eventType"='CLICK' THEN 1 ELSE 0 END) AS "clicks"
         FROM "StorePromotionAnalyticsEvent" e
         JOIN "StorePromotion" p ON p."id"=e."promotionId"
         WHERE p."storeId"=? AND date(e."createdAt",'-3 hours') BETWEEN ? AND ?
         GROUP BY e."promotionId"
       ),
       sales_metrics AS (
         SELECT i."promotionId",COUNT(DISTINCT o."id") AS "orders",
                SUM(i."quantity") AS "redemptions",
                SUM(i."unitPriceCents"*i."quantity") AS "revenueCents"
         FROM "StoreOrderItem" i
         JOIN "StoreOrder" o ON o."id"=i."orderId"
         WHERE o."storeId"=? AND i."promotionId" IS NOT NULL
           AND o."status"<>'CANCELLED' AND o."paymentStatus"='PAID'
           AND date(o."createdAt",'-3 hours') BETWEEN ? AND ?
         GROUP BY i."promotionId"
       )
       SELECT p."id",p."name",p."productId",product."name" AS "productName",
              p."discountType",p."discountValue",p."startsAt",p."endsAt",
              p."active",p."deletedAt",
              COALESCE(e."views",0) AS "views",
              COALESCE(e."clicks",0) AS "clicks",
              COALESCE(s."orders",0) AS "orders",
              COALESCE(s."redemptions",0) AS "redemptions",
              COALESCE(s."revenueCents",0) AS "revenueCents"
       FROM "StorePromotion" p
       JOIN "StoreProduct" product ON product."id"=p."productId"
       LEFT JOIN event_metrics e ON e."promotionId"=p."id"
       LEFT JOIN sales_metrics s ON s."promotionId"=p."id"
       WHERE p."storeId"=?
       ORDER BY p."createdAt" DESC LIMIT 100`,
    )
      .bind(store.id, from, today, store.id, from, today, store.id)
      .all(),
    env.DB.prepare(
      `WITH event_summary AS (
         SELECT SUM(CASE WHEN e."eventType"='VIEW' THEN 1 ELSE 0 END) AS "views",
                SUM(CASE WHEN e."eventType"='CLICK' THEN 1 ELSE 0 END) AS "clicks"
         FROM "StorePromotionAnalyticsEvent" e
         JOIN "StorePromotion" p ON p."id"=e."promotionId"
         WHERE p."storeId"=? AND date(e."createdAt",'-3 hours') BETWEEN ? AND ?
       ),
       sales_summary AS (
         SELECT COUNT(DISTINCT o."id") AS "orders",
                COALESCE(SUM(i."quantity"),0) AS "redemptions",
                COALESCE(SUM(i."unitPriceCents"*i."quantity"),0) AS "revenueCents"
         FROM "StoreOrderItem" i
         JOIN "StoreOrder" o ON o."id"=i."orderId"
         WHERE o."storeId"=? AND i."promotionId" IS NOT NULL
           AND o."status"<>'CANCELLED' AND o."paymentStatus"='PAID'
           AND date(o."createdAt",'-3 hours') BETWEEN ? AND ?
       )
       SELECT COALESCE(event_summary."views",0) AS "views",
              COALESCE(event_summary."clicks",0) AS "clicks",
              sales_summary."orders",sales_summary."redemptions",
              sales_summary."revenueCents"
       FROM event_summary CROSS JOIN sales_summary`,
    )
      .bind(store.id, from, today, store.id, from, today)
      .first(),
  ]);
  const valuesAsNumbers = (row: Record<string, unknown>) => ({
    views: Number(row.views ?? 0),
    clicks: Number(row.clicks ?? 0),
    orders: Number(row.orders ?? 0),
    redemptions: Number(row.redemptions ?? 0),
    revenueCents: Number(row.revenueCents ?? 0),
  });
  return response(json, {
    period,
    from,
    through: today,
    summary: valuesAsNumbers(summary ?? {}),
    promotions: (promotions.results ?? []).map((row) => {
      const item = row as Record<string, unknown>;
      return {
        ...item,
        ...valuesAsNumbers(item),
        active: Number(item.active) === 1,
        archived: item.deletedAt != null,
      };
    }),
  });
}

type PromotionInput = {
  productId: string;
  name: string;
  discountType: 'PERCENT' | 'FIXED';
  discountValue: number;
  startsAt: string;
  endsAt: string;
  active: boolean;
};

const promotionArtworkTemplateIds = new Set([
  'split-editorial',
  'split-bold',
  'price-spotlight',
  'product-showcase',
  'coupon-card',
  'fresh-market',
  'minimal-offer',
  'banner-deal',
  'product-first',
  'weekend-special',
  'clean-grid',
  'burst-sale',
  'local-favorite',
  'limited-time',
  'color-block',
  'daily-pick',
  'premium-frame',
  'big-savings',
  'social-story',
  'signature-deal',
]);

type PromotionArtworkDesign = {
  artworkTemplateId: string;
  artworkBackgroundColor: string;
  artworkTextColor: string;
  artworkAccentColor: string;
  artworkDiscountColor: string;
  artworkButtonColor: string;
  artworkOfferColor: string;
};

function readPromotionArtworkDesign(
  input: Record<string, unknown> | null,
): PromotionArtworkDesign | null {
  const keys = [
    'artworkBackgroundColor',
    'artworkTextColor',
    'artworkAccentColor',
    'artworkDiscountColor',
    'artworkButtonColor',
    'artworkOfferColor',
  ] as const;
  const colors = Object.fromEntries(
    keys.map((key) => [key, input?.[key]]),
  ) as Record<(typeof keys)[number], unknown>;
  const artworkTemplateId = input?.artworkTemplateId;
  if (
    typeof artworkTemplateId !== 'string' ||
    !promotionArtworkTemplateIds.has(artworkTemplateId) ||
    keys.some(
      (key) =>
        typeof colors[key] !== 'string' ||
        !/^#[0-9a-fA-F]{6}$/.test(colors[key] as string),
    )
  ) {
    return null;
  }
  return {
    artworkTemplateId,
    artworkBackgroundColor: colors.artworkBackgroundColor as string,
    artworkTextColor: colors.artworkTextColor as string,
    artworkAccentColor: colors.artworkAccentColor as string,
    artworkDiscountColor: colors.artworkDiscountColor as string,
    artworkButtonColor: colors.artworkButtonColor as string,
    artworkOfferColor: colors.artworkOfferColor as string,
  };
}

async function readPromotionInput(
  request: Request,
  env: StoreInsightsEnvironment,
  storeId: string,
  promotionId: string | null,
): Promise<PromotionInput | null> {
  let input: Record<string, unknown> | null;
  try {
    const body: unknown = await request.json();
    input =
      body !== null && typeof body === 'object' && !Array.isArray(body)
        ? (body as Record<string, unknown>)
        : null;
  } catch (error) {
    if (error instanceof SyntaxError) return null;
    throw error;
  }
  const productId =
    typeof input?.productId === 'string' ? input.productId.trim() : '';
  const name = typeof input?.name === 'string' ? input.name.trim() : '';
  const discountType = input?.discountType;
  const discountValue = input?.discountValue;
  const startsAt = typeof input?.startsAt === 'string' ? input.startsAt : '';
  const endsAt = typeof input?.endsAt === 'string' ? input.endsAt : '';
  const active = input?.active === undefined ? true : input.active;
  const startTimestamp = Date.parse(startsAt);
  const endTimestamp = Date.parse(endsAt);
  if (
    !productId ||
    productId.length > 200 ||
    !name ||
    name.length > 120 ||
    (discountType !== 'PERCENT' && discountType !== 'FIXED') ||
    typeof discountValue !== 'number' ||
    !Number.isSafeInteger(discountValue) ||
    (discountType === 'PERCENT' && (discountValue < 1 || discountValue > 90)) ||
    (discountType === 'FIXED' && discountValue < 1) ||
    !Number.isFinite(startTimestamp) ||
    !Number.isFinite(endTimestamp) ||
    endTimestamp <= startTimestamp ||
    typeof active !== 'boolean'
  ) {
    return null;
  }
  const product = await env.DB.prepare(
    `SELECT "priceCents" FROM "StoreProduct"
     WHERE "id"=? AND "storeId"=? AND "active"=1 LIMIT 1`,
  )
    .bind(productId, storeId)
    .first<{ priceCents: number }>();
  if (
    !product ||
    (discountType === 'FIXED' && discountValue >= product.priceCents)
  ) {
    return null;
  }
  const overlap = await env.DB.prepare(
    `SELECT 1 AS "found" FROM "StorePromotion"
     WHERE "productId"=? AND "active"=1 AND "deletedAt" IS NULL
       AND "startsAt"<? AND "endsAt">? AND (? IS NULL OR "id"<>?)
     LIMIT 1`,
  )
    .bind(productId, endsAt, startsAt, promotionId, promotionId)
    .first();
  if (active && overlap) return null;
  return {
    productId,
    name,
    discountType,
    discountValue,
    startsAt: new Date(startTimestamp).toISOString(),
    endsAt: new Date(endTimestamp).toISOString(),
    active,
  };
}

async function listPromotions(
  env: StoreInsightsEnvironment,
  storeId: string,
  json: JsonResponse,
): Promise<Response> {
  const result = await env.DB.prepare(
    `SELECT m."id",m."productId",p."name" AS "productName",m."name",
            m."discountType",m."discountValue",m."startsAt",m."endsAt",
            m."active",m."createdAt",m."artworkTemplateId",
            m."artworkBackgroundColor",m."artworkTextColor",
            m."artworkAccentColor",m."artworkDiscountColor",
            m."artworkButtonColor",m."artworkOfferColor"
     FROM "StorePromotion" m
     JOIN "StoreProduct" p ON p."id"=m."productId"
     WHERE m."storeId"=? AND m."deletedAt" IS NULL
     ORDER BY m."createdAt" DESC LIMIT 100`,
  )
    .bind(storeId)
    .all();
  return response(
    json,
    (result.results ?? []).map((item) => ({
      ...item,
      active: Number(item.active) === 1,
    })),
  );
}

async function savePromotionArtworkDesign(
  request: Request,
  env: StoreInsightsEnvironment,
  storeId: string,
  promotionId: string,
  json: JsonResponse,
): Promise<Response> {
  let input: Record<string, unknown> | null;
  try {
    const body: unknown = await request.json();
    input =
      body !== null && typeof body === 'object' && !Array.isArray(body)
        ? (body as Record<string, unknown>)
        : null;
  } catch (error) {
    if (error instanceof SyntaxError) {
      return response(json, { error: 'Personalização da arte inválida.' }, 400);
    }
    throw error;
  }
  const design = readPromotionArtworkDesign(input);
  if (!design) {
    return response(
      json,
      { error: 'Confira o modelo e as cores da arte.' },
      400,
    );
  }
  const existing = await env.DB.prepare(
    `SELECT "id" FROM "StorePromotion" WHERE "id"=? AND "storeId"=? LIMIT 1`,
  )
    .bind(promotionId, storeId)
    .first<{ id: string }>();
  if (!existing) {
    return response(json, { error: 'Promoção não encontrada.' }, 404);
  }
  await env.DB.prepare(
    `UPDATE "StorePromotion" SET "artworkTemplateId"=?,
       "artworkBackgroundColor"=?,"artworkTextColor"=?,
       "artworkAccentColor"=?,"artworkDiscountColor"=?,
       "artworkButtonColor"=?,"artworkOfferColor"=?,"updatedAt"=?
     WHERE "id"=? AND "storeId"=?`,
  )
    .bind(
      design.artworkTemplateId,
      design.artworkBackgroundColor,
      design.artworkTextColor,
      design.artworkAccentColor,
      design.artworkDiscountColor,
      design.artworkButtonColor,
      design.artworkOfferColor,
      new Date().toISOString(),
      promotionId,
      storeId,
    )
    .run();
  return response(json, { id: promotionId, ...design });
}

async function savePromotion(
  request: Request,
  env: StoreInsightsEnvironment,
  store: ManagedStore,
  promotionId: string | null,
  json: JsonResponse,
): Promise<Response> {
  const promotion = await readPromotionInput(
    request,
    env,
    store.id,
    promotionId,
  );
  if (!promotion) {
    return response(
      json,
      {
        error:
          'Confira o produto, o desconto, a validade e se já existe outra promoção neste período.',
      },
      400,
    );
  }
  const now = new Date().toISOString();
  if (!promotionId) {
    const id = crypto.randomUUID();
    await env.DB.prepare(
      `INSERT INTO "StorePromotion"
         ("id","storeId","productId","name","discountType","discountValue",
          "startsAt","endsAt","active","createdAt","updatedAt")
       VALUES (?,?,?,?,?,?,?,?,?,?,?)`,
    )
      .bind(
        id,
        store.id,
        promotion.productId,
        promotion.name,
        promotion.discountType,
        promotion.discountValue,
        promotion.startsAt,
        promotion.endsAt,
        promotion.active ? 1 : 0,
        now,
        now,
      )
      .run();
    return response(json, { id, ...promotion }, 201);
  }
  const updated = await env.DB.prepare(
    `UPDATE "StorePromotion" SET "productId"=?,"name"=?,"discountType"=?,
       "discountValue"=?,"startsAt"=?,"endsAt"=?,"active"=?,"updatedAt"=?
     WHERE "id"=? AND "storeId"=? AND "deletedAt" IS NULL`,
  )
    .bind(
      promotion.productId,
      promotion.name,
      promotion.discountType,
      promotion.discountValue,
      promotion.startsAt,
      promotion.endsAt,
      promotion.active ? 1 : 0,
      now,
      promotionId,
      store.id,
    )
    .run();
  if (!updated.meta.changes)
    return response(json, { error: 'Promoção não encontrada.' }, 404);
  return response(json, { id: promotionId, ...promotion, updatedAt: now });
}

async function archivePromotion(
  env: StoreInsightsEnvironment,
  storeId: string,
  promotionId: string,
  json: JsonResponse,
): Promise<Response> {
  const result = await env.DB.prepare(
    `UPDATE "StorePromotion" SET "active"=0,"deletedAt"=?,"updatedAt"=?
     WHERE "id"=? AND "storeId"=? AND "deletedAt" IS NULL`,
  )
    .bind(
      new Date().toISOString(),
      new Date().toISOString(),
      promotionId,
      storeId,
    )
    .run();
  if (!result.meta.changes) {
    return response(
      json,
      { error: 'Promoção não encontrada ou já arquivada.' },
      404,
    );
  }
  return response(json, { id: promotionId, active: false });
}

export async function handleStoreMerchantInsightsRequest(
  request: Request,
  env: StoreInsightsEnvironment,
  path: string,
  user: StoreInsightsUser,
  json: JsonResponse,
): Promise<Response | null> {
  const promotionEventMatch = path.match(
    /^\/stores\/([^/]+)\/promotions\/([^/]+)\/events$/,
  );
  if (promotionEventMatch && request.method === 'POST') {
    const slug = decodedPathPart(promotionEventMatch[1]!);
    const promotionId = decodedPathPart(promotionEventMatch[2]!);
    if (!slug || !promotionId) {
      return response(
        json,
        { error: 'Identificador de promoção inválido.' },
        400,
      );
    }
    return recordPromotionEvent(request, env, slug, promotionId, user, json);
  }

  const viewMatch = path.match(/^\/stores\/([^/]+)\/views$/);
  if (viewMatch && request.method === 'POST') {
    const slug = decodedPathPart(viewMatch[1]!);
    if (!slug)
      return response(json, { error: 'Identificador de loja inválido.' }, 400);
    return recordStoreView(env, slug, user, json);
  }

  const providerMatch = path.match(
    /^\/provider\/stores\/([^/]+)\/(analytics|promotion-analytics|promotions(?:\/[^/]+(?:\/artwork)?)?)$/,
  );
  if (!providerMatch) return null;
  if (user.role !== 'PROVIDER' && user.role !== 'STORE_OWNER') {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  const storeId = decodedPathPart(providerMatch[1]!);
  if (!storeId)
    return response(json, { error: 'Identificador de loja inválido.' }, 400);
  const store = await managedStore(env, storeId, user);
  if (!store) return response(json, { error: 'Loja não encontrada.' }, 404);
  const resource = providerMatch[2]!;

  if (resource === 'analytics' && request.method === 'GET') {
    return storeAnalytics(request, env, store, json);
  }
  if (resource === 'promotion-analytics' && request.method === 'GET') {
    return storePromotionAnalytics(request, env, store, json);
  }
  if (resource === 'promotions' && request.method === 'GET') {
    return listPromotions(env, store.id, json);
  }
  if (resource === 'promotions' && request.method === 'POST') {
    return savePromotion(request, env, store, null, json);
  }
  const promotionMatch = resource.match(/^promotions\/([^/]+)$/);
  const promotionArtworkMatch = resource.match(
    /^promotions\/([^/]+)\/artwork$/,
  );
  if (promotionArtworkMatch && request.method === 'PATCH') {
    const promotionId = decodedPathPart(promotionArtworkMatch[1]!);
    if (!promotionId) {
      return response(json, { error: 'Identificador inválido.' }, 400);
    }
    return savePromotionArtworkDesign(
      request,
      env,
      store.id,
      promotionId,
      json,
    );
  }
  if (promotionMatch) {
    const promotionId = decodedPathPart(promotionMatch[1]!);
    if (!promotionId)
      return response(json, { error: 'Identificador inválido.' }, 400);
    if (request.method === 'PATCH') {
      return savePromotion(request, env, store, promotionId, json);
    }
    if (request.method === 'DELETE') {
      return archivePromotion(env, store.id, promotionId, json);
    }
  }
  return response(json, { error: 'Rota da loja não encontrada.' }, 404);
}
