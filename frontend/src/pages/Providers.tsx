import { Fragment, useCallback, useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';
import type { AdminDemoPayout, AdminProvidersResponse, AdminProvider, Pagination } from '../api';

export default function Providers() {
  const navigate = useNavigate();
  const [providers, setProviders] = useState<AdminProvider[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [page, setPage] = useState(1);
  const [pagination, setPagination] = useState<Pagination | null>(null);
  const [query, setQuery] = useState('');
  const [historyProviderId, setHistoryProviderId] = useState<string | null>(null);
  const [demoPayouts, setDemoPayouts] = useState<AdminDemoPayout[]>([]);
  const [historyLoading, setHistoryLoading] = useState(false);

  const load = useCallback((pageNum: number) => {
    const params = new URLSearchParams({ page: String(pageNum), take: '50' });
    if (query.trim()) params.set('q', query.trim());
    setLoading(true);
    api.get<AdminProvidersResponse>(`/admin/providers?${params}`)
      .then((res) => {
        setProviders(res.data);
        setPagination(res.pagination);
        setError(null);
      })
      .catch((e) => {
        if (e?.status === 401) { setToken(null); navigate('/login', { replace: true }); return; }
        setError(e instanceof Error ? e.message : 'Erro ao carregar prestadores');
      })
      .finally(() => setLoading(false));
  }, [navigate, query]);

  useEffect(() => { setPage(1); }, [query]);
  useEffect(() => { load(page); }, [page, load]);

  async function toggleActive(p: AdminProvider) {
    setBusyId(p.id);
    try {
      // O backend suspende a conta do usuário junto com o perfil do prestador.
      await api.patch(`/admin/providers/${p.id}/status`, { active: !p.user.active });
      load(page);
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Erro ao atualizar prestador');
    } finally {
      setBusyId(null);
    }
  }

  async function toggleDemoPayoutHistory(provider: AdminProvider) {
    if (historyProviderId === provider.id) {
      setHistoryProviderId(null);
      setDemoPayouts([]);
      return;
    }
    setHistoryProviderId(provider.id);
    setHistoryLoading(true);
    setDemoPayouts([]);
    try {
      const response = await api.get<{ data: AdminDemoPayout[] }>(
        `/admin/providers/${provider.id}/demo-payouts`,
      );
      setDemoPayouts(response.data);
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Erro ao carregar repasses de demonstração');
      setHistoryProviderId(null);
    } finally {
      setHistoryLoading(false);
    }
  }

  const totalPages = pagination ? Math.max(1, Math.ceil(pagination.total / pagination.take)) : 1;

  return (
    <>
      <h1 className="page-title">Prestadores</h1>

      <div className="filter-bar">
        <input
          className="filter-search"
          placeholder="Buscar por nome, e-mail ou telefone…"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
        />
      </div>

      {error && <div className="error-msg">{error}</div>}
      {loading && providers.length === 0 && <div className="loading">Carregando prestadores…</div>}
      {!loading && providers.length === 0 && !error && (
        <div className="empty">Nenhum prestador encontrado.</div>
      )}

      {providers.length > 0 && (
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>Nome</th><th>Contato</th><th>Disponibilidade</th><th>Nota média</th><th>Serviços</th><th>Avaliações</th><th>Repasses demo</th><th>Conta</th><th>Ações</th>
              </tr>
            </thead>
            <tbody>
              {providers.map((p) => (
                <Fragment key={p.id}>
                  <tr>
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
                      <button
                        className="btn btn-sm"
                        onClick={() => void toggleDemoPayoutHistory(p)}
                      >
                        {p._count.demoPayouts} registro(s)
                      </button>
                    </td>
                    <td>
                      <span className={`badge ${p.user.active ? 'green' : 'red'}`}>
                        {p.user.active ? 'Ativo' : 'Suspenso'}
                      </span>
                    </td>
                    <td className="row-actions">
                      <button
                        className={`btn btn-sm ${p.user.active ? 'danger' : ''}`}
                        disabled={busyId === p.id}
                        onClick={() => toggleActive(p)}
                      >
                        {busyId === p.id ? '…' : p.user.active ? 'Suspender' : 'Reativar'}
                      </button>
                    </td>
                  </tr>
                  {historyProviderId === p.id && (
                    <tr key={`${p.id}-demo-history`}>
                      <td colSpan={9}>
                        <strong>Repasses de demonstração — {p.user.name}</strong>
                        {historyLoading ? (
                          <div className="loading">Carregando histórico…</div>
                        ) : demoPayouts.length === 0 ? (
                          <div className="empty">Nenhum repasse simulado registrado.</div>
                        ) : (
                          <ul>
                            {demoPayouts.map((payout) => (
                              <li key={payout.id}>
                                {new Intl.NumberFormat('pt-BR', {
                                  style: 'currency',
                                  currency: payout.currency.toUpperCase(),
                                }).format(payout.amountCents / 100)}
                                {' · '}
                                {new Date(payout.createdAt).toLocaleString('pt-BR')}
                                {' · '}
                                {payout.label}
                              </li>
                            ))}
                          </ul>
                        )}
                      </td>
                    </tr>
                  )}
                </Fragment>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {pagination && (
        <div className="pagination">
          <button className="btn btn-sm" disabled={page <= 1} onClick={() => setPage((p) => p - 1)}>
            ← Anterior
          </button>
          <span className="pagination-info">
            Página {page} de {totalPages} ({pagination.total} registros)
          </span>
          <button className="btn btn-sm" disabled={!pagination.hasMore} onClick={() => setPage((p) => p + 1)}>
            Próxima →
          </button>
        </div>
      )}
    </>
  );
}
