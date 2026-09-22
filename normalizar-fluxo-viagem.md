# Normalizar o fluxo de viagem

## Objetivo

Implementar uma corrida com aceite automático do primeiro motorista compatível, tarifa-base fechada na solicitação, adicionais auditáveis calculados durante a viagem e pagamento por Mercado Pago (Pix, cartão ou dinheiro), expirando em cinco minutos se ninguém aceitar.

## Contrato fechado

```text
CLIENTE confirma origem, destino, categoria e forma de pagamento
  -> API calcula rota viária, ETA e tarifa-base
  -> PENDING / OFFERED, com expiresAt = criação + 5 min
  -> primeiro motorista compatível aceita
  -> ACCEPTED (motorista desloca até a origem)
  -> ARRIVED (GPS válido a até 80 m)
  -> IN_PROGRESS (viagem ao destino)
  -> COMPLETED
  -> API fecha o demonstrativo: tarifa-base + adicionais discriminados = total final
  -> passageiro vê o demonstrativo final
  -> pagamento confirmado pelo Mercado Pago ou pelo motorista no dinheiro
```

O passageiro não escolhe ou aceita ofertas. `suggestedPrice` deixa de ser entrada confiável do cliente: o servidor calcula e persiste a **tarifa-base** antes do despacho. O valor final é a composição explícita abaixo; nunca é alterado silenciosamente no cliente.

| Componente | Regra | Evidência persistida |
| --- | --- | --- |
| Tarifa-base | Fixa quando o passageiro confirma a solicitação. | Rota, distância, ETA, categoria e tabela de preço aplicadas à cotação. |
| Taxa de espera | Cobrada após a franquia no ponto de embarque ou em parada, conforme tabela publicada. | Início/fim, segundos cobrados, valor unitário e total. |
| Retenção em trânsito | Cobrada somente pela parcela de duração real que exceder a ETA-base acima de uma tolerância e taxa definidas. | ETA-base, duração monitorada, tolerância, segundos cobrados e total. |
| Mudança de rota | Cobrada apenas se o passageiro pedir ou confirmar novo destino/rota; desvio operacional do motorista não gera cobrança. | Solicitação/confirmação do passageiro, rota recalculada, distância/ETA adicional e valor. |
| Parada | Cobrada quando solicitada pelo passageiro e finalizada; inclui tempo e, se aplicável, trajeto adicional da parada. | Ponto, horários, confirmação e valor. |

Antes de confirmar Pix/cartão, e no encerramento para dinheiro, a API retorna o demonstrativo com `baseFare`, uma lista imutável de adicionais e `finalAmount`. O motorista não digita valores, e o passageiro não recebe uma cobrança de adicional sem descrição e evidência.

## Tarefas

- [ ] **1. Consolidar o modelo de corrida e o contrato HTTP.** Em `backend/prisma/schema.prisma`, acrescentar `expiresAt`, valores da rota/ETA, tarifa-base, total final, forma de pagamento e uma razão auditável para cada adicional; em `backend/src/lib/validation.ts`, exigir origem, destino, categoria e `PIX|CARD|CASH`, removendo `suggestedPrice` como valor informado pelo cliente. → Verificar migration aplicada e payload inválido retorna 400.

- [ ] **2. Criar cotação de rota e motor de adicionais no servidor.** Centralizar em uma função de domínio a consulta de rota (Mapbox/OSRM já disponíveis), com fallback controlado; ela retorna distância viária, duração estimada e tarifa-base por categoria. Criar um livro-razão de adicionais para espera, retenção acima da tolerância, parada e mudança solicitada pelo passageiro; cada item deve ter regra, período/rota de origem e valor. Persistir a cotação em `POST /services` antes de disparar a corrida. → Testes comprovam tarifa-base pela rota, adicionais corretos e total final igual à soma dos itens.

