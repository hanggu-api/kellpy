import { lazy, Suspense, useState, useEffect, useRef } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, ApiError, logout } from '../api';
import AddressAutocomplete, { type RideAddress } from '../components/AddressAutocomplete';

const MercadoPagoCardForm = lazy(() => import('../components/MercadoPagoCardForm'));

type RideQuote = {
  amount: number;
  baseFare: number;
  pendingCancellationFee: number;
  pendingCardFareBalance: number;
};

export default function ClientHome() {
  const navigate = useNavigate();
  const [user, setUser] = useState<{ name: string; email: string | null; phone: string | null } | null>(null);
  const [loading, setLoading] = useState(true);
  const [origin, setOrigin] = useState<RideAddress>({ address: '', lat: null, lng: null });
  const [destination, setDestination] = useState<RideAddress>({ address: '', lat: null, lng: null });
  const [category, setCategory] = useState('carro');
  const [paymentMethod, setPaymentMethod] = useState<'PIX' | 'CARD' | 'CASH'>('CASH');
  const [cardQuote, setCardQuote] = useState<RideQuote | null>(null);
  const [mercadoPagoPublicKey, setMercadoPagoPublicKey] = useState<string | null>(null);
  const [creating, setCreating] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const rideRequestAttempt = useRef<{ fingerprint: string; key: string } | null>(null);

  useEffect(() => {
    const loadData = async () => {
      try {
        const userData = await api.get<{ id: string; name: string; email: string | null; phone: string | null }>('/auth/me');
        setUser(userData);
      } catch (err) {
        console.error('[ClientHome] Erro:', err);
      } finally {
        setLoading(false);
      }
    };
    loadData();
  }, []);

  const handleCreateRequest = async () => {
    if (!origin.address || origin.lat == null || origin.lng == null ||
        !destination.address || destination.lat == null || destination.lng == null) {
      setError('Selecione origem e destino nas sugestões de endereço');
      return;
    }
    setCreating(true); setError(null);
    try {
      if (paymentMethod === 'CARD') {
        const [quote, paymentConfig] = await Promise.all([
          api.post<RideQuote>('/services/quote', {
            category,
            originLat: origin.lat,
            originLng: origin.lng,
            destLat: destination.lat,
            destLng: destination.lng,
            paymentMethod,
          }),
          api.get<{ publicKey: string | null }>('/payments/public-config'),
        ]);
        if (!paymentConfig.publicKey) {
          throw new Error('Pagamento com cartão não está configurado no servidor.');
        }
        if (!user?.email) {
          throw new Error('Informe um e-mail válido no perfil antes de solicitar uma corrida no crédito.');
        }
        setCardQuote(quote);
        setMercadoPagoPublicKey(paymentConfig.publicKey);
        return;
      }
      const payload = {
        title: 'Corrida Flowai',
        category,
        originAddress: origin.address,
        originLat: origin.lat,
        originLng: origin.lng,
        destAddress: destination.address,
        destLat: destination.lat,
        destLng: destination.lng,
        paymentMethod,
      };
      const fingerprint = JSON.stringify(payload);
      if (rideRequestAttempt.current?.fingerprint !== fingerprint) {
        rideRequestAttempt.current = { fingerprint, key: crypto.randomUUID() };
      }
      const response = await api.post<{ id: string }>('/services', payload, {
        'Idempotency-Key': rideRequestAttempt.current.key,
      });
      rideRequestAttempt.current = null;
      navigate(`/client/ride/${response.id}`);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Erro ao criar pedido');
    } finally {
      setCreating(false);
    }
  };

  const handleCardRideRequest = async (
    card: {
      token: string;
      payment_method_id: string;
      payer?: { identification?: { number?: string } };
    },
    details?: { paymentTypeId?: string },
  ) => {
    if (creating) return;
    if (details?.paymentTypeId !== 'credit_card') {
      const invalidType = new Error('Corridas aceitam somente cartão de crédito.');
      setError(invalidType.message);
      throw invalidType;
    }
    setCreating(true);
    setError(null);
    const payload = {
      title: 'Corrida Flowai',
      category,
      originAddress: origin.address,
      originLat: origin.lat,
      originLng: origin.lng,
      destAddress: destination.address,
      destLat: destination.lat,
      destLng: destination.lng,
      paymentMethod: 'CARD',
    };
    const fingerprint = JSON.stringify(payload);
    if (rideRequestAttempt.current?.fingerprint !== fingerprint) {
      rideRequestAttempt.current = { fingerprint, key: crypto.randomUUID() };
    }
    try {
      const response = await api.post<{ id: string }>('/services', {
        ...payload,
        cardToken: card.token,
        paymentMethodId: card.payment_method_id,
        paymentMethodType: 'credit_card',
        identificationNumber: card.payer?.identification?.number?.replace(/\D/g, ''),
        installments: 1,
      }, {
        'Idempotency-Key': rideRequestAttempt.current.key,
      });
      rideRequestAttempt.current = null;
      navigate(`/client/ride/${response.id}`);
    } catch (err) {
      if (
        err instanceof ApiError &&
        err.details?.code === 'CARD_PREAUTHORIZATION_FAILED' &&
        typeof err.details.serviceId === 'string'
      ) {
        rideRequestAttempt.current = null;
        navigate(`/client/ride/${err.details.serviceId}/payment`);
        return;
      }
      setError(err instanceof Error ? err.message : 'Não foi possível autorizar o cartão.');
      throw err;
    } finally {
      setCreating(false);
    }
  };

  if (loading) return <div className="page-wrapper"><div className="loading">Carregando...</div></div>;

  return (
    <div className="page-wrapper">
      <header className="page-header">
        <div>
          <h1>Bem-vindo, {user?.name || 'Passageiro'}</h1>
          <p className="text-dim">Solicite sua corrida abaixo</p>
        </div>
        <div className="header-actions">
          <span className="user-badge">{user?.email || user?.phone || 'Sem contato'}</span>
          <button className="btn btn-secondary" onClick={() => void logout().then(() => navigate('/login'))}>Sair</button>
        </div>
      </header>
      <div className="client-home-grid">
        <div className="map-container">
          <div className="map-placeholder">
            <div className="map-overlay">
              <div className="map-markers">
                <div className="marker origin-marker">
                  <div className="marker-pin"></div>
                  <div className="marker-label"><strong>Origem</strong><span className="text-xs text-dim">{origin.address || 'Sem endereço'}</span></div>
                </div>
                <div className="marker dest-marker">
                  <div className="marker-pin"></div>
                  <div className="marker-label"><strong>Destino</strong><span className="text-xs text-dim">{destination.address || 'Sem endereço'}</span></div>
                </div>
              </div>
              <div className="route-line"></div>
              <div className="map-center-label"><span>📍</span><span className="text-xs text-dim">Mapa Interativo</span></div>
            </div>
          </div>
        </div>
        <div className="request-panel">
          <h2 className="section-title">Nova Corrida</h2>
          <AddressAutocomplete
            id="ride-origin"
            label="Origem"
            value={origin.address}
            onChange={(address) => {
              setCardQuote(null);
              setOrigin({ address, lat: null, lng: null });
            }}
            onSelect={(address) => {
              setCardQuote(null);
              setOrigin(address);
            }}
          />
          <AddressAutocomplete
            id="ride-destination"
            label="Destino"
            value={destination.address}
            onChange={(address) => {
              setCardQuote(null);
              setDestination({ address, lat: null, lng: null });
            }}
            onSelect={(address) => {
              setCardQuote(null);
              setDestination(address);
            }}
          />
          <div className="form-group">
            <label>Tipo de veículo</label>
            <div className="radio-group">
              <label className="radio-option"><input type="radio" name="vehicle" value="carro" checked={category === 'carro'} onChange={(e) => { setCardQuote(null); setCategory(e.target.value); }} /><span className="radio-content"><span className="radio-icon">🚗</span><span className="radio-label">Carro</span></span></label>
              <label className="radio-option"><input type="radio" name="vehicle" value="moto" checked={category === 'moto'} onChange={(e) => { setCardQuote(null); setCategory(e.target.value); }} /><span className="radio-content"><span className="radio-icon">🏍️</span><span className="radio-label">Moto</span></span></label>
            </div>
          </div>
          <div className="form-group">
            <label>Forma de pagamento</label>
            <div className="radio-group">
              <label className="radio-option">
                <input type="radio" name="payment" value="PIX" checked={paymentMethod === 'PIX'} onChange={() => { setCardQuote(null); setPaymentMethod('PIX'); }} />
                <span className="radio-content"><span className="radio-label">PIX</span></span>
              </label>
              <label className="radio-option">
                <input type="radio" name="payment" value="CARD" checked={paymentMethod === 'CARD'} onChange={() => { setCardQuote(null); setPaymentMethod('CARD'); }} />
                <span className="radio-content"><span className="radio-label">Cartão</span></span>
              </label>
              <label className="radio-option">
                <input type="radio" name="payment" value="CASH" checked={paymentMethod === 'CASH'} onChange={() => { setCardQuote(null); setPaymentMethod('CASH'); }} />
                <span className="radio-content"><span className="radio-label">Dinheiro</span></span>
              </label>
            </div>
          </div>
          {error && <div className="error-msg">{error}</div>}
          {paymentMethod === 'CARD' && cardQuote && mercadoPagoPublicKey ? (
            <div className="payment-notice">
              <p>Pré-autorização estimada: R$ {cardQuote.amount.toFixed(2)}. O valor final pode incluir adicionais; eles serão cobrados na próxima corrida.</p>
              {cardQuote.pendingCardFareBalance > 0 && <p>Saldo anterior incluído: R$ {cardQuote.pendingCardFareBalance.toFixed(2)}</p>}
              {cardQuote.pendingCancellationFee > 0 && <p>Taxa de cancelamento pendente incluída: R$ {cardQuote.pendingCancellationFee.toFixed(2)}</p>}
              <Suspense fallback={<div className="loading">Carregando campos seguros...</div>}>
                <MercadoPagoCardForm
                  publicKey={mercadoPagoPublicKey}
                  amount={cardQuote.amount}
                  payerEmail={user?.email ?? null}
                  onSubmit={handleCardRideRequest}
                />
              </Suspense>
              <button className="btn btn-secondary btn-full" disabled={creating} onClick={() => setCardQuote(null)}>
                Alterar corrida
              </button>
              {creating && <div className="text-xs text-dim">Autorizando valor e solicitando corrida...</div>}
            </div>
          ) : (
            <button className="btn btn-primary btn-full" disabled={creating || origin.lat == null || destination.lat == null} onClick={handleCreateRequest}>
              {creating ? 'Preparando...' : paymentMethod === 'CARD' ? 'Ver valor e informar cartão' : 'Solicitar Corrida'}
            </button>
          )}
        </div>
      </div>
    </div>
  );
}
