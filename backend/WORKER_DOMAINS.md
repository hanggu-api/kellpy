# Separação planejada dos Workers Cloudflare

Estado atual: o projeto ainda publica um único `src/worker.ts` com o roteamento completo e o Durable Object `RideRoom`.

## Domínios propostos

| Worker | Rotas principais | Bindings necessários | Dependências que devem ficar fora |
|---|---|---|---|
| `worker-public` | layout, links públicos, lugares, storefront público, imagens | DB, R2, Images, AI opcional | pagamentos, AWS liveness, Firebase, Stripe |
| `worker-rides` | serviços, dispatch, localização, chat, RideRoom | DB, RIDE_ROOMS, SELF, R2 opcional | SDKs de pagamento e AWS |
| `worker-payments` | Stripe, Mercado Pago, Pagar.me, webhooks | DB, SELF, secrets dos gateways | catálogo público e AI |
| `worker-admin` | usuários, auditoria, layout/admin, verificação | DB, R2, secrets de verificação | catálogo público e dispatch |

## Ordem segura

1. Extrair contratos comuns para `src/platform/`: `Env` por domínio, autenticação, CORS, resposta JSON, request ID e validação.
2. Criar testes de contrato para cada rota antes de mover o handler.
3. Mover primeiro `worker-public`, pois é o domínio com menor acoplamento financeiro.
4. Configurar uma rota/hostname de staging para o novo Worker público e comparar respostas com o Worker atual.
5. Migrar rides e pagamentos separadamente, mantendo `SELF` como fallback temporário.
6. Só remover imports pesados e bindings do Worker antigo depois de verificar logs, WebSocket, webhooks e cron.

## Bloqueios que precisam ser resolvidos

- O `worker.ts` chama helpers de pagamentos diretamente em várias rotas, então a fronteira não é apenas um arquivo de roteamento.
- `SELF` e `RIDE_ROOMS` são compartilhados por fluxos de dispatch e localização.
- Webhooks precisam continuar com o mesmo domínio, assinatura e resposta idempotente durante a migração.
- O cron de manutenção hoje aponta para o Worker monolítico; deve permanecer apenas em `worker-rides`.
- A publicação deve ser feita primeiro em staging com `wrangler deploy --dry-run` por entrypoint.

## Critério de aceite

- Cada domínio compila e gera bundle próprio.
- Rotas movidas mantêm status, headers, payloads e autenticação.
- `worker-public` não contém strings/imports de Stripe, Mercado Pago, Pagar.me, AWS ou Firebase.
- Webhooks e Durable Object continuam funcionando em testes de contrato.
- Produção só muda após backup/rollback documentado e verificação de health, logs e fluxos críticos.
