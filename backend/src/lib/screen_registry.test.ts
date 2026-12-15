import { describe, expect, it } from "vitest";
import { readFileSync } from "node:fs";
import {
  defaultScreenLayout,
  isAllowedScreenAction,
  SCREEN_REGISTRY,
  screenManifest,
  screenDefinition,
} from "./screen_registry";

describe("screen registry", () => {
  it("registers each Flutter route with a unique key", () => {
    const keys = SCREEN_REGISTRY.map(({ key }) => key);
    expect(new Set(keys).size).toBe(keys.length);
    const flutterRouteScreenKeys = [
      "public_home",
      "public_ride_tracking",
      "login",
      "store_cart",
      "register",
      "client_home",
      "client_profile",
      "client_explore",
      "client_favorites",
      "client_favorite_drivers",
      "client_trusted_contacts",
      "client_history",
      "client_store_orders",
      "client_verification",
      "client_ride_status",
      "client_card_payment",
      "client_payment_methods",
      "client_ride_details",
      "client_food",
      "client_pharmacies",
      "client_beauty",
      "client_beauty_store",
      "client_beauty_booking",
      "store_public_home",
      "storefront",
      "client_rating",
      "client_notifications",
      "client_ride_chat",
      "store_owner_home",
      "delivery_driver_home",
      "delivery_driver_profile",
      "provider_home",
      "provider_network",
      "provider_notifications",
      "provider_ride_chat",
      "provider_rating",
      "provider_wallet",
      "provider_activity",
      "provider_settings",
      "provider_storefront",
      "provider_verification",
      "provider_profile",
      "provider_point",
      "provider_point_charge",
    ];
    expect(keys).toEqual(expect.arrayContaining(flutterRouteScreenKeys));
  });

  it("uses explicit audiences for courier and merchant screens", () => {
    expect(screenDefinition("delivery_driver_home")?.audience).toBe(
      "DELIVERY_DRIVER",
    );
    expect(screenDefinition("store_owner_home")?.audience).toBe("STORE_OWNER");
  });

  it("publishes one versioned manifest for each screen contract", () => {
    const screen = screenDefinition("client_ride_status");
    expect(screen).toBeDefined();
    expect(screenManifest(screen!)).toMatchObject({
      schemaVersion: 3,
      key: "client_ride_status",
      audience: "CLIENT",
      nativeSlots: ["ride_map", "ride_status_panel", "ride_pickup_photo", "ride_chat"],
      requiredNativeSlots: ["ride_map", "ride_status_panel", "ride_chat"],
      fallbackPolicy: "local_safe",
    });
  });

  it("allows public reads for auth and storefront screens", () => {
    expect(
      SCREEN_REGISTRY.filter((screen) => screen.publicRead).map(
        ({ key }) => key,
      ),
    ).toEqual([
      "login",
      "register",
      "public_home",
      "public_ride_tracking",
      "store_cart",
      "store_public_home",
      "storefront",
    ]);
  });

  it("keeps native registration fields and Stripe consent on the register screen", () => {
    expect(screenDefinition("register")?.nativeContentRequired).toBe(true);
  });

  it("keeps the driver's verification flow in native content", () => {
    expect(
      screenDefinition("provider_verification")?.nativeContentRequired,
    ).toBe(true);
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

  it("registers backend-controlled delivery tracking regions", () => {
    expect(screenDefinition("client_store_orders")).toMatchObject({
      layoutSlots: [
        "store_order_status",
        "store_order_summary",
        "store_profile",
        "store_order_conversations",
        "store_order_details",
      ],
      requiredLayoutSlots: [
        "store_order_status",
        "store_order_summary",
        "store_profile",
        "store_order_conversations",
        "store_order_details",
      ],
    });
    expect(defaultScreenLayout("client_store_orders")?.document).toMatchObject({
      type: "column",
      children: [
        { props: { name: "store_order_status" } },
        { props: { name: "store_order_summary" } },
        { props: { name: "store_profile" } },
        { props: { name: "store_order_conversations" } },
        { props: { name: "store_order_details" } },
      ],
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

  it("registers the full driver network composition as native screen slots", () => {
    expect(screenDefinition("provider_network")).toMatchObject({
      audience: "PROVIDER",
      layoutSlots: [
        "provider_network_header",
        "provider_network_navigation",
        "native_content",
      ],
      requiredLayoutSlots: [
        "provider_network_header",
        "provider_network_navigation",
        "native_content",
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
      if (screen.key === "provider_network") {
        expect(layout?.blocks).toEqual([]);
        expect(layout?.document).toMatchObject({
          type: "safe_area",
          children: [
            {
              type: "column",
              children: [
                {
                  type: "native_slot",
                  props: { name: "provider_network_header" },
                },
                {
                  type: "native_slot",
                  props: { name: "native_content" },
                },
                {
                  type: "native_slot",
                  props: { name: "provider_network_navigation" },
                },
              ],
            },
          ],
        });
        continue;
      }
      if (screen.key === "client_store_orders") {
        expect(layout?.blocks).toEqual([]);
        expect(layout?.document).toMatchObject({
          type: "column",
          children: [
            { props: { name: "store_order_status" } },
            { props: { name: "store_order_summary" } },
            { props: { name: "store_profile" } },
            { props: { name: "store_order_conversations" } },
            { props: { name: "store_order_details" } },
          ],
        });
        continue;
      }
      expect(layout?.blocks.map((block) => block.type)).toEqual([
        "screen_title",
        "native_content",
      ]);
    }
  });

  it("stores the server-driven driver network composition in its migration", () => {
    const migration = readFileSync(
      new URL(
        "../../cloudflare_migrations/1050_provider_network_layout.sql",
        import.meta.url,
      ),
      "utf8",
    );
    expect(migration).toContain('"provider_network_header"');
    expect(migration).toContain('"native_content"');
    expect(migration).toContain('"provider_network_navigation"');
  });

  it("publishes the delivery tracking order in a D1 migration", () => {
    const migration = readFileSync(
      new URL(
        "../../cloudflare_migrations/1054_store_order_tracking_layout.sql",
        import.meta.url,
      ),
      "utf8",
    );
    const slotOrder = [
      "store_order_status",
      "store_order_summary",
      "store_profile",
      "store_order_conversations",
      "store_order_details",
    ];
    let previousIndex = -1;
    for (const slot of slotOrder) {
      const currentIndex = migration.indexOf(slot);
      expect(currentIndex).toBeGreaterThan(previousIndex);
      previousIndex = currentIndex;
    }
  });

  it("seeds every non-home screen into the D1 layouts migration", () => {
    const migration = readFileSync(
      new URL(
        "../../cloudflare_migrations/1048_seed_screen_layouts.sql",
        import.meta.url,
      ),
      "utf8",
    ) + readFileSync(
      new URL(
        "../../cloudflare_migrations/1087_seed_client_beauty_layouts.sql",
        import.meta.url,
      ),
      "utf8",
    );
    for (const screen of SCREEN_REGISTRY) {
      if (screen.key === "client_home" || screen.key === "provider_home") {
        continue;
      }
      expect(migration).toContain(`'${screen.key}'`);
    }
  });
});
