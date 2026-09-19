#!/bin/bash
# Script para executar o Places Scraper

cd "$(dirname "$0")"

if [ ! -d "venv" ]; then
    echo "Criando ambiente virtual..."
    python3 -m venv venv
fi

source venv/bin/activate

if [ ! -f ".env" ]; then
    echo "Arquivo .env não encontrado. Copiando de .env.example..."
    cp .env.example .env
    echo "⚠️  Edite o arquivo .env com suas credenciais!"
    exit 1
fi

echo "Iniciando Google Places Grid Scraper..."
python main.py