import { Router } from 'express';
import { z } from 'zod';
import { asyncHandler } from '../lib/asyncHandler';
import { prisma } from '../lib/prisma';
import { haversineKm } from '../lib/geo';

const router = Router();

const queryString = z.string().trim().min(1).max(120).optional();
const coordinatesSchema = z.object({
  lat: z.coerce.number().finite().min(-90).max(90).optional(),
  lng: z.coerce.number().finite().min(-180).max(180).optional(),
  radiusKm: z.coerce.number().finite().min(0.1).max(100).optional().default(30),
  q: queryString,
  type: queryString,
  limit: z.coerce.number().int().min(1).max(50).optional().default(20),
});

function parseDateInput(value?: string): Date | null {
  if (!value) return null;
  const parsed = new Date(`${value}T00:00:00Z`);
  return Number.isNaN(parsed.getTime()) ? null : parsed;
}

function serializeLocation(store: {
  place: {
    lat: number;
    lng: number;
    address: string;
    neighborhood: string | null;
    city: string;
    state: string;
    phone: string | null;
    whatsapp: string | null;
    website: string | null;
    instagram: string | null;
    facebook: string | null;
  };
}) {
  return {
    lat: store.place.lat,
    lng: store.place.lng,
    address: store.place.address,
    neighborhood: store.place.neighborhood,
    city: store.place.city,
    state: store.place.state,
    phone: store.place.phone,
    whatsapp: store.place.whatsapp,
    website: store.place.website,
    instagram: store.place.instagram,
    facebook: store.place.facebook,
  };
}

function serializeStore(store: any, coords?: { lat: number; lng: number } | null) {
  const location = serializeLocation(store);
  const base = {
    id: store.id,
    slug: store.slug,
    type: store.type,
    status: store.status,
    name: store.name,
    description: store.description,
    heroImage: store.heroImage,
    coverImage: store.coverImage,
    deliveryEnabled: store.deliveryEnabled,
    pickupEnabled: store.pickupEnabled,
    bookingEnabled: store.bookingEnabled,
    whatsapp: store.whatsapp,
    location,
    categories: (store.categories ?? []).map((category: any) => ({
      id: category.id,
      name: category.name,
      slug: category.slug,
      order: category.order,
      active: category.active,
    })),
  };

  if (!coords) return base;

  const distanceKm = haversineKm(coords, { lat: location.lat, lng: location.lng });
  return {
    ...base,
    distanceKm: Number((distanceKm * 1000 / 1000).toFixed(3)),
  };
}

function serializeProduct(product: any) {
  return {
    id: product.id,
    name: product.name,
    description: product.description,
    priceCents: product.priceCents,
    imageUrl: product.imageUrl,
    featured: product.featured,
    active: product.active,
    categoryId: product.categoryId,
    category: product.category ? product.category.name : null,
  };
}

function serializeService(service: any) {
  return {
    id: service.id,
    name: service.name,
    description: service.description,
    priceCents: service.priceCents,
    durationMinutes: service.durationMinutes,
    active: service.active,
    professionalId: service.professionalId,
    professional: service.professional ? {
      id: service.professional.id,
      name: service.professional.name,
      role: service.professional.role,
      photoUrl: service.professional.photoUrl,
    } : null,
  };
}

function serializeAvailability(slot: any) {
  return {
    id: slot.id,
    date: slot.date.toISOString(),
    startTime: slot.startTime,
    endTime: slot.endTime,
    status: slot.status,
    professionalId: slot.professionalId,
    serviceId: slot.serviceId,
    professional: slot.professional ? {
      id: slot.professional.id,
      name: slot.professional.name,
      role: slot.professional.role,
    } : null,
    service: slot.service ? {
      id: slot.service.id,
      name: slot.service.name,
      priceCents: slot.service.priceCents,
    } : null,
  };
}

router.get('/search', asyncHandler(async (req, res) => {
  const parsed = coordinatesSchema.safeParse(req.query);
  if (!parsed.success) {
    res.status(400).json({ error: 'Parâmetros inválidos para busca de lojas', details: parsed.error.flatten() });
    return;
  }

  const { lat, lng, radiusKm, q, type, limit } = parsed.data;
  const where: any = {
    status: 'active',
    ...(type ? { type } : {}),
    ...(q ? {
      OR: [
        { name: { contains: q, mode: 'insensitive' } },
        { description: { contains: q, mode: 'insensitive' } },
        { slug: { contains: q, mode: 'insensitive' } },
        { categories: { some: { name: { contains: q, mode: 'insensitive' } } } },
      ],
    } : {}),
  };

  const stores = await prisma.store.findMany({
    where,
    include: {
      place: true,
      categories: { where: { active: true }, orderBy: { order: 'asc' } },
    },
    take: limit,
    orderBy: [{ createdAt: 'desc' }],
  });

  const rows = stores.map((store) => serializeStore(store, lat != null && lng != null ? { lat, lng } : null));
  const filtered = lat != null && lng != null
    ? rows.filter((store) => (store as any).distanceKm <= radiusKm)
    : rows;

  res.json(filtered.sort((a: any, b: any) => (a.distanceKm ?? 0) - (b.distanceKm ?? 0)));
}));

