import { useCallback, useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';
import type { DashboardData, AdminMetrics } from '../api';

function fmtDate(iso: string) {
  return new Date(iso).toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'short' });
}

function fmtMoney(v: number) {
  return v.toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' });
}

function fmtPercent(v: number) {
  return `${(v * 100).toFixed(1)}%`;
}

const STATUS_BADGE: Record<string, string> = {
  PENDING: 'yellow',
  OFFERS_SENT: 'blue',
  OFFERED: 'blue',
  ACCEPTED: 'blue',
  ARRIVED: 'blue',
  IN_PROGRESS: 'blue',
  COMPLETED: 'green',
  CANCELLED: 'red',
};

const WINDOWS = [7, 30, 90];

export default function Dashboard() {
  const navigate = useNavigate();
  const [data, setData] = useState<DashboardData | null>(null);
  const [metrics, setMetrics] = useState<AdminMetrics | null>(null);
  const [days, setDays] = useState(30);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(() => {
    const handleError = (e: unknown) => {
      if ((e as { status?: number })?.status === 401) {
        setToken(null);
        navigate('/login', { replace: true });
        return;
      }
      setError(e instanceof Error ? e.message : 'Erro ao carregar o painel');
    };
    api.get<DashboardData>('/admin/dashboard').then(setData).catch(handleError);
    api.get<AdminMetrics>(`/admin/metrics?days=${days}`).then(setMetrics).catch(handleError);
  }, [navigate, days]);

  useEffect(() => { load(); }, [load]);

  if (error) return <div className="error-msg">{error}</div>;
  if (!data) return <div className="loading">Carregando métricas…</div>;

  // A barra mais alta define a escala; sem isso um pico achataria o restante.
  const peak = Math.max(1, ...(metrics?.daily.map((d) => d.count) ?? [1]));

  return (
    <>
      <div className="page-header">
        <h1 className="page-title">Dashboard</h1>
        <div className="filter-bar">
          <button className="btn" onClick={() => navigate('/users?tab=stores')}>
            Gerenciar lojas
          </button>
          {WINDOWS.map((w) => (
            <button key={w} className={`btn btn-sm ${days === w ? '' : 'secondary'}`} onClick={() => setDays(w)}>
              {w} dias
            </button>
          ))}
        </div>
      </div>

      <div className="stats-grid">
        <div className="stat-card primary"><div className="value">{data.users}</div><div className="label">Usuários</div></div>
        <div className="stat-card green"><div className="value">{data.providers}</div><div className="label">Prestadores</div></div>
        <div className="stat-card"><div className="value">{data.services}</div><div className="label">Serviços</div></div>
        <div className="stat-card yellow"><div className="value">{data.inProgress}</div><div className="label">Em andamento</div></div>
        <div className="stat-card green"><div className="value">{data.completed}</div><div className="label">Concluídos</div></div>
      </div>

      {metrics && (
        <>
          <h2 className="section-title">Desempenho dos últimos {metrics.days} dias</h2>
          <div className="stats-grid">
            <div className="stat-card">
              <div className="value">{fmtMoney(metrics.revenue)}</div>
              <div className="label">Receita concluída</div>
            </div>
            <div className="stat-card">
              <div className="value">{fmtMoney(metrics.ticket)}</div>
              <div className="label">Ticket médio</div>
            </div>
            <div className="stat-card green">
              <div className="value">{fmtPercent(metrics.completionRate)}</div>
              <div className="label">Taxa de conclusão</div>
            </div>
            <div className="stat-card yellow">
              <div className="value">{fmtPercent(metrics.cancellationRate)}</div>
              <div className="label">Taxa de cancelamento</div>
            </div>
            <div className="stat-card">
              <div className="value">{metrics.ratingAvg != null ? `★ ${metrics.ratingAvg.toFixed(1)}` : '—'}</div>
              <div className="label">Avaliação ({metrics.ratingCount})</div>
            </div>
          </div>

          <h2 className="section-title">Viagens por dia</h2>
          <div className="chart">
            {metrics.daily.map((d) => (
              <div key={d.date} className="chart-col" title={`${d.date}: ${d.count} viagem(ns)`}>
                <div className="chart-bar" style={{ height: `${(d.count / peak) * 100}%` }} />
                <span className="chart-label">
                  {new Date(`${d.date}T12:00:00`).toLocaleDateString('pt-BR', { day: '2-digit', month: '2-digit' })}
                </span>
              </div>
            ))}
          </div>

          <h2 className="section-title">Situação das viagens</h2>
          <div className="table-wrap">
            <table>
              <thead><tr><th>Status</th><th>Viagens</th><th>Participação</th></tr></thead>
              <tbody>
                {Object.entries(metrics.byStatus).map(([status, count]) => (
                  <tr key={status}>
                    <td><span className={`badge ${STATUS_BADGE[status] ?? 'gray'}`}>{status}</span></td>
                    <td>{count}</td>
                    <td>{metrics.total > 0 ? fmtPercent(count / metrics.total) : '0%'}</td>
                  </tr>
                ))}
                {Object.keys(metrics.byStatus).length === 0 && (
                  <tr><td colSpan={3} className="empty">Nenhuma viagem no período.</td></tr>
                )}
              </tbody>
            </table>
          </div>
        </>
      )}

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
