import 'dotenv/config';
import { prisma } from '../lib/prisma';
import { hashPassword } from '../lib/auth';
import { calculateFare } from '../lib/fare';
import { h3CellFor, haversineKm } from '../lib/geo';

const CAR_COUNT = Number(process.env.SIM_CAR_COUNT ?? 30);
const MOTO_COUNT = Number(process.env.SIM_MOTO_COUNT ?? 50);
const DRIVER_COUNT = CAR_COUNT + MOTO_COUNT;
const UPDATE_INTERVAL_MS = 5000;
const IMPERATRIZ = { lat: -5.5058, lng: -47.4537 };
const GOOGLE_KEY = process.env.SIM_USE_DIRECTIONS === 'true'
  ? process.env.GOOGLE_MAPS_API_KEY
  : undefined;
const CAR_MODELS = ['Fiat Mobi', 'Renault Kwid', 'Chevrolet Onix'];
const MOTO_MODELS = ['Honda CG 160', 'Yamaha Factor 125', 'Honda Biz 125'];
const COLORS = ['Branco', 'Prata', 'Preto', 'Vermelho', 'Azul'];

type Point = { lat: number; lng: number };
type Vehicle = 'carro' | 'moto';
type Trip = {
  id: string;
  phase: 'pickup' | 'waiting' | 'dropoff';
  path: Point[];
  index: number;
  waitingUntil?: number;
};
type Driver = { id: string; userId: string; vehicle: Vehicle; position: Point; path: Point[]; index: number; trip?: Trip };

const drivers = new Map<string, Driver>();

async function saveProviderLocation(
  providerId: string,
  position: Point,
  vehicle: string,
): Promise<void> {
  const data = {
    lat: position.lat,
    lng: position.lng,
    h3Cell: h3CellFor(position),
    speedKmh: vehicle === 'moto' ? 32 : 25,
  };
  const existing = await prisma.providerLocation.findFirst({ where: { providerId } });
  if (existing) {
    await prisma.providerLocation.update({ where: { id: existing.id }, data });
    return;
  }
  await prisma.providerLocation.create({ data: { providerId, ...data } });
}

function randomPoint(radiusKm: number): Point {
  const angle = Math.random() * Math.PI * 2;
  const distance = Math.sqrt(Math.random()) * radiusKm;
  return {
    lat: IMPERATRIZ.lat + (distance * Math.cos(angle)) / 111,
    lng: IMPERATRIZ.lng + (distance * Math.sin(angle)) / (111 * Math.cos(IMPERATRIZ.lat * Math.PI / 180)),
  };
}

function decodePolyline(encoded: string): Point[] {
  const points: Point[] = [];
  let index = 0;
  let lat = 0;
  let lng = 0;
  while (index < encoded.length) {
    let result = 0;
    let shift = 0;
    let byte: number;
    do {
      byte = encoded.charCodeAt(index++) - 63;
      result |= (byte & 0x1f) << shift;
      shift += 5;
    } while (byte >= 0x20);
    lat += (result & 1) ? ~(result >> 1) : result >> 1;
    result = 0;
    shift = 0;
    do {
      byte = encoded.charCodeAt(index++) - 63;
      result |= (byte & 0x1f) << shift;
      shift += 5;
    } while (byte >= 0x20);
    lng += (result & 1) ? ~(result >> 1) : result >> 1;
    points.push({ lat: lat / 1e5, lng: lng / 1e5 });
  }
  return points;
}

async function directions(from: Point, to: Point): Promise<Point[]> {
  if (!GOOGLE_KEY) return [from, to];
  const url = new URL('https://maps.googleapis.com/maps/api/directions/json');
  url.searchParams.set('origin', `${from.lat},${from.lng}`);
  url.searchParams.set('destination', `${to.lat},${to.lng}`);
  url.searchParams.set('key', GOOGLE_KEY);
  url.searchParams.set('language', 'pt-BR');
  const response = await fetch(url);
  const data = await response.json() as { status?: string; routes?: Array<{ overview_polyline?: { points?: string } }> };
  const encoded = data.routes?.[0]?.overview_polyline?.points;
  if (data.status !== 'OK' || !encoded) return [from, to];
  return decodePolyline(encoded);
}

