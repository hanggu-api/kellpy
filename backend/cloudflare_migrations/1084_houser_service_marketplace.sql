-- Houser.com-style Service Marketplace Migration
-- Adds: Regional pricing, Provider SKUs, Service Requests, Quotes, Milestones, Booking slots, Vetting, Guarantee

-- Regional pricing multipliers for MA (Maranhão) and Imperatriz
CREATE TABLE IF NOT EXISTS "RegionalPrice" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "serviceOfferingId" TEXT NOT NULL REFERENCES "ServiceOffering"("id") ON DELETE CASCADE,
  "state" TEXT NOT NULL, -- 'MA'
  "city" TEXT, -- 'IMPERATRIZ' or null for state-wide
  "multiplier" REAL NOT NULL DEFAULT 1.0 CHECK ("multiplier" > 0 AND "multiplier" <= 2.0),
  "basePriceCents" INTEGER NOT NULL CHECK ("basePriceCents" >= 0),
  "active" INTEGER NOT NULL DEFAULT 1 CHECK ("active" IN (0,1)),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE ("serviceOfferingId", "state", "city")
);

CREATE INDEX IF NOT EXISTS "RegionalPrice_offering_state_city_idx"
  ON "RegionalPrice"("serviceOfferingId", "state", "city");

-- Individual provider services (provider offers specific SKUs)
CREATE TABLE IF NOT EXISTS "ProviderService" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "providerId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "serviceOfferingId" TEXT NOT NULL REFERENCES "ServiceOffering"("id") ON DELETE RESTRICT,
  "customPriceCents" INTEGER, -- Provider can set custom price (within bounds)
  "available" INTEGER NOT NULL DEFAULT 1 CHECK ("available" IN (0,1)),
  "serviceRadiusKm" INTEGER NOT NULL DEFAULT 50 CHECK ("serviceRadiusKm" BETWEEN 1 AND 150),
  "portfolioImagesJson" TEXT, -- JSON array of portfolio image URLs
  "description" TEXT, -- Provider's description for this service
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE ("providerId", "serviceOfferingId")
);

CREATE INDEX IF NOT EXISTS "ProviderService_provider_active_idx"
  ON "ProviderService"("providerId", "available");
CREATE INDEX IF NOT EXISTS "ProviderService_offering_active_idx"
  ON "ProviderService"("serviceOfferingId", "available");

-- Service requests (Houser-style: client requests a specific service)
CREATE TABLE IF NOT EXISTS "ServiceRequest" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "clientId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "serviceOfferingId" TEXT NOT NULL REFERENCES "ServiceOffering"("id") ON DELETE RESTRICT,
  "professionCode" TEXT NOT NULL REFERENCES "ServiceProfession"("cboCode") ON DELETE RESTRICT,
  "propertyAddress" TEXT NOT NULL,
  "propertyLatitude" REAL NOT NULL,
  "propertyLongitude" REAL NOT NULL,
  "propertyCity" TEXT NOT NULL,
  "propertyState" TEXT NOT NULL DEFAULT 'MA',
  "propertyNeighborhood" TEXT,
  "propertyDetailsJson" TEXT, -- {areaM2, photos[], accessNotes, urgency}
  "requestType" TEXT NOT NULL CHECK ("requestType" IN ('SCHEDULED', 'EMERGENCY', 'FLEXIBLE')),
  "preferredDate" TEXT, -- ISO date for scheduled
  "preferredTimeSlot" TEXT, -- 'morning' | 'afternoon' | 'evening' | specific slot
  "description" TEXT NOT NULL,
  "status" TEXT NOT NULL DEFAULT 'OPEN'
    CHECK ("status" IN ('OPEN', 'QUOTED', 'PROVIDER_SELECTED', 'SCHEDULED', 'IN_PROGRESS', 'COMPLETED', 'CANCELLED', 'DISPUTED', 'WARRANTY')),
  "selectedProviderId" TEXT REFERENCES "User"("id") ON DELETE SET NULL,
  "selectedQuoteId" TEXT,
  "totalQuotedCents" INTEGER,
  "platformFeeCents" INTEGER,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "scheduledAt" TEXT,
  "completedAt" TEXT
);

CREATE INDEX IF NOT EXISTS "ServiceRequest_client_status_created_idx"
  ON "ServiceRequest"("clientId", "status", "createdAt");
CREATE INDEX IF NOT EXISTS "ServiceRequest_provider_status_idx"
  ON "ServiceRequest"("selectedProviderId", "status");
CREATE INDEX IF NOT EXISTS "ServiceRequest_offering_city_status_idx"
  ON "ServiceRequest"("serviceOfferingId", "propertyCity", "status");
CREATE INDEX IF NOT EXISTS "ServiceRequest_scheduled_idx"
  ON "ServiceRequest"("scheduledAt") WHERE "scheduledAt" IS NOT NULL;

