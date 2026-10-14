import { createHash } from "node:crypto";

export function rideRequestHash(input: {
  category: string;
  originAddress: string;
  originLat: number;
  originLng: number;
  destAddress: string;
  destLat: number;
  destLng: number;
}): string {
  return createHash("sha256")
    .update(
      JSON.stringify([
        input.category,
        input.originAddress,
        input.originLat,
        input.originLng,
        input.destAddress,
        input.destLat,
        input.destLng,
      ]),
    )
    .digest("hex");
}
