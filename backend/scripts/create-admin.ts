import 'dotenv/config';
import { PrismaClient } from '@prisma/client';
import { hashPassword } from '../src/lib/auth';

const prisma = new PrismaClient();

async function main() {
  const email = process.env.ADMIN_EMAIL ?? 'admin@uber.local';
  const name = process.env.ADMIN_NAME ?? 'Administrador';
  const password = process.env.ADMIN_PASSWORD ?? 'admin123';

  if (password.length < 8) {
    console.error('ERRO: ADMIN_PASSWORD deve ter pelo menos 8 caracteres');
    process.exit(1);
  }

  const existing = await prisma.user.findUnique({ where: { email } });
  if (existing) {
    console.log(`Admin já existe: ${email}`);
    await prisma.$disconnect();
    process.exit(0);
  }

  const passwordHash = await hashPassword(password);
  await prisma.user.create({
    data: {
      name,
      email,
      passwordHash,
      role: 'ADMIN',
      active: true,
    },
  });

  console.log(`Admin criado com sucesso:`);
  console.log(`  E-mail:    ${email}`);
  console.log(`  Senha:     ${password}`);
  console.log(`  Papel:     ADMIN`);

  await prisma.$disconnect();
}

main()
  .catch((e) => { console.error(e); process.exit(1); })
  .finally(() => prisma.$disconnect());
