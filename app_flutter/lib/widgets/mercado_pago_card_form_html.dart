import 'dart:convert';

String mercadoPagoCardFormHtml({
  required String publicKey,
  required String mode,
  String? cardId,
  String? paymentMethodId,
}) {
  final encodedPublicKey = jsonEncode(publicKey);
  final encodedMode = jsonEncode(mode);
  final encodedCardId = jsonEncode(cardId);
  final encodedPaymentMethodId = jsonEncode(paymentMethodId);
  return '''
<!doctype html>
<html lang="pt-BR">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
  <script src="https://sdk.mercadopago.com/js/v2"></script>
  <style>
    * { box-sizing: border-box; }
    html, body { min-height: 100%; background: #fff; }
    body { margin: 0; padding: 12px; color: #1D2433; font-family: Arial, sans-serif; }
    form { display: flex; flex-direction: column; gap: 10px; }
    label { font-size: 13px; font-weight: 600; }
    .field, input, select { width: 100%; min-height: 46px; padding: 0 10px; border: 1px solid #D5D9E2; border-radius: 10px; background: #F7F7FA; color: #1D2433; font: 16px Arial, sans-serif; }
    .field { display: flex; align-items: center; overflow: hidden; }
    input:focus-visible, select:focus-visible { outline: 2px solid #000; outline-offset: 2px; }
    button { min-height: 52px; border: 0; border-radius: 12px; color: #fff; background: #000; font: 700 15px Arial, sans-serif; }
    button:disabled { opacity: .55; }
    #message { margin: 0; color: #9B1C1C; font-size: 13px; line-height: 19px; }
    #message:empty { display: none; }
    [hidden] { display: none !important; }
  </style>
</head>
<body>
  <form id="card-form" autocomplete="off">
    <div id="new-card-fields" hidden>
      <label for="card-number">Número do cartão</label>
      <div id="card-number" class="field"></div>
      <label for="expiration-date">Validade</label>
      <div id="expiration-date" class="field"></div>
      <label for="new-security-code">Código de segurança</label>
      <div id="new-security-code" class="field"></div>
      <label for="cardholder-name">Nome impresso no cartão</label>
      <input id="cardholder-name" autocomplete="off">
      <label for="identification-number">CPF do titular</label>
      <input id="identification-number" inputmode="numeric" autocomplete="off" maxlength="14">
      <label id="payment-method-label" for="payment-method" hidden>Bandeira</label>
      <select id="payment-method" hidden></select>
    </div>
    <div id="saved-card-fields" hidden>
      <label for="saved-security-code">Código de segurança do cartão</label>
      <div id="saved-security-code" class="field"></div>
      <label for="saved-identification-number">CPF do titular</label>
      <input id="saved-identification-number" inputmode="numeric" autocomplete="off" maxlength="14">
    </div>
    <button id="submit" type="submit" disabled>Carregando campos seguros...</button>
    <p id="message" role="alert"></p>
  </form>
  <script>
    const publicKey = $encodedPublicKey;
    const mode = $encodedMode;
    const cardId = $encodedCardId;
    const savedPaymentMethodId = $encodedPaymentMethodId;
    const mp = new MercadoPago(publicKey, { locale: 'pt-BR' });
    const form = document.getElementById('card-form');
    const newFields = document.getElementById('new-card-fields');
    const savedFields = document.getElementById('saved-card-fields');
    const submit = document.getElementById('submit');
    const message = document.getElementById('message');
    const paymentMethodSelect = document.getElementById('payment-method');
    const paymentMethodLabel = document.getElementById('payment-method-label');
    const secureStyle = {
      'font-family': 'Arial, sans-serif',
      'font-size': '16px',
      height: '22px',
      color: '#1D2433',
      'placeholder-color': '#7A8499',
    };
    function send(payload) {
      const value = JSON.stringify(payload);
      if (window.CardRegistration && typeof CardRegistration.postMessage === 'function') {
        CardRegistration.postMessage(value);
      } else if (window.parent !== window) {
        window.parent.postMessage(JSON.stringify({ message: value }), window.location.origin);
      }
    }
    function fail(error) {
      message.textContent = error && error.message
        ? error.message.slice(0, 200)
        : 'Não foi possível validar o cartão.';
      submit.disabled = false;
      send({ type: 'error', message: message.textContent });
    }
    const isSaving = mode === 'save';
    newFields.hidden = !isSaving;
    savedFields.hidden = isSaving;
    submit.textContent = isSaving ? 'Salvar cartão' : 'Pagar corrida';

    let paymentMethods = [];
    let selectedPaymentMethod = null;
    const requiredFields = isSaving
      ? [
          mp.fields.create('cardNumber', { placeholder: '0000 0000 0000 0000', style: secureStyle }),
          mp.fields.create('expirationDate', { placeholder: 'MM/AA', style: secureStyle }),
          mp.fields.create('securityCode', { placeholder: 'CVV', style: secureStyle }),
        ]
      : [mp.fields.create('securityCode', { placeholder: 'CVV', style: secureStyle })];
    let readyFieldCount = 0;
    const mountIds = isSaving
      ? ['card-number', 'expiration-date', 'new-security-code']
      : ['saved-security-code'];

    if (isSaving) {
      requiredFields[0].on('binChange', async ({ bin }) => {
        selectedPaymentMethod = null;
        submit.disabled = true;
        if (!bin) return;
        try {
          const result = await mp.getPaymentMethods({ bin });
          paymentMethods = (result.results || []).filter((item) =>
            item.payment_type_id === 'credit_card'
          );
          if (paymentMethods.length === 0) throw new Error('Este cartão não é aceito.');
          paymentMethodSelect.innerHTML = '';
          paymentMethods.forEach((item) => {
            const option = document.createElement('option');
            option.value = item.id;
            option.textContent = item.name;
            paymentMethodSelect.appendChild(option);
          });
          selectedPaymentMethod = paymentMethods[0];
          paymentMethodLabel.hidden = paymentMethods.length < 2;
          paymentMethodSelect.hidden = paymentMethods.length < 2;
          submit.disabled = readyFieldCount < requiredFields.length;
        } catch (error) {
          fail(error);
        }
      });
      paymentMethodSelect.addEventListener('change', () => {
        selectedPaymentMethod = paymentMethods.find((item) =>
          item.id === paymentMethodSelect.value
        );
      });
    }

    requiredFields.forEach((field, index) => {
      field.on('ready', () => {
        readyFieldCount += 1;
        if (readyFieldCount === requiredFields.length) {
          submit.disabled = isSaving && !selectedPaymentMethod;
          submit.textContent = isSaving ? 'Salvar cartão' : 'Pagar corrida';
          send({ type: 'ready' });
        }
      });
      field.on('error', () => fail(new Error('Não foi possível carregar os campos seguros.')));
      field.mount(mountIds[index]);
    });

    form.addEventListener('submit', async (event) => {
      event.preventDefault();
      submit.disabled = true;
      message.textContent = '';
      send({ type: 'processing' });
      try {
        if (isSaving) {
          const identificationNumber = document
            .getElementById('identification-number').value.replace(/\\D/g, '');
          if (identificationNumber.length !== 11) throw new Error('Informe um CPF válido.');
          const cardholderName = document.getElementById('cardholder-name').value.trim();
          if (!cardholderName) throw new Error('Informe o nome impresso no cartão.');
          if (!selectedPaymentMethod) throw new Error('Não foi possível identificar a bandeira.');
          const token = await mp.fields.createCardToken({
            cardholderName,
            identificationType: 'CPF',
            identificationNumber,
            paymentMethodId: selectedPaymentMethod.id,
          });
          if (!token || !token.id) throw new Error('Confira os dados do cartão.');
          send({
            type: 'save_card',
            token: token.id,
            paymentMethodId: selectedPaymentMethod.id,
          });
          return;
        }
        const identificationNumber = document
          .getElementById('saved-identification-number').value.replace(/\\D/g, '');
        if (identificationNumber.length !== 11) throw new Error('Informe um CPF válido.');
        if (!cardId || !savedPaymentMethodId) throw new Error('Cartão salvo inválido.');
        const token = await mp.fields.createCardToken({ cardId });
        if (!token || !token.id) throw new Error('Não foi possível validar o cartão salvo.');
        send({
          type: 'payment_token',
          token: token.id,
          cardId,
          paymentMethodId: savedPaymentMethodId,
          identificationNumber,
        });
      } catch (error) {
        fail(error);
      }
    });
  </script>
</body>
</html>
''';
}
