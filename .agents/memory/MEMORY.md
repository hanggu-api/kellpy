# Memory Index

## User
- [user] Prefers consistent app-wide colors: blue `#4B67CA`, red `#FF3D65`, and white `#FFFFFF` screen backgrounds, surfaces, and borders, while preserving dark text, black areas, and existing content/layout → user-preferences.md
- [user] All passenger screens should be SDUI-editable via existing Workers/D1 endpoints; migrate in tested groups, Home/ride first → user-preferences.md
- [user] This project’s backend is Cloudflare Workers/D1, never the unrelated legacy VPS; auto-publish after validation → user-preferences.md
- [user] Wants shared Flutter UI components across passenger, driver, courier, and merchant flows; unify geometry while preserving role colors and migrate in tested groups → user-preferences.md
- [user] Wants 2 physical px lateral outer gutters on all app page bodies; preserve full-bleed areas, fixed bars, safe areas, and internal component padding → user-preferences.md

## Project
- [project] Always create a new dedicated branch for major code changes → project-conventions.md
- [project] Flutter shared UI uses AppAppearance tokens plus reusable widgets in `lib/widgets/app_ui/`; migrate in verified groups without changing flow behavior → tech-decisions.md
- [project] AG Kit only supports Gemini CLI and Google Antigravity (not other AI coding tools) → project-conventions.md
- [project] Component metadata uses SemVer while toolkit releases use CalVer → tech-decisions.md
- [project] Online passenger card payments use Mercado Pago with one saved card and explicit per-ride confirmation → tech-decisions.md
- [project] Multi-store shopping uses Cloudflare D1/Workers, Mercado Pago Marketplace, store delivery, and Instagram/Facebook account sharing → tech-decisions.md
- [project] Store cancellation differs for food vs. pharmacy/other goods; delivery Point belongs to merchant Mercado Pago account → tech-decisions.md
- [project] Food search separates restaurant and dish modes; dish offers are per restaurant and open details/options → tech-decisions.md
- [project] Pharmacy orders use one pharmacy per basket; Pedidos replaces Pedir remédio only while an order is active → tech-decisions.md
- [project] Active store orders replace passenger Home; focus map on store, then follow courier after pickup with live route/location freshness → tech-decisions.md
- [project] A non-empty store cart pins passenger navigation and restart to its store; empty/submitted cart releases lock; one store per cart → tech-decisions.md
- [project] Driver social UI uses FlutterSocialAppUIKit styling only within the network; network entry opens own profile with links to connections/chat/rides, and passenger favorites are aggregate-only → tech-decisions.md
- [project] Passenger ride progress uses the same dynamic card in Home and tracking; approach ETA is hidden after arrival → tech-decisions.md
- [project] Ride address autocomplete uses Google Places via Worker with OpenStreetMap fallback; arrival Street View uses driver GPS → tech-decisions.md
