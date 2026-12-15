import { useState, useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, logout } from '../api';
import type { ProviderProfile, Earnings } from '../api';
import { useVisibilityPolling } from '../hooks/useVisibilityPolling';

interface DriverOffer {
  offerId: string;
  price: number | null;
  message: string | null;
  status: string;
  service: {
    id: string;
    title: string;
    status: string;
    category: string;
    originAddress: string;
    destAddress: string | null;
    createdAt: string;
    paymentMethod: string;
    paymentStatus: string;
  };
}

const ACTIVE_RIDE_STATUSES = ['ACCEPTED', 'MISSED_PICKUP', 'ARRIVED', 'IN_PROGRESS'];

function currentPosition(): Promise<GeolocationPosition> {
  return new Promise((resolve, reject) => {
    if (!navigator.geolocation) {
      reject(new Error('Este navegador não oferece localização GPS.'));
      return;
    }
    navigator.geolocation.getCurrentPosition(resolve, reject, {
      enableHighAccuracy: true,
      maximumAge: 10_000,
      timeout: 15_000,
    });
  });
}

function positionPayload(position: GeolocationPosition) {
  return {
    lat: position.coords.latitude,
    lng: position.coords.longitude,
    ...(position.coords.heading == null ? {} : { heading: position.coords.heading }),
    ...(position.coords.speed == null ? {} : { speedKmh: position.coords.speed * 3.6 }),
  };
}

