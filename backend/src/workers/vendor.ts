import { Env } from '../worker';
import { 
  ensureSellerMiddleware, 
  requireSellerPermission, 
  type SellerContext 
} from '../middleware/sellerAuth';

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8' },
  });
}

function jsonError(message: string, status: number): Response {
  return jsonResponse({ error: message }, status);
}

async function readJson(request: Request): Promise<Record<string, unknown>> {
  const input = await request.json();
  if (input == null || typeof input !== 'object' || Array.isArray(input)) {
    throw new Error('JSON_INVALID');
  }
  return input as Record<string, unknown>;
}

// ============================================================================
// VENDOR WORKER ENTRYPOINT
// ============================================================================

export default {
  async fetch(request: Request, env: Env, ctx: ExecutionContext): Promise<Response> {
    const url = new URL(request.url);
    const path = url.pathname
      .replace(/^\/api\/v1/, '')
      .replace(/^\/functions\/v1\/api/, '');

    // CORS preflight
    if (request.method === 'OPTIONS') {
      return new Response(null, {
        status: 204,
        headers: {
          'Access-Control-Allow-Origin': '*',
          'Access-Control-Allow-Methods': 'GET,POST,PATCH,DELETE,OPTIONS',
          'Access-Control-Allow-Headers': 'Content-Type,Authorization',
          'Access-Control-Max-Age': '86400',
        },
      });
    }

    // Auth middleware
    const authResult = await ensureSellerMiddleware(request, env);
    if (authResult instanceof Response) {
      return addCorsHeaders(authResult);
    }
    const { sellerContext } = authResult;

    // Route dispatch
    try {
      if (path.startsWith('/vendor/products')) {
        return addCorsHeaders(await handleVendorProducts(request, env, ctx, sellerContext, path));
      }
      if (path.startsWith('/vendor/orders')) {
        return addCorsHeaders(await handleVendorOrders(request, env, ctx, sellerContext, path));
      }
      if (path.startsWith('/vendor/payouts')) {
        return addCorsHeaders(await handleVendorPayouts(request, env, ctx, sellerContext, path));
      }
      if (path.startsWith('/vendor/settings')) {
        return addCorsHeaders(await handleVendorSettings(request, env, ctx, sellerContext, path));
      }
      if (path.startsWith('/vendor/members')) {
        return addCorsHeaders(await handleVendorMembers(request, env, ctx, sellerContext, path));
      }
      if (path.startsWith('/vendor/appointments')) {
        return addCorsHeaders(await handleVendorAppointments(request, env, ctx, sellerContext, path));
      }
      if (path.startsWith('/vendor/resources')) {
        return addCorsHeaders(await handleVendorResources(request, env, ctx, sellerContext, path));
      }
      if (path === '/vendor/me' && request.method === 'GET') {
        return addCorsHeaders(await handleVendorMe(request, env, sellerContext));
      }

      return addCorsHeaders(jsonError('Rota não encontrada', 404));
    } catch (error) {
      console.error('Vendor worker error:', error);
      return addCorsHeaders(jsonError('Erro interno do servidor', 500));
    }
  },
};

function addCorsHeaders(response: Response): Response {
  const headers = new Headers(response.headers);
  headers.set('Access-Control-Allow-Origin', '*');
  headers.set('Access-Control-Allow-Methods', 'GET,POST,PATCH,DELETE,OPTIONS');
  headers.set('Access-Control-Allow-Headers', 'Content-Type,Authorization');
  return new Response(response.body, {
    status: response.status,
    statusText: response.statusText,
    headers,
  });
}

// ============================================================================
// HANDLERS: /vendor/me
// ============================================================================

async function handleVendorMe(
  request: Request,
  env: Env,
  sellerContext: SellerContext
): Promise<Response> {
  // Return seller profile + member info
  const seller = await env.DB.prepare(`
    SELECT id, handle, name, legal_name, tax_id, type, status, 
           commission_rate_bps, settings_json, created_at, updated_at
    FROM Seller WHERE id = ?
  `).bind(sellerContext.sellerId).first();

  const member = await env.DB.prepare(`
    SELECT id, role, created_at FROM SellerMember WHERE id = ?
  `).bind(sellerContext.memberId).first();

  const payoutAccount = await env.DB.prepare(`
    SELECT id, stripe_account_id, status, onboarding_completed_at
    FROM PayoutAccount WHERE seller_id = ?
  `).bind(sellerContext.sellerId).first();

  return jsonResponse({
    seller: seller ? {
      ...seller,
      settings: seller.settings_json ? JSON.parse(seller.settings_json) : {},
    } : null,
    member,
    payoutAccount,
    permissions: sellerContext.permissions,
  });
}

