#!/usr/bin/env bash
set -euo pipefail

read -r -s -p 'Cole o token PagBank do AMBIENTE DE TESTE (entrada oculta): ' PAGBANK_TOKEN
printf '\n'
if [[ -z "$PAGBANK_TOKEN" ]]; then
  echo 'Token vazio; nenhuma alteração foi feita.'
  exit 1
fi

REMOTE_PYTHON=$(cat <<'PY'
import os
import shutil
import stat
import sys
import tempfile
import time
from pathlib import Path

path = Path('/opt/flowai-backend/deploy/vps/.env')
token = sys.stdin.readline().rstrip('\r\n')
if not token:
    raise SystemExit('Token vazio; nenhuma alteração foi feita.')
if not path.is_file():
    raise SystemExit('Arquivo .env não encontrado; nenhuma alteração foi feita.')

lines = path.read_text().splitlines(keepends=True)
updates = {
    'PAGBANK_PLATFORM_ACCESS_TOKEN': token,
    'PAGBANK_SANDBOX_MODE': 'true',
    'PAGBANK_PAYMENTS_ENABLED': 'false',
}
for key, value in updates.items():
    matches = [i for i, line in enumerate(lines) if line.split('=', 1)[0].strip() == key]
    if len(matches) > 1:
        raise SystemExit(f'{key} duplicado no .env; nenhuma alteração foi feita.')
    replacement = f'{key}={value}\n'
    if matches:
        lines[matches[0]] = replacement
    else:
        if lines and not lines[-1].endswith(('\n', '\r')):
            lines[-1] += '\n'
        lines.append(replacement)

backup = path.with_name(f'.env.backup-pagbank-{time.strftime("%Y%m%d-%H%M%S")}')
shutil.copy2(path, backup)
os.chmod(backup, 0o600)
fd, temporary_path = tempfile.mkstemp(prefix='.env.pagbank-', dir=path.parent)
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

print(f'Token de sandbox armazenado sem exibição. Backup: {backup}')
PY
)

printf '%s\n' "$PAGBANK_TOKEN" |
  ssh -o BatchMode=yes -o ConnectTimeout=15 root@104.251.211.12 \
    "python3 -c $(printf '%q' "$REMOTE_PYTHON")"
unset PAGBANK_TOKEN REMOTE_PYTHON

ssh -o BatchMode=yes -o ConnectTimeout=15 root@104.251.211.12 \
  'cd /opt/flowai-backend &&
   docker compose -f deploy/vps/docker-compose.yml restart api &&
   for i in $(seq 1 30); do
     if curl -sf http://127.0.0.1:3011/ >/dev/null; then
       echo "API saudável após reinício."
       exit 0
     fi
     sleep 2
   done
   docker compose -f deploy/vps/docker-compose.yml logs --tail=50 api
   exit 1'
