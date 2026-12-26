import type { D1Database } from '@cloudflare/workers-types';

type StoreAppointmentsEnvironment = { DB: D1Database };
type StoreAppointmentsUser = { id: string; role: string };
type JsonResponse = (body: unknown, status?: number) => Response;
type StoreAppointmentNotification = {
  type: string;
  title: string;
  body: string;
  serviceId: string;
  dedupeKey: string;
  metadata: Record<string, unknown>;
  extraData: Record<string, string>;
};
type StoreAppointmentNotificationHandler = (
  userId: string,
  notification: StoreAppointmentNotification,
) => Promise<void>;
type ManagedStore = {
  id: string;
  placeId: string;
  slug: string;
  name: string;
  status: string;
  bookingEnabled: number | boolean;
};
type AppointmentSlot = {
  id: string;
  storeId: string;
  date: string;
  startTime: string;
  endTime: string;
  status: string;
  professionalId: string | null;
  professionalName: string | null;
  serviceId: string | null;
  serviceName: string | null;
  priceCents: number | null;
  durationMinutes: number | null;
};

function response(json: JsonResponse, body: unknown, status = 200): Response {
  const result = json(body, status);
  result.headers.set('Cache-Control', 'private, no-store');
  return result;
}

async function readJson(request: Request): Promise<Record<string, unknown> | null> {
  try {
    const value: unknown = await request.json();
    return value !== null && typeof value === 'object' && !Array.isArray(value)
      ? value as Record<string, unknown>
      : null;
  } catch (error) {
    if (error instanceof SyntaxError) return null;
    throw error;
  }
}

function optionalText(value: unknown, maxLength: number): string | null | undefined {
  if (value === null || value === '') return null;
  if (typeof value !== 'string') return undefined;
  const text = value.trim();
  return text.length <= maxLength ? text || null : undefined;
}

function isMoney(value: unknown): value is number {
  return typeof value === 'number' &&
    Number.isSafeInteger(value) &&
    value >= 0 &&
    value <= 100_000_000;
}

function isDate(value: unknown): value is string {
  return typeof value === 'string' &&
    /^\d{4}-\d{2}-\d{2}$/.test(value) &&
    !Number.isNaN(Date.parse(`${value}T00:00:00.000Z`)) &&
    new Date(`${value}T00:00:00.000Z`).toISOString().slice(0, 10) === value;
}

function isTime(value: unknown): value is string {
  return typeof value === 'string' && /^([01]\d|2[0-3]):[0-5]\d$/.test(value);
}

function timeMinutes(value: string): number {
  const [hours, minutes] = value.split(':').map(Number);
  return hours! * 60 + minutes!;
}

function decodedPathPart(value: string): string | null {
  try {
    return decodeURIComponent(value);
  } catch {
    return null;
  }
}

async function managedStore(
  env: StoreAppointmentsEnvironment,
  storeId: string,
  user: StoreAppointmentsUser,
): Promise<ManagedStore | null> {
  return env.DB.prepare(
    `SELECT s."id",s."placeId",s."slug",s."name",s."status",s."bookingEnabled"
     FROM "Store" s
     JOIN "StoreAdmin" sa ON sa."storeId"=s."placeId"
     WHERE s."id"=? AND sa."userId"=? LIMIT 1`,
  )
    .bind(storeId, user.id)
    .first<ManagedStore>();
}

async function notifyUser(
  notify: StoreAppointmentNotificationHandler | undefined,
  userId: string,
  type: string,
  title: string,
  body: string,
  appointmentId: string,
  storeSlug?: string,
): Promise<void> {
  if (!notify) return;
  try {
    await notify(userId, {
      type,
      title,
      body,
      serviceId: appointmentId,
      dedupeKey: `${type}:${appointmentId}`,
      metadata: { appointmentId, ...(storeSlug ? { storeSlug } : {}) },
      extraData: { type, appointmentId, ...(storeSlug ? { storeSlug } : {}) },
    });
  } catch (error) {
    console.error('Não foi possível enviar a notificação de agendamento', {
      appointmentId,
      type,
      error,
    });
  }
}

async function notifyStore(
  env: StoreAppointmentsEnvironment,
  store: ManagedStore,
  notify: StoreAppointmentNotificationHandler | undefined,
  type: string,
  title: string,
  body: string,
  appointmentId: string,
): Promise<void> {
  const owner = await env.DB.prepare(
    `SELECT "userId" FROM "StoreAdmin"
     WHERE "storeId"=? ORDER BY "userId" ASC LIMIT 1`,
  )
    .bind(store.placeId)
    .first<{ userId: string }>();
  if (owner) {
    await notifyUser(notify, owner.userId, type, title, body, appointmentId);
  }
}

