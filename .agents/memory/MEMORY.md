# Memory Index

## User
- [user] Prefers consistent passenger-app screens, blue `0xFF0E4CBE` buttons, and preserving existing content/layout → user-preferences.md
- [user] This project’s backend is Cloudflare Workers/D1, never the unrelated legacy VPS; auto-publish after validation → user-preferences.md
- [user] Wants shared Flutter UI components across passenger, driver, courier, and merchant flows; unify geometry while preserving role colors and migrate in tested groups → user-preferences.md

## Project
- [project] Always create a new dedicated branch for major code changes → project-conventions.md
- [project] Flutter shared UI uses AppAppearance tokens plus reusable widgets in `lib/widgets/app_ui/`; migrate in verified groups without changing flow behavior → tech-decisions.md
- [project] AG Kit only supports Gemini CLI and Google Antigravity (not other AI coding tools) → project-conventions.md
- [project] Component metadata uses SemVer while toolkit releases use CalVer → tech-decisions.md
- [project] Online passenger card payments use Mercado Pago with one saved card and explicit per-ride confirmation → tech-decisions.md
- [project] Multi-store shopping uses Cloudflare D1/Workers, Mercado Pago Marketplace, store delivery, and Instagram/Facebook account sharing → tech-decisions.md
- [project] Pharmacy orders use one pharmacy per basket; Pedidos replaces Pedir remédio only while an order is active → tech-decisions.md
- [project] Active store orders replace passenger Home; focus map on store, then follow courier after pickup with live route/location freshness → tech-decisions.md
- [project] Driver social UI uses FlutterSocialAppUIKit styling only within the network; network entry opens own profile with links to connections/chat/rides, and passenger favorites are aggregate-only → tech-decisions.md
