# Push notifications (FCM)

The Cloudflare Worker sends notifications through Firebase Cloud Messaging HTTP
v1. Configure `FIREBASE_SERVICE_ACCOUNT_JSON` as a Wrangler secret separately
for staging and production. Keep the service-account JSON out of source control,
Flutter assets, and frontend configuration.

The service account's Firebase project must match the project used by the
Android app. A `SENDER_ID_MISMATCH` response means the stored device token came
from a different Firebase project; update the Worker secret and register a
fresh token from the intended app.

The authenticated endpoint `/api/v1/notifications/test` returns `201` only when
FCM accepts the message. An accepted response does not prove that Android
displayed the notification. The Worker reports FCM rejection details without
claiming a successful delivery.

## Production

- Worker: `https://uber-backend.carrobomebarato.workers.dev`, configured in
  `backend/wrangler.production.toml`.
- Configure `FIREBASE_SERVICE_ACCOUNT_JSON` in the same Worker environment.
- D1 stores device tokens and notification preferences.
- The app registers a per-user token and respects `pushNotificationsEnabled`.
- Chat notifications do not include conversation text on the lock screen.

## Validation

Use a device with notification permission enabled and a registered token.
Send a test notification from the administrative panel and validate with the
app foregrounded, backgrounded, and closed. Confirm that logout removes the
device token before signing in as another user.

iOS delivery additionally requires the Firebase iOS configuration, Push
Notifications and Background Modes capabilities, and an APNs key registered
with Firebase.
