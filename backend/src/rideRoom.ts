import { DurableObject } from 'cloudflare:workers';

type RoomEnv = { DB: D1Database; JWT_SECRET: string };

/** Limite igual ao `maxPayload: 16 * 1024` do `ws` do backend Express. */
const MAX_MESSAGE_BYTES = 16 * 1024;

type Membership = { serviceId: string | null; userId: string; role: string; channel: 'service' | 'dispatch' };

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

  private async verifyMembership(request: Request, url: URL): Promise<Membership | Response> {
    const serviceId = url.searchParams.get('serviceId')?.trim() ?? '';
    const channel = url.searchParams.get('channel') === 'dispatch' ? 'dispatch' : 'service';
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
        return { serviceId: null, userId, role: stored.role, channel };
      }
      const service = await this.env.DB.prepare('SELECT "clientId","providerId" FROM "ServiceRequest" WHERE "id"=?').bind(serviceId).first<{ clientId: string; providerId: string | null }>();
      if (!service) return this.reject('Corrida nao encontrada');
      if (role === 'ADMIN' || stored.role === 'ADMIN') return { serviceId, userId, role: 'ADMIN', channel };
      // Mesma regra do `LiveHub`: só o passageiro da corrida e o motorista já
      // atribuído entram na sala. Oferta pendente NÃO dá acesso — o motorista
      // descobre o aceite pelo polling de `/services`, e aceitar oferta aqui
      // abriria sala para qualquer motorista com oferta na mesma corrida.
      if (service.clientId === userId) return { serviceId, userId, role: stored.role, channel };
      if (service.providerId) {
        const owner = await this.env.DB.prepare('SELECT "userId" FROM "Provider" WHERE "id"=?').bind(service.providerId).first<{ userId: string }>();
        if (owner?.userId === userId) return { serviceId, userId, role: stored.role, channel };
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
    if (url.pathname === '/publish' && request.method === 'POST') return this.publish(request);
    if (request.headers.get('Upgrade')?.toLowerCase() !== 'websocket') {
      return new Response('WebSocket upgrade required', { status: 426 });
    }
    const membership = await this.verifyMembership(request, url);
    if (membership instanceof Response) return membership;
    const pair = new WebSocketPair();
    const [client, server] = Object.values(pair);
    this.ctx.acceptWebSocket(server);
    server.serializeAttachment({ userId: membership.userId, serviceId: membership.serviceId, role: membership.role, channel: membership.channel });
    return new Response(null, { status: 101, webSocket: client });
  }

  webSocketMessage(socket: WebSocket, message: string | ArrayBuffer) {
    if (typeof message !== 'string' || message.length > MAX_MESSAGE_BYTES) return;
    let payload: Record<string, unknown>;
    try { payload = JSON.parse(message) as Record<string, unknown>; } catch { return; }
    const attachment = (() => { try { return socket.deserializeAttachment() as { userId?: string; serviceId?: string; role?: string; channel?: string } | null; } catch { return null; } })();
    // Confirmação ao próprio emissor: o app Flutter envia `ping` a cada 20s e
    // depende do retorno para saber que o canal está vivo.
    if (payload.event === 'ping' || payload.type === 'ping') {
      if (socket.readyState === WebSocket.OPEN) socket.send(JSON.stringify({ event: 'pong', data: { timestamp: Date.now() } }));
      return;
    }
    if (attachment?.channel === 'dispatch') return;
    const event = JSON.stringify({ ...payload, userId: attachment?.userId, serviceId: attachment?.serviceId, receivedAt: new Date().toISOString() });
    for (const peer of this.ctx.getWebSockets()) {
      if (peer !== socket && peer.readyState === WebSocket.OPEN) peer.send(event);
    }
  }

  webSocketClose() {}

  webSocketError() {}
}
