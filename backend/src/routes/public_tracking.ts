import { Router } from 'express';
import { asyncHandler } from '../lib/asyncHandler';
import { hashRideShareToken } from '../lib/ride_safety';
import { prisma } from '../lib/prisma';

const router = Router();

router.get('/track/:token', asyncHandler(async (req, res) => {
  res
    .set('Cache-Control', 'no-store, private')
    .set('Referrer-Policy', 'no-referrer')
    .set('X-Robots-Tag', 'noindex, nofollow');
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
    select: {
      serviceRequest: {
        select: {
          status: true,
          originLat: true,
          originLng: true,
          destLat: true,
          destLng: true,
          provider: {
            select: {
              locations: {
                select: { lat: true, lng: true, heading: true },
              },
            },
          },
          stops: {
            select: { lat: true, lng: true, completedAt: true },
            orderBy: { sequence: 'asc' },
          },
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
    res.status(404).json({ error: 'Link de acompanhamento inválido ou expirado.' });
    return;
  }

  res.json({
    originLat: service.originLat,
    originLng: service.originLng,
    destLat: service.destLat,
    destLng: service.destLng,
    status: service.status,
    stops: service.stops.map((stop) => ({
      lat: stop.lat,
      lng: stop.lng,
      completed: stop.completedAt != null,
    })),
    currentLocation: service.provider?.locations
      ? {
          lat: service.provider.locations.lat,
          lng: service.provider.locations.lng,
          heading: service.provider.locations.heading,
        }
      : null,
  });
}));

export default router;
