import { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';
import type { AdminServicesResponse, AdminService } from '../api';

function fmtDate(iso: string) {
  return new Date(iso).toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'short' });
}

function fmtPrice(v: string | number | null) {
  if (v == null) return '—';
  const n = Number(v);
  return isNaN(n) ? String(v) : n.toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' });
}

const STATUS_BADGE: Record<string, string> = {
  PENDING: 'yellow',
  OFFERED: 'blue',
  ARRIVED: 'blue',
  ACCEPTED: 'blue',
  IN_PROGRESS: 'blue',
  COMPLETED: 'green',
  CANCELLED: 'red',
};

export default function Services() {
  const navigate = useNavigate();
  const [services, setServices] = useState<AdminService[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [page, setPage] = useState(1);
  const [total, setTotal] = useState(0);
  const [hasMore, setHasMore] = useState(true);

  useEffect(() => {
    api.get<AdminServicesResponse>(`/admin/services?page=${page}&take=50`)
      .then((res) => {
        console.log(`[Services] Página ${page}: ${res.data.length} serviços (total: ${res.pagination.total})`);
        setServices(res.data);
        setTotal(res.pagination.total);
        setHasMore(res.pagination.hasMore);
      })
      .catch((e) => {
        console.error('[Services] Falha ao carregar:', e);
        if (e?.status === 401) { setToken(null); navigate('/login', { replace: true }); return; }
        setError(e instanceof Error ? e.message : 'Erro ao carregar serviços');
      })
      .finally(() => setLoading(false));
  }, [navigate, page]);

  if (error) return <div className="error-msg">{error}</div>;
  if (loading) return <div className="loading">Carregando serviços…</div>;
  if (services.length === 0) return <div>Nenhum registro encontrado.</div>;

  const totalPages = Math.ceil(total / 50);

  return (
    <>
      <h1 className="page-title">Serviços</h1>
      <div className="table-wrap">
        <table>
          <thead>
            <tr>
              <th>Serviço</th><th>Cliente</th><th>Prestador</th><th>Origem → Destino</th><th>Preço sugerido</th><th>Status</th><th>Data</th>
            </tr>
          </thead>
          <tbody>
            {services.map((s) => (
              <tr key={s.id}>
                <td>{s.title}</td>
                <td>{s.client?.name ?? '—'}</td>
                <td>{s.provider?.user?.name ?? '—'}</td>
                <td>{s.originAddress ?? '—'} → {s.destAddress ?? '—'}</td>
                <td>{fmtPrice(s.suggestedPrice)}</td>
                <td><span className={`badge ${STATUS_BADGE[s.status] ?? 'gray'}`}>{s.status}</span></td>
                <td>{fmtDate(s.createdAt)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      {/* Paginação */}
      <div className="pagination">
        <button
          className="btn btn-sm"
          disabled={page <= 1}
          onClick={() => setPage(p => p - 1)}
        >
          ← Anterior
        </button>
        <span className="pagination-info">
          Página {page} de {totalPages} ({total} registros)
        </span>
        <button
          className="btn btn-sm"
          disabled={!hasMore}
          onClick={() => setPage(p => p + 1)}
        >
          Próxima →
        </button>
      </div>
    </>
  );
}
