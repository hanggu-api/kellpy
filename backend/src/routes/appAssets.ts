import type { D1Database, R2Bucket } from '@cloudflare/workers-types';

export interface AppAssetRecord {
  key: string;
  objectKey: string;
  contentType: string;
  sizeBytes: number;
  updatedAt: string;
}

function generatePublicUrl(bucket: R2Bucket, objectKey: string): string {
  return `https://${bucket.name}.r2.cloudflarestorage.com/${objectKey}`;
}

export async function handleAppAssetRequest(
  request: Request,
  env: { DB: D1Database; ASSETS_BUCKET: R2Bucket }
): Promise<Response> {
  const url = new URL(request.url);
  const pathParts = url.pathname.split('/').filter(Boolean);
  
  // Expected: /api/v1/app-assets/:key or /api/v1/app-assets or /api/v1/app-assets/sync
  const assetKey = pathParts.length > 3 ? pathParts[3] : null;
  
  try {
    // GET /api/v1/app-assets/:key - Get single asset (returns JSON with public URL)
    if (request.method === 'GET' && assetKey && assetKey !== 'sync') {
      const fullKey = assetKey.startsWith('icons/') ? assetKey : `icons/${assetKey}`;
      
      const asset = await env.DB.prepare(
        'SELECT * FROM AppAsset WHERE key = ?'
      ).bind(fullKey).first<AppAssetRecord>();

      if (!asset) {
        return new Response(JSON.stringify({ error: 'Asset not found' }), {
          status: 404,
          headers: { 'Content-Type': 'application/json' },
        });
      }

      const publicUrl = generatePublicUrl(env.ASSETS_BUCKET, asset.objectKey);

      return new Response(JSON.stringify({
        key: asset.key,
        url: publicUrl,
        contentType: asset.contentType,
        sizeBytes: asset.sizeBytes,
        updatedAt: asset.updatedAt,
      }), {
        status: 200,
        headers: { 
          'Content-Type': 'application/json',
          'Cache-Control': 'public, max-age=300',
        },
      });
    }

    // GET /api/v1/app-assets - List all assets
    if (request.method === 'GET' && (!assetKey || assetKey === '')) {
      const prefix = url.searchParams.get('prefix') || 'icons/';
      
      const { results } = await env.DB.prepare(
        'SELECT * FROM AppAsset WHERE key LIKE ? ORDER BY key ASC'
      ).bind(`${prefix}%`).all<AppAssetRecord>();

      return new Response(JSON.stringify({
        assets: results.map(a => ({
          key: a.key,
          url: generatePublicUrl(env.ASSETS_BUCKET, a.objectKey),
          contentType: a.contentType,
          sizeBytes: a.sizeBytes,
          updatedAt: a.updatedAt,
        })),
        count: results.length,
      }), {
        status: 200,
        headers: { 
          'Content-Type': 'application/json',
          'Cache-Control': 'public, max-age=300',
        },
      });
    }

    // POST /api/v1/app-assets/sync - Batch sync for mobile
    if (request.method === 'POST' && assetKey === 'sync') {
      const body = await request.json() as {
        keys?: string[];
        lastSync?: string;
      };

      const whereClauses = ['key LIKE ?'];
      const params: (string | number)[] = ['icons/%'];

      if (body.keys && body.keys.length > 0) {
        const keyList = body.keys.map(k => k.startsWith('icons/') ? k : `icons/${k}`);
        whereClauses.push(`key IN (${keyList.map(() => '?').join(',')})`);
        params.push(...keyList);
      }

      if (body.lastSync) {
        const since = new Date(body.lastSync);
        if (!isNaN(since.getTime())) {
          whereClauses.push('updatedAt > ?');
          params.push(since.toISOString());
        }
      }

      const whereSql = whereClauses.join(' AND ');
      const { results } = await env.DB.prepare(
        `SELECT * FROM AppAsset WHERE ${whereSql} ORDER BY key ASC`
      ).bind(...params).all<AppAssetRecord>();

      const map: Record<string, string> = {};
      for (const a of results) {
        map[a.key] = generatePublicUrl(env.ASSETS_BUCKET, a.objectKey);
      }

      return new Response(JSON.stringify({
        assets: map,
        count: results.length,
        timestamp: new Date().toISOString(),
      }), {
        status: 200,
        headers: { 
          'Content-Type': 'application/json',
          'Cache-Control': 'public, max-age=300',
        },
      });
    }

    return new Response(JSON.stringify({ error: 'Not found' }), {
      status: 404,
      headers: { 'Content-Type': 'application/json' },
    });
  } catch (e) {
    console.error('AppAsset error:', e);
    return new Response(JSON.stringify({ error: 'Internal server error' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json' },
    });
  }
}

// Helper to upload asset to R2 and save to D1 (for admin scripts)
export async function uploadAssetToR2(
  env: { DB: D1Database; ASSETS_BUCKET: R2Bucket },
  key: string,
  file: File | ArrayBuffer,
  contentType: string
): Promise<string> {
  const fullKey = key.startsWith('icons/') ? key : `icons/${key}`;
  const bucket = env.ASSETS_BUCKET;
  
  await bucket.put(fullKey, file, {
    httpMetadata: {
      contentType,
      cacheControl: 'public, max-age=31536000, immutable',
    },
  });

  const now = new Date().toISOString();
  const sizeBytes = file instanceof File ? file.size : file.byteLength;

  await env.DB.prepare(`
    INSERT INTO AppAsset (key, objectKey, contentType, sizeBytes, updatedAt)
    VALUES (?, ?, ?, ?, ?)
    ON CONFLICT(key) DO UPDATE SET
      objectKey = excluded.objectKey,
      contentType = excluded.contentType,
      sizeBytes = excluded.sizeBytes,
      updatedAt = excluded.updatedAt
  `).bind(fullKey, fullKey, contentType, sizeBytes, now).run();

  return generatePublicUrl(bucket, fullKey);
}

function isValidAppAssetKey(key: string): boolean {
  return key.length <= 512 &&
    !key.includes('\\') &&
    !key.includes('\0') &&
    key.split('/').every((segment) => segment !== '' && segment !== '.' && segment !== '..');
}