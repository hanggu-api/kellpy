# Mercado Pago Point split

VeloDireto can dispatch a ride to a driver whose Mercado Pago account and Point
terminal are connected, then create a Point order after the driver validates the
boarding PIN.
The order requests a fixed `marketplace_fee` of **R$ 0,50**. That amount is
deducted from the ride payment; it is not added to the passenger's fare.
New rides accept only this Point payment method while `RIDE_POINT_ONLY=true`
(the default). Cash and online card are hidden in the passenger app and rejected
by the ride quote, creation, and payment-method-change APIs. Existing rides are
not rewritten by this setting.
With Point-only mode enabled, Stripe payment and Connect API routes return
`410 STRIPE_FLOW_RETIRED`. Stripe source code and webhook processing remain for
legacy rides, but new driver registration no longer collects Stripe data or
starts Stripe onboarding. Drivers connect Mercado Pago from their profile.

## Required Mercado Pago configuration

Create/register a separate Mercado Pago application for Point and configure its
callback and webhook in that application's settings. The online integration
continues to use the generic `MERCADOPAGO_*` credentials; these Point-specific
variables must not replace them:

```dotenv
MERCADOPAGO_POINT_ENVIRONMENT=production
MERCADOPAGO_POINT_CLIENT_ID=
MERCADOPAGO_POINT_CLIENT_SECRET=
MERCADOPAGO_POINT_REDIRECT_URI=https://<api-host>/api/v1/payments/mercadopago-point/provider/callback
MERCADOPAGO_POINT_WEBHOOK_URL=https://<api-host>/api/v1/payments/mercadopago-point/webhook
MERCADOPAGO_POINT_WEBHOOK_SECRET=
MERCADOPAGO_ENCRYPTION_KEY=<64-hex-characters>
RIDE_POINT_ONLY=true
```

`MERCADOPAGO_ENCRYPTION_KEY` is shared by online and Point seller-token
storage. Keep the existing value; changing it makes previously saved tokens
unreadable. Existing deployments without Point-specific values temporarily
fall back to the generic Mercado Pago settings until the second application is
configured. To configure production without overwriting the online settings,
run `bash tools/configure_mercadopago_point_vps.sh` from an interactive
terminal and enter the Point application's credentials and webhook signing
secret.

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
   removes it from the VeloDireto PDV integration while leaving it in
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
