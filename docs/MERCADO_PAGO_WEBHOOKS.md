# Webhooks do Mercado Pago

O app recebe notificações de teste e produção pelo mesmo handler, mas em
ambientes distintos. Configure cada URL no campo correspondente da aplicação
no painel do Mercado Pago:

| Modo | URL |
| --- | --- |
| Teste | `https://uber-backend-staging.carrobomebarato.workers.dev/api/v1/payments/webhooks/mercadopago` |
| Produção | `https://uber-backend.carrobomebarato.workers.dev/api/v1/payments/webhooks/mercadopago` |

No painel, acesse **Suas integrações → aplicação → Webhooks → Configurar
notificações**. Preencha a URL de teste e a URL de produção nos campos de seus
respectivos modos e salve. Selecione **Order (Mercado Pago)** (`orders`) e
**Chargebacks**; são os tipos tratados pelo backend. O endpoint valida o
`x-signature` e consulta a Order usando as credenciais configuradas no ambiente
que recebeu a chamada.

Use o botão de teste do painel para validar cada URL. A requisição de teste
precisa conter uma assinatura válida do Mercado Pago; um POST manual sem
assinatura deve ser rejeitado.

## Credenciais e segredo de assinatura

Os Workers de staging e produção precisam ter as credenciais do modo
correspondente ao endpoint. O segredo usado para validar o `x-signature` deve
ser o segredo gerado para a aplicação no painel. Se teste e produção usam
aplicações diferentes, configure o segredo de cada aplicação no ambiente que
recebe suas notificações. Nunca coloque Access Tokens ou segredos no app Flutter
ou em arquivos versionados.

Não configure IPN (`?topic=...&id=...`) para este fluxo. O handler implementa
Webhooks assinados por `x-signature` e recebe eventos JSON via HTTP POST.
