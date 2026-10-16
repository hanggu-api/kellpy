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
- New rides use cash only; the assigned driver confirms receipt after completion.
- Stripe is unavailable for new rides but remains temporarily supported for settling existing Stripe rides until those transactions are complete.
