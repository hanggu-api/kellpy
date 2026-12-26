#!/bin/bash
# Wrapper para upload R2 sem carregar .profile problemático
cd /home/irismar/uber/backend
export HOME=/home/irismar
export PATH="/usr/local/bin:/usr/bin:/bin:/home/irismar/.npm-global/bin"
export WRANGLER_DISABLE_UPDATE_CHECK=1
.r2venv/bin/python tools/upload_r2.py 2>&1 | tail -20
