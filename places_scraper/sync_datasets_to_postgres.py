#!/usr/bin/env python3
"""Sincroniza os datasets do Google Maps da pasta de downloads com o
PostgreSQL da VPS (tabela `ImportedPlace` do banco `flowai_prod`).

Substitui o destino Cloudflare D1: toda a logica de leitura, merge de campos,
dedup e mapeamento de colunas vem de `sync_datasets_to_d1` (reaproveitada por
import). O que muda aqui e apenas a camada de escrita:

- conexao via tunel SSH (localhost:<porta> -> Postgres da VPS), porque o banco
  do container `db` so escuta na rede do docker-compose;
- UPSERT em lote com psycopg2 (o D1 usava `POST /query` com array de
  statements e limite de 100 parametros por statement);
- criacao de colunas novas com `ALTER TABLE ... ADD COLUMN` a partir do
  catalogo real do Postgres (`information_schema`), mesma ideia do
  `PRAGMA table_info` do script D1.

O Postgres da VPS nao tem cota de row reads, entao o volume aqui e' livre
(limitado so pelo disco e pelo tempo de execucao).

Uso:
    python sync_datasets_to_postgres.py                  # aplica (~/Downloads)
    python sync_datasets_to_postgres.py --plan           # so le os arquivos
    python sync_datasets_to_postgres.py --dry-run        # conecta e mostra o plano
    python sync_datasets_to_postgres.py --dir /caminho --pattern 'dataset_*.json'
    python sync_datasets_to_postgres.py --limit 500      # teste com N arquivos
    python sync_datasets_to_postgres.py --batch-size 200
"""

from __future__ import annotations

import argparse
import logging
import os
import socket
import socketserver
import sys
import threading
import time
from contextlib import contextmanager
from pathlib import Path
from typing import Any, Dict, Iterator, List, Optional, Tuple

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from dotenv import load_dotenv  # noqa: E402

load_dotenv()

import paramiko  # noqa: E402
import psycopg2  # noqa: E402

# Logica de parse/dedup/mapeamento compartilhada com o sync do D1.
from sync_datasets_to_d1 import (  # noqa: E402
    TABLE,
    collect,
    discover_files,
    field_names,
    load_records,
    plan_columns,
    plan_statements,
    spot_key,
)

logger = logging.getLogger("sync_datasets_to_postgres")

# --- Conexao com a VPS ------------------------------------------------------
VPS_HOST = os.environ.get("VPS_HOST", "104.251.211.12")
VPS_USER = os.environ.get("VPS_USER", "root")
VPS_PASSWORD = os.environ.get("VPS_PASSWORD", "")
# Credencial que o proprio container da API usa (mesmo usuario/banco do deploy).
DB_USER = os.environ.get("VPS_DB_USER", "flowai_app")
DB_PASSWORD = os.environ.get("VPS_DB_PASSWORD", "")
DB_NAME = os.environ.get("VPS_DB_NAME", "flowai_prod")
DB_PORT = int(os.environ.get("VPS_DB_PORT", "5432"))
# Host do Postgres na VPS. Vazio = descobrir via `docker inspect` (padrao).
DB_HOST = os.environ.get("VPS_DB_HOST", "")
DB_CONTAINER = os.environ.get("VPS_DB_CONTAINER", "flowai-backend-db-1")
SSH_PORT = int(os.environ.get("VPS_SSH_PORT", "22"))
LOCAL_PORT = int(os.environ.get("VPS_TUNNEL_PORT", "15432"))
SSH_TIMEOUT = int(os.environ.get("VPS_SSH_TIMEOUT", "30"))


def resolve_db_host(client: paramiko.SSHClient) -> str:
    """IP do container `db` do backend, lido via docker inspect.

    O Postgres do compose nao publica porta no host (PortBindings vazio), entao
    ele so responde na rede do docker. O tunel SSH tem que mirar o IP do
    container, nao 127.0.0.1 da VPS -- se voce definiu VPS_DB_HOST, ele manda.
    """
    if DB_HOST:
        return DB_HOST
    _, out, err = client.exec_command(
        "docker inspect -f "
        "'{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}' "
        f"{DB_CONTAINER} 2>/dev/null",
        timeout=30,
    )
    ip = out.read().decode().strip()
    if not ip:
        raise RuntimeError(
            f"nao foi possivel descobrir o IP do container {DB_CONTAINER}: "
            f"{err.read().decode().strip()} (defina VPS_DB_HOST manualmente)"
        )
    return ip


