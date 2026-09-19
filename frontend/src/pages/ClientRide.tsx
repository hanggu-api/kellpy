import { useState, useEffect } from 'react';
import { useParams, useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';
import type { ServiceRequestPage } from '../api';

export default function ClientRide() {
  const { id } = useParams<{ id: string }>();
  const navigate = useNavigate();
  const [ride, setRide] = useState<ServiceRequestPage | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [rating, setRating] = useState(0);
  const [comment, setComment] = useState('');
  const [submittingReview, setSubmittingReview] = useState(false);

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
          <button className="btn btn-secondary" onClick={() => { setToken(null); navigate('/login'); }}>Sair</button>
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
          </div>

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

          {ride.status === 'COMPLETED' && (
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

          {ride.paymentStatus === 'PENDING' && ride.status === 'COMPLETED' && (
            <div className="payment-notice">
              <p>Confirme o pagamento com o motorista.</p>
            </div>
          )}
        </div>
      </div>
    </div>
  );
}
