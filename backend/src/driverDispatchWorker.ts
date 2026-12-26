import type { D1Database } from '@cloudflare/workers-types';
import { publishRideEvent, type RideRoomNamespace } from './lib/rideEvents';

type DispatchEnv = {
  DB: D1Database;
  RIDE_ROOMS: RideRoomNamespace;
};

export type DriverNotification = {
  type: string;
  title: string;
  body: string;
  serviceId?: string;
  amount?: number;
  dedupeKey: string;
  metadata?: Record<string, unknown>;
  extraData?: Record<string, string>;
};

type Notify = (userId: string, notification: DriverNotification) => Promise<void>;
type ScheduleTask = (task: Promise<unknown>) => void;

type Ride = {
  id: string;
  createdAt: string;
  clientId: string;
  clientName: string;
  title: string;
  category: string;
  originAddress: string;
  originLat: number;
  originLng: number;
  destAddress: string | null;
  destLat: number | null;
  destLng: number | null;
  routeDistanceM: number | null;
  suggestedPrice: number | null;
  finalAmount: number | null;
  preferredProviderId: string | null;
  status: string;
  providerId: string | null;
  expiresAt: string | null;
};

type Candidate = {
  id: string;
  userId: string;
  name: string;
  vehicleType: string | null;
  vehicleModel: string | null;
  vehicleColor: string | null;
  lat: number;
  lng: number;
  serviceAreaRadiusKm: number;
  updatedAt: string;
};

const ACTIVE_RIDE_STATUSES = ['ACCEPTED', 'MISSED_PICKUP', 'ARRIVED', 'IN_PROGRESS'];
const OFFER_TTL_MS = 45_000;
const PRIORITY_DISPATCH_WINDOW_MS = 10_000;
const LOCATION_MAX_AGE_MS = 2 * 60_000;
const MAX_DISPATCH_DISTANCE_KM = 50;
const MAX_DISPATCH_BATCH = 30;
const MAX_NEARBY_DISPATCH_BATCH = 200;

function distanceKm(lat1: number, lng1: number, lat2: number, lng2: number): number {
  const radians = (value: number) => value * Math.PI / 180;
  const dLat = radians(lat2 - lat1);
  const dLng = radians(lng2 - lng1);
  const a = Math.sin(dLat / 2) ** 2
    + Math.cos(radians(lat1)) * Math.cos(radians(lat2)) * Math.sin(dLng / 2) ** 2;
  return 6371 * 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
}

function displayAddress(address: string | null | undefined, fallback: string): string {
  const normalized = address?.trim().replace(/\s+/g, ' ');
  if (!normalized) return fallback;
  return normalized.length > 140 ? `${normalized.slice(0, 137)}...` : normalized;
}

function vehicleAliases(category: string): string[] {
  if (category === 'carro') return ['carro', 'car', 'auto', 'automovel', 'automobile'];
  if (category === 'moto') return ['moto', 'motocicleta', 'motorcycle', 'motorbike'];
  return [];
}

async function rideForDispatch(env: DispatchEnv, serviceId: string): Promise<Ride | null> {
  return env.DB.prepare(`
    SELECT sr."id",sr."clientId",client."name" AS "clientName",sr."title",sr."category",
           sr."createdAt",
           sr."originAddress",sr."originLat",sr."originLng",sr."destAddress",
           sr."destLat",sr."destLng",sr."routeDistanceM",
           sr."suggestedPrice",sr."finalAmount",sr."preferredProviderId",sr."status",
           sr."providerId",sr."expiresAt"
    FROM "ServiceRequest" sr
    JOIN "User" client ON client."id"=sr."clientId"
    WHERE sr."id"=?
    LIMIT 1
  `).bind(serviceId).first<Ride>();
}

