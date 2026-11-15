---
type: project
created: 2026-07-18
updated: 2026-11-15
---

# Technical Decisions

- Shared Flutter UI uses `AppAppearance` for tokens and `lib/widgets/app_ui/` for reusable buttons, dialogs, sheets, fields, and selection controls. Migrate by verified groups across app roles, preserving role-specific colors and existing behavior.
- Component metadata uses SemVer while the toolkit release keeps CalVer.
- `manifest.json` and `manifest.lock.json` must remain synchronized with component frontmatter.
- Ride operations and audit should extend the existing admin `/services` page, not create a duplicate panel.
- Ride audit detail should be available to internal operators; do not store/display submitted PIN values, only outcomes and attempt counts.
- Full ride-event telemetry starts when collection is deployed; older rides show only fields/events already persisted.
- Route deviation is a suspected incident only after the driver remains more than 150 m from the planned route for 2 minutes; operators review/confirm it.
- Driver wellbeing is out of scope; show operational driving/trip indicators and incidents only.
- Cash rides are confirmed by the assigned driver after completion.
- Stripe is unavailable for new rides but remains temporarily supported for settling existing Stripe rides until those transactions are complete.
- Online credit-card payments use Mercado Pago. A passenger may save one card, which is the default automatically; after the driver validates the boarding PIN, the passenger confirms the charge and enters the CVV on their own device. A definitive decline allows switching the ride to cash for driver confirmation. Pending or uncertain card outcomes cannot switch to cash until Mercado Pago confirms failure, preventing duplicate charges. There is no off-session automatic charge.
- The passenger web ride selector mirrors the app: PIX on Mercado Pago Point is selected by default, debit/credit remain optional Point tender choices, and cash remains available only when enabled. Point tender choices continue to submit `MERCADOPAGO_POINT` to the existing API.
- The driver social UI uses the FlutterSocialAppUIKit as a visual reference, including its purple accents, soft shadows, typography, and avatar treatment, only within the driver social network. Opening the driver network lands on the driver's own profile, with quick links to connections, chat, and ride history, while Feed/Connections/Groups/Messages remain available. Show only the aggregate passenger favorite count, not passenger identities. Preserve the app's original appearance elsewhere and use live API data rather than prototype mocks.
- For driver-network avatars only, keep backend profile photos first; when absent, use DiceBear Notionists PNG with a SHA-256 hash of the stable driver ID as the seed, never name/email/photo. Fall back to the existing local person icon when the network image cannot load.
- The multi-store shopping experience uses Cloudflare Workers and D1, with the Fresh Buyer Flutter app as a visual reference; the seller panel lives in the existing Flutter provider area.
- In the passenger footer, show “Pedir remédio” in the Pedidos slot when no pharmacy order is active and swap to “Pedidos” during an active order. Pharmacy checkout supports one pharmacy per basket.
- In the passenger Home, an active store order replaces normal Home content; focus the map on its store while it is being prepared, then follow the courier after pickup. If a ride is also active, prioritize the order view while retaining ride tracking state.
- During store delivery, show the route from the store to the customer and follow the courier on both customer tracking screens. Publish and refresh courier GPS every 5 seconds while an assignment is picked up; keep the last location visible with a stale warning after 20 seconds without a fresh sample.
- Store orders use Mercado Pago Marketplace with seller OAuth and split payments. Keep OAuth client secrets and seller tokens in Cloudflare secrets/encrypted D1 storage, never in the app.
- The Kelpy store-delivery roadmap starts by completing customer ordering, then merchant operations, then courier dispatch and tracking. Couriers have a distinct profile, register in the app, and can receive orders only after the establishment owner invites and links them; there are no external couriers/carriers in the initial version. The courier app follows the driver's visual/navigation experience while preserving courier-specific flows, and shows only an informational settlement status: it has no earnings, payment, fee, or settlement actions. The store settles directly with the courier, separately from Mercado Pago order settlement, including any amount absorbed by the store. A courier may release an accepted order before pickup; the store may cancel/reoffer before pickup, while issues after pickup are handled manually by the store. Proximity alert threshold is 500 m.
- Customer and merchant use separate registrations with different email addresses. Backend authorization is based on explicit roles, never email alone. Courier experience remains in the same app.
- For store orders, allow Mercado Pago Pix; for store-owned delivery, cash or card terminal on receipt may also be offered. If a store cannot provide its own delivery, restrict checkout to in-app Pix. The store settles the full route-calculated courier fee directly, in cash or Pix, even when it absorbs part of the customer delivery charge; the courier app does not process or record the settlement.
- Courier pickup is confirmed with a PIN supplied by the store; delivery is confirmed with the customer's PIN. The courier enters each PIN in the matching step, and the backend stores only hashes and rate-limits attempts.
- Courier vehicle registration reuses the driver's local car/motorcycle make-and-model catalog, filters models by make, allows custom make/model entries for unlisted vehicles, and keeps bicycle make/model as free text.
- Courier motorcycles must have model year at least the current calendar year; the selector allows the current and next model year. Other vehicle types retain the standard recent-year list.
- Store delivery pricing: the customer pays a separately displayed delivery fee; the merchant either sets a fixed fee or absorbs delivery up to a distance limit, then the customer pays only the excess kilometers at a platform-administered rate subject to a platform-administered maximum. Calculate distance from a server-verified driving route; do not trust client-supplied distance or price. The merchant pays the courier directly.
- Store social integrations target Instagram and Facebook OAuth for account connection, links, and product sharing; do not enable automatic publishing until the required platform API access is approved.
- Promotion artwork is generated locally from the app's licensed vector food illustrations, with square feed and vertical Stories versions; merchants share or download it manually, without AI imagery or automatic social posting.
- Promotion artwork designs persist per promotion: 20 built-in templates adapt to feed and Stories, with merchant-editable background, text, accent, discount, CTA, and offer-badge colors. Editing an existing promotion keeps its saved artwork design.
- Initial delivery is fulfilled by each store, with store-configured delivery fees and order statuses; do not add external carrier APIs in the first version.
