import { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';
import type { AdminProvidersResponse, AdminProvider } from '../api';

export default function Providers() {
  const navigate = useNavigate();
  const [providers, setProviders] = useState<AdminProvider[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [page, setPage] = useState(1);
  const [total, setTotal] = useState(0);
  const [hasMore, setHasMore] = useState(true);

  useEffect(() => {
    api.get<AdminProvidersResponse>(`/admin/providers?page=${page}&take=50`)
      .then((res) => {
        console.log(`[Providers] Página ${page}: ${res.data.length} prestadores (total: ${res.pagination.total})`);
        setProviders(res.data);
        setTotal(res.pagination.total);
        setHasMore(res.pagination.hasMore);
      })
      .catch((e) => {
        console.error('[Providers] Falha ao carregar:', e);
        if (e?.status === 401) { setToken(null); navigate('/login', { replace: true }); return; }
        setError(e instanceof Error ? e.message : 'Erro ao carregar prestadores');
      })
      .finally(() => setLoading(false));
  }, [navigate, page]);

  if (error) return <div className="error-msg">{error}</div>;
  if (loading) return <div className="loading">Carregando prestadores…</div>;
  if (providers.length === 0) return <div>Nenhum registro encontrado.</div>;

  const totalPages = Math.ceil(total / 50);

  return (
    <>
      <h1 className="page-title">Prestadores</h1>
      <div className="table-wrap">
        <table>
          <thead>
            <tr>
              <th>Nome</th><th>Contato</th><th>Disponibilidade</th><th>Nota média</th><th>Serviços</th><th>Avaliações</th><th>Conta</th>
            </tr>
          </thead>
          <tbody>
            {providers.map((p) => (
              <tr key={p.id}>
                <td>{p.user.name}</td>
                <td>{p.user.email ?? p.user.phone ?? '—'}</td>
                <td>
                  <span className={`badge ${p.available ? 'green' : 'gray'}`}>
                    {p.available ? 'Disponível' : 'Offline'}
                  </span>
                </td>
                <td>{p.ratingAvg != null ? `★ ${Number(p.ratingAvg).toFixed(1)}` : '—'}</td>
                <td>{p._count.requests}</td>
                <td>{p._count.reviews}</td>
                <td>
                  <span className={`badge ${p.user.active ? 'green' : 'red'}`}>
                    {p.user.active ? 'Ativo' : 'Bloqueado'}
                  </span>
                </td>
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
