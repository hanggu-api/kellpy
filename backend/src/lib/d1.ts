import { D1Database } from '@cloudflare/workers-types';

export interface D1QueryOptions {
  limit?: number;
  offset?: number;
}

export class D1Service {
  constructor(private env: { DB: D1Database }) {}

  private async query<T = unknown>(
    sql: string,
    params: (string | number | null)[] = [],
    options: D1QueryOptions = {}
  ): Promise<T[]> {
    const { limit = 100, offset = 0 } = options;
    const stmt = this.env.DB.prepare(sql).bind(...params);
    const result = await stmt.all();

    if (offset > 0) {
      return result.results.slice(offset, offset + limit) as T[];
    }

    return result.results.slice(0, limit) as T[];
  }

  async execute(sql: string, params: (string | number | null)[] = []): Promise<void> {
    await this.env.DB.prepare(sql).bind(...params).run();
  }

  // ─── Pharmacies (D1) ───────────────────────────────────────────────────────

  async getPharmacies(limit = 100): Promise<any[]> {
    return this.query<any>(
      'SELECT * FROM pharmacies ORDER BY name ASC LIMIT ?',
      [limit],
      { limit }
    );
  }

  async getPharmaciesNearby(lat: number, lng: number, radiusKm: number): Promise<any[]> {
    return this.query<any>(
      `SELECT * FROM pharmacies
       WHERE lat != 0 AND lng != 0
       ORDER BY (lat - ?)*(lat - ?) + (lng - ?)*(lng - ?)
       LIMIT ?`,
      [lat, lat, lng, lng, radiusKm],
      { limit: Math.ceil(radiusKm) + 1 }
    );
  }

  async getPharmaciesByCity(city: string): Promise<any[]> {
    return this.query<any>(
      'SELECT * FROM pharmacies WHERE city = ? ORDER BY name ASC',
      [city],
      { limit: 100 }
    );
  }

  async getPharmacyById(id: string): Promise<any | null> {
    const rows = await this.query<any>(
      'SELECT * FROM pharmacies WHERE id = ?',
      [id],
      { limit: 1 }
    );
    return rows[0] ?? null;
  }

  async getPharmacyByIdOnlineOnly(id: string): Promise<any | null> {
    const rows = await this.query<any>(
      'SELECT * FROM pharmacies WHERE id = ? AND is_open = 1',
      [id],
      { limit: 1 }
    );
    return rows[0] ?? null;
  }

  async searchPharmacies(q: string, city?: string): Promise<any[]> {
    if (q.length < 2) return [];
    const sql = city
      ? 'SELECT * FROM pharmacies WHERE name LIKE ? AND city = ? ORDER BY name ASC LIMIT 10'
      : 'SELECT * FROM pharmacies WHERE name LIKE ? ORDER BY name ASC LIMIT 10';
    return this.query<any>(sql, [`%${q}%`, ...(city ? [city] : [])], { limit: 10 });
  }

  // ─── Medicines (D1) ────────────────────────────────────────────────────────

  async getMedicines(query: string): Promise<any[]> {
    if (query.length < 2) return [];
    return this.query<any>(
      `SELECT * FROM medicines
       WHERE is_active = 1 AND name LIKE ?
       ORDER BY name ASC
       LIMIT 10`,
      [`%${query}%`],
      { limit: 10 }
    );
  }

  async getMedicineById(id: string): Promise<any | null> {
    const rows = await this.query<any>(
      'SELECT * FROM medicines WHERE id = ?',
      [id],
      { limit: 1 }
    );
    return rows[0] ?? null;
  }

  async searchMedicines(q: string): Promise<any[]> {
    return this.getMedicines(q);
  }

  // ─── Pharmacy Stocks (D1) ───────────────────────────────────────────────────

  async getStockByPharmacyAndMedicine(pharmacyId: string, medicineId: string): Promise<any | null> {
    const rows = await this.query<any>(
      'SELECT * FROM pharmacy_stocks WHERE pharmacy_id = ? AND medicine_id = ?',
      [pharmacyId, medicineId],
      { limit: 1 }
    );
    return rows[0] ?? null;
  }

  async getStockByMedicine(medicineId: string): Promise<any[]> {
    return this.query<any>(
      `SELECT * FROM pharmacy_stocks
       WHERE medicine_id = ? AND in_stock = 1`,
      [medicineId],
      { limit: 100 }
    );
  }

  async getPharmaciesWithStockForMedicine(
    medicineId: string,
    lat: number,
    lng: number,
    radiusKm: number
  ): Promise<any[]> {
    const rows = await this.query<any>(
      `SELECT ps.*, p.lat, p.lng, p.name
       FROM pharmacy_stocks ps
       JOIN pharmacies p ON ps.pharmacy_id = p.id
       WHERE ps.medicine_id = ? AND ps.in_stock = 1 AND p.is_open = 1
       ORDER BY (p.lat - ?)*(p.lat - ?) + (p.lng - ?)*(p.lng - ?)
       LIMIT ?`,
      [medicineId, lat, lat, lng, lng, radiusKm],
      { limit: Math.ceil(radiusKm) + 1 }
    );
    return rows.map((s) => ({
      pharmacyId: s.pharmacy_id,
      priceCents: s.price_cents,
      inStock: s.in_stock === 1,
      name: s.name,
      lat: s.lat,
      lng: s.lng,
      distanceKm: Math.round(
        Math.sqrt(Math.pow(s.lat - lat, 2) + Math.pow(s.lng - lng, 2)) * 111.0
      ),
    }));
  }

  // ─── Autocomplete (D1) ─────────────────────────────────────────────────────

  async getAutocompleteItems(
    query: string,
    groupType?: string,
    lat?: number,
    lng?: number,
    limit = 10
  ): Promise<any[]> {
    if (query.length < 2) return [];
    let sql = 'SELECT * FROM autocomplete_items WHERE name LIKE ? AND is_active = 1';
    const params: (string | number)[] = [`%${query}%`];
    if (groupType) {
      sql += ' AND group_type = ?';
      params.push(groupType);
    }
    if (lat && lng) {
      sql += ' ORDER BY (lat - ?) * (lat - ?) + (lng - ?) * (lng - ?), name ASC';
      params.push(lat, lat, lng, lng);
    } else {
      sql += ' ORDER BY name ASC';
    }
    return this.query<any>(sql, params, { limit });
  }

  async getAutocompletePharmacies(query: string, limit = 10): Promise<any[]> {
    return this.getAutocompleteItems(query, 'pharmacy', undefined, undefined, limit);
  }

  async getAutocompleteFood(query: string, limit = 10): Promise<any[]> {
    return this.getAutocompleteItems(query, 'food', undefined, undefined, limit);
  }

  async getAutocompleteItemsByCity(city: string, limit = 10): Promise<any[]> {
    return this.query<any>(
      `SELECT * FROM autocomplete_items
       WHERE city = ? AND is_active = 1
       ORDER BY name ASC
       LIMIT ?`,
      [city, limit],
      { limit }
    );
  }
}