// ============================================================================
// HANDLERS: /vendor/products
// ============================================================================

async function handleVendorProducts(
  request: Request,
  env: Env,
  ctx: ExecutionContext,
  sellerContext: SellerContext,
  path: string
): Promise<Response> {
  const url = new URL(request.url);
  const method = request.method;

  // Permission check
  if (['POST', 'PATCH', 'DELETE'].includes(method)) {
    const permCheck = await requireSellerPermission(sellerContext, 'write:products');
    if (permCheck) return permCheck;
  }

  // GET /vendor/products - List seller's products
  if (path === '/vendor/products' && method === 'GET') {
    const status = url.searchParams.get('status') || 'active';
    const categoryId = url.searchParams.get('categoryId');
    const limit = Math.min(parseInt(url.searchParams.get('limit') || '50'), 200);
    const offset = parseInt(url.searchParams.get('offset') || '0');

    let query = `
      SELECT 
        p.id, p.storeId, p.categoryId, p.name, p.slug, p.description,
        p.brand, p.manufacturer, p.condition, p.status, p.metadata,
        p.createdAt, p.updatedAt,
        c.name as categoryName, c.slug as categorySlug,
        scl.seller_sku, scl.status as linkStatus,
        o.id as offerId, o.priceCents, o.compareAtPriceCents, o.status as offerStatus,
        sol.commission_bps as sellerCommissionBps,
        COALESCE(SUM(i.quantity - i.reservedQuantity), 0) as availableQuantity
      FROM CatalogProduct p
      JOIN SellerCatalogProductLink scl ON scl.product_id = p.id AND scl.seller_id = ?
      LEFT JOIN CatalogCategory c ON c.id = p.categoryId
      LEFT JOIN CatalogOffer o ON o.productId = p.id AND o.storeId = p.storeId AND o.status = 'ACTIVE'
      LEFT JOIN SellerOfferLink sol ON sol.offer_id = o.id AND sol.seller_id = ?
      LEFT JOIN CatalogInventoryBalance i ON i.offerId = o.id
      WHERE scl.status = ?
    `;
    const params: (string | number)[] = [sellerContext.sellerId, sellerContext.sellerId, status];

    if (categoryId) {
      query += ' AND p.categoryId = ?';
      params.push(categoryId);
    }

    query += ' GROUP BY p.id ORDER BY p.updatedAt DESC LIMIT ? OFFSET ?';
    params.push(limit, offset);

    const rows = await env.DB.prepare(query).bind(...params).all();
    return jsonResponse({ items: rows.results, limit, offset });
  }

  // GET /vendor/products/:id - Single product detail
  const productMatch = path.match(/^\/vendor\/products\/([^/]+)$/);
  if (productMatch && method === 'GET') {
    const productId = decodeURIComponent(productMatch[1]);
    const row = await env.DB.prepare(`
      SELECT 
        p.*, c.name as categoryName, c.slug as categorySlug,
        scl.seller_sku, scl.status as linkStatus
      FROM CatalogProduct p
      JOIN SellerCatalogProductLink scl ON scl.product_id = p.id AND scl.seller_id = ?
      LEFT JOIN CatalogCategory c ON c.id = p.categoryId
      WHERE p.id = ?
    `).bind(sellerContext.sellerId, productId).first();

    if (!row) return jsonError('Produto não encontrado', 404);

    // Get variants and offers
    const variants = await env.DB.prepare(`
      SELECT v.*, 
        o.id as offerId, o.priceCents, o.compareAtPriceCents, o.status as offerStatus,
        sol.commission_bps as sellerCommissionBps,
        COALESCE(SUM(i.quantity - i.reservedQuantity), 0) as availableQuantity
      FROM CatalogProductVariant v
      LEFT JOIN CatalogOffer o ON o.variantId = v.id AND o.storeId = v.productId
      LEFT JOIN SellerOfferLink sol ON sol.offer_id = o.id AND sol.seller_id = ?
      LEFT JOIN CatalogInventoryBalance i ON i.offerId = o.id
      WHERE v.productId = ? AND v.active = 1
      GROUP BY v.id
    `).bind(sellerContext.sellerId, productId).all();

    return jsonResponse({ product: row, variants: variants.results });
  }

  // POST /vendor/products - Create product (link existing or create new)
  if (path === '/vendor/products' && method === 'POST') {
    const input = await readJson(request);
    
    // Validate required fields
    const required = ['categoryId', 'name', 'slug'];
    for (const field of required) {
      if (!input[field] || typeof input[field] !== 'string' || !input[field].trim()) {
        return jsonError(`Campo obrigatório: ${field}`, 400);
      }
    }

    // Check if product already exists (by slug in seller's store)
    const existing = await env.DB.prepare(`
      SELECT p.id FROM CatalogProduct p
      JOIN SellerCatalogProductLink scl ON scl.product_id = p.id AND scl.seller_id = ?
      WHERE p.slug = ? AND p.storeId = (
        SELECT storeId FROM SellerCatalogProductLink scl2
        JOIN CatalogProduct p2 ON p2.id = scl2.product_id
        WHERE scl2.seller_id = ? LIMIT 1
      )
    `).bind(sellerContext.sellerId, input.slug, sellerContext.sellerId).first();

    if (existing) {
      return jsonError('Já existe um produto com este slug na sua loja', 409);
    }

    // Get seller's default store (first store they manage)
    const sellerStore = await env.DB.prepare(`
      SELECT p.storeId FROM CatalogProduct p
      JOIN SellerCatalogProductLink scl ON scl.product_id = p.id AND scl.seller_id = ?
      LIMIT 1
    `).bind(sellerContext.sellerId).first<{ storeId: string }>();

    if (!sellerStore) {
      return jsonError('Seller não possui loja associada. Crie uma loja primeiro.', 400);
    }

    const productId = crypto.randomUUID();
    const now = new Date().toISOString();

    await env.DB.batch([
      env.DB.prepare(`
        INSERT INTO CatalogProduct (id, storeId, categoryId, name, slug, description, brand, manufacturer, condition, status, metadata, createdAt, updatedAt)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
      `).bind(
        productId, sellerStore.storeId, input.categoryId, input.name, input.slug,
        input.description || null, input.brand || null, input.manufacturer || null,
        input.condition || 'NEW', input.status || 'DRAFT',
        input.metadata ? JSON.stringify(input.metadata) : null,
        now, now
      ),
      env.DB.prepare(`
        INSERT INTO SellerCatalogProductLink (seller_id, product_id, status, seller_sku, created_at)
        VALUES (?, ?, ?, ?, ?)
      `).bind(sellerContext.sellerId, productId, 'active', input.seller_sku || null, now),
    ]);

    return jsonResponse({ id: productId, status: input.status || 'DRAFT' }, 201);
  }

  // PATCH /vendor/products/:id - Update product
  if (productMatch && method === 'PATCH') {
    const productId = decodeURIComponent(productMatch[1]);
    const input = await readJson(request);

    const link = await env.DB.prepare(`
      SELECT 1 FROM SellerCatalogProductLink WHERE seller_id = ? AND product_id = ?
    `).bind(sellerContext.sellerId, productId).first();

    if (!link) return jsonError('Produto não encontrado', 404);

    const allowedFields = ['name', 'description', 'brand', 'manufacturer', 'condition', 'status', 'metadata', 'categoryId'];
    const updates: string[] = [];
    const params: (string | number)[] = [];

    for (const field of allowedFields) {
      if (input[field] !== undefined) {
        updates.push(`"${field}" = ?`);
        params.push(field === 'metadata' ? JSON.stringify(input[field]) : input[field]);
      }
    }

    if (updates.length === 0) return jsonError('Nenhum campo para atualizar', 400);

    updates.push('"updatedAt" = ?');
    params.push(new Date().toISOString());
    params.push(productId);

    await env.DB.prepare(`UPDATE CatalogProduct SET ${updates.join(', ')} WHERE id = ?`).bind(...params).run();

    return jsonResponse({ id: productId, updated: true });
  }

  // DELETE /vendor/products/:id - Archive product (soft delete)
  if (productMatch && method === 'DELETE') {
    const productId = decodeURIComponent(productMatch[1]);
    
    await env.DB.prepare(`
      UPDATE SellerCatalogProductLink SET status = 'archived', updated_at = ?
      WHERE seller_id = ? AND product_id = ?
    `).bind(new Date().toISOString(), sellerContext.sellerId, productId).run();

    return jsonResponse({ id: productId, archived: true });
  }

  return jsonError('Método não permitido', 405);
}

