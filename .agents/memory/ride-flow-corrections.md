---
type: project
created: 2026-11-30
updated: 2026-11-30
---

# Ride Flow Correction History

## 2026-11-30 — Follow-up to passenger–driver review

Checked the prior correction tasks before changing code. The earlier five items—driver debt Pix, preserving `SUPPORT_REVIEW`, no-show support tickets, accurate driver cancellation feedback, and Mercado Pago refund tests—were already marked complete.

Corrected the three new findings:

- **Duplicate ride retries:** retain the same idempotency key after uncertain create outcomes, rotate it when request details change, return an existing active ride on replay, and atomically block a second active request. Card preauthorization in progress returns its existing service ID. Local request replay updates rather than duplicates the stored request.
- **Completion during cancellation:** the driver UI blocks completion while a cancellation proposal is unresolved. The Worker rejects that transition and includes a conditional SQL guard against a cancellation proposal arriving concurrently.
- **Cash refund ledger state:** confirming a cash/direct refund now marks the matching paid `PaymentTransaction` as `REFUNDED` in the same D1 batch as the cancellation finalization.

Regression coverage and verification:

- The three Worker regressions failed before the fixes and passed after.
- Worker route suite: **208 passed**.
- Flutter `service_provider_test.dart`: **38 passed**; Flutter analysis of modified files: **no issues**.
- Backend typecheck and production build passed. Backend lint completed with 20 existing warnings and no errors.
- Executed the protected insert against SQLite in memory: it inserts a new ride and rejects a second active one.
- The attached migration 1083 was not changed. No production migration was required; deployment details are recorded below.

## Flutter ride-home regression — 2026-11-30

- Fixed a 0.75 px horizontal overflow in the passenger map's origin/destination cards by constraining their text to the marker width and ellipsizing long labels.
- `client_home_ride_request_test.dart`: **5 passed**. `dart analyze lib/widgets/osm_map.dart`: no issues.
- Full Flutter suite: **678 passed, 2 skipped, 6 failed**. The remaining failures are outside the ride flow: `provider_theme_test.dart`, `client_store_discovery_test.dart`, and four cases in `store_directory_card_test.dart`.

## Production deployment — 2026-11-30

- Published the Worker with `wrangler.production.toml`, version `c0e4c589-820f-4770-a027-970eba7ec628`.
- Wrangler reported no pending migrations both before and after deployment; no D1 migration was applied.
- Post-deploy checks returned HTTP 200 for `/health`, client appearance, client home layout, and provider home layout.
- The version-filtered Wrangler tail, restricted to this machine's IP, returned no log lines during the health probe window.
- Pre-deploy checks passed: 208 Worker tests, 874 backend tests, typecheck, and build. Lint reported 20 warnings and no errors.

## Passenger ride recovery notice — 2026-11-30

- Changed failed active-ride restoration from a blocking-looking error into a floating, dismissible four-second notice with a retry action and wording that does not assume the connection is unavailable. It is positioned above the remote bottom navigation when present.
- Regression test returns HTTP 503 for ride history and confirms the ride-request screen remains usable.
- Focused ride-home tests: **5 passed**. Dart analysis of the changed source and test: **no issues**.
- Built the debug APK with production API/WebSocket/Edge URLs and installed it on the Moto g34 and `emulator-5554` with `adb install -r`, preserving app data. The emulator opened the driver settings page with its navigation visible; passenger-home behavior was verified by the focused widget test, not visually on-device. An Android System UI warning appeared during startup and was dismissed with **Wait**; no app data was cleared and no ride/payment was created.

## Driver new-offer alert — 2026-11-30

- Replaced the repeating short system beep with the existing `assets/notificacao.mp3` played in `just_audio` loop mode while a driver offer is pending. The offer expiry timer stops the alert and removes the stale offer locally; accept and decline both stop it before sending the response. The timer and player are cleaned up when the screen is disposed.
- Added the audio file to Flutter assets. The debug APK builds successfully and contains `assets/flutter_assets/assets/notificacao.mp3`.
- Focused driver offer and provider navigation tests: **8 passed**. `dart analyze lib/screens/provider/provider_home.dart`: no issues.
- Audio was not exercised with a live production offer or on a physical device; no ride was created and no Worker was published.

## Driver offer map endpoints — 2026-11-30

- Replaced the illustrated pickup/dropoff pins on the driver's offer map with 20 px circular markers: green for passenger pickup and red for passenger dropoff. Added semantic labels and kept the existing pins unchanged for other map flows.
- After the IDE hot restart continued reporting the new helpers as missing from the imported map library, moved their definitions into `provider_home.dart` itself so the call sites resolve in the same library.
- `osm_map_test.dart`: **22 passed**. Dart analysis of the map widget, provider screen, and test: no issues. A fresh debug APK build also passed after moving the helpers.
- The repository-wide mobile audit reports many issues, including generated `main.dart.js` and plugin registrants; it did not provide a clean, changed-file-only result. No live ride was created for a device screenshot.

## Driver offer destination address — 2026-11-30

- Replaced the destination-leg heading “Embarque até o destino” with the destination address in the driver's offer card. The address is now bold and can span two lines; the route distance and ETA remain below it. The address is shown only once, with “Destino não informado” as the fallback.
- Applied the same layout to the pickup leg: its heading now shows the pickup address instead of “Motorista até o embarque”, with a clear fallback when the address is missing.
- `dart analyze lib/screens/provider/provider_home.dart`: no issues. `flutter build apk --debug`: passed.

## Reliable driver arrival confirmation — 2026-12-08

- Unified the pickup-arrival limit at 80 m in the Worker and legacy route. The server rejects invalid, future-dated, or stale GPS readings; state, waiting-time fields, and pickup location are written with a conditional transition. Duplicate/concurrent confirmations do not repeat effects.
- Arrival chat and notification events use a unique key per successful arrival transition, allowing a later legitimate arrival after driver re-offer without breaking compatibility with existing chat UI event keys.
- The driver app refreshes GPS before confirmation, avoids duplicate concurrent refreshes, and presents recovery actions when GPS or network confirmation fails. After uncertain transport failures it checks server state and performs at most one retry only while the ride remains eligible; explicit HTTP validation errors are not retried.
- Worker and legacy route regression suites: **347 passed**. Flutter arrival-chat preview and conversation suites: **24 passed**. `provider_api_test.dart`: **7 passed**. Flutter analysis of the four updated chat files: **no issues**.
- The debug APK build and `wrangler deploy --dry-run --config wrangler.production.toml` passed; the latter packaged the production Worker without publishing. Focused whitespace validation passed.
- Backend typecheck remains blocked by pre-existing errors in `geo.ts`, `routes/geo.ts`, and Worker binding types. The broader diff check also finds pre-existing trailing whitespace in `backend/prisma/seed.ts`, outside this change.
- No production Worker deployment, D1 migration, live ride, or payment was performed.
