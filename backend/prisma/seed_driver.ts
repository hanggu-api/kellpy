import { PrismaClient } from '@prisma/client';
import { hashPassword } from '../src/lib/auth';
import { randomUUID } from 'crypto';

const prisma = new PrismaClient();

async function main() {
  const email = 'motorista@teste.com';
  const password = 'password123';
  const passwordHash = await hashPassword(password);

  // Imperatriz - MA: Coordenadas Lat: -5.5266, Lng: -47.4787
  const lat = -5.5266;
  const lng = -47.4787;

  let user = await prisma.user.findFirst({
    where: { OR: [{ email }, { phone: '+5599991234567' }] },
  });

  if (!user) {
    user = await prisma.user.create({
      data: {
        id: randomUUID(),
        name: 'João Silva (Motorista Imperatriz)',
        email,
        phone: '+5599991234567',
        passwordHash,
        role: 'PROVIDER',
        active: true,
        updatedAt: new Date(),
      },
    });
    console.log(`✅ Usuário criado: ${email}`);
  } else {
    user = await prisma.user.update({
      where: { id: user.id },
      data: {
        role: 'PROVIDER',
        active: true,
        passwordHash,
        sessionVersion: { increment: 1 },
        updatedAt: new Date(),
      },
    });
    console.log(`✅ Usuário atualizado para PROVIDER (senha resetada): ${user.email}`);
  }

  let provider = await prisma.provider.findUnique({
    where: { userId: user.id },
  });

  if (!provider) {
    provider = await prisma.provider.create({
      data: {
        id: randomUUID(),
        userId: user.id,
        bio: 'Motorista profissional atuando em Imperatriz - MA e região.',
        serviceAreaRadiusKm: 50,
        ratingAvg: 4.9,
        ratingCount: 48,
        vehicleType: 'carro',
        vehicleModel: 'Toyota Corolla 2.0',
        vehicleColor: 'Prata',
        vehiclePlate: 'HPZ-9988',
        available: true,
        active: true,
        updatedAt: new Date(),
      },
    });
    console.log('✅ Perfil de Prestador criado com sucesso!');
  } else {
    provider = await prisma.provider.update({
      where: { id: provider.id },
      data: {
        vehicleType: 'carro',
        vehicleModel: 'Toyota Corolla 2.0',
        vehicleColor: 'Prata',
        vehiclePlate: 'HPZ-9988',
        available: true,
        active: true,
        updatedAt: new Date(),
      },
    });
    console.log('✅ Perfil de Prestador atualizado para ativo em Imperatriz!');
  }

  // Define localização em Imperatriz - MA
  await prisma.providerLocation.upsert({
    where: { providerId: provider.id },
    create: {
      id: randomUUID(),
      providerId: provider.id,
      lat,
      lng,
      speedKmh: 0,
      heading: 0,
      updatedAt: new Date(),
    },
    update: {
      lat,
      lng,
      updatedAt: new Date(),
    },
  });

  console.log('📍 Localização definida em Imperatriz - MA (Lat: -5.5266, Lng: -47.4787)');

  // Criação do usuário passageiro de teste
  const clientEmail = 'cliente@teste.com';
  const clientPassword = 'password123';
  const clientPasswordHash = await hashPassword(clientPassword);

  let client = await prisma.user.findFirst({
    where: { OR: [{ email: clientEmail }, { phone: '+5599997654321' }] },
  });

  if (!client) {
    client = await prisma.user.create({
      data: {
        id: randomUUID(),
        name: 'Maria Souza (Passageira)',
        email: clientEmail,
        phone: '+5599997654321',
        passwordHash: clientPasswordHash,
        role: 'CLIENT',
        active: true,
        updatedAt: new Date(),
      },
    });
    console.log(`✅ Passageiro criado: ${clientEmail}`);
  } else {
    client = await prisma.user.update({
      where: { id: client.id },
      data: {
        role: 'CLIENT',
        active: true,
        passwordHash: clientPasswordHash,
        sessionVersion: { increment: 1 },
        updatedAt: new Date(),
      },
    });
    console.log(`✅ Passageiro atualizado: ${clientEmail}`);
  }

  console.log('📋 Credenciais do passageiro de teste:');
  console.log('   Email: cliente@teste.com');
  console.log('   Senha: password123');
}




main()
  .catch((e) => {
    console.error('Erro no script:', e);
    process.exit(1);
  })
  .finally(() => prisma.$disconnect());
