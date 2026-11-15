import { prisma } from './prisma';
import { sendPushToUser } from './fcm';

export type RideNotificationInput = {
  dedupeKey?: string;
  userId: string;
  type: string;
  title: string;
  body: string;
  serviceId?: string;
  amount?: number | null;
  vehicle?: {
    vehicleType?: string | null;
    vehicleBrand?: string | null;
    vehicleModel?: string | null;
    vehicleColor?: string | null;
    vehicleYear?: string | null;
    vehiclePlate?: string | null;
  } | null;
  metadata?: Record<string, unknown>;
  pushData?: Record<string, string>;
};

export async function createRideNotification(input: RideNotificationInput): Promise<void> {
  const notificationData = {
    userId: input.userId,
    type: input.type,
    title: input.title,
    body: input.body,
    serviceId: input.serviceId,
    amount: input.amount == null ? undefined : input.amount,
    vehicleType: input.vehicle?.vehicleType ?? undefined,
    vehicleModel: input.vehicle?.vehicleModel ?? undefined,
    vehicleColor: input.vehicle?.vehicleColor ?? undefined,
    vehiclePlate: input.vehicle?.vehiclePlate ?? undefined,
    metadata: input.metadata as any,
    dedupeKey: input.dedupeKey,
  };
  const notification = input.dedupeKey
    ? await prisma.notification.upsert({
      where: { dedupeKey: input.dedupeKey },
      create: notificationData,
      update: {},
    })
    : await prisma.notification.create({
      data: notificationData,
    });

  await sendPushToUser(input.userId, {
    title: input.title,
    body: input.body,
    data: {
      notificationId: notification.id,
      serviceId: input.serviceId ?? '',
      type: input.type,
      amount: input.amount == null ? '' : input.amount.toFixed(2),
      vehicleType: input.vehicle?.vehicleType ?? '',
      vehicleBrand: input.vehicle?.vehicleBrand ?? '',
      vehicleModel: input.vehicle?.vehicleModel ?? '',
      vehicleColor: input.vehicle?.vehicleColor ?? '',
      vehicleYear: input.vehicle?.vehicleYear ?? '',
      vehiclePlate: input.vehicle?.vehiclePlate ?? '',
      ...input.pushData,
    },
  });
}
