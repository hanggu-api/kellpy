# Teste ponta a ponta Stripe Connect em sandbox

O fluxo usa a API do backend e a API da Stripe em modo de teste, com cobranças criadas na conta da plataforma e transferências separadas para a conta Connect do motorista após a corrida. Com chaves `sk_test_`, o onboarding usa Accounts v2 com Recipient e solicita também `merchant.card_payments`, pois a Stripe rejeita `stripe_balance.stripe_transfers` sem essa capability. Para esse onboarding sandbox com Express, a Stripe deve coletar os requisitos hospedados e assumir as perdas da conta conectada; a plataforma permanece responsável pelas taxas. Essa configuração vale para a conta criada em modo de teste e não muda o onboarding live nem a responsabilidade da plataforma pelos pagamentos cobrados diretamente nela. O checkout do app continua criando cobranças de cartão e Pix na plataforma, e não na conta do motorista.

## Preparação segura

1. Use um banco descartável ou exclusivo de teste. Nunca aponte `DATABASE_URL` ou `DIRECT_URL` para produção.
2. Aplique as migrations ao banco de teste com `npx prisma migrate deploy --schema=prisma/schema.prisma`, após confirmar as URLs do banco.
3. Inicie o backend com `STRIPE_SECRET_KEY=sk_test_...`, `STRIPE_PUBLISHABLE_KEY=pk_test_...` e `STRIPE_PIX_ENABLED=true`.
4. Configure `STRIPE_WEBHOOK_SECRET` com um segredo `whsec_...` de teste. O script CLI obtém esse segredo via `stripe listen --print-secret`; o runner assina eventos localmente, sem expor o backend à internet.
5. Configure `STRIPE_CONNECT_DATA_ENCRYPTION_KEY` como uma chave hexadecimal de 64 caracteres (`openssl rand -hex 32`); mantenha a mesma chave sempre que fizer deploy do mesmo banco.
6. Para o sandbox, configure `STRIPE_SANDBOX_CONNECT_BUSINESS_URL`, `STRIPE_SANDBOX_CONNECT_MCC=4121`, `STRIPE_SANDBOX_CONNECT_MONTHLY_ESTIMATED_REVENUE_AMOUNT=500000` e `STRIPE_SANDBOX_CONNECT_MONTHLY_ESTIMATED_REVENUE_CURRENCY=brl`. Isso representa o site público de preview, MCC de táxi/limusine e a estimativa de R$ 5.000/mês (`amount` em centavos). Esses valores são exclusivos do sandbox e não devem ser copiados para produção.
7. Confirme que a conta de teste Stripe aceita Pix e transferências Connect no Brasil.
7. Não é necessário cadastrar endpoint público de webhook para este runner: ele envia eventos de teste assinados diretamente ao backend local.

As cobranças de cartão são criadas na plataforma para que os recursos de avaliação antifraude da Stripe aplicáveis a cartão operem nesse contexto. A Stripe não garante que um pagamento seja legítimo nem assume automaticamente reembolsos, disputas ou perdas da plataforma. A disponibilidade e os controles antifraude de Pix devem ser confirmados separadamente com a Stripe; o Pix não é tratado como se tivesse as mesmas verificações de cartão.

O backend retém a taxa da plataforma configurada e transfere o restante ao motorista após o pagamento e a conclusão da corrida. A tarifa de processamento da Stripe continua incidindo sobre o saldo da plataforma nesse modelo. Ative a transferência Connect em sandbox com `STRIPE_TRANSFERS_ENABLED=true`. A transferência ao saldo Stripe do motorista não é o mesmo que um payout bancário: `STRIPE_PAYOUTS_ENABLED` continua desativado por padrão. Em produção, transferências exigem `STRIPE_LIVE_TRANSFERS_ENABLED=true` e payouts bancários também exigem `STRIPE_LIVE_PAYOUTS_ENABLED=true`.

## Executar localmente com a Stripe CLI

O ambiente local usa o banco dedicado `uber_stripe_sandbox` no container `uber-db`, na porta `5433`. O script reaplica migrations de forma segura, obtém o segredo webhook pela Stripe CLI com a mesma chave de teste, solicita a chave secreta `sk_test_` sem exibi-la quando necessário, grava a configuração privada em `backend/.env.stripe-sandbox.local`, inicia o backend numa porta separada e executa o fluxo:

```sh
stripe login
cd backend
bash scripts/run-stripe-sandbox-e2e.sh
```

Copie a chave `sk_test_` da sandbox desejada em **Stripe Dashboard > Developers > API keys** e cole-a somente no prompt oculto do terminal. O backend e `stripe listen` usam explicitamente essa mesma chave, independentemente da conta selecionada por `stripe login` ou `stripe switch`. Nunca envie a chave pelo chat nem use uma chave `sk_live_`.

O script mantém a configuração e os registros de teste; não apaga o banco. O onboarding Connect coleta os dados na tela nativa do app, incluindo a declaração de exposição política exigida para o indivíduo, e os envia ao backend, que os transmite à Stripe sem redirecionar o motorista. O runner API usa somente um perfil sintético de teste e pausa para confirmar o pagamento Pix. Os originais dos documentos continuam no S3 privado do VeloDireto; após o aceite explícito no app, uma cópia dos documentos de identidade só é enviada à Stripe se ela listar essa verificação como requisito pendente. Ao terminar, o backend sandbox é parado automaticamente.