async function candidatesForRide(env: DispatchEnv, ride: Ride): Promise<Candidate[]> {
  const aliases = vehicleAliases(ride.category);
  if (aliases.length === 0) return [];
  const placeholders = aliases.map(() => '?').join(',');
  const now = new Date();
  const freshAfter = new Date(now.getTime() - LOCATION_MAX_AGE_MS).toISOString();
  const rows = await env.DB.prepare(`
    SELECT p."id",p."userId",COALESCE(NULLIF(p."displayName",''),u."name") AS "name",
           p."vehicleType",p."vehicleModel",p."vehicleColor",
           p."serviceAreaRadiusKm",location."lat",location."lng",location."updatedAt"
    FROM "Provider" p
    JOIN "User" u ON u."id"=p."userId"
    JOIN "ProviderLocation" location ON location."providerId"=p."id"
    WHERE p."active"=1 AND p."available"=1 AND u."active"=1
      AND p."mercadoPagoPointAccountId" IS NOT NULL
      AND p."mercadoPagoPointCredentialsEncrypted" IS NOT NULL
      AND p."vehicleVerificationStatus"='APPROVED'
      AND location."updatedAt">=?
      AND EXISTS (
        SELECT 1 FROM "VerificationCase" verification
        WHERE verification."userId"=u."id" AND verification."status"='APPROVED'
      )
      AND (
        lower(trim(COALESCE(p."vehicleType",''))) IN (${placeholders})
        OR (
          NULLIF(trim(COALESCE(p."vehicleType",'')),'') IS NULL
          AND EXISTS (
            SELECT 1 FROM "ProviderService" service
            WHERE service."providerId"=p."id" AND service."active"=1
              AND lower(trim(service."category")) IN (${placeholders})
          )
        )
      )
      AND NOT EXISTS (
        SELECT 1 FROM "ServiceRequest" active
        WHERE active."providerId"=p."id" AND active."status" IN (?,?,?,?)
      )
    ORDER BY location."updatedAt" DESC
    LIMIT 200
  `).bind(freshAfter, ...aliases, ...aliases, ...ACTIVE_RIDE_STATUSES)
    .all<Candidate>();

  return (rows.results ?? [])
    .filter((candidate) => {
      const locationTime = Date.parse(candidate.updatedAt);
      if (!Number.isFinite(locationTime) || now.getTime() - locationTime > LOCATION_MAX_AGE_MS) return false;
      const distance = distanceKm(ride.originLat, ride.originLng, candidate.lat, candidate.lng);
      const radius = Number(candidate.serviceAreaRadiusKm);
      return Number.isFinite(distance) && distance <= Math.min(
        MAX_DISPATCH_DISTANCE_KM,
        Number.isFinite(radius) && radius > 0 ? radius : 20,
      );
    })
    .sort((left, right) =>
      distanceKm(ride.originLat, ride.originLng, left.lat, left.lng)
      - distanceKm(ride.originLat, ride.originLng, right.lat, right.lng),
    );
}

async function pendingOfferExists(env: DispatchEnv, ride: Ride): Promise<boolean> {
  const pending = await env.DB.prepare(`
    SELECT "id" FROM "ServiceOffer"
    WHERE "serviceRequestId"=? AND "status"='PENDING' AND ("expiresAt" IS NULL OR "expiresAt">?)
    LIMIT 1
  `).bind(ride.id, new Date().toISOString()).first<{ id: string }>();
  return Boolean(pending);
}

async function priorProviderIds(env: DispatchEnv, serviceId: string): Promise<Set<string>> {
  const previous = await env.DB.prepare(
    `SELECT "providerId" FROM "ServiceOffer"
     WHERE "serviceRequestId"=? AND "status"<>'DRIVER_CANCELLED'`,
  ).bind(serviceId).all<{ providerId: string }>();
  return new Set((previous.results ?? []).map((offer) => offer.providerId));
}

async function connectedProviderIds(env: DispatchEnv, providerId: string): Promise<Set<string>> {
  const connections = await env.DB.prepare(`
    SELECT CASE WHEN "firstProviderId"=? THEN "secondProviderId" ELSE "firstProviderId" END AS "providerId"
    FROM "DriverNetworkConnection"
    WHERE "status"='ACTIVE' AND ("firstProviderId"=? OR "secondProviderId"=?)
  `).bind(providerId, providerId, providerId).all<{ providerId: string }>();
  return new Set((connections.results ?? []).map((connection) => connection.providerId));
}

