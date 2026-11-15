#!/usr/bin/env bash
# Deploy script para VPS (104.251.211.12)
# Uso:
#   bash tools/deploy_vps.sh                      # Deploy da branch master
#   bash tools/deploy_vps.sh 104.251.211.12 root  # Deploy com hostname
#   bash tools/deploy_vps.sh 104.251.211.12 root develop  # Deploy de branch específica
#   bash tools/deploy_vps.sh 104.251.211.12 root --local /caminho [--skip-migrations]
#     Deploy local; use --skip-migrations somente quando não houver mudança de schema.

set -euo pipefail

VPS_HOST="${1:-104.251.211.12}"
VPS_USER="${2:-root}"
if (($# >= 2)); then
  shift 2
else
  shift "$#"
fi

DEPLOY_BRANCH="master"
LOCAL_PATH=""
SKIP_MIGRATIONS=false

while (($#)); do
  case "$1" in
    --local)
      LOCAL_PATH="${2:?"Digite o caminho local do projeto"}"
      shift 2
      ;;
    --skip-migrations)
      SKIP_MIGRATIONS=true
      shift
      ;;
    *)
      if [[ "$DEPLOY_BRANCH" != "master" ]]; then
        echo "❌ Argumento não reconhecido: $1"
        exit 1
      fi
      DEPLOY_BRANCH="$1"
      shift
      ;;
  esac
done

echo "🚀 Deploy para $VPS_USER@$VPS_HOST ($DEPLOY_BRANCH)"

# Verificar dependências
command -v ssh >/dev/null || { echo "❌ SSH não encontrado"; exit 1; }
command -v docker >/dev/null || { echo "❌ Docker não encontrado"; exit 1; }
command -v rsync >/dev/null || { echo "❌ rsync não encontrado"; exit 1; }

# 1. Verificar conexão SSH
echo "📡 Verificando conexão SSH..."
ssh -i /home/irismar/.ssh/vps_101service -o BatchMode=yes -o ConnectTimeout=10 \
  "$VPS_USER@$VPS_HOST" 'echo "SSH OK"' || {
  echo "❌ Falha na conexão SSH. Verifique:"
  echo "   - O key ~/.ssh/vps_101service.pub está no ~/.ssh/authorized_keys do VPS"
  echo "   - Ou configure o key no painel de acesso do VPS"
  exit 1
}

# 2. Git operations (se não for modo --local)
if [[ -z "$LOCAL_PATH" ]]; then
  echo "📦 Clonando/actualizando código..."
  ssh "$VPS_USER@$VPS_HOST" "git clone --depth 1 https://github.com/hanggu-api/velodireto-monorepo.git /opt/flowai-backend-source 2>/dev/null || true"
  ssh "$VPS_USER@$VPS_HOST" "cd /opt/flowai-backend-source && git fetch origin $DEPLOY_BRANCH && git reset --hard origin/$DEPLOY_BRANCH" || {
    echo "❌ Erro ao atualizar código do repo"
    exit 1
  }
  DEPLOY_DIR="/opt/flowai-backend-source"
else
  echo "📦 Usando caminho local: $LOCAL_PATH"
  DEPLOY_DIR="/opt/flowai-backend"
fi

# 3. Enviar código para o VPS
echo "📤 Enviando código para $VPS_HOST..."
if [[ -n "$LOCAL_PATH" ]]; then
  rsync -avz --exclude='.git' --exclude='node_modules' --exclude='dist' --exclude='*.env' \
    --exclude='__pycache__' --exclude='.next' --exclude='build' \
    "$LOCAL_PATH/" "$VPS_USER@$VPS_HOST:/opt/flowai-backend/" || {
    echo "❌ Erro no rsync"
    exit 1
  }
  echo "✅ Código enviado"
fi

# 4. Build Docker
echo "🔨 Buildando Docker images..."
ssh "$VPS_USER@$VPS_HOST" "cd $DEPLOY_DIR && docker compose -f deploy/vps/docker-compose.yml build" || {
  echo "❌ Erro no build Docker"
  exit 1
}

# 5. Prisma migrations (após backup do banco)
echo "🗄️ Preparando banco de dados..."
if [[ "$SKIP_MIGRATIONS" == "true" ]]; then
  echo "⏭️ Migrations ignoradas (--skip-migrations)"
else
  ssh "$VPS_USER@$VPS_HOST" "cd $DEPLOY_DIR && docker compose -f deploy/vps/docker-compose.yml run --rm api npx prisma migrate deploy --schema=backend/prisma/schema.prisma" || {
    echo "❌ Erro nas migrations"
    exit 1
  }
fi

# 6. Restart containers
echo "🔄 Reiniciando containers..."
ssh "$VPS_USER@$VPS_HOST" "cd $DEPLOY_DIR && docker compose -f deploy/vps/docker-compose.yml up -d --remove-orphans" || {
  echo "❌ Erro ao reiniciar containers"
  exit 1
}

# 7. Verificar health
echo "🩺 Verificando health..."
sleep 5
ssh "$VPS_USER@$VPS_HOST" "cd $DEPLOY_DIR && docker compose -f deploy/vps/docker-compose.yml ps"

echo ""
echo "✅ Deploy concluído!"
echo "🌐 API: http://104.251.211.12:3011"
echo "📋 Ver logs: docker compose -f deploy/vps/docker-compose.yml logs -f api"
