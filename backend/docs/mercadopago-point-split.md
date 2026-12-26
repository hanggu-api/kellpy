# Mercado Pago Point split

Kelpy can dispatch a ride to a driver whose Mercado Pago account and Point
terminal are connected, then create a Point order after the driver validates the
boarding PIN.
Ride Point orders have no `marketplace_fee`; the driver receives the full
ride amount. Delivery Point orders retain the R$ 0,50 platform fee.
`RIDE_POINT_ONLY=true` keeps in-app card payments disabled for new rides. Cash
is enabled by default with `RIDE_CASH_ENABLED=true`; drivers can receive cash
rides without configuring a Point terminal. Point rides are still offered only
to drivers with a connected account and configured terminal. Set
`RIDE_CASH_ENABLED=false` to require Point readiness when Point-only mode is
enabled. Existing rides are not rewritten by these settings.
With Point-only mode enabled, Stripe payment and Connect API routes return
`410 STRIPE_FLOW_RETIRED`. Stripe source code and webhook processing remain for
legacy rides, but new driver registration no longer collects Stripe data or
starts Stripe onboarding. Drivers connect Mercado Pago from their profile.

## Required Mercado Pago configuration

Use two separate Mercado Pago applications and keep their credentials in
separate Cloudflare Worker secrets. The Marketplace application handles
store-owner OAuth and online Pix. The Point application handles the separate
OAuth and terminal orders; for a store, it connects the owner's own physical
terminal. Never put one application's credentials in the other application's
variables.

```dotenv
# Marketplace — online Pix and store-owner OAuth
MERCADOPAGO_CLIENT_ID=
MERCADOPAGO_CLIENT_SECRET=
MERCADOPAGO_REDIRECT_URI=https://uber-backend.carrobomebarato.workers.dev/api/v1/payments/mercadopago/store/callback
MERCADOPAGO_ONLINE_WEBHOOK_SECRET=
# Base URL; store Pix notifications are routed to /stores.
MERCADOPAGO_ONLINE_WEBHOOK_URL=https://uber-backend.carrobomebarato.workers.dev/api/v1/payments/webhooks/mercadopago

# Optional existing online card flow; these are not Point credentials
MERCADOPAGO_ONLINE_ACCESS_TOKEN=
MERCADOPAGO_ONLINE_PUBLIC_KEY=

# Mercado Pago Point — separate terminal OAuth (store/driver)
MERCADOPAGO_POINT_ENVIRONMENT=production
MERCADOPAGO_POINT_CLIENT_ID=
MERCADOPAGO_POINT_CLIENT_SECRET=
MERCADOPAGO_POINT_REDIRECT_URI=https://uber-backend.carrobomebarato.workers.dev/api/v1/payments/mercadopago-point/provider/callback
MERCADOPAGO_POINT_WEBHOOK_URL=https://uber-backend.carrobomebarato.workers.dev/api/v1/payments/webhooks/mercadopago/point
MERCADOPAGO_POINT_WEBHOOK_SECRET=

# Shared — do not change after driver accounts are connected
MERCADOPAGO_ENCRYPTION_KEY=<64-hex-characters>
RIDE_POINT_ONLY=true
```

The Marketplace `CLIENT_ID`, `CLIENT_SECRET`, and `REDIRECT_URI` must come from
the Marketplace application. Each store owner authorizes their own Mercado Pago
account through OAuth. Register
`https://uber-backend.carrobomebarato.workers.dev/api/v1/payments/webhooks/mercadopago/stores`
as the Marketplace Pix webhook, and store that application's signing key only
as `MERCADOPAGO_ONLINE_WEBHOOK_SECRET`.

The Point `CLIENT_ID`, `CLIENT_SECRET`, and `POINT_WEBHOOK_SECRET` must come
from the separate Point application. Register the exact Point callback URL
above in that application's OAuth settings and register
`MERCADOPAGO_POINT_WEBHOOK_URL` as its webhook endpoint. Marketplace and Point
use different webhook URLs and signing keys; the Worker does not accept a Point
signature on the Marketplace endpoint or vice versa.

### Uploading credentials to Cloudflare

From `backend/`, run:

```sh
python3 scripts/configure_mercadopago_cloudflare.py
```

The script requires an authenticated Wrangler session (`npx wrangler login`).
It prompts for Marketplace and Point values without echoing them, then sends
the secret bundle through Wrangler's stdin-based bulk command after explicit
confirmation. It does not save credentials to a file or print their values.
An existing `MERCADOPAGO_ENCRYPTION_KEY` is preserved; if none exists, the
script requires an existing key or explicit confirmation before generating one.

