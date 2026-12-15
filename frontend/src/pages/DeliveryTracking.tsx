import { useCallback, useRef, useState } from 'react';
import { api } from '../api';
import type { AdminLiveDelivery, AdminLiveDeliveriesResponse } from '../api';
import { useVisibilityPolling } from '../hooks/useVisibilityPolling';

const REFRESH_INTERVAL_MS = 15_000;
const STALE_AFTER_MS = 120_000;

function formatTime(value: string | null) {
  if (!value) return 'Sem posição recebida';
  const date = new Date(value);
  return Number.isNaN(date.getTime())
    ? 'Horário inválido'
    : date.toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'short' });
}

function isLocationStale(value: string | null) {
  if (!value) return true;
  const timestamp = new Date(value).getTime();
  return !Number.isFinite(timestamp) || Date.now() - timestamp > STALE_AFTER_MS;
}

function locationUrl(lat: number, lng: number) {
  return `https://www.google.com/maps/search/?api=1&query=${lat},${lng}`;
}

function routeUrl(delivery: AdminLiveDelivery) {
  if (
    delivery.lat === null ||
    delivery.lng === null ||
    delivery.destinationLat === null ||
    delivery.destinationLng === null
  ) {
    return null;
  }
  const origin = `${delivery.lat},${delivery.lng}`;
  const destination = `${delivery.destinationLat},${delivery.destinationLng}`;
  return `https://www.google.com/maps/dir/?api=1&origin=${origin}&destination=${destination}`;
}

export default function DeliveryTracking() {
  const [deliveries, setDeliveries] = useState<AdminLiveDelivery[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const lastUpdated = useRef<string | null>(null);
  const requestInProgress = useRef(false);

  const load = useCallback(async () => {
    if (requestInProgress.current) return;
    requestInProgress.current = true;
    try {
      const response = await api.get<AdminLiveDeliveriesResponse>('/admin/live-deliveries');
      setDeliveries(response.data);
      lastUpdated.current = new Date().toISOString();
      setError(null);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Não foi possível carregar as entregas.');
    } finally {
      requestInProgress.current = false;
      setLoading(false);
    }
  }, []);

  useVisibilityPolling(load, REFRESH_INTERVAL_MS);

  return (
    <>
      <header className="page-header">
        <div>
          <h1 className="page-title">Entregas ao vivo</h1>
          <p className="section-subtitle">
            Posições dos entregadores em pedidos ativos. Atualização automática a cada 15 segundos.
          </p>
        </div>
        <button className="btn btn-secondary" onClick={() => void load()} disabled={loading}>
          {loading ? 'Atualizando...' : 'Atualizar agora'}
        </button>
      </header>

      {error && <div className="error-msg" role="alert">{error}</div>}
      {loading && deliveries.length === 0 && <div className="loading">Carregando entregas ativas...</div>}
      {!loading && deliveries.length === 0 && !error && (
        <div className="empty">Nenhuma entrega está em andamento.</div>
      )}

      {deliveries.length > 0 && (
        <>
          <div className="delivery-tracking-summary">
            <strong>{deliveries.length}</strong>
            <span>{deliveries.length === 1 ? 'entrega ativa' : 'entregas ativas'}</span>
            <span className="text-dim">
              Consulta concluída às {formatTime(lastUpdated.current)}
            </span>
          </div>
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th>Pedido</th>
                  <th>Loja</th>
                  <th>Entregador</th>
                  <th>Etapa</th>
                  <th>Última posição</th>
                  <th>Mapa</th>
                </tr>
              </thead>
              <tbody>
                {deliveries.map((delivery) => {
                  const stale = isLocationStale(delivery.locationUpdatedAt);
                  const destination = routeUrl(delivery);
                  return (
                    <tr key={delivery.id}>
                      <td><b>{delivery.orderId.slice(0, 8)}</b></td>
                      <td>{delivery.storeName}</td>
                      <td>{delivery.courierName}</td>
                      <td>
                        <span className={`badge ${delivery.assignmentStatus === 'PICKED_UP' ? 'green' : 'gray'}`}>
                          {delivery.assignmentStatus === 'PICKED_UP' ? 'Saiu para entrega' : 'Aguardando retirada'}
                        </span>
                      </td>
                      <td>
                        <span className={`badge ${stale ? 'yellow' : 'green'}`}>
                          {stale ? 'Sinal desatualizado' : 'Posição recente'}
                        </span>
                        <div className="delivery-location-time">{formatTime(delivery.locationUpdatedAt)}</div>
                      </td>
                      <td>
                        {delivery.lat !== null && delivery.lng !== null ? (
                          <div className="delivery-map-links">
                            <a href={locationUrl(delivery.lat, delivery.lng)} target="_blank" rel="noreferrer">
                              Posição
                            </a>
                            {destination && (
                              <a href={destination} target="_blank" rel="noreferrer">
                                Trajeto
                              </a>
                            )}
                          </div>
                        ) : (
                          <span className="text-dim">Sem GPS</span>
                        )}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        </>
      )}
    </>
  );
}