// ============================================================================
// HANDLERS: /vendor/orders
// ============================================================================

async function handleVendorOrders(
  request: Request,
  env: Env,
  ctx: ExecutionContext,
  sellerContext: SellerContext,
  path: string
): Promise<Response> {
  const url = new URL(request.url);
  const method = request.method;

  // GET /vendor/orders - List orders for this seller
  if (path === '/vendor/orders' && method === 'GET') {
    const status = url.searchParams.get('status');
    const limit = Math.min(parseInt(url.searchParams.get('limit') || '50'), 200);
    const offset = parseInt(url.searchParams.get('offset') || '0');
    const fromDate = url.searchParams.get('from');
    const toDate = url.searchParams.get('to');

    let query = `
      SELECT 
        og.id as orderGroupId, og.user_id, og.status as groupStatus, og.total_cents, og.created_at as groupCreatedAt, og.paid_at,
        ogs.order_id, ogs.subtotal_cents, ogs.commission_cents, ogs.platform_fee_cents,
        ogs.delivery_fee_cents, ogs.seller_net_cents, ogs.payout_status, ogs.payout_id,
        co.id as catalogOrderId, co.status as orderStatus, co.notes,
        u.name as customerName, u.email as customerEmail, u.phone as customerPhone
      FROM OrderGroupSeller ogs
      JOIN OrderGroup og ON og.id = ogs.order_group_id
      LEFT JOIN CatalogOrder co ON co.id = ogs.order_id
      LEFT JOIN User u ON u.id = og.user_id
      WHERE ogs.seller_id = ?
    `;
    const params: (string | number)[] = [sellerContext.sellerId];

    if (status) {
      query += ' AND og.status = ?';
      params.push(status);
    }
    if (fromDate) {
      query += ' AND og.created_at >= ?';
      params.push(fromDate);
    }
    if (toDate) {
      query += ' AND og.created_at <= ?';
      params.push(toDate);
    }

    query += ' ORDER BY og.created_at DESC LIMIT ? OFFSET ?';
    params.push(limit, offset);

    const rows = await env.DB.prepare(query).bind(...params).all();
    return jsonResponse({ items: rows.results, limit, offset });
  }

  // GET /vendor/orders/:orderGroupId - Order detail with items
  const orderMatch = path.match(/^\/vendor\/orders\/([^/]+)$/);
  if (orderMatch && method === 'GET') {
    const orderGroupId = decodeURIComponent(orderMatch[1]);

    const group = await env.DB.prepare(`
      SELECT 
        og.*, ogs.*, co.notes as orderNotes,
        u.name as customerName, u.email as customerEmail, u.phone as customerPhone
      FROM OrderGroupSeller ogs
      JOIN OrderGroup og ON og.id = ogs.order_group_id
      LEFT JOIN CatalogOrder co ON co.id = ogs.order_id
      LEFT JOIN User u ON u.id = og.user_id
      WHERE ogs.seller_id = ? AND ogs.order_group_id = ?
    `).bind(sellerContext.sellerId, orderGroupId).first();

    if (!group) return jsonError('Pedido não encontrado', 404);

    const items = await env.DB.prepare(`
      SELECT coi.*, p.name as productName, v.name as variantName
      FROM CatalogOrderItem coi
      JOIN CatalogOffer o ON o.id = coi.offerId
      JOIN CatalogProduct p ON p.id = o.productId
      LEFT JOIN CatalogProductVariant v ON v.id = coi.variantId
      WHERE coi.orderId = ?
    `).bind(group.order_id).all();

    return jsonResponse({ order: group, items: items.results });
  }

  // PATCH /vendor/orders/:orderGroupId - Update order status (fulfillment)
  if (orderMatch && method === 'PATCH') {
    const permCheck = await requireSellerPermission(sellerContext, 'write:orders');
    if (permCheck) return permCheck;

    const orderGroupId = decodeURIComponent(orderMatch[1]);
    const input = await readJson(request);

    const validStatuses = ['CONFIRMED', 'PREPARING', 'READY_FOR_PICKUP', 'OUT_FOR_DELIVERY', 'DELIVERED', 'CANCELLED'];
    if (input.status && !validStatuses.includes(input.status)) {
      return jsonError('Status inválido', 400);
    }

    const group = await env.DB.prepare(`
      SELECT ogs.order_id FROM OrderGroupSeller ogs
      WHERE ogs.seller_id = ? AND ogs.order_group_id = ?
    `).bind(sellerContext.sellerId, orderGroupId).first<{ order_id: string }>();

    if (!group) return jsonError('Pedido não encontrado', 404);

    const updates: string[] = ['"updatedAt" = ?'];
    const params: (string | number)[] = [new Date().toISOString()];

    if (input.status) {
      updates.push('"status" = ?');
      params.push(input.status);
      if (input.status === 'DELIVERED') {
        updates.push('"completedAt" = ?');
        params.push(new Date().toISOString());
      }
    }
    if (input.notes !== undefined) {
      updates.push('"notes" = ?');
      params.push(input.notes);
    }

    params.push(group.order_id);
    await env.DB.prepare(`UPDATE CatalogOrder SET ${updates.join(', ')} WHERE id = ?`).bind(...params).run();

    // If delivered, trigger payout creation (async)
    if (input.status === 'DELIVERED') {
      ctx.waitUntil(createPayoutForOrder(env, sellerContext.sellerId, orderGroupId));
    }

    return jsonResponse({ orderGroupId, updated: true });
  }

  return jsonError('Método não permitido', 405);
}

