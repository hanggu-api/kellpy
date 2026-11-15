import { Router } from 'express';
import { asyncHandler } from '../lib/asyncHandler';
import { hashRideShareToken } from '../lib/ride_safety';
import { prisma } from '../lib/prisma';

const router = Router();

router.get('/track/:token', asyncHandler(async (req, res) => {
  const token = req.params.token;
  if (!/^[a-f0-9]{64}$/i.test(token)) {
    res.status(404).json({ error: 'Link de acompanhamento inválido ou expirado.' });
    return;
  }

  const access = await prisma.rideShareAccess.findFirst({
    where: {
      tokenHash: hashRideShareToken(token),
      expiresAt: { gt: new Date() },
      revokedAt: null,
    },
    include: {
      serviceRequest: {
        include: {
          provider: {
            include: { locations: true },
          },
          stops: { orderBy: { sequence: 'asc' } },
        },
      },
    },
  });
  if (!access) {
    res.status(404).json({ error: 'Link de acompanhamento inválido ou expirado.' });
    return;
  }

  const service = access.serviceRequest;
  if (service.status === 'COMPLETED' || service.status === 'CANCELLED') {
    res.json({ id: service.id, status: service.status, driver: null, stops: [] });
    return;
  }

  res.json({
    id: service.id,
    originAddress: service.originAddress,
    originLat: service.originLat,
    originLng: service.originLng,
    destAddress: service.destAddress,
    destLat: service.destLat,
    destLng: service.destLng,
    status: service.status,
    stops: service.stops.map((stop) => ({
      address: stop.address,
      lat: stop.lat,
      lng: stop.lng,
      completed: stop.completedAt != null,
    })),
    driver: service.provider ? {
      vehicleModel: service.provider.vehicleModel,
      vehicleColor: service.provider.vehicleColor,
      vehiclePlate: service.provider.vehiclePlate,
      currentLat: service.provider.locations?.lat,
      currentLng: service.provider.locations?.lng,
      heading: service.provider.locations?.heading,
    } : null,
  });
}));

export default router;
