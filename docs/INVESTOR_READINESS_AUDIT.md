# Auditoria de Prontidão do VeloDireto

Data: 2026-09-07

## Conclusão executiva

O VeloDireto possui um MVP técnico demonstrável para Imperatriz, com cadastro,
login, escolha de destino, calculo de tarifa, mapa, despacho, simulador de
motoristas, acompanhamento e avaliação. Ele ainda não e equivalente a Uber ou
99 em escala, segurança operacional, pagamentos, suporte, cobertura, dados de
transito ou confiabilidade.

A apresentacao para investidores deve posicionar o produto como uma plataforma
local em validacao, nao como uma alternativa mundial ja pronta. A vantagem
investivel precisa ser demonstrada com metricas de uma cidade-piloto, por
exemplo tempo medio de aceite, tempo de chegada, margem por corrida, retencao,
disponibilidade de motoristas e custo de aquisicao.

## Estado atual por area

| Area | Estado | Evidencia | Bloqueio para producao |
|---|---|---|---|
| Autenticacao | MVP endurecido | JWT, bcrypt, roles, rate limit e revogacao de sessao | MFA, recuperacao de conta e politica de senha mais forte |
| Corridas | MVP endurecido | estados, despacho, autorizacao, concorrencia, auditoria, idempotencia, prazo e cancelamento piloto | politicas comerciais de producao e matching avancado |
| Motorista | MVP/simulacao | ofertas, aceite, localizacao e reconexao WebSocket | background location, push, documentos e controles de seguranca |
| Passageiro | MVP | mapa, rota, tarifa, acompanhamento e cancelamento | pagamento real, compartilhamento, suporte e recuperacao offline |
| Mapas | Integrado | Places, Geocoding e Directions no backend | cotas, fallback, observabilidade e chave Web injetada no deploy |
| Simulador | Homologacao | 30 carros e 50 motos | nao representa trafego ou capacidade real |
| Admin | Basico | usuarios, prestadores e servicos | auditoria, acoes administrativas seguras e filtros/paginacao |
| Testes | Inicial | unitarios, widget, E2E HTTP e CI | contrato, integracao mobile, carga, seguranca e jornada completa |
| Deploy | Preparado | Docker, Nginx e migrations | HTTPS real, segredo externo, backup, rollback e monitoramento |

## Riscos criticos

1. Nenhuma chave real pode ficar no HTML, APK, Git ou log. A chave Google Web
   encontrada no `app_flutter/web/index.html` foi removida nesta auditoria.
2. O `GOOGLE_MAPS_API_KEY` do backend deve permanecer somente no ambiente do
   servidor, com restricao por API e rotacao documentada.
3. Desenvolvimento, homologacao e producao precisam de bancos, JWT secrets,
   chaves Maps e dominios separados.
4. O simulador deve ser impossivel de iniciar em producao por uma verificacao
   explicita de `NODE_ENV`.
5. Corridas e aceite usam idempotency key na criacao, transacao atomica,
   despacho com upsert, expiracao em tres tentativas e registro de auditoria.
   Politicas comerciais de cancelamento ainda sao pendentes.

## O que falta para uma demonstracao profissional

- jornada E2E cliente-motorista com aceite pelo motorista, chegada, embarque,
  conclusao, confirmacao de dinheiro, pagamento e avaliacao;
- testes negativos de autorizacao para cada endpoint;
- rate limit por IP e usuario, validacao de tamanho e protecao contra abuso;
- logs sem tokens, correlation id, metricas de latencia e alertas;
- push notification para app em segundo plano; a reconexao de WebSocket ja
  existe para o app em primeiro plano;
- tela do motorista com navegacao, botoes de chegou/iniciar/finalizar e recibo;
- gateway de pagamento real; o fluxo de dinheiro existente e a taxa de
  cancelamento sao regras de piloto, claramente
  marcado como piloto e possui auditoria/idempotencia;
- termos, privacidade, consentimento de localizacao, suporte e canal de
  incidente;
- identidade visual final: nome, package id, icone, splash, textos e screenshots
  de loja sem referencias a `uber_clone`.

Foi criada uma politica de privacidade base em `docs/PRIVACY_POLICY.md` e a
permissao de localizacao em segundo plano foi removida do Android nesta versao,
pois o fluxo implementado usa localizacao em primeiro plano. A URL publica, o
contato juridico e o consentimento final ainda precisam ser revisados antes do
envio para a loja.

Para a revisao Apple, o cadastro permanece disponivel dentro do app e a
exclusao de conta foi implementada em `DELETE /auth/me`, com confirmacao na
area autenticada de cliente e prestador. O E2E tambem confirma a exclusao e a
revogacao do login posterior. O App Review ainda deve receber credenciais de
demonstracao e instrucoes completas no App Store Connect.

O AAB de release foi gerado e assinado localmente em
`app_flutter/build/app/outputs/bundle/release/app-release.aab`. O manifesto
mergeado foi verificado sem a permissao de localizacao em segundo plano. Isso
comprova a preparacao tecnica do pacote, mas nao substitui a validacao no Play
Console, as capturas de tela, a ficha da loja e os testes em dispositivos de
producao.

## Comparacao honesta

O VeloDireto pode ser melhor em uma dimensao local se entregar atendimento
rapido, tarifa transparente, oferta para comercios locais, suporte proximo e
operacao focada em Imperatriz. Isso e uma hipotese de produto a validar, nao um
fato comprovado pelo codigo.

Uber e 99 possuem vantagens atuais em escala, liquidez de motoristas, dados,
pagamentos, confiabilidade, seguranca, cobertura e operacao. Nao e defensavel
afirmar que o VeloDireto ja e melhor nesses pontos sem metricas reais.

## Gate de apresentacao

Antes de uma apresentacao tecnica, executar:

```bash
cd backend
npm run lint
npm run typecheck
npm test

cd ../app_flutter
flutter analyze
flutter test

cd ..
python3 tools/e2e_test.py
```

Para o piloto, adicionar build release assinado, dominio HTTPS, banco isolado,
backup testado, monitoramento, politica de privacidade e roteiro de rollback.
