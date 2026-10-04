# Deploy isolado do backend

Este deploy usa um PostgreSQL dedicado, persistido em volume Docker e isolado na rede privada do Compose. O Compose usa o projeto `flowai-backend`, a rede `flowai-backend-private` e a porta local `3011`, evitando colisão com os projetos existentes na VPS.

Defina `POSTGRES_USER`, `POSTGRES_PASSWORD` e `POSTGRES_DB` em `deploy/vps/.env`. `DATABASE_URL` e `DIRECT_URL` devem apontar para o serviço `db`; use uma senha URL-safe para evitar caracteres que precisem de codificação.

O banco novo começa vazio. Antes de apontar uma instalação existente para este Compose, faça backup e migre os dados necessários.

Push FCM fica desativado até instalar uma conta de serviço Firebase exclusiva do Flowai. Não reutilize credenciais do projeto 101service.

## Subir na VPS

```bash
mkdir -p /opt/flowai-backend
cd /opt/flowai-backend
git clone SEU_REPOSITORIO .
cp deploy/vps/.env.example deploy/vps/.env
nano deploy/vps/.env

docker compose -f deploy/vps/docker-compose.yml build
docker compose -f deploy/vps/docker-compose.yml run --rm api \
  npx prisma migrate deploy --schema=backend/prisma/schema.prisma
docker compose -f deploy/vps/docker-compose.yml up -d
curl http://127.0.0.1:3011/
```

O `.env` deve existir apenas na VPS e nunca ser commitado. O volume do PostgreSQL permanece após reiniciar ou recriar os containers; faça backup regular antes de operações de manutenção.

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