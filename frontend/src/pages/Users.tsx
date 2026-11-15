import { useCallback, useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, getTokenRole, setToken } from '../api';
import type { AdminUsersResponse, AdminUser, Pagination } from '../api';
import Stores from './Stores';

function fmtDate(iso: string) {
  return new Date(iso).toLocaleDateString('pt-BR');
}

const ROLE_LABEL: Record<string, string> = {
  CLIENT: 'Passageiro',
  PROVIDER: 'Motorista',
  ADMIN: 'Administrador',
  STORE_ADMIN: 'Administrador da loja',
};

export default function Users() {
  const navigate = useNavigate();
  const [users, setUsers] = useState<AdminUser[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [page, setPage] = useState(1);
  const [pagination, setPagination] = useState<Pagination | null>(null);

  const [role, setRole] = useState('');
  const [query, setQuery] = useState('');
  const [statusFilter, setStatusFilter] = useState('');

  const [editing, setEditing] = useState<AdminUser | null>(null);
  const [draft, setDraft] = useState({ name: '', email: '', phone: '', role: 'CLIENT' });
  const [saveError, setSaveError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [activeTab, setActiveTab] = useState<'users' | 'stores'>(() => (
    getTokenRole() === 'STORE_ADMIN' || new URLSearchParams(window.location.search).get('tab') === 'stores'
      ? 'stores'
      : 'users'
  ));

  const load = useCallback((pageNum: number) => {
    const params = new URLSearchParams({ page: String(pageNum), take: '50' });
    if (role) params.set('role', role);
    if (statusFilter) params.set('active', statusFilter);
    if (query.trim()) params.set('q', query.trim());
    setLoading(true);
    api.get<AdminUsersResponse>(`/admin/users?${params}`)
      .then((res) => {
        setUsers(res.data);
        setPagination(res.pagination);
        setError(null);
      })
      .catch((e) => {
        if (e?.status === 401) { setToken(null); navigate('/login', { replace: true }); return; }
        setError(e instanceof Error ? e.message : 'Erro ao carregar usuários');
      })
      .finally(() => setLoading(false));
  }, [navigate, role, statusFilter, query]);

  useEffect(() => { setPage(1); }, [role, statusFilter, query]);
  useEffect(() => { load(page); }, [page, load]);

  async function toggleActive(u: AdminUser) {
    setBusyId(u.id);
    try {
      await api.patch(`/admin/users/${u.id}/status`, { active: !u.active });
      load(page);
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Erro ao atualizar usuário');
    } finally {
      setBusyId(null);
    }
  }

  function openEditor(u: AdminUser) {
    setEditing(u);
    setDraft({
      name: u.name,
      email: u.email ?? '',
      phone: u.phone ?? '',
      role: u.role,
    });
    setSaveError(null);
  }

  async function saveUser() {
    if (!editing) return;
    setSaving(true);
    setSaveError(null);
    try {
      await api.patch(`/admin/users/${editing.id}`, {
        name: draft.name,
        email: draft.email,
        phone: draft.phone,
        role: draft.role,
      });
      setEditing(null);
      load(page);
    } catch (e) {
      setSaveError(e instanceof Error ? e.message : 'Erro ao salvar usuário');
    } finally {
      setSaving(false);
    }
  }

  const totalPages = pagination ? Math.max(1, Math.ceil(pagination.total / pagination.take)) : 1;

  if (activeTab === 'stores') {
    return (
      <>
        <div className="tabs" role="tablist" aria-label="Cadastro administrativo">
          <button className="tab" role="tab" aria-selected="false" onClick={() => setActiveTab('users')}>Usuários</button>
          <button className="tab active" role="tab" aria-selected="true">Lojas</button>
        </div>
        <Stores />
      </>
    );
  }

  return (
    <>
      <div className="tabs" role="tablist" aria-label="Cadastro administrativo">
        <button className="tab active" role="tab" aria-selected="true">Usuários</button>
        <button className="tab" role="tab" aria-selected="false" onClick={() => setActiveTab('stores')}>Lojas</button>
      </div>
      <h1 className="page-title">Usuários</h1>

      <div className="filter-bar">
        <input
          className="filter-search"
          placeholder="Buscar por nome, e-mail ou telefone…"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
        />
        <select value={role} onChange={(e) => setRole(e.target.value)}>
          <option value="">Todos os papéis</option>
          <option value="CLIENT">Passageiros</option>
          <option value="PROVIDER">Motoristas</option>
          <option value="ADMIN">Administradores</option>
        </select>
        <select value={statusFilter} onChange={(e) => setStatusFilter(e.target.value)}>
          <option value="">Todos</option>
          <option value="true">Ativos</option>
          <option value="false">Suspensos</option>
        </select>
      </div>

      {error && <div className="error-msg">{error}</div>}
      {loading && users.length === 0 && <div className="loading">Carregando usuários…</div>}
      {!loading && users.length === 0 && !error && (
        <div className="empty">Nenhum usuário encontrado.</div>
      )}

      {users.length > 0 && (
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
                  <td><span className="badge gray">{ROLE_LABEL[u.role] ?? u.role}</span></td>
                  <td>{u.provider
                    ? <span className={`badge ${u.provider.available ? 'green' : 'gray'}`}>
                        {u.provider.available ? 'Disponível' : 'Offline'}
                      </span>
                    : '—'}</td>
                  <td>{fmtDate(u.createdAt)}</td>
                  <td>
                    <span className={`badge ${u.active ? 'green' : 'red'}`}>
                      {u.active ? 'Ativo' : 'Suspenso'}
                    </span>
                  </td>
                  <td className="row-actions">
                    <button className="btn btn-sm" onClick={() => openEditor(u)}>Editar</button>
                    <button
                      className={`btn btn-sm ${u.active ? 'danger' : ''}`}
                      disabled={busyId === u.id}
                      onClick={() => toggleActive(u)}
                    >
                      {busyId === u.id ? '…' : u.active ? 'Suspender' : 'Reativar'}
                    </button>
                  </td>
                </tr>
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

      {editing && (
        <div className="drawer-backdrop" onClick={() => setEditing(null)}>
          <aside className="drawer drawer-narrow" onClick={(e) => e.stopPropagation()}>
            <header className="drawer-head">
              <h2>Editar usuário</h2>
              <button className="drawer-close" onClick={() => setEditing(null)} aria-label="Fechar">×</button>
            </header>
            <div className="drawer-body">
              {saveError && <div className="error-msg">{saveError}</div>}
              <label className="field">
                <span>Nome completo</span>
                <input value={draft.name} onChange={(e) => setDraft({ ...draft, name: e.target.value })} />
              </label>
              <label className="field">
                <span>E-mail</span>
                <input
                  type="email"
                  value={draft.email}
                  onChange={(e) => setDraft({ ...draft, email: e.target.value })}
                  placeholder="opcional"
                />
              </label>
              <label className="field">
                <span>Telefone</span>
                <input
                  value={draft.phone}
                  onChange={(e) => setDraft({ ...draft, phone: e.target.value })}
                  placeholder="somente números"
                />
              </label>
              <label className="field">
                <span>Papel</span>
                <select value={draft.role} onChange={(e) => setDraft({ ...draft, role: e.target.value })}>
                  <option value="CLIENT">Passageiro</option>
                  <option value="PROVIDER">Motorista</option>
                  <option value="ADMIN">Administrador</option>
                </select>
              </label>
              <button className="btn" onClick={saveUser} disabled={saving}>
                {saving ? 'Salvando…' : 'Salvar alterações'}
              </button>
            </div>
          </aside>
        </div>
      )}
    </>
  );
}
