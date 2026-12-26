-- Seller Foundation for Marketplace Multi-Seller
-- This migration adds the core Seller entity and module links for marketplace functionality.
-- Compatible with existing Store, CatalogProduct, CatalogOffer, CatalogInventoryBalance tables.

-- ============================================================================
-- SELLER CORE
-- ============================================================================

CREATE TABLE IF NOT EXISTS "Seller" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "handle" TEXT NOT NULL UNIQUE,                    -- subdomain: academia-joao
  "name" TEXT NOT NULL,
  "legal_name" TEXT,                                -- razão social
  "tax_id" TEXT,                                    -- CNPJ/CPF
  "type" TEXT NOT NULL DEFAULT 'store',             -- store|service|hybrid
  "status" TEXT NOT NULL DEFAULT 'pending',         -- pending|active|suspended|terminated
  "commission_rate_bps" INTEGER NOT NULL DEFAULT 1500, -- 15% default
  "payout_account_id" TEXT,                         -- FK PayoutAccount (Stripe Connect)
  "address_id" TEXT,                                -- FK Address (existing)
  "settings_json" TEXT NOT NULL DEFAULT '{}',       -- {theme, colors, logo, hours, delivery_rules, appointment_config}
  "created_at" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS "Seller_status_idx" ON "Seller"("status");
CREATE INDEX IF NOT EXISTS "Seller_type_idx" ON "Seller"("type");
CREATE INDEX IF NOT EXISTS "Seller_handle_idx" ON "Seller"("handle");

-- Seller Members (team) + RBAC
CREATE TABLE IF NOT EXISTS "SellerMember" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "seller_id" TEXT NOT NULL REFERENCES "Seller"("id") ON DELETE CASCADE,
  "user_id" TEXT NOT NULL,                          -- FK User (D1 User table)
  "role" TEXT NOT NULL,                             -- owner|manager|staff|delivery
  "invite_token" TEXT,                              -- JWT for invitation
  "invite_expires_at" TEXT,
  "created_at" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE ("seller_id", "user_id")
);
CREATE INDEX IF NOT EXISTS "SellerMember_user_idx" ON "SellerMember"("user_id");
CREATE INDEX IF NOT EXISTS "SellerMember_invite_idx" ON "SellerMember"("invite_token") WHERE "invite_token" IS NOT NULL;

-- ============================================================================
-- MODULE LINKS (Seller ↔ Catalog)
-- ============================================================================

-- Seller ↔ CatalogProduct (which products this seller sells)
CREATE TABLE IF NOT EXISTS "SellerCatalogProductLink" (
  "seller_id" TEXT NOT NULL REFERENCES "Seller"("id") ON DELETE CASCADE,
  "product_id" TEXT NOT NULL REFERENCES "CatalogProduct"("id") ON DELETE CASCADE,
  "status" TEXT NOT NULL DEFAULT 'active',          -- active|draft|archived
  "seller_sku" TEXT,                                -- seller's own SKU
  "created_at" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY ("seller_id", "product_id")
);
CREATE INDEX IF NOT EXISTS "SellerCatalogProductLink_product_idx" ON "SellerCatalogProductLink"("product_id");

-- Seller ↔ CatalogOffer (which offers this seller sells, with commission override)
CREATE TABLE IF NOT EXISTS "SellerOfferLink" (
  "seller_id" TEXT NOT NULL REFERENCES "Seller"("id") ON DELETE CASCADE,
  "offer_id" TEXT NOT NULL REFERENCES "CatalogOffer"("id") ON DELETE CASCADE,
  "commission_bps" INTEGER,                         -- override default commission
  "created_at" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY ("seller_id", "offer_id")
);
CREATE INDEX IF NOT EXISTS "SellerOfferLink_offer_idx" ON "SellerOfferLink"("offer_id");

-- Seller ↔ Inventory (seller-specific inventory per offer+location)
CREATE TABLE IF NOT EXISTS "SellerInventoryLink" (
  "seller_id" TEXT NOT NULL REFERENCES "Seller"("id") ON DELETE CASCADE,
  "offer_id" TEXT NOT NULL REFERENCES "CatalogOffer"("id") ON DELETE CASCADE,
  "location_key" TEXT NOT NULL DEFAULT 'default',
  "quantity" INTEGER NOT NULL DEFAULT 0 CHECK ("quantity" >= 0),
  "reserved_quantity" INTEGER NOT NULL DEFAULT 0 CHECK ("reserved_quantity" >= 0),
  "updated_at" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY ("seller_id", "offer_id", "location_key")
);
CREATE INDEX IF NOT EXISTS "SellerInventoryLink_offer_location_idx" ON "SellerInventoryLink"("offer_id", "location_key");

