# Webhooks Stripe

Configure os endpoints de teste e produção no Dashboard Stripe:

| Ambiente | Endpoint |
| --- | --- |
| Staging (Cloudflare Worker) | `https://uber-backend-staging.carrobomebarato.workers.dev/api/v1/payments/webhooks/stripe` |
| Produção (Cloudflare Worker) | `https://uber-backend.carrobomebarato.workers.dev/api/v1/payments/webhooks/stripe` |

No endpoint live da plataforma (`connect=false`), assine estes eventos:

- `setup_intent.succeeded`
- `payment_intent.amount_capturable_updated`
- `payment_intent.payment_failed`
- `payment_intent.canceled`
- `payment_intent.succeeded`

Crie também um endpoint live Connect (`connect=true`) para os seguintes eventos:

- `account.updated`
- `balance.available`
- `payout.paid`
- `payout.failed`
- `payout.canceled`

Configure `STRIPE_WEBHOOK_SECRET` com o segredo de assinatura do endpoint de
eventos da plataforma e `STRIPE_CONNECT_WEBHOOK_SECRET` com o segredo do
endpoint Connect. O backend valida ambos. Configure também `STRIPE_SECRET_KEY` no
backend, `STRIPE_PUBLISHABLE_KEY` para os clientes e as URLs HTTPS de retorno e
atualização do Stripe Connect. Em produção, use somente chaves live (`sk_live_`
e `pk_live_`), configure `STRIPE_TRANSFERS_ENABLED=true`,
`STRIPE_LIVE_TRANSFERS_ENABLED=true` e `STRIPE_PIX_ENABLED=true` após confirmar
as capacidades live da plataforma. O backend rejeita chaves de teste, modo demo
ou configuração live incompleta. Configure também `STRIPE_CONNECT_DATA_ENCRYPTION_KEY`
com 32 bytes em hexadecimal (64 caracteres) para criptografar o perfil mínimo do
motorista; mantenha-a estável e fora do controle de versão. Para criar contas
Connect localmente com chave de teste (`sk_test_`), configure
`STRIPE_SANDBOX_CONNECT_BUSINESS_URL`, `STRIPE_SANDBOX_CONNECT_MCC`,
`STRIPE_SANDBOX_CONNECT_MONTHLY_ESTIMATED_REVENUE_AMOUNT` e
`STRIPE_SANDBOX_CONNECT_MONTHLY_ESTIMATED_REVENUE_CURRENCY`. Nunca coloque uma
chave secreta no app Flutter, no frontend ou em arquivos versionados.

As URLs HTTPS live de retorno do Connect são:

- `STRIPE_CONNECT_RETURN_URL=https://uber-backend.carrobomebarato.workers.dev/api/v1/payments/connect/return`
- `STRIPE_CONNECT_REFRESH_URL=https://uber-backend.carrobomebarato.workers.dev/api/v1/payments/connect/refresh`

As duas páginas explicam o próximo passo e oferecem um link
`flowai:///provider/connect-onboarding` para reabrir a tela de recebimentos no
app. O retorno da Stripe não confirma por si só que a conta está apta; o app
consulta novamente o status da conta.

Quando uma corrida Stripe for paga antes de o motorista ter concluído o
Connect, o repasse fica registrado como aguardando a conta. A tela de
recebimentos mostra o valor retido; ao concluir o cadastro e atualizar o status
da conta, o evento `account.updated` aciona a tentativa de repasse quando a
capacidade `transfers` estiver ativa. Essa retenção só é criada quando
`STRIPE_TRANSFERS_ENABLED=true`;
pagamentos e corridas em dinheiro continuam seguindo seus fluxos existentes.

Em produção, defina `RIDE_FARE_POC_CENTS=0` para usar a tarifa calculada da
corrida. `STRIPE_APPLICATION_FEE_CENTS` define a comissão fixa da plataforma;
para a configuração live aprovada, use `50` centavos de real.

O Worker verifica a assinatura sobre o corpo HTTP original e
rejeitam assinaturas inválidas ou fora da janela de cinco minutos. Use o botão
de teste do Dashboard Stripe para validar a configuração de cada ambiente.

Pix permanece desabilitado por padrão. Configure `STRIPE_PIX_ENABLED=true`
somente quando a conta Stripe tiver Pix habilitado.

No Worker, aplique a migration D1 `0011_stripe_payments.sql` em cada ambiente
antes de habilitar os endpoints Stripe.
