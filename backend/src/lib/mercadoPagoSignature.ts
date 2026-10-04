export function mercadoPagoSignatureManifest(
  dataId: string,
  requestId: string,
  timestamp: string,
): string {
  return `id:${dataId.toLowerCase()};request-id:${requestId};ts:${timestamp};`;
}
