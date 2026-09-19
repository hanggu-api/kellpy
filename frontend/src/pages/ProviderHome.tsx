import { useState, useEffect } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';
import type { ProviderProfile, Earnings } from '../api';

export default function ProviderHome() {
  const navigate = useNavigate();
  const [profile, setProfile] = useState<ProviderProfile | null>(null);
  const [requests, setRequests] = useState<any[]>([]);
  const [earnings, setEarnings] = useState<Earnings | null>(null);
  const [loading, setLoading] = useState(true);
  const [activeTab, setActiveTab] = useState<'radar' | 'wallet' | 'activity'>('radar');
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    const loadData = async () => {
      try {
        const [profileData, requestsData, earningsData] = await Promise.all([
          api.get<ProviderProfile>('/providers/me'),
          api.get<any[]>('/providers/active-requests'),
          api.get<Earnings>('/providers/earnings'),
        ]);
        setProfile(profileData);
        setRequests(requestsData);
        setEarnings(earningsData);
      } catch (err) {
        console.error('[ProviderHome] Erro ao carregar dados:', err);
        setError('Erro ao carregar dados');
      } finally {
        setLoading(false);
      }
    };
    loadData();
  }, []);

  const handleStatusUpdate = async (serviceId: string, status: string) => {
    try {
      await api.post(`/services/${serviceId}/status`, { status });
      setRequests(requests.map((r) => 
        r.serviceRequest?.id === serviceId 
          ? { ...r, serviceRequest: { ...r.serviceRequest, status } }
          : r
      ));
    } catch (err) {
      console.error('[ProviderHome] Erro ao atualizar status:', err);
      setError('Erro ao atualizar status');
    }
  };

  const handleAcceptOffer = async (offerId: string) => {
    try {
      await api.post(`/services/offers/${offerId}/accept-provider`);
      setRequests(requests.filter((r) => r.offerId !== offerId));
    } catch (err) {
      console.error('[ProviderHome] Erro ao aceitar oferta:', err);
      setError('Erro ao aceitar oferta');
    }
  };

  const handlePaymentConfirm = async (serviceId: string) => {
    try {
      await api.post(`/services/${serviceId}/payment`, { method: 'CASH' });
      setRequests(requests.map((r) =>
        r.serviceRequest?.id === serviceId
          ? { ...r, serviceRequest: { ...r.serviceRequest, paymentStatus: 'PAID' } }
          : r
      ));
    } catch (err) {
      console.error('[ProviderHome] Erro ao confirmar pagamento:', err);
      setError('Erro ao confirmar pagamento');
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
          <span className={`badge ${profile?.available ? 'green' : 'gray'}`}>
            {profile?.available ? 'Disponível' : 'Indisponível'}
          </span>
          <button className="btn btn-secondary" onClick={() => { setToken(null); navigate('/login'); }}>Sair</button>
        </div>
      </header>

      {/* Abas */}
      <div className="tabs">
        <button
          className={`tab ${activeTab === 'radar' ? 'active' : ''}`}
          onClick={() => setActiveTab('radar')}
        >
          Radar ({requests.filter((r) => r.status === 'PENDING').length})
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
              const svc = offer.serviceRequest;
              const isPending = offer.status === 'PENDING';
              return (
                <div key={offer.offerId} className="request-card">
                  <div className="request-card-header">
                    <span className="request-title">{svc?.title || 'Sem título'}</span>
                    <span className={`badge ${isPending ? 'yellow' : offer.status === 'ACCEPTED' ? 'blue' : 'green'}`}>
                      {offer.status}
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
                  </div>
                  <div className="request-actions">
                    {isPending && (
                      <button
                        className="btn btn-primary"
                        onClick={() => handleAcceptOffer(offer.offerId)}
                      >
                        Aceitar Viagem
                      </button>
                    )}
                    {offer.status === 'ACCEPTED' && (
                      <button
                        className="btn btn-primary"
                        onClick={() => handleStatusUpdate(svc?.id, 'ARRIVED')}
                      >
                        Marcar Chegada
                      </button>
                    )}
                    {offer.status === 'ARRIVED' && (
                      <button
                        className="btn btn-primary"
                        onClick={() => handleStatusUpdate(svc?.id, 'IN_PROGRESS')}
                      >
                        Iniciar Viagem
                      </button>
                    )}
                    {offer.status === 'IN_PROGRESS' && (
                      <button
                        className="btn btn-primary"
                        onClick={() => handleStatusUpdate(svc?.id, 'COMPLETED')}
                      >
                        Concluir Viagem
                      </button>
                    )}
                    {offer.status === 'COMPLETED' && svc?.paymentStatus === 'PENDING' && (
                      <button
                        className="btn btn-success"
                        onClick={() => handlePaymentConfirm(svc?.id)}
                      >
                        ✓ Confirmar Pagamento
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
          {requests.filter((r) => r.status !== 'PENDING').length === 0 ? (
            <div className="empty-state">
              <span className="empty-icon">📋</span>
              <p>Sem atividade recente</p>
            </div>
          ) : (
            <div className="activity-cards">
              {requests
                .filter((r) => r.status !== 'PENDING')
                .map((offer) => (
                  <div key={offer.offerId} className="activity-card">
                    <div className="activity-header">
                      <span className="activity-status badge blue">{offer.status}</span>
                      <span className="activity-date text-xs text-dim">
                        {new Date(offer.serviceRequest?.createdAt || '').toLocaleDateString('pt-BR')}
                      </span>
                    </div>
                    <div className="activity-route">
                      {offer.serviceRequest?.originAddress} → {offer.serviceRequest?.destAddress}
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
