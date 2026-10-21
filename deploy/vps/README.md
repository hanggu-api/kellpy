# Deploy isolado do backend

Este deploy usa um PostgreSQL dedicado, persistido em volume Docker e isolado na rede privada do Compose. O Compose usa o projeto `flowai-backend`, a rede `flowai-backend-private` e a porta local `3011`, evitando colisão com os projetos existentes na VPS.

Defina `POSTGRES_USER`, `POSTGRES_PASSWORD` e `POSTGRES_DB` em `deploy/vps/.env`. `DATABASE_URL` e `DIRECT_URL` devem apontar para o serviço `db`; use uma senha URL-safe para evitar caracteres que precisem de codificação.

O banco novo começa vazio. Antes de apontar uma instalação existente para este Compose, faça backup e migre os dados necessários.

Push FCM fica desativado até instalar uma conta de serviço Firebase exclusiva do Flowai. Não reutilize credenciais do projeto 101service.

## Deploy na VPS

O diretório ativo `/opt/flowai-backend` mantém o `.env` e os backups de produção.
O código versionado é mantido separadamente em `/opt/flowai-backend-source`,
criado automaticamente pelo script de deploy. Assim, o checkout Git nunca é
misturado aos arquivos locais da instalação ativa. O deploy monta um diretório
temporário a partir do commit remoto escolhido e remove esse diretório ao final.

Para publicar `master`:

```bash
bash tools/deploy_vps.sh
```

Para publicar um diretório de arquivos local sem buscar uma branch Git:

```bash
bash tools/deploy_vps.sh 104.251.211.12 root --local /caminho/do/projeto
```

O modo `--local` envia um pacote temporário do diretório informado, excluindo
`.git`, dependências, saídas de build e arquivos `.env`. O `.env` de produção
em `/opt/flowai-backend/deploy/vps/.env` é preservado; migrations continuam
precedidas por backup validado do PostgreSQL.

Para publicar outra branch remota:

```bash
bash tools/deploy_vps.sh 104.251.211.12 root nome-da-branch
```

O script aceita apenas código já enviado ao remoto; alterações locais sem commit
não são incluídas. Antes de qualquer build, ele verifica que a branch contém os
módulos Connect usados pela produção e aborta se estiver desatualizada. Antes
das migrations, ele valida um backup do PostgreSQL e salva uma cópia protegida
do `.env`. O volume do PostgreSQL permanece após reiniciar ou recriar os
containers; faça backups regulares antes de operações de manutenção.

## Sandbox Stripe isolado

O ambiente sandbox usa uma instalação separada em `/opt/flowai-sandbox`, com o projeto Compose `flowai-sandbox`, banco e volume próprios e API em `127.0.0.1:3012`. Não compartilha banco, variáveis Stripe nem containers com a API ativa.

Na raiz do repositório, execute `bash tools/deploy_vps_sandbox.sh`. O script valida a chave `sk_test_` com a Stripe, solicita a chave pública `pk_test_`, obtém o segredo de webhook pela Stripe CLI e grava as credenciais somente em `/opt/flowai-sandbox/deploy/vps/.env.sandbox`, com permissão restrita. Payouts bancários ficam desativados e o modo de demonstração Connect fica desativado por padrão. Para publicar a apresentação facial e de repasses simulados, execute `STRIPE_CONNECT_DEMO_MODE=true bash tools/deploy_vps_sandbox.sh`; o script só aceita `true` ou `false` e a API também exige uma chave Stripe `sk_test_`.

O domínio `sandbox-api-flowai.101service.com.br` precisa de um registro DNS `A` para o IP da VPS antes da publicação pública. Na VPS, instale o proxy do sandbox e emita o certificado TLS:

```bash
install -m 644 /opt/flowai-sandbox/deploy/vps/nginx-sandbox-api.conf.example \
  /etc/nginx/sites-available/sandbox-api-flowai.101service.com.br
ln -sfn /etc/nginx/sites-available/sandbox-api-flowai.101service.com.br \
  /etc/nginx/sites-enabled/sandbox-api-flowai.101service.com.br
nginx -t
systemctl reload nginx
certbot --nginx --redirect -d sandbox-api-flowai.101service.com.br
```

O app de teste deve usar `https://sandbox-api-flowai.101service.com.br/api/v1` e `wss://sandbox-api-flowai.101service.com.br/ws`. Para um APK remoto, defina `SANDBOX_ALLOW_CLEARTEXT=false`; o padrão continua permitindo HTTP apenas nos builds sandbox locais que usam o túnel SSH. Enquanto DNS/TLS não estiverem prontos, o acesso local deve ser feito pelo túnel SSH documentado em `backend/docs/stripe-sandbox-e2e.md`.

## Nova rota pública

Instale [`nginx-api.conf.example`](nginx-api.conf.example) como configuração do Nginx, substitua `api.seu-dominio.com`, valide e recarregue:

```bash
sudo nginx -t
sudo systemctl reload nginx
```

Depois emita HTTPS com o método de certificados já usado na VPS, por exemplo Certbot. A rota precisa encaminhar `/ws` com `Upgrade` e `Connection` para o WebSocket.

## Atualizar sem tocar nos outros projetos

```bash
cd /opt/flowai-backend
git pull --ff-only
docker compose -f deploy/vps/docker-compose.yml build
docker compose -f deploy/vps/docker-compose.yml run --rm api \
  npx prisma migrate deploy --schema=backend/prisma/schema.prisma
docker compose -f deploy/vps/docker-compose.yml up -d
docker compose -f deploy/vps/docker-compose.yml logs --tail=100 api
```