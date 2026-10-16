import { useEffect, useMemo, useState } from 'react';
import { CardPayment, initMercadoPago } from '@mercadopago/sdk-react';
import type { IAdditionalData, ICardPaymentBrickPayer, ICardPaymentFormData, TCardPayment } from '@mercadopago/sdk-react/esm/bricks/cardPayment/type';

type MercadoPagoCardFormProps = {
  publicKey: string;
  amount: number;
  payerEmail: string | null;
  onSubmit: (data: ICardPaymentFormData<ICardPaymentBrickPayer>, additionalData?: IAdditionalData) => Promise<void>;
};

const cardCustomization: NonNullable<TCardPayment['customization']> = {
  paymentMethods: {
    minInstallments: 1,
    maxInstallments: 1,
    types: { included: ['credit_card'] },
  },
  visual: {
    style: {
      theme: 'default',
      customVariables: {
        textPrimaryColor: '#1D2433',
        textSecondaryColor: '#7A8499',
        inputBackgroundColor: '#F7F7FA',
        formBackgroundColor: '#FFFFFF',
        baseColor: '#000000',
        baseColorFirstVariant: '#1D2433',
        baseColorSecondVariant: '#7A8499',
        errorColor: '#9B1C1C',
        outlinePrimaryColor: '#D5D9E2',
        outlineSecondaryColor: '#D5D9E2',
        buttonTextColor: '#FFFFFF',
        inputBorderWidth: '1px',
        inputFocusedBorderWidth: '2px',
        inputFocusedBoxShadow: '0 0 0 3px rgba(0, 0, 0, 0.12)',
        borderRadiusSmall: '12px',
        borderRadiusMedium: '14px',
      },
    },
  },
};

export default function MercadoPagoCardForm({ publicKey, amount, payerEmail, onSubmit }: MercadoPagoCardFormProps) {
  const [ready, setReady] = useState(false);
  const initialization = useMemo(() => ({
    amount,
    payer: payerEmail ? { email: payerEmail } : undefined,
  }), [amount, payerEmail]);

  useEffect(() => {
    initMercadoPago(publicKey, { locale: 'pt-BR' });
    setReady(true);
  }, [publicKey]);

  if (!ready) return <div className="loading">Carregando pagamento seguro...</div>;

  return (
    <div className="card-payment-form">
      <CardPayment
        initialization={initialization}
        customization={cardCustomization}
        onSubmit={onSubmit}
        onReady={() => console.info('[payment.card] Mercado Pago Brick pronto')}
        onError={(error) => {
          console.error('[payment.card] Erro no Mercado Pago Brick', {
            type: error.type,
            cause: error.cause,
            message: error.message
              .replace(/\b(?:\d[ -]?){12,18}\d\b/g, '[redacted-card-number]')
              .slice(0, 300),
          });
        }}
        locale="pt-BR"
      />
    </div>
  );
}
