# Checklist de Lançamento do Kelpy

Atualizado em 10/09/2026 após o primeiro commit do repositório.

## Concluído nesta rodada

- [x] Refator `rateLimit` com factory de chave e `userRateLimit` por usuário.
- [x] `userRateLimit` aplicado nos routers `services`, `providers`, `users`,
      `verification` e `admin` (fluxo de corrida e áreas sensíveis).
- [x] Testes unitários novos: `rateLimit.test.ts` e `authz.test.ts`
      (6 arquivos de teste, 19 testes, todos verdes).
- [x] CI endurecido: `permissions: contents: read`, lint + build no backend,
      job de build do frontend React e `flutter build apk --debug`.
- [x] `.gitignore` ampliado (`__pycache__`, `*.pyc`, `backend/logs/`, `.cache/`,
      `.cursor/`, `.idea/`, `.vscode/`).
- [x] Descrição do `web/index.html` padronizada para Kelpy.
- [x] Commit inicial (`f2f1648`) sem segredos: `.env`, `local.properties`,
      keystore e `key.properties` fora do Git (verificado).
- [x] Validações locais: lint, typecheck, testes backend, build backend,
      build do frontend, `flutter analyze`, `flutter test`, APK debug.

## Backend Cloudflare

- [x] Health check de produção respondeu `status: ok`.
- [x] Exportação de produção D1 criada e verificada antes de qualquer escrita.
- [ ] Completar a paridade entre contratos de API existentes e rotas Worker.
- [ ] Validar migrações e dependências de dados D1 antes de remover o runtime antigo.
- [ ] Publicar o Worker após testes, lint, typecheck e build; validar fluxos críticos.
- [ ] Testar restauração do backup e plano de rollback.

## Pendente (exige recursos externos / decisão de negócio)

Produção (serviços externos):

- [ ] Face Liveness AWS: Identity Pool + IAM role mínima para Rekognition/STS.
- [ ] Segredos do Worker (JWT, Google Maps, Stripe e Mercado Pago) revisados por ambiente.
- [ ] Backup/restore testado e monitoramento de latência, erros, despacho e WebSocket.

App (lojas):

- [ ] Push notifications (FCM/APNs) para oferta, aceite, chegada e cancelamento.
- [ ] Gateway de pagamento real (hoje somente dinheiro, regra de piloto).
- [ ] GPS em segundo plano para o motorista (decisão LGPD/consentimento).
- [ ] FaceLivenessDetector oficial embutido no Android/iOS (ponte pronta no backend).
- [ ] Onboarding do motorista: documentos, veículo, aprovação administrativa.
- [ ] Identidade de loja: ícone final, splash, screenshots, textos e ficha.
- [ ] Termos de uso + política de privacidade em URL HTTPS pública + contato legal.
- [ ] MFA, recuperação de conta e política de senha mais forte.
- [ ] Canal de suporte/incidente, credenciais demo para App Review e instruções.

Qualidade:

- [ ] Testes de carga (cadastro, busca, despacho, localização, WebSocket).
- [ ] Testes negativos de autorização por endpoint + testes de segurança.
- [ ] Piloto controlado em Imperatriz com métricas (aceite, chegada, margem,
      retenção, NPS, CAC) antes de qualquer divulgação pública.
