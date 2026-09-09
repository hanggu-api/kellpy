# Roadmap de Evolucao do VeloDireto

Este plano organiza a entrega por dependencias. Cada etapa deve ter criterio de
aceite, teste e evidencias antes de ser apresentada como concluida.

## Fundacao e seguranca

1. Criar repositorio Git com branches, tags semanticas e protecao da branch principal.
2. Separar desenvolvimento, homologacao e producao com bancos e credenciais proprios.
3. Rotacionar imediatamente chaves Google, JWT e qualquer segredo exposto.
4. Mover todos os segredos para secret manager ou variaveis protegidas de CI/CD.
5. Adicionar rate limit por IP, usuario e endpoint sensivel.
6. Implementar expiracao, revogacao e renovacao segura de sessoes.
7. Adicionar trilha de auditoria para login, corrida, aceite, cancelamento, pagamento e acoes admin.
8. Validar autorizacao por recurso em todos os endpoints, nao apenas por papel.
9. Adicionar correlation id, logs estruturados sem tokens e mascaramento de dados pessoais.
10. Criar politica de backup, restauracao, rollback e resposta a incidentes.

## Dominio de mobilidade

11. Formalizar a maquina de estados da corrida com transicoes atomicas e idempotencia.
12. Implementar expiracao de ofertas e reatribuicao segura quando o motorista recusar.
13. Separar oferta, aceite, chegada, embarque, viagem, cancelamento e pagamento como eventos.
14. Implementar cancelamento com regras, taxas, motivos e registro de quem cancelou.
15. Implementar matching por distancia, categoria, disponibilidade, rating e tempo estimado.
16. Integrar ETA e rotas por ruas com cache, limites de cota e fallback controlado.
17. Implementar atualizacao de localizacao em background com consentimento e economia de bateria.
18. Implementar WebSocket com reconexao, heartbeat, ordenacao e fallback HTTP.
19. Implementar notificacoes push para oferta, aceite, chegada, cancelamento e pagamento.
20. Implementar pagamento real, conciliacao, comprovante e modo dinheiro explicitamente piloto.

## Experiencia do passageiro

21. Definir um design system unico para cores, tipografia, espacamento, icones e componentes.
22. Refazer login, cadastro e recuperacao de conta com validacao inline e estados de erro claros.
23. Refazer a home com mapa, destino e atalhos de locais em hierarquia simples.
24. Refazer autocomplete com resultados locais, categorias, distancia, ETA e tarifa estimada.
25. Criar confirmacao de rota com origem, destino, distancia, tempo e carro/moto.
26. Criar acompanhamento com mapa limpo, motorista, veiculo, ETA e linha de rota progressiva.
27. Criar estados de espera, motorista chegou, embarque, viagem, pagamento e avaliacao.
28. Adicionar acessibilidade, contraste, tamanho de toque, leitor de tela e textos localizados.
29. Testar responsividade em aparelhos pequenos, grandes, Android e iOS.
30. Remover qualquer texto, icone, asset ou package de prototipo antes do release.

## Experiencia do motorista

31. Criar onboarding com documentos, veiculo, categoria, aprovacao e termos.
32. Criar radar de ofertas com notificacao sonora/visual, origem, destino, preco e tempo de resposta.
33. Criar fluxo de aceite, navegacao ate origem, cheguei, iniciar viagem e finalizar.
34. Mostrar ganhos, recebimentos, historico, avaliacao e suporte.
35. Bloquear novas ofertas durante corrida ativa e sincronizar disponibilidade no servidor.

## Operacao, qualidade e escala

36. Evoluir o painel admin com busca, filtros, mapa, auditoria e bloqueio seguro.
37. Criar testes de contrato para cada endpoint e testes negativos de autorizacao.
38. Criar testes de widget, integracao, E2E mobile e cenarios de reconexao.
39. Criar teste de carga para cadastro, busca, despacho, localizacao e WebSocket.
40. Adicionar monitoramento de erro, latencia, disponibilidade, cota Maps e funil de corrida.
41. Criar ambiente de demonstracao deterministico sem misturar dados de simulacao e producao.
42. Preparar build release, assinatura, package id, icone, splash, screenshots e politica de privacidade.
43. Fazer piloto controlado em Imperatriz com suporte e criterios de parada.
44. Medir aceite, chegada, conclusao, margem, retencao, NPS e custo de aquisicao.
45. Apresentar investidores com evidencias do piloto, riscos conhecidos e plano de escala.

## Criterio para a reuniao

O produto so deve ser chamado de pronto para demonstracao quando as etapas 1 a
10, 11 a 20, 21 a 30 e 37 estiverem evidenciadas por testes e ambiente
reprodutivel. A comparacao com Uber e 99 deve usar metricas do piloto, nunca
apenas uma afirmacao de marketing.

## Evidencias atuais

Em 07/09/2026, o MVP possui rate limit, correlation id, idempotencia na criacao
de corridas, despacho concorrente seguro, expiracao/renovacao controlada de
ofertas, cancelamento com motivo/taxa de piloto, auditoria de autenticacao,
reconexao protegida do WebSocket com fallback de polling,
sessao revogavel no logout/desativacao, validacao de conta no HTTP e WebSocket,
caminho de pagamento em dinheiro idempotente e auditavel no MVP,
corridas e acoes administrativas, autorizacao de transicoes por participante,
transacoes seriais para aceite concorrente, simuladores protegidos em producao,
GPS real do motorista, gateway Google Maps com timeout e validacao de entrada,
bucket S3 privado de homologacao, fluxo de Face Liveness no backend, upload
pre-assinado para documentos/veiculo, build web sem segredo no repositorio e
AAB Android de release assinado localmente. O painel admin
tambem recebeu uma camada visual responsiva de operacao, com identidade
VeloDireto, navegacao por contexto e tabela de auditoria legivel. Foram
verificados lint, typecheck, testes unitarios, E2E da corrida, build React,
analise Flutter e build APK debug.

Isso nao encerra o roadmap: ainda faltam push, gateway de pagamento real,
GPS em segundo
plano, Cognito Identity Pool para o SDK mobile de liveness, role IAM minima na
VPS, testes de carga/seguranca, CI/CD e o redesign visual mobile completo.
Esses itens devem continuar explicitamente marcados como pendentes na
reuniao com investidores.
