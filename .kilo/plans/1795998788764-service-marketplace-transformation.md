# Service Marketplace Transformation Plan

**Goal:** Transform Uber-like ride-hailing (carro/moto) into Houser.com-style service marketplace (pedreiro, eletricista, etc.) with 150+ SKUs, instant pricing, rigorous vetting, escrow payments, 60-day guarantee.

---

## Current State Analysis (Complete)

- ✅ Prisma schema created with ServiceCategory, ServiceSKU, RegionalPrice, ProviderService, ServiceRequest, ServiceQuote, ServiceMilestone, Payment, GuaranteeClaim, ChatMessage, BookingSlot, ProviderOnboarding, ProviderSkillValidation
- ✅ Seed.ts with 20 categories, 150+ SKUs matching Houser's public catalog, MA/Imperatriz pricing multipliers (0.85 state, 0.82 city)
- ✅ Line-by-line analysis of 13 route files, 10+ lib files, worker.ts, 4 frontend pages
- ✅ Comprehensive bug/flaw report identifying critical architecture mismatches

---

## Critical Architecture Mismatches (Blocking)

| Component | Current (Ride-Hailing) | Required (Service Marketplace) |
|-----------|------------------------|--------------------------------|
| **Categories** | `carro` / `moto` | 20+ ServiceCategory with hierarchy |
| **Pricing** | Distance/time (base + perKm) | Fixed SKU pricing + RegionalPrice multipliers |
| **Dispatch** | GPS proximity + vehicle type | Skill/category matching + availability calendar |
| **Verification** | Identity + Vehicle (photo/video) | Background + Technical + Biometric |
| **Payment** | Immediate capture (Stripe/Point/Cash) | Escrow + milestones + 60-day holdback |
| **Flow** | Immediate (request→dispatch→complete) | Scheduled (quote→schedule→milestones→guarantee) |

---

## Implementation Phases

### Phase 1: Data Foundation (Week 1-2)
- [ ] Deploy new Prisma schema (migration)
- [ ] Run seed.ts for 150+ SKUs with MA/Imperatriz pricing
- [ ] Add indexes for SKU lookup, provider skills, regional pricing

### Phase 2: Pricing Engine (Week 2-3)
- [ ] Build `RegionalPriceService` - lookup by SKU + region (state/city)
- [ ] Build `MaterialEstimator` - AI/satellite property area → material quantities
- [ ] Build `QuoteEngine` - fixed price = labor + material + platform fee
- [ ] Replace `rideQuote.ts` / `fare.ts` entirely

### Phase 3: Provider Vetting (Week 3-4)
- [ ] Build `BackgroundCheckService` - criminal, credit (integrate with Serasa/Boa Vista)
- [ ] Build `TechnicalValidationService` - certifications, portfolio review, trade license
- [ ] Build `BiometricVerification` - reuse AWS Rekognition liveness
- [ ] Create `ProviderOnboarding` workflow (3 steps, status tracking)

### Phase 4: Service Request Flow (Week 4-5)
- [ ] Build `ServiceRequestService` - SKU selection → property details → photos → scheduling
- [ ] Build `BookingSlotService` - provider availability calendar (time slots)
- [ ] Build `QuoteService` - instant quote generation + provider price hint
- [ ] Replace `services.ts` ride flow entirely

### Phase 5: Escrow Payments (Week 5-6)
- [ ] Build `EscrowService` - Stripe Connect escrow accounts per request
- [ ] Build `MilestoneService` - 3 milestones (material 30%, labor 40%, completion 30%)
- [ ] Build `GuaranteeHoldback` - 60-day warranty reserve
- [ ] Build `ProviderPayout` - T+X schedule after completion
- [ ] Replace `payment.ts` / `pointPayments.ts` / `mercadoPagoMarketplace.ts`

### Phase 6: Provider Dashboard (Week 6-7)
- [ ] Build Pro dashboard: quotes, active jobs, calendar, earnings, skills portfolio
- [ ] Replace `ProviderHome.tsx` entirely
- [ ] Add push notifications for quote requests, milestone releases

### Phase 7: Client App (Week 7-8)
- [ ] Build service catalog browser (categories → SKUs)
- [ ] Build property details + photo upload + scheduling
- [ ] Build quote comparison + booking
- [ ] Build chat, milestone tracking, guarantee claims
- [ ] Replace `ClientHome.tsx` entirely

