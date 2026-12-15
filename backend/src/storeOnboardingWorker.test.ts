import { describe, expect, it } from 'vitest';
import { handleStoreOnboardingRequest } from './storeOnboardingWorker';

function createEnvironment(
  options: {
    categories?: Array<Record<string, unknown>>;
    category?: Record<string, unknown> | null;
    professions?: Array<Record<string, unknown>>;
    serviceOfferings?: Array<Record<string, unknown>>;
  } = {},
) {
  let queries = 0;
  let writes = 0;
  const statements: Array<{ sql: string; values: unknown[] }> = [];
  const env = {
    DB: {
      prepare(sql: string) {
        queries += 1;
        let values: unknown[] = [];
        return {
          bind(...parameters: unknown[]) {
            values = parameters;
            return this;
          },
          async all() {
            if (sql.includes('FROM "ServiceOffering"')) {
              return { results: options.serviceOfferings ?? [] };
            }
            if (sql.includes('FROM "ServiceProfession"')) {
              return { results: options.professions ?? [] };
            }
            return { results: options.categories ?? [] };
          },
          async first() {
            return sql.includes('FROM "StoreBusinessCategory"')
              ? options.category ?? null
              : null;
          },
          async run() {
            writes += 1;
            statements.push({ sql, values });
            return { meta: { changes: 1 } };
          },
        };
      },
    },
  } as never;
  return {
    env,
    get queries() { return queries; },
    get writes() { return writes; },
    statements,
  };
}

