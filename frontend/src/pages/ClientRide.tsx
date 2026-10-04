import { lazy, Suspense, useCallback, useState, useEffect, useRef } from 'react';
import { Link, useParams, useNavigate } from 'react-router-dom';
import { api, ApiError, logout } from '../api';
import type { ServiceRequestPage } from '../api';

const MercadoPagoCardForm = lazy(() => import('../components/MercadoPagoCardForm'));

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
  const [pixCheckout, setPixCheckout] = useState<{ qrCode?: string; qrCodeBase64?: string; ticketUrl?: string } | null>(null);
  const [pixCopied, setPixCopied] = useState(false);
  const [mercadoPagoPublicKey, setMercadoPagoPublicKey] = useState<string | null>(null);
  const [clientEmail, setClientEmail] = useState<string | null>(null);
  const [loadingCardConfig, setLoadingCardConfig] = useState(false);
  const cardCheckoutKey = useRef<{ serviceId: string; key: string } | null>(null);

  const amountToPay = Number(ride?.finalAmount ?? ride?.suggestedPrice ?? 0) || 0;
  const needsCardCheckout = ride?.status === 'COMPLETED'
    && ride.paymentMethod === 'CARD'
    && ['PENDING', 'FAILED'].includes(ride.paymentStatus);
  const needsCardCapture = ride?.status === 'COMPLETED'
    && ride.paymentMethod === 'CARD'
    && ride.paymentStatus === 'AUTHORIZED';

  useEffect(() => {
    if (!needsCardCheckout) return;
    let active = true;
    setLoadingCardConfig(true);
    Promise.all([
      api.get<{ publicKey: string | null }>('/payments/public-config'),
      api.get<{ email: string | null }>('/auth/me'),
    ]).then(([config, user]) => {
      if (!active) return;
      setMercadoPagoPublicKey(config.publicKey);
      setClientEmail(user.email);
      if (!config.publicKey) setError('Pagamento com cartão não está configurado no servidor.');
    }).catch((err) => {
      if (active) setError(err instanceof Error ? err.message : 'Não foi possível preparar o checkout.');
    }).finally(() => {
      if (active) setLoadingCardConfig(false);
    });
    return () => { active = false; };
  }, [needsCardCheckout]);

  useEffect(() => {
    if (ride?.paymentStatus === 'FAILED' && cardCheckoutKey.current?.serviceId === id) {
      cardCheckoutKey.current = null;
    }
  }, [id, ride?.paymentStatus]);

  const handleCardCheckout = useCallback(async (
    card: {
      token: string;
      payment_method_id: string;
      installments: number;
      payer?: { identification?: { number?: string } };
    },
    details?: { paymentTypeId?: string },
  ) => {
    if (!id) return;
    const paymentMethodType = details?.paymentTypeId;
    if (paymentMethodType !== 'credit_card') {
      const invalidType = new Error('Tipo de cartão não reconhecido. Escolha outro cartão.');
      setError(invalidType.message);
      throw invalidType;
    }

    setPaying(true);
    setError(null);
    const requestId = crypto.randomUUID();
    try {
      if (cardCheckoutKey.current?.serviceId !== id) {
        cardCheckoutKey.current = { serviceId: id, key: crypto.randomUUID() };
      }
      console.info('[payment.card] Token recebido do Brick; enviando ao backend', {
        requestId,
        serviceId: id,
        paymentMethodId: card.payment_method_id,
        paymentMethodType,
        installments: card.installments,
        amount: amountToPay,
      });
      const result = await api.post<{ paymentStatus: string }>(`/payments/checkout/${id}`, {
        cardToken: card.token,
        paymentMethodId: card.payment_method_id,
        paymentMethodType,
        installments: card.installments,
        identificationNumber: card.payer?.identification?.number?.replace(/\D/g, ''),
      }, {
        'Idempotency-Key': cardCheckoutKey.current.key,
        'X-Request-Id': requestId,
      });
      console.info('[payment.card] Resposta do backend', {
        requestId,
        serviceId: id,
        paymentStatus: result.paymentStatus,
      });
      if (result.paymentStatus === 'PAID' || result.paymentStatus === 'FAILED') {
        cardCheckoutKey.current = null;
      }
      const refreshed = await api.get<ServiceRequestPage>(`/services/${id}`);
      setRide(refreshed);
      if (result.paymentStatus === 'FAILED') {
        throw new Error('Pagamento não aprovado. Confira os dados ou tente outro cartão.');
      }
    } catch (err) {
      if (err instanceof ApiError && err.status >= 400 && err.status < 500) {
        cardCheckoutKey.current = null;
      }
      console.error('[payment.card] Checkout não concluído', {
        requestId,
        serviceId: id,
        httpStatus: err instanceof ApiError ? err.status : undefined,
        errorCode: err instanceof ApiError ? err.message.match(/^[A-Z][A-Z0-9_]+/)?.[0] : undefined,
      });
      setError(err instanceof Error ? err.message : 'Erro ao processar pagamento');
      throw err;
    } finally {
      setPaying(false);
    }
  }, [amountToPay, id]);

  const handleCheckout = async () => {
    if (!id) return;
    setPaying(true);
    setError(null);

    try {
      const result = await api.post<{
        serviceId: string;
        amount: number;
        paymentStatus: string;
        pix?: { qrCode?: string; ticketUrl?: string; qrCodeBase64?: string };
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

          {ride.paymentMethod === 'CARD' && ride.paymentStatus === 'AUTHORIZED' && ride.status !== 'COMPLETED' && (
            <div className="payment-notice">
              <p>Valor estimado pré-autorizado no cartão. A captura acontece quando a corrida for concluída.</p>
            </div>
          )}

          {ride.status === 'PAYMENT_AUTHORIZING' &&
            ride.paymentMethod === 'CARD' &&
            ride.paymentStatus === 'FAILED' && (
              <div className="payment-notice" role="alert">
                <p>O cartão não foi aprovado. A corrida ainda não foi enviada aos motoristas.</p>
                <Link className="btn btn-primary btn-full" to={`/client/ride/${ride.id}/payment`}>
                  Mudar forma de pagamento
                </Link>
              </div>
            )}

          {ride.paymentStatus === 'PENDING' && ride.status === 'COMPLETED' && ride.paymentMethod === 'PIX' && (
            <div className="payment-notice">
              <p>Pagamento pendente para a viagem.</p>
              <div className="payment-amount">R$ {amountToPay.toFixed(2)}</div>
              <button className="btn btn-primary btn-full" onClick={handleCheckout} disabled={paying}>
                {paying ? 'Gerando pagamento...' : pixCheckout ? 'Atualizar código PIX' : 'Gerar código PIX'}
              </button>
              {pixCheckout?.qrCodeBase64 && (
                <img
                  className="pix-qr-code"
                  src={`data:image/png;base64,${pixCheckout.qrCodeBase64}`}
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
              {mercadoPagoPublicKey && (
                <Suspense fallback={<div className="loading">Carregando formulário seguro...</div>}>
                  <MercadoPagoCardForm
                    publicKey={mercadoPagoPublicKey}
                    amount={amountToPay}
                    payerEmail={clientEmail}
                    onSubmit={handleCardCheckout}
                  />
                </Suspense>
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
