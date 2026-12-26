# Memory Index

## User
- [user] Prefers consistent app-wide colors: blue `#4B67CA`, red `#FF3D65`, and white `#FFFFFF` screen backgrounds, surfaces, and borders, while preserving dark text, black areas, and existing content/layout → user-preferences.md
- [user] All Flutter role screens should be SDUI-editable via Workers/D1 in tested groups; DB stores declarative UI/flows → user-preferences.md
- [user] Cloudflare Workers/D1/Pages are the sole backend/deployment target; publish after validation → user-preferences.md
- [user] Wants shared Flutter UI components across passenger, driver, courier, and merchant flows; unify geometry while preserving role colors and migrate in tested groups → user-preferences.md
- [user] Wants 2 physical px lateral outer gutters on all app page bodies; preserve full-bleed areas, fixed bars, safe areas, and internal component padding → user-preferences.md
- [user] Sticky store-list headers should match the initial header: Buscar, Todos, category order, and icons → user-preferences.md
- [user] Customer lists use Home's horizontal card; filters retain the visible store and search opens in the pinned header → user-preferences.md
- [user] Keep passenger bottom navigation fixed and visible during scrolling; do not hide or resize it → user-preferences.md

## Project
- [project] Always create a new dedicated branch for major code changes → project-conventions.md
- [project] Ride passenger-driver fixes and regression results are tracked in ride-flow-corrections.md; consult before future reviews → ride-flow-corrections.md
- [project] Driver guided navigation targets Android and iOS, starts manually, speaks/texts directions, follows heading, and switches from pickup to destination → tech-decisions.md
- [project] Arrival chat offers passenger quick replies; only passenger messages trigger the 5-minute signal window → tech-decisions.md
- [project] Flutter shared UI uses AppAppearance tokens plus reusable widgets in `lib/widgets/app_ui/`; migrate in verified groups without changing flow behavior → tech-decisions.md
- [project] AG Kit only supports Gemini CLI and Google Antigravity (not other AI coding tools) → project-conventions.md
- [project] Component metadata uses SemVer while toolkit releases use CalVer → tech-decisions.md
- [project] Online passenger card payments use Mercado Pago with one saved card and explicit per-ride confirmation → tech-decisions.md
- [project] Multi-store shopping uses Cloudflare D1/Workers, Mercado Pago Marketplace, store delivery, and Instagram/Facebook account sharing → tech-decisions.md
- [project] Dine-in uses fixed store/table QR IDs with server-managed sessions (max 6h), least-privilege waiter access, and app/in-person payments → tech-decisions.md
- [project] Pharmacy orders can wait for prescription review, but preparation/dispensing is blocked until an authorized manager approves → tech-decisions.md
- [project] Central Point-first payments; terminal belongs to receiver, courier compensation is separate, and partner apps/kiosks get scoped credentials → tech-decisions.md
- [project] Store cancellation differs for food vs. pharmacy/other goods; delivery Point belongs to merchant Mercado Pago account → tech-decisions.md
- [project] Food search separates restaurant and dish modes; dish offers are per restaurant and open details/options → tech-decisions.md
- [project] Search uses Cloudflare AI plus fuzzy Portuguese matching; preserve input and suggest corrections → tech-decisions.md
- [project] Food home becomes a social dish feed; merchant-managed videos autoplay muted only onscreen, photo carousels stay manual, and ratings require completed orders → tech-decisions.md
- [project] Prepared-food businesses use only the social feed across client routes; categories filter in-feed, mixed stores opt in via a persisted merchant setting → tech-decisions.md
- [project] Pharmacy orders use one pharmacy per basket; Pedidos replaces Pedir remédio only while an order is active → tech-decisions.md
- [project] Active store orders replace passenger Home; focus map on store, then follow courier after pickup with live route/location freshness → tech-decisions.md
- [project] A non-empty store cart pins passenger navigation and restart to its store; empty/submitted cart releases lock; one store per cart → tech-decisions.md
- [project] Driver network is an approved-driver community; relationships are mutual connections and posts/Stories are visible to all approved drivers → tech-decisions.md
- [project] Passenger ride progress uses the same dynamic card in Home and tracking; approach ETA is hidden after arrival → tech-decisions.md
- [project] Once a driver is assigned, show photo, name, rating, and vehicle details throughout ride tracking; tapping photo opens a larger modal → tech-decisions.md
- [project] Ride Radar uses the provided split car/pedestrian artwork as full markers; motorcycle/delivery markers stay unchanged → tech-decisions.md
- [project] Car Ride Radar stays on camera at alignment; GPS estimate only, 30 px arrows for car, avoid false turn commands with poor near-aligned GPS → tech-decisions.md
- [project] Driver arrival requires fresh GPS persisted by WebSocket before confirmation; after arrival, passenger location follows the saved snapshot and movement-triggered WebSocket updates → tech-decisions.md
- [project] Ride address autocomplete uses Google Places via Worker with OpenStreetMap fallback; arrival Street View uses driver GPS → tech-decisions.md
- [project] Merchant onboarding uses Mapbox, an internal all-industry taxonomy and capability-based customer flows; store claims require admin approval → tech-decisions.md
- [project] Driver docs are reviewed per file; only rejected files can be resent, and all current docs must pass before manual online availability → tech-decisions.md
- [project] CLIENT GPS sync: foreground/client pages only, no active rides; 5s retries then 1m; Android Kotlin, iOS Flutter → tech-decisions.md

## Feedback
- [feedback] Check prior checkpoints and correction history before repeating findings; implement and record requested fixes → feedback-history.md
