import { useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';
import type { AdminProvider } from '../api';

export default function Providers() {
  const navigate = useNavigate();
  const [providers, setProviders] = useState<AdminProvider[]>([]);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    api.get<AdminProvider[]>('/admin/providers')
      .then((p) => {
        console.log(`[Providers] ${p.length} prestadores carregados`);
        setProviders(p);
      })
      .catch((e) => {
        console.error('[Providers] Falha ao carregar:', e);
        if (e?.status === 401) { setToken(null); navigate('/login', { replace: true }); return; }
        setError(e instanceof Error ? e.message : 'Erro ao carregar prestadores');
      });
  }, [navigate]);

  if (error) return <div className="error-msg">{error}</div>;
  if (providers.length === 0) return <div className="loading">Carregando prestadores…</div>;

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
    </>
  );
}
