import { lazy, Suspense, useEffect, useMemo, useRef, useState } from 'react';
import { useLocation, useNavigate, useParams } from 'react-router-dom';
import { api, getToken, getTokenRole } from '../api';
import type { DeliveryCoordinate } from '../components/DeliveryMapPicker';
import './PublicStorefront.css';

const DeliveryMapPicker = lazy(() => import('../components/DeliveryMapPicker'));

type StoreProduct = {
  id: string;
  name: string;
  description: string;
  priceCents: number;
  imageUrl: string | null;
  featured: boolean;
  categoryId: string | null;
  category: string | null;
};

type Storefront = {
  name: string;
  description: string | null;
  heroImage: string | null;
  coverImage: string | null;
  deliveryEnabled: boolean;
  categories: Array<{ id: string; name: string }>;
  products: StoreProduct[];
};

type DeliveryQuote = {
  id: string;
  deliveryAddress: string;
  deliveryFeeCents: number;
  deliveryDistanceMeters: number | null;
  expiresAt: string;
};

type OrderReceipt = {
  id: string;
  status: string;
  totalCents: number;
  deliveryFeeCents: number;
  paymentMethod: string;
  paymentStatus: string;
};

const money = (cents: number) =>
  new Intl.NumberFormat('pt-BR', {
    style: 'currency',
    currency: 'BRL',
  }).format(cents / 100);

const pageStyle = {
  minHeight: '100vh',
  background: '#f7f7f5',
  color: '#20231f',
  fontFamily: 'system-ui, sans-serif',
} as const;