// ============================================================================
// HANDLERS: /vendor/payouts
// ============================================================================

async function handleVendorPayouts(
  request: Request,
  env: Env,
  ctx: ExecutionContext,
  sellerContext: SellerContext,
  path: string
): Promise<Response> {
  const url = new URL(request.url);
  const method = request.method;

  // Permission check
  const permCheck = await requireSellerPermission(sellerContext, 'read:payouts');
  if (permCheck) return permCheck;

  // GET /vendor/payouts - List payouts
  if (path === '/vendor/payouts' && method === 'GET') {
    const status = url.searchParams.get('status');
    const limit = Math.min(parseInt(url.searchParams.get('limit') || '50'), 200);
    const offset = parseInt(url.searchParams.get('offset') || '0');

    let query = 'SELECT * FROM Payout WHERE seller_id = ?';
    const params: (string | number)[] = [sellerContext.sellerId];

    if (status) {
      query += ' AND status = ?';
      params.push(status);
    }

    query += ' ORDER BY created_at DESC LIMIT ? OFFSET ?';
    params.push(limit, offset);

    const rows = await env.DB.prepare(query).bind(...params).all();
    return jsonResponse({ items: rows.results, limit, offset });
  }

  // GET /vendor/payouts/account - Get Stripe Connect account status
  if (path === '/vendor/payouts/account' && method === 'GET') {
    const account = await env.DB.prepare(`
      SELECT id, stripe_account_id, status, onboarding_completed_at, capabilities_json
      FROM PayoutAccount WHERE seller_id = ?
    `).bind(sellerContext.sellerId).first();

    return jsonResponse({ account });
  }

  // POST /vendor/payouts/account/onboard - Create Stripe Connect onboarding link
  if (path === '/vendor/payouts/account/onboard' && method === 'POST') {
    const permCheck2 = await requireSellerPermission(sellerContext, 'write:payouts');
    if (permCheck2) return permCheck2;

    // This would call Stripe API to create account link
    // For now, return the structure
    return jsonResponse({
      onboardingUrl: `https://connect.stripe.com/setup/s/${sellerContext.sellerId}`, // placeholder
      message: 'Complete o onboarding no Stripe Connect para receber pagamentos',
    });
  }

  return jsonError('Método não permitido', 405);
}

