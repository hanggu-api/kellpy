import { prisma } from './prisma';
import { Prisma } from '@prisma/client';
import { randomUUID } from 'crypto';

export async function writeAuditLog(input: {
  actorId?: string;
  action: string;
  entityType: string;
  entityId?: string;
  metadata?: Record<string, unknown>;
  ip?: string;
}): Promise<void> {
  try {
    await prisma.auditLog.create({
      data: {
        id: randomUUID(),
        actorId: input.actorId,
        action: input.action,
        entityType: input.entityType,
        entityId: input.entityId,
        metadata: input.metadata as Prisma.InputJsonValue | undefined,
        ip: input.ip,
      },
    });
  } catch {
    // Auditoria nunca deve derrubar uma operacao de negocio.
  }
}
