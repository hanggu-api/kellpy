import { describe, expect, it } from 'vitest';
import { buildFcmMessage } from './fcmPayload';

describe('buildFcmMessage', () => {
  it('sends dispatch actions as Android data-only and an iOS action-category alert', () => {
    const message = buildFcmMessage({
      title: 'Nova corrida para você',
      body: 'R$ 20,00 · 1,1 km até embarque · 3,4 km total',
      data: {
        type: 'DISPATCH',
        serviceId: 'ride-1',
        offerId: 'offer-1',
        amount: '20.00',
        distanceToPickupKm: '1.1',
        distanceTotalKm: '3.4',
        originAddress: 'Rua de Origem, 10',
        destination: 'Avenida de Destino, 20',
      },
    });

    expect(message).toEqual({
      data: {
        type: 'DISPATCH',
        serviceId: 'ride-1',
        offerId: 'offer-1',
        amount: '20.00',
        distanceToPickupKm: '1.1',
        distanceTotalKm: '3.4',
        originAddress: 'Rua de Origem, 10',
        destination: 'Avenida de Destino, 20',
        title: 'Nova corrida para você',
        body: 'R$ 20,00 · 1,1 km até embarque · 3,4 km total',
      },
      android: {
        priority: 'high',
        ttl: '45s',
      },
      apns: {
        headers: {
          'apns-priority': '10',
        },
        payload: {
          aps: {
            alert: {
              title: 'Nova corrida para você',
              body: 'R$ 20,00 · 1,1 km até embarque\nViagem: 3,4 km\nOrigem: Rua de Origem, 10\nDestino: Avenida de Destino, 20',
            },
            category: 'RIDE_DISPATCH',
            sound: 'default',
          },
        },
      },
    });
  });

  it('sends delivery offers as Android data-only with the shared iOS action category', () => {
    const message = buildFcmMessage({
      title: 'Nova entrega disponível',
      body: 'Restaurante Central · Rua das Flores, 20',
      data: {
        type: 'STORE_DELIVERY_OFFER',
        orderId: 'order-1',
        storeId: 'store-1',
      },
    });

    expect(message).toMatchObject({
      data: {
        type: 'STORE_DELIVERY_OFFER',
        orderId: 'order-1',
        storeId: 'store-1',
        title: 'Nova entrega disponível',
        body: 'Restaurante Central · Rua das Flores, 20',
      },
      android: {
        priority: 'high',
        ttl: '600s',
      },
      apns: {
        headers: {
          'apns-priority': '10',
        },
        payload: {
          aps: {
            alert: {
              title: 'Nova entrega disponível',
              body: 'Restaurante Central · Rua das Flores, 20',
            },
            category: 'RIDE_DISPATCH',
            sound: 'default',
          },
        },
      },
    });
    expect(message).not.toHaveProperty('notification');
    expect(message).toHaveProperty('apns.headers.apns-expiration');
  });

  it('sends passenger cancellation alerts with high-priority sound on Android and iOS', () => {
    const message = buildFcmMessage({
      title: 'Passageiro cancelou a viagem',
      body: 'Você receberá R$ 21,25 de taxa de cancelamento.',
      data: {
        type: 'PASSENGER_RIDE_CANCELLED',
        serviceId: 'ride-1',
        amount: '21.25',
      },
    });

    expect(message).toMatchObject({
      notification: {
        title: 'Passageiro cancelou a viagem',
        body: 'Você receberá R$ 21,25 de taxa de cancelamento.',
      },
      data: {
        type: 'PASSENGER_RIDE_CANCELLED',
        serviceId: 'ride-1',
        amount: '21.25',
      },
      android: {
        priority: 'high',
        notification: {
          sound: 'default',
          channel_id: 'ride_alerts_v4',
        },
      },
      apns: {
        headers: { 'apns-priority': '10' },
        payload: {
          aps: {
            alert: {
              title: 'Passageiro cancelou a viagem',
              body: 'Você receberá R$ 21,25 de taxa de cancelamento.',
            },
            sound: 'default',
          },
        },
      },
    });
  });

  it('keeps the existing platform notification for non-dispatch pushes', () => {
    const message = buildFcmMessage({
      title: 'Aviso',
      body: 'Mensagem',
      data: { type: 'SYSTEM_ANNOUNCEMENT' },
    });

    expect(message).toMatchObject({
      notification: { title: 'Aviso', body: 'Mensagem' },
      data: { type: 'SYSTEM_ANNOUNCEMENT' },
      android: {
        priority: 'high',
        notification: {
          sound: 'default',
          channel_id: 'ride_alerts_v4',
        },
      },
    });
  });
});
