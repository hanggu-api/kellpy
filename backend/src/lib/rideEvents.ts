// Contrato estrutural mínimo do namespace de Durable Objects. Declarado localmente
// porque este arquivo é compilado tanto pelo tsconfig do Node quanto pelo do Worker,
// e o tipo global DurableObjectNamespace só existe via @cloudflare/workers-types.
export interface RideRoomStub {
  fetch(request: Request): Promise<Response>;
}

export interface RideRoomNamespace {
  idFromName(name: string): unknown;
  get(id: unknown): RideRoomStub;
}

export async function publishRideEvent(
  rooms: RideRoomNamespace,
  roomName: string,
  event: string,
  data: Record<string, unknown>,
): Promise<void> {
  try {
    const room = rooms.get(rooms.idFromName(roomName));
    await room.fetch(new Request('https://ride-room/publish', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ event, data }),
    }));
  } catch {
    // Mobile clients retain polling as a fallback if realtime delivery is unavailable.
  }
}