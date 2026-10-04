import { useEffect, useState } from 'react';
import { Link, useNavigate, useParams } from 'react-router-dom';
import { api } from '../api';
import type { ServiceRequestPage } from '../api';

type PaymentMethodChoice = 'PIX' | 'DIRECT';

export default function ClientPaymentMethod() {
  const { id } = useParams<{ id: string }>();
  const navigate = useNavigate();
  const [ride, setRide] = useState<ServiceRequestPage | null>(null);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [method, setMethod] = useState<PaymentMethodChoice>('PIX');
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let active = true;
    if (!id) return;

    api.get<ServiceRequestPage>(`/services/${id}`)
      .then((data) => {
        if (active) setRide(data);
      })
      .catch((loadError) => {
        if (active) setError(loadError instanceof Error ? loadError.message : 'Não foi possível carregar a corrida.');
      })
      .finally(() => {
        if (active) setLoading(false);
      });

    return () => { active = false; };
  }, [id]);

  const canChangeMethod = ride?.status === 'PAYMENT_AUTHORIZING' &&
    ride.paymentMethod === 'CARD' &&
    ride.paymentStatus === 'FAILED';

  const handleSubmit = async () => {
    if (!id || !canChangeMethod) return;
    setSaving(true);
    setError(null);
    try {
      await api.post(`/services/${id}/payment-method`, { method });
      navigate(`/client/ride/${id}`, { replace: true });
    } catch (submitError) {
      setError(submitError instanceof Error ? submitError.message : 'Não foi possível alterar a forma de pagamento.');
    } finally {
      setSaving(false);
    }
  };

  if (loading) return <div className="page-wrapper"><div className="loading">Carregando corrida...</div></div>;

  return (
    <div className="page-wrapper">
      <header className="page-header">
        <div>
          <h1>Alterar forma de pagamento</h1>
          <p className="text-dim">Corrida {ride?.title ?? ''}</p>
        </div>
      </header>

      <section className="payment-notice">
        {error && <div className="error-msg" role="alert">{error}</div>}
        {!ride && <p>Não foi possível localizar esta corrida.</p>}
        {ride && !canChangeMethod && (
          <p>Esta corrida não está mais disponível para alteração da forma de pagamento.</p>
        )}
        {ride && canChangeMethod && (
          <>
            <p>O cartão não foi aprovado. Escolha outra forma para continuar com esta mesma corrida.</p>
            <div className="form-group">
              <label className="radio-option">
                <input
                  type="radio"
                  name="ride-payment-method"
                  value="PIX"
                  checked={method === 'PIX'}
                  onChange={() => setMethod('PIX')}
                />
                <span className="radio-content">
                  <span className="radio-label">Pix</span>
                  <span className="text-xs text-dim">O QR Code e o código Pix serão gerados no app do passageiro após a corrida.</span>
                </span>
              </label>
              <label className="radio-option">
                <input
                  type="radio"
                  name="ride-payment-method"
                  value="DIRECT"
                  checked={method === 'DIRECT'}
                  onChange={() => setMethod('DIRECT')}
                />
                <span className="radio-content">
                  <span className="radio-label">Direto com o motorista</span>
                  <span className="text-xs text-dim">Pague ao motorista ao final; ele confirmará o recebimento no app.</span>
                </span>
              </label>
            </div>
            <button className="btn btn-primary btn-full" onClick={() => void handleSubmit()} disabled={saving}>
              {saving ? 'Atualizando...' : 'Continuar com esta forma'}
            </button>
          </>
        )}
        {id && (
          <Link className="btn btn-secondary btn-full" to={`/client/ride/${id}`}>
            Voltar para a corrida
          </Link>
        )}
      </section>
    </div>
  );
}