// ============================================================================
// HANDLERS: /vendor/settings
// ============================================================================

async function handleVendorSettings(
  request: Request,
  env: Env,
  ctx: ExecutionContext,
  sellerContext: SellerContext,
  path: string
): Promise<Response> {
  const method = request.method;
  const permCheck = await requireSellerPermission(sellerContext, 'write:settings');
  if (permCheck) return permCheck;

  // GET /vendor/settings
  if (path === '/vendor/settings' && method === 'GET') {
    const seller = await env.DB.prepare(`
      SELECT id, handle, name, legal_name, tax_id, type, commission_rate_bps, settings_json
      FROM Seller WHERE id = ?
    `).bind(sellerContext.sellerId).first();

    return jsonResponse({
      seller: seller ? {
        ...seller,
        settings: seller.settings_json ? JSON.parse(seller.settings_json) : {},
      } : null,
    });
  }

  // PATCH /vendor/settings
  if (path === '/vendor/settings' && method === 'PATCH') {
    const input = await readJson(request);
    const allowedFields = ['name', 'legal_name', 'tax_id', 'commission_rate_bps', 'settings'];
    const updates: string[] = [];
    const params: (string | number)[] = [];

    for (const field of allowedFields) {
      if (input[field] !== undefined) {
        const dbField = field === 'settings' ? 'settings_json' : field;
        updates.push(`"${dbField}" = ?`);
        params.push(field === 'settings' ? JSON.stringify(input[field]) : input[field]);
      }
    }

    if (updates.length === 0) return jsonError('Nenhum campo para atualizar', 400);

    updates.push('"updated_at" = ?');
    params.push(new Date().toISOString());
    params.push(sellerContext.sellerId);

    await env.DB.prepare(`UPDATE Seller SET ${updates.join(', ')} WHERE id = ?`).bind(...params).run();

    return jsonResponse({ updated: true });
  }

  return jsonError('Método não permitido', 405);
}

