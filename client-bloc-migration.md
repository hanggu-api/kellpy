# Migração BLoC do cliente

## Objetivo

Migrar os fluxos do cliente para estados/eventos testáveis com BLoC, mantendo SDUI, cache local e slots nativos para GPS, mapas, autenticação e pagamentos.

## Etapas

- [x] Adicionar `flutter_bloc` e `bloc` ao app.
- [x] Criar o contrato inicial de estados e eventos de descoberta de estabelecimentos.
- [x] Conectar `ClientStoreDiscoverySection` ao `ClientStoreDiscoveryBloc`.
- [ ] Migrar Home, Comida, Remédio e Beleza para o mesmo BLoC.
- [x] Criar BLoC de carrinho e integrar ações principais da sacola.
- [ ] Criar BLoCs de pedidos e storefront.
- [ ] Criar BLoCs de autenticação, perfil, notificações e carteira.
- [ ] Criar BLoCs de corrida, GPS, chat e rastreamento, preservando os executores nativos.
- [ ] Integrar estados SDUI e cache do último layout compatível.
- [ ] Executar análise, testes unitários, testes de telas e build de produção.

## Estado auditado em 2026-12-02

Concluído:

- `ClientStoreDiscoveryBloc`: carregamento, busca, paginação, refresh e proteção contra respostas obsoletas.
- `FoodDiscoveryBloc`: busca de lojas/produtos, paginação e proteção contra respostas obsoletas.
- `PharmacyBloc`: busca de medicamentos, farmácias próximas, paginação e proteção contra respostas obsoletas.
- `StoreCartBloc`: snapshot do carrinho, quantidade, limpeza, sincronização e resolução de conflitos.
- `go_router`, GPS, mapas, notificações, cache de imagens e persistência do carrinho já existem no projeto.

Ainda pendente e prioritário:

1. `StoreOrdersBloc`: pedidos, rastreamento, cancelamento, avaliações e polling.
2. `CheckoutBloc`: endereço, cotação, pagamento, idempotência e confirmação.
3. `RideBloc`: cotação, solicitação, status, cancelamento e atualização GPS.
4. `AuthBloc`/`ProfileBloc`: sessão, login, perfil, favoritos e notificações.
5. `BeautyBloc`: catálogo, agendamento e confirmação.
6. Remover gradualmente chamadas de API e estados duplicados das telas.
7. Rodar análise completa, testes completos e build de produção antes de qualquer publicação.

Regra de migração: cada domínio deve ser migrado com estados `initial/loading/success/empty/failure`, testes de erro e paginação, mantendo GPS, mapas, pagamentos e WebSocket em serviços especializados.

## Execução controlada

Para executar a validação completa sem interromper a sequência manualmente:

```bash
./scripts/client_bloc_pipeline.sh
```

O comando instala dependências, verifica formatação, executa análise estática, roda os testes críticos, roda toda a suíte Flutter e gera o APK release. Ele não publica Worker, D1, KV, Durable Objects nem envia o APK para lojas.

## Critério de conclusão

Cada fluxo do cliente terá eventos e estados testados, sem regressão dos fluxos existentes e sem dependência de rede para renderizar o último layout compatível salvo.