async function storeForAppointment(
  env: StoreAppointmentsEnvironment,
  slug: string,
): Promise<ManagedStore | null> {
  return env.DB.prepare(
    `SELECT s."id",s."placeId",s."slug",s."name",s."status",s."bookingEnabled"
     FROM "Store" s JOIN "ImportedPlace" p ON p."id"=s."placeId"
     WHERE (s."slug"=? OR s."id"=? OR s."placeId"=?)
       AND s."status"='active' AND p."active"=1
     LIMIT 1`,
  )
    .bind(slug, slug, slug)
    .first<ManagedStore>();
}

async function createAppointment(
  request: Request,
  env: StoreAppointmentsEnvironment,
  user: StoreAppointmentsUser,
  slug: string,
  json: JsonResponse,
  notify: StoreAppointmentNotificationHandler | undefined,
): Promise<Response> {
  if (user.role !== 'CLIENT') {
    return response(json, { error: 'Somente clientes podem solicitar horários.' }, 403);
  }
  const input = await readJson(request);
  const slotId = typeof input?.slotId === 'string' ? input.slotId.trim() : '';
  const customerNote = input?.customerNote === undefined
    ? null
    : optionalText(input.customerNote, 500);
  if (!slotId || slotId.length > 200 || customerNote === undefined) {
    return response(json, { error: 'Confira o horário e a observação.' }, 400);
  }

  const store = await storeForAppointment(env, slug);
  if (!store) return response(json, { error: 'Loja não encontrada.' }, 404);
  if (!store.bookingEnabled || Number(store.bookingEnabled) !== 1) {
    return response(json, { error: 'Esta loja não está aceitando agendamentos.' }, 409);
  }

  const slot = await env.DB.prepare(
    `SELECT a."id",a."storeId",a."date",a."startTime",a."endTime",a."status",
            a."professionalId",p."name" AS "professionalName",a."serviceId",
            s."name" AS "serviceName",s."priceCents",s."durationMinutes"
     FROM "StoreAvailabilitySlot" a
     LEFT JOIN "StoreProfessional" p
       ON p."id"=a."professionalId" AND p."active"=1
     LEFT JOIN "StoreService" s
       ON s."id"=a."serviceId" AND s."active"=1
     WHERE a."id"=? AND a."storeId"=? AND a."status"='AVAILABLE'
     LIMIT 1`,
  )
    .bind(slotId, store.id)
    .first<AppointmentSlot>();
  if (!slot) {
    return response(json, { error: 'Esse horário não está mais disponível.' }, 409);
  }

  const appointmentDate = slot.date.slice(0, 10);
  const today = new Date().toISOString().slice(0, 10);
  if (appointmentDate < today) {
    return response(json, { error: 'Não é possível solicitar um horário passado.' }, 422);
  }

  const appointmentId = crypto.randomUUID();
  const now = new Date().toISOString();
  const hold = await env.DB.prepare(
    `UPDATE "StoreAvailabilitySlot" SET "status"='BOOKED',"updatedAt"=?
     WHERE "id"=? AND "storeId"=? AND "status"='AVAILABLE'
       AND substr("date",1,10)>=?`,
  )
    .bind(now, slot.id, store.id, today)
    .run();
  if (!hold.meta.changes) {
    return response(json, { error: 'Esse horário acabou de ser confirmado.' }, 409);
  }

  const durationMinutes = slot.durationMinutes ??
    Math.max(1, timeMinutes(slot.endTime) - timeMinutes(slot.startTime));
  try {
    await env.DB.prepare(
      `INSERT INTO "StoreAppointment"
         ("id","storeId","userId","slotId","serviceId","professionalId",
          "status","date","startTime","endTime","serviceName","professionalName",
          "priceCents","durationMinutes","customerNote","createdAt","updatedAt")
       VALUES (?,?,?,?,? ,?,'CONFIRMED',?,?,?,?,?,?,?,?,?,?)`,
    )
      .bind(
        appointmentId,
        store.id,
        user.id,
        slot.id,
        slot.serviceId,
        slot.professionalId,
        slot.date,
        slot.startTime,
        slot.endTime,
        slot.serviceName ?? 'Atendimento',
        slot.professionalName,
        slot.priceCents ?? 0,
        durationMinutes,
        customerNote,
        now,
        now,
      )
      .run();
  } catch (error) {
    try {
      await env.DB.prepare(
        `UPDATE "StoreAvailabilitySlot" SET "status"='AVAILABLE',"updatedAt"=?
         WHERE "id"=? AND "status"='BOOKED'
           AND NOT EXISTS (
             SELECT 1 FROM "StoreAppointment" WHERE "slotId"=?
           )`,
      )
        .bind(now, slot.id, slot.id)
        .run();
    } catch (cleanupError) {
      console.error('Não foi possível liberar o horário após falha ao salvar', {
        appointmentId,
        slotId: slot.id,
        cleanupError,
      });
    }
    throw error;
  }

  const customer = await env.DB.prepare(
    `SELECT "name" FROM "User" WHERE "id"=? LIMIT 1`,
  )
    .bind(user.id)
    .first<{ name: string }>();
  await notifyStore(
    env,
    store,
    notify,
    'STORE_APPOINTMENT_REQUEST',
    'Novo agendamento confirmado',
    `${customer?.name ?? 'Um cliente'} agendou ${slot.serviceName ?? 'um atendimento'} para ${appointmentDate} às ${slot.startTime}.`,
    appointmentId,
  );
  await notifyUser(
    notify,
    user.id,
    'STORE_APPOINTMENT_STATUS',
    'Agendamento confirmado',
    `A loja ${store.name} confirmou seu horário para ${appointmentDate} às ${slot.startTime}.`,
    appointmentId,
    store.slug,
  );
  return response(json, {
    id: appointmentId,
    storeId: store.id,
    storeName: store.name,
    serviceName: slot.serviceName ?? 'Atendimento',
    professionalName: slot.professionalName,
    date: slot.date,
    startTime: slot.startTime,
    endTime: slot.endTime,
    priceCents: slot.priceCents ?? 0,
    durationMinutes,
    status: 'CONFIRMED',
    customerNote,
    createdAt: now,
  }, 201);
}

