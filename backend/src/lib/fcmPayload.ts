type FcmPayload = {
  title: string;
  body: string;
  data?: Record<string, string>;
};

export function buildFcmMessage(payload: FcmPayload) {
  const data = payload.data ?? {};
  if (data.type === 'STORE_DELIVERY_OFFER') {
    const expiresAt = Date.parse(data.offerExpiresAt ?? '');
    const expiresInSeconds = Number.isFinite(expiresAt)
      ? Math.floor((expiresAt - Date.now()) / 1000)
      : 10 * 60;
    const ttlSeconds = Math.max(0, Math.min(10 * 60, expiresInSeconds));
    const apns: Record<string, unknown> = {
      headers: {
        'apns-priority': '10',
        'apns-expiration': String(
          Number.isFinite(expiresAt)
            ? Math.floor(expiresAt / 1000)
            : Math.floor(Date.now() / 1000) + ttlSeconds,
        ),
      },
      payload: {
        aps: {
          alert: { title: payload.title, body: payload.body },
          category: 'RIDE_DISPATCH',
          sound: 'default',
        },
      },
    };
    return {
      data: { ...data, title: payload.title, body: payload.body },
      android: {
        priority: 'high',
        ttl: `${ttlSeconds}s`,
      },
      apns,
    };
  }

  if (data.type === 'DISPATCH') {
    const expiresAt = Date.parse(data.expiresAt ?? '');
    const ttlSeconds = Number.isFinite(expiresAt)
      ? Math.max(0, Math.floor((expiresAt - Date.now()) / 1000))
      : 45;
    const summary = [
      data.amount ? `R$ ${data.amount.replace('.', ',')}` : '',
      data.distanceToPickupKm
        ? `${data.distanceToPickupKm.replace('.', ',')} km até embarque`
        : '',
    ].filter(Boolean);
    const routeDetails = [
      data.distanceTotalKm
        ? `Viagem: ${data.distanceTotalKm.replace('.', ',')} km`
        : '',
      data.originAddress ? `Origem: ${data.originAddress}` : '',
      data.destination ? `Destino: ${data.destination}` : '',
    ].filter(Boolean);
    const alertBody = routeDetails.length
      ? `${summary.length ? summary.join(' · ') : payload.body}\n${routeDetails.join('\n')}`
      : payload.body;
    const apns: Record<string, unknown> = {
      headers: { 'apns-priority': '10' },
      payload: {
        aps: {
          alert: { title: payload.title, body: alertBody },
          category: 'RIDE_DISPATCH',
          sound: 'default',
        },
      },
    };
    if (Number.isFinite(expiresAt)) {
      (apns.headers as Record<string, string>)['apns-expiration'] = String(
        Math.floor(expiresAt / 1000),
      );
    }

    return {
      data: { ...data, title: payload.title, body: payload.body },
      android: {
        priority: 'high',
        ttl: `${ttlSeconds}s`,
      },
      apns,
    };
  }

  if (data.type === 'PASSENGER_RIDE_CANCELLED') {
    return {
      notification: { title: payload.title, body: payload.body },
      data,
      android: {
        priority: 'high',
        notification: { sound: 'default', channel_id: 'ride_alerts_v4' },
      },
      apns: {
        headers: { 'apns-priority': '10' },
        payload: {
          aps: {
            alert: { title: payload.title, body: payload.body },
            sound: 'default',
          },
        },
      },
    };
  }

  return {
    notification: { title: payload.title, body: payload.body },
    data,
    android: {
      priority: 'high',
      notification: { sound: 'default', channel_id: 'ride_alerts_v4' },
    },
  };
}