// ============================================================================
// HANDLERS: /vendor/members
// ============================================================================

async function handleVendorMembers(
  request: Request,
  env: Env,
  ctx: ExecutionContext,
  sellerContext: SellerContext,
  path: string
): Promise<Response> {
  const url = new URL(request.url);
  const method = request.method;
  const permCheck = await requireSellerPermission(sellerContext, 'write:members');
  if (permCheck) return permCheck;

  // GET /vendor/members
  if (path === '/vendor/members' && method === 'GET') {
    const rows = await env.DB.prepare(`
      SELECT sm.id, sm.user_id, sm.role, sm.created_at,
             u.name, u.email, u.phone, u.avatarUrl
      FROM SellerMember sm
      LEFT JOIN User u ON u.id = sm.user_id
      WHERE sm.seller_id = ?
      ORDER BY sm.created_at ASC
    `).bind(sellerContext.sellerId).all();

    return jsonResponse({ members: rows.results });
  }

  // POST /vendor/members/invite - Invite new member
  if (path === '/vendor/members/invite' && method === 'POST') {
    const input = await readJson(request);
    const { email, role } = input;

    if (!email || !role || !['manager', 'staff', 'delivery'].includes(role)) {
      return jsonError('Email e role (manager|staff|delivery) são obrigatórios', 400);
    }

    // Find or create user by email
    let user = await env.DB.prepare('SELECT id FROM User WHERE email = ?').bind(email).first<{ id: string }>();

    if (!user) {
      // Create user placeholder (they'll complete onboarding via invite link)
      const userId = crypto.randomUUID();
      await env.DB.prepare(`
        INSERT INTO User (id, email, name, role, active, createdAt, updatedAt)
        VALUES (?, ?, ?, 'CLIENT', 0, ?, ?)
      `).bind(userId, email, email.split('@')[0], new Date().toISOString(), new Date().toISOString()).run();
      user = { id: userId };
    }

    // Check if already member
    const existing = await env.DB.prepare(`
      SELECT 1 FROM SellerMember WHERE seller_id = ? AND user_id = ?
    `).bind(sellerContext.sellerId, user.id).first();

    if (existing) return jsonError('Usuário já é membro desta loja', 409);

    // Create invite token (JWT with seller_id, user_id, role, exp)
    const inviteToken = await createInviteToken(env, {
      sellerId: sellerContext.sellerId,
      userId: user.id,
      role,
      exp: Math.floor(Date.now() / 1000) + 7 * 24 * 60 * 60, // 7 days
    });

    const inviteExpiresAt = new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString();

    await env.DB.prepare(`
      INSERT INTO SellerMember (id, seller_id, user_id, role, invite_token, invite_expires_at, created_at)
      VALUES (?, ?, ?, ?, ?, ?, ?)
    `).bind(crypto.randomUUID(), sellerContext.sellerId, user.id, role, inviteToken, inviteExpiresAt, new Date().toISOString()).run();

    // TODO: Send email with invite link: /vendor/onboard?token=${inviteToken}

    return jsonResponse({ invited: true, userId: user.id, inviteToken });
  }

  // DELETE /vendor/members/:memberId - Remove member
  const memberMatch = path.match(/^\/vendor\/members\/([^/]+)$/);
  if (memberMatch && method === 'DELETE') {
    const memberId = decodeURIComponent(memberMatch[1]);

    // Prevent removing owner
    const member = await env.DB.prepare(`
      SELECT role FROM SellerMember WHERE id = ? AND seller_id = ?
    `).bind(memberId, sellerContext.sellerId).first<{ role: string }>();

    if (!member) return jsonError('Membro não encontrado', 404);
    if (member.role === 'owner') return jsonError('Não é possível remover o proprietário', 400);

    await env.DB.prepare('DELETE FROM SellerMember WHERE id = ?').bind(memberId).run();
    return jsonResponse({ removed: true });
  }

  return jsonError('Método não permitido', 405);
}