async function listCustomerAppointments(
  env: StoreAppointmentsEnvironment,
  user: StoreAppointmentsUser,
  json: JsonResponse,
): Promise<Response> {
  if (user.role !== 'CLIENT') {
    return response(json, { error: 'Somente clientes podem consultar agendamentos.' }, 403);
  }
  const result = await env.DB.prepare(
    `SELECT a."id",a."storeId",s."slug",s."name" AS "storeName",
            a."serviceId",a."serviceName",a."professionalId",
            a."professionalName",a."date",a."startTime",a."endTime",
            a."priceCents",a."durationMinutes",a."status",
            a."customerNote",a."merchantNote",a."createdAt"
     FROM "StoreAppointment" a
     JOIN "Store" s ON s."id"=a."storeId"
     WHERE a."userId"=?
     ORDER BY a."date" DESC,a."startTime" DESC
     LIMIT 100`,
  )
    .bind(user.id)
    .all();
  return response(json, result.results ?? []);
}

async function cancelCustomerAppointment(
  env: StoreAppointmentsEnvironment,
  user: StoreAppointmentsUser,
  appointmentId: string,
  json: JsonResponse,
  notify: StoreAppointmentNotificationHandler | undefined,
): Promise<Response> {
  if (user.role !== 'CLIENT') {
    return response(json, { error: 'Somente clientes podem cancelar agendamentos.' }, 403);
  }
  const appointment = await env.DB.prepare(
    `SELECT a."id",a."storeId",a."slotId",a."status",a."date",
            s."placeId",s."name" AS "storeName"
     FROM "StoreAppointment" a JOIN "Store" s ON s."id"=a."storeId"
     WHERE a."id"=? AND a."userId"=? LIMIT 1`,
  )
    .bind(appointmentId, user.id)
    .first<{
      id: string;
      storeId: string;
      slotId: string;
      status: string;
      date: string;
      placeId: string;
      storeName: string;
    }>();
  if (!appointment) return response(json, { error: 'Agendamento não encontrado.' }, 404);
  if (!['PENDING', 'CONFIRMED'].includes(appointment.status)) {
    return response(json, { error: 'Este agendamento não pode mais ser cancelado.' }, 409);
  }
  if (appointment.date.slice(0, 10) < new Date().toISOString().slice(0, 10)) {
    return response(json, { error: 'Não é possível cancelar um agendamento passado.' }, 409);
  }

  const now = new Date().toISOString();
  const updated = await env.DB.prepare(
    `UPDATE "StoreAppointment" SET "status"='CANCELLED',"updatedAt"=?
     WHERE "id"=? AND "userId"=? AND "status"=?`,
  )
    .bind(now, appointment.id, user.id, appointment.status)
    .run();
  if (!updated.meta.changes) {
    return response(json, { error: 'O agendamento mudou. Atualize e tente novamente.' }, 409);
  }

  const slotStatus = appointment.status === 'PENDING'
    ? 'BOOKING_PENDING'
    : 'BOOKED';
  const released = await env.DB.prepare(
    `UPDATE "StoreAvailabilitySlot" SET "status"='AVAILABLE',"updatedAt"=?
     WHERE "id"=? AND "storeId"=? AND "status"=?`,
  )
    .bind(now, appointment.slotId, appointment.storeId, slotStatus)
    .run();
  if (!released.meta.changes) {
    await env.DB.prepare(
      `UPDATE "StoreAppointment" SET "status"=?,"updatedAt"=?
       WHERE "id"=? AND "status"='CANCELLED'`,
    )
      .bind(appointment.status, now, appointment.id)
      .run();
    return response(json, { error: 'Não foi possível liberar esse horário. Atualize e tente novamente.' }, 409);
  }

  const store = {
    id: appointment.storeId,
    placeId: appointment.placeId,
    slug: '',
    name: appointment.storeName,
    status: '',
    bookingEnabled: 1,
  };
  await notifyStore(
    env,
    store,
    notify,
    'STORE_APPOINTMENT_CANCELLED',
    'Agendamento cancelado pelo cliente',
    'O horário foi liberado para outro cliente.',
    appointment.id,
  );
  return response(json, { id: appointment.id, status: 'CANCELLED' });
}