- [ ] **3. Substituir ofertas/negociação por despacho de aceite automático.** Em `backend/src/routes/services.ts`, manter apenas a oferta privada de despacho e `POST /offers/:offerId/accept-provider`; remover da interface e bloquear os caminhos de aceite/recusa/negociação pelo passageiro. A transação serializável deve atribuir a corrida somente ao primeiro aceite e registrar `driverAcceptedAt`, `driverStartLat` e `driverStartLng`. → Teste concorrente com dois motoristas deixa exatamente uma corrida em `ACCEPTED` e uma oferta em `ACCEPTED`.

- [ ] **4. Expirar a busca de motorista em cinco minutos.** Usar `ServiceRequest.expiresAt` como prazo absoluto desde a criação; renovar ofertas individuais de 45 s sem ultrapassar esse limite. Ao vencer, encerrar a corrida com motivo auditável `NO_DRIVER_FOUND`, recusar ofertas pendentes e notificar o passageiro uma vez. → Teste com relógio controlado comprova que aos 5 min não há redespacho nem aceite posterior.

- [ ] **5. Endurecer as transições e o rastreamento.** Preservar `ACCEPTED → ARRIVED → IN_PROGRESS → COMPLETED`, validando GPS recente e raio de 80 m para chegada. Medir, no servidor, espera, retenção acima da ETA/tolerância, paradas e mudanças confirmadas pelo passageiro; publicar eventos com `serviceId`, status, localização, ETA e demonstrativo parcial. → Testes de transições ilegais, GPS vencido, geofence, condições que não devem gerar adicional e evento com contrato consistente.

- [ ] **6. Integrar Mercado Pago no backend.** Criar um adaptador de pagamento via **Orders API** para Pix e cartão, idempotency key, webhook autenticado do tópico `order`, persistência de ID externo e estados `PENDING|PAID|FAILED|REFUNDED`; para dinheiro, permitir confirmação somente pelo motorista atribuído após `COMPLETED`. Pix retorna QR Code/Copia e Cola; cartão aceita somente token obtido com a Public Key. O valor enviado ao gateway deve ser exclusivamente o `finalAmount` do demonstrativo fechado pelo servidor. → Testes mockados para criação, webhook duplicado, assinatura inválida, divergência de valor e confirmação de dinheiro não autorizada.

- [ ] **7. Simplificar o Flutter para o novo contrato.** Em `app_flutter/lib/providers/service_provider.dart`, enviar somente os dados da solicitação; em `client_home.dart` exibir tarifa-base e escolha Pix/cartão/dinheiro; em `provider_home.dart` manter o botão único de aceitar e ações contextuais da viagem. `ride_status.dart` deve mostrar motorista, etapa, ETA, adicionais em andamento e demonstrativo final sempre a partir da API/evento. → Testes de widget cobrem solicitar, receber aceite automático, chegada, início, adicional válido, conclusão, demonstrativo e pagamento.

- [ ] **8. Atualizar testes, documentação e aceitação em dois aparelhos.** Ajustar testes de rota, despacho, expiração, status, pagamentos e WebSocket; atualizar `docs/API.md` e a matriz de fluxo. → Executar `npm test`, `npm run typecheck`, `npm run lint`, `flutter test`, `flutter analyze` e o roteiro manual: pedir → aceitar → chegar → iniciar → concluir → pagar com Pix, cartão e dinheiro.

## Pronto quando

- [ ] Uma corrida recebe um único motorista: o primeiro compatível que aceita.
- [ ] Sem aceite em cinco minutos, a corrida expira de maneira idempotente e avisada.
- [ ] A tarifa-base, distância e ETA são calculadas no servidor e permanecem imutáveis durante a viagem.
- [ ] Todo adicional tem motivo, dados de cálculo e valor apresentados no demonstrativo final; não há cobrança por desvio do motorista.
- [ ] Pix e cartão usam Mercado Pago com webhook idempotente sobre o total final; dinheiro é confirmado pelo motorista vinculado.
- [ ] Não há transições de estado, pagamentos ou eventos pertencentes a outra corrida/usuário.