async function favoriteInfo(
  env: DispatchEnv,
  ride: Ride,
  notify: Notify,
): Promise<void> {
  if (!ride.preferredProviderId) return;
  const favorite = await env.DB.prepare(`
    SELECT p."userId" FROM "Provider" p
    WHERE p."id"=? AND p."active"=1
    LIMIT 1
  `).bind(ride.preferredProviderId).first<{ userId: string }>();
  if (!favorite) return;
  const destination = ride.destAddress?.trim() || 'destino não informado';
  const notification: DriverNotification = {
    type: 'FAVORITE_RIDE_INFO',
    title: 'Seu passageiro pediu uma corrida',
    body: `Origem: ${ride.originAddress}. Destino: ${destination}.`,
    serviceId: ride.id,
    dedupeKey: `FAVORITE_RIDE_INFO:${ride.id}`,
    metadata: {
      originAddress: ride.originAddress,
      destination,
      clientName: ride.clientName,
    },
    extraData: {
      type: 'FAVORITE_RIDE_INFO',
      serviceId: ride.id,
      originAddress: ride.originAddress,
      destination,
      clientName: ride.clientName,
    },
  };
  await notify(favorite.userId, notification);
  await publishRideEvent(env.RIDE_ROOMS, `dispatch:${favorite.userId}`, 'service:favorite-info', {
    serviceId: ride.id,
    type: 'FAVORITE_RIDE_INFO',
    originAddress: ride.originAddress,
    destination,
    clientName: ride.clientName,
  });
}

async function createOffer(
  env: DispatchEnv,
  ride: Ride,
  candidate: Candidate,
  isFavorite: boolean,
  notify: Notify,
  keepOpenUntilRequestExpiry = false,
): Promise<boolean> {
  const now = new Date();
  const requestExpiry = ride.expiresAt ? Date.parse(ride.expiresAt) : Number.NaN;
  const keepOpen = isFavorite || keepOpenUntilRequestExpiry;
  const expiresAt = new Date(keepOpen && Number.isFinite(requestExpiry)
    ? requestExpiry
    : Math.min(
        now.getTime() + OFFER_TTL_MS,
        Number.isFinite(requestExpiry) ? requestExpiry : Number.POSITIVE_INFINITY,
      ));
  if (expiresAt <= now) return false;
  const price = Number(ride.suggestedPrice ?? ride.finalAmount ?? 0);
  const cancelledOffer = await env.DB.prepare(`
    SELECT "id","attempts" FROM "ServiceOffer"
    WHERE "serviceRequestId"=? AND "providerId"=? AND "status"='DRIVER_CANCELLED'
    LIMIT 1
  `).bind(ride.id, candidate.id).first<{ id: string; attempts: number }>();
  const offerId = cancelledOffer?.id ?? crypto.randomUUID();
  const offerAttempt = cancelledOffer
    ? Math.max(1, Number(cancelledOffer.attempts) || 1) + 1
    : 1;
  const offerUpdate = cancelledOffer
    ? await env.DB.prepare(`
        UPDATE "ServiceOffer"
        SET "price"=?,"message"=?,"status"='PENDING',"createdAt"=?,
            "respondedAt"=NULL,"expiresAt"=?,"attempts"=?,"isFavoriteDriver"=?
        WHERE "id"=? AND "status"='DRIVER_CANCELLED'
      `).bind(
        price,
        'Despacho automático',
        now.toISOString(),
        expiresAt.toISOString(),
        offerAttempt,
        isFavorite ? 1 : 0,
        offerId,
      ).run()
    : await env.DB.prepare(`
        INSERT OR IGNORE INTO "ServiceOffer"
          ("id","serviceRequestId","providerId","price","message","status","createdAt","expiresAt","attempts","isFavoriteDriver")
        VALUES (?,?,?,?,?,?,?,?,?,?)
      `).bind(
        offerId, ride.id, candidate.id, price, 'Despacho automático', 'PENDING',
        now.toISOString(), expiresAt.toISOString(), offerAttempt, isFavorite ? 1 : 0,
      ).run();
  if (offerUpdate.meta.changes !== 1) return false;

  const opened = await env.DB.prepare(`
    UPDATE "ServiceRequest" SET "status"='OFFERED',"updatedAt"=?
    WHERE "id"=? AND "status" IN ('PENDING','OFFERED') AND "providerId" IS NULL
  `).bind(now.toISOString(), ride.id).run();
  if (opened.meta.changes !== 1) {
    await env.DB.prepare(
      `UPDATE "ServiceOffer" SET "status"=?,"respondedAt"=?
       WHERE "id"=? AND "status"='PENDING'`,
    ).bind(
      cancelledOffer ? 'DRIVER_CANCELLED' : 'WITHDRAWN',
      new Date().toISOString(),
      offerId,
    ).run();
    return false;
  }

  await publishRideEvent(env.RIDE_ROOMS, `dispatch:${candidate.userId}`, 'service:dispatch', {
    serviceId: ride.id,
    offerId,
    offerAttempt,
    ...(isFavorite ? { isFavoriteDriver: true } : {}),
  });
  const originAddress = displayAddress(ride.originAddress, 'Embarque não informado');
  const destination = displayAddress(ride.destAddress, 'Destino não informado');
  const distanceToPickupKm = distanceKm(
    candidate.lat,
    candidate.lng,
    ride.originLat,
    ride.originLng,
  );
  const distanceTotalKm = ride.routeDistanceM && ride.routeDistanceM > 0
    ? ride.routeDistanceM / 1000
    : ride.destLat != null && ride.destLng != null
      ? distanceKm(ride.originLat, ride.originLng, ride.destLat, ride.destLng)
      : null;
  await notify(candidate.userId, {
    type: 'DISPATCH',
    title: isFavorite ? 'Nova corrida do seu favorito' : 'Nova corrida disponível',
    body: `R$ ${price.toFixed(2)} · ${distanceToPickupKm.toFixed(1)} km até embarque`,
    serviceId: ride.id,
    amount: price,
    dedupeKey: offerAttempt === 1
      ? `DISPATCH:${offerId}`
      : `DISPATCH:${offerId}:${offerAttempt}`,
    metadata: {
      offerId,
      offerAttempt,
      destination,
      originAddress,
      distanceToPickupKm,
      distanceTotalKm,
      expiresAt: expiresAt.toISOString(),
      isFavoriteDriver: isFavorite,
    },
    extraData: {
      type: 'DISPATCH',
      serviceId: ride.id,
      offerId,
      offerAttempt: String(offerAttempt),
      amount: price.toFixed(2),
      originAddress,
      destination,
      distanceToPickupKm: distanceToPickupKm.toFixed(1),
      distanceTotalKm: distanceTotalKm?.toFixed(1) ?? '',
      expiresAt: expiresAt.toISOString(),
      ...(isFavorite ? { isFavoriteDriver: 'true' } : {}),
    },
  });
  return true;
}

