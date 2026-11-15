-- ============================================================================
-- D1 SCHEMA — Pharmacy / Cardápio / Autocomplete (Cloudflare D1)
-- ============================================================================
-- Tabelas: autocomplete_items, pharmacies, medicines, pharmacy_stocks
-- ============================================================================

-- ── Itens do autocomplete (todos os tipos) ────────────────────────────────
CREATE TABLE IF NOT EXISTS autocomplete_items (
  id          TEXT PRIMARY KEY,
  group_type  TEXT NOT NULL,          -- 'pharmacy' | 'food' | 'fuel' | 'hotel' | 'generic'
  name        TEXT NOT NULL,
  address     TEXT,
  neighborhood TEXT,
  city        TEXT NOT NULL,
  state       TEXT NOT NULL,
  lat         REAL NOT NULL,
  lng         REAL NOT NULL,
  place_id    TEXT,
  phone       TEXT,
  website     TEXT,
  instagram   TEXT,
  logo_url    TEXT,
  image_url   TEXT,
  category    TEXT,
  source      TEXT NOT NULL DEFAULT 'd1',
  created_at  TEXT NOT NULL,
  updated_at  TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_autocomplete_items_city ON autocomplete_items(city);
CREATE INDEX IF NOT EXISTS idx_autocomplete_items_group_type ON autocomplete_items(group_type);
CREATE INDEX IF NOT EXISTS idx_autocomplete_items_name ON autocomplete_items(name);

-- ── Farmácias ─────────────────────────────────────────────────────────────
CREATE TABLE IF NOT EXISTS pharmacies (
  id         TEXT PRIMARY KEY,
  name       TEXT NOT NULL,
  address    TEXT NOT NULL,
  neighborhood TEXT,
  city       TEXT NOT NULL DEFAULT 'Imperatriz',
  state      TEXT NOT NULL DEFAULT 'MA',
  zip_code   TEXT,
  phone      TEXT,
  whatsapp   TEXT,
  website    TEXT,
  instagram  TEXT,
  logo_url   TEXT,
  image_url  TEXT,
  lat        REAL NOT NULL,
  lng        REAL NOT NULL,
  h3_cell    TEXT,
  is_24h     INTEGER NOT NULL DEFAULT 0,
  is_open    INTEGER NOT NULL DEFAULT 1,
  source     TEXT NOT NULL DEFAULT 'curated',
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_pharmacies_city ON pharmacies(city);
CREATE INDEX IF NOT EXISTS idx_pharmacies_lat_lng ON pharmacies(lat, lng);
CREATE INDEX IF NOT EXISTS idx_pharmacies_h3_cell ON pharmacies(h3_cell);

-- ── Remédios (catálogo farmácia) ──────────────────────────────────────────
CREATE TABLE IF NOT EXISTS medicines (
  id         TEXT PRIMARY KEY,
  name       TEXT NOT NULL,
  dosage     TEXT,
  maker      TEXT,
  category   TEXT NOT NULL DEFAULT 'geral',
  image_url  TEXT,
  is_active  INTEGER NOT NULL DEFAULT 1,
  created_at TEXT NOT NULL,
  updated_at TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS idx_medicines_category ON medicines(category);
CREATE INDEX IF NOT EXISTS idx_medicines_name ON medicines(name);

-- ── Estoque (farmácia + remédio) ─────────────────────────────────────────
CREATE TABLE IF NOT EXISTS pharmacy_stocks (
  pharmacy_id TEXT NOT NULL,
  medicine_id TEXT NOT NULL,
  price_cents INTEGER,
  in_stock    INTEGER NOT NULL DEFAULT 1,
  updated_at  TEXT NOT NULL,
  PRIMARY KEY (pharmacy_id, medicine_id)
);
CREATE INDEX IF NOT EXISTS idx_pharmacy_stocks_medicine_id ON pharmacy_stocks(medicine_id);
CREATE INDEX IF NOT EXISTS idx_pharmacy_stocks_pharmacy_id ON pharmacy_stocks(pharmacy_id);

-- ── Índices para autocomplete ──────────────────────────────────────────────
CREATE INDEX IF NOT EXISTS idx_autocomplete_items_group ON autocomplete_items(group_type, name);
CREATE INDEX IF NOT EXISTS idx_autocomplete_items_lat_lng ON autocomplete_items(lat, lng);
