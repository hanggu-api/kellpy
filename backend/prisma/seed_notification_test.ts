import { PrismaClient } from '@prisma/client';
import { createRideNotification } from '../src/lib/notifications';

const prisma = new PrismaClient();

async function main() {
  const client = await prisma.user.findFirst({ where: { role: 'CLIENT', active: true }, orderBy: { createdAt: 'asc' } });
  const provider = await prisma.provider.findFirst({
    where: { active: true },
    include: { user: true },
    orderBy: { createdAt: 'asc' },
  });
  if (!client || !provider) throw new Error('É necessário ter pelo menos um CLIENT e um PROVIDER cadastrados.');

  const vehicle = {
    vehicleType: provider.vehicleType ?? 'carro',
    vehicleModel: provider.vehicleModel ?? 'Veículo de teste',
    vehicleColor: provider.vehicleColor ?? 'Prata',
    vehiclePlate: provider.vehiclePlate ?? 'TEST-0000',
  };
  const amount = 18.5;
  const serviceId = `test-notification-${Date.now()}`;

  const target = process.argv[2] === 'passenger' ? 'passenger' : 'both';
  if (target === 'passenger' || target === 'both') {
    await createRideNotification({
      userId: client.id,
      type: 'TEST_RIDE_STATUS',
      title: 'Motorista a caminho',
      body: 'Notificação de teste: seu motorista está a caminho.',
      serviceId,
      amount,
      vehicle,
      metadata: { test: true },
    });
  }
  if (target === 'both') {
    await createRideNotification({
      userId: provider.userId,
      type: 'TEST_DISPATCH',
      title: 'Nova corrida de teste',
      body: 'Notificação de teste: há uma corrida disponível para aceitar.',
      serviceId,
      amount,
      vehicle,
      metadata: { test: true },
    });
  }

  console.log(`✅ Notificação enviada ao passageiro: ${client.name} (${client.id})`);
  if (target === 'both') console.log(`✅ Notificação enviada ao motorista: ${provider.user.name} (${provider.userId})`);
  console.log(`Veículo: ${vehicle.vehicleType} | ${vehicle.vehicleModel} | ${vehicle.vehicleColor} | ${vehicle.vehiclePlate}`);
  console.log(`Valor: R$ ${amount.toFixed(2)}`);
}

main().catch((error) => { console.error('❌ Falha:', error); process.exitCode = 1; }).finally(() => prisma.$disconnect());
