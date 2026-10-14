# Plano: pagamentos de corridas com Stripe

## Objetivo

Fazer do Stripe o único processador de pagamentos online de novas corridas: autorizar antes da busca por motorista, capturar o valor final ao concluir e liberar a autorização se a corrida for cancelada. A Carteira oferece cartão salvo e preferência revogável de cobrança automática; sem consentimento, o passageiro confirma cada corrida na tela segura da Stripe.

## Premissas para este plano

- Stripe é o único gateway online. Dinheiro pode continuar como pagamento direto ao motorista, sem integração; Pix não faz parte da primeira entrega.
- O passageiro pode salvar um cartão e escolher o padrão na Carteira. A cobrança automática exige consentimento explícito e revogável, inicialmente desligado.
- Com consentimento, usar o cartão padrão para autorização fora de sessão. Sem consentimento ou se o Stripe exigir autenticação, abrir a tela segura Stripe para o passageiro confirmar aquela corrida. Não coletar nem trafegar CVV/PAN pelo backend.
- Cobrar na conta da plataforma e, depois da captura, reutilizar o fluxo Stripe Connect existente para transferir ao motorista e aplicar a taxa configurada.
- A Carteira atende Flutter Android/iOS/Web. A autorização de corrida ainda não está integrada; novos pedidos continuam usando dinheiro até a conclusão das etapas seguintes.

## Tarefas

- [ ] **Fechar política de cobrança e consentimento** — documentar a autorização do valor estimado, captura do valor final até o autorizado e cobrança complementar após a corrida quando houver diferença; se a cobrança complementar exigir autenticação, solicitar ação ao passageiro. Definir cancelamento, corrida sem motorista e revogação.
  **Verificar:** cenários e estados de pagamento aprovados antes de alterar o fluxo.
- [x] **Ativar a Carteira Stripe e a preferência de cobrança** — [wallet_screen.dart](./app_flutter/lib/screens/client/wallet_screen.dart) permite cadastrar, listar, definir padrão e remover cartões no Stripe PaymentSheet/Element; [client_profile.dart](./app_flutter/lib/screens/client/client_profile.dart) permite autorizar ou revogar cobranças automáticas; [payment.ts](./backend/src/routes/payment.ts) mantém os cartões visíveis após revogação e só cria SetupIntents `off_session` com consentimento ativo.
- [x] **Integrar cartão à solicitação de corrida** — [client_home.dart](./app_flutter/lib/screens/client/client_home.dart) permite escolher cartão ou dinheiro; [service_provider.dart](./app_flutter/lib/providers/service_provider.dart) envia a forma de pagamento e confirma a autorização; [service_model.dart](./app_flutter/lib/models/service_model.dart) preserva o estado de autorização. Dinheiro continua disponível.
  **Verificar:** a busca não começa antes de o PaymentIntent estar autorizado; a rota do backend e o provider enviam/interpretam os estados de cartão.
- [x] **Autorizar antes do despacho e liberar no cancelamento/expiração** — [stripe.ts](./backend/src/lib/stripe.ts) cria intents de autorização manual; [services.ts](./backend/src/routes/services.ts) separa `PAYMENT_AUTHORIZING` de `PENDING`, valida a autorização com a Stripe e usa outbox idempotente para o despacho e liberação.
  **Verificar:** cartão salvo com consentimento usa autorização fora de sessão; sem consentimento, o passageiro confirma em sessão; falha, cancelamento e expiração não iniciam busca.
- [x] **Capturar o valor final e reconciliar diferenças** — a conclusão enfileira captura limitada ao valor autorizado; saldo não capturado fica no registro da corrida e no saldo do passageiro para liquidação posterior. Corridas concluídas com cartão mantêm ação de recuperação em [ride_status.dart](./app_flutter/lib/screens/client/ride_status.dart).
  **Verificar:** eventos de captura/liberação usam chaves idempotentes, e saldo não quitado não é marcado como pago.
- [ ] **Atualizar configuração e documentação** — revisar [config.ts](./backend/src/lib/config.ts), [`.env.example`](./backend/.env.example) e [API.md](./docs/API.md); manter chaves e webhook Stripe documentados e não reintroduzir Mercado Pago/PagBank.
  **Verificar:** documentação descreve consentimento, fluxo de autorização/captura, webhook e comportamento de falhas.
- [ ] **Verificar o fluxo ponta a ponta** — concluir testes direcionados e suíte completa, lint, typecheck e build backend, testes/análise/build Flutter; exercitar no Stripe em modo de teste e confirmar que o endpoint webhook está configurado para reconciliação.
  **Verificar:** nenhuma busca começa antes de autorização; cartão salvo não pede dados novamente quando houver consentimento; sem consentimento, a confirmação ocorre naquela corrida; dinheiro segue funcionando; conclusão captura e cancelamento libera.

## Critérios de conclusão

- Stripe é o único provedor online disponível para novas corridas; nenhum código ativo, configuração ou rota Mercado Pago/PagBank é reintroduzido.
- A autorização do passageiro é explícita, persistente e revogável; uma autorização aprovada precede o despacho.
- Corridas concluídas capturam o valor devido e geram, no máximo, um repasse Connect; cancelamentos liberam a autorização.
- A Carteira e a tela da corrida mostram cartão padrão e estado do pagamento de forma consistente.
- Testes de falha e repetição comprovam idempotência; build e validações dos clientes passam.