class Tunnel:
    """Listener TCP local que repassa cada conexao para o Postgres da VPS.

    `Transport.open_channel` sozinho nao serve: ele entrega UM canal ja pronto.
    O psycopg2 precisa de um socket local que aceite conexoes, entao aqui
    abrimos uma `socketserver` e, para cada cliente, abrimos um canal novo.
    """

    def __init__(self, client: paramiko.SSHClient, target: Tuple[str, int], local_port: int):
        self._client = client
        self._target = target
        self._local_port = local_port
        self._server: Optional[socketserver.ThreadingTCPServer] = None
        self._thread: Optional[threading.Thread] = None

    def start(self) -> None:
        tunnel = self

        class Handler(socketserver.BaseRequestHandler):
            def handle(self) -> None:  # noqa: D401
                transport = tunnel._client.get_transport()
                if transport is None:
                    return
                try:
                    channel = transport.open_channel(
                        "direct-tcpip", tunnel._target, self.client_address
                    )
                except Exception as exc:  # noqa: BLE001
                    logger.error("tunel: falha ao abrir canal: %s", exc)
                    return
                if channel is None:
                    return
                _pump(self.request, channel)

        class Server(socketserver.ThreadingTCPServer):
            allow_reuse_address = True
            daemon_threads = True

        self._server = Server(("127.0.0.1", self._local_port), Handler)
        self._thread = threading.Thread(target=self._server.serve_forever, daemon=True)
        self._thread.start()

    def stop(self) -> None:
        if self._server is not None:
            self._server.shutdown()
            self._server.server_close()
            self._server = None


