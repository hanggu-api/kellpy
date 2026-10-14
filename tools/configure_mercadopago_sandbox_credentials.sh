#!/usr/bin/env bash
set -euo pipefail

read -r -s -p 'Cole a Public Key de teste da nova aplicação (entrada oculta): ' MERCADOPAGO_PUBLIC_KEY
printf '\n'
read -r -s -p 'Cole o Access Token de teste da aplicação (entrada oculta): ' MERCADOPAGO_ACCESS_TOKEN
printf '\n'
read -r -p 'Cole o Client ID da nova aplicação: ' MERCADOPAGO_CLIENT_ID
read -r -s -p 'Cole o Client Secret da nova aplicação (entrada oculta): ' MERCADOPAGO_CLIENT_SECRET
printf '\n'

if [[ -z "$MERCADOPAGO_PUBLIC_KEY" ||
  -z "$MERCADOPAGO_ACCESS_TOKEN" ||
  -z "$MERCADOPAGO_CLIENT_ID" ||
  -z "$MERCADOPAGO_CLIENT_SECRET" ]]; then
  echo 'Credencial vazia; nenhuma alteração foi feita.'
  unset MERCADOPAGO_PUBLIC_KEY MERCADOPAGO_ACCESS_TOKEN
  unset MERCADOPAGO_CLIENT_ID MERCADOPAGO_CLIENT_SECRET
  exit 1
fi

REMOTE_PYTHON=$(cat <<'PY'
import json
import os
import shutil
import stat
import sys
import tempfile
import time
import urllib.error
import urllib.request
from pathlib import Path

path = Path('/opt/flowai-backend/deploy/vps/.env')
public_key, access_token, client_id, client_secret = sys.stdin.read().splitlines()
if not public_key or not access_token or not client_id or not client_secret:
    raise SystemExit('Credencial vazia; nenhuma alteração foi feita.')
if not path.is_file():
    raise SystemExit('Arquivo .env não encontrado; nenhuma alteração foi feita.')

is_static_test_credential = access_token.startswith('TEST-')
if not is_static_test_credential:
    request = urllib.request.Request(
        'https://api.mercadopago.com/users/me',
        headers={'Authorization': f'Bearer {access_token}'},
    )
    try:
        with urllib.request.urlopen(request, timeout=15) as response:
            identity = json.load(response)
    except urllib.error.HTTPError as error:
        raise SystemExit(
            f'Não foi possível validar o Access Token (HTTP {error.code}); '
            'nenhuma alteração foi feita.'
        ) from None
    except (urllib.error.URLError, TimeoutError, json.JSONDecodeError):
        raise SystemExit(
            'Não foi possível validar o Access Token; nenhuma alteração foi feita.'
        ) from None

    tags = identity.get('tags') if isinstance(identity, dict) else None
    if not isinstance(tags, list) or 'test_user' not in tags:
        raise SystemExit(
            'O Access Token não pertence a uma conta de teste do Mercado Pago; '
            'nenhuma alteração foi feita. Use o Access Token em '
            'Testes > Credenciais de teste da aplicação.'
        )

lines = path.read_text().splitlines(keepends=True)
updates = {
    'MERCADOPAGO_PLATFORM_PUBLIC_KEY': public_key,
    'MERCADOPAGO_PLATFORM_ACCESS_TOKEN': access_token,
    'MERCADOPAGO_CLIENT_ID': client_id,
    'MERCADOPAGO_CLIENT_SECRET': client_secret,
    'MERCADOPAGO_SANDBOX_MODE': 'true',
}
for key, value in updates.items():
    matches = [
        i for i, line in enumerate(lines)
        if line.split('=', 1)[0].strip() == key
    ]
    replacement = f'{key}={value}\n'
    if matches:
        lines[matches[0]] = replacement
        for duplicate in reversed(matches[1:]):
            del lines[duplicate]
    else:
        if lines and not lines[-1].endswith(('\n', '\r')):
            lines[-1] += '\n'
        lines.append(replacement)

backup = path.with_name(
    f'.env.backup-mercadopago-{time.strftime("%Y%m%d-%H%M%S")}'
)
shutil.copy2(path, backup)
os.chmod(backup, 0o600)
fd, temporary_path = tempfile.mkstemp(prefix='.env.mercadopago-', dir=path.parent)
try:
    with os.fdopen(fd, 'w') as output:
        output.writelines(lines)
        output.flush()
        os.fsync(output.fileno())
    os.chmod(temporary_path, stat.S_IMODE(path.stat().st_mode))
    os.replace(temporary_path, path)
finally:
    if os.path.exists(temporary_path):
        os.unlink(temporary_path)

print(f'Credenciais gravadas sem exibição. Backup protegido: {backup}')
PY
)

printf '%s\n%s\n%s\n%s\n' \
  "$MERCADOPAGO_PUBLIC_KEY" \
  "$MERCADOPAGO_ACCESS_TOKEN" \
  "$MERCADOPAGO_CLIENT_ID" \
  "$MERCADOPAGO_CLIENT_SECRET" |
  ssh -o BatchMode=yes -o ConnectTimeout=15 root@104.251.211.12 \
    "python3 -c $(printf '%q' "$REMOTE_PYTHON")"
unset MERCADOPAGO_PUBLIC_KEY MERCADOPAGO_ACCESS_TOKEN
unset MERCADOPAGO_CLIENT_ID MERCADOPAGO_CLIENT_SECRET REMOTE_PYTHON

ssh -o BatchMode=yes -o ConnectTimeout=15 root@104.251.211.12 \
  'cd /opt/flowai-backend &&
   docker compose -f deploy/vps/docker-compose.yml up -d --force-recreate api &&
   for i in $(seq 1 30); do
     if curl -sf http://127.0.0.1:3011/ >/dev/null; then
       docker compose -f deploy/vps/docker-compose.yml exec -T api node -e '\''
         const configured = Boolean(
           process.env.MERCADOPAGO_PLATFORM_PUBLIC_KEY &&
           process.env.MERCADOPAGO_PLATFORM_ACCESS_TOKEN &&
           process.env.MERCADOPAGO_CLIENT_ID &&
           process.env.MERCADOPAGO_CLIENT_SECRET &&
           process.env.MERCADOPAGO_SANDBOX_MODE === "true"
         );
         console.log(configured
           ? "API saudável; credenciais Mercado Pago da nova aplicação carregadas em sandbox."
           : "API saudável, mas faltam credenciais da nova aplicação ou o modo sandbox.");
         process.exit(configured ? 0 : 1);
       '\'' &&
       exit 0
     fi
     sleep 2
   done
   echo "A API não ficou saudável após a atualização; as credenciais foram gravadas e o backup foi preservado."
   exit 1'
