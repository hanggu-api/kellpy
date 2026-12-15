import { useCallback, useEffect, useState } from 'react';
import {
  dispatchStoreOrder,
  listStoreOrders,
  updateStoreOrderStatus,
} from '../../store-management.api';
import type { StoreOrder } from '../../store-management.api';

interface Props {
  storeId: string;
}

const STATUS_LABELS: Record<string, string> = {
  PENDING: 'Novo pedido',
  ACCEPTED: 'Aceito',
  PREPARING: 'Em preparo',
  READY_FOR_PICKUP: 'Pronto para retirada',
  OUT_FOR_DELIVERY: 'Saiu para entrega',
  COMPLETED: 'Concluído',
  CANCELLED: 'Cancelado',
  CANCELLATION_PENDING: 'Cancelamento solicitado',
};

function nextAction(order: StoreOrder) {
  if (order.status === 'PENDING') return { label: 'Aceitar', status: 'ACCEPTED' };
  if (order.status === 'ACCEPTED') return { label: 'Iniciar preparo', status: 'PREPARING' };
  if (order.status === 'PREPARING') return { label: 'Marcar como pronto', status: 'READY_FOR_PICKUP' };
  if (order.status === 'READY_FOR_PICKUP' && order.deliveryMethod !== 'DELIVERY') {
    return { label: 'Concluir retirada', status: 'COMPLETED' };
  }
  return null;
}

export default function StoreOrdersPanel({ storeId }: Props) {
  const [orders, setOrders] = useState<StoreOrder[]>([]);
  const [loading, setLoading] = useState(true);
  const [busyOrder, setBusyOrder] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      setOrders(await listStoreOrders(storeId));
      setError(null);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Não foi possível carregar os pedidos.');
    } finally {
      setLoading(false);
    }
  }, [storeId]);

  useEffect(() => {
    void load();
  }, [load]);

  async function advance(order: StoreOrder) {
    setBusyOrder(order.id);
    setError(null);
    try {
      if (order.status === 'READY_FOR_PICKUP' && order.deliveryMethod === 'DELIVERY') {
        await dispatchStoreOrder(storeId, order.id);
      } else {
        const action = nextAction(order);
        if (!action) return;
        await updateStoreOrderStatus(storeId, order.id, action.status);
      }
      await load();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Não foi possível atualizar o pedido.');
    } finally {
      setBusyOrder(null);
    }
  }

  return (
    <section className="store-panel">
      <div className="store-panel-heading">
        <div>
          <h2>Pedidos</h2>
          <p className="section-subtitle">Acompanhe e atualize o andamento dos pedidos da sua loja.</p>
        </div>
        <button className="btn btn-secondary" type="button" onClick={() => void load()} disabled={loading}>
          Atualizar
        </button>
      </div>
      {error && <div className="error-msg" role="alert">{error}</div>}
      {loading && orders.length === 0 && <p className="loading">Carregando pedidos...</p>}
      {!loading && orders.length === 0 && !error && <p className="text-dim">Nenhum pedido encontrado.</p>}
      {orders.length > 0 && (
        <div className="table-wrap">
          <table>
            <thead><tr><th>Pedido</th><th>Cliente</th><th>Itens</th><th>Entrega</th><th>Total</th><th>Status</th><th>Ação</th></tr></thead>
            <tbody>
              {orders.map((order) => {
                const action = nextAction(order);
                const dispatch = order.status === 'READY_FOR_PICKUP' && order.deliveryMethod === 'DELIVERY';
                return (
                  <tr key={order.id}>
                    <td><b>{order.id.slice(0, 8)}</b><div className="delivery-location-time">{new Date(order.createdAt).toLocaleString('pt-BR')}</div></td>
                    <td>{order.customerName}</td>
                    <td>{order.items.map((item) => `${item.quantity}x ${item.productName}`).join(', ')}</td>
                    <td>{order.deliveryMethod === 'DELIVERY' ? 'Entrega' : 'Retirada'}</td>
                    <td>{(order.totalCents / 100).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' })}</td>
                    <td><span className="badge gray">{STATUS_LABELS[order.status] ?? order.status}</span></td>
                    <td>
                      {(action || dispatch) && (
                        <button className="btn btn-sm" type="button" disabled={busyOrder === order.id} onClick={() => void advance(order)}>
                          {busyOrder === order.id ? 'Salvando...' : dispatch ? 'Despachar' : action?.label}
                        </button>
                      )}
                    </td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}
