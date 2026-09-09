import { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';
import type { DashboardData } from '../api';

function fmtDate(iso: string) {
  return new Date(iso).toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'short' });
}

const STATUS_BADGE: Record<string, string> = {
  PENDING: 'yellow',
  OFFERS_SENT: 'blue',
  ACCEPTED: 'blue',
  IN_PROGRESS: 'blue',
  COMPLETED: 'green',
  CANCELLED: 'red',
};

export default function Dashboard() {
  const navigate = useNavigate();
  const [data, setData] = useState<DashboardData | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    api.get<DashboardData>('/admin/dashboard')
      .then((d) => {
        console.log('[Dashboard] Métricas carregadas:', d);
        setData(d);
      })
      .catch((e) => {
        console.error('[Dashboard] Falha ao carregar métricas:', e);
        if (e?.status === 401) {
          setToken(null);
          navigate('/login', { replace: true });
          return;
        }
        setError(e instanceof Error ? e.message : 'Erro ao carregar dashboard');
      });
  }, [navigate]);

  if (error) return <div className="error-msg">{error}</div>;
  if (!data) return <div className="loading">Carregando métricas…</div>;

  return (
    <>
      <h1 className="page-title">Dashboard</h1>
      <div className="stats-grid">
        <div className="stat-card primary"><div className="value">{data.users}</div><div className="label">Usuários</div></div>
        <div className="stat-card green"><div className="value">{data.providers}</div><div className="label">Prestadores</div></div>
        <div className="stat-card"><div className="value">{data.services}</div><div className="label">Serviços</div></div>
        <div className="stat-card yellow"><div className="value">{data.inProgress}</div><div className="label">Em andamento</div></div>
        <div className="stat-card green"><div className="value">{data.completed}</div><div className="label">Concluídos</div></div>
      </div>

      <h2 className="section-title">Últimos 15 serviços</h2>
      <div className="table-wrap">
        <table>
          <thead>
            <tr>
              <th>Serviço</th><th>Cliente</th><th>Prestador</th><th>Status</th><th>Data</th>
            </tr>
          </thead>
          <tbody>
            {data.recent.length === 0 && (
              <tr><td colSpan={5} className="empty">Nenhum serviço registrado ainda</td></tr>
            )}
            {data.recent.map((s) => (
              <tr key={s.id}>
                <td>{s.title}</td>
                <td>{s.client}</td>
                <td>{s.provider ?? '—'}</td>
                <td><span className={`badge ${STATUS_BADGE[s.status] ?? 'gray'}`}>{s.status}</span></td>
                <td>{fmtDate(s.createdAt)}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </>
  );
}
