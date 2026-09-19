import { useCallback, useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';
import type { AdminUsersResponse, AdminUser } from '../api';

function fmtDate(iso: string) {
  return new Date(iso).toLocaleDateString('pt-BR');
}

export default function Users() {
  const navigate = useNavigate();
  const [users, setUsers] = useState<AdminUser[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [page, setPage] = useState(1);
  const [total, setTotal] = useState(0);
  const [hasMore, setHasMore] = useState(true);

  const load = useCallback((pageNum: number) => {
    api.get<AdminUsersResponse>(`/admin/users?page=${pageNum}&take=50`)
      .then((res) => {
        console.log(`[Users] Página ${pageNum}: ${res.data.length} usuários (total: ${res.pagination.total})`);
        setUsers(res.data);
        setTotal(res.pagination.total);
        setHasMore(res.pagination.hasMore);
      })
      .catch((e) => {
        console.error('[Users] Falha ao carregar:', e);
        if (e?.status === 401) { setToken(null); navigate('/login', { replace: true }); return; }
        setError(e instanceof Error ? e.message : 'Erro ao carregar usuários');
      })
      .finally(() => setLoading(false));
  }, [navigate]);

  useEffect(() => { load(page); }, [page, load]);

  async function toggleActive(u: AdminUser) {
    setBusyId(u.id);
    try {
      await api.patch(`/admin/users/${u.id}/status`, { active: !u.active });
      console.log(`[Users] Usuário ${u.name} → active=${!u.active}`);
      load(page); // recarrega a página atual
    } catch (e) {
      console.error('[Users] Falha ao atualizar status:', e);
      setError(e instanceof Error ? e.message : 'Erro ao atualizar usuário');
    } finally {
      setBusyId(null);
    }
  }

  if (error) return <div className="error-msg">{error}</div>;
  if (loading) return <div className="loading">Carregando usuários…</div>;
  if (users.length === 0) return <div>Nenhum registro encontrado.</div>;

  const totalPages = Math.ceil(total / 50);

  return (
    <>
      <h1 className="page-title">Usuários</h1>
      <div className="table-wrap">
        <table>
          <thead>
            <tr>
              <th>Nome</th><th>Contato</th><th>Papel</th><th>Prestador</th><th>Cadastro</th><th>Status</th><th>Ações</th>
            </tr>
          </thead>
          <tbody>
            {users.map((u) => (
              <tr key={u.id}>
                <td>{u.name}</td>
                <td>{u.email ?? u.phone ?? '—'}</td>
                <td><span className="badge gray">{u.role}</span></td>
                <td>{u.provider
                  ? <span className={`badge ${u.provider.available ? 'green' : 'gray'}`}>
                      {u.provider.available ? 'Disponível' : 'Offline'}
                    </span>
                  : '—'}</td>
                <td>{fmtDate(u.createdAt)}</td>
                <td><span className={`badge ${u.active ? 'green' : 'red'}`}>{u.active ? 'Ativo' : 'Bloqueado'}</span></td>
                <td>
                  <button
                    className={`btn ${u.active ? 'danger' : ''}`}
                    disabled={busyId === u.id}
                    onClick={() => toggleActive(u)}
                  >
                    {busyId === u.id ? '…' : u.active ? 'Bloquear' : 'Ativar'}
                  </button>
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