-- Provider quotes for service requests
CREATE TABLE IF NOT EXISTS "ServiceQuote" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "requestId" TEXT NOT NULL REFERENCES "ServiceRequest"("id") ON DELETE CASCADE,
  "providerId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "providerServiceId" TEXT NOT NULL REFERENCES "ProviderService"("id") ON DELETE CASCADE,
  "laborCents" INTEGER NOT NULL CHECK ("laborCents" >= 0),
  "materialCents" INTEGER NOT NULL DEFAULT 0 CHECK ("materialCents" >= 0),
  "platformFeeCents" INTEGER NOT NULL CHECK ("platformFeeCents" >= 0),
  "totalCents" INTEGER NOT NULL CHECK ("totalCents" >= 0),
  "regionalMultiplier" REAL NOT NULL,
  "validUntil" TEXT NOT NULL, -- ISO timestamp
  "status" TEXT NOT NULL DEFAULT 'PENDING'
    CHECK ("status" IN ('PENDING', 'ACCEPTED', 'DECLINED', 'EXPIRED', 'WITHDRAWN')),
  "providerNote" TEXT,
  "materialBreakdownJson" TEXT, -- JSON array of {item, quantity, unitPrice, total}
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "respondedAt" TEXT
);

CREATE INDEX IF NOT EXISTS "ServiceQuote_request_status_idx"
  ON "ServiceQuote"("requestId", "status");
CREATE INDEX IF NOT EXISTS "ServiceQuote_provider_status_idx"
  ON "ServiceQuote"("providerId", "status");

-- Escrow milestones for service requests
CREATE TABLE IF NOT EXISTS "ServiceMilestone" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "requestId" TEXT NOT NULL REFERENCES "ServiceRequest"("id") ON DELETE CASCADE,
  "quoteId" TEXT NOT NULL REFERENCES "ServiceQuote"("id") ON DELETE CASCADE,
  "milestoneNumber" INTEGER NOT NULL CHECK ("milestoneNumber" BETWEEN 1 AND 5),
  "title" TEXT NOT NULL, -- 'Material Delivery', 'Labor Start', 'Completion', 'Inspection', 'Warranty Hold'
  "description" TEXT,
  "amountCents" INTEGER NOT NULL CHECK ("amountCents" >= 0),
  "status" TEXT NOT NULL DEFAULT 'PENDING'
    CHECK ("status" IN ('PENDING', 'RELEASED', 'HELD', 'REFUNDED', 'DISPUTED')),
  "releaseTrigger" TEXT NOT NULL
    CHECK ("releaseTrigger" IN ('AUTO', 'CLIENT_APPROVAL', 'PROVIDER_COMPLETION', 'ADMIN', 'TIME_BASED')),
  "scheduledReleaseAt" TEXT,
  "releasedAt" TEXT,
  "releaseNote" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "ServiceMilestone_request_idx"
  ON "ServiceMilestone"("requestId", "milestoneNumber");

-- Booking slots for provider availability
CREATE TABLE IF NOT EXISTS "BookingSlot" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "providerId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "providerServiceId" TEXT NOT NULL REFERENCES "ProviderService"("id") ON DELETE CASCADE,
  "date" TEXT NOT NULL, -- ISO date (YYYY-MM-DD)
  "startTime" TEXT NOT NULL, -- HH:MM
  "endTime" TEXT NOT NULL, -- HH:MM
  "timezone" TEXT NOT NULL DEFAULT 'America/Fortaleza',
  "isRecurring" INTEGER NOT NULL DEFAULT 0 CHECK ("isRecurring" IN (0,1)),
  "recurrenceRule" TEXT, -- RFC 5545 RRULE
  "maxBookings" INTEGER NOT NULL DEFAULT 1 CHECK ("maxBookings" >= 1),
  "currentBookings" INTEGER NOT NULL DEFAULT 0 CHECK ("currentBookings" >= 0),
  "status" TEXT NOT NULL DEFAULT 'AVAILABLE'
    CHECK ("status" IN ('AVAILABLE', 'FULL', 'BLOCKED', 'PAST')),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  UNIQUE ("providerServiceId", "date", "startTime", "endTime")
);

CREATE INDEX IF NOT EXISTS "BookingSlot_provider_date_status_idx"
  ON "BookingSlot"("providerId", "date", "status");
CREATE INDEX IF NOT EXISTS "BookingSlot_service_date_status_idx"
  ON "BookingSlot"("providerServiceId", "date", "status");

