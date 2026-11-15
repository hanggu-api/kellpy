import admin from 'firebase-admin';
import fs from 'fs';
import logger from './logger';
import { prisma } from './prisma';

export interface PushNotificationPayload {
  title: string;
  body: string;
  data?: Record<string, string>;
}

let adminReady = false;
let adminInitAttempted = false;

function initAdminOnce(): boolean {
  if (adminInitAttempted) return adminReady;
  adminInitAttempted = true;
  try {
    if (admin.apps.length > 0) {
      adminReady = true;
      return true;
    }
    const inlineJson = process.env.FIREBASE_SERVICE_ACCOUNT_JSON?.trim();
    const filePath =
      process.env.FIREBASE_SERVICE_ACCOUNT_PATH?.trim() ||
      process.env.GOOGLE_APPLICATION_CREDENTIALS?.trim();
    if (inlineJson) {
      const credential = JSON.parse(inlineJson);
      admin.initializeApp({ credential: admin.credential.cert(credential) });
      adminReady = true;
    } else if (filePath) {
      // Lê o JSON da conta de serviço do caminho informado. (applicationDefault()
      // sozinho NÃO lê FIREBASE_SERVICE_ACCOUNT_PATH — ele usa
      // GOOGLE_APPLICATION_CREDENTIALS ou o metadata do GCP — por isso o
      // fs.readFileSync explícito aqui.)
      const raw = fs.readFileSync(filePath, 'utf8');
      const credential = JSON.parse(raw);
      admin.initializeApp({ credential: admin.credential.cert(credential) });
      adminReady = true;
    } else {
      logger.warn(
        'Push desabilitado: nenhuma credencial Firebase configurada. ' +
          'Defina FIREBASE_SERVICE_ACCOUNT_JSON ou FIREBASE_SERVICE_ACCOUNT_PATH.',
      );
      adminReady = false;
    }
  } catch (error) {
    logger.error('Falha ao inicializar firebase-admin (push desabilitado):', error);
    adminReady = false;
  }
  return adminReady;
}

function normalizeToken(token: string | null | undefined): string | null {
  if (typeof token !== 'string') return null;
  const t = token.trim();
  if (t.length < 10 || t.length > 500) return null;
  if (/\s/.test(t)) return null;
  return t;
}

function isInvalidTokenError(error: unknown): boolean {
  const code =
    (error as { code?: string })?.code ??
    (error as { errorInfo?: { code?: string } })?.errorInfo?.code ??
    '';
  const message = error instanceof Error ? error.message : String(error ?? '');
  return (
    code.includes('invalid-registration-token') ||
    code.includes('registration-token-not-registered') ||
    code.includes('invalid-argument') ||
    /not[-\s]?registered|invalid.*token|registration.*token/i.test(message + ' ' + code)
  );
}

async function clearInvalidToken(token: string): Promise<void> {
  try {
    await prisma.user.updateMany({
      where: { fcmToken: token },
      data: { fcmToken: null },
    });
    logger.info('FCM token invalido removido do banco', {
      token: token.slice(0, 10) + '...',
    });
  } catch (error) {
    logger.warn('Falha ao limpar FCM token invalido:', error);
  }
}


export async function sendPushNotification(
  fcmToken: string,
  payload: PushNotificationPayload,
): Promise<boolean> {
  const token = normalizeToken(fcmToken);
  if (!token) {
    logger.warn('sendPushNotification ignorado: token FCM vazio ou invalido');
    return false;
  }
  if (!payload?.title?.trim() || !payload?.body?.trim()) {
    logger.warn('sendPushNotification ignorado: title/body vazios');
    return false;
  }
  if (!initAdminOnce()) {
    logger.warn('Push NAO enviado (sem credencial Firebase):', {
      title: payload.title,
      token: token.slice(0, 10) + '...',
    });
    return false;
  }
  try {
    const messageId = await admin.messaging().send({
      token,
      notification: { title: payload.title, body: payload.body },
      data: payload.data ?? {},
      android: {
        priority: 'high',
        notification: {
          sound: 'default',
          channelId: 'ride_alerts_v4',
          clickAction: 'FLUTTER_NOTIFICATION_CLICK',
        },
      },
      apns: {
        headers: { 'apns-priority': '10' },
        payload: { aps: { sound: 'default', badge: 1 } },
      },
    });
    logger.info('Push FCM enviado:', { messageId, title: payload.title });
    return true;
  } catch (error) {
    if (isInvalidTokenError(error)) {
      logger.warn('FCM token invalido/expirado, limpando:', {
        token: token.slice(0, 10) + '...',
      });
      await clearInvalidToken(token);
      return false;
    }
    logger.error('Erro ao enviar notificacao push via FCM:', error);
    return false;
  }
}

export async function sendPushToUser(
  userId: string,
  payload: PushNotificationPayload,
): Promise<boolean> {
  try {
    const user = await prisma.user.findUnique({
      where: { id: userId },
      select: { fcmToken: true, pushNotificationsEnabled: true },
    });
    if (!user?.fcmToken || !user.pushNotificationsEnabled) return false;
    return await sendPushNotification(user.fcmToken, payload);
  } catch (error) {
    logger.error('Erro ao buscar token para push:', error);
    return false;
  }
}

export async function sendPushToUsers(
  userIds: string[],
  payload: PushNotificationPayload,
): Promise<number> {
  const results = await Promise.all(userIds.map((id) => sendPushToUser(id, payload)));
  return results.filter(Boolean).length;
}
