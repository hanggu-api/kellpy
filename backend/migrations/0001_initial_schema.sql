-- CreateTable
CREATE TABLE "AuditLog" (
    "id" TEXT NOT NULL,
    "actorId" TEXT,
    "action" TEXT NOT NULL,
    "entityType" TEXT NOT NULL,
    "entityId" TEXT,
    "metadata" TEXT,
    "ip" TEXT,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "AuditLog_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "GooglePlaceSuggestion" (
    "id" TEXT NOT NULL,
    "searchInput" TEXT NOT NULL,
    "predictionPlaceId" TEXT NOT NULL,
    "description" TEXT NOT NULL,
    "mainText" TEXT NOT NULL,
    "secondaryText" TEXT NOT NULL,
    "distanceMeters" INTEGER NOT NULL DEFAULT 0,
    "types" TEXT NOT NULL,
    "structuredFormatting" TEXT NOT NULL,
    "lat" REAL,
    "lng" REAL,
    "isEstablishment" INTEGER NOT NULL DEFAULT 0,
    "googleResponse" TEXT,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "GooglePlaceSuggestion_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "GooglePlaceDetail" (
    "id" TEXT NOT NULL,
    "placeId" TEXT NOT NULL,
    "name" TEXT,
    "formattedAddress" TEXT,
    "formattedPhoneNumber" TEXT,
    "internationalPhoneNumber" TEXT,
    "website" TEXT,
    "rating" REAL,
    "userRatingsTotal" INTEGER,
    "openingHours" TEXT,
    "weekdayText" TEXT,
    "priceLevel" INTEGER,
    "lat" REAL,
    "lng" REAL,
    "types" TEXT,
    "googleResponse" TEXT,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "GooglePlaceDetail_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "ImportedPlace" (
    "id" TEXT NOT NULL,
    "googlePlaceId" TEXT,
    "name" TEXT NOT NULL,
    "address" TEXT NOT NULL,
    "neighborhood" TEXT,
    "city" TEXT NOT NULL DEFAULT 'Imperatriz',
    "state" TEXT NOT NULL DEFAULT 'MA',
    "postcode" TEXT,
    "lat" REAL NOT NULL,
    "lng" REAL NOT NULL,
    "category" TEXT NOT NULL,
    "phone" TEXT,
    "website" TEXT,
    "openingHours" TEXT,
    "openNow" INTEGER,
    "source" TEXT NOT NULL DEFAULT 'import',
    "cityContext" TEXT NOT NULL DEFAULT 'Imperatriz-MA',
    "active" INTEGER NOT NULL DEFAULT 1,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TEXT NOT NULL,

    CONSTRAINT "ImportedPlace_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "Medicine" (
    "id" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "dosage" TEXT,
    "maker" TEXT,
    "category" TEXT NOT NULL DEFAULT 'geral',
    "imageUrl" TEXT,
    "active" INTEGER NOT NULL DEFAULT 1,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TEXT NOT NULL,

    CONSTRAINT "Medicine_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "NegotiationOffer" (
    "id" TEXT NOT NULL,
    "serviceRequestId" TEXT NOT NULL,
    "fromClientId" TEXT,
    "fromProviderId" TEXT,
    "price" REAL NOT NULL,
    "message" TEXT,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "NegotiationOffer_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "Pharmacy" (
    "id" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "address" TEXT NOT NULL,
    "neighborhood" TEXT,
    "city" TEXT NOT NULL DEFAULT 'Imperatriz',
    "state" TEXT NOT NULL DEFAULT 'MA',
    "zipCode" TEXT,
    "phone" TEXT,
    "whatsapp" TEXT,
    "website" TEXT,
    "instagram" TEXT,
    "logoUrl" TEXT,
    "imageUrl" TEXT,
    "lat" REAL NOT NULL,
    "lng" REAL NOT NULL,
    "h3Cell" TEXT,
    "is24h" INTEGER NOT NULL DEFAULT 0,
    "open" INTEGER NOT NULL DEFAULT 1,
    "source" TEXT NOT NULL DEFAULT 'curated',
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TEXT NOT NULL,

    CONSTRAINT "Pharmacy_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "PharmacyStock" (
    "id" TEXT NOT NULL,
    "pharmacyId" TEXT NOT NULL,
    "medicineId" TEXT NOT NULL,
    "price" REAL,
    "inStock" INTEGER NOT NULL DEFAULT 1,
    "updatedAt" TEXT NOT NULL,

    CONSTRAINT "PharmacyStock_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "Provider" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "bio" TEXT,
    "serviceAreaRadiusKm" REAL NOT NULL DEFAULT 20,
    "ratingAvg" REAL NOT NULL DEFAULT 0,
    "ratingCount" INTEGER NOT NULL DEFAULT 0,
    "available" INTEGER NOT NULL DEFAULT 0,
    "active" INTEGER NOT NULL DEFAULT 1,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TEXT NOT NULL,
    "vehicleType" TEXT,
    "vehicleModel" TEXT,
    "vehicleColor" TEXT,
    "vehiclePlate" TEXT,

    CONSTRAINT "Provider_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "ProviderLocation" (
    "id" TEXT NOT NULL,
    "providerId" TEXT NOT NULL,
    "lat" REAL NOT NULL,
    "lng" REAL NOT NULL,
    "heading" REAL,
    "speedKmh" REAL,
    "updatedAt" TEXT NOT NULL,
    "h3Cell" TEXT,

    CONSTRAINT "ProviderLocation_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "ProviderService" (
    "id" TEXT NOT NULL,
    "providerId" TEXT NOT NULL,
    "title" TEXT NOT NULL,
    "category" TEXT NOT NULL DEFAULT 'geral',
    "priceHint" REAL,
    "active" INTEGER NOT NULL DEFAULT 1,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "ProviderService_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "Review" (
    "id" TEXT NOT NULL,
    "serviceRequestId" TEXT NOT NULL,
    "subject" "TEXT" NOT NULL DEFAULT 'CLIENT_TO_PROVIDER',
    "reviewerId" TEXT NOT NULL,
    "providerId" TEXT,
    "rating" INTEGER NOT NULL,
    "comment" TEXT,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "targetUserId" TEXT,

    CONSTRAINT "Review_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "SearchIndexEntry" (
    "id" TEXT NOT NULL,
    "term" TEXT NOT NULL,
    "intent" TEXT NOT NULL,
    "weight" REAL NOT NULL DEFAULT 1,
    "hits" INTEGER NOT NULL DEFAULT 0,
    "source" TEXT NOT NULL DEFAULT 'seed',
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TEXT NOT NULL,

    CONSTRAINT "SearchIndexEntry_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "SearchQueryLog" (
    "id" TEXT NOT NULL,
    "userId" TEXT,
    "rawQuery" TEXT NOT NULL,
    "normalizedQuery" TEXT NOT NULL,
    "correctedQuery" TEXT,
    "intent" TEXT,
    "confidence" REAL,
    "resultCount" INTEGER NOT NULL DEFAULT 0,
    "selectedId" TEXT,
    "useful" INTEGER,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "SearchQueryLog_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "ServiceOffer" (
    "id" TEXT NOT NULL,
    "serviceRequestId" TEXT NOT NULL,
    "providerId" TEXT NOT NULL,
    "price" REAL NOT NULL,
    "message" TEXT,
    "status" "TEXT" NOT NULL DEFAULT 'PENDING',
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "respondedAt" TEXT,
    "attempts" INTEGER NOT NULL DEFAULT 1,
    "expiresAt" TEXT,

    CONSTRAINT "ServiceOffer_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "ServiceRequest" (
    "id" TEXT NOT NULL,
    "clientId" TEXT NOT NULL,
    "title" TEXT NOT NULL,
    "description" TEXT,
    "category" TEXT NOT NULL DEFAULT 'geral',
    "originAddress" TEXT NOT NULL,
    "originLat" REAL NOT NULL,
    "originLng" REAL NOT NULL,
    "destAddress" TEXT,
    "destLat" REAL,
    "destLng" REAL,
    "suggestedPrice" REAL,
    "baseFare" REAL,
    "finalAmount" REAL,
    "routeDistanceM" INTEGER,
    "routeDurationS" INTEGER,
    "expiresAt" TEXT,
    "status" "TEXT" NOT NULL DEFAULT 'PENDING',
    "providerId" TEXT,
    "acceptedOfferId" TEXT,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TEXT NOT NULL,
    "paymentMethod" TEXT NOT NULL DEFAULT 'CASH',
    "paymentStatus" "TEXT" NOT NULL DEFAULT 'PENDING',
    "paidAt" TEXT,
    "paymentExternalId" TEXT,
    "startPin" TEXT,
    "pinVerifiedAt" TEXT,
    "idempotencyKey" TEXT,
    "cancelledBy" TEXT,
    "cancellationReason" TEXT,
    "cancellationFee" REAL,
    "driverAcceptedAt" TEXT,
    "driverStartLat" REAL,
    "driverStartLng" REAL,
    "driverMovedAt" TEXT,
    "passenger500mNotifiedAt" TEXT,
    "driverArrivalNotifiedAt" TEXT,
    "arrivedAt" TEXT,
    "missedPickupAt" TEXT,
    "missedPickupLat" REAL,
    "missedPickupLng" REAL,
    "waitingStartedAt" TEXT,
    "waitingFreeUntil" TEXT,
    "waitingChargedAt" TEXT,
    "waitingSeconds" INTEGER,
    "waitingFee" REAL,
    "lastProviderLocationAt" TEXT,

    CONSTRAINT "ServiceRequest_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "RideStop" (
    "id" TEXT NOT NULL,
    "serviceRequestId" TEXT NOT NULL,
    "address" TEXT NOT NULL,
    "lat" REAL NOT NULL,
    "lng" REAL NOT NULL,
    "routeFee" REAL NOT NULL,
    "requestedAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "arrivedAt" TEXT,
    "completedAt" TEXT,

    CONSTRAINT "RideStop_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "FareAdjustment" (
    "id" TEXT NOT NULL,
    "serviceRequestId" TEXT NOT NULL,
    "type" "TEXT" NOT NULL,
    "amount" REAL NOT NULL,
    "reason" TEXT NOT NULL,
    "startedAt" TEXT,
    "endedAt" TEXT,
    "metadata" TEXT,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "FareAdjustment_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "PaymentTransaction" (
    "id" TEXT NOT NULL,
    "serviceRequestId" TEXT NOT NULL,
    "method" TEXT NOT NULL,
    "status" "TEXT" NOT NULL DEFAULT 'PENDING',
    "amount" REAL NOT NULL,
    "idempotencyKey" TEXT NOT NULL,
    "externalId" TEXT,
    "checkoutUrl" TEXT,
    "providerPayload" TEXT,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TEXT NOT NULL,

    CONSTRAINT "PaymentTransaction_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "SupportTicket" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "subject" TEXT NOT NULL,
    "message" TEXT NOT NULL,
    "status" TEXT NOT NULL DEFAULT 'OPEN',
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TEXT NOT NULL,

    CONSTRAINT "SupportTicket_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "User" (
    "id" TEXT NOT NULL,
    "email" TEXT,
    "phone" TEXT,
    "name" TEXT NOT NULL,
    "passwordHash" TEXT NOT NULL DEFAULT '',
    "googleId" TEXT,
    "appleId" TEXT,
    "avatarUrl" TEXT,
    "authProvider" TEXT NOT NULL DEFAULT 'EMAIL',
    "role" "TEXT" NOT NULL DEFAULT 'CLIENT',
    "active" INTEGER NOT NULL DEFAULT 1,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TEXT NOT NULL,
    "sessionVersion" INTEGER NOT NULL DEFAULT 0,
    "fcmToken" TEXT,
    "pendingCancellationFee" REAL NOT NULL DEFAULT 0,

    CONSTRAINT "User_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "VerificationAsset" (
    "id" TEXT NOT NULL,
    "caseId" TEXT NOT NULL,
    "type" "TEXT" NOT NULL,
    "s3Key" TEXT NOT NULL,
    "contentType" TEXT NOT NULL,
    "sizeBytes" INTEGER NOT NULL,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TEXT NOT NULL,

    CONSTRAINT "VerificationAsset_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "VerificationCase" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "status" "TEXT" NOT NULL DEFAULT 'PENDING',
    "faceSessionId" TEXT,
    "faceConfidence" REAL,
    "consentAt" TEXT,
    "rejectionReason" TEXT,
    "reviewedAt" TEXT,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TEXT NOT NULL,

    CONSTRAINT "VerificationCase_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "SearchIntentMemory" (
    "key" TEXT NOT NULL,
    "query" TEXT NOT NULL,
    "interpretation" TEXT NOT NULL,
    "confirmations" INTEGER NOT NULL DEFAULT 0,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TEXT NOT NULL,

    CONSTRAINT "SearchIntentMemory_pkey" PRIMARY KEY ("key")
);