function jsonResponse(body: unknown, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

describe('merchant store onboarding routes', () => {
  it('returns the business catalog with parsed capabilities and questions', async () => {
    const environment = createEnvironment({
      categories: [{
        id: 'bricklayer',
        name: 'Pedreiro e reformas',
        groupName: 'Serviços residenciais',
        searchTerms: 'obra pedreiro reforma reboco',
        sortOrder: 50,
        templateId: 'home_service',
        templateName: 'Serviços no endereço do cliente',
        capabilitiesJson: '["quotes","at_home"]',
        questionsJson: '[{"key":"attendance_modes","type":"choice"}]',
      }],
    });

    const response = await handleStoreOnboardingRequest(
      new Request(
        'https://api.example/api/v1/provider/store-onboarding/catalog',
      ),
      environment.env,
      '/provider/store-onboarding/catalog',
      { id: 'provider-1', role: 'PROVIDER' },
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      categories: [{
        id: 'bricklayer',
        template: {
          capabilities: ['quotes', 'at_home'],
          questions: [{ key: 'attendance_modes', type: 'choice' }],
        },
      }],
    });
    expect(environment.queries).toBe(1);
  });

  it('rejects invalid onboarding input before querying or writing', async () => {
    const environment = createEnvironment();
    const response = await handleStoreOnboardingRequest(
      new Request(
        'https://api.example/api/v1/provider/store-onboarding/requests',
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ storeName: 'Loja sem endereço' }),
        },
      ),
      environment.env,
      '/provider/store-onboarding/requests',
      { id: 'provider-1', role: 'PROVIDER' },
      jsonResponse,
    );

    expect(response?.status).toBe(400);
    expect(environment.queries).toBe(0);
    expect(await response!.json()).toMatchObject({
      error: 'Confira os dados do cadastro da loja.',
    });
  });

  it('creates a pending onboarding request from validated service profile data', async () => {
    const environment = createEnvironment({
      category: {
        id: 'bricklayer',
        groupName: 'Serviços residenciais',
        capabilitiesJson: '["quotes","at_home"]',
        questionsJson:
          '[{"key":"attendance_modes","type":"multi_choice","required":true,"options":[{"value":"at_customer","label":"Cliente"}]},{"key":"service_radius_km","type":"number","required":true,"capability":"at_home","min":1,"max":150}]',
      },
    });
    const response = await handleStoreOnboardingRequest(
      new Request(
        'https://api.example/api/v1/provider/store-onboarding/requests',
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            storeName: 'Reformas do João',
            storeAddress: 'Rua Principal, 10',
            storePhone: '(99) 99999-9999',
            mapboxPlaceId: 'mapbox-place-123',
            latitude: -5.52,
            longitude: -47.48,
            businessCategoryId: 'bricklayer',
            capabilities: ['quotes', 'at_home'],
            businessProfile: {
              attendance_modes: ['at_customer'],
              service_radius_km: 25,
            },
          }),
        },
      ),
      environment.env,
      '/provider/store-onboarding/requests',
      { id: 'provider-1', role: 'PROVIDER' },
      jsonResponse,
    );

    expect(response?.status).toBe(201);
    expect(await response!.json()).toMatchObject({
      storeName: 'Reformas do João',
      requestType: 'CREATE',
      businessCategoryId: 'bricklayer',
      capabilities: ['quotes', 'at_home'],
      status: 'PENDING',
    });
    expect(environment.writes).toBe(1);
    const insert = environment.statements[0]!;
    expect(insert.values).toHaveLength((insert.sql.match(/\?/g) ?? []).length);
  });

  it('submits a lanchonete with delivery capabilities and radius', async () => {
    const environment = createEnvironment({
      category: {
        id: 'fast_food',
        groupName: 'Alimentação',
        capabilitiesJson: '["products","orders","pickup","delivery"]',
        questionsJson:
          '[{"key":"delivery_radius_km","type":"number","required":true,"capability":"delivery","min":1,"max":100}]',
      },
    });
    const response = await handleStoreOnboardingRequest(
      new Request(
        'https://api.example/api/v1/provider/store-onboarding/requests',
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            storeName: 'O Fumaça',
            storeAddress: 'Av. Dorgival Pinheiro de Sousa, Imperatriz - MA',
            storePhone: '99999999999',
            mapboxPlaceId: 'mapbox-place-123',
            latitude: -5.52,
            longitude: -47.48,
            businessCategoryId: 'fast_food',
            capabilities: ['products', 'orders', 'pickup', 'delivery'],
            businessProfile: { delivery_radius_km: 5 },
            professionCodes: [],
          }),
        },
      ),
      environment.env,
      '/provider/store-onboarding/requests',
      { id: 'provider-1', role: 'STORE_OWNER' },
      jsonResponse,
    );

    expect(response?.status).toBe(201);
    expect(environment.writes).toBe(1);
    expect(environment.statements[0]?.values).toHaveLength(
      environment.statements[0]?.sql.match(/\?/g)?.length,
    );
  });

  it('requires active CBO professions and persists up to five on professional onboarding', async () => {
    const environment = createEnvironment({
      category: {
        id: 'service_professional',
        groupName: 'Profissionais',
        capabilitiesJson: '["quotes","appointments"]',
        questionsJson: '[]',
      },
      professions: [{ cboCode: '715210' }, { cboCode: '715215' }],
    });
    const response = await handleStoreOnboardingRequest(
      new Request(
        'https://api.example/api/v1/provider/store-onboarding/requests',
        {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            storeName: 'Profissional autônomo',
            storeAddress: 'Rua Principal, 10',
            storePhone: '999999999',
            mapboxPlaceId: 'mapbox-place-123',
            latitude: -5.52,
            longitude: -47.48,
            businessCategoryId: 'service_professional',
            capabilities: ['quotes'],
            businessProfile: {},
            professionCodes: ['715210', '715215'],
          }),
        },
      ),
      environment.env,
      '/provider/store-onboarding/requests',
      { id: 'provider-1', role: 'PROVIDER' },
      jsonResponse,
    );

    expect(response?.status).toBe(201);
    expect(await response!.json()).toMatchObject({
      professionCodes: ['715210', '715215'],
      businessCategoryId: 'service_professional',
    });
    expect(environment.writes).toBe(1);
  });

  it('searches professions only for authenticated clients or providers', async () => {
    const environment = createEnvironment({
      professions: [{
        cboCode: '715210',
        title: 'Pedreiro',
        familyCode: '7152',
        familyName: 'Trabalhadores de estruturas de alvenaria',
      }],
    });
    const response = await handleStoreOnboardingRequest(
      new Request('https://api.example/api/v1/client/service-professions?q=pedreiro'),
      environment.env,
      '/client/service-professions',
      { id: 'client-1', role: 'CLIENT' },
      jsonResponse,
    );
    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      professions: [{ code: '715210', title: 'Pedreiro' }],
    });
  });

  it('searches services and returns their matching profession', async () => {
    const environment = createEnvironment({
      serviceOfferings: [{
        id: 'ac-split-installation',
        title: 'Instalação de ar-condicionado split',
        professionCode: '911205',
        professionTitle:
          'Mecânico de manutenção e instalação de aparelhos de climatização e refrigeração',
      }],
    });
    const response = await handleStoreOnboardingRequest(
      new Request(
        'https://api.example/api/v1/client/service-offerings?q=instalacao%20arcodincinado',
      ),
      environment.env,
      '/client/service-offerings',
      { id: 'client-1', role: 'CLIENT' },
      jsonResponse,
    );

    expect(response?.status).toBe(200);
    expect(await response!.json()).toMatchObject({
      services: [{
        id: 'ac-split-installation',
        title: 'Instalação de ar-condicionado split',
        professionCode: '911205',
      }],
    });
  });

  it('denies the catalog to users without a provider role', async () => {
    const environment = createEnvironment();
    const response = await handleStoreOnboardingRequest(
      new Request(
        'https://api.example/api/v1/provider/store-onboarding/catalog',
      ),
      environment.env,
      '/provider/store-onboarding/catalog',
      { id: 'customer-1', role: 'CUSTOMER' },
      jsonResponse,
    );

    expect(response?.status).toBe(403);
    expect(environment.queries).toBe(0);
  });
});
