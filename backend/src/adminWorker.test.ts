import { describe, expect, it, vi } from 'vitest';
import { handleAdminRequest } from './adminWorker';
import { DEFAULT_RIDE_CANCELLATION_POLICY } from './lib/rideCancellationPolicy';

function createAdminEnvironment(
  options: {
    rows?: Array<Record<string, unknown>>;
    linkRequest?: Record<string, unknown> | null;
    batchChanges?: number[];
    businessCategory?: Record<string, unknown> | null;
    verification?: Record<string, unknown> | null;
    verificationAssets?: Array<Record<string, unknown>>;
    assetAvailable?: boolean;
    importedPlaceByMapboxId?: Record<string, unknown> | null;
    importedPlace?: Record<string, unknown> | null;
    existingStore?: Record<string, unknown> | null;
    serviceRequest?: Record<string, unknown> | null;
    serviceOffering?: Record<string, unknown> | null;
    serviceOfferings?: Array<Record<string, unknown>>;
    regionalPrices?: Array<Record<string, unknown>>;
    rideCancellationPolicy?: Record<string, unknown> | null;
    rideCancellationPolicyVersions?: Array<Record<string, unknown>>;
    rideCancellationPolicyScopes?: Array<Record<string, unknown>>;
    rideCancellationPolicyScope?: Record<string, unknown> | null;
    cancellationActivities?: Array<Record<string, unknown>>;
  } = {},
) {
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  const batches: Array<Array<{ sql: string; values: unknown[] }>> = [];
  const database = {
    prepare(sql: string) {
      const statement = {
        sql,
        values: [] as unknown[],
        bind(...values: unknown[]) {
          statement.values = values;
          return statement;
        },
        async first() {
          if (sql.includes('FROM "VerificationCase" v JOIN "User"')) {
            return options.verification ?? null;
          }
          if (sql.includes('FROM "RideCancellationPolicy"')) {
            return options.rideCancellationPolicy === undefined
              ? { id: 1, ...DEFAULT_RIDE_CANCELLATION_POLICY }
              : options.rideCancellationPolicy;
          }
          if (sql.includes('FROM "RideCancellationPolicyScope"')) {
            return options.rideCancellationPolicyScope ?? null;
          }
          if (sql.includes('FROM "ServiceRequest"')) {
            return options.serviceRequest ?? null;
          }
          if (sql.includes('FROM "ServiceOffering"')) {
            return options.serviceOffering ?? null;
          }
          if (sql.includes('FROM "StoreLinkRequest"')) {
            return options.linkRequest ?? null;
          }
          if (sql.includes('FROM "StoreBusinessCategory"')) {
            return options.businessCategory ?? null;
          }
          if (sql.includes('FROM "ImportedPlace"')) {
            return sql.includes('"mapboxPlaceId"=?')
              ? options.importedPlaceByMapboxId ?? null
              : options.importedPlace === undefined
                ? { id: 'store-1', active: 1 }
                : options.importedPlace;
          }
          if (sql.includes('FROM "Store"')) {
            return options.existingStore === undefined
              ? { id: 'managed-store-1' }
              : options.existingStore;
          }
          return null;
        },
        async all() {
          if (sql.includes('LEFT JOIN "RideCancellationProposal" cp')) {
            return { results: options.cancellationActivities ?? [] };
          }
          if (sql.includes('FROM "ServiceOffering"')) {
            return { results: options.serviceOfferings ?? [] };
          }
          if (sql.includes('FROM "RegionalPrice"')) {
            return { results: options.regionalPrices ?? [] };
          }
          if (sql.includes('FROM "VerificationAsset"')) {
            return { results: options.verificationAssets ?? [] };
          }
          if (sql.includes('FROM "RideCancellationPolicyVersion"')) {
            return { results: options.rideCancellationPolicyVersions ?? [] };
          }
          if (sql.includes('FROM "RideCancellationPolicyScope"')) {
            return { results: options.rideCancellationPolicyScopes ?? [] };
          }
          return { results: options.rows ?? [] };
        },
        async run() {
          statements.push({ sql, values: statement.values });
          return { meta: { changes: 1 } };
        },
      };
      return statement;
    },
    async batch(batchStatements: Array<{
      sql: string;
      values: unknown[];
    }>) {
      batches.push(batchStatements.map(({ sql, values }) => ({ sql, values })));
      return batchStatements.map((_, index) => ({
        meta: { changes: options.batchChanges?.[index] ?? 1 },
      }));
    },
  };
  return {
    env: {
      DB: database,
      ASSETS_BUCKET: {
        head: async () => options.assetAvailable === false ? null : {},
        get: async () => null,
      },
      JWT_SECRET: 'test-secret',
    } as never,
    statements,
    batches,
  };
}

