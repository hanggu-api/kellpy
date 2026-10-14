---
type: project
created: 2026-07-18
updated: 2026-07-18
---

# Technical Decisions

- Component metadata uses SemVer while the toolkit release keeps CalVer.
- `manifest.json` and `manifest.lock.json` must remain synchronized with component frontmatter.
- Ride operations and audit should extend the existing admin `/services` page, not create a duplicate panel.
- Ride audit detail should be available to internal operators; do not store/display submitted PIN values, only outcomes and attempt counts.
- Full ride-event telemetry starts when collection is deployed; older rides show only fields/events already persisted.
- Route deviation is a suspected incident only after the driver remains more than 150 m from the planned route for 2 minutes; operators review/confirm it.
- Driver wellbeing is out of scope; show operational driving/trip indicators and incidents only.
- If card preauthorization fails, keep the same ride recoverable and let the passenger switch that failed request from CARD to PIX or DIRECT; do not offer payment-method switching for other active rides.
- In the passenger-facing ride flow, switching to Pix does not charge immediately; the passenger pays after the ride is completed, using the final fare and a Pix QR/code in the passenger app.
- For new car and motorcycle rides, Mercado Pago Pix and online-card payments start only after completion and split 2.5% of the final fare to the platform, with the remainder going to the assigned driver; cash is confirmed by the driver only after completion.
- Pix fare differences are therefore included in the final payment rather than carried as a prepayment balance.
- Direct payment is marked paid when the assigned driver confirms receipt in the app.
- The global Mercado Pago/PagBank switch applies only to in-app Pix and online-card payments; driver-terminal payments remain a separate Mercado Pago Point flow.
- Each new ride snapshots its online-payment gateway so changing the global setting never changes the provider used by an existing ride.
- Stripe is unavailable for new rides but remains temporarily supported for settling existing Stripe rides until those transactions are complete.