-- ============================================================================
-- COMMISSION RULES
-- ============================================================================

CREATE TABLE IF NOT EXISTS "CommissionRule" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "seller_id" TEXT REFERENCES "Seller"("id") ON DELETE CASCADE,  -- NULL = global rule
  "category_id" TEXT REFERENCES "CatalogCategory"("id") ON DELETE SET NULL,
  "min_amount_cents" INTEGER,
  "max_amount_cents" INTEGER,
  "rate_bps" INTEGER NOT NULL,                        -- basis points (1500 = 15%)
  "priority" INTEGER NOT NULL DEFAULT 0,              -- higher = more specific
  "created_at" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS "CommissionRule_seller_idx" ON "CommissionRule"("seller_id");
CREATE INDEX IF NOT EXISTS "CommissionRule_category_idx" ON "CommissionRule"("category_id");

-- ============================================================================
-- PAYOUT (Stripe Connect Split)
-- ============================================================================

CREATE TABLE IF NOT EXISTS "PayoutAccount" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "seller_id" TEXT NOT NULL UNIQUE REFERENCES "Seller"("id") ON DELETE CASCADE,
  "stripe_account_id" TEXT NOT NULL,
  "status" TEXT NOT NULL DEFAULT 'pending',           -- pending|active|restricted|rejected
  "onboarding_completed_at" TEXT,
  "capabilities_json" TEXT,                           -- Stripe capabilities snapshot
  "created_at" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE TABLE IF NOT EXISTS "Payout" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "seller_id" TEXT NOT NULL REFERENCES "Seller"("id") ON DELETE CASCADE,
  "order_group_seller_id" TEXT,                       -- FK OrderGroupSeller (future)
  "amount_cents" INTEGER NOT NULL CHECK ("amount_cents" > 0),
  "status" TEXT NOT NULL DEFAULT 'pending',           -- pending|processing|paid|failed
  "stripe_transfer_id" TEXT,
  "failure_reason" TEXT,
  "created_at" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "paid_at" TEXT
);
CREATE INDEX IF NOT EXISTS "Payout_seller_status_idx" ON "Payout"("seller_id", "status");
CREATE INDEX IF NOT EXISTS "Payout_created_idx" ON "Payout"("created_at");

-- ============================================================================
-- ORDER GROUP (Multi-Seller Cart Split)
-- ============================================================================

CREATE TABLE IF NOT EXISTS "OrderGroup" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "user_id" TEXT NOT NULL,                            -- FK User
  "status" TEXT NOT NULL DEFAULT 'PENDING_PAYMENT',   -- PENDING_PAYMENT|PAID|PARTIAL|CANCELLED|REFUNDED
  "total_cents" INTEGER NOT NULL CHECK ("total_cents" >= 0),
  "currency" TEXT NOT NULL DEFAULT 'BRL',
  "payment_intent_id" TEXT,                           -- Stripe PaymentIntent ID
  "notes" TEXT,
  "created_at" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "paid_at" TEXT
);
CREATE INDEX IF NOT EXISTS "OrderGroup_user_created_idx" ON "OrderGroup"("user_id", "created_at" DESC);
CREATE INDEX IF NOT EXISTS "OrderGroup_status_idx" ON "OrderGroup"("status");
CREATE INDEX IF NOT EXISTS "OrderGroup_payment_intent_idx" ON "OrderGroup"("payment_intent_id");