// ============================================================================
// HANDLERS: /vendor/appointments
// ============================================================================

async function handleVendorAppointments(
  request: Request,
  env: Env,
  ctx: ExecutionContext,
  sellerContext: SellerContext,
  path: string
): Promise<Response> {
  const url = new URL(request.url);
  const method = request.method;

  // Permission check
  if (['POST', 'PATCH', 'DELETE'].includes(method)) {
    const permCheck = await requireSellerPermission(sellerContext, 'write:appointments');
    if (permCheck) return permCheck;
  }

  // GET /vendor/appointments
  if (path === '/vendor/appointments' && method === 'GET') {
    const status = url.searchParams.get('status');
    const fromDate = url.searchParams.get('from');
    const toDate = url.searchParams.get('to');
    const limit = Math.min(parseInt(url.searchParams.get('limit') || '50'), 200);
    const offset = parseInt(url.searchParams.get('offset') || '0');

    let query = `
      SELECT a.*, ar.name as resourceName, ar.type as resourceType,
             u.name as clientName, u.phone as clientPhone, u.email as clientEmail,
             o.name as serviceName
      FROM Appointment a
      JOIN AppointmentResource ar ON ar.id = a.resource_id
      LEFT JOIN User u ON u.id = a.user_id
      LEFT JOIN CatalogOffer o ON o.id = a.service_offer_id
      WHERE a.seller_id = ?
    `;
    const params: (string | number)[] = [sellerContext.sellerId];

    if (status) {
      query += ' AND a.status = ?';
      params.push(status);
    }
    if (fromDate) {
      query += ' AND a.created_at >= ?';
      params.push(fromDate);
    }
    if (toDate) {
      query += ' AND a.created_at <= ?';
      params.push(toDate);
    }

    query += ' ORDER BY a.created_at DESC LIMIT ? OFFSET ?';
    params.push(limit, offset);

    const rows = await env.DB.prepare(query).bind(...params).all();
    return jsonResponse({ items: rows.results, limit, offset });
  }

  // PATCH /vendor/appointments/:id - Update status
  const apptMatch = path.match(/^\/vendor\/appointments\/([^/]+)$/);
  if (apptMatch && method === 'PATCH') {
    const appointmentId = decodeURIComponent(apptMatch[1]);
    const input = await readJson(request);

    const validStatuses = ['confirmed', 'cancelled', 'completed', 'no_show'];
    if (input.status && !validStatuses.includes(input.status)) {
      return jsonError('Status inválido', 400);
    }

    const updates: string[] = ['"updated_at" = ?'];
    const params: (string | number)[] = [new Date().toISOString()];

    if (input.status) {
      updates.push('"status" = ?');
      params.push(input.status);
      if (input.status === 'cancelled') {
        updates.push('"cancelled_at" = ?');
        params.push(new Date().toISOString());
      }
      if (input.status === 'completed') {
        updates.push('"completed_at" = ?');
        params.push(new Date().toISOString());
      }
    }
    if (input.notes !== undefined) {
      updates.push('"notes" = ?');
      params.push(input.notes);
    }

    params.push(appointmentId);
    await env.DB.prepare(`UPDATE Appointment SET ${updates.join(', ')} WHERE id = ? AND seller_id = ?`)
      .bind(...params, sellerContext.sellerId).run();

    return jsonResponse({ updated: true });
  }

  return jsonError('Método não permitido', 405);
}

// ============================================================================
// HANDLERS: /vendor/resources
// ============================================================================

