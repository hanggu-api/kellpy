import { DurableObject } from 'cloudflare:workers';
import {
  isNewerLiveLocation,
  parseLiveLocationPoint,
  parseLiveLocationSnapshot,
  parseLiveLocationSocketEvent,
  signLiveLocationEffectsCallback,
  type LiveLocationPoint,
  type LiveLocationRole,
  type LiveLocationScopeType,
  type LiveLocationSocketMembership,
} from './lib/liveLocation';

type RoomEnv = { DB: D1Database; JWT_SECRET: string; SELF: Fetcher };

/** Limite igual ao `maxPayload: 16 * 1024` do `ws` do backend Express. */
const MAX_MESSAGE_BYTES = 16 * 1024;

type Membership = {
  serviceId: string | null;
  scopeType: LiveLocationScopeType;
  userId: string;
  role: string;
  channel: 'service' | 'dispatch';
};

type StoredLiveLocation = LiveLocationPoint & { userId: string };

export class RideRoom extends DurableObject<RoomEnv> {
  constructor(ctx: DurableObjectState, env: RoomEnv) {
    super(ctx, env);
  }

  /**
  * Rejeição de autorização: fechamos com 1008, como o `LiveHub` Express. O app
  * Flutter encerra a sessão apenas quando o motivo indica token/sessão inválidos;
  * bloqueios de associação à corrida não devem desconectar o usuário inteiro.
  * O socket nunca entra na sala, então não há exposição de dados.
   */
  private reject(reason: string): Response {
    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);
    this.ctx.acceptWebSocket(server);
    server.close(1008, reason.slice(0, 120));
    return new Response(null, { status: 101, webSocket: client });
  }

  private distanceMeters(a: StoredLiveLocation, b: StoredLiveLocation): number {
    const radius = 6_371_000;
    const toRadians = (value: number) => value * Math.PI / 180;
    const dLat = toRadians(b.lat - a.lat);
    const dLng = toRadians(b.lng - a.lng);
    const lat1 = toRadians(a.lat);
    const lat2 = toRadians(b.lat);
    const h = Math.sin(dLat / 2) ** 2 + Math.cos(lat1) * Math.cos(lat2) * Math.sin(dLng / 2) ** 2;
    return radius * 2 * Math.atan2(Math.sqrt(h), Math.sqrt(Math.max(0, 1 - h)));
  }

  /**
   * Hot path for GPS. The DO keeps only the latest point per participant and
   * persists only sampled history in D1.
   */
  private async ingestLocation(request: Request): Promise<Response> {
    let input: Record<string, unknown>;
    try {
      input = await request.json() as Record<string, unknown>;
    } catch {
      return new Response('payload invalido', { status: 400 });
    }
    const trackingId =
      typeof input.trackingId === 'string'
        ? input.trackingId
        : typeof input.serviceId === 'string'
          ? input.serviceId
          : '';
    const scopeType: LiveLocationScopeType =
      input.scopeType === 'STORE_DELIVERY' ? 'STORE_DELIVERY' : 'RIDE';
    const userId = typeof input.userId === 'string' ? input.userId : '';
    const parsedPoint = parseLiveLocationPoint({
      ...input,
      scopeType,
      trackingId,
    });
    if (!userId || !parsedPoint) {
      return new Response('localizacao invalida', { status: 400 });
    }
    return Response.json(await this.ingestPoint(parsedPoint, userId, false));
  }

  private async ingestPoint(
    parsedPoint: LiveLocationPoint,
    userId: string,
    persistInD1: boolean,
    sourceSocket?: WebSocket,
  ): Promise<Record<string, unknown>> {
    const point: StoredLiveLocation = { ...parsedPoint, userId };
    if (point.scopeType === 'RIDE' && point.role === 'PROVIDER') {
      const ride = await this.env.DB.prepare(
        'SELECT "status" FROM "ServiceRequest" WHERE "id"=?',
      )
        .bind(point.trackingId)
        .first<{ status: string }>();
      if (ride?.status === 'ARRIVED') {
        return {
          accepted: false,
          duplicate: false,
          frozen: true,
          reason: 'arrival_location_frozen',
          shouldPersist: false,
          locationStatePersisted: false,
          recommendedIntervalSeconds: 30,
          historyPersisted: false,
        };
      }
    }
    const key = `location:${point.role}`;
    const previous = await this.ctx.storage.get<StoredLiveLocation>(key);
    if (!isNewerLiveLocation(point, previous ?? null)) {
      const duplicate =
        previous?.streamId === point.streamId &&
        previous.sequence === point.sequence &&
        previous.capturedAt === point.capturedAt &&
        previous.lat === point.lat &&
        previous.lng === point.lng;
      return {
        accepted: false,
        duplicate,
        shouldPersist: false,
        locationStatePersisted: false,
        recommendedIntervalSeconds: 5,
        historyPersisted: false,
      };
    }
    await this.ctx.storage.put(key, point);
    const provider = point.role === 'PROVIDER' ? point : previous;
    const client = point.role === 'CLIENT'
      ? point
      : await this.ctx.storage.get<StoredLiveLocation>('location:CLIENT');
    const close =
      point.scopeType === 'RIDE' &&
      provider != null &&
      client != null &&
      this.distanceMeters(provider, client) <= 1_000;
    const capturedAtMs = Date.parse(point.capturedAt);
    const lastPersisted = await this.ctx.storage.get<number>(
      `lastPersistedAt:${point.role}`,
    );
    const shouldPersist =
      lastPersisted == null || capturedAtMs - lastPersisted >= 5_000;
    if (shouldPersist) {
      await this.ctx.storage.put(
        `lastPersistedAt:${point.role}`,
        capturedAtMs,
      );
    }
    let historyPersisted = false;
    let locationStatePersisted = false;
    if (persistInD1) {
      try {
        const receivedAt = new Date().toISOString();
        if (point.scopeType === 'RIDE') {
          if (point.role === 'PROVIDER') {
            const provider = await this.env.DB.prepare(
              'SELECT "id" FROM "Provider" WHERE "userId"=?',
            )
              .bind(userId)
              .first<{ id: string }>();
            if (!provider) throw new Error('provider record not found');
            const locationUpdate = await this.env.DB.prepare(
              `INSERT INTO "ProviderLocation" ("id","providerId","lat","lng","heading","speedKmh","updatedAt")
               SELECT ?,?,?,?,?,?,?
               WHERE NOT EXISTS (
                 SELECT 1 FROM "ServiceRequest" WHERE "id"=? AND "status"='ARRIVED'
               )
               ON CONFLICT("providerId") DO UPDATE SET "lat"=excluded."lat","lng"=excluded."lng","heading"=excluded."heading","speedKmh"=excluded."speedKmh","updatedAt"=excluded."updatedAt"`,
            )
              .bind(
                crypto.randomUUID(),
                provider.id,
                point.lat,
                point.lng,
                point.headingDeg ?? null,
                point.speedMps == null ? null : point.speedMps * 3.6,
                point.capturedAt,
                point.trackingId,
              )
              .run();
            if (locationUpdate.meta.changes !== 1) {
              if (previous == null) {
                await this.ctx.storage.delete(key);
              } else {
                await this.ctx.storage.put(key, previous);
              }
              if (shouldPersist) {
                if (lastPersisted == null) {
                  await this.ctx.storage.delete(`lastPersistedAt:${point.role}`);
                } else {
                  await this.ctx.storage.put(
                    `lastPersistedAt:${point.role}`,
                    lastPersisted,
                  );
                }
              }
              return {
                accepted: false,
                duplicate: false,
                frozen: true,
                reason: 'arrival_location_frozen',
                shouldPersist: false,
                locationStatePersisted: false,
                recommendedIntervalSeconds: 30,
                historyPersisted: false,
              };
            }
            locationStatePersisted = true;
          }
          if (shouldPersist) {
            await this.env.DB.prepare(
              'INSERT OR IGNORE INTO "RideLocation" ("id","serviceRequestId","userId","role","lat","lng","capturedAt","receivedAt") VALUES (?,?,?,?,?,?,?,?)',
            )
              .bind(
                crypto.randomUUID(),
                point.trackingId,
                userId,
                point.role,
                point.lat,
                point.lng,
                point.capturedAt,
                receivedAt,
              )
              .run();
            historyPersisted = true;
          }
        } else {
          await this.env.DB.prepare(
            'INSERT INTO "StoreDeliveryCourierLocation" ("courierId","lat","lng","updatedAt") VALUES (?,?,?,?) ON CONFLICT("courierId") DO UPDATE SET "lat"=excluded."lat","lng"=excluded."lng","updatedAt"=excluded."updatedAt"',
          )
            .bind(userId, point.lat, point.lng, point.capturedAt)
            .run();
          historyPersisted = true;
          locationStatePersisted = true;
        }
      } catch (error) {
        if (shouldPersist && !historyPersisted) {
          if (lastPersisted == null) {
            await this.ctx.storage.delete(`lastPersistedAt:${point.role}`);
          } else {
            await this.ctx.storage.put(
              `lastPersistedAt:${point.role}`,
              lastPersisted,
            );
          }
        }
        if (
          point.scopeType === 'RIDE' &&
          point.role === 'PROVIDER' &&
          !locationStatePersisted
        ) {
          if (previous == null) {
            await this.ctx.storage.delete(key);
          } else {
            await this.ctx.storage.put(key, previous);
          }
        }
        console.error('WebSocket location persistence failed', {
          scopeType: point.scopeType,
          role: point.role,
          error: error instanceof Error ? error.name : 'unknown',
        });
      }
    }
    let sideEffectsQueued = false;
    if (
      persistInD1 &&
      locationStatePersisted &&
      ((point.scopeType === 'RIDE' && point.role === 'PROVIDER') ||
        point.scopeType === 'STORE_DELIVERY')
    ) {
      try {
        const body = JSON.stringify({
          scopeType: point.scopeType,
          trackingId: point.trackingId,
          userId,
        });
        const timestamp = Date.now().toString();
        const signature = await signLiveLocationEffectsCallback(
          this.env.JWT_SECRET,
          timestamp,
          body,
        );
        const callback = await this.env.SELF.fetch(
          new Request('https://internal/live-location-effects', {
            method: 'POST',
            headers: {
              'content-type': 'application/json',
              'x-live-location-timestamp': timestamp,
              'x-live-location-signature': signature,
            },
            body,
          }),
        );
        sideEffectsQueued = callback.ok;
        if (!callback.ok) {
          console.error('Live-location callback rejected', {
            scopeType: point.scopeType,
            status: callback.status,
          });
        }
      } catch (error) {
        console.error('Live-location callback unavailable', {
          scopeType: point.scopeType,
          error: error instanceof Error ? error.name : 'unknown',
        });
      }
    }
    const response = {
      accepted: true,
      recommendedIntervalSeconds: close ? 1 : 5,
      shouldPersist,
      historyPersisted,
      locationStatePersisted,
      sideEffectsQueued,
      close,
      latest: point,
    };
    const event = JSON.stringify({
      event: 'location:update',
      data: {
        ...point,
        ...(point.scopeType === 'RIDE'
          ? { serviceId: point.trackingId }
          : { orderId: point.trackingId }),
        receivedAt: new Date().toISOString(),
        recommendedIntervalSeconds: response.recommendedIntervalSeconds,
      },
    });
    if (
      point.scopeType !== 'RIDE' ||
      point.role !== 'PROVIDER' ||
      locationStatePersisted
    ) {
      for (const peer of this.ctx.getWebSockets()) {
        if (peer !== sourceSocket && peer.readyState === WebSocket.OPEN) {
          peer.send(event);
        }
      }
    }
    return response;
  }

  private async verifyMembership(request: Request, url: URL): Promise<Membership | Response> {
    const serviceId = url.searchParams.get('serviceId')?.trim() ?? '';
    const channel = url.searchParams.get('channel') === 'dispatch' ? 'dispatch' : 'service';
    const requestedScope = url.searchParams.get('scopeType') ?? 'RIDE';
    if (requestedScope !== 'RIDE' && requestedScope !== 'STORE_DELIVERY') {
      return new Response('tipo de rastreamento invalido', { status: 400 });
    }
    const scopeType: LiveLocationScopeType = requestedScope;
    const token = request.headers.get('Authorization')?.replace(/^Bearer\s+/i, '')
      ?? url.searchParams.get('token')
      ?? undefined;
    if ((!serviceId && channel === 'service') || !token) return new Response('serviceId e token obrigatorios', { status: 400 });
    const secret = this.env.JWT_SECRET;
    if (!secret) return new Response('JWT_SECRET nao configurado', { status: 500 });
    const [encodedHeader, encodedPayload, encodedSignature] = token.split('.');
    if (!encodedHeader || !encodedPayload || !encodedSignature) return this.reject('Token invalido');
    const toBytes = (value: string): Uint8Array<ArrayBuffer> => {
      const normalized = value.replace(/-/g, '+').replace(/_/g, '/') + '='.repeat((4 - value.length % 4) % 4);
      const binary = atob(normalized);
      const bytes = new Uint8Array(binary.length);
      for (let index = 0; index < binary.length; index += 1) bytes[index] = binary.charCodeAt(index);
      return bytes;
    };
    try {
      const key = await crypto.subtle.importKey('raw', new TextEncoder().encode(secret), { name: 'HMAC', hash: 'SHA-256' }, false, ['verify']);
      const valid = await crypto.subtle.verify({ name: 'HMAC', hash: 'SHA-256' }, key, toBytes(encodedSignature), new TextEncoder().encode(`${encodedHeader}.${encodedPayload}`));
      if (!valid) return this.reject('Token invalido');
      const claims = JSON.parse(new TextDecoder().decode(toBytes(encodedPayload))) as { sub?: string; userId?: string; role?: string; exp?: number };
      const userId = claims.sub ?? claims.userId;
      const role = claims.role ?? 'CLIENT';
      if (!userId) return this.reject('Token invalido');
      if (claims.exp && claims.exp * 1000 < Date.now()) return this.reject('Sessao expirada');
      // Espelha a checagem do backend Express: usuário inativo não mantém socket vivo.
      const stored = await this.env.DB.prepare('SELECT "active","role" FROM "User" WHERE "id"=?').bind(userId).first<{ active: number; role: string }>();
      if (!stored?.active) return this.reject('Sessao invalida ou expirada');
      if (channel === 'dispatch') {
        if (stored.role !== 'PROVIDER') return this.reject('Despacho reservado a motoristas');
        return { serviceId: null, scopeType: 'RIDE', userId, role: stored.role, channel };
      }
      if (scopeType === 'STORE_DELIVERY') {
        const order = await this.env.DB.prepare(
          'SELECT "userId","status" FROM "StoreOrder" WHERE "id"=?',
        )
          .bind(serviceId)
          .first<{ userId: string; status: string }>();
        if (!order || order.status !== 'OUT_FOR_DELIVERY') {
          return this.reject('Pedido nao esta em entrega');
        }
        if (stored.role === 'CLIENT' && order.userId === userId) {
          return { serviceId, scopeType, userId, role: 'CLIENT', channel };
        }
        if (stored.role === 'DELIVERY_DRIVER') {
          const assignment = await this.env.DB.prepare(
            'SELECT "id" FROM "StoreDeliveryAssignment" WHERE "orderId"=? AND "courierId"=? AND "status"=? LIMIT 1',
          )
            .bind(serviceId, userId, 'PICKED_UP')
            .first<{ id: string }>();
          if (assignment) {
            return {
              serviceId,
              scopeType,
              userId,
              role: 'DELIVERY_DRIVER',
              channel,
            };
          }
        }
        return this.reject('Acesso negado ao pedido');
      }
      const service = await this.env.DB.prepare('SELECT "clientId","providerId" FROM "ServiceRequest" WHERE "id"=?').bind(serviceId).first<{ clientId: string; providerId: string | null }>();
      if (!service) return this.reject('Corrida nao encontrada');
      if (role === 'ADMIN' || stored.role === 'ADMIN') return { serviceId, scopeType, userId, role: 'ADMIN', channel };
      // Mesma regra do `LiveHub`: só o passageiro da corrida e o motorista já
      // atribuído entram na sala. Oferta pendente NÃO dá acesso — o motorista
      // descobre o aceite pelo polling de `/services`, e aceitar oferta aqui
      // abriria sala para qualquer motorista com oferta na mesma corrida.
      if (service.clientId === userId) return { serviceId, scopeType, userId, role: stored.role, channel };
      if (service.providerId) {
        const owner = await this.env.DB.prepare('SELECT "userId" FROM "Provider" WHERE "id"=?').bind(service.providerId).first<{ userId: string }>();
        if (owner?.userId === userId) return { serviceId, scopeType, userId, role: stored.role, channel };
      }
      return this.reject('Acesso negado a corrida');
    } catch {
      return this.reject('Token invalido');
    }
  }

  /**
   * Publica um evento do servidor para todos os sockets da sala da corrida.
   * Chamado pelo Worker via `stub.fetch` depois de cada mudança de estado.
   * Sem isto o app Flutter só descobre mudanças por polling de 3s, e eventos
   * como `service:status` nunca chegariam — a tela rely no WS para avisos.
   */
  async publish(request: Request): Promise<Response> {
    let payload: { event?: string; data?: Record<string, unknown> };
    try {
      payload = (await request.json()) as { event?: string; data?: Record<string, unknown> };
    } catch {
      return new Response('payload invalido', { status: 400 });
    }
    const event = payload.event;
    if (!event) return new Response('evento obrigatorio', { status: 400 });
    const message = JSON.stringify({ event, data: payload.data ?? {} });
    let delivered = 0;
    for (const peer of this.ctx.getWebSockets()) {
      if (peer.readyState === WebSocket.OPEN) {
        peer.send(message);
        delivered += 1;
      }
    }
    return Response.json({ delivered });
  }

  async fetch(request: Request): Promise<Response> {
    const url = new URL(request.url);
    if (url.pathname === '/location' && request.method === 'POST') return this.ingestLocation(request);
    if (url.pathname === '/publish' && request.method === 'POST') return this.publish(request);
    if (request.headers.get('Upgrade')?.toLowerCase() !== 'websocket') {
      return new Response('WebSocket upgrade required', { status: 426 });
    }
    const membership = await this.verifyMembership(request, url);
    if (membership instanceof Response) return membership;
    const serviceId = membership.serviceId;
    let arrivedAt: string | null = null;
    if (membership.scopeType === 'RIDE' && serviceId != null) {
      const ride = await this.env.DB.prepare(
        'SELECT "status","arrivedAt" FROM "ServiceRequest" WHERE "id"=?',
      )
        .bind(serviceId)
        .first<{ status: string; arrivedAt: string | null }>();
      if (ride?.status === 'ARRIVED' && ride.arrivedAt) {
        arrivedAt = ride.arrivedAt;
      }
    }
    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);
    this.ctx.acceptWebSocket(server);
    server.serializeAttachment({
      userId: membership.userId,
      serviceId: membership.serviceId,
      scopeType: membership.scopeType,
      role: membership.role,
      channel: membership.channel,
    });
    if (serviceId != null && membership.channel === 'service') {
      const locationRoles: LiveLocationRole[] =
        membership.scopeType === 'RIDE'
          ? ['CLIENT', 'PROVIDER']
          : ['DELIVERY_DRIVER'];
      const locations = (
        await Promise.all(
          locationRoles.map((role) =>
            this.ctx.storage.get<StoredLiveLocation>(`location:${role}`),
          ),
        )
      )
        .filter((location): location is StoredLiveLocation => location != null)
        .filter(
          (location) =>
            parseLiveLocationSnapshot(
              location,
              membership.scopeType,
              serviceId,
              arrivedAt,
            ) != null,
        );
      if (locations.length > 0) {
        server.send(JSON.stringify({
          event: 'location:snapshot',
          data: {
            scopeType: membership.scopeType,
            serviceId,
            orderId: membership.scopeType === 'STORE_DELIVERY'
              ? serviceId
              : undefined,
            locations,
          },
        }));
      }
    }
    return new Response(null, { status: 101, webSocket: client });
  }

  async webSocketMessage(socket: WebSocket, message: string | ArrayBuffer) {
    if (typeof message !== 'string' || message.length > MAX_MESSAGE_BYTES) return;
    let payload: Record<string, unknown>;
    try { payload = JSON.parse(message) as Record<string, unknown>; } catch { return; }
    const attachment = (() => { try { return socket.deserializeAttachment() as { userId?: string; serviceId?: string; scopeType?: string; role?: string; channel?: string } | null; } catch { return null; } })();
    // Confirmação ao próprio emissor: o app Flutter envia `ping` a cada 20s e
    // depende do retorno para saber que o canal está vivo.
    if (payload.event === 'ping' || payload.type === 'ping') {
      if (socket.readyState === WebSocket.OPEN) socket.send(JSON.stringify({ event: 'pong', data: { timestamp: Date.now() } }));
      return;
    }
    if (attachment?.channel === 'dispatch') return;
    if (payload.event === 'location:update') {
      const membership: LiveLocationSocketMembership | null =
        attachment?.channel === 'service' &&
        typeof attachment.serviceId === 'string' &&
        typeof attachment.userId === 'string' &&
        typeof attachment.role === 'string' &&
        (attachment.scopeType === 'RIDE' ||
          attachment.scopeType === 'STORE_DELIVERY')
          ? {
              serviceId: attachment.serviceId,
              userId: attachment.userId,
              role: attachment.role,
              scopeType: attachment.scopeType,
              channel: 'service' as const,
            }
          : null;
      const location = membership
        ? parseLiveLocationSocketEvent(payload, membership)
        : null;
      if (!membership || !location) {
        if (socket.readyState === WebSocket.OPEN) {
          const rawLocation =
            typeof payload.data === 'object' && payload.data !== null
              ? payload.data as Record<string, unknown>
              : {};
          socket.send(JSON.stringify({
            event: 'location:ack',
            data: {
              accepted: false,
              reason: 'invalid_location',
              streamId: rawLocation.streamId,
              sequence: rawLocation.sequence,
              capturedAt: rawLocation.capturedAt,
            },
          }));
        }
        return;
      }

      const result = await this.ingestPoint(
        location.point,
        location.userId,
        true,
        socket,
      );
      if (socket.readyState === WebSocket.OPEN) {
        socket.send(JSON.stringify({
          event: 'location:ack',
          data: {
            accepted: result.accepted,
            duplicate: result.duplicate ?? false,
            frozen: result.frozen ?? false,
            reason: result.reason,
            shouldPersist: result.shouldPersist ?? false,
            historyPersisted: result.historyPersisted ?? false,
            locationStatePersisted:
              result.locationStatePersisted ?? false,
            sideEffectsQueued: result.sideEffectsQueued ?? false,
            streamId: location.point.streamId,
            sequence: location.point.sequence,
            capturedAt: location.point.capturedAt,
            recommendedIntervalSeconds:
              result.recommendedIntervalSeconds ?? 5,
            serviceId: membership.serviceId,
            scopeType: membership.scopeType,
          },
        }));
      }
      return;
    }
    const event = JSON.stringify({ ...payload, userId: attachment?.userId, serviceId: attachment?.serviceId, scopeType: attachment?.scopeType, receivedAt: new Date().toISOString() });
    for (const peer of this.ctx.getWebSockets()) {
      if (peer !== socket && peer.readyState === WebSocket.OPEN) peer.send(event);
    }
  }

  webSocketClose() {}

  webSocketError() {}
}
