import { Prisma } from '@prisma/client';
import { prisma } from './prisma';

export async function connectedDriverUserIds(providerId: string): Promise<string[]> {
  const rows = await prisma.$queryRaw<Array<{ userId: string }>>(Prisma.sql`
    WITH RECURSIVE connected("providerId") AS (
      SELECT ${providerId}::text
      UNION
      SELECT CASE
        WHEN connection."firstProviderId" = connected."providerId"
          THEN connection."secondProviderId"
        ELSE connection."firstProviderId"
      END
      FROM connected
      JOIN "DriverNetworkConnection" AS connection
        ON connection."status" = 'ACTIVE'
        AND (
          connection."firstProviderId" = connected."providerId"
          OR connection."secondProviderId" = connected."providerId"
        )
    )
    SELECT provider."userId"
    FROM connected
    JOIN "Provider" AS provider ON provider."id" = connected."providerId"
    WHERE connected."providerId" <> ${providerId}::text
  `);
  return rows.map((row) => row.userId);
}
