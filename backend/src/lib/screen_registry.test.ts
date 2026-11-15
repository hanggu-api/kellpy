import { describe, expect, it } from "vitest";
import {
  defaultScreenLayout,
  isAllowedScreenAction,
  SCREEN_REGISTRY,
  screenDefinition,
} from "./screen_registry";

describe("screen registry", () => {
  it("registers each Flutter route with a unique key", () => {
    const keys = SCREEN_REGISTRY.map(({ key }) => key);
    expect(new Set(keys).size).toBe(keys.length);
    expect(keys).toContain("provider_profile");
    expect(keys).toContain("client_card_registration");
  });

  it("allows public reads for auth and storefront screens", () => {
    expect(
      SCREEN_REGISTRY.filter((screen) => screen.publicRead).map(
        ({ key }) => key,
      ),
    ).toEqual(["login", "register", "storefront"]);
  });

  it("keeps native registration fields and Stripe consent on the register screen", () => {
    expect(screenDefinition("register")?.nativeContentRequired).toBe(true);
  });

  it("registers the native slots required by passenger ride tracking", () => {
    expect(screenDefinition("client_ride_status")).toMatchObject({
      layoutSlots: [
        "ride_map",
        "ride_status_panel",
        "ride_pickup_photo",
        "ride_chat",
      ],
      requiredLayoutSlots: ["ride_map", "ride_status_panel", "ride_chat"],
    });
  });

  it("registers database-controlled native regions for passenger ride chat", () => {
    expect(screenDefinition("client_ride_chat")).toMatchObject({
      audience: "CLIENT",
      layoutSlots: [
        "ride_chat_header",
        "ride_chat_messages",
        "ride_chat_composer",
      ],
      requiredLayoutSlots: [
        "ride_chat_header",
        "ride_chat_messages",
        "ride_chat_composer",
      ],
    });
  });

  it("accepts only per-screen action IDs from the registry", () => {
    expect(
      isAllowedScreenAction("provider_profile", "provider.profile.save"),
    ).toBe(true);
    expect(isAllowedScreenAction("provider_profile", "ride.create")).toBe(
      false,
    );
    expect(
      isAllowedScreenAction("provider_profile", "https://evil.example"),
    ).toBe(false);
    expect(screenDefinition("unregistered_screen")).toBeUndefined();
  });

  it("allows only actions implemented by the corresponding Flutter screen", () => {
    expect(
      isAllowedScreenAction("client_profile", "navigation.client.home"),
    ).toBe(true);
    expect(isAllowedScreenAction("client_wallet", "wallet.card.add")).toBe(
      true,
    );
    expect(isAllowedScreenAction("client_wallet", "wallet.pix.pay")).toBe(
      false,
    );
    expect(
      isAllowedScreenAction("client_card_registration", "wallet.card.register"),
    ).toBe(false);
  });

  it("provides a valid native-content fallback for every registered route", () => {
    for (const screen of SCREEN_REGISTRY) {
      const layout = defaultScreenLayout(screen.key);
      expect(layout?.blocks.map((block) => block.type)).toEqual([
        "screen_title",
        "native_content",
      ]);
    }
  });
});
