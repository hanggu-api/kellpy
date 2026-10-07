import 'dart:convert';

String mercadoPagoSandboxCardFieldsHtml({
  required String publicKey,
  required List<Map<String, dynamic>> cards,
  required String? bridgeId,
  required String? parentOrigin,
}) {
  final encodedPublicKey = jsonEncode(publicKey);
  final encodedCards = jsonEncode(cards);
  final encodedBridgeId = jsonEncode(bridgeId);
  final encodedParentOrigin = jsonEncode(parentOrigin);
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
    button { min-height: 48px; border: 0; border-radius: 12px; color: #fff; background: #000; font: 700 15px Arial, sans-serif; }
    button:disabled { opacity: .55; }
    #message { margin: 0; color: #9B1C1C; font-size: 13px; line-height: 19px; }
    #message:empty { display: none; }
    [hidden] { display: none !important; }
  </style>
</head>
<body>
  <form id="card-form" autocomplete="off">
    <label for="saved-card">Cartão deste motorista</label>
    <select id="saved-card"></select>
    <div id="saved-card-fields" hidden>
      <label for="saved-security-code">Código de segurança</label>
      <div id="saved-security-code" class="field"></div>
    </div>
    <div id="new-card-fields" hidden>
      <label for="card-number">Número do cartão</label>
      <div id="card-number" class="field"></div>
      <label for="expiration-date">Validade</label>
      <div id="expiration-date" class="field"></div>
      <label for="security-code">Código de segurança</label>
      <div id="security-code" class="field"></div>
      <label for="cardholder-name">Nome impresso no cartão</label>
      <input id="cardholder-name" autocomplete="off">
    </div>
    <label for="identification-number">CPF do titular</label>
    <input id="identification-number" inputmode="numeric" autocomplete="off" maxlength="14">
    <label id="payment-method-label" for="payment-method" hidden>Bandeira</label>
    <select id="payment-method" hidden></select>
    <button id="submit" type="submit" disabled>Carregando pagamento seguro...</button>
    <p id="message" role="alert"></p>
  </form>
  <script>
    const publicKey = $encodedPublicKey;
    const cards = $encodedCards;
    const bridgeId = $encodedBridgeId;
    const parentOrigin = $encodedParentOrigin;
    const mp = new MercadoPago(publicKey, { locale: 'pt-BR' });
    const form = document.getElementById('card-form');
    const savedCardSelect = document.getElementById('saved-card');
    const savedFields = document.getElementById('saved-card-fields');
    const newFields = document.getElementById('new-card-fields');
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
      } else if (bridgeId && parentOrigin) {
        window.parent.postMessage(JSON.stringify({ bridgeId, message: value }), parentOrigin);
      }
    }
    function fail(error) {
      message.textContent = error && error.message
        ? error.message.slice(0, 200)
        : 'Não foi possível validar o cartão.';
      submit.disabled = false;
      send({ type: 'error', message: message.textContent });
    }
    const savedCards = Array.isArray(cards) ? cards.filter((card) =>
      card && typeof card.id === 'string' &&
      typeof card.paymentMethodId === 'string'
    ) : [];
    savedCards.forEach((card, index) => {
      const option = document.createElement('option');
      option.value = card.id;
      option.textContent = 'Cartão •••• ' + card.last4;
      if (index === 0) option.selected = true;
      savedCardSelect.appendChild(option);
    });
    if (savedCards.length > 0) {
      const addOption = document.createElement('option');
      addOption.value = 'new';
      addOption.textContent = 'Cadastrar outro cartão para este motorista';
      savedCardSelect.appendChild(addOption);
    } else {
      savedCardSelect.hidden = true;
    }
    let paymentMethods = [];
    let selectedPaymentMethod = null;
    let readyFieldCount = 0;
    const fields = [
      mp.fields.create('cardNumber', { placeholder: '0000 0000 0000 0000', style: secureStyle }),
      mp.fields.create('expirationDate', { placeholder: 'MM/AA', style: secureStyle }),
      mp.fields.create('securityCode', { placeholder: 'CVV', style: secureStyle }),
    ];
    const savedCode = mp.fields.create('securityCode', {
      placeholder: 'CVV',
      style: secureStyle,
      settings: { length: 3, mode: 'mandatory' },
    });
    function selectedCard() {
      return savedCards.find((card) => card.id === savedCardSelect.value);
    }
    function selectMode() {
      const isNew = savedCardSelect.value === 'new' || savedCards.length === 0;
      savedFields.hidden = isNew;
      newFields.hidden = !isNew;
      paymentMethodLabel.hidden = !isNew || paymentMethods.length < 2;
      paymentMethodSelect.hidden = !isNew || paymentMethods.length < 2;
      submit.textContent = isNew ? 'Salvar cartão e continuar' : 'Pagar com cartão salvo';
      submit.disabled = isNew
        ? readyFieldCount < fields.length || !selectedPaymentMethod
        : false;
    }
    savedCardSelect.addEventListener('change', selectMode);
    fields[0].on('binChange', async ({ bin }) => {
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
        submit.disabled = readyFieldCount < fields.length;
      } catch (error) {
        fail(error);
      }
    });
    paymentMethodSelect.addEventListener('change', () => {
      selectedPaymentMethod = paymentMethods.find((item) =>
        item.id === paymentMethodSelect.value
      );
    });
    fields.forEach((field, index) => {
      field.on('ready', () => {
        readyFieldCount += 1;
        if (readyFieldCount === fields.length) {
          submit.textContent = 'Salvar cartão e continuar';
          submit.disabled = !selectedPaymentMethod;
          send({ type: 'ready' });
        }
      });
      field.on('error', () => fail(new Error('Não foi possível carregar os campos seguros.')));
      field.mount(['card-number', 'expiration-date', 'security-code'][index]);
    });
    savedCode.on('ready', () => {
      selectMode();
      send({ type: 'ready' });
    });
    savedCode.on('error', () => fail(new Error('Não foi possível carregar o campo CVV seguro.')));
    savedCode.mount('saved-security-code');
    form.addEventListener('submit', async (event) => {
      event.preventDefault();
      submit.disabled = true;
      message.textContent = '';
      send({ type: 'processing' });
      try {
        const identificationNumber = document
          .getElementById('identification-number').value.replace(/\\D/g, '');
        if (identificationNumber.length !== 11) throw new Error('Informe um CPF válido.');
        if (savedCardSelect.value !== 'new' && savedCards.length > 0) {
          const card = selectedCard();
          if (!card) throw new Error('Selecione um cartão salvo.');
          const token = await mp.fields.createCardToken({ cardId: card.id });
          if (!token || !token.id) throw new Error('Não foi possível validar o cartão salvo.');
          send({
            type: 'payment_token',
            token: token.id,
            cardId: card.id,
            paymentMethodId: card.paymentMethodId,
            identificationNumber,
          });
          return;
        }
        const cardholderName = document.getElementById('cardholder-name').value.trim();
        if (!cardholderName) throw new Error('Informe o nome impresso no cartão.');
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
      } catch (error) {
        fail(error);
      }
    });
    selectMode();
  </script>
</body>
</html>
''';
}