export default function PublicStorefront() {
  const { slug = '' } = useParams<{ slug: string }>();
  const location = useLocation();
  const navigate = useNavigate();
  const [store, setStore] = useState<Storefront | null>(null);
  const [loading, setLoading] = useState(true);
  const [loadError, setLoadError] = useState<string | null>(null);
  const [quantities, setQuantities] = useState<Record<string, number>>({});
  const [address, setAddress] = useState('');
  const [deliveryLocation, setDeliveryLocation] = useState<DeliveryCoordinate | null>(null);
  const [locatingAddress, setLocatingAddress] = useState(false);
  const [mapPickerOpen, setMapPickerOpen] = useState(false);
  const [notes, setNotes] = useState('');
  const [quote, setQuote] = useState<DeliveryQuote | null>(null);
  const [quoting, setQuoting] = useState(false);
  const [submitting, setSubmitting] = useState(false);
  const [checkoutError, setCheckoutError] = useState<string | null>(null);
  const [receipt, setReceipt] = useState<OrderReceipt | null>(null);
  const addressInput = useRef<HTMLTextAreaElement>(null);

  useEffect(() => {
    let active = true;
    setLoading(true);
    setLoadError(null);
    api.get<Storefront>(`/stores/${encodeURIComponent(slug)}`)
      .then((data) => {
        if (active) setStore(data);
      })
      .catch(() => {
        if (active) setLoadError('Não foi possível carregar o cardápio desta loja.');
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => {
      active = false;
    };
  }, [slug]);

  useEffect(() => {
    const checkout = location.state?.checkout;
    if (
      !checkout ||
      typeof checkout !== 'object' ||
      checkout.slug !== slug
    ) {
      return;
    }
    const recovery = checkout as {
      slug: string;
      quantities?: Record<string, number>;
      address?: string;
      deliveryLocation?: DeliveryCoordinate | null;
      notes?: string;
    };
    if (recovery.quantities) setQuantities(recovery.quantities);
    if (typeof recovery.address === 'string') setAddress(recovery.address);
    if (recovery.deliveryLocation) setDeliveryLocation(recovery.deliveryLocation);
    if (typeof recovery.notes === 'string') setNotes(recovery.notes);
    navigate(location.pathname, { replace: true, state: null });
  }, [location.key, location.pathname, location.state, navigate, slug]);

  const selectedProducts = useMemo(
    () => Object.entries(quantities)
      .filter(([, quantity]) => quantity > 0)
      .flatMap(([productId, quantity]) => {
        const product = store?.products.find((item) => item.id === productId);
        return product ? [{ product, quantity }] : [];
      }),
    [quantities, store],
  );
  const subtotalCents = selectedProducts.reduce(
    (total, item) => total + item.product.priceCents * item.quantity,
    0,
  );

  function requireClientLogin() {
    navigate('/login', {
      state: {
        returnTo: location.pathname,
        checkout: { slug, quantities, address, deliveryLocation, notes },
      },
    });
  }

  function changeQuantity(productId: string, delta: number) {
    setQuantities((current) => ({
      ...current,
      [productId]: Math.max(0, (current[productId] ?? 0) + delta),
    }));
    setReceipt(null);
  }

  async function setAddressFromLocation(position: DeliveryCoordinate) {
    if (!getToken() || getTokenRole() !== 'CLIENT') {
      requireClientLogin();
      return;
    }
    setLocatingAddress(true);
    setCheckoutError(null);
    try {
      const params = new URLSearchParams({
        lat: String(position.lat),
        lng: String(position.lng),
      });
      const result = await api.get<{ address: string }>(`/geo/reverse?${params}`);
      if (!result.address?.trim()) {
        throw new Error('Não foi possível identificar o endereço deste local.');
      }
      setDeliveryLocation(position);
      setAddress(result.address);
      setQuote(null);
    } catch (error) {
      setCheckoutError(error instanceof Error ? error.message : 'Não foi possível localizar o endereço.');
    } finally {
      setLocatingAddress(false);
    }
  }

  function captureCurrentLocation() {
    if (!getToken() || getTokenRole() !== 'CLIENT') {
      requireClientLogin();
      return;
    }
    if (!navigator.geolocation) {
      setCheckoutError('Este navegador não permite acessar a localização.');
      return;
    }
    setLocatingAddress(true);
    setCheckoutError(null);
    navigator.geolocation.getCurrentPosition(
      (position) => {
        void setAddressFromLocation({
          lat: position.coords.latitude,
          lng: position.coords.longitude,
        });
      },
      (error) => {
        setLocatingAddress(false);
        setCheckoutError(
          error.code === error.PERMISSION_DENIED
            ? 'Permita o acesso à localização para usar este recurso.'
            : 'Não foi possível obter sua localização. Tente novamente ou informe o endereço.',
        );
      },
      { enableHighAccuracy: true, timeout: 10000, maximumAge: 60000 },
    );
  }

  function chooseAnotherAddress() {
    setDeliveryLocation(null);
    setQuote(null);
    setCheckoutError(null);
    addressInput.current?.focus();
  }

  function openDeliveryMap() {
    if (!getToken() || getTokenRole() !== 'CLIENT') {
      requireClientLogin();
      return;
    }
    setMapPickerOpen(true);
  }

  async function calculateDelivery() {
    if (!getToken() || getTokenRole() !== 'CLIENT') {
      requireClientLogin();
      return;
    }
    if (!address.trim()) {
      setCheckoutError('Informe o endereço para calcular a entrega.');
      return;
    }
    setQuoting(true);
    setCheckoutError(null);
    try {
      const result = await api.post<DeliveryQuote>(
        `/stores/${encodeURIComponent(slug)}/delivery-quotes`,
        { deliveryAddress: address.trim() },
      );
      setQuote(result);
    } catch (error) {
      setQuote(null);
      setCheckoutError(error instanceof Error ? error.message : 'Não foi possível calcular a entrega.');
    } finally {
      setQuoting(false);
    }
  }

  async function placeOrder() {
    if (!selectedProducts.length) {
      setCheckoutError('Adicione ao menos um item à sacola.');
      return;
    }
    if (!getToken() || getTokenRole() !== 'CLIENT') {
      requireClientLogin();
      return;
    }
    if (!quote || quote.deliveryAddress !== address.trim()) {
      setCheckoutError('Calcule a taxa de entrega para este endereço antes de pedir.');
      return;
    }

    setSubmitting(true);
    setCheckoutError(null);
    try {
      const result = await api.post<OrderReceipt>(
        `/stores/${encodeURIComponent(slug)}/orders`,
        {
          items: selectedProducts.map(({ product, quantity }) => ({
            productId: product.id,
            quantity,
          })),
          deliveryMethod: 'DELIVERY',
          paymentMethod: 'CASH_ON_DELIVERY',
          deliveryAddress: address.trim(),
          deliveryQuoteId: quote.id,
          notes: notes.trim(),
        },
        { 'Idempotency-Key': crypto.randomUUID() },
      );
      setReceipt(result);
      setQuantities({});
      setQuote(null);
    } catch (error) {
      setCheckoutError(error instanceof Error ? error.message : 'Não foi possível enviar o pedido.');
    } finally {
      setSubmitting(false);
    }
  }

  if (loading) {
    return <main style={{ ...pageStyle, display: 'grid', placeItems: 'center' }}>Carregando loja…</main>;
  }
  if (loadError || !store) {
    return (
      <main style={{ ...pageStyle, display: 'grid', placeItems: 'center', padding: 24 }}>
        <p role="alert">{loadError ?? 'Loja não encontrada.'}</p>
      </main>
    );
  }

  const cover = store.coverImage ?? store.heroImage;
  const categories = store.categories.length
    ? store.categories
    : [{ id: 'all', name: 'Cardápio' }];
  const amount = selectedProducts.length
    ? subtotalCents + (quote?.deliveryFeeCents ?? 0)
    : 0;

  return (
    <main style={pageStyle}>
      <header style={{ maxWidth: 1120, margin: '0 auto', padding: '22px 20px 12px' }}>
        {cover && (
          <img
            src={cover}
            alt={`Capa de ${store.name}`}
            style={{ width: '100%', height: 260, objectFit: 'cover', borderRadius: 18 }}
          />
        )}
        <div style={{ padding: '18px 4px' }}>
          <p style={{ margin: '0 0 6px', color: '#59734c', fontWeight: 700 }}>ENTREGA DA LOJA</p>
          <h1 style={{ margin: 0, fontSize: 32 }}>{store.name}</h1>
          {store.description && <p style={{ color: '#62675f' }}>{store.description}</p>}
        </div>
      </header>

      <div
        className="public-store-layout"
        style={{ maxWidth: 1120, margin: '0 auto', padding: '0 20px 48px' }}
      >
        <section>
          {categories.map((category) => {
            const products = store.products.filter(
              (product) =>
                category.id === 'all' ||
                product.categoryId === category.id ||
                product.category === category.name,
            );
            if (!products.length) return null;
            return (
              <div key={category.id} style={{ marginBottom: 28 }}>
                <h2 style={{ fontSize: 21 }}>{category.name}</h2>
                <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fill, minmax(215px, 1fr))', gap: 14 }}>
                  {products.map((product) => (
                    <article
                      key={product.id}
                      style={{
                        background: '#fff',
                        border: '1px solid #e8e9e4',
                        borderRadius: 16,
                        overflow: 'hidden',
                      }}
                    >
                      {product.imageUrl && (
                        <img
                          src={product.imageUrl}
                          alt={product.name}
                          loading="lazy"
                          style={{ width: '100%', height: 150, objectFit: 'cover' }}
                        />
                      )}
                      <div style={{ padding: 15 }}>
                        <h3 style={{ margin: '0 0 6px', fontSize: 17 }}>{product.name}</h3>
                        {product.description && (
                          <p style={{ minHeight: 36, margin: '0 0 12px', color: '#697067', fontSize: 13 }}>
                            {product.description}
                          </p>
                        )}
                        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 8 }}>
                          <strong>{money(product.priceCents)}</strong>
                          <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                            {quantities[product.id] > 0 && (
                              <>
                                <button type="button" aria-label={`Remover ${product.name}`} onClick={() => changeQuantity(product.id, -1)}>−</button>
                                <span>{quantities[product.id]}</span>
                              </>
                            )}
                            <button
                              type="button"
                              aria-label={`Adicionar ${product.name}`}
                              onClick={() => changeQuantity(product.id, 1)}
                              style={{ border: 0, borderRadius: 10, padding: '8px 12px', background: '#557c46', color: '#fff', cursor: 'pointer' }}
                            >
                              Adicionar
                            </button>
                          </div>
                        </div>
                      </div>
                    </article>
                  ))}
                </div>
              </div>
            );
          })}
          {!store.products.length && (
            <p style={{ padding: 20, background: '#fff', borderRadius: 14 }}>
              Esta loja ainda não publicou produtos no cardápio.
            </p>
          )}
        </section>

        <aside className="public-store-checkout" style={{ background: '#fff', padding: 20, borderRadius: 18, border: '1px solid #e8e9e4' }}>
          <h2 style={{ marginTop: 0 }}>Sua sacola</h2>
          {!store.deliveryEnabled && (
            <p role="status">Esta loja ainda não está recebendo pedidos para entrega.</p>
          )}
          {!selectedProducts.length && <p style={{ color: '#697067' }}>Adicione produtos para continuar.</p>}
          {selectedProducts.map(({ product, quantity }) => (
            <div key={product.id} style={{ display: 'flex', justifyContent: 'space-between', gap: 12, margin: '10px 0' }}>
              <span>{quantity} × {product.name}</span>
              <strong>{money(product.priceCents * quantity)}</strong>
            </div>
          ))}
          {selectedProducts.length > 0 && (
            <>
              <label style={{ display: 'block', marginTop: 18, fontWeight: 650 }} htmlFor="delivery-address">
                Endereço para entrega
              </label>
              <textarea
                id="delivery-address"
                ref={addressInput}
                value={address}
                maxLength={200}
                rows={3}
                onChange={(event) => {
                  setAddress(event.target.value);
                  setDeliveryLocation(null);
                  setQuote(null);
                }}
                style={{ boxSizing: 'border-box', width: '100%', marginTop: 8, padding: 10, border: '1px solid #cfd3ca', borderRadius: 10 }}
              />
              <button
                type="button"
                className="delivery-location-current"
                disabled={!store.deliveryEnabled || locatingAddress || submitting}
                onClick={captureCurrentLocation}
              >
                {locatingAddress ? 'Localizando endereço…' : 'Capturar minha localização'}
              </button>
              <div className="delivery-location-options">
                <button type="button" onClick={chooseAnotherAddress}>
                  Escolher outro endereço
                </button>
                <button
                  type="button"
                  disabled={!store.deliveryEnabled || locatingAddress || submitting}
                  onClick={openDeliveryMap}
                >
                  Selecionar local no mapa
                </button>
              </div>
              <button
                type="button"
                disabled={!store.deliveryEnabled || quoting || !address.trim()}
                onClick={() => void calculateDelivery()}
                style={{ width: '100%', marginTop: 8, padding: 11, borderRadius: 10, border: '1px solid #557c46', color: '#426237', background: '#fff', cursor: 'pointer' }}
              >
                {quoting ? 'Calculando…' : 'Calcular taxa de entrega'}
              </button>
              <label style={{ display: 'block', marginTop: 14, fontWeight: 650 }} htmlFor="order-notes">
                Observação do pedido
              </label>
              <textarea
                id="order-notes"
                value={notes}
                maxLength={240}
                rows={2}
                onChange={(event) => setNotes(event.target.value)}
                style={{ boxSizing: 'border-box', width: '100%', marginTop: 8, padding: 10, border: '1px solid #cfd3ca', borderRadius: 10 }}
              />
              <div style={{ borderTop: '1px solid #e8e9e4', marginTop: 16, paddingTop: 12 }}>
                <div style={{ display: 'flex', justifyContent: 'space-between', marginBottom: 8 }}>
                  <span>Subtotal</span><strong>{money(subtotalCents)}</strong>
                </div>
                <div style={{ display: 'flex', justifyContent: 'space-between', marginBottom: 8 }}>
                  <span>Entrega</span><strong>{quote ? money(quote.deliveryFeeCents) : 'Calcule a taxa'}</strong>
                </div>
                <div style={{ display: 'flex', justifyContent: 'space-between', fontSize: 18, marginTop: 12 }}>
                  <strong>Total estimado</strong><strong>{money(amount)}</strong>
                </div>
              </div>
              <p style={{ color: '#697067', fontSize: 13 }}>
                Pagamento em dinheiro ao receber. O valor final dos produtos é confirmado pela loja.
              </p>
              {getToken() && getTokenRole() !== 'CLIENT' && (
                <p role="alert">Entre com uma conta de cliente para concluir o pedido.</p>
              )}
              <button
                type="button"
                disabled={!store.deliveryEnabled || submitting || !quote}
                onClick={() => void placeOrder()}
                style={{ width: '100%', padding: 13, border: 0, borderRadius: 11, background: '#557c46', color: '#fff', fontWeight: 700, cursor: 'pointer' }}
              >
                {submitting ? 'Enviando pedido…' : 'Fazer pedido'}
              </button>
            </>
          )}
          {checkoutError && <p role="alert" style={{ color: '#b42318' }}>{checkoutError}</p>}
          {mapPickerOpen && (
            <Suspense fallback={<p role="status">Abrindo mapa…</p>}>
              <DeliveryMapPicker
                initialPosition={deliveryLocation}
                onClose={() => setMapPickerOpen(false)}
                onSelect={(position) => {
                  setMapPickerOpen(false);
                  void setAddressFromLocation(position);
                }}
              />
            </Suspense>
          )}
          {receipt && (
            <div role="status" style={{ marginTop: 16, padding: 14, background: '#eff7eb', borderRadius: 12 }}>
              <strong>Pedido enviado à loja!</strong>
              <p style={{ marginBottom: 4 }}>Pedido #{receipt.id.slice(0, 8)} • {money(receipt.totalCents)}</p>
              <p style={{ margin: 0, fontSize: 13 }}>Acompanhe o preparo e a entrega pelo aplicativo.</p>
            </div>
          )}
        </aside>
      </div>
    </main>
  );
}