async function listManagedAppointments(
  env: StoreAppointmentsEnvironment,
  storeId: string,
  json: JsonResponse,
): Promise<Response> {
  const result = await env.DB.prepare(
    `SELECT a."id",a."storeId",a."userId",u."name" AS "customerName",
            u."phone" AS "customerPhone",a."slotId",a."serviceId",
            a."serviceName",a."professionalId",a."professionalName",
            a."date",a."startTime",a."endTime",a."priceCents",
            a."durationMinutes",a."status",a."customerNote",
            a."merchantNote",a."createdAt"
     FROM "StoreAppointment" a
     JOIN "User" u ON u."id"=a."userId"
     WHERE a."storeId"=?
     ORDER BY CASE a."status" WHEN 'PENDING' THEN 0 ELSE 1 END,
              a."date" ASC,a."startTime" ASC
     LIMIT 200`,
  )
    .bind(storeId)
    .all();
  return response(json, result.results ?? []);
}

async function updateManagedAppointment(
  request: Request,
  env: StoreAppointmentsEnvironment,
  store: ManagedStore,
  appointmentId: string,
  json: JsonResponse,
  notify: StoreAppointmentNotificationHandler | undefined,
): Promise<Response> {
  const input = await readJson(request);
  const status = input?.status;
  const merchantNote = optionalText(input?.merchantNote, 500);
  if (
    (status !== 'CONFIRMED' && status !== 'REJECTED') ||
    merchantNote === undefined
  ) {
    return response(json, { error: 'Informe se o horário foi confirmado ou recusado.' }, 400);
  }
  const appointment = await env.DB.prepare(
    `SELECT "id","userId","slotId","status" FROM "StoreAppointment"
     WHERE "id"=? AND "storeId"=? LIMIT 1`,
  )
    .bind(appointmentId, store.id)
    .first<{ id: string; userId: string; slotId: string; status: string }>();
  if (!appointment) return response(json, { error: 'Agendamento não encontrado.' }, 404);
  if (appointment.status !== 'PENDING') {
    return response(json, { error: 'Somente solicitações pendentes podem ser decididas.' }, 409);
  }

  const now = new Date().toISOString();
  const updated = await env.DB.prepare(
    `UPDATE "StoreAppointment" SET "status"=?,"merchantNote"=?,"updatedAt"=?
     WHERE "id"=? AND "storeId"=? AND "status"='PENDING'`,
  )
    .bind(status, merchantNote, now, appointment.id, store.id)
    .run();
  if (!updated.meta.changes) {
    return response(json, { error: 'A solicitação já foi decidida.' }, 409);
  }

  const slotStatus = status === 'CONFIRMED' ? 'BOOKED' : 'AVAILABLE';
  const slotUpdate = await env.DB.prepare(
    `UPDATE "StoreAvailabilitySlot" SET "status"=?,"updatedAt"=?
     WHERE "id"=? AND "storeId"=? AND "status"='BOOKING_PENDING'`,
  )
    .bind(slotStatus, now, appointment.slotId, store.id)
    .run();
  if (!slotUpdate.meta.changes) {
    await env.DB.prepare(
      `UPDATE "StoreAppointment" SET "status"='PENDING',"merchantNote"=NULL,
         "updatedAt"=? WHERE "id"=? AND "status"=?`,
    )
      .bind(now, appointment.id, status)
      .run();
    return response(json, { error: 'O horário não está mais reservado para esta solicitação.' }, 409);
  }

  await notifyUser(
    notify,
    appointment.userId,
    'STORE_APPOINTMENT_STATUS',
    status === 'CONFIRMED' ? 'Agendamento confirmado' : 'Agendamento não confirmado',
    status === 'CONFIRMED'
      ? `A loja ${store.name} confirmou seu horário.`
      : `A loja ${store.name} não pôde confirmar esse horário.`,
    appointment.id,
    store.slug,
  );
  return response(json, {
    id: appointment.id,
    status,
    merchantNote,
    updatedAt: now,
  });
}

