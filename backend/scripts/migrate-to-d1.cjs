/**
 * Migra PostgreSQL (Prisma) -> Cloudflare D1.
 * Cada INSERT é executado individualmente via wrangler d1 execute --command.
 */
const { PrismaClient } = require('@prisma/client');
const { execSync } = require('child_process');
const fs = require('fs');
const path = require('path');

const prisma = new PrismaClient();
const BACKEND_DIR = path.resolve(__dirname, '..');
const SQL_FILE = path.join(BACKEND_DIR, 'tmp', 'd1-migration.sql');

function escapeSql(raw) {
  return String(raw ?? '')
    .replace(/\\/g, '\\\\')
    .replace(/'/g, "''")
    .replace(/\0/g, '\\0');
}

function d1ExecSingle(sql) {
  // Executa um único comando
  const escaped = sql.replace(/"/g, '\\"');
  const cmd = `npx wrangler d1 execute uber-db-staging --command="${escaped}" --remote --config wrangler.staging.toml`;
  return execSync(cmd, { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] });
}

async function main() {
  console.log('1. Lendo PostgreSQL via Prisma...');
  const pharmacies = await prisma.pharmacy.findMany({ orderBy: { id: 'asc' } });
  const medicines = await prisma.medicine.findMany({ orderBy: { id: 'asc' } });
  const pharmacyStocks = await prisma.pharmacyStock.findMany({ orderBy: { pharmacyId: 'asc' } });
  console.log(`   - pharmacies: ${pharmacies.length}, medicines: ${medicines.length}, stocks: ${pharmacyStocks.length}`);

  const lines = [];
  lines.push('-- D1 migration from PostgreSQL (auto-generated)');
  lines.push('BEGIN TRANSACTION;');

  lines.push('-- pharmacies');
  for (const p of pharmacies) {
    const sql = `INSERT OR IGNORE INTO "pharmacies" VALUES('${p.id}','${escapeSql(p.name)}','${escapeSql(p.address)}','${escapeSql(p.neighborhood)}','${escapeSql(p.city)}','${escapeSql(p.state)}','${escapeSql(p.zipCode)}','${escapeSql(p.phone)}','${escapeSql(p.whatsapp)}','${escapeSql(p.website)}','${escapeSql(p.instagram)}','${escapeSql(p.logoUrl)}','${escapeSql(p.imageUrl)}',${p.lat},${p.lng},'${escapeSql(p.h3Cell)}',${p.is24h ? 1 : 0},${p.open ? 1 : 0},'${escapeSql(p.source)}','${new Date().toISOString()}','${new Date().toISOString()}');`;
    lines.push(sql);
  }

  lines.push('-- medicines');
  for (const m of medicines) {
    const sql = `INSERT OR IGNORE INTO "medicines" VALUES('${m.id}','${escapeSql(m.name)}','${escapeSql(m.dosage)}','${escapeSql(m.maker)}','${escapeSql(m.category)}','${escapeSql(m.imageUrl)}',${m.active ? 1 : 0},'${new Date().toISOString()}','${new Date().toISOString()}');`;
    lines.push(sql);
  }

  lines.push('-- pharmacy_stocks');
  for (const s of pharmacyStocks) {
    const priceCents = s.price != null ? Math.round(Number(s.price) * 100) : null;
    const sql = `INSERT OR IGNORE INTO "pharmacy_stocks" VALUES('${s.pharmacyId}','${s.medicineId}',${priceCents},${s.inStock ? 1 : 0},'${new Date().toISOString()}');`;
    lines.push(sql);
  }

  lines.push('COMMIT;');
  fs.mkdirSync(path.dirname(SQL_FILE), { recursive: true });
  fs.writeFileSync(SQL_FILE, lines.join('\n'));
  console.log(`2. SQL gerado: ${SQL_FILE} (${lines.length} linhas)`);

  console.log('3. Inserindo no D1 remoto (um por um)...');
  let successCount = 0;
  let errorCount = 0;
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    // Pula linhas vazias e comentários
    if (!line.trim() || line.startsWith('--')) continue;
    // Pula BEGIN/COMMIT/PRAGMA
    if (line.startsWith('BEGIN') || line.startsWith('COMMIT') || line.startsWith('PRAGMA')) continue;
    
    try {
      d1ExecSingle(line);
      successCount++;
    } catch (e) {
      console.error(`   ERRO na linha ${i + 1}: ${e.message}`);
      errorCount++;
    }
  }
  console.log(`4. Migração concluída! Sucesso: ${successCount}, Erros: ${errorCount}`);
}

main().catch((e) => {
  console.error('ERRO:', e);
  process.exit(1);
});