export default function ProviderHome() {
  const navigate = useNavigate();
  const [profile, setProfile] = useState<ProviderProfile | null>(null);
  const [requests, setRequests] = useState<DriverOffer[]>([]);
  const [earnings, setEarnings] = useState<Earnings | null>(null);
  const [loading, setLoading] = useState(true);
  const [activeTab, setActiveTab] = useState<'radar' | 'wallet' | 'activity'>('radar');
  const [error, setError] = useState<string | null>(null);
  const [locationStatus, setLocationStatus] = useState<string | null>(null);
  const [updatingAvailability, setUpdatingAvailability] = useState(false);
  const [workingServiceId, setWorkingServiceId] = useState<string | null>(null);
  const [pinByService, setPinByService] = useState<Record<string, string>>({});
  const [refreshVersion, setRefreshVersion] = useState(0);
  const [stripeConnectStatus, setStripeConnectStatus] = useState<{
    connected: boolean;
    transfersEnabled: boolean;
  } | null>(null);
  const [connectingStripe, setConnectingStripe] = useState(false);

  useEffect(() => {
    let active = true;
    const loadData = async () => {
      try {
        const [profileData, requestsData, earningsData] = await Promise.all([
          api.get<ProviderProfile>('/providers/me'),
          api.get<DriverOffer[]>('/providers/active-requests'),
          api.get<Earnings>('/providers/earnings'),
        ]);
        if (active) {
          setProfile(profileData);
          setRequests(requestsData);
          setEarnings(earningsData);
          setError(null);
        }
      } catch (err) {
        console.error('[ProviderHome] Erro ao carregar dados:', err);
        if (active) setError(err instanceof Error ? err.message : 'Erro ao carregar dados');
      } finally {
        if (active) setLoading(false);
      }
    };
    void loadData();
    return () => {
      active = false;
    };
  }, [refreshVersion]);

  useVisibilityPolling(async () => {
    const [profileData, requestsData, earningsData] = await Promise.all([
      api.get<ProviderProfile>('/providers/me'),
      api.get<DriverOffer[]>('/providers/active-requests'),
      api.get<Earnings>('/providers/earnings'),
    ]);
    setProfile(profileData);
    setRequests(requestsData);
    setEarnings(earningsData);
    setError(null);
  }, 10_000);

  const hasActiveRide = requests.some((offer) => ACTIVE_RIDE_STATUSES.includes(offer.service.status));

  useEffect(() => {
    void api.get<{ connected: boolean; transfersEnabled: boolean }>('/payments/connect/status')
      .then(setStripeConnectStatus)
      .catch((statusError) => setError(statusError instanceof Error ? statusError.message : 'Não foi possível consultar o Stripe'));
  }, []);

  const handleStripeConnect = async () => {
    setConnectingStripe(true);
    setError(null);
    try {
      const result = await api.post<{ url: string }>('/payments/connect/onboarding-link', {});
      window.location.assign(result.url);
    } catch (connectError) {
      setError(connectError instanceof Error ? connectError.message : 'Não foi possível iniciar o cadastro Stripe');
      setConnectingStripe(false);
    }
  };

  useEffect(() => {
    if (!profile?.available && !hasActiveRide) return;
    if (!navigator.geolocation) {
      setLocationStatus('GPS indisponível neste navegador');
      return;
    }

    let lastSentAt = 0;
    const watchId = navigator.geolocation.watchPosition((position) => {
      if (Date.now() - lastSentAt < 10_000) return;
      lastSentAt = Date.now();
      void api.post('/providers/location', positionPayload(position))
        .then(() => setLocationStatus('GPS atualizado'))
        .catch((locationError) => {
          setLocationStatus(locationError instanceof Error ? locationError.message : 'Falha ao enviar GPS');
        });
    }, (geoError) => {
      setLocationStatus(geoError.message || 'Permita o acesso à localização para receber corridas');
    }, { enableHighAccuracy: true, maximumAge: 10_000, timeout: 20_000 });

    return () => navigator.geolocation.clearWatch(watchId);
  }, [hasActiveRide, profile?.available]);

  const handleAvailabilityChange = async (available: boolean) => {
    setUpdatingAvailability(true);
    setError(null);
    try {
      if (available) {
        const position = await currentPosition();
        await api.post('/providers/location', positionPayload(position));
      }
      const updated = await api.patch<{ available: boolean }>('/providers/availability', { available });
      setProfile((current) => current ? { ...current, available: updated.available } : current);
      setLocationStatus(available ? 'GPS atualizado' : null);
    } catch (availabilityError) {
      setError(availabilityError instanceof Error ? availabilityError.message : 'Não foi possível alterar disponibilidade');
    } finally {
      setUpdatingAvailability(false);
    }
  };

  const handleStatusUpdate = async (serviceId: string, status: string, pin?: string) => {
    setWorkingServiceId(serviceId);
    setError(null);
    try {
      const body: { status: string; pin?: string } = { status };
      if (status === 'ARRIVED') {
        const position = await currentPosition();
        await api.post('/providers/location', positionPayload(position));
      }
      if (pin) body.pin = pin;
      await api.post(`/services/${serviceId}/status`, body);
      if (status === 'IN_PROGRESS') {
        setPinByService((current) => ({ ...current, [serviceId]: '' }));
      }
      setRefreshVersion((version) => version + 1);
    } catch (statusError) {
      setError(statusError instanceof Error ? statusError.message : 'Erro ao atualizar status');
    } finally {
      setWorkingServiceId(null);
    }
  };

  const handleAcceptOffer = async (offerId: string) => {
    const offer = requests.find((item) => item.offerId === offerId);
    if (!offer) return;
    setWorkingServiceId(offer.service.id);
    try {
      setError(null);
      await api.post(`/services/offers/${offerId}/accept-provider`);
      setRefreshVersion((version) => version + 1);
    } catch (acceptError) {
      setError(acceptError instanceof Error ? acceptError.message : 'Erro ao aceitar oferta');
    } finally {
      setWorkingServiceId(null);
    }
  };

  const handleDeclineOffer = async (offerId: string, serviceId: string) => {
    setWorkingServiceId(serviceId);
    try {
      setError(null);
      await api.post(`/services/offers/${offerId}/decline`);
      setRefreshVersion((version) => version + 1);
    } catch (declineError) {
      setError(declineError instanceof Error ? declineError.message : 'Erro ao recusar oferta');
    } finally {
      setWorkingServiceId(null);
    }
  };

  const handleCancelRide = async (serviceId: string) => {
    if (!window.confirm('Cancelar esta corrida?')) return;
    setWorkingServiceId(serviceId);
    try {
      setError(null);
      await api.post(`/services/${serviceId}/status`, {
        status: 'CANCELLED',
        reason: 'Cancelamento solicitado pelo motorista',
      });
      setRefreshVersion((version) => version + 1);
    } catch (cancelError) {
      setError(cancelError instanceof Error ? cancelError.message : 'Erro ao cancelar corrida');
    } finally {
      setWorkingServiceId(null);
    }
  };

  const handlePaymentConfirm = async (serviceId: string, method: 'CASH' | 'DIRECT') => {
    try {
      setError(null);
      await api.post(`/services/${serviceId}/payment`, { method });
      setRefreshVersion((version) => version + 1);
    } catch (paymentError) {
      setError(paymentError instanceof Error ? paymentError.message : 'Erro ao confirmar pagamento');
    }
  };

  if (loading) return <div className="page-wrapper"><div className="loading">Carregando...</div></div>;

  return (
    <div className="page-wrapper">
      <header className="page-header">
        <div>
          <h1>Radar do Motorista</h1>
          <p className="text-dim">{profile?.user?.name || 'Motorista'}</p>
        </div>
        <div className="header-actions">
          <label className="availability-toggle">
            <input
              type="checkbox"
              checked={Boolean(profile?.active && profile.available)}
              disabled={updatingAvailability || !profile?.active}
              onChange={(event) => void handleAvailabilityChange(event.target.checked)}
            />
            <span>{!profile?.active ? 'Cadastro inativo' : updatingAvailability ? 'Atualizando...' : profile.available ? 'Disponível' : 'Ficar disponível'}</span>
          </label>
          <button className="btn btn-secondary" onClick={() => void logout().then(() => navigate('/login'))}>Sair</button>
        </div>
      </header>
      {locationStatus && <p className="text-xs text-dim" role="status">{locationStatus}</p>}

      {/* Abas */}
      <div className="tabs">
        <button
          className={`tab ${activeTab === 'radar' ? 'active' : ''}`}
          onClick={() => setActiveTab('radar')}
        >
          Radar ({requests.filter((offer) => offer.status === 'PENDING').length})
        </button>
        <button
          className={`tab ${activeTab === 'wallet' ? 'active' : ''}`}
          onClick={() => setActiveTab('wallet')}
        >
          Carteira
        </button>
        <button
          className={`tab ${activeTab === 'activity' ? 'active' : ''}`}
          onClick={() => setActiveTab('activity')}
        >
          Atividade
        </button>
      </div>

      {error && <div className="error-msg">{error}</div>}

      {/* Conteúdo das abas */}
      {activeTab === 'radar' && (
        <div className="requests-list">
          {requests.length === 0 ? (
            <div className="empty-state">
              <span className="empty-icon">📡</span>
              <p>Nenhuma solicitação disponível</p>
              <span className="text-xs text-dim">Aguarde novas solicitações de passageiros</span>
            </div>
          ) : (
            requests.map((offer) => {
              const svc = offer.service;
              const isPending = offer.status === 'PENDING';
              const isWorking = workingServiceId === svc.id;
              return (
                <div key={offer.offerId} className="request-card">
                  <div className="request-card-header">
                    <span className="request-title">{svc?.title || 'Sem título'}</span>
                    <span className={`badge ${isPending ? 'yellow' : svc.status === 'COMPLETED' ? 'green' : 'blue'}`}>
                      {svc.status}
                    </span>
                  </div>
                  <div className="request-card-body">
                    <div className="request-route">
                      <span className="route-point">● {svc?.originAddress || 'Sem origem'}</span>
                      <span className="route-arrow">→</span>
                      <span className="route-point">● {svc?.destAddress || 'Destino não informado'}</span>
                    </div>
                    <div className="request-price">
                      <span className="price-label">Valor ofertado:</span>
                      <span className="price-value">R$ {offer.price != null ? offer.price.toFixed(2) : 'N/A'}</span>
                    </div>
                    <div className="text-xs text-dim">
                      Pagamento: {svc.paymentMethod === 'DIRECT' ? 'Direto com o motorista' : svc.paymentMethod}
                    </div>
                  </div>
                  <div className="request-actions">
                    {isPending && (
                      <>
                        <button
                          className="btn btn-primary"
                          disabled={isWorking}
                          onClick={() => void handleAcceptOffer(offer.offerId)}
                        >
                          Aceitar Viagem
                        </button>
                        <button
                          className="btn btn-secondary"
                          disabled={isWorking}
                          onClick={() => void handleDeclineOffer(offer.offerId, svc.id)}
                        >
                          Recusar
                        </button>
                      </>
                    )}
                    {['ACCEPTED', 'MISSED_PICKUP'].includes(svc.status) && (
                      <button
                        className="btn btn-primary"
                        disabled={isWorking}
                        onClick={() => void handleStatusUpdate(svc.id, 'ARRIVED')}
                      >
                        {isWorking ? 'Atualizando...' : 'Marcar chegada'}
                      </button>
                    )}
                    {svc.status === 'ARRIVED' && (
                      <div className="driver-pin-action">
                        <label htmlFor={`boarding-pin-${svc.id}`}>PIN de embarque</label>
                        <input
                          id={`boarding-pin-${svc.id}`}
                          className="form-input"
                          type="text"
                          inputMode="numeric"
                          autoComplete="one-time-code"
                          maxLength={4}
                          pattern="[0-9]{4}"
                          value={pinByService[svc.id] ?? ''}
                          onChange={(event) => setPinByService((current) => ({
                            ...current,
                            [svc.id]: event.target.value.replace(/\D/g, '').slice(0, 4),
                          }))}
                        />
                        <button
                          className="btn btn-primary"
                          disabled={isWorking || (pinByService[svc.id] ?? '').length !== 4}
                          onClick={() => void handleStatusUpdate(svc.id, 'IN_PROGRESS', pinByService[svc.id])}
                        >
                          Iniciar viagem
                        </button>
                      </div>
                    )}
                    {svc.status === 'IN_PROGRESS' && (
                      <button
                        className="btn btn-primary"
                        disabled={isWorking}
                        onClick={() => void handleStatusUpdate(svc.id, 'COMPLETED')}
                      >
                        Concluir Viagem
                      </button>
                    )}
                    {svc.status === 'COMPLETED' && svc.paymentStatus === 'PENDING' && ['CASH', 'DIRECT'].includes(svc.paymentMethod) && (
                      <button
                        className="btn btn-success"
                        disabled={isWorking}
                        onClick={() => void handlePaymentConfirm(
                          svc.id,
                          svc.paymentMethod === 'DIRECT' ? 'DIRECT' : 'CASH',
                        )}
                      >
                        ✓ Confirmar recebimento
                      </button>
                    )}
                    {ACTIVE_RIDE_STATUSES.includes(svc.status) && (
                      <button
                        className="btn btn-secondary"
                        disabled={isWorking}
                        onClick={() => void handleCancelRide(svc.id)}
                      >
                        Cancelar corrida
                      </button>
                    )}
                  </div>
                </div>
              );
            })
          )}
        </div>
      )}

      {activeTab === 'wallet' && (
        <div className="wallet-panel">
          <h2 className="section-title">Carteira</h2>
          <section className="payment-notice">
            <h3>Recebimentos pelo Stripe</h3>
            <p>{stripeConnectStatus?.transfersEnabled
              ? 'Sua conta está pronta para receber repasses das corridas.'
              : stripeConnectStatus?.connected
                ? 'Conclua a verificação da conta para receber corridas pagas online.'
                : 'Conecte sua conta Stripe para aceitar corridas pagas com cartão ou Pix.'}</p>
            <button
              className="btn btn-primary"
              disabled={connectingStripe || stripeConnectStatus?.transfersEnabled === true}
              onClick={() => void handleStripeConnect()}
            >
              {connectingStripe ? 'Abrindo cadastro...' : stripeConnectStatus?.transfersEnabled ? 'Conta conectada' : 'Configurar recebimentos'}
            </button>
            <button
              className="btn btn-secondary"
              onClick={() => void api.get<{ connected: boolean; transfersEnabled: boolean }>('/payments/connect/status').then(setStripeConnectStatus)}
            >
              Atualizar status
            </button>
          </section>
          <div className="wallet-cards">
            <div className="wallet-card">
              <div className="wallet-label">Recebido</div>
              <div className="wallet-value">R$ {earnings?.received.toFixed(2) || '0,00'}</div>
              <div className="wallet-note">Pagamentos confirmados</div>
            </div>
            <div className="wallet-card">
              <div className="wallet-label">Pendente</div>
              <div className="wallet-value">R$ {earnings?.pending.toFixed(2) || '0,00'}</div>
              <div className="wallet-note">Viagem concluída, aguardando pagamento</div>
            </div>
            <div className="wallet-card">
              <div className="wallet-label">Total de Viagens</div>
              <div className="wallet-value">{earnings?.completedTrips || 0}</div>
              <div className="wallet-note">Viagens concluídas</div>
            </div>
          </div>
          <div className="wallet-method">
            <h4>Método de Pagamento</h4>
            <span className="badge green">Dinheiro (CASH)</span>
            <p className="text-xs text-dim">Receba o pagamento em dinheiro ao final de cada viagem</p>
          </div>
        </div>
      )}

      {activeTab === 'activity' && (
        <div className="activity-list">
          <h2 className="section-title">Atividade Recente</h2>
          {requests.filter((offer) => !['PENDING', 'OFFERED'].includes(offer.service.status)).length === 0 ? (
            <div className="empty-state">
              <span className="empty-icon">📋</span>
              <p>Sem atividade recente</p>
            </div>
          ) : (
            <div className="activity-cards">
              {requests
                .filter((offer) => !['PENDING', 'OFFERED'].includes(offer.service.status))
                .map((offer) => (
                  <div key={offer.offerId} className="activity-card">
                    <div className="activity-header">
                      <span className="activity-status badge blue">{offer.service.status}</span>
                      <span className="activity-date text-xs text-dim">
                        {new Date(offer.service.createdAt).toLocaleDateString('pt-BR')}
                      </span>
                    </div>
                    <div className="activity-route">
                      {offer.service.originAddress} → {offer.service.destAddress}
                    </div>
                    <div className="activity-price">
                      <span className="price-label">Valor:</span>
                      <span className="price-value">R$ {offer.price != null ? offer.price.toFixed(2) : 'N/A'}</span>
                    </div>
                  </div>
                ))}
            </div>
          )}
        </div>
      )}
    </div>
  );
}
