import { useEffect, useState } from 'react';
import {
  createUniversalCatalogProduct,
  createUniversalCatalogAttribute,
  createUniversalCatalogCategory,
  createUniversalCatalogOffer,
  createUniversalCatalogVariant,
  updateUniversalCatalogVariant,
  updateUniversalCatalogOffer,
  updateUniversalCatalogInventory,
  createUniversalCatalogInventoryMovement,
  listUniversalCatalogInventoryMovements,
  listUniversalCatalogAttributes,
  listUniversalCatalogCategories,
  listUniversalCatalogProducts,
  getUniversalCatalogProduct,
  updateUniversalCatalogProduct,
} from '../../store-management.api';
import type { UniversalCatalogAttribute, UniversalCatalogCategory, UniversalCatalogProduct } from '../../store-management.api';

interface Props { storeId: string; }

function slugify(value: string) {
  return value.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase()
    .replace(/[^a-z0-9]+/g, '-').replace(/(^-|-$)/g, '').slice(0, 120);
}

export default function UniversalCatalogProductPanel({ storeId }: Props) {
  const [categories, setCategories] = useState<UniversalCatalogCategory[]>([]);
  const [products, setProducts] = useState<UniversalCatalogProduct[]>([]);
  const [selectedProductId, setSelectedProductId] = useState('');
  const [attributes, setAttributes] = useState<UniversalCatalogAttribute[]>([]);
  const [categoryId, setCategoryId] = useState('');
  const [name, setName] = useState('');
  const [description, setDescription] = useState('');
  const [brand, setBrand] = useState('');
  const [values, setValues] = useState<Record<string, string>>({});
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const [productId, setProductId] = useState('');
  const [variantId, setVariantId] = useState('');
  const [offerId, setOfferId] = useState('');
  const [offerStatus, setOfferStatus] = useState('ACTIVE');
  const [variantName, setVariantName] = useState('');
  const [variantSku, setVariantSku] = useState('');
  const [price, setPrice] = useState('');
  const [quantity, setQuantity] = useState('0');
  const [movementType, setMovementType] = useState('RECEIPT');
  const [movementQuantity, setMovementQuantity] = useState('1');
  const [movementReason, setMovementReason] = useState('');
  const [movements, setMovements] = useState<Array<{ id: string; movementType: string; quantityDelta: number; quantityBefore: number; quantityAfter: number; reason: string | null; createdAt: string }>>([]);
  const [newCategory, setNewCategory] = useState('');
  const [newAttribute, setNewAttribute] = useState({ name: '', key: '', valueType: 'TEXT' });

  useEffect(() => {
    void listUniversalCatalogCategories(storeId)
      .then((items) => { setCategories(items); setCategoryId(items[0]?.id ?? ''); })
      .catch((error: unknown) => setMessage(error instanceof Error ? error.message : 'Não foi possível carregar as categorias.'))
      .finally(() => setLoading(false));
  }, [storeId]);

  useEffect(() => {
    void listUniversalCatalogProducts(storeId)
      .then(setProducts)
      .catch((error: unknown) => setMessage(error instanceof Error ? error.message : 'Não foi possível carregar os produtos.'));
  }, [storeId]);

  useEffect(() => {
    if (!categoryId) { setAttributes([]); return; }
    void listUniversalCatalogAttributes(categoryId)
      .then((items) => { setAttributes(items); setValues({}); })
      .catch((error: unknown) => setMessage(error instanceof Error ? error.message : 'Não foi possível carregar os atributos.'));
  }, [categoryId]);

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    if (!name.trim() || !categoryId) return;
    setSaving(true); setMessage(null);
    try {
      if (selectedProductId) {
        await updateUniversalCatalogProduct(selectedProductId, { name: name.trim(), description: description.trim() || null, brand: brand.trim() || null, status: 'DRAFT' });
        setProducts((current) => current.map((product) => product.id === selectedProductId ? { ...product, name: name.trim(), description: description.trim() || null, brand: brand.trim() || null } : product));
        setMessage('Produto atualizado.');
      } else {
        const created = await createUniversalCatalogProduct({ storeId, categoryId, name: name.trim(), slug: slugify(name), description: description.trim() || null, brand: brand.trim() || null });
        setProductId(created.id);
        const refreshed = await listUniversalCatalogProducts(storeId);
        setProducts(refreshed);
        setMessage('Produto salvo como rascunho.');
      }
    } catch (error) {
      setMessage(error instanceof Error ? error.message : 'Não foi possível salvar o produto.');
    } finally { setSaving(false); }
  }

  function selectProduct(product: UniversalCatalogProduct) {
    setSelectedProductId(product.id); setProductId(product.id); setCategoryId(product.categoryId);
    setName(product.name); setDescription(product.description ?? ''); setBrand(product.brand ?? '');
    void getUniversalCatalogProduct(product.id).then((details) => {
      const variant = details.variants[0];
      const offer = details.offers[0];
      setVariantId(variant?.id ?? ''); setVariantName(variant?.name ?? ''); setVariantSku(variant?.sku ?? '');
      setOfferId(offer?.id ?? ''); setPrice(offer ? (offer.priceCents / 100).toFixed(2) : ''); setQuantity(String(offer?.quantity ?? 0));
      setOfferStatus(offer?.status ?? 'ACTIVE');
      if (offer) void listUniversalCatalogInventoryMovements(offer.id).then(setMovements).catch(() => setMovements([]));
    }).catch((error: unknown) => setMessage(error instanceof Error ? error.message : 'Não foi possível carregar os detalhes.'));
  }

  async function addVariant(event: React.FormEvent) {
    event.preventDefault();
    if (!productId || !variantName.trim()) return;
    try {
      if (variantId) {
        await updateUniversalCatalogVariant(variantId, { name: variantName.trim(), sku: variantSku.trim() || null });
        setMessage('Variante atualizada.');
      } else {
        const created = await createUniversalCatalogVariant(productId, { name: variantName.trim(), sku: variantSku.trim() || null });
        setVariantId(created.id); setMessage('Variante criada.');
      }
    } catch (error) { setMessage(error instanceof Error ? error.message : 'Não foi possível criar a variante.'); }
  }

  async function addOffer(event: React.FormEvent) {
    event.preventDefault();
    const priceCents = Math.round(Number(price.replace(',', '.')) * 100);
    if (!productId || !Number.isSafeInteger(priceCents) || priceCents < 0) return;
    try {
      if (offerId) {
        await updateUniversalCatalogOffer(offerId, { priceCents, status: offerStatus });
        setMessage('Oferta atualizada.');
      } else {
        const created = await createUniversalCatalogOffer(productId, { variantId: variantId || null, priceCents });
        setOfferId(created.id); setMessage('Oferta criada.');
      }
    } catch (error) { setMessage(error instanceof Error ? error.message : 'Não foi possível criar a oferta.'); }
  }

  async function saveInventory(event: React.FormEvent) {
    event.preventDefault();
    const parsed = Number(quantity);
    if (!offerId || !Number.isInteger(parsed) || parsed < 0) return;
    try {
      await updateUniversalCatalogInventory(offerId, { quantity: parsed, locationKey: 'default' });
      setMessage('Estoque atualizado.');
    } catch (error) { setMessage(error instanceof Error ? error.message : 'Não foi possível atualizar o estoque.'); }
  }

  async function addMovement(event: React.FormEvent) {
    event.preventDefault();
    const parsed = Number(movementQuantity);
    if (!offerId || !Number.isInteger(parsed) || parsed <= 0) return;
    try {
      await createUniversalCatalogInventoryMovement(offerId, {
        movementType, quantity: parsed, reason: movementReason.trim() || null,
      });
      setMovementQuantity('1'); setMovementReason('');
      const details = await getUniversalCatalogProduct(productId);
      const offer = details.offers.find((item) => item.id === offerId);
      if (offer) setQuantity(String(offer.quantity));
      setMovements(await listUniversalCatalogInventoryMovements(offerId));
      setMessage('Movimentação registrada.');
    } catch (error) { setMessage(error instanceof Error ? error.message : 'Não foi possível registrar a movimentação.'); }
  }

  async function changeProductStatus(status: 'ACTIVE' | 'ARCHIVED') {
    if (!productId) return;
    try {
      await updateUniversalCatalogProduct(productId, { name: name.trim(), description: description.trim() || null, brand: brand.trim() || null, status });
      setProducts((current) => current.map((product) => product.id === productId ? { ...product, status } : product));
      setMessage(status === 'ARCHIVED' ? 'Produto arquivado.' : 'Produto reativado.');
    } catch (error) { setMessage(error instanceof Error ? error.message : 'Não foi possível alterar o status.'); }
  }

  async function addCategory(event: React.FormEvent) {
    event.preventDefault();
    if (!newCategory.trim()) return;
    try {
      const created = await createUniversalCatalogCategory({
        storeId, name: newCategory.trim(), slug: slugify(newCategory),
      });
      setCategories((current) => [...current, created]);
      setCategoryId(created.id);
      setNewCategory('');
      setMessage('Categoria criada.');
    } catch (error) { setMessage(error instanceof Error ? error.message : 'Não foi possível criar a categoria.'); }
  }

  async function addAttribute(event: React.FormEvent) {
    event.preventDefault();
    if (!categoryId || !newAttribute.name.trim()) return;
    try {
      const created = await createUniversalCatalogAttribute(categoryId, {
        name: newAttribute.name.trim(), key: slugify(newAttribute.key || newAttribute.name).replace(/-/g, '_'),
        valueType: newAttribute.valueType,
      });
      setAttributes((current) => [...current, created]);
      setNewAttribute({ name: '', key: '', valueType: 'TEXT' });
      setMessage('Atributo criado.');
    } catch (error) { setMessage(error instanceof Error ? error.message : 'Não foi possível criar o atributo.'); }
  }

  return (
    <section className="store-panel">
      <h2>Novo produto universal</h2>
      <p className="text-dim">Escolha uma categoria para mostrar somente os campos relevantes ao produto.</p>
      {loading ? <p>Carregando categorias...</p> : (
        <>
          <section className="store-panel">
            <h3>Produtos cadastrados</h3>
            {products.length === 0 ? <p className="text-dim">Nenhum produto universal cadastrado.</p> : <div className="store-category-list">{products.map((product) => <button className={`store-category-row ${selectedProductId === product.id ? 'active' : ''}`} type="button" key={product.id} onClick={() => selectProduct(product)}><span>{product.name}<small>{product.status === 'ACTIVE' ? 'Publicado' : 'Rascunho'}</small></span></button>)}</div>}
          </section>
          <div className="store-workspace-grid">
            <form className="store-panel" onSubmit={addCategory}>
              <h3>Nova categoria da loja</h3>
              <label className="field"><span>Nome</span><input value={newCategory} onChange={(event) => setNewCategory(event.target.value)} maxLength={120} /></label>
              <button className="btn" type="submit">Criar categoria</button>
            </form>
            <form className="store-panel" onSubmit={addAttribute}>
              <h3>Novo atributo da categoria</h3>
              <label className="field"><span>Nome</span><input value={newAttribute.name} onChange={(event) => setNewAttribute((current) => ({ ...current, name: event.target.value }))} maxLength={120} /></label>
              <label className="field"><span>Tipo</span><select value={newAttribute.valueType} onChange={(event) => setNewAttribute((current) => ({ ...current, valueType: event.target.value }))}><option value="TEXT">Texto</option><option value="INTEGER">Número inteiro</option><option value="DECIMAL">Número decimal</option><option value="BOOLEAN">Sim ou não</option><option value="MEASURE">Medida</option><option value="ENUM">Lista</option></select></label>
              <button className="btn" type="submit" disabled={!categoryId}>Criar atributo</button>
            </form>
          </div>
          <form className="store-form-grid" onSubmit={submit}>
          <label className="field"><span>Categoria</span><select value={categoryId} onChange={(event) => setCategoryId(event.target.value)} required>
            <option value="">Selecione</option>{categories.map((item) => <option key={item.id} value={item.id}>{item.path.replace(/\./g, ' / ')}</option>)}
          </select></label>
          <label className="field"><span>Nome do produto</span><input value={name} onChange={(event) => setName(event.target.value)} required maxLength={240} /></label>
          <label className="field"><span>Marca</span><input value={brand} onChange={(event) => setBrand(event.target.value)} maxLength={120} /></label>
          <label className="field field-wide"><span>Descrição</span><textarea value={description} onChange={(event) => setDescription(event.target.value)} rows={4} maxLength={5000} /></label>
          {attributes.map((attribute) => <label className="field" key={attribute.id}><span>{attribute.name}{attribute.required ? ' *' : ''}{attribute.unit ? ` (${attribute.unit})` : ''}</span><input value={values[attribute.key] ?? ''} onChange={(event) => setValues((current) => ({ ...current, [attribute.key]: event.target.value }))} required={Boolean(attribute.required)} /></label>)}
          <div className="field-wide"><button className="btn" type="submit" disabled={saving || !categoryId}>{saving ? 'Salvando...' : selectedProductId ? 'Salvar alterações' : 'Salvar rascunho'}</button>{selectedProductId && <><button className="btn btn-secondary" type="button" onClick={() => { setSelectedProductId(''); setProductId(''); setName(''); setDescription(''); setBrand(''); }}>Novo produto</button><button className="btn btn-secondary" type="button" onClick={() => void changeProductStatus('ARCHIVED')}>Arquivar</button><button className="btn" type="button" onClick={() => void changeProductStatus('ACTIVE')}>Reativar</button></>}</div>
          {message && <p className="field-wide" role="status">{message}</p>}
          </form>
          {productId && <div className="store-workspace-grid">
            <form className="store-panel" onSubmit={addVariant}>
              <h3>Variante e SKU</h3>
              <label className="field"><span>Nome da variante</span><input value={variantName} onChange={(event) => setVariantName(event.target.value)} placeholder="Ex.: configuração principal" /></label>
              <label className="field"><span>SKU</span><input value={variantSku} onChange={(event) => setVariantSku(event.target.value)} /></label>
              <button className="btn" type="submit">Adicionar variante</button>
            </form>
            <form className="store-panel" onSubmit={addOffer}>
              <h3>Oferta e preço</h3>
              <p className="text-dim">{variantId ? 'Oferta vinculada à variante criada.' : 'Oferta do produto base.'}</p>
              <label className="field"><span>Preço (R$)</span><input value={price} onChange={(event) => setPrice(event.target.value)} inputMode="decimal" required /></label>
              {offerId && <label className="field"><span>Status da oferta</span><select value={offerStatus} onChange={(event) => setOfferStatus(event.target.value)}><option value="ACTIVE">Ativa</option><option value="INACTIVE">Inativa</option><option value="SUSPENDED">Suspensa</option></select></label>}
              <button className="btn" type="submit">{offerId ? 'Atualizar oferta' : 'Criar oferta'}</button>
            </form>
            <form className="store-panel" onSubmit={saveInventory}>
              <h3>Estoque</h3>
              <label className="field"><span>Quantidade disponível</span><input value={quantity} onChange={(event) => setQuantity(event.target.value)} type="number" min="0" step="1" required /></label>
              <button className="btn" type="submit" disabled={!offerId}>Salvar estoque</button>
            </form>
            <form className="store-panel" onSubmit={addMovement}>
              <h3>Movimentação de estoque</h3>
              <label className="field"><span>Operação</span><select value={movementType} onChange={(event) => setMovementType(event.target.value)}><option value="RECEIPT">Entrada</option><option value="SALE">Saída por venda</option><option value="RETURN">Devolução</option><option value="LOSS">Perda</option><option value="TRANSFER_IN">Transferência recebida</option><option value="TRANSFER_OUT">Transferência enviada</option><option value="RESERVE">Reservar</option><option value="RELEASE_RESERVATION">Liberar reserva</option></select></label>
              <label className="field"><span>Quantidade</span><input value={movementQuantity} onChange={(event) => setMovementQuantity(event.target.value)} type="number" min="1" step="1" required /></label>
              <label className="field"><span>Motivo</span><input value={movementReason} onChange={(event) => setMovementReason(event.target.value)} maxLength={240} /></label>
              <button className="btn" type="submit" disabled={!offerId}>Registrar movimentação</button>
            </form>
            <section className="store-panel field-wide">
              <h3>Histórico de estoque</h3>
              {!movements.length ? <p className="text-dim">Nenhuma movimentação registrada para esta oferta.</p> : <div style={{ overflowX: 'auto' }}><table><thead><tr><th>Data</th><th>Operação</th><th>Variação</th><th>Saldo</th><th>Motivo</th></tr></thead><tbody>{movements.map((movement) => <tr key={movement.id}><td>{new Date(movement.createdAt).toLocaleString('pt-BR')}</td><td>{movement.movementType}</td><td>{movement.quantityDelta > 0 ? '+' : ''}{movement.quantityDelta}</td><td>{movement.quantityBefore} → {movement.quantityAfter}</td><td>{movement.reason ?? '—'}</td></tr>)}</tbody></table></div>}
            </section>
          </div>}
        </>
      )}
    </section>
  );
}
