# Webhooks Stripe

Configure os endpoints de teste e produção no Dashboard Stripe:

| Ambiente | Endpoint |
| --- | --- |
| Staging (Cloudflare Worker) | `https://uber-backend-staging.carrobomebarato.workers.dev/api/v1/payments/webhooks/stripe` |
| Produção (Express/VPS) | `https://api-flowai.101service.com.br/api/v1/payments/webhooks/stripe` |

Assine estes eventos:

- `setup_intent.succeeded`
- `payment_intent.amount_capturable_updated`
- `payment_intent.payment_failed`
- `payment_intent.canceled`
- `payment_intent.succeeded`

Configure `STRIPE_WEBHOOK_SECRET` com o segredo de assinatura do endpoint
correspondente a cada ambiente. Configure também `STRIPE_SECRET_KEY` no
backend, `STRIPE_PUBLISHABLE_KEY` para os clientes e as URLs de retorno e
atualização do Stripe Connect. Nunca coloque uma chave secreta no app Flutter,
no frontend ou em arquivos versionados.

O Worker e o Express verificam a assinatura sobre o corpo HTTP original e
rejeitam assinaturas inválidas ou fora da janela de cinco minutos. Use o botão
de teste do Dashboard Stripe para validar a configuração de cada ambiente.

Pix permanece desabilitado por padrão. Configure `STRIPE_PIX_ENABLED=true`
somente quando a conta Stripe tiver Pix habilitado.

No Worker, aplique a migration D1 `0011_stripe_payments.sql` em cada ambiente
antes de habilitar os endpoints Stripe. Migrations antigas do Mercado Pago são
histórico e não devem ser apagadas, pois podem ser necessárias para preservar
dados existentes.
