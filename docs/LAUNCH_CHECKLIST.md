# Checklist de Lançamento do VeloDireto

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
- [x] Descrição do `web/index.html` padronizada para VeloDireto.
- [x] Commit inicial (`f2f1648`) sem segredos: `.env`, `local.properties`,
      keystore e `key.properties` fora do Git (verificado).
- [x] Validações locais: lint, typecheck, testes backend, build backend,
      build do frontend, `flutter analyze`, `flutter test`, APK debug.

## Deploy de sincronizacao executado em 10/09/2026 (VPS 104.251.211.12)

- [x] Backup: `/opt/uber-irismar-backend-backup-20260910-1411.tar.gz` +
      `.env.pre-deploy-20260910-1411` (nao versionados, ficam na VPS).
- [x] Codigo sincronizado via `git bundle` a partir do repo local
      (`dc677fc`), sem `git push` externo e sem tocar no `.env`.
- [x] Migrations: `prisma migrate deploy` sem pendencias (11 aplicadas).
- [x] Rebuild da imagem `uber-irismar-backend-api` — `dist` agora contem
      o modulo Cognito (`awsVerification.js` com 6 referencias).
- [x] Containers `api` e `simulator` recriados na imagem nova, ambos `Up`.
- [x] Health local e publica (`https://opus.101service.com.br/api/v1/health`)
      retornando `{"status":"ok","db":"ok"}`.
- [x] Rollback disponivel: restaurar o tarball de backup + `.env.pre-deploy` +
      `docker compose up -d --build` (procedimento padrao do README).

## Pendente (exige recursos externos / decisão de negócio)

Produção (infra):

- [ ] Banco PostgreSQL exclusivo de produção + `DATABASE_URL`/`DIRECT_URL` reais.
- [ ] Domínio HTTPS + `wss://` para API e painel admin.
- [ ] Bucket Cloudflare R2 privado + API token limitado ao bucket; R2 fornece
      criptografia AES-256 em repouso e TLS em trânsito.
- [ ] Face Liveness AWS: Identity Pool + IAM role mínima para Rekognition/STS.
- [ ] `JWT_SECRET` (>= 32 chars), chaves Google Maps e variáveis de produção.
- [ ] Backup/restore testado, plano de rollback e monitoramento com alertas.
- [ ] Observabilidade: métricas de latência/erros/despacho/WebSocket e cota Maps.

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
