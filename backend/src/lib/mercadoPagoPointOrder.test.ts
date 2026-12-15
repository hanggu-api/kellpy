import { describe, expect, it } from "vitest";
import {
  buildStandalonePointOrderPayload,
  buildPointOrderPayload,
  buildStorePointOrderPayload,
  isValidPointChargeAmount,
  isValidStandalonePointChargeAmount,
} from "./mercadoPagoPointOrder";

describe("Mercado Pago Point order payload", () => {
  it("builds a ride Point order without a marketplace fee", () => {
    expect(
      buildPointOrderPayload({
        serviceId: "ride-123",
        category: "carro",
        amountCents: 2000,
        terminalId: "device-123",
      }),
    ).toEqual({
      type: "point",
      external_reference: "ride-123",
      expiration_time: "PT16M",
      description: "Corrida Kelpy carro",
      transactions: { payments: [{ amount: "20.00" }] },
      config: {
        point: {
          terminal_id: "device-123",
          print_on_terminal: "no_ticket",
        },
      },
    });
    expect(
      buildPointOrderPayload({
        serviceId: "ride-123",
        category: "carro",
        amountCents: 2000,
        terminalId: "device-123",
      }),
    ).not.toHaveProperty("notification_url");
  });

  it("accepts any positive ride amount and rejects invalid amounts", () => {
    expect(isValidPointChargeAmount(51)).toBe(true);
    expect(isValidPointChargeAmount(50)).toBe(false);
    expect(isValidPointChargeAmount(Number.NaN)).toBe(false);
    expect(
      buildPointOrderPayload({
        serviceId: "ride-123",
        category: "carro",
        amountCents: 1,
        terminalId: "device-123",
      }).transactions.payments[0]?.amount,
    ).toBe("0.01");
    expect(() =>
      buildPointOrderPayload({
        serviceId: "ride-123",
        category: "carro",
        amountCents: 0,
        terminalId: "device-123",
      }),
    ).toThrow(RangeError);
  });

  it("builds a store order for the merchant terminal with the fixed marketplace fee", () => {
    expect(
      buildStorePointOrderPayload({
        orderId: "store-order-123",
        storeName: "Smille Foods",
        amountCents: 5500,
        terminalId: "store-device-123",
      }),
    ).toEqual({
      type: "point",
      external_reference: "store-order-123",
      expiration_time: "PT16M",
      description: "Pedido Smille Foods",
      transactions: { payments: [{ amount: "55.00" }] },
      config: {
        point: {
          terminal_id: "store-device-123",
          print_on_terminal: "no_ticket",
        },
      },
      marketplace_fee: 0.5,
    });
  });

  it("rejects store orders that cannot cover the fixed platform fee", () => {
    expect(() =>
      buildStorePointOrderPayload({
        orderId: "store-order-123",
        storeName: "Smille Foods",
        amountCents: 50,
        terminalId: "store-device-123",
      }),
    ).toThrow(RangeError);
  });

  it.each([
    ["PIX", "qr"],
    ["DEBIT", "debit_card"],
    ["CREDIT", "credit_card"],
  ] as const)("sets the terminal payment type for %s", (pointTender, type) => {
    const payload = buildPointOrderPayload({
      serviceId: "ride-123",
      category: "carro",
      amountCents: 2000,
      terminalId: "device-123",
      pointTender,
    });

    expect(payload.config.payment_method).toEqual({ default_type: type });
  });

  it("builds standalone orders without charging a marketplace fee", () => {
    expect(
      buildStandalonePointOrderPayload({
        chargeId: "charge-123",
        amountCents: 2000,
        terminalId: "device-123",
        description: "Venda avulsa",
      }),
    ).toEqual({
      type: "point",
      external_reference: "charge-123",
      expiration_time: "PT5M",
      description: "Venda avulsa",
      transactions: { payments: [{ amount: "20.00" }] },
      config: {
        point: {
          terminal_id: "device-123",
          print_on_terminal: "no_ticket",
        },
      },
    });
    expect(
      buildStandalonePointOrderPayload({
        chargeId: "charge-123",
        amountCents: 2000,
        terminalId: "device-123",
        description: "Venda avulsa",
      }),
    ).not.toHaveProperty("notification_url");
    expect(isValidStandalonePointChargeAmount(1)).toBe(true);
    expect(isValidStandalonePointChargeAmount(10_000_000)).toBe(true);
    expect(isValidStandalonePointChargeAmount(0)).toBe(false);
    expect(isValidStandalonePointChargeAmount(10_000_001)).toBe(false);
  });
});
