"""
Universal Web Scraper - Interface Gráfica (GUI)

Versão inicial: apenas a interface visual.
Funcionalidade de raspagem será adicionada em etapas.

Uso:
    python universal_scraper.py
"""

import tkinter as tk
from tkinter import ttk, scrolledtext, messagebox
import urllib.request
import urllib.error
import requests
from bs4 import BeautifulSoup
from urllib.parse import urljoin


import time


# Importa o scraper de IA se disponível
try:
    from ai_scraper import AiScraper, Product, StoreInfo, ExtractionResult
except ImportError:
    # Se o módulo não estiver disponível, usa stubs
    class AiScraper:
        pass
    class Product:
        def __init__(self, **kwargs):
            self.__dict__.update(kwargs)
    class StoreInfo:
        def __init__(self, **kwargs):
            self.__dict__.update(kwargs)
    class ExtractionResult:
        def __init__(self, **kwargs):
            self.__dict__.update(kwargs)


class UniversalScraperApp:
    """Interface gráfica principal do raspador universal."""

    def __init__(self, root: tk.Tk) -> None:
        self.root = root
        self.root.title("Universal Web Scraper")
        self.root.geometry("1000x650")
        self.root.minsize(800, 550)
        self.root.configure(padx=10, pady=10, bg="#0f172a")

        # Estado da raspagem
        self._last_url = ""
        self.soup = None

        # Cores da interface (tema escuro)
        self.BG = "#0f172a"
        self.SURFACE = "#1e293b"
        self.BUTTON = "#2563eb"
        self.BUTTON_HOVER = "#1d4ed8"
        self.ACCENT = "#22c55e"
        self.TEXT = "#e2e8f0"
        self.MUTED = "#94a3b8"

        self._build_ui()

    # ------------------------------------------------------------------ UI
    def _build_ui(self) -> None:
        # Cabeçalho: título + estado do site em navegação
        self._build_header()

        # Barra de estado da navegação
        self._build_url_bar()

        # Área principal: input + botão
        self._build_controls()

        # Área de resultados
        self._build_console()

    def _build_header(self) -> None:
        header = tk.Frame(self.root, bg=self.BG)
        header.pack(fill="x", pady=(0, 8))

        title_lbl = tk.Label(
            header,
            text="Universal Web Scraper",
            font=("Segoe UI", 18, "bold"),
            fg=self.ACCENT,
            bg=self.BG,
        )
        title_lbl.pack(side="left")

        subtitle_lbl = tk.Label(
            header,
            text="Raspador universal com interface gráfica",
            font=("Segoe UI", 10),
            fg=self.MUTED,
            bg=self.BG,
        )
        subtitle_lbl.pack(side="left", padx=12)

        version_lbl = tk.Label(
            header,
            text="v0.2 (paginação + exportação CSV)",
            font=("Segoe UI", 9),
            fg=self.MUTED,
            bg=self.BG,
        )
        version_lbl.pack(side="right")

    def _build_url_bar(self) -> None:
        """Barra parecida com um navegador: mostra o site em navegação."""
        bar = tk.Frame(self.root, bg=self.SURFACE, highlightbackground="#334155",
                       highlightthickness=1)
        bar.pack(fill="x", pady=(0, 10))

        icon_lbl = tk.Label(bar, text="🔗", font=("Segoe UI", 20), bg=self.SURFACE)
        icon_lbl.pack(side="left", padx=10, pady=8)

        self.url_display_lbl = tk.Label(
            bar,
            text="Nenhum site carregado",
            font=("Segoe UI", 12, "bold"),
            fg=self.TEXT,
            bg=self.SURFACE,
        )
        self.url_display_lbl.pack(side="left", fill="x", expand=True, padx=8)

        self.status_lbl = tk.Label(
            bar,
            text="Estado: aguardando",
            font=("Segoe UI", 10),
            fg=self.MUTED,
            bg=self.SURFACE,
        )
        self.status_lbl.pack(side="right", padx=8, pady=8)

    def _build_controls(self) -> None:
        controls = tk.Frame(self.root, bg=self.SURFACE)
        controls.pack(fill="x", expand=True)

        # Campo de URL
        url_frame = tk.Frame(controls, bg=self.SURFACE)
        url_frame.pack(fill="x", pady=(0, 12))

        tk.Label(
            url_frame,
            text="URL ou site a raspar:",
            font=("Segoe UI", 11),
            fg=self.TEXT,
            bg=self.SURFACE,
        ).pack(side="left", padx=(0, 8))

        self.url_entry = tk.Entry(
            url_frame,
            font=("Consolas", 11),
            relief="solid",
            highlightbackground="#334155",
            highlightthickness=1,
            fg=self.TEXT,
            bg=self.SURFACE,
        )
        self.url_entry.pack(side="left", fill="x", expand=True, ipady=6)
        self.url_entry.insert(0, "https://exemplo.com")
        self.url_entry.bind("<Return>", self._on_scrape)

        # Botão raspar
        scrape_btn = tk.Button(
            url_frame,
            text="Raspar",
            font=("Segoe UI", 11, "bold"),
            fg="white",
            bg=self.BUTTON,
            activebackground=self.BUTTON_HOVER,
            relief="flat",
            padx=18,
            pady=6,
            cursor="hand2",
        )
        scrape_btn.pack(side="right", padx=8)
        scrape_btn.bind("<Enter>", lambda e: scrape_btn.configure(bg=self.BUTTON_HOVER))
        scrape_btn.bind("<Leave>", lambda e: scrape_btn.configure(bg=self.BUTTON))
        scrape_btn.configure(command=self._on_scrape)

        # Botão paginado
        self.paginated_btn = tk.Button(
            url_frame,
            text="Raspar + Páginas",
            font=("Segoe UI", 10),
            fg="white",
            bg=self.BUTTON,
            activebackground=self.BUTTON_HOVER,
            relief="flat",
            padx=16,
            pady=6,
            cursor="hand2",
            state="disabled",
        )
        self.paginated_btn.pack(side="right", padx=4)
        self.paginated_btn.bind("<Enter>", lambda e: self.paginated_btn.configure(bg=self.BUTTON_HOVER))
        self.paginated_btn.bind("<Leave>", lambda e: self.paginated_btn.configure(bg=self.BUTTON))
        self.paginated_btn.configure(command=self._on_scrape_paginated)

        # Botão raspar com IA
        self.ai_btn = tk.Button(
            url_frame,
            text="Raspar com IA",
            font=("Segoe UI", 10),
            fg="white",
            bg="#6366f1",
            activebackground="#4f46e5",
            relief="flat",
            padx=16,
            pady=6,
            cursor="hand2",
            state="disabled",
        )
        self.ai_btn.pack(side="right", padx=4)
        self.ai_btn.bind("<Enter>", lambda e: self.ai_btn.configure(bg="#4f46e5"))
        self.ai_btn.bind("<Leave>", lambda e: self.ai_btn.configure(bg="#6366f1"))
        self.ai_btn.configure(command=self._on_scrape_ai)


    def _build_console(self) -> None:
        console = tk.Frame(self.root, bg=self.SURFACE)
        console.pack(fill="both", expand=True, pady=(0, 8))

        header = tk.Frame(console, bg=self.SURFACE)
        header.pack(fill="x")

        tk.Label(
            header,
            text="Saída / Console",
            font=("Segoe UI", 10, "bold"),
            fg=self.ACCENT,
            bg=self.SURFACE,
        ).pack(side="left")

        self.clear_btn = tk.Button(
            header,
            text="Limpar",
            font=("Segoe UI", 9),
            fg="#e2e8f0",
            bg="#334155",
            relief="flat",
            padx=8,
            pady=2,
            cursor="hand2",
        )
        self.clear_btn.pack(side="right")
        self.clear_btn.bind("<Enter>", lambda e: self.clear_btn.configure(bg="#475569"))
        self.clear_btn.bind("<Leave>", lambda e: self.clear_btn.configure(bg="#334155"))
        self.clear_btn.configure(command=self._clear_console)

        # Botão exportar CSV
        self.export_btn = tk.Button(
            header,
            text="Exportar CSV",
            font=("Segoe UI", 9),
            fg="white",
            bg="#059669",
            activebackground="#047857",
            relief="flat",
            padx=10,
            pady=2,
            cursor="hand2",
        )
        self.export_btn.pack(side="right", padx=4)
        self.export_btn.bind("<Enter>", lambda e: self.export_btn.configure(bg="#047857"))
        self.export_btn.bind("<Leave>", lambda e: self.export_btn.configure(bg="#059669"))
        self.export_btn.configure(command=self._export_csv)

        # ====== Área de produtos ======
        results_header = tk.Frame(console, bg=self.SURFACE)
        results_header.pack(fill="x", pady=(8, 4))

        tk.Label(
            results_header,
            text="Produtos encontrados",
            font=("Segoe UI", 10, "bold"),
            fg=self.ACCENT,
            bg=self.SURFACE,
        ).pack(side="left")

        self.result_count_lbl = tk.Label(
            results_header,
            text="0 produtos",
            font=("Segoe UI", 10),
            fg=self.MUTED,
            bg=self.SURFACE,
        )
        self.result_count_lbl.pack(side="right")

        # Treeview das colunas Produto / Preço / Link
        columns = ("produto", "preco", "link")
        self.tree = ttk.Treeview(
            console,
            columns=columns,
            show="headings",
            height=12,
            selectmode="browse",
        )
        self.tree.heading("produto", text="Produto")
        self.tree.heading("preco", text="Preço")
        self.tree.heading("link", text="Link")
        self.tree.column("produto", width=320, anchor="w")
        self.tree.column("preco", width=140, anchor="e")
        self.tree.column("link", width=260, anchor="left")

        scrollbar = ttk.Scrollbar(
            console, orient="vertical", command=self.tree.yview
        )
        self.tree.configure(yscrollcommand=scrollbar.set)

        self.tree.pack(side="left", fill="both", expand=True)
        scrollbar.pack(side="right", fill="y")

        self.tree.tag_configure("even", background="#1e293b")
        self.tree.tag_configure("odd", background="#0f172a")

        # Etiqueta de rodapé da tabela
        footer = tk.Frame(console, bg=self.SURFACE)
        footer.pack(fill="x", pady=(4, 0))
        tk.Label(
            footer,
            text="Clique em um produto para ver detalhes",
            font=("Segoe UI", 8),
            fg=self.MUTED,
            bg=self.SURFACE,
        ).pack(side="left", padx=8)

        self.console.pack(fill="both", expand=True, pady=(0, 4))
    # ------------------------------------------------------------- Ações
    def _on_scrape(self, event: tk.Event | None = None) -> None:
        url = self.url_entry.get().strip()
        if not url:
            messagebox.showwarning("Aviso", "Digite uma URL para raspar.")
            return

        # Garante http/https
        if not url.startswith(("http://", "https://")):
            url = "https://" + url

        self._set_url_display(url)
        self._set_status("Iniciando raspagem...")
        self._append_console(f"→ Raspagem iniciada: {url}\n", "info")

        # Aqui entra a lógica de raspagem (a ser implementada)
        try:
            self._scrape_url(url)
        except Exception as exc:
            self._append_console(f"❌ Erro: {exc}\n", "error")
            messagebox.showerror("Erro", f"Falha na raspagem: {exc}")

    def _on_scrape_paginated(self, event: tk.Event | None = None) -> None:
        """Raspar em várias páginas com atraso entre elas."""
        url = self.url_entry.get().strip()
        if not url:
            messagebox.showwarning("Aviso", "Digite uma URL para raspar.")
            return

        if not url.startswith(("http://", "https://")):
            url = "https://" + url

        # Pede quantas páginas raspar
        result = messagebox.askinteger(
            "Páginas",
            "Quantas páginas você deseja raspar? (Mínimo 1)",
            initialvalue=1,
            minvalue=1,
            maxvalue=50,
        )
        if result is None:
            return
        max_pages = result

        # Pede delay em segundos entre páginas
        delay = messagebox.askfloat(
            "Atraso",
            "Atraso (segundos) entre cada página? (0 = sem espera)",
            initialvalue=0.5,
            minvalue=0,
        )
        if delay is None:
            return

        self._set_url_display(url)
        self._set_status("Iniciando raspagem (várias páginas)...")
        self._append_console(f"→ Raspagem iniciada: {url}\n", "info")
        self._append_console(f"→ Páginas: {max_pages} | Atraso: {delay}s\n", "info")

        try:
            self._scrape_url_paginated(url, max_pages=max_pages, delay=delay)
        except Exception as exc:
            self._append_console(f"❌ Erro: {exc}\n", "error")
            messagebox.showerror("Erro", f"Falha na raspagem: {exc}")

    def _on_scrape_ai(self, event: tk.Event | None = None) -> None:
        """Raspar com IA baseada em LLM."""
        url = self.url_entry.get().strip()
        if not url:
            messagebox.showwarning("Aviso", "Digite uma URL para raspar.")
            return

        if not url.startswith(("http://", "https://")):
            url = "https://" + url

        # Verificar se a IA está configurada
        from ai_scraper.config import ai_config
        if not ai_config.is_configured:
            result = messagebox.askyesno(
                "Configuração de IA",
                "Nenhuma chave de API de IA configurada.""" + """
""" + """
""" + """Deseja configurar agora?""" + """
""" + """(Basta colar a chave API no campo abaixo)""",
            )
            if not result:
                return

            config = AiConfig()
            config.api_key = messagebox.askstring(
                "Chave de API",
                "Cole a chave da API de IA (ex.: OpenAI, Anthropic, Cloudflare):",
                show=""
            )
            if not config.api_key:
                messagebox.showwarning("Aviso", "Chave de API não informada.")
                return

            # Salvar temporariamente (em produção, use um .env real)
            import json
            import os
            config_file = os.path.expanduser("~/.ai_scraper_config.json")
            with open(config_file, "w") as f:
                json.dump({"api_key": config.api_key}, f)
            ai_config.api_key = config.api_key

        self._set_url_display(url)
        self._set_status("Iniciando raspagem com IA...")
        self._append_console("→ Raspagem com IA iniciada: " + url, "info")

        try:
            from ai_scraper.engine import AiScraper
            ai = AiScraper()
            result = ai.scrape(url)

            if result.error:
                self._append_console("❌ Erro: " + str(result.error), "error")
                messagebox.showerror("Erro", result.error)
                return

            self._set_status(f"Pronto: {result.store.total_products} produto(s) encontrado(s) com IA")
            self._append_console(
                "✓ Raspagem com IA concluída. " + str(result.store.total_products) + " produto(s) extraídos.",
                "info",
            )

            # Exibir no Treeview
            self.tree.delete(*self.tree.get_children())
            for idx, p in enumerate(result.store.products[:50]):  # Limitar para performance
                tag = "even" if idx % 2 == 0 else "odd"
                name = p.name[:100] if p.name else "(sem nome)"
                price = p.price if p.price else ""
                link = p.url or ""
                self.tree.insert(
                    "", "end", values=(name, price, link),
                    tags=(tag,),
                )

            self.result_count_lbl.config(text=f"{len(result.store.products)} produto(s)")

            # Salvar no histórico
            self._append_console("→ Loja: " + str(result.store.name) + " | Categoria: " + str(result.store.category), "info")

        except Exception as exc:
            self._append_console("❌ Erro: " + str(exc), "error")
            messagebox.showerror("Erro", f"Falha na raspagem com IA: {exc}")

    def _scrape_url_paginated(self, url: str, max_pages: int = 1, delay: float = 0.0) -> None:
        if max_pages < 1:
            max_pages = 1

        self._append_console(f"→ Raspando página 1 de {max_pages}\n", "info")
        self._scrape_url(url, max_pages=1, delay=0.0)

        for page in range(2, max_pages + 1):
            next_url = self._find_next_page_url()
            if not next_url:
                self._append_console(
                    f"→ Não foram encontrados links de próxima página na URL {url} (página {page}). Parando.\n",
                    "info",
                )
                break

            self._append_console(f"→ Abrindo próxima página ({page + 1}): {next_url}\n", "info")
            self._scrape_url(next_url, max_pages=1, delay=0.0)

            if page < max_pages and delay > 0:
                self._append_console(f"→ Aguardando {delay}s antes da próxima página...\n", "info")
                time.sleep(delay)

        self._set_status("Pronto: todas as páginas foram raspadas")
        self._append_console(f"✓ Fim da raspagem em {max_pages} página(s).\n", "info")

    def _export_csv(self, filename: str | None = None) -> None:
        """Exporta os produtos encontrados para um arquivo CSV."""
        items = self.tree.get_children()
        if not items:
            messagebox.showwarning("Aviso", "Nenhum produto para exportar.")
            return

        if filename is None:
            from tkinter.filedialog import asksaveasfilename

            filename = asksaveasfilename(
                defaultextension=".csv",
                filetypes=[("Arquivo CSV", "*.csv")],
                initialfile="produtos_rasdos.csv",
                title="Salvar produtos",
            )
            if not filename:
                return

        try:
            with open(filename, "w", encoding="utf-8", newline="") as f:
                f.write("Produto,Preço,Link\n")
                for item in items:
                    values = self.tree.item(item, "values")
                    # Escape de vírgulas e quebras de linha no CSV
                    name = str(values[0]).replace('"', '""')
                    price = str(values[1]).replace('"', '""')
                    link = str(values[2]).replace('"', '""')
                    f.write(f'"{name}","{price}","{link}"\n')
            messagebox.showinfo("Sucesso", f"Exportado com sucesso para:\n{filename}")
        except Exception as exc:
            messagebox.showerror("Erro", f"Falha ao exportar: {exc}")

    def _find_next_page_url(self) -> str | None:
        """Procura por um link de próxima página na página HTML atual."""
        import re

        # Tentativa 1: link com texto "Próxima" / "Next" / "Seguinte"
        next_el = self.soup.find(
            "a",
            string=re.compile(r"próxima|next|seguinte|→", re.IGNORECASE),
        )
        if next_el is not None:
            href = next_el.get("href")
            if href:
                return urljoin(self._last_url, href)

        # Tentativa 2: link com 'page' no parâmetro de URL
        links = self.soup.find_all("a", href=True)
        for link in links:
            href = link.get("href", "")
            text = link.get_text(strip=True)
            lowered = (href + " " + text).lower()
            if re.search(r"page=\d+|p=\d+|pagina=\d+", lowered):
                if re.search(r"page=\d+", lowered) and not re.search(r"page=1\b", lowered):
                    return urljoin(self._last_url, href)

        return None

    def _scrape_url(self, url: str) -> None:
        self._set_status("Baixando página...")
        self._append_console(f"→ Baixando: {url}\n", "info")

        headers = {
            "User-Agent": (
                "Mozilla/5.0 (Windows NT 10.0; Win64; x64) "
                "AppleWebKit/537.36 (KHTML, like Gecko) "
                "Chrome/120.0 Safari/537.36"
            ),
            "Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8",
            "Accept-Language": "pt-BR,pt;q=0.9,en;q=0.8",
        }

        try:
            response = requests.get(url, headers=headers, timeout=20)
            response.raise_for_status()
            html = response.text
            self._append_console(
                f"✓ Página baixada ({len(html)} bytes)\n", "info"
            )
        except requests.exceptions.Timeout:
            self._append_console("✗ Timeout ao conectar o servidor.\n", "error")
            return
        except requests.exceptions.ConnectionError:
            self._append_console(
                "✗ Falha de conexão. Verifique a URL e sua rede.\n", "error"
            )
            return
        except requests.exceptions.HTTPError as exc:
            self._append_console(f"✗ Erro HTTP {exc.response.status_code}\n", "error")
            return
        except requests.exceptions.RequestException as exc:
            self._append_console(f"✗ Erro de requisição: {exc}\n", "error")
            return

        # ---------- Parse ----------
        self._last_url = url
        self.soup = BeautifulSoup(html, "html.parser")

        # Limpa scripts/styles para não confundir a extração
        for tag in self.soup(["script", "style", "noscript", "svg", "iframe"]):
            tag.decompose()

        # ---------- Extração de produtos ----------
        products = self._extract_products(self.soup)

        # ---------- Exibe resultados ----------
        self._set_status(f"Pronto: {len(products)} produto(s) encontrado(s)")
        self._append_console(
            f"✓ Parse completo. {len(products)} produto(s) identificado(s).\n", "info"
        )

        self.tree.delete(*self.tree.get_children())
        for idx, p in enumerate(products):
            tag = "even" if idx % 2 == 0 else "odd"
            self.tree.insert(
                "", "end", values=(p.get("name", ""), p.get("price", ""), p.get("link", "")),
                tags=(tag,),
            )

        self.result_count_lbl.config(text=f"{len(products)} produto(s)")


    def _extract_products(self, soup: BeautifulSoup) -> list[dict]:
        """Extrai produtos de forma flexível a partir do HTML parseado."""


        candidates = soup.find_all(
            lambda tag: tag.name in ("div", "li", "article", "section", "tr")
            and tag.get("class")
            and any(
                p in " ".join(tag.get("class")).lower()
                for p in ("product", "item", "card", "offer", "listing", "post")
            )
            or tag.name == "div"
            and any(
                p in " ".join(tag.get("class")).lower().replace("-", " ")
                for p in ("produto", "item", "card", "oferta", "anuncio", "servico")
            ),
        )

        products: list[dict] = []
        seen = set()

        for el in candidates:
            name = self._extract_text(el, prefer=("h1", "h2", "h3", "h4", "h5", "h6", "title"))
            price = self._extract_price(el)
            link = el.find("a")
            link_url = link.get("href") if link is not None else ""

            # Resolve URLs relativas
            if link_url:
                link_url = urljoin(self._last_url, link_url)

            key = (name.strip(), price[:20])
            if not name or key in seen:
                continue
            seen.add(key)

            if len(products) >= 200:  # Limite para evitar travamentos
                break

            products.append({"name": name.strip(), "price": price, "link": link_url})

        return products

    @staticmethod
    def _extract_text(el: BeautifulSoup, prefer: tuple[str, ...]) -> str:
        """Extrai o texto de um elemento, priorizando cabeçalhos."""

        for tag in prefer:
            header = el.find(tag)
            if header:
                text = header.get_text(strip=True)
                if text:
                    return text
        return el.get_text(" ", strip=True)[:120]

    @staticmethod
    def _extract_price(el: BeautifulSoup) -> str:
        """Extrai um preço de forma flexible (R$, $, números, vírgulas)."""
        text = el.get_text(" ", strip=True)

        # Busca padrões de preço
        patterns = ["R$", "$", "US$", "€"]
        for pat in patterns:
            idx = text.find(pat)
            if idx != -1:
                snippet = text[idx : idx + 30]
                cleaned = "".join(ch for ch in snippet if ch.isdigit() or ch in ".,")
                if cleaned:
                    return cleaned

        # Fallback: número com vírgula/ ponto
        import re

        numbers = re.findall(r"[\d.,]+", text)
        if numbers:
            return numbers[0]

        # Último número encontrado
        if text:
            digits = re.sub(r"[^\d.,]", "", text)
            if digits:
                return digits[:20]

        return ""

    def _set_url_display(self, url: str) -> None:
        self.url_display_lbl.config(text=url)

    def _set_status(self, status: str) -> None:
        self.status_lbl.config(text=f"Estado: {status}")

    def _append_console(self, text: str, level: str = "info") -> None:
        self.console.config(state="normal")
        self.console.insert("end", text)
        self.console.see("end")
        self.console.config(state="disabled")

        # Som de notificação simples (opcional)
        if level == "error":
            self.root.bell()

    def _clear_console(self) -> None:
        self.console.config(state="normal")
        self.console.delete("1.0", "end")
        self.console.config(state="disabled")


def main() -> None:
    root = tk.Tk()
    app = UniversalScraperApp(root)
    root.mainloop()


if __name__ == "__main__":
    main()