-- Provider onboarding workflow (background + technical + biometric)
CREATE TABLE IF NOT EXISTS "ProviderOnboarding" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "providerId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE UNIQUE,
  "currentStep" INTEGER NOT NULL DEFAULT 1 CHECK ("currentStep" BETWEEN 1 AND 5),
  "status" TEXT NOT NULL DEFAULT 'IN_PROGRESS'
    CHECK ("status" IN ('IN_PROGRESS', 'UNDER_REVIEW', 'APPROVED', 'REJECTED', 'REQUIRES_ACTION')),
  "step1IdentityJson" TEXT, -- {documentType, documentNumber, selfieUrl, livenessSessionId, verifiedAt}
  "step2BackgroundJson" TEXT, -- {criminalCheckId, creditCheckId, status, reportUrl, verifiedAt}
  "step3TechnicalJson" TEXT, -- {certifications[], tradeLicenseNumber, portfolioUrls[], verifiedAt}
  "step4BiometricJson" TEXT, -- {livenessSessionId, faceMatchScore, verifiedAt}
  "step5ContractJson" TEXT, -- {termsAcceptedAt, contractVersion, signedDocumentUrl}
  "rejectionReason" TEXT,
  "reviewedBy" TEXT REFERENCES "User"("id") ON DELETE SET NULL,
  "reviewedAt" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "ProviderOnboarding_status_idx"
  ON "ProviderOnboarding"("status");

-- Provider skill validations (certifications, licenses)
CREATE TABLE IF NOT EXISTS "ProviderSkillValidation" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "providerId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "serviceOfferingId" TEXT NOT NULL REFERENCES "ServiceOffering"("id") ON DELETE RESTRICT,
  "certificationType" TEXT NOT NULL, -- 'CREA', 'CAU', 'COREN', 'CRC', 'TRADE_LICENSE', 'MANUFACTURER', 'OTHER'
  "certificationNumber" TEXT,
  "issuingBody" TEXT,
  "issueDate" TEXT,
  "expiryDate" TEXT,
  "documentUrl" TEXT,
  "verified" INTEGER NOT NULL DEFAULT 0 CHECK ("verified" IN (0,1)),
  "verifiedBy" TEXT REFERENCES "User"("id") ON DELETE SET NULL,
  "verifiedAt" TEXT,
  "notes" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "ProviderSkillValidation_provider_offering_idx"
  ON "ProviderSkillValidation"("providerId", "serviceOfferingId");
CREATE INDEX IF NOT EXISTS "ProviderSkillValidation_verified_idx"
  ON "ProviderSkillValidation"("verified");

-- 60-day guarantee claims
CREATE TABLE IF NOT EXISTS "GuaranteeClaim" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "requestId" TEXT NOT NULL REFERENCES "ServiceRequest"("id") ON DELETE CASCADE,
  "clientId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "providerId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "claimType" TEXT NOT NULL
    CHECK ("claimType" IN ('DEFECTIVE_WORK', 'MATERIAL_DEFECT', 'INCOMPLETE_SERVICE', 'PROPERTY_DAMAGE', 'SAFETY_HAZARD')),
  "description" TEXT NOT NULL,
  "evidenceUrlsJson" TEXT, -- JSON array of photo/video URLs
  "status" TEXT NOT NULL DEFAULT 'OPEN'
    CHECK ("status" IN ('OPEN', 'UNDER_REVIEW', 'PROVIDER_RESPONSE', 'MEDIATION', 'RESOLVED_CLIENT', 'RESOLVED_PROVIDER', 'ESCALATED', 'CLOSED')),
  "resolution" TEXT,
  "refundAmountCents" INTEGER DEFAULT 0 CHECK ("refundAmountCents" >= 0),
  "reworkRequired" INTEGER NOT NULL DEFAULT 0 CHECK ("reworkRequired" IN (0,1)),
  "adminNotes" TEXT,
  "reviewedBy" TEXT REFERENCES "User"("id") ON DELETE SET NULL,
  "reviewedAt" TEXT,
  "resolvedAt" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "GuaranteeClaim_request_idx"
  ON "GuaranteeClaim"("requestId");
CREATE INDEX IF NOT EXISTS "GuaranteeClaim_provider_status_idx"
  ON "GuaranteeClaim"("providerId", "status");
CREATE INDEX IF NOT EXISTS "GuaranteeClaim_client_status_idx"
  ON "GuaranteeClaim"("clientId", "status");

-- Chat messages between client and provider
CREATE TABLE IF NOT EXISTS "ChatMessage" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "requestId" TEXT NOT NULL REFERENCES "ServiceRequest"("id") ON DELETE CASCADE,
  "senderId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "message" TEXT NOT NULL CHECK (length(trim("message")) BETWEEN 1 AND 2000),
  "messageType" TEXT NOT NULL DEFAULT 'TEXT'
    CHECK ("messageType" IN ('TEXT', 'IMAGE', 'VOICE', 'SYSTEM', 'QUOTE', 'MILESTONE', 'PAYMENT')),
  "metadataJson" TEXT, -- For system messages: {type, data}
  "readAt" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "ChatMessage_request_created_idx"
  ON "ChatMessage"("requestId", "createdAt");
