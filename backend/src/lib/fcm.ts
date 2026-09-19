import logger from './logger';

export interface PushNotificationPayload {
  title: string;
  body: string;
  data?: Record<string, string>;
}

export async function sendPushNotification(
  fcmToken: string,
  payload: PushNotificationPayload,
): Promise<boolean> {
  if (!fcmToken) return false;

  const serverKey = process.env.FCM_SERVER_KEY;
  if (!serverKey) {
    logger.warn('FCM_SERVER_KEY não configurado no .env, simulando envio de push:', {
      title: payload.title,
      token: fcmToken.slice(0, 10) + '...',
    });
    return true;
  }

  try {
    const response = await fetch('https://fcm.googleapis.com/fcm/send', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `key=${serverKey}`,
      },
      body: JSON.stringify({
        to: fcmToken,
        notification: {
          title: payload.title,
          body: payload.body,
          sound: 'default',
        },
        data: payload.data ?? {},
        priority: 'high',
      }),
    });

    const result = await response.json();
    logger.info('Resposta do envio de notificação push FCM:', result);
    return response.ok;
  } catch (error) {
    logger.error('Erro ao enviar notificação push via FCM:', error);
    return false;
  }
}
