import { WebSocketServer, WebSocket } from 'ws';
import { Server, IncomingMessage } from 'http';
import logger from './logger';
import { verifyTokenAsync } from './auth';
import { prisma } from './prisma';

export interface WsClient {
  ws: WebSocket;
  userId: string;
  role: string;
  serviceId?: string;
}

class LiveHub {
  private wss?: WebSocketServer;
  private clients = new Map<WebSocket, WsClient>();
  private serviceRooms = new Map<string, Set<WebSocket>>();

  attach(server: Server): void {
    this.wss = new WebSocketServer({ noServer: true, maxPayload: 16 * 1024 });
    server.on('upgrade', (request, socket, head) => {
      const pathname = new URL(request.url ?? '/', 'http://localhost').pathname;
      if (pathname !== '/ws' && pathname !== '/ws/dispatch') return;
      this.wss?.handleUpgrade(request, socket, head, (ws) => {
        this.wss?.emit('connection', ws, request);
      });
    });
    logger.info('WebSocket server attached on /ws and /ws/dispatch');

    this.wss.on('connection', async (ws: WebSocket, req: IncomingMessage) => {
      ws.on('error', (err: Error) => {
        logger.error('WS error', { error: err.message });
      });
      const url = new URL(req.url ?? '/ws', 'http://localhost');
      const token = url.searchParams.get('token');
      if (!token) {
        ws.close(1008, 'Token não informado');
        return;
      }

      let auth;
      try {
        auth = await verifyTokenAsync(token);
      } catch {
        ws.close(1008, 'Token inválido');
        return;
      }

      let user;
      try {
        user = await prisma.user.findUnique({
          where: { id: auth.userId },
          select: { active: true, role: true, sessionVersion: true },
        });
      } catch (error) {
        logger.error('WS session validation failed', {
          userId: auth.userId,
          error: error instanceof Error ? error.message : 'unknown error',
        });
        ws.close(1011, 'Servico indisponivel');
        return;
      }
      if (!user || !user.active || user.sessionVersion !== auth.sessionVersion) {
        ws.close(1008, 'Sessão inválida ou expirada');
        return;
      }

      const userId = auth.userId;
      const role = user.role;
      const serviceId = url.searchParams.get('serviceId');
      const dispatchChannel = url.pathname === '/ws/dispatch' ||
        url.searchParams.get('channel') === 'dispatch';
      if (
        (url.pathname === '/ws/dispatch' && url.searchParams.get('channel') !== 'dispatch') ||
        (dispatchChannel && (role !== 'PROVIDER' || serviceId !== null))
      ) {
        ws.close(1008, 'Despacho reservado a motoristas');
        return;
      }

      if (serviceId && role !== 'ADMIN') {
        try {
          const service = await prisma.serviceRequest.findUnique({
            where: { id: serviceId },
            select: { clientId: true, provider: { select: { userId: true } } },
          });
          if (!service || (service.clientId !== userId && service.provider?.userId !== userId)) {
            ws.close(1008, 'Acesso negado à corrida');
            return;
          }
        } catch {
          ws.close(1011, 'Servico indisponivel');
          return;
        }
      }
      // A conexão pode fechar enquanto as consultas de autorização estão em andamento.
      if (ws.readyState !== WebSocket.OPEN) return;

      logger.info('WS Client connected', {
        userId: userId || '(anon)',
        role: role || '(none)',
        serviceId: serviceId || '(none)',
        channel: dispatchChannel ? 'dispatch' : 'service',
        userAgent: req.headers['user-agent'],
      });

      this.clients.set(ws, { ws, userId, role, serviceId: serviceId ?? undefined });

      // Keep the connection active through reverse proxies that close idle
      // WebSockets after roughly one minute.
      const heartbeat = setInterval(() => {
        if (ws.readyState === WebSocket.OPEN) ws.ping();
      }, 25_000);
      heartbeat.unref?.();

      if (serviceId) {
        const room = this.serviceRooms.get(serviceId) ?? new Set<WebSocket>();
        room.add(ws);
        this.serviceRooms.set(serviceId, room);
        logger.debug('WS joined service room', { serviceId });
      }

      ws.on('message', (data: Buffer) => {
        let parsed;
        try {
          parsed = JSON.parse(data.toString());
        } catch {
          logger.error('WS message parse error', { raw: data.toString().slice(0, 100) });
          return;
        }
        logger.debug('WS message received', {
          userId,
          event: typeof parsed?.event === 'string' ? parsed.event : '(unknown)',
        });
        if (parsed?.event === 'ping' || parsed?.type === 'ping') {
          ws.send(JSON.stringify({ event: 'pong', data: { timestamp: Date.now() } }));
        }
      });

      ws.on('close', (code: number, reason: Buffer) => {
        clearInterval(heartbeat);
        logger.info('WS Client disconnected', { userId, code, reason: reason.toString() });
        this.clients.delete(ws);
        if (serviceId) {
          const room = this.serviceRooms.get(serviceId);
          room?.delete(ws);
          if (room?.size === 0) this.serviceRooms.delete(serviceId);
        }
      });

    });
  }

  sendToService(serviceId: string, event: string, data: unknown): void {
    const room = this.serviceRooms.get(serviceId);
    if (!room || room.size === 0) {
      logger.debug('No clients in room for service', { serviceId, event });
      return;
    }
    const payload = JSON.stringify({ event, data });
    let sent = 0;
    for (const ws of room) {
      if (ws.readyState === WebSocket.OPEN) {
        ws.send(payload);
        sent++;
      }
    }
    logger.debug('WS broadcast to service', { serviceId, event, recipients: sent });
  }

  sendToUser(userId: string, event: string, data: unknown): void {
    const payload = JSON.stringify({ event, data });
    let sent = 0;
    for (const client of this.clients.values()) {
      if (client.userId === userId && client.ws.readyState === WebSocket.OPEN) {
        client.ws.send(payload);
        sent++;
      }
    }
    logger.debug('WS sent to user', { userId, event, recipients: sent });
  }

  sendToUsers(messages: Array<{ userId: string; event: string; data: unknown }>): void {
    const payloadsByUser = new Map<string, string[]>();
    for (const { userId, event, data } of messages) {
      const payloads = payloadsByUser.get(userId) ?? [];
      payloads.push(JSON.stringify({ event, data }));
      payloadsByUser.set(userId, payloads);
    }

    let sent = 0;
    for (const client of this.clients.values()) {
      if (client.ws.readyState !== WebSocket.OPEN) continue;
      const payloads = payloadsByUser.get(client.userId);
      if (!payloads) continue;
      for (const payload of payloads) {
        client.ws.send(payload);
        sent++;
      }
    }
    logger.debug('WS batch sent to users', { users: payloadsByUser.size, recipients: sent });
  }
}

export const liveHub = new LiveHub();
