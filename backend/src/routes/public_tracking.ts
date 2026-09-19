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
      User: { select: { name: true } },
      Provider: {
        include: {
          User: { select: { name: true, avatarUrl: true } },
          ProviderLocation: true,
        },
      },
    },
  });

  if (!serviceRequest) {
    res.status(404).json({ error: 'Viagem nao encontrada' });
    return;
  }

  res.json({
    id: serviceRequest.id,
    passengerName: serviceRequest.User?.name || 'Passageiro',
    originAddress: serviceRequest.originAddress,
    originLat: serviceRequest.originLat,
    originLng: serviceRequest.originLng,
    destAddress: serviceRequest.destAddress,
    destLat: serviceRequest.destLat,
    destLng: serviceRequest.destLng,
    status: serviceRequest.status,
    driver: serviceRequest.Provider ? {
      name: serviceRequest.Provider.User.name,
      avatarUrl: serviceRequest.Provider.User.avatarUrl,
      vehicleModel: serviceRequest.Provider.vehicleModel,
      vehicleColor: serviceRequest.Provider.vehicleColor,
      vehiclePlate: serviceRequest.Provider.vehiclePlate,
      ratingAvg: serviceRequest.Provider.ratingAvg,
      currentLat: serviceRequest.Provider.ProviderLocation?.lat,
      currentLng: serviceRequest.Provider.ProviderLocation?.lng,
      heading: serviceRequest.Provider.ProviderLocation?.heading,
    } : null,
  });
}));

export default router;
