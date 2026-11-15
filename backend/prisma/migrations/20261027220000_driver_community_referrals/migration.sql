ALTER TABLE "Provider"
ADD COLUMN "referralCode" TEXT;

CREATE UNIQUE INDEX "Provider_referralCode_key"
ON "Provider"("referralCode");

CREATE TABLE "DriverConversation" (
    "id" TEXT NOT NULL,
    "firstProviderId" TEXT NOT NULL,
    "secondProviderId" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMP(3) NOT NULL,
    CONSTRAINT "DriverConversation_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "DriverMessage" (
    "id" TEXT NOT NULL,
    "conversationId" TEXT NOT NULL,
    "senderProviderId" TEXT NOT NULL,
    "body" VARCHAR(2000) NOT NULL,
    "readAt" TIMESTAMP(3),
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "DriverMessage_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "DriverReferralClick" (
    "id" TEXT NOT NULL,
    "providerId" TEXT NOT NULL,
    "visitorKey" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "DriverReferralClick_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "DriverReferralSignup" (
    "id" TEXT NOT NULL,
    "providerId" TEXT NOT NULL,
    "userId" TEXT NOT NULL,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT "DriverReferralSignup_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX "DriverConversation_firstProviderId_secondProviderId_key"
ON "DriverConversation"("firstProviderId", "secondProviderId");
CREATE INDEX "DriverConversation_firstProviderId_updatedAt_idx"
ON "DriverConversation"("firstProviderId", "updatedAt");
CREATE INDEX "DriverConversation_secondProviderId_updatedAt_idx"
ON "DriverConversation"("secondProviderId", "updatedAt");
CREATE INDEX "DriverMessage_conversationId_createdAt_idx"
ON "DriverMessage"("conversationId", "createdAt");
CREATE INDEX "DriverMessage_senderProviderId_createdAt_idx"
ON "DriverMessage"("senderProviderId", "createdAt");
CREATE UNIQUE INDEX "DriverReferralClick_providerId_visitorKey_key"
ON "DriverReferralClick"("providerId", "visitorKey");
CREATE INDEX "DriverReferralClick_providerId_createdAt_idx"
ON "DriverReferralClick"("providerId", "createdAt");
CREATE UNIQUE INDEX "DriverReferralSignup_userId_key"
ON "DriverReferralSignup"("userId");
CREATE INDEX "DriverReferralSignup_providerId_createdAt_idx"
ON "DriverReferralSignup"("providerId", "createdAt");

ALTER TABLE "DriverConversation"
ADD CONSTRAINT "DriverConversation_firstProviderId_fkey"
FOREIGN KEY ("firstProviderId") REFERENCES "Provider"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverConversation"
ADD CONSTRAINT "DriverConversation_secondProviderId_fkey"
FOREIGN KEY ("secondProviderId") REFERENCES "Provider"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverMessage"
ADD CONSTRAINT "DriverMessage_conversationId_fkey"
FOREIGN KEY ("conversationId") REFERENCES "DriverConversation"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverMessage"
ADD CONSTRAINT "DriverMessage_senderProviderId_fkey"
FOREIGN KEY ("senderProviderId") REFERENCES "Provider"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverReferralClick"
ADD CONSTRAINT "DriverReferralClick_providerId_fkey"
FOREIGN KEY ("providerId") REFERENCES "Provider"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverReferralSignup"
ADD CONSTRAINT "DriverReferralSignup_providerId_fkey"
FOREIGN KEY ("providerId") REFERENCES "Provider"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "DriverReferralSignup"
ADD CONSTRAINT "DriverReferralSignup_userId_fkey"
FOREIGN KEY ("userId") REFERENCES "User"("id") ON DELETE CASCADE ON UPDATE CASCADE;
