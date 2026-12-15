---
type: user
created: 2026-07-18
updated: 2026-12-01
---

# User Preferences

## App appearance
- Keep the passenger app's visual style consistent across screens.
- Use `#4B67CA` as the shared blue brand color, `#FF3D65` for the brand red, and white (`#FFFFFF`) for screen backgrounds, surfaces, and borders. Keep dark text/icons and originally black areas black.
- When moving or repeating information in the UI, preserve other approved sections such as the origin and destination addresses.
- In the passenger ride-request summary, repeat the selected trip's time and distance beside the summary title while keeping them on the vehicle card and preserving the origin/destination.
- In the passenger trip-tracking panel, show the driver's remaining time and distance beside the "Motorista a caminho" status.
- Keep origin and destination rows visually consistent across passenger and driver ride details using the shared connected-route presentation.
- Render cancellation action labels in red on every screen across the app.
- Use `#FF3D65` for the origin route color and `#4B67CA` for the destination route color.
- Use shared Flutter components for modals, buttons, fields, and selection controls across passenger, driver, courier, and merchant flows. Unify shapes and spacing while preserving each flow's palette and behavior, and migrate screens in tested groups.
- Use a 2-physical-pixel lateral outer gutter on all app page bodies across passenger, driver, courier, and merchant screens. Preserve full-bleed maps/backgrounds, fixed bars, system safe areas, and internal component padding/touch targets.
- App-owned modals across passenger, driver, courier, and merchant flows fill the app content area, respect system bars, and close with system Back.
- Center short modal content vertically; keep long forms and lists top-aligned and scrollable.
- Keep a pinned store-list header visually identical to its initial header, including Search, Todos, category order, and icons.
- Use the Home's readable horizontal card in every customer-facing establishment list, category result, and store search; keep one column, preserve the visible store as a filter anchor when it remains, leave product grids unchanged, and open search inline in the pinned list header.
- Keep passenger bottom navigation visible and fixed while scrolling; do not hide or resize it to gain viewport space.

## Admin-managed app configuration
- Define complete screen layouts as JSON documents stored in Cloudflare D1; Flutter should render the document instead of owning each screen's visual composition.
- Migrate every Flutter screen for passengers, drivers, couriers, and merchants, using tested groups across the full app. Use the existing Cloudflare Workers/D1 SDUI endpoints; do not build a layout editor yet.
- D1 may store full screen composition and declarative form/flow configuration; Flutter executes only registered components and allowlisted actions. API contracts, authorization, payments, and other critical business rules remain enforced by backend code; arbitrary executable code is not remotely loaded.
- On D1/network failure or invalid JSON, use the last compatible cached layout and then a safe local fallback.

## Publishing workflow
- Automatically publish applicable backend/Worker and D1 layout changes to Cloudflare production after validation; do not ask for confirmation each time.
- For Flutter-only changes, build Android APK/AAB and publish the Flutter Web build to Cloudflare Pages.
- Mobile store submissions are separate from Cloudflare deployment and require the appropriate release workflow.
- Cloudflare Workers, D1, and Pages are the sole backend/deployment target; publish applicable changes after validation.
- Preserve API contracts and data while migrating all legacy backend behavior to Cloudflare; remove retired persistence/deployment artifacts and rewrite Git history only after code and data migration are verified.

## Storefront
- Rebuild the customer-facing public store page using the supplied visual reference, with customer actions and capability-driven products/services.
- Public pages for inactive stores remain browseable, but ordering and appointment requests must be disabled.
- Prefer store-managed photos, then imported-place photos, then product photos; use a clear category-aware fallback when no image is available.
- When a customer has items in the active store's cart, keep only "Início" in the bottom navigation and use the remaining space for a red cart action showing the item count, total, and `018-bolsa.png`; restore the normal tabs when the cart is empty.