def _pump(src: socket.socket, dst: Any) -> None:
    """Copia os dois sentidos ate um dos lados fechar (psycopg2 faz o handshake)."""
    def copy_in() -> None:
        try:
            while True:
                data = src.recv(65536)
                if not data:
                    break
                dst.sendall(data)
        except OSError:
            pass
        finally:
            _shutdown(dst)

    def copy_out() -> None:
        try:
            while True:
                data = dst.recv(65536)
                if not data:
                    break
                src.sendall(data)
        except OSError:
            pass
        finally:
            _shutdown(src)

    threads = [threading.Thread(target=copy_in, daemon=True),
               threading.Thread(target=copy_out, daemon=True)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()


def _shutdown(peer: Any) -> None:
    try:
        peer.shutdown(socket.SHUT_RDWR)
    except OSError:
        pass
    try:
        peer.close()
    except OSError:
        pass


def open_tunnel() -> Tuple[paramiko.SSHClient, Any]:
    """Abre o tunel SSH e devolve (client, transporte) ativos.

    Sem o tunel o Postgres do container `db` nao aceita conexao externa.
    """
    if not VPS_PASSWORD:
        raise RuntimeError(
            "VPS_PASSWORD vazia: defina no .env (ou exporte) a senha de SSH da VPS."
        )
    client = paramiko.SSHClient()
    client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    client.connect(
        VPS_HOST,
        port=SSH_PORT,
        username=VPS_USER,
        password=VPS_PASSWORD,
        timeout=SSH_TIMEOUT,
        allow_agent=False,
        look_for_keys=False,
        auth_timeout=SSH_TIMEOUT,
    )
    transport = client.get_transport()
    if transport is None:
        client.close()
        raise RuntimeError("transporte SSH indisponivel")
    target = resolve_db_host(client)
    # Keepalive: sem isso o NAT do roteador derruba a sessao ociosa e o
    # tunel morre no meio de um lote longo de gravacao.
    transport.set_keepalive(30)
    tunnel = Tunnel(client, (target, DB_PORT), LOCAL_PORT)
    tunnel.start()
    logger.info("Tunel SSH: 127.0.0.1:%d -> %s:%d (container %s)",
                LOCAL_PORT, target, DB_PORT, DB_CONTAINER)
    return client, tunnel


@contextmanager
def connect() -> Iterator[Any]:
    """Conexao psycopg2 com o Postgres da VPS, via tunel SSH."""
    client, tunnel = open_tunnel()
    conn = None
    try:
        conn = psycopg2.connect(
            host="127.0.0.1",
            port=LOCAL_PORT,
            user=DB_USER,
            password=DB_PASSWORD,
            dbname=DB_NAME,
            connect_timeout=SSH_TIMEOUT,
        )
        yield conn
    finally:
        if conn is not None:
            conn.close()
        tunnel.stop()
        client.close()


# --- Colunas ----------------------------------------------------------------

def existing_columns(conn) -> Dict[str, str]:
    """Colunas atuais da tabela -> tipo do catalogo do Postgres."""
    with conn.cursor() as cur:
        cur.execute(
            "SELECT column_name, data_type FROM information_schema.columns "
            "WHERE table_schema = %s AND table_name = %s "
            "ORDER BY ordinal_position",
            ("public", TABLE),
        )
        return {str(row[0]): str(row[1]) for row in cur.fetchall()}


def postgres_type(kind: str) -> str:
    """Tipo vindo do `sql_type` do script D1, traduzido para o Postgres."""
    return {
        "INTEGER": "INTEGER",
        "REAL": "DOUBLE PRECISION",
        "TEXT": "TEXT",
    }.get(kind.upper(), "TEXT")


def ensure_columns(conn, wanted: Dict[str, str]) -> List[str]:
    """Cria as colunas que faltam. Retorna o que foi criado."""
    current = existing_columns(conn)
    created: List[str] = []
    with conn.cursor() as cur:
        for column, kind in wanted.items():
            if column in current:
                continue
            cur.execute(f'ALTER TABLE "{TABLE}" ADD COLUMN "{column}" {postgres_type(kind)}')
            current[column] = kind
            created.append(f"{column} {postgres_type(kind)}")
            logger.info("Coluna criada: %s %s", column, postgres_type(kind))
        if created:
            conn.commit()
    return created


def load_existing(conn) -> Tuple[set, Dict[Tuple[str, float, float], Dict[str, Any]]]:
    """(googlePlaceIds conhecidos, {spot -> linha}) do que ja esta no Postgres."""
    ids: set = set()
    spots: Dict[Tuple[str, float, float], Dict[str, Any]] = {}
    with conn.cursor() as cur:
        cur.execute(f'SELECT "googlePlaceId", "name", "lat", "lng" FROM "{TABLE}"')
        for place_id, name, lat, lng in cur.fetchall():
            key = str(place_id or "")
            if key:
                ids.add(key)
            try:
                spots.setdefault(
                    spot_key(str(name or ""), float(lat), float(lng)),
                    {"googlePlaceId": key},
                )
            except (TypeError, ValueError):
                continue
    return ids, spots


# --- Escrita ----------------------------------------------------------------

def coerce_values(
    values: Dict[str, Any], columns: Dict[str, str]
) -> Dict[str, Any]:
    """Ajusta os valores ao tipo real da coluna.

    O script do D1 grava tudo em SQLite (TEXT/INTEGER), onde `1` em coluna
    booleana e' aceito. No Postgres `active`/`openNow` sao BOOLEAN e um inteiro
    seria rejeitado, entao 0/1 viram False/True. Tipos DOUBLE PRECISION
    aceitam float direto. O resto (TEXT) ja' vem como string do `encode_value`.
    """
    out: Dict[str, Any] = {}
    for column, value in values.items():
        kind = columns.get(column)
        if kind == "boolean" and value is not None:
            out[column] = bool(value) if not isinstance(value, bool) else value
        elif kind in ("double precision", "real") and value is not None:
            try:
                out[column] = float(value)
            except (TypeError, ValueError):
                out[column] = None
        elif kind == "integer" and value is not None:
            try:
                out[column] = int(value)
            except (TypeError, ValueError):
                out[column] = None
        else:
            out[column] = value
    return out


def is_connection_error(exc: BaseException) -> bool:
    """True quando o erro e' a conexao (tunel SSH / socket) e nao o SQL.

    O tunel atravessa a internet e cai sozinho; quando isso acontece o
    psycopg2 larga a conexao e tudo posterior falha com "cursor already
    closed" ou "server closed the connection". Esses casos sao retentaveis
    reconectando e voltando do ultimo lote confirmado -- o que NAO e' retentavel
    e' um erro de SQL, que precisa cair no `_insert_one_by_one`.
    """
    if isinstance(exc, (psycopg2.OperationalError, psycopg2.InterfaceError)):
        return True
    text = str(exc).lower()
    return any(hint in text for hint in (
        "cursor already closed",
        "connection already closed",
        "server closed the connection",
        "connection not open",
        "ssl connection has been closed",
        "broken pipe",
        "connection reset by peer",
    ))


def run_batch(
    conn: Any,
    statements: List[Tuple[str, List[Any]]],
    batch_size: int,
    start_at: int = 0,
) -> Tuple[Dict[str, int], int]:
    """Grava os UPSERTs em lotes. Devolve (contadores, quantos ja foram).

    `start_at` permite retomar de onde parou: o chamador reabre a conexao e
    chama de novo passando o offset, porque cada lote ja foi commitado.

    `psycopg2` usa `%s` como placeholder (o script D1 usava `?`), entao o SQL
    vindo do `plan_statements` e convertido aqui.
    """
    counters = {"inserted": 0, "updated": 0, "unchanged": 0, "errors": 0}
    if not statements:
        return counters, 0

    for start in range(start_at, len(statements), batch_size):
        chunk = statements[start:start + batch_size]
        # O lote inteiro vai num unico round-trip: o gargalo aqui e' a
        # latencia do tunel SSH, nao a banda. Se qualquer statement falhar,
        # o lote cai no `_insert_one_by_one`, que isola a linha ruim.
        with conn.cursor() as cur:
            page = [cur.mogrify(sql.replace("?", "%s"), params) for sql, params in chunk]
            try:
                cur.execute(b"".join(page))
            except Exception as exc:  # noqa: BLE001
                if is_connection_error(exc):
                    # Deixa o lote atual para o chamador repetir: a transacao
                    # morreu junto com a conexao, entao nada foi commitado.
                    return counters, start
                conn.rollback()
                counters["errors"] += _insert_one_by_one(cur, chunk, counters)
            conn.commit()
        done = min(start + batch_size, len(statements))
        print(f"  gravados {done}/{len(statements)} (erros: {counters['errors']})",
              flush=True)
    return counters, len(statements)


def write_all(
    statements: List[Tuple[str, List[Any]]],
    batch_size: int,
    max_retries: int = 5,
) -> Dict[str, int]:
    """Grava todos os statements, reconectando se o tunel cair.

    O `connect()` normal nao serve aqui: a queda acontece no meio da escrita e
    o erro sobe ate o `main`, que aborta tudo. Aqui cada tentativa recomeca
    pelo tunel novo e continua do ultimo lote commitado, o que torna a execucao
    segura para rodar sem supervisao mesmo com a internet oscilando.
    """
    totals = {"inserted": 0, "updated": 0, "unchanged": 0, "errors": 0}
    offset = 0
    for attempt in range(1, max_retries + 1):
        try:
            with connect() as conn:
                counters, done = run_batch(conn, statements, batch_size, offset)
        except Exception as exc:  # noqa: BLE001
            if not is_connection_error(exc) or attempt == max_retries:
                raise
            logger.warning("conexao perdida (%s); reconectando em 5s "
                           "(tentativa %d/%d)", type(exc).__name__, attempt, max_retries)
            time.sleep(5)
            continue

        for key in totals:
            totals[key] += counters[key]
        if done >= len(statements):
            return totals
        if done == offset and attempt > 1:
            # Nao avancou nada: a conexao cai antes do primeiro lote, entao
            # insistir nao adianta (provavel rede realmente fora).
            logger.warning("nenhum lote gravado nesta tentativa; parando")
            return totals
        logger.warning("tunel caiu; retomando do lote %d", done)
        offset = done
        time.sleep(5)
    return totals


def _insert_one_by_one(
    cur: Any, chunk: List[Tuple[str, List[Any]]], counters: Dict[str, int]
) -> int:
    """Reexecuta o lote linha a linha, isolando o registro que falhou.

    Um unico registro ruim (campo grande demais, tipo inesperado) nao pode
    derrubar o lote inteiro, entao cada linha roda em SAVEPOINT: o erro desfaz
    so ela e as demais continuam.
    """
    errors = 0
    for sql, params in chunk:
        cur.execute("SAVEPOINT linha")
        try:
            cur.execute(sql.replace("?", "%s"), params)
            cur.execute("RELEASE SAVEPOINT linha")
            counters["inserted"] += 1
        except Exception as exc:  # noqa: BLE001
            cur.execute("ROLLBACK TO SAVEPOINT linha")
            errors += 1
            counters["errors"] += 1
            logger.error(
                "Postgres recusou %s: %s",
                params[2] if len(params) > 2 else "?",
                str(exc).strip().replace("\n", " ")[:200],
            )
    return errors


# --- Fluxo principal --------------------------------------------------------

def read_all(files: List[Path], city_context: str) -> Tuple[List[Dict[str, Any]], List[Dict[str, Any]], Dict[str, Any]]:
    """Le os arquivos, deduplica localmente e devolve (registros, a_gravar, stats)."""
    stats: Dict[str, Any] = {"files": [], "records": 0, "skipped": 0}
    all_records: List[Dict[str, Any]] = []
    seen_ids: set = set()
    seen_spots: set = set()
    pending: List[Dict[str, Any]] = []

    for path in files:
        records, ignored = load_records(path)
        stats["files"].append({"name": path.name, "records": len(records), "ignored": ignored})
        stats["records"] += len(records)
        stats["skipped"] += ignored
        all_records.extend(records)
        values, skipped = collect(records, city_context, seen_ids, seen_spots)
        stats["skipped"] += skipped
        pending.extend(values)

    print("Arquivos lidos:")
    for item in stats["files"]:
        print(f"  {item['name']}: {item['records']} lugares ({item['ignored']} ignorados)")
    print(f"\nTotal lido: {stats['records']} | a gravar: {len(pending)} | descartados: {stats['skipped']}")
    return all_records, pending, stats


def report_files(files: List[Path], city_context: str) -> int:
    """So le os arquivos; nao conecta no banco (--plan)."""
    all_records, pending, _stats = read_all(files, city_context)
    print(f"Campos detectados nos arquivos: {len(field_names(all_records))}")
    return 0


def sync(files: List[Path], city_context: str, dry_run: bool, batch_size: int) -> Dict[str, Any]:
    """Le todos os arquivos e sincroniza com o Postgres da VPS."""
    all_records, pending, stats = read_all(files, city_context)
    stats.update({"columns": [], "inserted": 0, "updated": 0, "unchanged": 0,
                  "errors": 0, "total": None})

    t0 = time.time()
    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute("SELECT version()")
            print(f"Conectado: {cur.fetchone()[0].split(',')[0]}")

        current = existing_columns(conn)
        new_columns = {c: t for c, t in plan_columns(all_records, current).items() if c not in current}
        stats["columns"] = [f"{c} {postgres_type(t)}" for c, t in new_columns.items()]
        if stats["columns"]:
            print("\nColunas novas a criar no Postgres:")
            for definition in stats["columns"]:
                print(f"  {definition}")
        if dry_run:
            print("\n(dry-run: nada foi gravado)")
            return stats

        created = ensure_columns(conn, new_columns)
        if created:
            print(f"\nColunas criadas: {len(created)}")

        known_ids, known_spots = load_existing(conn)
        print(f"Ja no banco: {len(known_ids)} lugares")

        # Ajusta os valores aos tipos reais (boolean/double/integer) do Postgres.
        # `wanted` junta colunas atuais + novas, entao os dois conjuntos sao
        # coercionados com o mesmo mapa.
        type_map = dict(current)
        type_map.update({c: postgres_type(t) for c, t in new_columns.items()})
        pending = [coerce_values(v, type_map) for v in pending]
        statements, _kinds = plan_statements(pending, known_ids, known_spots)

    # A escrita roda fora do `with` de proposito: o `write_all` gerencia as
    # proprias conexoes porque pode ter que reconectar se o tunel cair, e
    # depende que a conexao daqui ja esteja fechada.
    stats.update(write_all(statements, batch_size))

    with connect() as conn:
        with conn.cursor() as cur:
            cur.execute(f'SELECT COUNT(*) FROM "{TABLE}"')
            stats["total"] = cur.fetchone()[0]

    print(f"\nTempo: {time.time() - t0:.1f}s")
    return stats


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Sincroniza datasets do Google Maps com o Postgres da VPS (ImportedPlace)"
    )
    parser.add_argument("files", nargs="*", help="arquivos especificos (opcional)")
    parser.add_argument("--dir", default=str(Path.home() / "Downloads"),
                        help="pasta dos datasets (padrao: ~/Downloads)")
    parser.add_argument("--pattern", default="dataset_*.json", help="glob dos datasets")
    parser.add_argument("--city-context", default="", help="ex.: Imperatriz-MA (inferido do registro se vazio)")
    parser.add_argument("--limit", type=int, default=0, help="processa so N arquivos (teste)")
    parser.add_argument("--batch-size", type=int, default=200, help="linhas por commit")
    parser.add_argument("--dry-run", action="store_true", help="conecta e mostra o plano, sem gravar")
    parser.add_argument("--plan", action="store_true", help="so le os arquivos; nao conecta no banco")
    args = parser.parse_args()

    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    files = discover_files(Path(args.dir), args.pattern, args.files)
    if not files:
        print(f"Nenhum arquivo {args.pattern} em {args.dir}", file=sys.stderr)
        return 1
    if args.limit:
        files = files[: args.limit]

    if args.plan:
        return report_files(files, args.city_context)

    try:
        stats = sync(files, args.city_context, args.dry_run, args.batch_size)
    except Exception as exc:  # noqa: BLE001 - erro de infra/credencial
        print(f"Falha ao sincronizar com o Postgres da VPS: {exc}", file=sys.stderr)
        return 1

    if args.dry_run:
        return 0
    print(f"\nNovos: {stats['inserted']} | atualizados: {stats['updated']} | "
          f"inalterados: {stats['unchanged']} | erros: {stats['errors']}")
    print(f"Total em ImportedPlace: {stats['total']}")
    return 0 if stats["errors"] == 0 else 1


if __name__ == "__main__":
    sys.exit(main())
