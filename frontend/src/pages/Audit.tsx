import { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';
import type { AuditLog } from '../api';

function fmtDate(iso: string) {
  return new Date(iso).toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'medium' });
}

export default function Audit() {
  const navigate = useNavigate();
  const [logs, setLogs] = useState<AuditLog[]>([]);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    api.get<AuditLog[]>('/admin/audit-logs?take=200')
      .then(setLogs)
      .catch((e) => {
        if (e?.status === 401) {
          setToken(null);
          navigate('/login', { replace: true });
          return;
        }
        setError(e instanceof Error ? e.message : 'Erro ao carregar auditoria');
      });
  }, [navigate]);

  if (error) return <div className="error-msg">{error}</div>;
  if (logs.length === 0) return <div className="loading">Carregando auditoria…</div>;

  return (
    <>
      <h1 className="page-title">Auditoria operacional</h1>
      <p className="section-subtitle">Eventos críticos de acesso, corrida e operação.</p>
      <div className="table-wrap">
        <table>
          <thead>
            <tr><th>Data</th><th>Ação</th><th>Entidade</th><th>Responsável</th><th>IP</th></tr>
          </thead>
          <tbody>
            {logs.map((log) => (
              <tr key={log.id}>
                <td>{fmtDate(log.createdAt)}</td>
                <td><span className="badge blue">{log.action}</span></td>
                <td>{log.entityType}{log.entityId ? ` · ${log.entityId.slice(0, 8)}` : ''}</td>
                <td>{log.actorId?.slice(0, 8) ?? 'Sistema'}</td>
                <td>{log.ip ?? '—'}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </>
  );
}