CREATE INDEX IF NOT EXISTS "ChatMessage_sender_created_idx"
  ON "ChatMessage"("senderId", "createdAt");

-- Provider bank account for payouts
CREATE TABLE IF NOT EXISTS "ProviderBankAccount" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "providerId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE UNIQUE,
  "bankCode" TEXT NOT NULL, -- ISPB code
  "bankName" TEXT NOT NULL,
  "accountType" TEXT NOT NULL CHECK ("accountType" IN ('CHECKING', 'SAVINGS', 'PAYMENT')),
  "accountNumber" TEXT NOT NULL, -- Encrypted
  "branchCode" TEXT NOT NULL,
  "holderName" TEXT NOT NULL,
  "holderDocument" TEXT NOT NULL, -- CPF/CNPJ encrypted
  "pixKey" TEXT,
  "verified" INTEGER NOT NULL DEFAULT 0 CHECK ("verified" IN (0,1)),
  "verifiedAt" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

-- Provider payouts
CREATE TABLE IF NOT EXISTS "ProviderPayout" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "providerId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "requestId" TEXT NOT NULL REFERENCES "ServiceRequest"("id") ON DELETE CASCADE,
  "milestoneId" TEXT REFERENCES "ServiceMilestone"("id") ON DELETE SET NULL,
  "amountCents" INTEGER NOT NULL CHECK ("amountCents" > 0),
  "platformFeeCents" INTEGER NOT NULL DEFAULT 0 CHECK ("platformFeeCents" >= 0),
  "netAmountCents" INTEGER NOT NULL CHECK ("netAmountCents" > 0),
  "status" TEXT NOT NULL DEFAULT 'PENDING'
    CHECK ("status" IN ('PENDING', 'PROCESSING', 'COMPLETED', 'FAILED', 'CANCELLED')),
  "pixTransactionId" TEXT,
  "failureReason" TEXT,
  "scheduledFor" TEXT NOT NULL,
  "processedAt" TEXT,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "ProviderPayout_provider_status_idx"
  ON "ProviderPayout"("providerId", "status");
CREATE INDEX IF NOT EXISTS "ProviderPayout_scheduled_idx"
  ON "ProviderPayout"("scheduledFor") WHERE "status"='PENDING';

-- Service request payments (escrow)
CREATE TABLE IF NOT EXISTS "ServicePayment" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "requestId" TEXT NOT NULL REFERENCES "ServiceRequest"("id") ON DELETE CASCADE,
  "clientId" TEXT NOT NULL REFERENCES "User"("id") ON DELETE CASCADE,
  "amountCents" INTEGER NOT NULL CHECK ("amountCents" > 0),
  "currency" TEXT NOT NULL DEFAULT 'BRL',
  "paymentMethod" TEXT NOT NULL
    CHECK ("paymentMethod" IN ('STRIPE', 'MERCADOPAGO', 'PIX', 'BOLETO', 'CASH')),
  "status" TEXT NOT NULL DEFAULT 'PENDING'
    CHECK ("status" IN ('PENDING', 'AUTHORIZED', 'CAPTURED', 'HELD_ESCROW', 'RELEASED', 'REFUNDED', 'FAILED', 'CANCELLED')),
  "stripePaymentIntentId" TEXT,
  "mercadopagoPaymentId" TEXT,
  "pixTransactionId" TEXT,
  "escrowReleasedAt" TEXT,
  "refundedAmountCents" INTEGER DEFAULT 0 CHECK ("refundedAmountCents" >= 0),
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "ServicePayment_request_idx"
  ON "ServicePayment"("requestId");
CREATE INDEX IF NOT EXISTS "ServicePayment_status_idx"
  ON "ServicePayment"("status");

-- Material items for SKU pricing (pre-defined materials per service)
CREATE TABLE IF NOT EXISTS "ServiceMaterialItem" (
  "id" TEXT NOT NULL PRIMARY KEY,
  "serviceOfferingId" TEXT NOT NULL REFERENCES "ServiceOffering"("id") ON DELETE CASCADE,
  "name" TEXT NOT NULL,
  "unit" TEXT NOT NULL, -- 'm2', 'm', 'un', 'kg', 'l', 'cx'
  "basePriceCents" INTEGER NOT NULL CHECK ("basePriceCents" >= 0),
  "defaultQuantity" REAL NOT NULL DEFAULT 1,
  "category" TEXT, -- 'pipe', 'wire', 'paint', 'tile', 'cement', 'fixture'
  "active" INTEGER NOT NULL DEFAULT 1 CHECK ("active" IN (0,1)),
  "sortOrder" INTEGER NOT NULL DEFAULT 0,
  "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS "ServiceMaterialItem_offering_active_idx"
  ON "ServiceMaterialItem"("serviceOfferingId", "active");