The script configures the Cloudflare Worker only. Register the Marketplace
Pix webhook URL and the Point webhook URL in their respective Mercado Pago
applications as shown above; the app credentials and webhook signing secrets
must belong to the matching application.

`MERCADOPAGO_ENCRYPTION_KEY` is shared by the Worker to encrypt store and driver
OAuth tokens. Generate it with `openssl rand -hex 32`, store it only in
Cloudflare, and keep the same value after accounts connect; changing it makes
their saved tokens unreadable. The Worker does not use generic OAuth
credentials as a fallback for Point, so the two integrations cannot
accidentally use each other's Client ID or Client Secret.

The callback and webhook URLs must be public HTTPS endpoints. Configure
Marketplace for store Pix and its split-payment behavior; configure the
separate Point application for terminal OAuth and Point Orders. If a Point
order uses `marketplace_fee`, confirm that capability for the Point
application too; do not substitute the Marketplace credentials. Driver OAuth
consent is required for driver terminals. The driver selects a terminal they
own and explicitly authorizes its switch to PDV mode in the app. If there is
only one terminal, it is selected automatically, but PDV activation still
requires the driver's confirmation.
Point order payloads must not include `notification_url`; configure the
application-level webhook in Mercado Pago instead.
Marketplace refunds are proportional between the seller and platform; the
platform may need to return its own share when a split order is refunded.

## Reusable online Pix module

The backend also includes an isolated online Pix module for future ride,
pharmacy, restaurant, and business-payment integrations. It connects a
provider or store receiver through Mercado Pago OAuth, creates idempotent Pix
payments using that receiver's token, and verifies payment status against
Mercado Pago before recording confirmation. The complete Pix amount goes to
the connected receiver; this module does not add `application_fee` or split
the payment.

Connection management routes are:

- Provider: `GET /api/v1/provider/online-pix` and
  `POST /api/v1/provider/online-pix/connect`.
- Store owner: `GET /api/v1/provider/stores/{storeId}/online-pix` and
  `POST /api/v1/provider/stores/{storeId}/online-pix/connect`.
- The OAuth callback reuses the configured
  `/api/v1/payments/mercadopago/store/callback` redirect URI.
- Pix notifications use
  `/api/v1/payments/webhooks/mercadopago/online-pix`.

The module uses the existing Marketplace OAuth client, encryption key, and
online webhook signing secret. Its connections and payment ledger are separate
from the current store and ride payment records. Applying
`1110_online_pix_module.sql` creates the D1 schema; back up production D1
before applying it. Existing debt, store-order, pharmacy, restaurant, and
checkout flows are not migrated to this module yet. Domain handlers must
validate the underlying order/debt, amount, payer, and receiver before calling
the internal payment service; do not expose generic payment creation directly
to clients.

## Store-owned Point payments

The store's Pix connection and its Point connection are separate. Pix uses the
Marketplace application and the store's Marketplace OAuth connection. Point
uses the Point application's OAuth credentials and the store owner's terminal.
The account tokens and terminal selection are stored separately from each
other and from driver connections. The store owner connects the Point account
and selects a terminal from the store dashboard; the courier then presents
that store-owned terminal to the customer at delivery. The selected terminal
must be in `PDV` mode before the app can create either a delivery payment or a
standalone charge. From the dashboard, the owner can explicitly authorize
activation; Mercado Pago must confirm the mode change, then the owner must
restart the terminal for it to take effect.

The checkout offers card-on-delivery only when the store has a connected Point
account and selected terminal. The backend creates an idempotent Point Order
for the order total with `marketplace_fee: 0.50`. The order remains unpaid
until the Worker reconciles the Mercado Pago order status; the courier cannot
complete delivery until payment is confirmed. `1042_store_mercadopago_point.sql`
creates the separate D1 tables for store connections, OAuth state, and Point
orders. Back up the production D1 database before applying this migration.

## Standalone store charges from a terminal

The store owner can start a Point charge that is not attached to an order from
the app: open the store dashboard, go to **Loja**, and use **Testar cobrança
de R$ 1,00** in the Mercado Pago Point section. The app uses the owner's
existing authenticated session; no API token needs to be copied or shared.
The selected terminal must be in `PDV` mode; activate it from the same
dashboard and restart the terminal when prompted. The confirmation explains
that the charge is real. After sending it, the customer must pay on the
selected physical terminal. The app checks the status automatically and lets
the owner refresh it manually; it restores a pending charge after app restart
and does not resend it. An approved payment is credited to the store's
connected Mercado Pago account and is not automatically refunded.