CREATE TABLE IF NOT EXISTS "OrderGroupSeller" (
  "order_group_id" TEXT NOT NULL REFERENCES "OrderGroup"("id") ON DELETE CASCADE,
  "seller_id" TEXT NOT NULL REFERENCES "Seller"("id") ON DELETE RESTRICT,
  "order_id" TEXT NOT NULL,                           -- CatalogOrder ID for this seller
  "subtotal_cents" INTEGER NOT NULL CHECK ("subtotal_cents" >= 0),
  "commission_cents" INTEGER NOT NULL DEFAULT 0,
  "platform_fee_cents" INTEGER NOT NULL DEFAULT 0,
  "delivery_fee_cents" INTEGER NOT NULL DEFAULT 0,
  "seller_net_cents" INTEGER NOT NULL,                -- subtotal - commission - platform_fee + delivery
  "commission_rate_bps" INTEGER NOT NULL,             -- snapshot at order time
  "payout_status" TEXT NOT NULL DEFAULT 'pending',    -- pending|processing|paid|failed
  "payout_id" TEXT,                                   -- FK Payout
  "created_at" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  PRIMARY KEY ("order_group_id", "seller_id")
);
CREATE INDEX IF NOT EXISTS "OrderGroupSeller_seller_idx" ON "OrderGroupSeller"("seller_id");
CREATE INDEX IF NOT EXISTS "OrderGroupSeller_payout_idx" ON "OrderGroupSeller"("payout_id");

-- ============================================================================
-- APPOINTMENT ENGINE (Resource + Capacity)
-- ============================================================================

CREATE TABLE IF NOT EXISTS "AppointmentResource" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "seller_id" TEXT NOT NULL REFERENCES "Seller"("id") ON DELETE CASCADE,
  "name" TEXT NOT NULL,
  "description" TEXT,
  "type" TEXT NOT NULL,                               -- room|equipment|professional|vehicle
  "capacity" INTEGER NOT NULL DEFAULT 1,              -- simultaneous bookings
  "buffer_minutes" INTEGER NOT NULL DEFAULT 0,        -- gap between appointments
  "advance_booking_days" INTEGER NOT NULL DEFAULT 60, -- max days ahead
  "min_lead_time_minutes" INTEGER NOT NULL DEFAULT 30,
  "timezone" TEXT NOT NULL DEFAULT 'America/Sao_Paulo',
  "active" INTEGER NOT NULL DEFAULT 1 CHECK ("active" IN (0, 1)),
  "created_at" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);
CREATE INDEX IF NOT EXISTS "AppointmentResource_seller_idx" ON "AppointmentResource"("seller_id");

CREATE TABLE IF NOT EXISTS "AppointmentSlot" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "resource_id" TEXT NOT NULL REFERENCES "AppointmentResource"("id") ON DELETE CASCADE,
  "starts_at" TEXT NOT NULL,                          -- ISO8601
  "ends_at" TEXT NOT NULL,                            -- ISO8601
  "capacity" INTEGER NOT NULL DEFAULT 1,              -- available spots (0 = blocked)
  "is_blocked" INTEGER NOT NULL DEFAULT 0 CHECK ("is_blocked" IN (0, 1)),
  "block_reason" TEXT,
  "created_at" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE ("resource_id", "starts_at")
);
CREATE INDEX IF NOT EXISTS "AppointmentSlot_resource_time_idx" ON "AppointmentSlot"("resource_id", "starts_at");
CREATE INDEX IF NOT EXISTS "AppointmentSlot_time_idx" ON "AppointmentSlot"("starts_at", "ends_at");

CREATE TABLE IF NOT EXISTS "Appointment" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "seller_id" TEXT NOT NULL REFERENCES "Seller"("id") ON DELETE CASCADE,
  "resource_id" TEXT NOT NULL REFERENCES "AppointmentResource"("id") ON DELETE RESTRICT,
  "slot_id" TEXT NOT NULL REFERENCES "AppointmentSlot"("id") ON DELETE RESTRICT,
  "user_id" TEXT NOT NULL,                            -- FK User (client)
  "service_offer_id" TEXT,                            -- FK CatalogOffer (if booking a service)
  "status" TEXT NOT NULL DEFAULT 'confirmed',         -- confirmed|cancelled|completed|no_show
  "notes" TEXT,
  "client_name" TEXT,
  "client_phone" TEXT,
  "client_email" TEXT,
  "metadata_json" TEXT,                               -- custom fields
  "created_at" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "confirmed_at" TEXT,
  "cancelled_at" TEXT,
  "completed_at" TEXT
);
CREATE INDEX IF NOT EXISTS "Appointment_seller_status_idx" ON "Appointment"("seller_id", "status");
CREATE INDEX IF NOT EXISTS "Appointment_user_idx" ON "Appointment"("user_id");
CREATE INDEX IF NOT EXISTS "Appointment_slot_idx" ON "Appointment"("slot_id");
CREATE INDEX IF NOT EXISTS "Appointment_resource_time_idx" ON "Appointment"("resource_id", "created_at");