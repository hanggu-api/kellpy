import { useCallback, useEffect, useState } from 'react';
import { api } from '../api';
import type { AdminPixSettlement } from '../api';

function currency(value: number, code: string) {
  return new Intl.NumberFormat('pt-BR', {
    style: 'currency',
    currency: code.toUpperCase(),
  }).format(value);
}

export default function PixSettlements() {
  const [items, setItems] = useState<AdminPixSettlement[]>([]);
  const [loading, setLoading] = useState(true);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const result = await api.get<{ data: AdminPixSettlement[]; label: string }>(
        '/admin/mercadopago/pix-settlements',
      );
      setItems(result.data);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Não foi possível carregar os repasses');
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    void load();
  }, [load]);

  async function recordSettlement(item: AdminPixSettlement) {
    const reference = window.prompt(
      `Informe a referência do repasse manual para ${item.provider?.user.name ?? 'o motorista'}:`,
    )?.trim();
    if (!reference) return;
    setBusyId(item.id);
    setError(null);
    try {
      await api.post(`/admin/mercadopago/pix-settlements/${item.id}/settle`, {
        reference,
      });
      await load();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Não foi possível registrar o repasse');
    } finally {
      setBusyId(null);
    }
  }

  return (
    <>
      <header className="page-header">
        <h1 className="page-title">Repasses Pix</h1>
        <button className="btn" disabled={loading} onClick={() => void load()}>
          Atualizar
        </button>
      </header>
      <p className="detail-note">
        Os valores ficam na conta da plataforma. Faça o repasse ao motorista fora do painel e registre a referência aqui.
        Esta tela não movimenta dinheiro.
      </p>
      {error && <div className="error-msg">{error}</div>}
      {loading && items.length === 0 && <div className="loading">Carregando repasses…</div>}
      {!loading && items.length === 0 && !error && (
        <div className="empty">Nenhum repasse Pix aguarda registro.</div>
      )}
      {items.length > 0 && (
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>Motorista</th>
                <th>Passageiro</th>
                <th>Corrida</th>
                <th>Valor</th>
                <th>Pix recebido</th>
                <th>Ação</th>
              </tr>
            </thead>
            <tbody>
              {items.map((item) => (
                <tr key={item.id}>
                  <td>{item.provider?.user.name ?? 'Motorista indisponível'}</td>
                  <td>{item.client.name}</td>
                  <td>
                    {item.serviceRequest
                      ? `${item.serviceRequest.originAddress} → ${item.serviceRequest.destAddress ?? '—'}`
                      : 'Corrida não vinculada'}
                  </td>
                  <td>{currency(item.amount, item.currency)}</td>
                  <td>
                    {item.paidAt
                      ? new Date(item.paidAt).toLocaleString('pt-BR')
                      : new Date(item.createdAt).toLocaleString('pt-BR')}
                  </td>
                  <td>
                    <button
                      className="btn btn-sm"
                      disabled={busyId === item.id || !item.provider}
                      onClick={() => void recordSettlement(item)}
                    >
                      {busyId === item.id ? 'Registrando…' : 'Registrar repasse feito'}
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </>
  );
}