router.get('/:slug', asyncHandler(async (req, res) => {
  const slug = String(req.params.slug ?? '').trim();
  if (!slug) {
    res.status(400).json({ error: 'Identificador da loja obrigatório' });
    return;
  }

  const store = await prisma.store.findFirst({
    where: {
      status: 'active',
      OR: [{ slug }, { id: slug }],
    },
    include: {
      place: true,
      categories: { where: { active: true }, orderBy: { order: 'asc' } },
      products: {
        where: { active: true },
        include: { category: true },
        orderBy: [{ featured: 'desc' }, { name: 'asc' }],
      },
      services: {
        where: { active: true },
        include: { professional: true },
        orderBy: [{ name: 'asc' }],
      },
      professionals: { where: { active: true }, orderBy: [{ name: 'asc' }] },
      availability: {
        orderBy: [{ date: 'asc' }, { startTime: 'asc' }],
        include: { professional: true, service: true },
        take: 60,
      },
    },
  });

  if (!store) {
    res.status(404).json({ error: 'Loja não encontrada' });
    return;
  }

  res.json({
    ...serializeStore(store),
    products: store.products.map(serializeProduct),
    services: store.services.map(serializeService),
    professionals: store.professionals.map((professional: any) => ({
      id: professional.id,
      name: professional.name,
      role: professional.role,
      bio: professional.bio,
      photoUrl: professional.photoUrl,
      active: professional.active,
    })),
    availability: store.availability.map(serializeAvailability),
  });
}));

router.get('/:slug/catalog', asyncHandler(async (req, res) => {
  const slug = String(req.params.slug ?? '').trim();
  const category = typeof req.query.category === 'string' ? req.query.category.trim() : undefined;

  const store = await prisma.store.findFirst({
    where: {
      status: 'active',
      OR: [{ slug }, { id: slug }],
    },
    include: {
      categories: { where: { active: true }, orderBy: { order: 'asc' } },
      products: {
        where: { active: true, ...(category ? { category: { slug: category } } : {}) },
        include: { category: true },
        orderBy: [{ featured: 'desc' }, { name: 'asc' }],
      },
      services: {
        where: { active: true, ...(category ? { name: { contains: category, mode: 'insensitive' } } : {}) },
        include: { professional: true },
        orderBy: [{ name: 'asc' }],
      },
    },
  });

  if (!store) {
    res.status(404).json({ error: 'Loja não encontrada' });
    return;
  }

  res.json({
    storeId: store.id,
    slug: store.slug,
    name: store.name,
    type: store.type,
    categories: store.categories.map((categoryMap: any) => ({
      id: categoryMap.id,
      name: categoryMap.name,
      slug: categoryMap.slug,
      order: categoryMap.order,
    })),
    products: store.products.map(serializeProduct),
    services: store.services.map(serializeService),
  });
}));

router.get('/:slug/availability', asyncHandler(async (req, res) => {
  const slug = String(req.params.slug ?? '').trim();
  const requestedDate = parseDateInput(typeof req.query.date === 'string' ? req.query.date : undefined) ?? new Date();
  const start = new Date(requestedDate);
  start.setUTCHours(0, 0, 0, 0);
  const end = new Date(requestedDate);
  end.setUTCHours(23, 59, 59, 999);

  const store = await prisma.store.findFirst({
    where: { status: 'active', OR: [{ slug }, { id: slug }] },
    select: { id: true },
  });

  if (!store) {
    res.status(404).json({ error: 'Loja não encontrada' });
    return;
  }

  const slots = await prisma.storeAvailabilitySlot.findMany({
    where: {
      storeId: store.id,
      date: { gte: start, lte: end },
      status: 'AVAILABLE',
    },
    include: { professional: true, service: true },
    orderBy: [{ date: 'asc' }, { startTime: 'asc' }],
  });

  res.json({
    storeId: store.id,
    date: requestedDate.toISOString(),
    slots: slots.map(serializeAvailability),
  });
}));

export default router;
