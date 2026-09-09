# Deploy isolado do backend

Este deploy usa um projeto Supabase separado e não cria nem reutiliza banco PostgreSQL local. O Compose usa o nome `uber-irismar-backend`, a rede `uber-irismar-private` e a porta local `3011`, evitando colisão com os projetos existentes na VPS.

## Preparar o Supabase

1. Crie um projeto Supabase exclusivo para este app.
2. Copie a URL PostgreSQL do Pooler/Supavisor para `DATABASE_URL`.
3. Copie a conexão direta do banco para `DIRECT_URL`; ela é usada somente pelas migrations.
4. Não use a senha ou URL de outro projeto.

## Subir na VPS

```bash
mkdir -p /opt/uber-irismar-backend
cd /opt/uber-irismar-backend
git clone SEU_REPOSITORIO .
cp deploy/vps/.env.example deploy/vps/.env
nano deploy/vps/.env

docker compose -f deploy/vps/docker-compose.yml build
docker compose -f deploy/vps/docker-compose.yml run --rm api \
  npx prisma migrate deploy --schema=backend/prisma/schema.prisma
docker compose -f deploy/vps/docker-compose.yml up -d
curl http://127.0.0.1:3011/
```

O `.env` deve existir apenas na VPS e nunca ser commitado.

## Nova rota pública

Instale [`nginx-api.conf.example`](nginx-api.conf.example) como configuração do Nginx, substitua `api.seu-dominio.com`, valide e recarregue:

```bash
sudo nginx -t
sudo systemctl reload nginx
```

Depois emita HTTPS com o método de certificados já usado na VPS, por exemplo Certbot. A rota precisa encaminhar `/ws` com `Upgrade` e `Connection` para o WebSocket.

## Atualizar sem tocar nos outros projetos

```bash
cd /opt/uber-irismar-backend
git pull --ff-only
docker compose -f deploy/vps/docker-compose.yml build
docker compose -f deploy/vps/docker-compose.yml run --rm api \
  npx prisma migrate deploy --schema=backend/prisma/schema.prisma
docker compose -f deploy/vps/docker-compose.yml up -d
docker compose -f deploy/vps/docker-compose.yml logs --tail=100 api
```