async function seedDrivers(): Promise<void> {
  const passwordHash = await hashPassword('simulacao123');
  for (let i = 0; i < DRIVER_COUNT; i++) {
    const vehicle: Vehicle = i < CAR_COUNT ? 'carro' : 'moto';
    const vehicleNumber = vehicle === 'carro' ? i + 1 : i - CAR_COUNT + 1;
    const email = `simulador-${vehicle}-${vehicleNumber}@velodireto.local`;
    const name = `SIM ${vehicle === 'carro' ? 'Carro' : 'Moto'} ${String(vehicleNumber).padStart(2, '0')}`;
    // Keep vehicle types in separate phone ranges so old simulator records
    // cannot collide when the fleet size or split changes.
    const phonePrefix = vehicle === 'carro' ? '9998' : '9988';
    const phone = `${phonePrefix}${String(vehicleNumber).padStart(7, '0')}`;
    const user = await prisma.user.upsert({
      where: { email },
      update: { name, role: 'PROVIDER', active: true, passwordHash, phone },
      create: { email, name, phone, passwordHash, role: 'PROVIDER' },
    });
    const provider = await prisma.provider.upsert({
      where: { userId: user.id },
      update: {
        available: true,
        active: true,
        bio: `Motorista de simulação - ${vehicle}`,
        vehicleType: vehicle,
        vehicleModel: (vehicle === 'carro' ? CAR_MODELS : MOTO_MODELS)[vehicleNumber % 3],
        vehicleColor: COLORS[vehicleNumber % COLORS.length],
        vehiclePlate: `VDO${String(vehicleNumber).padStart(3, '0')}`,
      },
      create: {
        userId: user.id,
        available: true,
        active: true,
        bio: `Motorista de simulação - ${vehicle}`,
        vehicleType: vehicle,
        vehicleModel: (vehicle === 'carro' ? CAR_MODELS : MOTO_MODELS)[vehicleNumber % 3],
        vehicleColor: COLORS[vehicleNumber % COLORS.length],
        vehiclePlate: `VDO${String(vehicleNumber).padStart(3, '0')}`,
      },
    });
    await prisma.providerService.upsert({
      where: { id: `sim-service-${vehicle}-${vehicleNumber}` },
      update: { providerId: provider.id, title: vehicle === 'carro' ? 'Corrida de carro' : 'Corrida de moto', category: vehicle, active: true },
      create: { id: `sim-service-${vehicle}-${vehicleNumber}`, providerId: provider.id, title: vehicle === 'carro' ? 'Corrida de carro' : 'Corrida de moto', category: vehicle, active: true },
    });
    const position = randomPoint(3.5);
    await saveProviderLocation(provider.id, position, vehicle);
    drivers.set(provider.id, { id: provider.id, userId: user.id, vehicle, position, path: [], index: 0 });
  }
}

async function createWanderRoute(driver: Driver): Promise<void> {
  const target = randomPoint(3.5);
  driver.path = await directions(driver.position, target);
  driver.index = 1;
}

async function updateLocation(driver: Driver): Promise<void> {
  const point = driver.path[driver.index];
  if (!point) {
    await createWanderRoute(driver);
    return;
  }
  driver.position = point;
  driver.index++;
  await saveProviderLocation(driver.id, point, driver.vehicle);
}

