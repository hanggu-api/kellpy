import { describe, it, expect, vi, beforeEach, afterEach } from 'vitest';
const { findFirst } = vi.hoisted(() => ({ findFirst: vi.fn() }));
vi.mock('./prisma', () => ({ prisma: { homeLayout: { findFirst } } }));
import { defaultLayout, getHomeLayout, getScreenLayout, HOME_BLOCK_TYPES, invalidateLayoutCache, OFFER_MODAL_LIMITS } from './home_layout';

describe('home_layout (Server-Driven UI)', () => {
  beforeEach(() => {
    vi.resetModules();
    invalidateLayoutCache();
    findFirst.mockReset();
  });
  afterEach(() => {
    vi.restoreAllMocks();
  });

  it('monta o layout padrão do passageiro em ordem', () => {
    const layout = defaultLayout('CLIENT');
    expect(layout.source).toBe('default');
    expect(layout.key).toBe('client_home');
    const orders = layout.blocks.map((b) => b.order);
    expect([...orders].sort((a, b) => a - b)).toEqual(orders);
  });

  it('oferece carro e moto no passageiro e toggle no motorista', () => {
    const rideOptions = defaultLayout('CLIENT').blocks.find(
      (b) => b.type === 'ride_options',
    );
    const options = rideOptions?.props.options as Array<{ key: string }>;
    expect(options.map((o) => o.key)).toEqual(['carro', 'moto']);

    const providerTypes = defaultLayout('PROVIDER').blocks.map((b) => b.type);
    expect(providerTypes).toContain('availability_toggle');
    expect(providerTypes).toContain('offer_feed');
  });

  it('loads the audience home key instead of a newer screen layout', async () => {
    findFirst.mockResolvedValueOnce({
      id: 'client-home',
      key: 'client_home',
      title: 'Home do passageiro',
      version: 1,
      updatedAt: new Date('2026-10-01T18:15:37.000Z'),
      blocks: [
        { id: 'destination', type: 'destination', order: 10, enabled: true, props: {}, visibleWhen: {} },
        { id: 'route', type: 'route_summary', order: 20, enabled: true, props: {}, visibleWhen: {} },
        { id: 'rides', type: 'ride_options', order: 30, enabled: true, props: {}, visibleWhen: {} },
        { id: 'payment', type: 'payment_selector', order: 40, enabled: true, props: {}, visibleWhen: {} },
      ],
    });

    const layout = await getHomeLayout('CLIENT');

    expect(findFirst).toHaveBeenCalledWith(expect.objectContaining({
      where: { key: 'client_home', active: true, audience: { in: ['CLIENT', 'BOTH'] } },
    }));
    expect(layout.key).toBe('client_home');
    expect(layout.blocks.map((block) => block.type)).toEqual([
      'destination', 'route_summary', 'ride_options', 'payment_selector',
    ]);
  });

  it('loads a document-backed screen layout even without legacy blocks', async () => {
    const document = {
      type: 'column',
      props: { crossAxisAlignment: 'stretch' },
      children: [
        { type: 'native_slot', props: { name: 'native_content' } },
      ],
    };
    findFirst.mockResolvedValueOnce({
      id: 'client-food',
      key: 'client_food',
      title: 'Comida por perto',
      version: 3,
      updatedAt: new Date('2026-10-01T18:15:37.000Z'),
      document,
      blocks: [],
    });

    const layout = await getScreenLayout('client_food');

    expect(layout.source).toBe('db');
    expect(layout.document).toEqual(document);
    expect(layout.blocks).toEqual([]);
  });

  it('esconde blocos de pagamento até existir destino', () => {
    const payment = defaultLayout('CLIENT').blocks.find(
      (b) => b.type === 'payment_selector',
    );
    expect(payment?.visibleWhen).toEqual({ requiresDestination: true });
  });

  it('publica os tipos de bloco suportados', () => {
    expect(HOME_BLOCK_TYPES).toContain('ride_options');
    expect(HOME_BLOCK_TYPES).toContain('banner');
    expect(HOME_BLOCK_TYPES).toContain('map_appearance');
  });

  it('expõe a aparência do mapa como configuração do painel administrativo', () => {
    const mapBlock = defaultLayout('CLIENT').blocks.find((b) => b.type === 'map_appearance');
    expect(mapBlock).toBeDefined();
    expect(mapBlock?.props).toMatchObject({
      originIcon: 'trip_origin_rounded',
      originColor: '#FF3D65',
      destinationIcon: 'flag_rounded',
      destinationColor: '#4B67CA',
      routeColor: '#FF3D65',
      routeWidth: 5,
    });
  });

  it('oferece o modal de oferta com card 60% e mapa 40% (6 x 4)', () => {
    const modal = defaultLayout('PROVIDER').blocks.find(
      (b) => b.type === 'offer_modal',
    );
    expect(modal).toBeDefined();
    expect(modal?.props.mapFlex).toBe(4);
    expect(modal?.props.cardFlex).toBe(6);
    expect(modal?.props.cardAtTop).toBe(false);
    expect(modal?.props.declineWidth).toBe(110);
    expect(modal?.props.buttonHeight).toBe(54);
  });

  it('limita os pesos do modal para nao quebrar o Column do app', () => {
    expect(OFFER_MODAL_LIMITS.mapFlex).toEqual({ min: 1, max: 12, default: 4 });
    expect(OFFER_MODAL_LIMITS.cardFlex).toEqual({ min: 1, max: 12, default: 6 });
    expect(OFFER_MODAL_LIMITS.declineWidth).toEqual({ min: 60, max: 200, default: 110 });
    expect(OFFER_MODAL_LIMITS.buttonHeight).toEqual({ min: 40, max: 80, default: 54 });
  });

  it('includes disabled blocks only in the admin layout payload', async () => {
    const updatedAt = new Date('2026-09-27T12:00:00Z');
    findFirst
      .mockResolvedValueOnce({
        id: 'layout-1', key: 'client_home', title: 'Home', version: 2, updatedAt,
        blocks: [{ id: 'hidden', type: 'banner', order: 10, enabled: false, title: 'Hidden', props: {}, visibleWhen: {} }],
      })
      .mockResolvedValueOnce({
        id: 'layout-1', key: 'client_home', title: 'Home', version: 2, updatedAt,
        blocks: [{ id: 'active', type: 'banner', order: 20, enabled: true, title: 'Active', props: {}, visibleWhen: {} }],
      });

    const adminLayout = await getHomeLayout('CLIENT', true);
    const appLayout = await getHomeLayout('CLIENT');

    expect(adminLayout.blocks).toHaveLength(1);
    expect(adminLayout.blocks[0]).toMatchObject({ id: 'hidden', enabled: false });
    expect(appLayout.blocks).toHaveLength(1);
    expect(appLayout.blocks[0]).not.toHaveProperty('enabled');
    expect(findFirst).toHaveBeenNthCalledWith(1, expect.objectContaining({
      include: { blocks: { orderBy: { order: 'asc' } } },
    }));
    expect(findFirst).toHaveBeenNthCalledWith(2, expect.objectContaining({
      include: { blocks: { where: { enabled: true }, orderBy: { order: 'asc' } } },
    }));
  });
});