describe('admin store-link requests', () => {
  it('serves versioned ride cancellation policy to platform admins', async () => {
    const policy = {
      ...DEFAULT_RIDE_CANCELLATION_POLICY,
      movementThresholdM: 1_000,
      movementFeeCents: 700,
      movementFeePercent: 0,
    };
    const environment = createAdminEnvironment({
      rideCancellationPolicy: policy,
      rideCancellationPolicyVersions: [{
        version: 1,
        snapshot: JSON.stringify(policy),
        updatedById: null,
        createdAt: '2026-11-29T00:00:00.000Z',
      }],
    });
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/ride-cancellation-policy'),
      environment.env,
      { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
      '/admin/ride-cancellation-policy',
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      policy: { version: 1, movementThresholdM: 1000 },
      versions: [{ version: 1, snapshot: { movementFeeCents: 700 } }],
    });
  });

  describe('admin live delivery tracking', () => {
    it('returns current positions for active store deliveries', async () => {
      const environment = createAdminEnvironment({
        rows: [{
          id: 'assignment-1',
          orderId: 'order-1',
          storeId: 'store-1',
          storeName: 'Loja Central',
          courierId: 'courier-1',
          courierName: 'Joana Silva',
          assignmentStatus: 'PICKED_UP',
          orderStatus: 'OUT_FOR_DELIVERY',
          assignmentUpdatedAt: '2026-12-11T12:00:00.000Z',
          lat: '-5.52',
          lng: '-47.48',
          locationUpdatedAt: '2026-12-11T12:00:00.000Z',
          destinationLat: '-5.53',
          destinationLng: '-47.49',
        }],
      });
      const response = await handleAdminRequest(
        new Request('https://api.example/api/v1/admin/live-deliveries'),
        environment.env,
        { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
        '/admin/live-deliveries',
      );

      expect(response?.status).toBe(200);
      await expect(response?.json()).resolves.toMatchObject({
        data: [{
          orderId: 'order-1',
          storeName: 'Loja Central',
          courierName: 'Joana Silva',
          assignmentStatus: 'PICKED_UP',
          lat: -5.52,
          lng: -47.48,
          destinationLat: -5.53,
          destinationLng: -47.49,
        }],
      });
    });

    it('denies global courier locations to store administrators', async () => {
      const environment = createAdminEnvironment();
      const response = await handleAdminRequest(
        new Request('https://api.example/api/v1/admin/live-deliveries'),
        environment.env,
        { id: 'store-manager-1', role: 'STORE_ADMIN', sessionVersion: 0 },
        '/admin/live-deliveries',
      );

      expect(response?.status).toBe(403);
      expect(environment.statements).toHaveLength(0);
    });
  });

  describe('admin regional pricing and courier directory', () => {
    it('lists regional rules with active service offerings', async () => {
      const environment = createAdminEnvironment({
        serviceOfferings: [{ id: 'moto-service', professionCode: '914415', title: 'Revisão de moto' }],
        regionalPrices: [{
          id: 'rule-1',
          serviceOfferingId: 'moto-service',
          serviceTitle: 'Revisão de moto',
          state: 'MA',
          city: 'Imperatriz',
          multiplier: '1.25',
          basePriceCents: 15000,
          active: 1,
        }],
      });
      const response = await handleAdminRequest(
        new Request('https://api.example/api/v1/admin/regional-prices'),
        environment.env,
        { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
        '/admin/regional-prices',
      );

      expect(response?.status).toBe(200);
      expect(await response!.json()).toMatchObject({
        offerings: [{ id: 'moto-service', title: 'Revisão de moto' }],
        data: [{
          id: 'rule-1',
          multiplier: 1.25,
          basePriceCents: 15000,
          active: true,
        }],
      });
    });

    it('creates and audits a valid regional pricing rule', async () => {
      const environment = createAdminEnvironment({
        serviceOffering: { id: 'moto-service' },
      });
      const response = await handleAdminRequest(
        new Request('https://api.example/api/v1/admin/regional-prices', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            serviceOfferingId: 'moto-service',
            state: 'ma',
            city: 'Imperatriz',
            multiplier: 1.25,
            basePriceCents: 15000,
            active: true,
          }),
        }),
        environment.env,
        { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
        '/admin/regional-prices',
      );

      expect(response?.status).toBe(201);
      expect(await response!.json()).toMatchObject({ state: 'MA', city: 'Imperatriz' });
      expect(environment.statements.some(({ sql }) => sql.includes('INSERT INTO "RegionalPrice"'))).toBe(true);
      expect(environment.statements.some(({ sql, values }) =>
        sql.includes('INSERT INTO "AuditLog"') && values.includes('REGIONAL_PRICE_CREATED'),
      )).toBe(true);
    });

    it('rejects invalid regional multipliers before writing', async () => {
      const environment = createAdminEnvironment();
      const response = await handleAdminRequest(
        new Request('https://api.example/api/v1/admin/regional-prices', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            serviceOfferingId: 'moto-service',
            state: 'MA',
            city: null,
            multiplier: 2.1,
            basePriceCents: 15000,
            active: true,
          }),
        }),
        environment.env,
        { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
        '/admin/regional-prices',
      );

      expect(response?.status).toBe(400);
      expect(environment.statements).toHaveLength(0);
      expect(environment.batches).toHaveLength(0);
    });

    it('lists delivery-driver vehicle status in the courier directory', async () => {
      const environment = createAdminEnvironment({
        rows: [{
          id: 'courier-1',
          name: 'Entregador',
          role: 'DELIVERY_DRIVER',
          active: 1,
          createdAt: '2026-12-01T10:00:00.000Z',
          deliveryCourierId: 'courier-1',
          deliveryCourierAvailable: 1,
          deliveryVehicleType: 'moto',
          deliveryVehicleBrand: 'Honda',
          deliveryVehicleModel: 'CG',
          deliveryVehicleYear: '2024',
          deliveryVehiclePlate: 'ABC1234',
          deliveryVehicleVerificationStatus: 'APPROVED',
          deliveryVehicleVerificationRejectionReason: null,
        }],
      });
      const response = await handleAdminRequest(
        new Request('https://api.example/api/v1/admin/users?role=DELIVERY_DRIVER&page=1&take=50'),
        environment.env,
        { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
        '/admin/users',
      );

      expect(response?.status).toBe(200);
      expect(await response!.json()).toMatchObject({
        data: [{
          role: 'DELIVERY_DRIVER',
          deliveryCourier: {
            available: true,
            vehicleModel: 'CG',
            vehicleVerificationStatus: 'APPROVED',
          },
        }],
      });
    });

    it('makes a suspended courier unavailable', async () => {
      const environment = createAdminEnvironment();
      const response = await handleAdminRequest(
        new Request('https://api.example/api/v1/admin/users/courier-1/status', {
          method: 'PATCH',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ active: false }),
        }),
        environment.env,
        { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
        '/admin/users/courier-1/status',
      );

      expect(response?.status).toBe(200);
      expect(environment.batches[0]?.[1]?.sql).toContain('UPDATE "StoreDeliveryCourier" SET "available"=0');
    });

    it('denies regional pricing access to store administrators', async () => {
      const environment = createAdminEnvironment();
      const response = await handleAdminRequest(
        new Request('https://api.example/api/v1/admin/regional-prices'),
        environment.env,
        { id: 'store-admin-1', role: 'STORE_ADMIN', sessionVersion: 0 },
        '/admin/regional-prices',
      );

      expect(response?.status).toBe(403);
      expect(environment.statements).toHaveLength(0);
    });
  });

  it('denies policy access to store administrators without reading configuration', async () => {
    const environment = createAdminEnvironment();
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/ride-cancellation-policy'),
      environment.env,
      { id: 'store-admin-1', role: 'STORE_ADMIN', sessionVersion: 0 },
      '/admin/ride-cancellation-policy',
    );

    expect(response?.status).toBe(403);
    expect(environment.statements).toHaveLength(0);
    expect(environment.batches).toHaveLength(0);
  });

  it('saves a new immutable policy version and records an audit event', async () => {
    const environment = createAdminEnvironment();
    const values = Object.fromEntries(
      Object.entries(DEFAULT_RIDE_CANCELLATION_POLICY).filter(([key]) => key !== 'version'),
    );
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/ride-cancellation-policy', {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          ...values,
          expectedVersion: 1,
          movementFeeCents: 0,
          movementFeePercent: 40,
        }),
      }),
      environment.env,
      { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
      '/admin/ride-cancellation-policy',
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      policy: { version: 2, movementFeeCents: 0, movementFeePercent: 40 },
    });
    expect(environment.batches[0]?.[0]?.sql).toContain('WHERE "id"=1 AND "version"=?');
    expect(environment.batches[0]?.[0]?.sql).toContain('"movementFeePercent"=?');
    expect(environment.batches[0]?.[1]?.sql).toContain('INSERT INTO "RideCancellationPolicyVersion"');
    expect(environment.statements.some(({ sql, values: auditValues }) =>
      sql.includes('INSERT INTO "AuditLog"') &&
      auditValues.includes('RIDE_CANCELLATION_POLICY_UPDATED'),
    )).toBe(true);
  });

  it('rejects invalid policy values without writing or auditing', async () => {
    const environment = createAdminEnvironment();
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/ride-cancellation-policy', {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ expectedVersion: 1, movementFeeCents: -1 }),
      }),
      environment.env,
      { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
      '/admin/ride-cancellation-policy',
    );

    expect(response?.status).toBe(400);
    expect(environment.batches).toHaveLength(0);
    expect(environment.statements).toHaveLength(0);
  });

  it('creates an audited city or geofence policy scope from the admin API', async () => {
    const environment = createAdminEnvironment();
    const policy = Object.fromEntries(
      Object.entries(DEFAULT_RIDE_CANCELLATION_POLICY).filter(([key]) => key !== 'version'),
    );
    const geofence = {
      type: 'Polygon',
      coordinates: [[
        [-47.6, -5.6],
        [-47.4, -5.6],
        [-47.4, -5.4],
        [-47.6, -5.4],
        [-47.6, -5.6],
      ]],
    };
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/ride-cancellation-policy/scopes', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          name: 'Imperatriz - Centro',
          priority: 10,
          geofence,
          policy,
        }),
      }),
      environment.env,
      { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
      '/admin/ride-cancellation-policy/scopes',
    );

    expect(response?.status).toBe(201);
    await expect(response?.json()).resolves.toMatchObject({
      scope: {
        name: 'Imperatriz - Centro',
        priority: 10,
        policy: { movementThresholdM: 500, movementFeePercent: 50 },
      },
    });
    expect(environment.batches[0]?.[0]?.sql).toContain('INSERT INTO "RideCancellationPolicyScope"');
    expect(environment.batches[0]?.[1]?.sql).toContain('INSERT INTO "RideCancellationPolicyScopeVersion"');
    expect(environment.statements.some(({ sql, values }) =>
      sql.includes('INSERT INTO "AuditLog"') &&
      values.includes('RIDE_CANCELLATION_SCOPE_CREATED'),
    )).toBe(true);
  });

  it('rejects malformed geofences without creating a policy scope', async () => {
    const environment = createAdminEnvironment();
    const policy = Object.fromEntries(
      Object.entries(DEFAULT_RIDE_CANCELLATION_POLICY).filter(([key]) => key !== 'version'),
    );
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/ride-cancellation-policy/scopes', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          name: 'Área inválida',
          priority: 1,
          geofence: { type: 'Polygon', coordinates: [] },
          policy,
        }),
      }),
      environment.env,
      { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
      '/admin/ride-cancellation-policy/scopes',
    );

    expect(response?.status).toBe(400);
    expect(environment.batches).toHaveLength(0);
    expect(environment.statements).toHaveLength(0);
  });

  it('updates a scope only at its expected version and writes a new immutable version', async () => {
    const policy = Object.fromEntries(
      Object.entries(DEFAULT_RIDE_CANCELLATION_POLICY).filter(([key]) => key !== 'version'),
    );
    const geofence = {
      type: 'Polygon',
      coordinates: [[
        [-47.6, -5.6],
        [-47.4, -5.6],
        [-47.4, -5.4],
        [-47.6, -5.4],
        [-47.6, -5.6],
      ]],
    };
    const environment = createAdminEnvironment({
      rideCancellationPolicyScope: {
        id: 'area-1',
        name: 'Centro',
        priority: 1,
        geofenceJson: JSON.stringify(geofence),
        version: 1,
        policySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
        active: 1,
        updatedById: null,
        createdAt: '2026-12-01T00:00:00.000Z',
        updatedAt: '2026-12-01T00:00:00.000Z',
      },
    });
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/ride-cancellation-policy/scopes/area-1', {
        method: 'PUT',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({
          name: 'Centro atualizado',
          priority: 5,
          geofence,
          policy,
          expectedVersion: 1,
        }),
      }),
      environment.env,
      { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
      '/admin/ride-cancellation-policy/scopes/area-1',
    );

    expect(response?.status).toBe(200);
    await expect(response?.json()).resolves.toMatchObject({
      scope: { id: 'area-1', name: 'Centro atualizado', version: 2, active: true },
    });
    expect(environment.batches[0]?.[0]?.sql).toContain('WHERE "id"=? AND "version"=? AND "active"=1');
    expect(environment.batches[0]?.[1]?.sql).toContain('INSERT INTO "RideCancellationPolicyScopeVersion"');
  });

  it('deactivates a scope rather than deleting its version history', async () => {
    const environment = createAdminEnvironment({
      rideCancellationPolicyScope: {
        id: 'area-1',
        name: 'Centro',
        priority: 1,
        geofenceJson: JSON.stringify({
          type: 'Polygon',
          coordinates: [[
            [-47.6, -5.6],
            [-47.4, -5.6],
            [-47.4, -5.4],
            [-47.6, -5.4],
            [-47.6, -5.6],
          ]],
        }),
        version: 1,
        policySnapshot: JSON.stringify(DEFAULT_RIDE_CANCELLATION_POLICY),
        active: 1,
        updatedById: null,
        createdAt: '2026-12-01T00:00:00.000Z',
        updatedAt: '2026-12-01T00:00:00.000Z',
      },
    });
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/ride-cancellation-policy/scopes/area-1?expectedVersion=1', {
        method: 'DELETE',
      }),
      environment.env,
      { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
      '/admin/ride-cancellation-policy/scopes/area-1',
    );

    expect(response?.status).toBe(200);
    await expect(response?.json()).resolves.toMatchObject({
      scope: { id: 'area-1', version: 2, active: false },
    });
    expect(environment.batches[0]?.[0]?.sql).toContain('"active"=0');
    expect(environment.batches[0]?.[1]?.sql).toContain('INSERT INTO "RideCancellationPolicyScopeVersion"');
  });

  it('does not expose the review queue to store administrators', async () => {
    const environment = createAdminEnvironment();
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/store-link-requests'),
      environment.env,
      { id: 'store-admin-1', role: 'STORE_ADMIN', sessionVersion: 0 },
      '/admin/store-link-requests',
    );

    expect(response?.status).toBe(403);
    expect(environment.statements).toHaveLength(0);
  });

  it('requires a valid per-file rejection reason before writing review state', async () => {
    const environment = createAdminEnvironment({
      verification: {
        id: 'case-1',
        role: 'PROVIDER',
        providerId: 'provider-1',
      },
      verificationAssets: [{
        id: 'asset-front',
        type: 'ID_FRONT',
        reviewStatus: 'IN_REVIEW',
        reviewReason: null,
        s3Key: 'verification/user/asset-front',
      }],
    });
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/verification/cases/case-1/assets/asset-front/reject', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ reason: 'ok' }),
      }),
      environment.env,
      { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
      '/admin/verification/cases/case-1/assets/asset-front/reject',
    );

    expect(response?.status).toBe(400);
    expect(environment.batches).toHaveLength(0);
    expect(environment.statements).toHaveLength(0);
  });

  it('rejects one verification asset and keeps its reason attached to that file', async () => {
    const environment = createAdminEnvironment({
      verification: {
        id: 'case-1',
        role: 'PROVIDER',
        providerId: 'provider-1',
      },
      verificationAssets: [
        {
          id: 'asset-front',
          type: 'ID_FRONT',
          reviewStatus: 'IN_REVIEW',
          reviewReason: null,
          s3Key: 'verification/user/asset-front',
        },
        {
          id: 'asset-back',
          type: 'ID_BACK',
          reviewStatus: 'IN_REVIEW',
          reviewReason: null,
          s3Key: 'verification/user/asset-back',
        },
      ],
    });
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/verification/cases/case-1/assets/asset-front/reject', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ reason: 'A imagem está ilegível' }),
      }),
      environment.env,
      { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
      '/admin/verification/cases/case-1/assets/asset-front/reject',
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      id: 'asset-front',
      status: 'REJECTED',
      reason: 'A imagem está ilegível',
    });
    expect(environment.batches[0]?.[0]).toMatchObject({
      sql: expect.stringContaining('UPDATE "VerificationAsset" SET "reviewStatus"=?'),
      values: expect.arrayContaining(['REJECTED', 'A imagem está ilegível', 'asset-front', 'case-1']),
    });
    expect(environment.batches[0]?.[1]).toMatchObject({
      sql: expect.stringContaining('UPDATE "VerificationCase" SET "status"=?'),
      values: expect.arrayContaining(['REJECTED', 'A imagem está ilegível', 'case-1']),
    });
    expect(environment.batches[0]?.[3]).toMatchObject({
      sql: expect.stringContaining('INSERT INTO "AuditLog"'),
      values: expect.arrayContaining(['VERIFICATION_ASSET_REJECTED', 'VerificationAsset', 'asset-front']),
    });
  });

  it('does not expose global ride services to store administrators', async () => {
    const environment = createAdminEnvironment();
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/services'),
      environment.env,
      { id: 'store-admin-1', role: 'STORE_ADMIN', sessionVersion: 0 },
      '/admin/services',
    );

    expect(response?.status).toBe(403);
    expect(environment.statements).toHaveLength(0);
  });

  it('settles a pending Point charge as paid cash when support completes the ride', async () => {
    const environment = createAdminEnvironment({
      serviceRequest: {
        id: 'ride-point-admin-1',
        status: 'IN_PROGRESS',
        finalAmount: 20,
        title: 'Viagem de teste',
        paymentMethod: 'MERCADOPAGO_POINT',
        paymentStatus: 'PENDING',
      },
    });
    const settlement = {
      kind: 'CASH' as const,
      paidAt: '2026-12-19T12:00:00.000Z',
      amount: 20,
      pointTransactionId: 'point-transaction-admin-1',
      pointTransactionStatus: 'FAILED' as const,
      pointExternalId: 'point-order-admin-1',
      pointProviderPayload: '{"completionSettlement":{"cancellationConfirmed":true}}',
    };
    const settlePointRideCompletion = vi.fn(async () => settlement);
    const afterRideCompleted = vi.fn(async () => undefined);
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/services/ride-point-admin-1', {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ status: 'COMPLETED' }),
      }),
      environment.env,
      { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
      '/admin/services/ride-point-admin-1',
      { settlePointRideCompletion, afterRideCompleted },
    );

    expect(response?.status).toBe(200);
    expect(settlePointRideCompletion).toHaveBeenCalledWith('ride-point-admin-1', 20);
    expect(environment.batches[0]?.map(({ sql }) => sql)).toEqual(
      expect.arrayContaining([
        expect.stringContaining('UPDATE "PaymentTransaction"'),
        expect.stringContaining('UPDATE "PointPayment"'),
        expect.stringContaining('"paymentMethod"=?'),
        expect.stringContaining('INSERT INTO "PaymentTransaction"'),
      ]),
    );
    expect(afterRideCompleted).toHaveBeenCalledWith('ride-point-admin-1', {
      ...settlement,
    });
    expect(environment.statements.some(({ sql, values }) =>
      sql.includes('INSERT INTO "AuditLog"') &&
      values.includes('SERVICE_UPDATED_STATUS') &&
      String(values[5]).includes('paymentSettlement'),
    )).toBe(true);
  });

  it('does not complete a Point ride through support without confirmed cancellation handling', async () => {
    const environment = createAdminEnvironment({
      serviceRequest: {
        id: 'ride-point-admin-2',
        status: 'IN_PROGRESS',
        finalAmount: 20,
        title: 'Viagem de teste',
        paymentMethod: 'MERCADOPAGO_POINT',
        paymentStatus: 'PENDING',
      },
    });
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/services/ride-point-admin-2', {
        method: 'PATCH',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ status: 'COMPLETED' }),
      }),
      environment.env,
      { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
      '/admin/services/ride-point-admin-2',
    );

    expect(response?.status).toBe(503);
    expect(environment.batches).toHaveLength(0);
    expect(environment.statements).toHaveLength(0);
  });

  it('archives a ride without deleting history or changing financial balances', async () => {
    const environment = createAdminEnvironment({
      serviceRequest: {
        id: 'ride-1',
        archivedAt: null,
        status: 'COMPLETED',
        clientId: 'client-1',
        providerId: 'provider-1',
      },
    });
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/services/ride-1/archive', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ reason: 'Solicitação administrativa' }),
      }),
      environment.env,
      { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
      '/admin/services/ride-1/archive',
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({ archived: true });
    expect(environment.statements.some(({ sql }) => sql.includes('DELETE FROM'))).toBe(false);
    expect(environment.statements.some(({ sql }) =>
      sql.includes('UPDATE "User"') && sql.includes('pendingCancellationFee'),
    )).toBe(false);
    expect(environment.statements.some(({ sql, values }) =>
      sql.includes('UPDATE "ServiceRequest"') &&
      sql.includes('archivedAt') &&
      typeof values[0] === 'string',
    )).toBe(true);
  });

  it('lists pending merchant and business details for platform admins', async () => {
    const environment = createAdminEnvironment({
      rows: [{
        id: 'request-1',
        userId: 'merchant-1',
        userName: 'Comerciante',
        userEmail: 'merchant@example.com',
        userPhone: '999999999',
        storeName: 'O Fumaça - Beira Rio',
        storeAddress: 'Av. Dorgival Pinheiro de Sousa, 382',
        storePhone: '999999999',
        status: 'PENDING',
        createdAt: '2026-11-26T00:00:00.000Z',
      }],
    });
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/store-link-requests?status=PENDING'),
      environment.env,
      { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
      '/admin/store-link-requests',
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      data: [{
        id: 'request-1',
        userName: 'Comerciante',
        storeName: 'O Fumaça - Beira Rio',
        status: 'PENDING',
      }],
    });
  });

  it('does not approve when the requested store cannot be assigned', async () => {
    const environment = createAdminEnvironment({
      linkRequest: { id: 'request-1', status: 'PENDING' },
      batchChanges: [0, 0],
    });
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/store-link-requests/request-1/approve', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ storeId: 'store-1' }),
      }),
      environment.env,
      { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
      '/admin/store-link-requests/request-1/approve',
    );

    expect(response?.status).toBe(409);
    expect(environment.batches).toHaveLength(1);
    expect(environment.statements).toHaveLength(0);
  });

  it('marks an existing linked professional store as a service provider', async () => {
    const environment = createAdminEnvironment({
      linkRequest: {
        id: 'request-1',
        status: 'PENDING',
        requestType: 'LINK',
        sourcePlaceId: 'place-1',
        businessCategoryId: 'service_professional',
        professionCodesJson: '[]',
      },
    });
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/store-link-requests/request-1/approve', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({}),
      }),
      environment.env,
      { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
      '/admin/store-link-requests/request-1/approve',
    );

    expect(response?.status).toBe(200);
    const categoryUpdate = environment.batches[0]?.find(({ sql }) =>
      sql.includes('UPDATE "Store"'),
    );
    expect(categoryUpdate?.values).toEqual([
      'service_professional',
      expect.any(String),
      'managed-store-1',
    ]);
  });

  it('stores only city-level location for a newly approved professional', async () => {
    const environment = createAdminEnvironment({
      linkRequest: {
        id: 'request-1',
        status: 'PENDING',
        requestType: 'CREATE',
        mapboxPlaceId: 'mapbox-place-1',
        latitude: -5.53,
        longitude: -47.49,
        businessCategoryId: 'service_professional',
        businessProfileJson: '{}',
        capabilitiesJson: '["appointments"]',
        professionCodesJson: '[]',
        storeName: 'Profissional local',
        storeAddress: 'Rua privada, 123',
        placeCity: 'Imperatriz',
        placeState: 'MA',
      },
      businessCategory: { id: 'service_professional', groupName: 'Serviços' },
      importedPlaceByMapboxId: null,
      importedPlace: null,
      existingStore: null,
    });
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/store-link-requests/request-1/approve', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({}),
      }),
      environment.env,
      { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
      '/admin/store-link-requests/request-1/approve',
    );

    expect(response?.status).toBe(200);
    const placeInsert = environment.batches[0]?.find(({ sql }) =>
      sql.includes('INSERT OR IGNORE INTO "ImportedPlace"'),
    );
    expect(placeInsert?.values).toEqual([
      expect.any(String),
      'mapbox-place-1',
      'Profissional local',
      'Imperatriz, MA',
      null,
      'Imperatriz',
      'MA',
      null,
      0,
      0,
      'service_professional',
      undefined,
      'merchant_onboarding',
      'Imperatriz-MA',
      expect.any(String),
      expect.any(String),
    ]);
  });

  it('creates a managed store and links the requester when approving a selected place without a store record', async () => {
    const environment = createAdminEnvironment({
      linkRequest: {
        id: 'request-1',
        status: 'PENDING',
        requestType: 'CREATE',
        sourcePlaceId: 'place-1',
        businessCategoryId: 'fast_food',
        businessProfileJson: '{"delivery_radius_km":5}',
        capabilitiesJson: '["products","orders","pickup","delivery"]',
        professionCodesJson: '[]',
        storeName: 'O Fumaça - Vila Lobão',
        storeAddress: 'Av. Dorgival Pinheiro de Sousa, 382',
        storePhone: '999999999',
        placeCity: 'Imperatriz',
        placeState: 'MA',
      },
      businessCategory: { id: 'fast_food', groupName: 'Alimentação' },
      importedPlace: { id: 'place-1', active: 1 },
      existingStore: null,
    });
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/store-link-requests/request-1/approve', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({ storeId: 'place-1' }),
      }),
      environment.env,
      { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
      '/admin/store-link-requests/request-1/approve',
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      id: 'request-1',
      status: 'APPROVED',
      storeId: 'place-1',
      requestType: 'CREATE',
    });
    const statements = environment.batches[0] ?? [];
    expect(statements.some(({ sql }) => sql.includes('INSERT OR IGNORE INTO "Store"'))).toBe(true);
    expect(statements.some(({ sql }) =>
      sql.includes('INSERT OR IGNORE INTO "StoreAdmin"') &&
      sql.includes('NOT EXISTS'),
    )).toBe(true);
    expect(statements.some(({ sql }) => sql.includes('UPDATE "StoreLinkRequest"'))).toBe(true);
  });

  it('rejects malformed capabilities before creating an onboarding store', async () => {
    const environment = createAdminEnvironment({
      linkRequest: {
        id: 'request-1',
        status: 'PENDING',
        requestType: 'CREATE',
        capabilitiesJson: '{invalid',
      },
    });
    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/store-link-requests/request-1/approve', {
        method: 'POST',
        headers: { 'Content-Type': 'application/json' },
        body: JSON.stringify({}),
      }),
      environment.env,
      { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
      '/admin/store-link-requests/request-1/approve',
    );

    expect(response?.status).toBe(409);
    expect(await response!.json()).toMatchObject({
      error: 'As capacidades da loja estão inválidas',
    });
    expect(environment.batches).toHaveLength(0);
  });

  it('includes cancellation outcomes and proposals with their stage in ride operations', async () => {
    const environment = createAdminEnvironment({
      cancellationActivities: [{
        id: 'ride-1',
        title: 'Viagem de teste',
        serviceStatus: 'IN_PROGRESS',
        clientId: 'client-1',
        cancelledBy: null,
        cancellationReason: null,
        createdAt: '2026-12-16T12:00:00.000Z',
        updatedAt: '2026-12-16T12:10:00.000Z',
        driverAcceptedAt: '2026-12-16T12:01:00.000Z',
        driverMovedAt: '2026-12-16T12:02:00.000Z',
        arrivedAt: '2026-12-16T12:05:00.000Z',
        pinVerifiedAt: null,
        clientName: 'Passageiro',
        driverUserId: 'driver-1',
        providerName: 'Motorista',
        proposalId: 'proposal-1',
        proposalStatus: 'PROVIDER_APPROVAL_PENDING',
        proposalReason: 'Passageiro pediu desembarque antecipado',
        proposalType: 'EARLY_DROPOFF',
        proposalUpdatedAt: '2026-12-16T12:10:00.000Z',
      }, {
        id: 'ride-2',
        title: 'Viagem cancelada',
        serviceStatus: 'CANCELLED',
        clientId: 'client-2',
        cancelledBy: 'driver-2',
        cancellationReason: 'Motorista indisponível',
        createdAt: '2026-12-16T11:00:00.000Z',
        updatedAt: '2026-12-16T11:05:00.000Z',
        driverAcceptedAt: '2026-12-16T11:01:00.000Z',
        driverMovedAt: '2026-12-16T11:02:00.000Z',
        arrivedAt: '2026-12-16T11:04:00.000Z',
        pinVerifiedAt: null,
        clientName: 'Outro passageiro',
        driverUserId: 'driver-2',
        providerName: 'Outro motorista',
        proposalId: null,
        proposalStatus: null,
        proposalReason: null,
        proposalType: null,
        proposalUpdatedAt: null,
      }],
    });

    const response = await handleAdminRequest(
      new Request('https://api.example/api/v1/admin/ride-operations?days=7'),
      environment.env,
      { id: 'admin-1', role: 'ADMIN', sessionVersion: 0 },
      '/admin/ride-operations',
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      cancellations: [{
        id: 'proposal-1',
        serviceId: 'ride-1',
        type: 'PROPOSAL',
        status: 'PROVIDER_APPROVAL_PENDING',
        initiator: 'PASSENGER',
        reason: 'Passageiro pediu desembarque antecipado',
        stage: 'IN_PROGRESS',
        clientName: 'Passageiro',
        providerName: 'Motorista',
      }, {
        id: 'ride-2',
        serviceId: 'ride-2',
        type: 'CANCELLATION',
        status: 'CANCELLED',
        initiator: 'DRIVER',
        reason: 'Motorista indisponível',
        stage: 'ARRIVED',
      }],
    });
  });
});
