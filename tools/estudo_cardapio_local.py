#!/usr/bin/env python3
"""
Estudo: Extração de listagem de restaurantes em Imperatriz-MA via Playwright.
Foco: Entender o carregamento dinâmico (scroll) e bloqueios de segurança (Cloudflare).
"""
import argparse
import json
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright


def verificar_ambiente() -> bool:
    """Verifica arquivos locais; não inicia navegador nem acessa a rede."""
    with sync_playwright() as p:
        executable = Path(p.chromium.executable_path)
    available = executable.is_file()
    print(json.dumps({
        "python": sys.executable,
        "chromium_expected": str(executable),
        "chromium_exists": available,
        "browser_started": False,
        "network_accessed": False,
    }, indent=2, ensure_ascii=False))
    if not available:
        print("Chromium esperado não encontrado. Execução interrompida antes da coleta.",
              file=sys.stderr)
    return available

def extrair_listagem_ifood(url: str):
    print(f"🌐 Iniciando acesso à listagem do iFood: {url}")
    
    with sync_playwright() as p:
        # Navegador visível para você acompanhar o estudo
        browser = p.chromium.launch(headless=False)
        context = browser.new_context(
            user_agent="Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36",
            viewport={"width": 1920, "height": 1080}
        )
        page = context.new_page()

        try:
            print("⏳ Acessando a página e aguardando carregamento inicial...")
            page.goto(url, wait_until="domcontentloaded", timeout=30000)

            print("⏳ Aguardando 10s para passar por verificações de segurança (ex: Cloudflare)...")
            page.wait_for_timeout(10000)

            # Verificação de Bloqueio (Muito comum no iFood)
            page_content = page.content()
            if "Just a moment..." in page_content or "Attention Required!" in page_content or "Verificando" in page_content:
                print("\n⚠️  BLOQUEIO DETECTADO: O site ativou a proteção contra robôs.")
                print("   Observe a tela do navegador: você provavelmente verá uma tela de verificação.")
                print("   Isso é uma lição valiosa: sites de produção bloqueiam acessos automatizados simples.")
                return

            titulo_pagina = page.title()
            print(f"📄 Título da página capturado: {titulo_pagina}")

            restaurantes = set() # Usamos set() para não salvar nomes duplicados

            print("🔍 Coletando nomes visíveis na tela inicial...")
            for tag in ["h2", "h3", "h4"]:
                for el in page.locator(tag).all():
                    try:
                        texto = el.inner_text(timeout=2000).strip()
                        if 4 < len(texto) < 80:
                            restaurantes.add(texto)
                    except:
                        pass

            print("🖱️  Rolando a página para carregar mais restaurantes (scroll)...")
            page.mouse.wheel(0, 1500)
            page.wait_for_timeout(3000) # Espera a nova leva de restaurantes carregar
            
            print("🔍 Coletando nomes após o scroll...")
            for tag in ["h2", "h3", "h4"]:
                for el in page.locator(tag).all():
                    try:
                        texto = el.inner_text(timeout=2000).strip()
                        if 4 < len(texto) < 80:
                            restaurantes.add(texto)
                    except:
                        pass

            resultado = {
                "url_alvo": url,
                "total_encontrado": len(restaurantes),
                "restaurantes": list(restaurantes)
            }

            print("\n✅ Extração concluída!")
            print(json.dumps(resultado, indent=2, ensure_ascii=False))

            with open("ifood_listagem_imperatriz.json", "w", encoding="utf-8") as f:
                json.dump(resultado, f, indent=2, ensure_ascii=False)
            print(f"💾 Dados salvos em: /home/irismar/uber/ifood_listagem_imperatriz.json")

        except Exception as e:
            print(f"\n❌ Erro durante a extração: {e}")
        finally:
            page.wait_for_timeout(3000) # Deixa aberto 3s para você ver
            browser.close()

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Diagnóstico local do ambiente Playwright.")
    parser.add_argument("--dry-run", action="store_true",
                        help="Verifica o ambiente sem abrir navegador ou acessar a rede.")
    args = parser.parse_args()
    available = verificar_ambiente()
    if args.dry_run:
        sys.exit(0 if available else 2)
    if not available:
        sys.exit(2)
    # A URL exata que você forneceu
    url_alvo = "https://www.ifood.com.br/delivery/imperatriz-ma/"
    extrair_listagem_ifood(url_alvo)