async function listServices(
  env: StoreAppointmentsEnvironment,
  storeId: string,
  json: JsonResponse,
): Promise<Response> {
  const result = await env.DB.prepare(
    `SELECT s."id",s."storeId",s."professionalId",s."name",s."description",
            s."priceCents",s."durationMinutes",s."active",
            p."name" AS "professionalName",p."role" AS "professionalRole"
     FROM "StoreService" s
     LEFT JOIN "StoreProfessional" p ON p."id"=s."professionalId"
     WHERE s."storeId"=? ORDER BY s."active" DESC,s."name" ASC LIMIT 200`,
  )
    .bind(storeId)
    .all();
  return response(json, result.results ?? []);
}

async function saveService(
  request: Request,
  env: StoreAppointmentsEnvironment,
  store: ManagedStore,
  serviceId: string | null,
  json: JsonResponse,
): Promise<Response> {
  const input = await readJson(request);
  const name = optionalText(input?.name, 120);
  const description = optionalText(input?.description, 1000);
  const priceCents = input?.priceCents;
  const durationMinutes = input?.durationMinutes;
  const rawProfessionalId = input?.professionalId;
  const professionalId = rawProfessionalId === null || rawProfessionalId === ''
    ? null
    : typeof rawProfessionalId === 'string'
    ? rawProfessionalId.trim()
    : undefined;
  const active = input?.active === undefined ? true : input.active;
  if (
    !name || description === undefined || !isMoney(priceCents) ||
    typeof durationMinutes !== 'number' || !Number.isSafeInteger(durationMinutes) ||
    durationMinutes < 5 || durationMinutes > 480 ||
    professionalId === undefined || typeof active !== 'boolean'
  ) {
    return response(json, { error: 'Confira o nome, preço, duração e profissional do serviço.' }, 400);
  }
  if (professionalId !== null) {
    const professional = await env.DB.prepare(
      `SELECT 1 AS "found" FROM "StoreProfessional"
       WHERE "id"=? AND "storeId"=? AND "active"=1 LIMIT 1`,
    )
      .bind(professionalId, store.id)
      .first();
    if (!professional) {
      return response(json, { error: 'O profissional selecionado não está ativo nesta loja.' }, 422);
    }
  }

  const now = new Date().toISOString();
  if (!serviceId) {
    const id = crypto.randomUUID();
    await env.DB.prepare(
      `INSERT INTO "StoreService"
         ("id","storeId","professionalId","name","description","priceCents",
          "durationMinutes","active","createdAt","updatedAt")
       VALUES (?,?,?,?,?,?,?,?,?,?)`,
    )
      .bind(id, store.id, professionalId, name, description, priceCents, durationMinutes, active ? 1 : 0, now, now)
      .run();
    return response(json, {
      id,
      storeId: store.id,
      professionalId,
      name,
      description,
      priceCents,
      durationMinutes,
      active,
    }, 201);
  }

  const updated = await env.DB.prepare(
    `UPDATE "StoreService" SET "professionalId"=?,"name"=?,"description"=?,
       "priceCents"=?,"durationMinutes"=?,"active"=?,"updatedAt"=?
     WHERE "id"=? AND "storeId"=?`,
  )
    .bind(professionalId, name, description, priceCents, durationMinutes, active ? 1 : 0, now, serviceId, store.id)
    .run();
  if (!updated.meta.changes) return response(json, { error: 'Serviço não encontrado.' }, 404);
  return response(json, {
    id: serviceId,
    storeId: store.id,
    professionalId,
    name,
    description,
    priceCents,
    durationMinutes,
    active,
  });
}

async function deleteService(
  env: StoreAppointmentsEnvironment,
  storeId: string,
  serviceId: string,
  json: JsonResponse,
): Promise<Response> {
  const result = await env.DB.prepare(
    `UPDATE "StoreService" SET "active"=0,"updatedAt"=?
     WHERE "id"=? AND "storeId"=? AND "active"=1`,
  )
    .bind(new Date().toISOString(), serviceId, storeId)
    .run();
  if (!result.meta.changes) return response(json, { error: 'Serviço não encontrado.' }, 404);
  return response(json, { id: serviceId, active: false });
}

