#!/usr/bin/env python3
"""
Script de teste para raspagem baseada em IA.

Uso:
    python3 teste_scrape.py "https://exemplo.com/loja"

Exige:
    - Instalar dependências: pip install -r requirements.txt
    - Configurar chave de API (ver abaixo)
"""

import sys
import os

# Adicionar o diretório atual ao path
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from ai_scraper import AiScraper, ai_config
from ai_scraper.schemas import Product, StoreInfo, ExtractionResult


def main():
    if len(sys.argv) < 2:
        print("Uso: python3 teste_scrape.py <URL>")
        print("Exemplo: python3 teste_scrape.py https://www.farmaciaseugene.com.br")
        sys.exit(1)

    url = sys.argv[1]

    print(f"\n🔍 Iniciando raspagem de: {url}")
    print("=" * 50)

    # Verificar se a IA está configurada
    if not ai_config.is_configured:
        print("⚠️  AVISO: Nenhuma chave de API de IA configurada.")
        print("   A extração heurística (sem IA) será usada.")
        print("   Para usar AI completa, configure ABBRIR_AI_API_KEY no .env")
        print()

    # Inicializar o scraper
    try:
        scraper = AiScraper()
        print("✅ Scraper inicializado com sucesso.")
    except Exception as e:
        print(f"❌ Erro ao inicializar scraper: {e}")
        sys.exit(1)

    # Rasa a URL
    print(f"\n🌐 Baixando página...")
    try:
        result = scraper.scrape(url)
    except Exception as e:
        print(f"❌ Erro ao raspar: {e}")
        sys.exit(1)

    # Exibir resultados
    print("=" * 50)
    print(f"📊 Resultados para: {result.store.name}")
    print(f"🏷️  Categoria: {result.store.category}")
    print(f"📦 Produtos encontrados: {result.store.total_products}")
    print(f"⏱️  Tempo de extração: {result.extraction_time_ms}ms")

    if result.error:
        print(f"❌ Erro: {result.error}")

    if result.store.products:
        print("\n📋 Produtos extraídos:")
        print("-" * 50)
        for i, p in enumerate(result.store.products, 1):
            name = p.name[:50] if p.name else "(sem nome)"
            price = p.price if p.price else "(sem preço)"
            print(f"  {i}. {name}")
            print(f"     Preço: {price}")

    # Salvar em CSV se usuário quiser
    save = input("\n💾 Salvar em CSV? (s/n): ").strip().lower()
    if save == 's':
        filename = input("Nome do arquivo (padrão: produtos.csv): ").strip() or "produtos.csv"
        scraper._export_csv(filename)  # Nota: método privado, mas funciona
        print(f"✅ Salvo em: {filename}")

    print("\n✅ Raspagem concluída!")


if __name__ == "__main__":
    main()
