import { useCallback, useState, useEffect } from 'react';
import { Link, useParams, useNavigate } from 'react-router-dom';
import { api, logout } from '../api';
import type { ServiceRequestPage } from '../api';

import StripeCardPaymentForm from '../components/StripeCardPaymentForm';

export default function ClientRide() {
  const { id } = useParams<{ id: string }>();
  const navigate = useNavigate();
  const [ride, setRide] = useState<ServiceRequestPage | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [rating, setRating] = useState(0);
  const [comment, setComment] = useState('');
  const [submittingReview, setSubmittingReview] = useState(false);
  const [paying, setPaying] = useState(false);
  const [pixCheckout, setPixCheckout] = useState<{ qrCode?: string; qrCodeImageUrl?: string; ticketUrl?: string } | null>(null);
  const [pixCopied, setPixCopied] = useState(false);
  const [stripePublishableKey, setStripePublishableKey] = useState<string | null>(null);
  const [cardClientSecret, setCardClientSecret] = useState<string | null>(null);
  const [loadingCardConfig, setLoadingCardConfig] = useState(false);

  const amountToPay = Number(ride?.finalAmount ?? ride?.suggestedPrice ?? 0) || 0;
  const needsCardCheckout = ride?.status === 'COMPLETED'
    && ride.paymentMethod === 'CARD'
    && (!ride.paymentGateway || ride.paymentGateway === 'STRIPE')
    && ['PENDING', 'FAILED'].includes(ride.paymentStatus);
  const needsCardCapture = ride?.status === 'COMPLETED'
    && ride.paymentMethod === 'CARD'
    && (!ride.paymentGateway || ride.paymentGateway === 'STRIPE')
    && ride.paymentStatus === 'AUTHORIZED';

  useEffect(() => {
    if (!needsCardCheckout || !id) return;
    let active = true;
    setLoadingCardConfig(true);
    setCardClientSecret(null);
    Promise.all([
      api.get<{ publishableKey: string | null }>('/payments/public-config'),
      api.post<{ paymentIntentClientSecret?: string; paymentStatus: string }>(`/payments/checkout/${id}`),
    ]).then(([config, checkout]) => {
      if (!active) return;
      setStripePublishableKey(config.publishableKey);
      setCardClientSecret(checkout.paymentIntentClientSecret ?? null);
      if (!config.publishableKey) setError('Pagamento com cartão não está configurado no servidor.');
      else if (!checkout.paymentIntentClientSecret) setError('O Stripe não retornou a sessão segura do cartão.');
    }).catch((err) => {
      if (active) setError(err instanceof Error ? err.message : 'Não foi possível preparar o checkout.');
    }).finally(() => {
      if (active) setLoadingCardConfig(false);
    });
    return () => { active = false; };
  }, [needsCardCheckout, id]);

  const handleCardCheckoutSuccess = useCallback(async () => {
    if (!id) return;
    setPaying(true);
    setError(null);
    try {
      const refreshed = await api.get<ServiceRequestPage>(`/services/${id}`);
      setRide(refreshed);
      setCardClientSecret(null);
    } finally {
      setPaying(false);
    }
  }, [id]);

  const handleCheckout = async () => {
    if (!id || !ride || (ride.paymentGateway && ride.paymentGateway !== 'STRIPE')) return;
    setPaying(true);
    setError(null);

    try {
      const result = await api.post<{
        serviceId: string;
        amount: number;
        paymentStatus: string;
        pix?: { qrCode?: string; ticketUrl?: string; qrCodeImageUrl?: string };
        checkoutUrl?: string;
      }>(`/payments/checkout/${id}`);

      if (result.paymentStatus === 'PAID') {
        const refreshed = await api.get<ServiceRequestPage>(`/services/${id}`);
        setRide(refreshed);
        return;
      }

      setPixCheckout(result.pix ?? null);

      const refreshed = await api.get<ServiceRequestPage>(`/services/${id}`);
      setRide(refreshed);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Erro ao iniciar pagamento');
      console.error('[ClientRide] Erro ao pagar:', err);
    } finally {
      setPaying(false);
    }
  };

  const handleCopyPixCode = async () => {
    if (!pixCheckout?.qrCode) return;
    try {
      await navigator.clipboard.writeText(pixCheckout.qrCode);
      setPixCopied(true);
    } catch {
      setError('Não foi possível copiar o código PIX neste navegador.');
    }
  };

  useEffect(() => {
    const loadRide = async () => {
      try {
        const rideData = await api.get<ServiceRequestPage>(`/services/${id}`);
        setRide(rideData);
      } catch (err) {
        setError('Erro ao carregar corrida');
        console.error('[ClientRide] Erro:', err);
      } finally {
        setLoading(false);
      }
    };
    loadRide();

    // Polling para atualizações em tempo real
    const interval = setInterval(loadRide, 5000);
    return () => clearInterval(interval);
  }, [id]);

  const handleSubmitReview = async () => {
    if (rating === 0) return;
    setSubmittingReview(true);
    try {
      await api.post(`/services/${id}/review`, { rating, comment });
      navigate('/client/home');
    } catch (err) {
      setError('Erro ao avaliar');
      console.error('[ClientRide] Erro ao avaliar:', err);
    } finally {
      setSubmittingReview(false);
    }
  };

  if (loading) return <div className="page-wrapper"><div className="loading">Carregando corrida...</div></div>;
  if (error && !ride) return <div className="page-wrapper"><div className="error-msg">{error}</div></div>;
  if (!ride) return null;

  const statusColors: Record<string, string> = {
    PAYMENT_AUTHORIZING: 'yellow',
    PENDING: 'yellow',
    OFFERED: 'blue',
    ACCEPTED: 'blue',
    ARRIVED: 'blue',
    IN_PROGRESS: 'blue',
    COMPLETED: 'green',
    CANCELLED: 'red',
  };

  return (
    <div className="page-wrapper">
      <header className="page-header">
        <div>
          <h1>Acompanhamento da Corrida</h1>
          <p className="text-dim">{ride.title}</p>
        </div>
        <div className="header-actions">
          <span className={`badge ${statusColors[ride.status] || 'gray'}`}>{ride.status}</span>
          <button className="btn btn-secondary" onClick={() => void logout().then(() => navigate('/login'))}>Sair</button>
        </div>
      </header>

      <div className="ride-detail-grid">
        <div className="ride-map">
          <div className="map-placeholder">
            <div className="map-overlay">
              <div className="ride-status-badge">
                <span className={`status-dot ${ride.status.toLowerCase()}`}></span>
                <span>{ride.status}</span>
              </div>
              {ride.assignedDriver && (
                <div className="driver-location">
                  <span className="driver-icon">🚗</span>
                  <span>{ride.assignedDriver.name}</span>
                  <span className="text-xs text-dim">
                    {ride.assignedDriver.lat != null && ride.assignedDriver.lng != null
                      ? 'Localização em tempo real'
                      : 'Aguardando motorista'}
                  </span>
                </div>
              )}
            </div>
          </div>
        </div>

        <div className="ride-info-panel">
          <h2 className="section-title">Detalhes da Viagem</h2>
          {error && <div className="error-msg" role="alert">{error}</div>}

          <div className="info-card">
            <div className="info-row">
              <span className="info-label">Origem</span>
              <span className="info-value">{ride.originAddress}</span>
            </div>
            <div className="info-row">
              <span className="info-label">Destino</span>
              <span className="info-value">{ride.destAddress || 'Não informado'}</span>
            </div>
            <div className="info-row">
              <span className="info-label">Veículo</span>
              <span className="info-value">{ride.category === 'moto' ? '🏍️ Moto' : '🚗 Carro'}</span>
            </div>
            {ride.suggestedPrice != null && (
              <div className="info-row">
                <span className="info-label">Preço sugerido</span>
                <span className="info-value price">R$ {Number(ride.suggestedPrice).toFixed(2)}</span>
              </div>
            )}
            <div className="info-row">
              <span className="info-label">Pagamento</span>
              <span className="info-value">
                {ride.paymentMethod === 'DIRECT' ? 'Direto com o motorista' : ride.paymentMethod ?? 'Não definido'}
              </span>
            </div>
          </div>

          {ride.startPin && ['ACCEPTED', 'MISSED_PICKUP', 'ARRIVED'].includes(ride.status) && (
            <div className="boarding-pin" aria-label="PIN de embarque">
              <span>PIN de embarque</span>
              <strong>{ride.startPin}</strong>
            </div>
          )}

          {ride.assignedDriver && (
            <div className="driver-card">
              <div className="driver-header">
                <span className="driver-name">{ride.assignedDriver.name}</span>
                <span className="driver-type">{ride.assignedDriver.vehicleType === 'moto' ? '🏍️ Moto' : '🚗 Carro'}</span>
              </div>
              {ride.assignedDriver.vehicleModel && (
                <div className="driver-detail">{ride.assignedDriver.vehicleModel}</div>
              )}
              {ride.assignedDriver.vehiclePlate && (
                <div className="driver-detail">Placa: {ride.assignedDriver.vehiclePlate}</div>
              )}
            </div>
          )}

          {ride.status === 'COMPLETED' &&
            ride.paymentStatus === 'PAID' && (
              <div className="review-section">
                <h3>Avalie o serviço</h3>
                <div className="rating-stars">
                  {[1, 2, 3, 4, 5].map((star) => (
                    <button
                      key={star}
                      className={`star-btn ${star <= rating ? 'active' : ''}`}
                      onClick={() => setRating(star)}
                    >
                      {star <= rating ? '★' : '☆'}
                    </button>
                  ))}
                </div>
                <textarea
                  className="form-input"
                  placeholder="Comentário (opcional)"
                  value={comment}
                  onChange={(e) => setComment(e.target.value)}
                  rows={3}
                />
                <button
                  className="btn btn-primary"
                  disabled={rating === 0 || submittingReview}
                  onClick={handleSubmitReview}
                >
                  {submittingReview ? 'Enviando...' : 'Enviar Avaliação'}
                </button>
              </div>
            )}

          {ride.status === 'COMPLETED' && ride.paymentStatus !== 'PAID' && (
            <div className="payment-notice">
              <p>A avaliação é liberada após a confirmação do pagamento.</p>
            </div>
          )}

          {ride.paymentMethod === 'CARD' && (!ride.paymentGateway || ride.paymentGateway === 'STRIPE') && ride.paymentStatus === 'AUTHORIZED' && ride.status !== 'COMPLETED' && (
            <div className="payment-notice">
              <p>Valor estimado pré-autorizado no cartão. A captura acontece quando a corrida for concluída.</p>
            </div>
          )}

          {ride.status === 'PAYMENT_AUTHORIZING' &&
            ride.paymentMethod === 'CARD' &&
            (!ride.paymentGateway || ride.paymentGateway === 'STRIPE') &&
            ride.paymentStatus === 'FAILED' && (
              <div className="payment-notice" role="alert">
                <p>O cartão não foi aprovado. A corrida ainda não foi enviada aos motoristas.</p>
                <Link className="btn btn-primary btn-full" to={`/client/ride/${ride.id}/payment`}>
                  Mudar forma de pagamento
                </Link>
              </div>
            )}

          {ride.paymentStatus === 'PENDING' && ride.status === 'COMPLETED' && ride.paymentMethod === 'PIX' && (!ride.paymentGateway || ride.paymentGateway === 'STRIPE') && (
            <div className="payment-notice">
              <p>Pagamento pendente para a viagem.</p>
              <div className="payment-amount">R$ {amountToPay.toFixed(2)}</div>
              <button className="btn btn-primary btn-full" onClick={handleCheckout} disabled={paying}>
                {paying ? 'Gerando pagamento...' : pixCheckout ? 'Atualizar código PIX' : 'Gerar código PIX'}
              </button>
              {pixCheckout?.qrCodeImageUrl && (
                <img
                  className="pix-qr-code"
                  src={pixCheckout.qrCodeImageUrl}
                  alt="QR Code para pagamento PIX"
                />
              )}
              {pixCheckout?.qrCode && (
                <>
                  <label className="pix-code-label" htmlFor="pix-code">PIX copia e cola</label>
                  <textarea id="pix-code" className="form-input pix-code" readOnly value={pixCheckout.qrCode} rows={3} />
                  <button className="btn btn-secondary btn-full" onClick={handleCopyPixCode}>
                    {pixCopied ? 'Código copiado' : 'Copiar código PIX'}
                  </button>
                </>
              )}
              {pixCheckout?.ticketUrl && (
                <a className="pix-ticket-link" href={pixCheckout.ticketUrl} target="_blank" rel="noreferrer">
                  Abrir pagamento PIX
                </a>
              )}
            </div>
          )}

          {ride.paymentStatus === 'PENDING' && ride.status === 'COMPLETED' && ride.paymentMethod === 'CASH' && (
            <div className="payment-notice">
              <p>Aguardando confirmação do pagamento em dinheiro pelo motorista.</p>
            </div>
          )}

          {ride.paymentStatus === 'PENDING' && ride.status === 'COMPLETED' && ride.paymentMethod === 'DIRECT' && (
            <div className="payment-notice">
              <p>Aguardando o motorista confirmar o recebimento do pagamento direto.</p>
            </div>
          )}

          {needsCardCapture && (
            <div className="payment-notice">
              <p>O valor foi pré-autorizado. A captura está sendo finalizada.</p>
              <button className="btn btn-primary btn-full" onClick={handleCheckout} disabled={paying}>
                {paying ? 'Capturando...' : 'Tentar captura novamente'}
              </button>
            </div>
          )}

          {needsCardCheckout && (
            <div className="payment-notice">
              <p>Pagamento com cartão</p>
              <div className="payment-amount">R$ {amountToPay.toFixed(2)}</div>
              {loadingCardConfig && <div className="loading">Preparando checkout seguro...</div>}
              {stripePublishableKey && cardClientSecret && (
                <StripeCardPaymentForm
                  publishableKey={stripePublishableKey}
                  clientSecret={cardClientSecret}
                  submitLabel="Pagar com cartão"
                  onSuccess={handleCardCheckoutSuccess}
                />
              )}

              {ride.status === 'COMPLETED' &&
                ride.paymentGateway === 'MERCADOPAGO' &&
                ride.paymentStatus !== 'PAID' &&
                ['CARD', 'MP_CHECKOUT', 'PIX'].includes(ride.paymentMethod ?? '') && (
                  <div className="payment-notice">
                    <p>Este pagamento deve ser concluído pelo fluxo Mercado Pago da corrida; o checkout Stripe não será usado.</p>
                  </div>
                )}
              {paying && <div className="text-xs text-dim">Processando pagamento...</div>}
            </div>
          )}

          {ride.paymentStatus === 'PAID' && (
            <div className="payment-notice payment-confirmed">Pagamento confirmado</div>
          )}
        </div>
      </div>
    </div>
  );
}