async function listProfessionals(
  env: StoreAppointmentsEnvironment,
  storeId: string,
  json: JsonResponse,
): Promise<Response> {
  const result = await env.DB.prepare(
    `SELECT "id","storeId","name","role","bio","photoUrl","active"
     FROM "StoreProfessional" WHERE "storeId"=?
     ORDER BY "active" DESC,"name" ASC LIMIT 200`,
  )
    .bind(storeId)
    .all();
  return response(json, result.results ?? []);
}

async function saveProfessional(
  request: Request,
  env: StoreAppointmentsEnvironment,
  store: ManagedStore,
  professionalId: string | null,
  json: JsonResponse,
): Promise<Response> {
  const input = await readJson(request);
  const name = optionalText(input?.name, 120);
  const role = optionalText(input?.role, 120);
  const bio = optionalText(input?.bio, 1000);
  const photoUrl = optionalText(input?.photoUrl, 2048);
  const active = input?.active === undefined ? true : input.active;
  if (
    !name || !role || bio === undefined || photoUrl === undefined ||
    typeof active !== 'boolean'
  ) {
    return response(json, { error: 'Confira o nome, função e dados do profissional.' }, 400);
  }
  if (photoUrl !== null) {
    try {
      if (new URL(photoUrl).protocol !== 'https:') throw new Error('URL');
    } catch {
      return response(json, { error: 'A foto precisa usar uma URL HTTPS válida.' }, 400);
    }
  }

  const now = new Date().toISOString();
  if (!professionalId) {
    const id = crypto.randomUUID();
    await env.DB.prepare(
      `INSERT INTO "StoreProfessional"
         ("id","storeId","name","role","bio","photoUrl","active","createdAt","updatedAt")
       VALUES (?,?,?,?,?,?,?,?,?)`,
    )
      .bind(id, store.id, name, role, bio, photoUrl, active ? 1 : 0, now, now)
      .run();
    return response(json, {
      id,
      storeId: store.id,
      name,
      role,
      bio,
      photoUrl,
      active,
    }, 201);
  }

  const updated = await env.DB.prepare(
    `UPDATE "StoreProfessional" SET "name"=?,"role"=?,"bio"=?,
       "photoUrl"=?,"active"=?,"updatedAt"=?
     WHERE "id"=? AND "storeId"=?`,
  )
    .bind(name, role, bio, photoUrl, active ? 1 : 0, now, professionalId, store.id)
    .run();
  if (!updated.meta.changes) {
    return response(json, { error: 'Profissional não encontrado.' }, 404);
  }
  return response(json, {
    id: professionalId,
    storeId: store.id,
    name,
    role,
    bio,
    photoUrl,
    active,
  });
}

async function deleteProfessional(
  env: StoreAppointmentsEnvironment,
  storeId: string,
  professionalId: string,
  json: JsonResponse,
): Promise<Response> {
  const result = await env.DB.prepare(
    `UPDATE "StoreProfessional" SET "active"=0,"updatedAt"=?
     WHERE "id"=? AND "storeId"=? AND "active"=1`,
  )
    .bind(new Date().toISOString(), professionalId, storeId)
    .run();
  if (!result.meta.changes) {
    return response(json, { error: 'Profissional não encontrado.' }, 404);
  }
  return response(json, { id: professionalId, active: false });
}

async function listManagedAvailability(
  request: Request,
  env: StoreAppointmentsEnvironment,
  storeId: string,
  json: JsonResponse,
): Promise<Response> {
  const params = new URL(request.url).searchParams;
  const values = params.getAll('date');
  const date = values[0]?.trim();
  if (values.length > 1 || (date !== undefined && !isDate(date))) {
    return response(json, { error: 'Data inválida.' }, 400);
  }
  const dateFilter = date ? 'AND substr(a."date",1,10)=?' : '';
  const statement = env.DB.prepare(
    `SELECT a."id",a."date",a."startTime",a."endTime",a."status",
            a."professionalId",p."name" AS "professionalName",
            a."serviceId",s."name" AS "serviceName",
            s."durationMinutes"
     FROM "StoreAvailabilitySlot" a
     LEFT JOIN "StoreProfessional" p ON p."id"=a."professionalId"
     LEFT JOIN "StoreService" s ON s."id"=a."serviceId"
     WHERE a."storeId"=? ${dateFilter}
     ORDER BY a."date" ASC,a."startTime" ASC LIMIT 200`,
  );
  const result = date
    ? await statement.bind(storeId, date).all()
    : await statement.bind(storeId).all();
  return response(json, result.results ?? []);
}