export async function dispatchRideToDrivers(
  env: DispatchEnv,
  serviceId: string,
  notify: Notify,
  options: {
    fallbackOnly?: boolean;
    broadcastNearby?: boolean;
    scheduleBroadcast?: ScheduleTask;
  } = {},
): Promise<number> {
  const ride = await rideForDispatch(env, serviceId);
  if (!ride || !['PENDING', 'OFFERED'].includes(ride.status) || ride.providerId) return 0;
  if (ride.expiresAt && Date.parse(ride.expiresAt) <= Date.now()) return 0;
  const broadcastNearby = options.broadcastNearby === true;
  if (!broadcastNearby && await pendingOfferExists(env, ride)) return 0;
  if (!broadcastNearby && ride.preferredProviderId && options.scheduleBroadcast) {
    const requestCreatedAt = Date.parse(ride.createdAt);
    if (Number.isFinite(requestCreatedAt)) {
      const delayMs = Math.max(
        0,
        requestCreatedAt + PRIORITY_DISPATCH_WINDOW_MS - Date.now(),
      );
      const task = new Promise<void>((resolve) => {
        setTimeout(resolve, delayMs);
      }).then(() => dispatchRideToDrivers(env, ride.id, notify, { broadcastNearby: true }));
      options.scheduleBroadcast(task);
    }
  }

  const candidates = await candidatesForRide(env, ride);
  const alreadyOffered = await priorProviderIds(env, ride.id);
  const eligible = candidates.filter((candidate) =>
    !alreadyOffered.has(candidate.id) &&
    (broadcastNearby || !options.fallbackOnly || !ride.preferredProviderId || candidate.id !== ride.preferredProviderId),
  );

  if (!broadcastNearby && !options.fallbackOnly && ride.preferredProviderId) {
    const favoriteCandidate = eligible.find((candidate) => candidate.id === ride.preferredProviderId);
    if (favoriteCandidate && await createOffer(env, ride, favoriteCandidate, true, notify)) return 1;
    await favoriteInfo(env, ride, notify);
  }

  let fallbackCandidates = eligible;
  if (!broadcastNearby && ride.preferredProviderId) {
    const connected = await connectedProviderIds(env, ride.preferredProviderId);
    const networkCandidates = eligible.filter((candidate) => connected.has(candidate.id));
    if (networkCandidates.length === 0) return 0;
    fallbackCandidates = networkCandidates;
  }

  if (ride.preferredProviderId && !broadcastNearby) {
    const firstEligible = fallbackCandidates[0];
    if (!firstEligible) return 0;
    return await createOffer(env, ride, firstEligible, false, notify, true) ? 1 : 0;
  }

  let created = 0;
  const batchSize = broadcastNearby ? MAX_NEARBY_DISPATCH_BATCH : MAX_DISPATCH_BATCH;
  for (const candidate of fallbackCandidates.slice(0, batchSize)) {
    if (await createOffer(env, ride, candidate, false, notify)) created += 1;
  }
  return created;
}

