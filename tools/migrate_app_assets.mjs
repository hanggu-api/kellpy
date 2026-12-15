#!/usr/bin/env node
// Converte PNG/JPEG/JPG do app Flutter para WebP, envia ao R2 e indexa no D1.
// Uso: node tools/migrate_app_assets.mjs --env staging [--dry-run] [--assets-dir app_flutter/assets] [--prefix app-assets/v1] [--concurrency 10]
//
// Idempotente: reexecutar sobrescreve objetos e faz UPSERT no D1.
// Requer `wrangler` autenticado (npx wrangler whoami).

import { spawn } from 'node:child_process';
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  rmSync,
  statSync,
  writeFileSync,
} from 'node:fs';
import { tmpdir } from 'node:os';
import { dirname, extname, join, relative, resolve } from 'node:path';
import sharp from 'sharp';

function arg(name, fallback) {
  const i = process.argv.indexOf(`--${name}`);
  return i >= 0 && process.argv[i + 1] ? process.argv[i + 1] : fallback;
}

const envName = arg('env', 'staging');
if (!['staging', 'production'].includes(envName)) {
  console.error('env deve ser staging ou production');
  process.exit(1);
}
const assetsDir = resolve(arg('assets-dir', 'app_flutter/assets'));
const prefix = arg('prefix', 'app-assets/v1').replace(/^\/+|\/+$/g, '');
const concurrency = Number(arg('concurrency', '10'));
const dryRun = process.argv.includes('--dry-run');
const backendDir = resolve('backend');
const config = `wrangler.${envName}.toml`;
const dbName = envName === 'production' ? 'uber-db' : 'uber-db-staging';
const bucket = envName === 'production' ? 'uber-assets' : 'uber-assets-staging';
const contentTypes = new Map([
  ['.avif', 'image/avif'],
  ['.gif', 'image/gif'],
  ['.jpeg', 'image/jpeg'],
  ['.jpg', 'image/jpeg'],
  ['.png', 'image/png'],
  ['.svg', 'image/svg+xml'],
  ['.webp', 'image/webp'],
]);
const webpSourceExtensions = new Set(['.jpeg', '.jpg', '.png']);
if (!Number.isInteger(concurrency) || concurrency < 1 || concurrency > 16) {
  console.error('concurrency deve ser um inteiro entre 1 e 16');
  process.exit(1);
}

const wranglerBin = [
  join(backendDir, 'node_modules/.bin/wrangler'),
  resolve('node_modules/.bin/wrangler'),
].find((p) => existsSync(p)) ?? 'wrangler';

function runWrangler(args) {
  return new Promise((res, rej) => {
    const child = spawn(wranglerBin, ['--config', config, ...args], {
      cwd: backendDir,
      stdio: ['ignore', 'ignore', 'pipe'],
    });
    let err = '';
    child.stderr.on('data', (d) => (err += d.toString()));
    child.on('close', (code) =>
      code === 0 ? res() : rej(new Error(err || `wrangler saiu ${code}`)),
    );
  });
}

function walk(dir, acc = []) {
  for (const entry of readdirSync(dir)) {
    if (/anota ai_files/i.test(entry)) continue;
    const full = join(dir, entry);
    const st = statSync(full);
    if (st.isDirectory()) walk(full, acc);
    else if (contentTypes.has(entry.slice(entry.lastIndexOf('.')).toLowerCase())) {
      acc.push(full);
    }
  }
  return acc;
}

const files = walk(assetsDir).sort();
const totalBytes = files.reduce((total, file) => total + statSync(file).size, 0);
console.log(`Encontrados ${files.length} arquivos de imagem em ${assetsDir}`);
console.log(`Destino: ${bucket}/${prefix} e D1 ${dbName} (${envName})`);
const tempDir = dryRun ? null : mkdtempSync(join(tmpdir(), 'flowai-app-assets-'));
const assets = [];
let totalUploadBytes = 0;
try {
  for (const file of files) {
    const key = relative(assetsDir, file).split('\\').join('/');
    const extension = extname(key).toLowerCase();
    const originalContentType = contentTypes.get(extension);
    if (!originalContentType) throw new Error(`Tipo de imagem não suportado: ${key}`);

    let uploadFile = file;
    let contentType = originalContentType;
    let sizeBytes = statSync(file).size;
    if (webpSourceExtensions.has(extension)) {
      const converted = await sharp(file)
        .rotate()
        .webp({ quality: 82, effort: 5 })
        .toBuffer();
      contentType = 'image/webp';
      sizeBytes = converted.length;
      if (tempDir) {
        uploadFile = join(tempDir, `${key}.webp`);
        mkdirSync(dirname(uploadFile), { recursive: true });
        writeFileSync(uploadFile, converted);
      }
    }

    totalUploadBytes += sizeBytes;
    assets.push({ file: uploadFile, key, contentType, sizeBytes });
  }

  const convertedCount = assets.filter(({ key }) =>
    webpSourceExtensions.has(extname(key).toLowerCase()),
  ).length;
  console.log(`Raster convertidos para WebP: ${convertedCount}`);
  console.log(`Tamanho original: ${totalBytes} bytes`);
  console.log(`Tamanho para upload: ${totalUploadBytes} bytes`);
  if (dryRun) {
    for (const { key } of assets.slice(0, 10)) console.log(`  ${key}`);
    if (assets.length > 10) console.log(`  ... e mais ${assets.length - 10} arquivos`);
  } else {
    const rows = [];
    let next = 0;
    let done = 0;
    async function worker() {
      while (next < assets.length) {
        const asset = assets[next++];
        const objectKey = `${prefix}/${asset.key}`;
        await runWrangler([
          'r2', 'object', 'put', `${bucket}/${objectKey}`,
          `--file=${asset.file}`,
          `--content-type=${asset.contentType}`,
          '--remote',
        ]);
        rows.push(
          `('${asset.key.replace(/'/g, "''")}','${objectKey.replace(/'/g, "''")}','${asset.contentType}',${asset.sizeBytes},CURRENT_TIMESTAMP)`,
        );
        done++;
        if (done % 10 === 0 || done === assets.length) {
          console.log(`  R2 ${done}/${assets.length}`);
        }
      }
    }

    await Promise.all(
      Array.from({ length: Math.min(concurrency, assets.length) }, () => worker()),
    );

    const chunkSize = 40;
    for (let i = 0; i < rows.length; i += chunkSize) {
      const values = rows.slice(i, i + chunkSize).join(',\n');
      const sql = `INSERT INTO "AppAsset" ("key","objectKey","contentType","sizeBytes","updatedAt") VALUES\n${values}\nON CONFLICT("key") DO UPDATE SET "objectKey"=excluded."objectKey","contentType"=excluded."contentType","sizeBytes"=excluded."sizeBytes","updatedAt"=excluded."updatedAt";`;
      console.log(`D1 upsert lote ${i / chunkSize + 1}`);
      await runWrangler(['d1', 'execute', dbName, '--remote', `--command=${sql}`]);
    }

    console.log(`Concluído: ${rows.length} assets migrados para ${bucket} e D1 ${dbName} (${envName}).`);
  }
} finally {
  if (tempDir) rmSync(tempDir, { recursive: true, force: true });
}