async function createAvailability(
  request: Request,
  env: StoreAppointmentsEnvironment,
  store: ManagedStore,
  json: JsonResponse,
): Promise<Response> {
  const input = await readJson(request);
  const date = input?.date;
  const startTime = input?.startTime;
  const endTime = input?.endTime;
  const rawServiceId = input?.serviceId;
  const rawProfessionalId = input?.professionalId;
  let serviceId = rawServiceId === null || rawServiceId === ''
    ? null
    : typeof rawServiceId === 'string'
    ? rawServiceId.trim()
    : undefined;
  let professionalId = rawProfessionalId === null || rawProfessionalId === ''
    ? null
    : typeof rawProfessionalId === 'string'
    ? rawProfessionalId.trim()
    : undefined;
  if (
    !isDate(date) || !isTime(startTime) || !isTime(endTime) ||
    timeMinutes(endTime) <= timeMinutes(startTime) ||
    serviceId === undefined || professionalId === undefined
  ) {
    return response(json, { error: 'Confira a data, horário, serviço e profissional.' }, 400);
  }
  if (date < new Date().toISOString().slice(0, 10)) {
    return response(json, { error: 'Não é possível criar horários no passado.' }, 422);
  }

  let serviceDuration = 0;
  if (serviceId) {
    const service = await env.DB.prepare(
      `SELECT "professionalId","durationMinutes"
       FROM "StoreService" WHERE "id"=? AND "storeId"=? AND "active"=1 LIMIT 1`,
    )
      .bind(serviceId, store.id)
      .first<{ professionalId: string | null; durationMinutes: number }>();
    if (!service) return response(json, { error: 'O serviço não está ativo nesta loja.' }, 422);
    serviceDuration = service.durationMinutes;
    if (service.professionalId) {
      if (professionalId && professionalId !== service.professionalId) {
        return response(json, { error: 'O serviço está vinculado a outro profissional.' }, 422);
      }
      professionalId = service.professionalId;
    }
  }
  if (professionalId) {
    const professional = await env.DB.prepare(
      `SELECT 1 AS "found" FROM "StoreProfessional"
       WHERE "id"=? AND "storeId"=? AND "active"=1 LIMIT 1`,
    )
      .bind(professionalId, store.id)
      .first();
    if (!professional) {
      return response(json, { error: 'O profissional não está ativo nesta loja.' }, 422);
    }
  }
  if (timeMinutes(endTime) - timeMinutes(startTime) < serviceDuration) {
    return response(json, { error: 'O horário é menor que a duração do serviço.' }, 422);
  }

  const overlap = await env.DB.prepare(
    `SELECT 1 AS "found" FROM "StoreAvailabilitySlot"
     WHERE "storeId"=? AND substr("date",1,10)=?
       AND "status" IN ('AVAILABLE','BOOKING_PENDING','BOOKED')
       AND "startTime"<? AND "endTime">?
       AND ("professionalId"=? OR "professionalId" IS NULL OR ? IS NULL)
     LIMIT 1`,
  )
    .bind(store.id, date, endTime, startTime, professionalId, professionalId)
    .first();
  if (overlap) {
    return response(json, { error: 'Já existe um horário sobreposto para essa agenda.' }, 409);
  }

  const id = crypto.randomUUID();
  const now = new Date().toISOString();
  const slotDate = `${date}T00:00:00.000Z`;
  await env.DB.prepare(
    `INSERT INTO "StoreAvailabilitySlot"
       ("id","storeId","professionalId","serviceId","date","startTime",
        "endTime","status","createdAt","updatedAt")
     VALUES (?,?,?,?,?,?,?,'AVAILABLE',?,?)`,
  )
    .bind(id, store.id, professionalId, serviceId, slotDate, startTime, endTime, now, now)
    .run();
  return response(json, {
    id,
    storeId: store.id,
    professionalId,
    serviceId,
    date: slotDate,
    startTime,
    endTime,
    status: 'AVAILABLE',
  }, 201);
}

async function deleteAvailability(
  env: StoreAppointmentsEnvironment,
  storeId: string,
  slotId: string,
  json: JsonResponse,
): Promise<Response> {
  const appointment = await env.DB.prepare(
    `SELECT 1 AS "found" FROM "StoreAppointment" WHERE "slotId"=? LIMIT 1`,
  )
    .bind(slotId)
    .first();
  if (appointment) {
    return response(json, { error: 'Este horário já possui histórico e não pode ser removido.' }, 409);
  }
  const result = await env.DB.prepare(
    `DELETE FROM "StoreAvailabilitySlot"
     WHERE "id"=? AND "storeId"=? AND "status"='AVAILABLE'`,
  )
    .bind(slotId, storeId)
    .run();
  if (!result.meta.changes) {
    return response(json, { error: 'Somente horários disponíveis podem ser removidos.' }, 409);
  }
  return response(json, { id: slotId, deleted: true });
}