async function assignRequests(): Promise<void> {
  const requests = await prisma.serviceRequest.findMany({
    where: { status: { in: ['PENDING', 'OFFERED'] }, category: { in: ['carro', 'moto'] } },
    orderBy: { createdAt: 'asc' },
    take: 20,
  });
  for (const request of requests) {
    if (request.providerId) continue;
    const candidates = [...drivers.values()].filter((driver) => !driver.trip && driver.vehicle === request.category);
    if (!candidates.length) continue;
    const driver = candidates.sort((a, b) =>
      haversineKm(a.position, { lat: request.originLat, lng: request.originLng }) -
      haversineKm(b.position, { lat: request.originLat, lng: request.originLng }),
    )[0];
    const offerPrice = request.suggestedPrice?.toNumber() ?? calculateFare(
      { lat: request.originLat, lng: request.originLng },
      { lat: request.destLat ?? request.originLat, lng: request.destLng ?? request.originLng },
      driver.vehicle,
    ).fare;
    const offer = await prisma.serviceOffer.upsert({
      where: { serviceRequestId_providerId: { serviceRequestId: request.id, providerId: driver.userId } },
      update: { price: offerPrice, status: 'ACCEPTED', respondedAt: new Date() },
      create: { serviceRequestId: request.id, providerId: driver.userId, price: offerPrice, message: 'Motorista da central de simulação', status: 'ACCEPTED', respondedAt: new Date() },
    });
    await prisma.serviceOffer.updateMany({ where: { serviceRequestId: request.id, id: { not: offer.id }, status: 'PENDING' }, data: { status: 'DECLINED', respondedAt: new Date() } });
    await prisma.serviceRequest.update({ where: { id: request.id }, data: { status: 'ACCEPTED', providerId: driver.id, acceptedOfferId: offer.id } });
    driver.trip = { id: request.id, phase: 'pickup', path: await directions(driver.position, { lat: request.originLat, lng: request.originLng }), index: 1 };
    console.log(`[sim] ${driver.vehicle} ${driver.id.slice(0, 8)} assigned ${request.id.slice(0, 8)}`);
  }
}

async function advanceTrips(): Promise<void> {
  for (const driver of drivers.values()) {
    const trip = driver.trip;
    if (!trip) continue;
    const request = await prisma.serviceRequest.findUnique({ where: { id: trip.id } });
    if (!request) { driver.trip = undefined; continue; }
    if (trip.phase === 'waiting') {
      if ((trip.waitingUntil ?? 0) > Date.now()) continue;
      await prisma.serviceRequest.update({
        where: { id: request.id },
        data: { status: 'IN_PROGRESS' },
      });
      console.log(`[sim] passageiro embarcou na corrida ${request.id.slice(0, 8)}`);
      trip.phase = 'dropoff';
      trip.path = await directions(driver.position, {
        lat: request.destLat ?? request.originLat,
        lng: request.destLng ?? request.originLng,
      });
      trip.index = 1;
      continue;
    }
    const point = trip.path[trip.index];
    if (point) {
      driver.position = point;
      trip.index++;
      await saveProviderLocation(driver.id, point, driver.vehicle);
      continue;
    }
    if (trip.phase === 'pickup') {
      await prisma.serviceRequest.update({
        where: { id: request.id },
        data: { status: 'ARRIVED' },
      });
      trip.phase = 'waiting';
      trip.waitingUntil = Date.now() + 30_000;
      console.log(`[sim] motorista chegou na origem ${request.id.slice(0, 8)}; aguardando passageiro`);
    } else {
      await prisma.serviceRequest.update({
        where: { id: request.id },
        data: {
          status: 'COMPLETED',
          paymentStatus: 'PAID',
          paymentMethod: 'CASH',
          paidAt: new Date(),
        },
      });
      console.log(`[sim] corrida ${request.id.slice(0, 8)} concluida; dinheiro recebido`);
      driver.trip = undefined;
    }
  }
}

async function main(): Promise<void> {
  // Por segurança o simulador é bloqueado em produção, a menos que seja
  // explicitamente habilitado com ALLOW_DRIVER_SIMULATOR=true (útil para
  // demonstrações/validação em um ambiente de produção controlado).
  const blockedInProd =
    process.env.NODE_ENV === 'production' &&
    process.env.ALLOW_DRIVER_SIMULATOR !== 'true';
  if (blockedInProd) {
    throw new Error(
      'Simulador de motoristas bloqueado em produção (defina ALLOW_DRIVER_SIMULATOR=true para habilitar)'
    );
  }
  await seedDrivers();
  console.log(`[sim] ${CAR_COUNT} carros e ${MOTO_COUNT} motos criados em Imperatriz.`);
  for (const driver of drivers.values()) await createWanderRoute(driver);
  setInterval(async () => {
    try {
      await assignRequests();
      await advanceTrips();
      for (const driver of drivers.values()) if (!driver.trip) await updateLocation(driver);
    } catch (error) {
      console.error('[sim] ciclo falhou:', error);
    }
  }, UPDATE_INTERVAL_MS);
}

main().catch(async (error) => {
  console.error('[sim] erro fatal:', error);
  await prisma.$disconnect();
  process.exit(1);
});
