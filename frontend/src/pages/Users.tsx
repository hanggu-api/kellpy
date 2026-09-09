import { useCallback, useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';
import type { AdminUser } from '../api';

function fmtDate(iso: string) {
  return new Date(iso).toLocaleDateString('pt-BR');
}

export default function Users() {
  const navigate = useNavigate();
  const [users, setUsers] = useState<AdminUser[]>([]);
  const [error, setError] = useState<string | null>(null);
  const [busyId, setBusyId] = useState<string | null>(null);

  const load = useCallback(() => {
    api.get<AdminUser[]>('/admin/users')
      .then((u) => {
        console.log(`[Users] ${u.length} usuários carregados`);
        setUsers(u);
      })
      .catch((e) => {
        console.error('[Users] Falha ao carregar:', e);
        if (e?.status === 401) { setToken(null); navigate('/login', { replace: true }); return; }
        setError(e instanceof Error ? e.message : 'Erro ao carregar usuários');
      });
  }, [navigate]);

  useEffect(() => { load(); }, [load]);

  async function toggleActive(u: AdminUser) {
    setBusyId(u.id);
    try {
      await api.patch(`/admin/users/${u.id}/status`, { active: !u.active });
      console.log(`[Users] Usuário ${u.name} → active=${!u.active}`);
      load();
    } catch (e) {
      console.error('[Users] Falha ao atualizar status:', e);
      setError(e instanceof Error ? e.message : 'Erro ao atualizar usuário');
    } finally {
      setBusyId(null);
    }
  }

  if (error) return <div className="error-msg">{error}</div>;
  if (users.length === 0) return <div className="loading">Carregando usuários…</div>;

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
    </>
  );
}