Se a Stripe exigir `identity.individual.verification.proof_of_liveness`, o app oferece um link Stripe hospedado somente quando esse for o único requisito pendente. O endpoint autenticado `/payments/connect/verification-link` verifica os requisitos atuais antes de criar um link de atualização que coleta apenas requisitos devidos; nenhum link é gerado automaticamente nem para pendências que ainda devem ser resolvidas no app. Depois de concluir a verificação, o motorista volta ao app e atualiza o status da conta.

## Publicar sandbox isolado na VPS

O sandbox da VPS usa o projeto Docker `flowai-sandbox`, o volume PostgreSQL `flowai-sandbox-pgdata` e a porta privada `3012`. Ele não compartilha o banco, as variáveis Stripe nem os containers da API ativa. Payouts bancários ficam explicitamente desativados.

Para publicar, execute a partir da raiz do repositório:

```sh
STRIPE_CONNECT_DEMO_MODE=true bash tools/deploy_vps_sandbox.sh
```

Na primeira publicação, o script solicita as chaves de teste e as grava em `/opt/flowai-sandbox/deploy/vps/.env.sandbox`, com permissão restrita. Nas atualizações seguintes, reutiliza por SSH as chaves e os padrões Connect já guardados sem exibi-los ou pedir que sejam colados. A suíte E2E também lê a chave secreta e o segredo webhook diretamente desse arquivo protegido, sem pedir que sejam colados no terminal. Para uma rotação intencional, defina `STRIPE_SANDBOX_ROTATE_KEYS=true` ao executar o deploy. Não passe chaves como argumentos nem as coloque no chat.

Até o DNS e o TLS do subdomínio sandbox estarem prontos, acesse a API por túnel SSH:

```sh
ssh -N -L 3012:127.0.0.1:3012 root@104.251.211.12
```

Em outro terminal, use `http://127.0.0.1:3012/api/v1` como `STRIPE_SANDBOX_API_URL`. Para apontar o Flutter Web local à VPS sandbox, use `--dart-define=API_BASE_URL=https://sandbox-api-flowai.101service.com.br/api/v1` e `--dart-define=WS_BASE_URL=wss://sandbox-api-flowai.101service.com.br/ws`. Para testar via túnel SSH local, use `http://127.0.0.1:3012/api/v1` e `ws://127.0.0.1:3012/ws`. Em Android físico, mantenha o túnel SSH aberto e execute `adb reverse tcp:3012 tcp:3012` antes de iniciar o app usando os endereços locais.

O deploy mantém `STRIPE_CONNECT_DEMO_MODE=false` por padrão. Para a apresentação, o comando acima habilita `STRIPE_CONNECT_DEMO_MODE=true` somente no sandbox: a tela de recebimentos oferece uma validação facial explicitamente simulada e grava repasses em um histórico separado, sem usar a Stripe nem criar transações financeiras. O modo é recusado se o backend não estiver usando uma chave `sk_test_`.

O acesso público requer um registro DNS `A` de `sandbox-api-flowai.101service.com.br` para `104.251.211.12`; depois instale `deploy/vps/nginx-sandbox-api.conf.example` no Nginx e emita o certificado TLS com Certbot. O domínio de produção não é alterado pelo script sandbox.

Para executar a suíte pela VPS sem expor o serviço publicamente, volte à raiz do repositório e rode:

```sh
bash tools/run-stripe-vps-sandbox-e2e.sh
```

O script pede a chave secreta em modo oculto, abre o túnel SSH apenas durante os testes e o fecha ao terminar. O runner cria a conta Connect com dados sintéticos e pausa somente para confirmar o pagamento Pix de teste.

## Executar o runner

Com o backend rodando e apontado para o banco isolado:

```sh
cd backend
STRIPE_SANDBOX_E2E=true \
STRIPE_SANDBOX_CONFIRM_ISOLATED_ENV=true \
STRIPE_SANDBOX_API_URL=http://127.0.0.1:3001/api/v1 \
STRIPE_SANDBOX_SECRET_KEY=sk_test_... \
STRIPE_SANDBOX_WEBHOOK_SECRET=whsec_... \
npm run test:stripe:sandbox
```

O runner recusa chaves que não começam com `sk_test_`, exige confirmação explícita do ambiente isolado e limita a API a localhost ou hosts `test`, `staging` ou `sandbox`. Ele gera assinaturas locais para eventos Stripe de teste.

## Etapas cobertas

1. Registra um motorista pela API e cria uma conta Connect com dados sintéticos de identidade e banco enviados pelo fluxo nativo de onboarding. O fixture bancário segue o número de teste brasileiro `110-0000` / `0001234` documentado pela Stripe. Se a Stripe listar requisitos restantes para o motorista, o runner encerra logo e informa a lista, em vez de aguardar até o timeout.
2. Confirma os requisitos Stripe e a capability de transferência. Se a Stripe exigir prova de vida, o motorista deve abrir o link de verificação pela tela de recebimentos do app; requisitos adicionais continuam sendo resolvidos no formulário nativo.
3. Registra o passageiro, confirma um SetupIntent e salva um cartão de teste.
4. Cria e conclui uma corrida com cartão, valida a pré-autorização e a captura criadas na plataforma e confirma a transferência pós-corrida ao motorista, descontada a taxa configurada da plataforma.
5. Cria e conclui outra corrida, gera o checkout Pix na plataforma e pausa para o pagamento pela conta compradora de teste.
6. Confirma o Pix e valida a transferência separada ao motorista.

O runner verifica a transferência para a conta Connect, não um payout bancário. Payout bancário permanece desativado por padrão. As contas e corridas de sandbox não são removidas automaticamente. A suíte unitária roda com `npm test`; o fluxo Stripe real é opt-in e não roda no CI por padrão.