For other amounts or command-line testing, from `backend/` run:

```sh
npm run point:store-charge
```

The command asks for the store owner's API token without echoing it, the store
ID, an amount in reais, and an optional description. It asks for confirmation
before sending the charge to the selected store-owned terminal. It then checks
the Cloudflare API until Mercado Pago confirms a final state. The accepted
amount is R$ 0,01 through R$ 100.000,00; standalone charges have no
marketplace fee and are credited to the store's connected Mercado Pago
account. Only one pending standalone Point charge is allowed per store.

The default API is the production Cloudflare Worker. For local testing, set
`KELPY_API_BASE_URL` to the local API base ending in `/api/v1`. The store ID
can be supplied with `--store-id ID` or `KELPY_STORE_ID`; an existing charge
can be checked with `--store-id ID --charge-id ID`. An optional
`KELPY_ACCESS_TOKEN` can supply the owner token from a secure environment, but
do not place the token directly in a shell command or commit it.

`1043_store_standalone_point_charges.sql` creates the D1 records for these
charges. Each charge is tied to its store, uses an idempotency key, and is
marked paid only after the Worker checks the Mercado Pago order status. The
signed Point webhook is a notification and is also reconciled against
Mercado Pago before updating the charge.

## Standalone driver charges

Drivers can create a separate Point charge from **Atividade** for an amount
between R$ 0,01 and R$ 100.000,00, with an optional description. These charges
are stored independently from rides, have no `marketplace_fee`, and remain in
the driver's charge history. Only one unpaid standalone charge per driver is
allowed at a time. The app polls the backend for the Mercado Pago order state;
the signed webhook also reconciles the order against Mercado Pago before
marking it paid. A pending order can only be canceled after Mercado Pago
confirms the cancellation. After a definitive Mercado Pago 4xx rejection, a
retry uses a new Mercado Pago idempotency key; after a timeout or 5xx response,
it reuses the previous key because the order result may be uncertain.

## Ride flow

1. The passenger selects **Maquininha Point** when requesting the ride.
2. Dispatch offers that ride only to nearby drivers with a connected Mercado
   Pago account and a configured Point terminal.
3. When the driver validates the passenger's boarding PIN, the app starts the
   ride and requests the Point order automatically. The passenger can pay on
   the terminal during the ride; the driver can retry the order from the active
   ride screen if the initial request fails. If the first result is uncertain,
   the backend retries with the same Mercado Pago idempotency key.
4. The backend creates a Point order using the driver's OAuth access token,
   terminal ID, and the full ride amount, without a platform fee.
5. The backend reconciles the final order state from Mercado Pago and uses the
   signed webhook as a notification. A webhook payload alone is not treated as
   proof that the payment succeeded.
6. Before creating a charge, the backend checks the OAuth connection and
   confirms that the selected terminal still belongs to that Mercado Pago
   account and is in PDV mode. If the connection or terminal is no longer
   valid, the driver must reconnect or configure the terminal from the profile.
   The profile keeps account connection, terminal selection, and PDV activation
   as separate steps. Disabling PDV first takes the driver offline, then
   requests the terminal's `STANDALONE` operating mode from Mercado Pago, which
   removes it from the Kelpy PDV integration while leaving it in
   standalone operation. `NORMAL` is not a valid Point operating mode. The
   driver must restart the terminal after any operating-mode change; Mercado
   Pago does not apply the new mode on the device until it restarts. See
   [Mercado Pago Point troubleshooting](https://www.mercadopago.com.br/developers/en/docs/mp-point/resources/troubleshooting).
   The driver cannot change this setup during an active ride.
7. If the terminal fails, the driver can record cash only after the backend
   confirms that the Point order is not paid and, when an order exists, has
   been canceled or expired at Mercado Pago. The fallback posts to Mercado
   Pago's [cancel-order API](https://www.mercadopago.com.br/developers/pt/reference/in-person-payments/point/orders/cancel-order/post)
   and verifies the final order status before changing the ride to paid in
   cash. If cancellation or status verification is uncertain, the app refuses
   the cash fallback.

Delivery charges of R$ 0,50 or less are rejected because they cannot cover the
fixed platform fee. Ride Point orders accept any positive amount. Tests verify
order creation during an active ride, the order payload, and the cash-fallback
safety checks using mocked Mercado Pago responses; they do not create real
charges.
