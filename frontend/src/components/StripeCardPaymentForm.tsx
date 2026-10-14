import { useMemo, useState } from 'react';
import { Elements, PaymentElement, useElements, useStripe } from '@stripe/react-stripe-js';
import { loadStripe } from '@stripe/stripe-js';

type Props = {
  publishableKey: string;
  clientSecret: string;
  intentType?: 'payment' | 'setup';
  submitLabel?: string;
  onSuccess: () => void | Promise<void>;
};

function PaymentForm({ intentType = 'payment', submitLabel, onSuccess }: Pick<Props, 'intentType' | 'submitLabel' | 'onSuccess'>) {
  const stripe = useStripe();
  const elements = useElements();
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const handleSubmit = async (event: React.FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!stripe || !elements || submitting) return;
    setSubmitting(true);
    setError(null);
    if (intentType === 'setup') {
      const result = await stripe.confirmSetup({
        elements,
        confirmParams: { return_url: window.location.href },
        redirect: 'if_required',
      });
      if (result.error) {
        setError(result.error.message ?? 'Não foi possível confirmar o cartão.');
        setSubmitting(false);
        return;
      }
      if (!result.setupIntent || result.setupIntent.status !== 'succeeded') {
        setError('O Stripe ainda não confirmou o cadastro do cartão. Tente novamente.');
        setSubmitting(false);
        return;
      }
    } else {
      const result = await stripe.confirmPayment({
        elements,
        confirmParams: { return_url: window.location.href },
        redirect: 'if_required',
      });
      if (result.error) {
        setError(result.error.message ?? 'Não foi possível confirmar o cartão.');
        setSubmitting(false);
        return;
      }
      if (!result.paymentIntent || !['requires_capture', 'succeeded', 'processing'].includes(result.paymentIntent.status)) {
        setError('O Stripe ainda não confirmou o pagamento. Tente novamente.');
        setSubmitting(false);
        return;
      }
    }
    try {
      await onSuccess();
    } catch (submitError) {
      setError(submitError instanceof Error ? submitError.message : 'Pagamento não confirmado.');
      setSubmitting(false);
    }
  };

  return (
    <form onSubmit={handleSubmit}>
      <PaymentElement options={{ layout: 'tabs' }} />
      {error && <div className="error-msg" role="alert">{error}</div>}
      <button className="btn btn-primary btn-full" type="submit" disabled={!stripe || submitting}>
        {submitting ? 'Confirmando cartão...' : submitLabel ?? (intentType === 'setup' ? 'Salvar cartão' : 'Confirmar cartão')}
      </button>
    </form>
  );
}

export default function StripeCardPaymentForm(props: Props) {
  const stripePromise = useMemo(() => loadStripe(props.publishableKey), [props.publishableKey]);
  return (
    <Elements
      key={props.clientSecret}
      stripe={stripePromise}
      options={{ clientSecret: props.clientSecret, appearance: { theme: 'stripe' } }}
    >
      <PaymentForm intentType={props.intentType} submitLabel={props.submitLabel} onSuccess={props.onSuccess} />
    </Elements>
  );
}