export async function processDriverDispatchMaintenance(
  env: DispatchEnv,
  notify: Notify,
  scheduleBroadcast?: ScheduleTask,
): Promise<void> {
  const now = new Date().toISOString();
  const priorityCutoff = new Date(Date.now() - PRIORITY_DISPATCH_WINDOW_MS).toISOString();
  const priorityRides = await env.DB.prepare(`
    SELECT ride."id"
    FROM "ServiceRequest" ride
    WHERE ride."preferredProviderId" IS NOT NULL
      AND ride."createdAt"<=?
      AND ride."status" IN ('PENDING','OFFERED') AND ride."providerId" IS NULL
    ORDER BY ride."createdAt" ASC
    LIMIT 100
  `).bind(priorityCutoff).all<{ id: string }>();

  for (const ride of priorityRides.results ?? []) {
    await env.DB.prepare(`
      UPDATE "ServiceOffer"
      SET "expiresAt"=(
        SELECT request."expiresAt" FROM "ServiceRequest" request
        WHERE request."id"="ServiceOffer"."serviceRequestId"
      )
      WHERE "serviceRequestId"=? AND "isFavoriteDriver"=1
        AND "status"='PENDING' AND "expiresAt"<=?
    `).bind(ride.id, now).run();
    await dispatchRideToDrivers(env, ride.id, notify, { broadcastNearby: true });
  }

  const expiredOffers = await env.DB.prepare(`
    SELECT offer."id",offer."serviceRequestId",offer."providerId",provider."userId"
    FROM "ServiceOffer" offer
    JOIN "ServiceRequest" ride ON ride."id"=offer."serviceRequestId"
    JOIN "Provider" provider ON provider."id"=offer."providerId"
    WHERE offer."status"='PENDING' AND offer."expiresAt" IS NOT NULL
      AND offer."expiresAt"<=? AND ride."status" IN ('PENDING','OFFERED')
    ORDER BY offer."expiresAt" ASC
    LIMIT 200
  `).bind(now).all<{ id: string; serviceRequestId: string; providerId: string; userId: string }>();

  const expiredOfferUpdates: Array<typeof expiredOffers.results[number]> = [];
  const expiredOfferRows = expiredOffers.results ?? [];
  for (let offset = 0; offset < expiredOfferRows.length; offset += 20) {
    const batch = await Promise.all(expiredOfferRows.slice(offset, offset + 20).map(async (offer) => {
      const updated = await env.DB.prepare(`
        UPDATE "ServiceOffer" SET "status"='WITHDRAWN',"respondedAt"=?
        WHERE "id"=? AND "status"='PENDING' AND "expiresAt"<=?
      `).bind(now, offer.id, now).run();
      return updated.meta.changes === 1 ? offer : null;
    }));
    expiredOfferUpdates.push(...batch.filter((offer): offer is typeof expiredOfferRows[number] => offer !== null));
  }

  for (const offer of expiredOfferUpdates) {
    await publishRideEvent(env.RIDE_ROOMS, `dispatch:${offer.userId}`, 'service:status', {
      serviceId: offer.serviceRequestId,
      status: 'OFFER_EXPIRED',
      offerId: offer.id,
    });
    await notify(offer.userId, {
      type: 'DISPATCH_CANCELLED',
      title: 'Oferta encerrada',
      body: 'O prazo para aceitar esta corrida terminou.',
      serviceId: offer.serviceRequestId,
      dedupeKey: `DISPATCH_EXPIRED:${offer.id}`,
      metadata: { offerId: offer.id },
      extraData: { type: 'DISPATCH_CANCELLED', serviceId: offer.serviceRequestId, offerId: offer.id },
    });
  }

  const expiredRides = await env.DB.prepare(`
    SELECT "id","clientId","suggestedPrice","finalAmount"
    FROM "ServiceRequest"
    WHERE "status" IN ('PENDING','OFFERED') AND "providerId" IS NULL
      AND "expiresAt" IS NOT NULL AND "expiresAt"<=?
    ORDER BY "expiresAt" ASC
    LIMIT 100
  `).bind(now).all<{ id: string; clientId: string; suggestedPrice: number | null; finalAmount: number | null }>();

  const expiredRideRows = expiredRides.results ?? [];
  const closedRides: typeof expiredRideRows = [];
  for (let offset = 0; offset < expiredRideRows.length; offset += 10) {
    const batch = await Promise.all(expiredRideRows.slice(offset, offset + 10).map(async (ride) => {
      const closed = await env.DB.prepare(`
        UPDATE "ServiceRequest" SET "status"='CANCELLED',"cancellationReason"='NO_DRIVER_FOUND',"updatedAt"=?
        WHERE "id"=? AND "status" IN ('PENDING','OFFERED') AND "providerId" IS NULL
      `).bind(now, ride.id).run();
      return closed.meta.changes === 1 ? ride : null;
    }));
    closedRides.push(...batch.filter((ride): ride is typeof expiredRideRows[number] => ride !== null));
  }

  for (const ride of closedRides) {
    const pending = await env.DB.prepare(`
      SELECT offer."id",provider."userId" FROM "ServiceOffer" offer
      JOIN "Provider" provider ON provider."id"=offer."providerId"
      WHERE offer."serviceRequestId"=? AND offer."status"='PENDING'
    `).bind(ride.id).all<{ id: string; userId: string }>();
    await env.DB.prepare(`
      UPDATE "ServiceOffer" SET "status"='WITHDRAWN',"respondedAt"=?
      WHERE "serviceRequestId"=? AND "status"='PENDING'
    `).bind(now, ride.id).run();
    await Promise.all((pending.results ?? []).map(async (offer) => {
      await publishRideEvent(env.RIDE_ROOMS, `dispatch:${offer.userId}`, 'service:status', {
        serviceId: ride.id,
        status: 'CANCELLED',
        offerId: offer.id,
      });
      await notify(offer.userId, {
        type: 'DISPATCH_CANCELLED',
        title: 'Corrida encerrada',
        body: 'A solicitação do passageiro expirou e não está mais disponível.',
        serviceId: ride.id,
        dedupeKey: `DISPATCH_RIDE_EXPIRED:${offer.id}`,
        metadata: { offerId: offer.id },
        extraData: { type: 'DISPATCH_CANCELLED', serviceId: ride.id, offerId: offer.id },
      });
    }));
    await publishRideEvent(env.RIDE_ROOMS, ride.id, 'service:status', {
      serviceId: ride.id,
      status: 'CANCELLED',
    });
    await notify(ride.clientId, {
      type: 'RIDE_NO_DRIVER',
      title: 'Não encontramos um motorista',
      body: 'A solicitação expirou. Você pode pedir uma nova corrida.',
      serviceId: ride.id,
      amount: Number(ride.finalAmount ?? ride.suggestedPrice ?? 0),
      dedupeKey: `RIDE_NO_DRIVER:${ride.id}`,
    });
  }

  const openRides = await env.DB.prepare(`
    SELECT "id" FROM "ServiceRequest"
    WHERE "status" IN ('PENDING','OFFERED') AND "providerId" IS NULL
      AND ("expiresAt" IS NULL OR "expiresAt">?)
    ORDER BY "createdAt" ASC
    LIMIT 100
  `).bind(now).all<{ id: string }>();
  for (const ride of openRides.results ?? []) {
    await dispatchRideToDrivers(env, ride.id, notify, {
      fallbackOnly: true,
      scheduleBroadcast,
    });
  }
}
