import { Env } from '../worker';

export interface SellerContext {
  sellerId: string;
  sellerHandle: string;
  sellerName: string;
  sellerType: string;
  memberId: string;
  memberRole: string;           // owner|manager|staff|delivery
  permissions: string[];
  userId: string;               // The authenticated user's ID.
}

export interface AuthPayload {
  userId: string;
  email?: string;
  role?: string;
  exp?: number;
  iat?: number;
}

const JWT_ALG = 'HS256';

async function verifyJWT(token: string, secret: string): Promise<AuthPayload | null> {
  try {
    const parts = token.split('.');
    if (parts.length !== 3) return null;

    const [headerB64, payloadB64, signatureB64] = parts;
    const data = `${headerB64}.${payloadB64}`;

    const key = await crypto.subtle.importKey(
      'raw',
      new TextEncoder().encode(secret),
      { name: 'HMAC', hash: 'SHA-256' },
      false,
      ['verify']
    );

    const signature = new Uint8Array(
      atob(signatureB64.replace(/-/g, '+').replace(/_/g, '/'))
        .split('')
        .map(c => c.charCodeAt(0))
    );

    const valid = await crypto.subtle.verify('HMAC', key, signature, new TextEncoder().encode(data));
    if (!valid) return null;

    const payloadJson = atob(payloadB64.replace(/-/g, '+').replace(/_/g, '/'));
    const payload = JSON.parse(payloadJson) as AuthPayload;

    // Check expiration
    if (payload.exp && payload.exp * 1000 < Date.now()) {
      return null;
    }

    return payload;
  } catch {
    return null;
  }
}

function getPermissionsForRole(role: string): string[] {
  const base = ['read:products', 'read:orders', 'read:catalog'];
  switch (role) {
    case 'owner':
      return [
        ...base,
        'write:products',
        'write:orders',
        'write:settings',
        'write:members',
        'read:payouts',
        'write:payouts',
        'read:analytics',
        'write:appointments',
        'manage:resources',
      ];
    case 'manager':
      return [...base, 'write:products', 'write:orders', 'read:payouts', 'write:appointments'];
    case 'staff':
      return [...base, 'write:orders', 'write:appointments'];
    case 'delivery':
      return [...base, 'write:orders:delivery', 'read:routes'];
    default:
      return base;
  }
}

export async function ensureSellerMiddleware(
  request: Request,
  env: Env
): Promise<{ sellerContext: SellerContext } | Response> {
  // 1. Extract token from Authorization header or cookie
  const authHeader = request.headers.get('Authorization');
  let token = authHeader?.startsWith('Bearer ') ? authHeader.slice(7) : null;

  // Fallback: check cookie (for web vendor panel)
  if (!token) {
    const cookieHeader = request.headers.get('Cookie');
    if (cookieHeader) {
      const match = cookieHeader.match(/vendor_session=([^;]+)/);
      if (match) token = match[1];
    }
  }

  if (!token) {
    return jsonError('Não autenticado', 401);
  }

  // 2. Verify JWT
  const payload = await verifyJWT(token, env.JWT_SECRET);
  if (!payload || !payload.userId) {
    return jsonError('Token inválido ou expirado', 401);
  }

  // 3. Find active seller membership for this user
  // Priority: owner > manager > staff > delivery (first active membership)
  const membership = await env.DB.prepare(`
    SELECT 
      sm.id as member_id,
      sm.seller_id,
      sm.role as member_role,
      s.handle,
      s.name as seller_name,
      s.type as seller_type,
      s.status as seller_status,
      s.commission_rate_bps
    FROM SellerMember sm
    JOIN Seller s ON s.id = sm.seller_id
    WHERE sm.user_id = ? 
      AND sm.invite_token IS NULL 
      AND s.status = 'active'
    ORDER BY 
      CASE sm.role 
        WHEN 'owner' THEN 1 
        WHEN 'manager' THEN 2 
        WHEN 'staff' THEN 3 
        WHEN 'delivery' THEN 4 
        ELSE 5 
      END,
      sm.created_at ASC
    LIMIT 1
  `).bind(payload.userId).first<{
    member_id: string;
    seller_id: string;
    member_role: string;
    handle: string;
    seller_name: string;
    seller_type: string;
    seller_status: string;
    commission_rate_bps: number;
  }>();

  if (!membership) {
    return jsonError('Usuário não é membro de nenhuma loja ativa', 403);
  }

  // 4. Build seller context with permissions
  const permissions = getPermissionsForRole(membership.member_role);

  return {
    sellerContext: {
      sellerId: membership.seller_id,
      sellerHandle: membership.handle,
      sellerName: membership.seller_name,
      sellerType: membership.seller_type,
      memberId: membership.member_id,
      memberRole: membership.member_role,
      permissions,
      userId: payload.userId,
    },
  };
}

export async function requireSellerPermission(
  sellerContext: SellerContext,
  permission: string
): Promise<Response | null> {
  if (!sellerContext.permissions.includes(permission)) {
    return jsonError(`Permissão necessária: ${permission}`, 403);
  }
  return null;
}

export async function getSellerContextFromRequest(
  request: Request,
  env: Env
): Promise<SellerContext | null> {
  const result = await ensureSellerMiddleware(request, env);
  if (result instanceof Response) return null;
  return result.sellerContext;
}

function jsonError(message: string, status: number): Response {
  return new Response(JSON.stringify({ error: message }), {
    status,
    headers: { 'Content-Type': 'application/json; charset=utf-8' },
  });
}