-- CreateTable
CREATE TABLE "SearchPlaceReference" (
    "placeId" TEXT NOT NULL,
    "updatedAt" TEXT NOT NULL,

    CONSTRAINT "SearchPlaceReference_pkey" PRIMARY KEY ("placeId")
);

-- CreateTable
CREATE TABLE "SearchResultCache" (
    "key" TEXT NOT NULL,
    "payload" TEXT NOT NULL,
    "expiresAt" TEXT NOT NULL,
    "updatedAt" TEXT NOT NULL,

    CONSTRAINT "SearchResultCache_pkey" PRIMARY KEY ("key")
);

-- CreateTable
CREATE TABLE "SearchCatalogItem" (
    "id" TEXT NOT NULL,
    "kind" TEXT NOT NULL,
    "name" TEXT NOT NULL,
    "category" TEXT NOT NULL,
    "keywords" TEXT[],
    "merchantName" TEXT NOT NULL,
    "address" TEXT NOT NULL,
    "lat" REAL NOT NULL,
    "lng" REAL NOT NULL,
    "phone" TEXT,
    "whatsapp" TEXT,
    "orderUrl" TEXT,
    "website" TEXT,
    "available" INTEGER,
    "active" INTEGER NOT NULL DEFAULT 1,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TEXT NOT NULL,

    CONSTRAINT "SearchCatalogItem_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "SearchSelectionReceipt" (
    "id" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "intentKey" TEXT NOT NULL,
    "placeIds" TEXT[],
    "confirmed" INTEGER NOT NULL DEFAULT 0,
    "expiresAt" TEXT NOT NULL,

    CONSTRAINT "SearchSelectionReceipt_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "SystemSetting" (
    "id" TEXT NOT NULL,
    "key" TEXT NOT NULL,
    "value" TEXT NOT NULL,
    "description" TEXT,
    "updatedAt" TEXT NOT NULL,
    "createdAt" TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "SystemSetting_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "AuditLog_action_createdAt_idx" ON "AuditLog"("action", "createdAt");

-- CreateIndex
CREATE INDEX "AuditLog_actorId_createdAt_idx" ON "AuditLog"("actorId", "createdAt");

-- CreateIndex
CREATE INDEX "AuditLog_entityType_entityId_createdAt_idx" ON "AuditLog"("entityType", "entityId", "createdAt");

-- CreateIndex
CREATE INDEX "GooglePlaceSuggestion_predictionPlaceId_idx" ON "GooglePlaceSuggestion"("predictionPlaceId");

-- CreateIndex
CREATE INDEX "GooglePlaceSuggestion_searchInput_idx" ON "GooglePlaceSuggestion"("searchInput");

-- CreateIndex
CREATE UNIQUE INDEX "GooglePlaceSuggestion_searchInput_predictionPlaceId_key" ON "GooglePlaceSuggestion"("searchInput", "predictionPlaceId");

-- CreateIndex
CREATE UNIQUE INDEX "GooglePlaceDetail_placeId_key" ON "GooglePlaceDetail"("placeId");

-- CreateIndex
CREATE UNIQUE INDEX "ImportedPlace_googlePlaceId_key" ON "ImportedPlace"("googlePlaceId");

-- CreateIndex
CREATE INDEX "ImportedPlace_category_idx" ON "ImportedPlace"("category");

-- CreateIndex
CREATE INDEX "ImportedPlace_city_category_idx" ON "ImportedPlace"("city", "category");

-- CreateIndex
CREATE INDEX "ImportedPlace_lat_lng_idx" ON "ImportedPlace"("lat", "lng");

-- CreateIndex
CREATE INDEX "Medicine_category_active_idx" ON "Medicine"("category", "active");

-- CreateIndex
CREATE INDEX "Medicine_name_idx" ON "Medicine"("name");

-- CreateIndex
CREATE INDEX "NegotiationOffer_serviceRequestId_idx" ON "NegotiationOffer"("serviceRequestId");

-- CreateIndex
CREATE INDEX "Pharmacy_city_open_idx" ON "Pharmacy"("city", "open");

-- CreateIndex
CREATE INDEX "Pharmacy_h3Cell_idx" ON "Pharmacy"("h3Cell");

-- CreateIndex
CREATE INDEX "Pharmacy_lat_lng_idx" ON "Pharmacy"("lat", "lng");

-- CreateIndex
CREATE INDEX "PharmacyStock_medicineId_inStock_idx" ON "PharmacyStock"("medicineId", "inStock");

-- CreateIndex
CREATE INDEX "PharmacyStock_pharmacyId_idx" ON "PharmacyStock"("pharmacyId");

-- CreateIndex
CREATE UNIQUE INDEX "PharmacyStock_pharmacyId_medicineId_key" ON "PharmacyStock"("pharmacyId", "medicineId");

-- CreateIndex
CREATE UNIQUE INDEX "Provider_userId_key" ON "Provider"("userId");

-- CreateIndex
CREATE INDEX "Provider_available_active_idx" ON "Provider"("available", "active");

-- CreateIndex
CREATE UNIQUE INDEX "ProviderLocation_providerId_key" ON "ProviderLocation"("providerId");

-- CreateIndex
CREATE INDEX "ProviderLocation_h3Cell_idx" ON "ProviderLocation"("h3Cell");

-- CreateIndex
CREATE INDEX "ProviderLocation_providerId_idx" ON "ProviderLocation"("providerId");

-- CreateIndex
CREATE INDEX "ProviderLocation_updatedAt_idx" ON "ProviderLocation"("updatedAt");

-- CreateIndex
CREATE INDEX "ProviderService_category_idx" ON "ProviderService"("category");

-- CreateIndex
CREATE INDEX "ProviderService_providerId_active_idx" ON "ProviderService"("providerId", "active");

-- CreateIndex
CREATE INDEX "Review_providerId_idx" ON "Review"("providerId");

-- CreateIndex
CREATE UNIQUE INDEX "Review_serviceRequestId_reviewerId_key" ON "Review"("serviceRequestId", "reviewerId");

-- CreateIndex
CREATE INDEX "SearchIndexEntry_intent_idx" ON "SearchIndexEntry"("intent");

-- CreateIndex
CREATE INDEX "SearchIndexEntry_term_idx" ON "SearchIndexEntry"("term");

-- CreateIndex
CREATE UNIQUE INDEX "SearchIndexEntry_term_intent_key" ON "SearchIndexEntry"("term", "intent");

-- CreateIndex
CREATE INDEX "SearchQueryLog_createdAt_idx" ON "SearchQueryLog"("createdAt");

-- CreateIndex
CREATE INDEX "SearchQueryLog_intent_idx" ON "SearchQueryLog"("intent");

-- CreateIndex
CREATE INDEX "SearchQueryLog_normalizedQuery_idx" ON "SearchQueryLog"("normalizedQuery");

-- CreateIndex
CREATE INDEX "ServiceOffer_providerId_status_idx" ON "ServiceOffer"("providerId", "status");

-- CreateIndex
CREATE INDEX "ServiceOffer_serviceRequestId_idx" ON "ServiceOffer"("serviceRequestId");

-- CreateIndex
CREATE UNIQUE INDEX "ServiceOffer_serviceRequestId_providerId_key" ON "ServiceOffer"("serviceRequestId", "providerId");

-- CreateIndex
CREATE UNIQUE INDEX "ServiceRequest_acceptedOfferId_key" ON "ServiceRequest"("acceptedOfferId");

-- CreateIndex
CREATE INDEX "ServiceRequest_clientId_status_idx" ON "ServiceRequest"("clientId", "status");

-- CreateIndex
CREATE INDEX "ServiceRequest_providerId_idx" ON "ServiceRequest"("providerId");

-- CreateIndex
CREATE INDEX "ServiceRequest_status_createdAt_idx" ON "ServiceRequest"("status", "createdAt");

-- CreateIndex
CREATE INDEX "ServiceRequest_status_expiresAt_idx" ON "ServiceRequest"("status", "expiresAt");

-- CreateIndex
CREATE UNIQUE INDEX "ServiceRequest_clientId_idempotencyKey_key" ON "ServiceRequest"("clientId", "idempotencyKey");

-- CreateIndex
CREATE INDEX "RideStop_serviceRequestId_requestedAt_idx" ON "RideStop"("serviceRequestId", "requestedAt");

-- CreateIndex
CREATE INDEX "FareAdjustment_serviceRequestId_createdAt_idx" ON "FareAdjustment"("serviceRequestId", "createdAt");

-- CreateIndex
CREATE UNIQUE INDEX "PaymentTransaction_idempotencyKey_key" ON "PaymentTransaction"("idempotencyKey");

-- CreateIndex
CREATE UNIQUE INDEX "PaymentTransaction_externalId_key" ON "PaymentTransaction"("externalId");

-- CreateIndex
CREATE INDEX "PaymentTransaction_serviceRequestId_status_idx" ON "PaymentTransaction"("serviceRequestId", "status");

-- CreateIndex
CREATE INDEX "SupportTicket_userId_createdAt_idx" ON "SupportTicket"("userId", "createdAt");

-- CreateIndex
CREATE UNIQUE INDEX "User_email_key" ON "User"("email");

-- CreateIndex
CREATE UNIQUE INDEX "User_phone_key" ON "User"("phone");

-- CreateIndex
CREATE UNIQUE INDEX "User_googleId_key" ON "User"("googleId");

-- CreateIndex
CREATE UNIQUE INDEX "User_appleId_key" ON "User"("appleId");

-- CreateIndex
CREATE INDEX "User_phone_idx" ON "User"("phone");

-- CreateIndex
CREATE INDEX "User_role_idx" ON "User"("role");

-- CreateIndex
CREATE UNIQUE INDEX "VerificationAsset_s3Key_key" ON "VerificationAsset"("s3Key");

-- CreateIndex
CREATE INDEX "VerificationAsset_caseId_type_idx" ON "VerificationAsset"("caseId", "type");

-- CreateIndex
CREATE UNIQUE INDEX "VerificationAsset_caseId_type_key" ON "VerificationAsset"("caseId", "type");

-- CreateIndex
CREATE UNIQUE INDEX "VerificationCase_userId_key" ON "VerificationCase"("userId");

-- CreateIndex
CREATE UNIQUE INDEX "VerificationCase_faceSessionId_key" ON "VerificationCase"("faceSessionId");

-- CreateIndex
CREATE INDEX "VerificationCase_status_createdAt_idx" ON "VerificationCase"("status", "createdAt");

-- CreateIndex
CREATE INDEX "SearchResultCache_expiresAt_idx" ON "SearchResultCache"("expiresAt");

-- CreateIndex
CREATE INDEX "SearchCatalogItem_active_category_idx" ON "SearchCatalogItem"("active", "category");

-- CreateIndex
CREATE INDEX "SearchCatalogItem_lat_lng_idx" ON "SearchCatalogItem"("lat", "lng");

-- CreateIndex
CREATE INDEX "SearchSelectionReceipt_expiresAt_idx" ON "SearchSelectionReceipt"("expiresAt");

-- CreateIndex
CREATE UNIQUE INDEX "SystemSetting_key_key" ON "SystemSetting"("key");