### Phase 8: Admin Tools (Week 8-9)
- [ ] SKU catalog management (CRUD, pricing overrides)
- [ ] Provider vetting queue (background/technical review)
- [ ] Guarantee claim review dashboard
- [ ] Extend `Services.tsx` / `admin.ts`

### Phase 9: Migration & Cutover (Week 9-10)
- [ ] Parallel run: ride-hailing + service marketplace
- [ ] Data migration scripts (if any legacy data)
- [ ] Provider re-onboarding (drivers → pros)
- [ ] Feature flag rollout
- [ ] Decommission ride-hailing code

---

## Files Requiring Complete Rewrite

| File | Phase |
|------|-------|
| `backend/src/routes/services.ts` | 4 |
| `backend/src/routes/providers.ts` | 3, 6 |
| `backend/src/lib/rideQuote.ts` | 2 |
| `backend/src/lib/fare.ts` | 2 |
| `backend/src/lib/geo.ts` (matching logic) | 4 |
| `backend/src/lib/validation.ts` (schemas) | 1, 3, 4 |
| `backend/src/lib/serviceStatus.ts` | 4 |
| `backend/src/lib/providerOnboarding.ts` | 3 |
| `frontend/src/pages/ClientHome.tsx` | 7 |
| `frontend/src/pages/ProviderHome.tsx` | 6 |

---

## Files Reusable With Modification

| File | Adaptation |
|------|------------|
| `backend/src/lib/auth.ts` | Add Pro role, separate tokens |
| `backend/src/lib/prisma.ts` | Use new schema |
| `backend/src/lib/audit.ts` | Add service events |
| `backend/src/lib/notifications.ts` | Add service event types |
| `backend/src/lib/ws.ts` | Add service channels |
| `backend/src/routes/admin.ts` | Extend metrics |
| `backend/src/routes/verification.ts` | Add technical/background |
| `backend/src/routes/payment.ts` | Add escrow intents |

---

## Key Technical Decisions Needed

1. **Background Check Provider**: Serasa, Boa Vista, or custom? (Recommend: Serasa API)
2. **AI/Satellite Pricing**: Build in-house or use Google Maps Platform / Mapbox? (Recommend: Mapbox + custom ML)
3. **Escrow on Stripe Connect**: Standard Connect or Custom accounts? (Recommend: Standard for simpler KYC)
4. **Real-time Chat**: WebSocket (current ws.ts) or Firebase/Ably? (Recommend: extend current ws.ts)
5. **Push Notifications**: FCM (current) or OneSignal? (Recommend: keep FCM)

---

## Risks & Mitigations

| Risk | Likelihood | Impact | Mitigation |
|------|------------|--------|------------|
| Stripe Connect escrow complexity | High | High | Prototype escrow flow in Phase 5 before full build |
| Background check integration delays | Medium | High | Start Serasa/Boa Vista contract in Phase 1 |
| Provider re-onboarding friction | Medium | High | Design smooth transition, grandfather verified drivers |
| Regional pricing accuracy | Medium | Medium | Seed with research, admin override, A/B test |
| Legal/IP compliance (Houser) | Low | Critical | Build inspired system, own pricing, no private data |

---

## Validation Plan

- [ ] Unit tests for pricing engine (RegionalPrice + material estimation)
- [ ] Integration tests for escrow flow (milestone release → payout)
- [ ] E2E tests: Client books → Provider quotes → Milestones → Guarantee
- [ ] Load test: 1000 concurrent quote requests
- [ ] Security audit: Escrow, background check data, biometric storage
- [ ] UAT with 10 pilot providers in Imperatriz

---

## Open Questions

1. **Stripe Connect account type**: Standard vs Custom for providers? (Affects KYC burden)
2. **Background check scope**: Criminal only or credit + criminal? (Cost/compliance tradeoff)
3. **Material estimation**: AI-only or hybrid (AI + provider adjustment)? (Accuracy vs speed)
4. **Guarantee claim process**: Automated (photos) or manual review? (Scale vs fraud)
5. **Rollout region**: Start Imperatriz only or full MA? (Risk vs coverage)

---

## Next Steps

1. **Confirm technical decisions** above (5 questions)
2. **Start Phase 1**: Deploy schema migration + seed
3. **Begin Phase 2**: Pricing engine prototype