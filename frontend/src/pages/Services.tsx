import { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';
import type { AdminService } from '../api';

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
  OFFERS_SENT: 'blue',
  ACCEPTED: 'blue',
  IN_PROGRESS: 'blue',
  COMPLETED: 'green',
  CANCELLED: 'red',
};

export default function Services() {
  const navigate = useNavigate();
  const [services, setServices] = useState<AdminService[]>([]);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    api.get<AdminService[]>('/admin/services')
      .then((s) => {
        console.log(`[Services] ${s.length} serviços carregados`);
        setServices(s);
      })
      .catch((e) => {
        console.error('[Services] Falha ao carregar:', e);
        if (e?.status === 401) { setToken(null); navigate('/login', { replace: true }); return; }
        setError(e instanceof Error ? e.message : 'Erro ao carregar serviços');
      });
  }, [navigate]);

  if (error) return <div className="error-msg">{error}</div>;
  if (services.length === 0) return <div className="loading">Carregando serviços…</div>;

  return (
    <>
      <h1 className="page-title">Serviços</h1>
      <div className="table-wrap">
        <table>
          <thead>
            <tr>
              <th>Serviço</th><th>Cliente</th><th>Prestador</th><th>Origem → Destino</th><th>Preço</th><th>Status</th><th>Data</th>
            </tr>
          </thead>
          <tbody>
            {services.map((s) => (
              <tr key={s.id}>
                <td>{s.title}</td>
                <td>{s.client?.name ?? '—'}</td>
                <td>{s.provider?.user?.name ?? '—'}</td>
                <td>{s.pickupAddress ?? '—'} → {s.destinationAddress ?? '—'}</td>
                <td>{s.finalPrice != null ? fmtPrice(s.finalPrice) : fmtPrice(s.price)}</td>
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
