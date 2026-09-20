import { PrismaClient } from '@prisma/client';
import { hashPassword } from '../src/lib/auth';

const prisma = new PrismaClient();

async function main() {
  const email = process.env.ADMIN_EMAIL ?? 'admin@uber.local';
  const existing = await prisma.user.findUnique({ where: { email } });++
  if (existing) {
    console.log('✅ Admin já existe');
    return;
  }

  const password = process.env.ADMIN_PASSWORD ?? (process.env.NODE_ENV === 'production' ? '' : 'admin123');
  if (password.length < 12) {
    throw new Error('Defina ADMIN_PASSWORD com pelo menos 12 caracteres antes do seed');
  }
  const passwordHash = await hashPassword(password);
  await prisma.user.create({
    data: {
      name: 'Administrador',
      email,
      passwordHash,
      role: 'ADMIN',
    },
  });
  console.log(`Admin criado: ${email}`);
}

main()
  .catch((e) => { console.error(e); process.exit(1); })
  .finally(() => prisma.$disconnect());
