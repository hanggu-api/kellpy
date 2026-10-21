import { Router } from 'express';
import { asyncHandler } from '../lib/asyncHandler';
import { prisma } from '../lib/prisma';

const router = Router();

/**
 * Acompanhamento Público da Corrida (Link Compartilhado para Amigos/Família)
 */
router.get('/track/:serviceRequestId', asyncHandler(async (req, res) => {
  const { serviceRequestId } = req.params;

  const serviceRequest = await prisma.serviceRequest.findUnique({
    where: { id: serviceRequestId },
    include: {
      client: { select: { name: true } },
      provider: {
        include: {
          user: { select: { name: true, avatarUrl: true } },
          locations: true,
        },
      },
    },
  });

  if (!serviceRequest) {
    res.status(404).json({ error: 'Viagem nao encontrada' });
    return;
  }

  if (serviceRequest.status === 'COMPLETED' || serviceRequest.status === 'CANCELLED') {
    res.json({
      id: serviceRequest.id,
      status: serviceRequest.status,
      driver: null,
    });
    return;
  }

  res.json({
    id: serviceRequest.id,
    passengerName: serviceRequest.client?.name || 'Passageiro',
    originAddress: serviceRequest.originAddress,
    originLat: serviceRequest.originLat,
    originLng: serviceRequest.originLng,
    destAddress: serviceRequest.destAddress,
    destLat: serviceRequest.destLat,
    destLng: serviceRequest.destLng,
    status: serviceRequest.status,
    driver: serviceRequest.provider ? {
      name: serviceRequest.provider.user.name,
      avatarUrl: serviceRequest.provider.user.avatarUrl,
      vehicleModel: serviceRequest.provider.vehicleModel,
      vehicleColor: serviceRequest.provider.vehicleColor,
      vehiclePlate: serviceRequest.provider.vehiclePlate,
      ratingAvg: serviceRequest.provider.ratingAvg,
      currentLat: serviceRequest.provider.locations?.lat,
      currentLng: serviceRequest.provider.locations?.lng,
      heading: serviceRequest.provider.locations?.heading,
    } : null,
  });
}));

export default router;
