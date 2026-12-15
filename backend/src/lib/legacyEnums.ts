export const Role = {
  CLIENT: 'CLIENT',
  PROVIDER: 'PROVIDER',
  ADMIN: 'ADMIN',
  STORE_ADMIN: 'STORE_ADMIN',
  STORE_OWNER: 'STORE_OWNER',
  DELIVERY_DRIVER: 'DELIVERY_DRIVER',
} as const;
export type Role = (typeof Role)[keyof typeof Role];

export const ServiceStatus = {
  PAYMENT_AUTHORIZING: 'PAYMENT_AUTHORIZING',
  PENDING: 'PENDING',
  OFFERED: 'OFFERED',
  ACCEPTED: 'ACCEPTED',
  MISSED_PICKUP: 'MISSED_PICKUP',
  ARRIVED: 'ARRIVED',
  IN_PROGRESS: 'IN_PROGRESS',
  COMPLETED: 'COMPLETED',
  CANCELLED: 'CANCELLED',
} as const;
export type ServiceStatus = (typeof ServiceStatus)[keyof typeof ServiceStatus];

export const VerificationStatus = {
  PENDING: 'PENDING',
  IN_REVIEW: 'IN_REVIEW',
  APPROVED: 'APPROVED',
  REJECTED: 'REJECTED',
  EXPIRED: 'EXPIRED',
} as const;
export type VerificationStatus = (typeof VerificationStatus)[keyof typeof VerificationStatus];

export const VerificationAssetType = {
  ID_FRONT: 'ID_FRONT',
  ID_BACK: 'ID_BACK',
  VEHICLE_PHOTO: 'VEHICLE_PHOTO',
  VEHICLE_VIDEO: 'VEHICLE_VIDEO',
} as const;
export type VerificationAssetType =
  (typeof VerificationAssetType)[keyof typeof VerificationAssetType];

export const DriverPayoutStatus = {
  WAITING_FOR_CONNECT: 'WAITING_FOR_CONNECT',
  WAITING_FOR_BALANCE: 'WAITING_FOR_BALANCE',
  PENDING: 'PENDING',
  IN_TRANSIT: 'IN_TRANSIT',
  PAID: 'PAID',
  FAILED: 'FAILED',
  CANCELED: 'CANCELED',
} as const;
export type DriverPayoutStatus =
  (typeof DriverPayoutStatus)[keyof typeof DriverPayoutStatus];
