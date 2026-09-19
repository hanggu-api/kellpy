import { PrismaClient } from '@prisma/client';
import { hashPassword } from '../src/lib/auth';

const prisma = new PrismaClient();

async function main() {
  const clientEmail = 'cliente.imperatriz@teste.com';
  const passwordHash = await hashPassword('password123');

  // 1. Origem: Beira-Rio, Imperatriz - MA (Lat: -5.5284, Lng: -47.4912)
  // 2. Destino: Aeroporto de Imperatriz - Prefeito Renato Moreira (Lat: -5.5312, Lng: -47.4589)
  const originLat = -5.5284;
  const originLng = -47.4912;
  const destLat = -5.5312;
  const destLng = -47.4589;

  let client = await prisma.user.findFirst({
    where: { email: clientEmail },
  });

  if (!client) {
    client = await prisma.user.create({
      data: {
        name: 'Maria Passageira (Beira-Rio)',
        email: clientEmail,
        phone: '+5599988776655',
        passwordHash,
        role: 'CLIENT',
        active: true,
      },
    });
    console.log(`✅ Cliente criado: ${clientEmail}`);
  }

  // 3. Criar Solicitação de Corrida (Beira-Rio -> Aeroporto)
  const serviceRequest = await prisma.serviceRequest.create({
    data: {
      clientId: client.id,
      title: 'Corrida para o Aeroporto',
      description: 'Partindo da Beira-Rio para o Aeroporto de Imperatriz',
      category: 'carro',
      originAddress: 'Avenida Beira-Rio, Centro, Imperatriz - MA',
      originLat,
      originLng,
      destAddress: 'Aeroporto de Imperatriz - Prefeito Renato Moreira, Imperatriz - MA',
      destLat,
      destLng,
      suggestedPrice: 22.50,
      paymentMethod: 'CASH',
      status: 'PENDING',
    },
  });

  console.log(`🚖 Solicitação de corrida criada com sucesso! ID: ${serviceRequest.id}`);

  // 4. Buscar o motorista ativo em Imperatriz
  const providerUser = await prisma.user.findFirst({
    where: { email: 'motorista@teste.com' },
    include: { provider: true },
  });

  if (providerUser && providerUser.provider) {
    // 5. Criar Oferta do Motorista João Silva
    const offer = await prisma.serviceOffer.create({
      data: {
        serviceRequestId: serviceRequest.id,
        providerId: providerUser.id,
        price: 22.50,
        message: 'Estou na Beira-Rio e chego em 3 minutos!',
        status: 'PENDING',
        expiresAt: new Date(Date.now() + 45000),
      },
    });

    // Atualiza o status da solicitação para OFFERED (Aguardando resposta do cliente ou despacho)
    await prisma.serviceRequest.update({
      where: { id: serviceRequest.id },
      data: { status: 'OFFERED' },
    });

    console.log(`📩 Notificação/Oferta gerada para o Motorista João Silva! Offer ID: ${offer.id}`);
    console.log(`📊 Rota: Beira-Rio -> Aeroporto | Valor: R$ 22,50 | Status: OFERTADA`);
  }
}

main()
  .catch((e) => {
    console.error('Erro no script de simulação:', e);
    process.exit(1);
  })
  .finally(() => prisma.$disconnect());
