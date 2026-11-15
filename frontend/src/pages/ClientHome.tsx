import { useState, useEffect, useRef } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, logout } from '../api';
import AddressAutocomplete, { type RideAddress } from '../components/AddressAutocomplete';

type PaymentSelection = 'POINT_PIX' | 'POINT_DEBIT' | 'POINT_CREDIT' | 'CASH';

const pointPaymentOptions = [
  { key: 'POINT_PIX', label: 'PIX', subtitle: 'Escolha na maquininha após embarcar', icon: '◇' },
  { key: 'POINT_DEBIT', label: 'Débito', subtitle: 'Escolha na maquininha após embarcar', icon: '💳' },
  { key: 'POINT_CREDIT', label: 'Crédito', subtitle: 'Escolha na maquininha após embarcar', icon: '💳' },
] as const;

export default function ClientHome() {
  const navigate = useNavigate();
  const [user, setUser] = useState<{ name: string; email: string | null; phone: string | null } | null>(null);
  const [loading, setLoading] = useState(true);
  const [origin, setOrigin] = useState<RideAddress>({ address: '', lat: null, lng: null });
  const [destination, setDestination] = useState<RideAddress>({ address: '', lat: null, lng: null });
  const [category, setCategory] = useState('carro');
  const [paymentMethod, setPaymentMethod] = useState<'CASH' | 'MERCADOPAGO_POINT'>('MERCADOPAGO_POINT');
  const [paymentSelection, setPaymentSelection] = useState<PaymentSelection>('POINT_PIX');
  const [paymentPickerOpen, setPaymentPickerOpen] = useState(false);
  const [availablePaymentMethods, setAvailablePaymentMethods] = useState<string[]>([]);
  const [quoting, setQuoting] = useState(false);
  const [creating, setCreating] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [fareQuote, setFareQuote] = useState<{
    fingerprint: string;
    amount: number;
    token: string;
  } | null>(null);
  const rideRequestAttempt = useRef<{ fingerprint: string; key: string } | null>(null);

  useEffect(() => {
    let active = true;
    const loadData = async () => {
      try {
        const [userData, pricing] = await Promise.all([
          api.get<{ id: string; name: string; email: string | null; phone: string | null }>('/auth/me'),
          api.get<{ availablePaymentMethods?: string[] }>('/services/pricing-config'),
        ]);
        if (!active) return;
        const methods = (pricing.availablePaymentMethods ?? []).filter(
          (method): method is 'CASH' | 'MERCADOPAGO_POINT' =>
            method === 'CASH' || method === 'MERCADOPAGO_POINT',
        );
        if (methods.length === 0) {
          throw new Error('Não há forma de pagamento disponível para solicitar corridas pela web.');
        }
        const defaultMethod = methods.includes('MERCADOPAGO_POINT') ? 'MERCADOPAGO_POINT' : 'CASH';
        setUser(userData);
        setAvailablePaymentMethods(methods);
        setPaymentMethod(defaultMethod);
        setPaymentSelection(defaultMethod === 'MERCADOPAGO_POINT' ? 'POINT_PIX' : 'CASH');
      } catch (err) {
        console.error('[ClientHome] Erro:', err);
        if (active) {
          setError(err instanceof Error ? err.message : 'Não foi possível preparar a página de corridas.');
        }
      } finally {
        if (active) setLoading(false);
      }
    };
    void loadData();
    return () => { active = false; };
  }, []);

  const ridePayload = () => ({
    title: 'Corrida Flowai',
    category,
    originAddress: origin.address,
    originLat: origin.lat,
    originLng: origin.lng,
    destAddress: destination.address,
    destLat: destination.lat,
    destLng: destination.lng,
    paymentMethod,
  });

  const rideFingerprint = () => JSON.stringify(ridePayload());

  const clearFareQuote = () => {
    setFareQuote(null);
    rideRequestAttempt.current = null;
  };

  const paymentOptions = [
    ...(availablePaymentMethods.includes('MERCADOPAGO_POINT') ? pointPaymentOptions : []),
    ...(availablePaymentMethods.includes('CASH')
      ? [{ key: 'CASH' as const, label: 'Dinheiro', subtitle: 'Direto com o motorista após a corrida', icon: '💵' }]
      : []),
  ];
  const selectedPaymentOption = paymentOptions.find((option) => option.key === paymentSelection)
    ?? paymentOptions[0];

  const handlePaymentSelection = (selection: PaymentSelection) => {
    const nextMethod = selection === 'CASH' ? 'CASH' : 'MERCADOPAGO_POINT';
    if (nextMethod !== paymentMethod) clearFareQuote();
    setPaymentMethod(nextMethod);
    setPaymentSelection(selection);
    setPaymentPickerOpen(false);
  };

  const handleQuoteRide = async () => {
    if (!origin.address || origin.lat == null || origin.lng == null ||
        !destination.address || destination.lat == null || destination.lng == null) {
      setError('Selecione origem e destino nas sugestões de endereço');
      return;
    }
    setQuoting(true);
    setError(null);
    setFareQuote(null);
    try {
      const payload = ridePayload();
      const quote = await api.post<{ amount: number; fareQuoteToken: string }>(
        '/services/quote',
        payload,
      );
      if (!Number.isFinite(quote.amount) || typeof quote.fareQuoteToken !== 'string') {
        throw new Error('O servidor retornou uma cotação inválida.');
      }
      setFareQuote({
        fingerprint: JSON.stringify(payload),
        amount: quote.amount,
        token: quote.fareQuoteToken,
      });
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Não foi possível calcular a corrida.');
    } finally {
      setQuoting(false);
    }
  };

  const handleCreateRequest = async () => {
    const payload = ridePayload();
    const fingerprint = JSON.stringify(payload);
    if (!fareQuote || fareQuote.fingerprint !== fingerprint) {
      setError('Calcule novamente o valor antes de confirmar a corrida.');
      setFareQuote(null);
      return;
    }
    if (creating) return;
    setCreating(true);
    setError(null);
    if (rideRequestAttempt.current?.fingerprint !== fingerprint) {
      rideRequestAttempt.current = { fingerprint, key: crypto.randomUUID() };
    }
    try {
      const response = await api.post<{ id: string }>('/services', {
        ...payload,
        fareQuoteToken: fareQuote.token,
      }, {
        'Idempotency-Key': rideRequestAttempt.current.key,
      });
      rideRequestAttempt.current = null;
      navigate(`/client/ride/${response.id}`);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Erro ao criar pedido.');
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
              clearFareQuote();
              setOrigin({ address, lat: null, lng: null });
            }}
            onSelect={(address) => {
              clearFareQuote();
              setOrigin(address);
            }}
          />
          <AddressAutocomplete
            id="ride-destination"
            label="Destino"
            value={destination.address}
            onChange={(address) => {
              clearFareQuote();
              setDestination({ address, lat: null, lng: null });
            }}
            onSelect={(address) => {
              clearFareQuote();
              setDestination(address);
            }}
          />
          <div className="form-group">
            <label>Tipo de veículo</label>
            <div className="radio-group">
              <label className="radio-option"><input type="radio" name="vehicle" value="carro" checked={category === 'carro'} onChange={(e) => { clearFareQuote(); setCategory(e.target.value); }} /><span className="radio-content"><span className="radio-icon">🚗</span><span className="radio-label">Carro</span></span></label>
              <label className="radio-option"><input type="radio" name="vehicle" value="moto" checked={category === 'moto'} onChange={(e) => { clearFareQuote(); setCategory(e.target.value); }} /><span className="radio-content"><span className="radio-icon">🏍️</span><span className="radio-label">Moto</span></span></label>
            </div>
          </div>
          <div className="form-group">
            <label>Forma de pagamento</label>
            {selectedPaymentOption ? (
              <div className="ride-payment-selector">
                <div className="ride-payment-card">
                  <span className="ride-payment-icon" aria-hidden="true">{selectedPaymentOption.icon}</span>
                  <span className="ride-payment-summary">
                    <strong>{selectedPaymentOption.label}</strong>
                    <small>{selectedPaymentOption.subtitle}</small>
                    {fareQuote?.fingerprint === rideFingerprint() && (
                      <b>{fareQuote.amount.toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' })}</b>
                    )}
                  </span>
                  <button
                    type="button"
                    className="payment-change-btn"
                    aria-expanded={paymentPickerOpen}
                    onClick={() => setPaymentPickerOpen((open) => !open)}
                  >
                    {paymentPickerOpen ? 'Fechar' : 'Alterar'}
                  </button>
                </div>
                {paymentPickerOpen && (
                  <div className="ride-payment-options" role="group" aria-label="Opções de pagamento">
                    {paymentOptions.map((option) => (
                      <button
                        type="button"
                        className={`ride-payment-option${option.key === paymentSelection ? ' selected' : ''}`}
                        key={option.key}
                        aria-pressed={option.key === paymentSelection}
                        onClick={() => handlePaymentSelection(option.key)}
                      >
                        <span className="ride-payment-icon" aria-hidden="true">{option.icon}</span>
                        <span className="ride-payment-summary">
                          <strong>{option.label}</strong>
                          <small>{option.subtitle}</small>
                        </span>
                        {option.key === paymentSelection && <span className="payment-selected-mark" aria-hidden="true">✓</span>}
                      </button>
                    ))}
                  </div>
                )}
              </div>
            ) : (
              <p className="payment-notice">Nenhuma forma de pagamento disponível.</p>
            )}
          </div>
          {fareQuote?.fingerprint === rideFingerprint() && (
            <div className="price-estimate" role="status">
              <span className="price-label">Valor estimado</span>
              <span className="price-value">
                {fareQuote.amount.toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' })}
              </span>
              <span className="price-note">A cotação expira em cinco minutos.</span>
            </div>
          )}
          {error && <div className="error-msg">{error}</div>}
          <button
            className="btn btn-primary btn-full"
            disabled={
              quoting ||
              creating ||
              availablePaymentMethods.length === 0 ||
              origin.lat == null ||
              destination.lat == null
            }
            onClick={() => {
              if (fareQuote?.fingerprint === rideFingerprint()) {
                void handleCreateRequest();
              } else {
                void handleQuoteRide();
              }
            }}
          >
            {quoting
              ? 'Calculando valor...'
              : creating
                ? 'Solicitando corrida...'
                : fareQuote?.fingerprint === rideFingerprint()
                  ? 'Confirmar e procurar motorista'
                  : 'Calcular valor da corrida'}
          </button>
        </div>
      </div>
    </div>
  );
}
