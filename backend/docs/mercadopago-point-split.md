# Mercado Pago Point split

Kelpy can dispatch a ride to a driver whose Mercado Pago account and Point
terminal are connected, then create a Point order after the driver validates the
boarding PIN.
The order requests a fixed `marketplace_fee` of **R$ 0,50**. That amount is
deducted from the ride payment; it is not added to the passenger's fare.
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

Keep the two Mercado Pago applications in separate Cloudflare Worker secrets.
The online card integration uses the **FlowaiCarteira** application. The
in-person Point integration uses its own OAuth application. Never put one
application's credentials in the other application's variables.

```dotenv
# FlowaiCarteira — online card payments
MERCADOPAGO_ONLINE_ACCESS_TOKEN=
MERCADOPAGO_ONLINE_PUBLIC_KEY=
MERCADOPAGO_ONLINE_WEBHOOK_SECRET=
MERCADOPAGO_ONLINE_WEBHOOK_URL=https://uber-backend.carrobomebarato.workers.dev/api/v1/payments/webhooks/mercadopago

# Mercado Pago Point — driver OAuth and terminal payments
MERCADOPAGO_POINT_ENVIRONMENT=production
MERCADOPAGO_POINT_CLIENT_ID=
MERCADOPAGO_POINT_CLIENT_SECRET=
MERCADOPAGO_POINT_REDIRECT_URI=https://uber-backend.carrobomebarato.workers.dev/api/v1/payments/mercadopago-point/provider/callback
MERCADOPAGO_POINT_WEBHOOK_URL=https://uber-backend.carrobomebarato.workers.dev/api/v1/payments/webhooks/mercadopago
MERCADOPAGO_POINT_WEBHOOK_SECRET=

# Shared — do not change after driver accounts are connected
MERCADOPAGO_ENCRYPTION_KEY=<64-hex-characters>
RIDE_POINT_ONLY=true
```

`MERCADOPAGO_ONLINE_ACCESS_TOKEN` and `MERCADOPAGO_ONLINE_PUBLIC_KEY` must come
from **FlowaiCarteira**. The online webhook signing key is stored only as
`MERCADOPAGO_ONLINE_WEBHOOK_SECRET`.

The Point `CLIENT_ID`, `CLIENT_SECRET`, and `POINT_WEBHOOK_SECRET` must come
from the separate Point application. Register the exact Point callback URL
above in that application's OAuth settings. Both applications can send webhooks
to the shared HTTPS endpoint, but each signing key remains in its own secret;
the Worker validates against the corresponding online or Point secret.

`MERCADOPAGO_ENCRYPTION_KEY` is shared by the Worker to encrypt driver OAuth
tokens. Generate it with `openssl rand -hex 32`, store it only in Cloudflare,
and keep the same value after drivers connect; changing it makes their saved
tokens unreadable. The Worker does not use generic OAuth credentials as a
fallback for Point, so the two integrations cannot accidentally use each
other's Client ID or Client Secret.

The callback and webhook URLs must be public HTTPS endpoints. The Mercado Pago
application must be approved/configured for Marketplace split payments and
Point Orders with `marketplace_fee`; otherwise Mercado Pago may reject the
order. Verify this capability with Mercado Pago before enabling production
charges. Driver OAuth consent is required. The driver selects a terminal they
own and explicitly authorizes its switch to PDV mode in the app. If there is
only one terminal, it is selected automatically, but PDV activation still
requires the driver's confirmation.
Point order payloads must not include `notification_url`; configure the
application-level webhook in Mercado Pago instead.
Marketplace refunds are proportional between the seller and platform; the
platform may need to return its own share when a split order is refunded.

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
   terminal ID, ride amount, and `marketplace_fee: 0.50`.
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

Charges of R$ 0,50 or less are rejected because they cannot cover the fixed
platform fee. Tests verify order creation during an active ride, the order
payload, and the cash-fallback safety checks using mocked Mercado Pago
responses; they do not create real charges.