async function handleVendorResources(
  request: Request,
  env: Env,
  ctx: ExecutionContext,
  sellerContext: SellerContext,
  path: string
): Promise<Response> {
  const url = new URL(request.url);
  const method = request.method;

  if (['POST', 'PATCH', 'DELETE'].includes(method)) {
    const permCheck = await requireSellerPermission(sellerContext, 'manage:resources');
    if (permCheck) return permCheck;
  }

  // GET /vendor/resources
  if (path === '/vendor/resources' && method === 'GET') {
    const rows = await env.DB.prepare(`
      SELECT * FROM AppointmentResource WHERE seller_id = ? ORDER BY created_at DESC
    `).bind(sellerContext.sellerId).all();
    return jsonResponse({ resources: rows.results });
  }

  // POST /vendor/resources
  if (path === '/vendor/resources' && method === 'POST') {
    const input = await readJson(request);
    const required = ['name', 'type'];
    for (const field of required) {
      if (!input[field]) return jsonError(`Campo obrigatório: ${field}`, 400);
    }

    const resourceId = crypto.randomUUID();
    const now = new Date().toISOString();

    await env.DB.prepare(`
      INSERT INTO AppointmentResource (id, seller_id, name, description, type, capacity, buffer_minutes, advance_booking_days, min_lead_time_minutes, timezone, active, created_at, updated_at)
      VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, 1, ?, ?)
    `).bind(
      resourceId, sellerContext.sellerId, input.name, input.description || null,
      input.type, input.capacity || 1, input.buffer_minutes || 0,
      input.advance_booking_days || 60, input.min_lead_time_minutes || 30,
      input.timezone || 'America/Sao_Paulo', now, now
    ).run();

    return jsonResponse({ id: resourceId }, 201);
  }

  // PATCH /vendor/resources/:id
  const resMatch = path.match(/^\/vendor\/resources\/([^/]+)$/);
  if (resMatch && method === 'PATCH') {
    const resourceId = decodeURIComponent(resMatch[1]);
    const input = await readJson(request);

    const allowed = ['name', 'description', 'capacity', 'buffer_minutes', 'advance_booking_days', 'min_lead_time_minutes', 'timezone', 'active'];
    const updates: string[] = [];
    const params: (string | number)[] = [];

    for (const field of allowed) {
      if (input[field] !== undefined) {
        updates.push(`"${field}" = ?`);
        params.push(input[field]);
      }
    }

    if (updates.length === 0) return jsonError('Nenhum campo para atualizar', 400);

    updates.push('"updated_at" = ?');
    params.push(new Date().toISOString());
    params.push(resourceId);

    await env.DB.prepare(`UPDATE AppointmentResource SET ${updates.join(', ')} WHERE id = ? AND seller_id = ?`)
      .bind(...params, sellerContext.sellerId).run();

    return jsonResponse({ updated: true });
  }

  // DELETE /vendor/resources/:id
  if (resMatch && method === 'DELETE') {
    const resourceId = decodeURIComponent(resMatch[1]);
    await env.DB.prepare('DELETE FROM AppointmentResource WHERE id = ? AND seller_id = ?')
      .bind(resourceId, sellerContext.sellerId).run();
    return jsonResponse({ deleted: true });
  }

  return jsonError('Método não permitido', 405);
}

// ============================================================================
// HELPERS
// ============================================================================

async function createInviteToken(env: Env, payload: Record<string, unknown>): Promise<string> {
  const header = { alg: 'HS256', typ: 'JWT' };
  const headerB64 = btoa(JSON.stringify(header)).replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_');
  const payloadB64 = btoa(JSON.stringify(payload)).replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_');
  const data = `${headerB64}.${payloadB64}`;

  const key = await crypto.subtle.importKey(
    'raw',
    new TextEncoder().encode(env.JWT_SECRET),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign']
  );
  const signature = await crypto.subtle.sign('HMAC', key, new TextEncoder().encode(data));
  const signatureB64 = btoa(String.fromCharCode(...new Uint8Array(signature)))
    .replace(/=/g, '').replace(/\+/g, '-').replace(/\//g, '_');

  return `${data}.${signatureB64}`;
}

async function createPayoutForOrder(env: Env, sellerId: string, orderGroupId: string): Promise<void> {
  try {
    const ogs = await env.DB.prepare(`
      SELECT ogs.*, pa.stripe_account_id
      FROM OrderGroupSeller ogs
      JOIN PayoutAccount pa ON pa.seller_id = ogs.seller_id
      WHERE ogs.seller_id = ? AND ogs.order_group_id = ?
    `).bind(sellerId, orderGroupId).first<{
      seller_net_cents: number;
      order_id: string;
      stripe_account_id: string;
    }>();

    if (!ogs || !ogs.stripe_account_id) return;

    // Create payout record
    const payoutId = crypto.randomUUID();
    await env.DB.prepare(`
      INSERT INTO Payout (id, seller_id, order_group_seller_id, amount_cents, status, created_at)
      VALUES (?, ?, ?, ?, 'pending', ?)
    `).bind(payoutId, sellerId, `${orderGroupId}:${sellerId}`, ogs.seller_net_cents, new Date().toISOString()).run();

    // TODO: Call Stripe Transfer API to move funds to connected account
    // For now, just mark as processing
    await env.DB.prepare('UPDATE Payout SET status = ? WHERE id = ?').bind('processing', payoutId).run();
  } catch (error) {
    console.error('Failed to create payout:', error);
  }
}