export async function handleStoreAppointmentsRequest(
  request: Request,
  env: StoreAppointmentsEnvironment,
  path: string,
  user: StoreAppointmentsUser,
  json: JsonResponse,
  notify?: StoreAppointmentNotificationHandler,
): Promise<Response | null> {
  if (path === '/client/store-appointments' && request.method === 'GET') {
    return listCustomerAppointments(env, user, json);
  }
  if (path === '/client/store-appointments' && request.method === 'POST') {
    return response(json, { error: 'Use a rota da loja para solicitar o horário.' }, 404);
  }

  const customerAppointmentMatch = path.match(/^\/client\/store-appointments\/([^/]+)$/);
  if (customerAppointmentMatch && request.method === 'PATCH') {
    const appointmentId = decodedPathPart(customerAppointmentMatch[1]!);
    const input = await readJson(request);
    if (!appointmentId || input?.status !== 'CANCELLED') {
      return response(json, { error: 'Identificador ou ação inválida.' }, 400);
    }
    return cancelCustomerAppointment(env, user, appointmentId, json, notify);
  }

  const storeAppointmentMatch = path.match(/^\/stores\/([^/]+)\/appointments$/);
  if (storeAppointmentMatch && request.method === 'POST') {
    const slug = decodedPathPart(storeAppointmentMatch[1]!);
    if (!slug) return response(json, { error: 'Identificador de loja inválido.' }, 400);
    return createAppointment(request, env, user, slug, json, notify);
  }

  const providerMatch = path.match(/^\/provider\/stores\/([^/]+)\/(appointments(?:\/[^/]+)?|services(?:\/[^/]+)?|professionals(?:\/[^/]+)?|availability(?:\/[^/]+)?)$/);
  if (!providerMatch) return null;
  if (
    user.role !== 'PROVIDER' &&
    user.role !== 'STORE_OWNER' &&
    user.role !== 'STORE_ADMIN'
  ) {
    return response(json, { error: 'Acesso negado.' }, 403);
  }
  const storeId = decodedPathPart(providerMatch[1]!);
  if (!storeId) return response(json, { error: 'Identificador de loja inválido.' }, 400);
  const store = await managedStore(env, storeId, user);
  if (!store) return response(json, { error: 'Loja não encontrada.' }, 404);
  const resource = providerMatch[2]!;

  if (resource === 'appointments' && request.method === 'GET') {
    return listManagedAppointments(env, store.id, json);
  }
  const appointmentMatch = resource.match(/^appointments\/([^/]+)$/);
  if (appointmentMatch && request.method === 'PATCH') {
    const appointmentId = decodedPathPart(appointmentMatch[1]!);
    if (!appointmentId) return response(json, { error: 'Identificador inválido.' }, 400);
    return updateManagedAppointment(request, env, store, appointmentId, json, notify);
  }

  if (resource === 'services' && request.method === 'GET') {
    return listServices(env, store.id, json);
  }
  if (resource === 'services' && request.method === 'POST') {
    return saveService(request, env, store, null, json);
  }
  const serviceMatch = resource.match(/^services\/([^/]+)$/);
  if (serviceMatch) {
    const serviceId = decodedPathPart(serviceMatch[1]!);
    if (!serviceId) return response(json, { error: 'Identificador inválido.' }, 400);
    if (request.method === 'PATCH') return saveService(request, env, store, serviceId, json);
    if (request.method === 'DELETE') return deleteService(env, store.id, serviceId, json);
  }

  if (resource === 'professionals' && request.method === 'GET') {
    return listProfessionals(env, store.id, json);
  }
  if (resource === 'professionals' && request.method === 'POST') {
    return saveProfessional(request, env, store, null, json);
  }
  const professionalMatch = resource.match(/^professionals\/([^/]+)$/);
  if (professionalMatch) {
    const professionalId = decodedPathPart(professionalMatch[1]!);
    if (!professionalId) return response(json, { error: 'Identificador inválido.' }, 400);
    if (request.method === 'PATCH') {
      return saveProfessional(request, env, store, professionalId, json);
    }
    if (request.method === 'DELETE') {
      return deleteProfessional(env, store.id, professionalId, json);
    }
  }

  if (resource === 'availability' && request.method === 'GET') {
    return listManagedAvailability(request, env, store.id, json);
  }
  if (resource === 'availability' && request.method === 'POST') {
    return createAvailability(request, env, store, json);
  }
  const availabilityMatch = resource.match(/^availability\/([^/]+)$/);
  if (availabilityMatch && request.method === 'DELETE') {
    const slotId = decodedPathPart(availabilityMatch[1]!);
    if (!slotId) return response(json, { error: 'Identificador inválido.' }, 400);
    return deleteAvailability(env, store.id, slotId, json);
  }
  return response(json, { error: 'Rota de agendamentos não encontrada.' }, 404);
}
