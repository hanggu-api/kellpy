import { useCallback, useEffect, useState } from 'react';
import {
  listStoreCategories,
  listStoreProducts,
  saveStoreCategory,
  saveStoreProduct,
} from '../../store-management.api';
import type { StoreCategory, StoreProduct } from '../../store-management.api';

interface Props {
  storeId: string;
}

type ProductDraft = {
  id: string | null;
  categoryId: string;
  name: string;
  description: string;
  price: string;
  imageUrl: string;
  compareAtPrice: string;
  featured: boolean;
  active: boolean;
  trackInventory: boolean;
  stockQuantity: string;
};

const emptyProduct: ProductDraft = {
  id: null,
  categoryId: '',
  name: '',
  description: '',
  price: '',
  imageUrl: '',
  compareAtPrice: '',
  featured: false,
  active: true,
  trackInventory: false,
  stockQuantity: '0',
};

function priceLabel(priceCents: number) {
  return (priceCents / 100).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' });
}

export default function StoreCatalogPanel({ storeId }: Props) {
  const [categories, setCategories] = useState<StoreCategory[]>([]);
  const [products, setProducts] = useState<StoreProduct[]>([]);
  const [draft, setDraft] = useState<ProductDraft>(emptyProduct);
  const [categoryName, setCategoryName] = useState('');
  const [editingCategory, setEditingCategory] = useState<StoreCategory | null>(null);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const [nextCategories, nextProducts] = await Promise.all([
        listStoreCategories(storeId),
        listStoreProducts(storeId),
      ]);
      setCategories(nextCategories);
      setProducts(nextProducts);
      setError(null);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Não foi possível carregar o cardápio.');
    } finally {
      setLoading(false);
    }
  }, [storeId]);

  useEffect(() => {
    void load();
  }, [load]);

  async function saveCategory(event: React.FormEvent) {
    event.preventDefault();
    if (!categoryName.trim()) return;
    setSaving(true);
    setError(null);
    try {
      await saveStoreCategory(storeId, {
        id: editingCategory?.id,
        name: categoryName.trim(),
        order: editingCategory?.order ?? categories.length,
        active: editingCategory?.active ?? true,
      });
      setCategoryName('');
      setEditingCategory(null);
      await load();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Não foi possível salvar a categoria.');
    } finally {
      setSaving(false);
    }
  }

  async function saveProduct(event: React.FormEvent) {
    event.preventDefault();
    const price = Number(draft.price);
    const stockQuantity = Number(draft.stockQuantity);
    if (!draft.name.trim() || !Number.isFinite(price) || price < 0 || !Number.isSafeInteger(stockQuantity) || stockQuantity < 0) {
      setError('Confira o nome, o preço e a quantidade em estoque.');
      return;
    }
    setSaving(true);
    setError(null);
    try {
      await saveStoreProduct(storeId, draft.id, {
        categoryId: draft.categoryId || null,
        name: draft.name.trim(),
        description: draft.description.trim() || null,
        priceCents: Math.round(price * 100),
        imageUrl: draft.imageUrl.trim() || null,
        featured: draft.featured,
        active: draft.active,
        trackInventory: draft.trackInventory,
        stockQuantity,
        compareAtPriceCents: draft.compareAtPrice
          ? Math.round(Number(draft.compareAtPrice) * 100)
          : null,
      });
      setDraft(emptyProduct);
      await load();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Não foi possível salvar o produto.');
    } finally {
      setSaving(false);
    }
  }

  function editProduct(product: StoreProduct) {
    setDraft({
      id: product.id,
      categoryId: product.categoryId ?? '',
      name: product.name,
      description: product.description ?? '',
      price: (product.priceCents / 100).toFixed(2),
      imageUrl: product.imageUrl ?? '',
      compareAtPrice: product.compareAtPriceCents === null
        ? ''
        : (product.compareAtPriceCents / 100).toFixed(2),
      featured: product.featured,
      active: product.active,
      trackInventory: product.trackInventory,
      stockQuantity: String(product.stockQuantity),
    });
  }

  return (
    <div className="store-workspace-grid">
      <section className="store-panel">
        <h2>Categorias</h2>
        <form className="store-inline-form" onSubmit={saveCategory}>
          <label className="field">
            <span>{editingCategory ? 'Editar categoria' : 'Nova categoria'}</span>
            <input value={categoryName} maxLength={80} onChange={(event) => setCategoryName(event.target.value)} />
          </label>
          <button className="btn" type="submit" disabled={saving}>
            {editingCategory ? 'Salvar' : 'Adicionar'}
          </button>
          {editingCategory && (
            <button
              className="btn btn-secondary"
              type="button"
              onClick={() => { setEditingCategory(null); setCategoryName(''); }}
            >
              Cancelar
            </button>
          )}
        </form>
        {categories.length === 0 && !loading && <p className="text-dim">Cadastre uma categoria para organizar os produtos.</p>}
        <div className="store-category-list">
          {categories.map((category) => (
            <div className="store-category-row" key={category.id}>
              <span>{category.name} <small>{category.productCount} produtos</small></span>
              <button
                className="link-button"
                type="button"
                onClick={() => { setEditingCategory(category); setCategoryName(category.name); }}
              >
                Editar
              </button>
            </div>
          ))}
        </div>
      </section>

      <section className="store-panel">
        <div className="store-panel-heading">
          <div>
            <h2>{draft.id ? 'Editar produto' : 'Novo produto'}</h2>
            <p className="section-subtitle">Gerencie os itens publicados no cardápio.</p>
          </div>
          {draft.id && <button className="btn btn-secondary" type="button" onClick={() => setDraft(emptyProduct)}>Cancelar edição</button>}
        </div>
        <form className="store-form" onSubmit={saveProduct}>
          <label className="field">
            <span>Nome</span>
            <input required maxLength={120} value={draft.name} onChange={(event) => setDraft({ ...draft, name: event.target.value })} />
          </label>
          <label className="field">
            <span>Categoria</span>
            <select value={draft.categoryId} onChange={(event) => setDraft({ ...draft, categoryId: event.target.value })}>
              <option value="">Sem categoria</option>
              {categories.filter((category) => category.active).map((category) => (
                <option key={category.id} value={category.id}>{category.name}</option>
              ))}
            </select>
          </label>
          <label className="field">
            <span>Descrição</span>
            <textarea rows={2} maxLength={2000} value={draft.description} onChange={(event) => setDraft({ ...draft, description: event.target.value })} />
          </label>
          <label className="field">
            <span>Preço (R$)</span>
            <input required type="number" min="0" step="0.01" value={draft.price} onChange={(event) => setDraft({ ...draft, price: event.target.value })} />
          </label>
          <label className="field">
            <span>Preço anterior (opcional)</span>
            <input type="number" min="0" step="0.01" value={draft.compareAtPrice} onChange={(event) => setDraft({ ...draft, compareAtPrice: event.target.value })} />
          </label>
          <label className="field">
            <span>Imagem (HTTPS)</span>
            <input type="url" value={draft.imageUrl} onChange={(event) => setDraft({ ...draft, imageUrl: event.target.value })} />
          </label>
          <label className="field">
            <span>Quantidade em estoque</span>
            <input type="number" min="0" step="1" value={draft.stockQuantity} onChange={(event) => setDraft({ ...draft, stockQuantity: event.target.value })} />
          </label>
          <div className="store-toggle-list">
            <label><input type="checkbox" checked={draft.active} onChange={(event) => setDraft({ ...draft, active: event.target.checked })} /> Disponível</label>
            <label><input type="checkbox" checked={draft.featured} onChange={(event) => setDraft({ ...draft, featured: event.target.checked })} /> Destaque</label>
            <label><input type="checkbox" checked={draft.trackInventory} onChange={(event) => setDraft({ ...draft, trackInventory: event.target.checked })} /> Controlar estoque</label>
          </div>
          <button className="btn" type="submit" disabled={saving}>{saving ? 'Salvando...' : 'Salvar produto'}</button>
        </form>
      </section>

      <section className="store-panel store-panel-wide">
        <h2>Produtos cadastrados</h2>
        {loading && products.length === 0 && <p className="loading">Carregando produtos...</p>}
        {!loading && products.length === 0 && <p className="text-dim">Ainda não há produtos neste cardápio.</p>}
        {products.length > 0 && (
          <div className="table-wrap">
            <table>
              <thead><tr><th>Produto</th><th>Categoria</th><th>Preço</th><th>Estoque</th><th>Status</th><th>Ação</th></tr></thead>
              <tbody>
                {products.map((product) => (
                  <tr key={product.id}>
                    <td>{product.name}</td>
                    <td>{categories.find((category) => category.id === product.categoryId)?.name ?? 'Sem categoria'}</td>
                    <td>{priceLabel(product.priceCents)}</td>
                    <td>{product.trackInventory ? product.stockQuantity : 'Não controlado'}</td>
                    <td><span className={`badge ${product.active ? 'green' : 'gray'}`}>{product.active ? 'Disponível' : 'Oculto'}</span></td>
                    <td><button className="btn btn-sm" type="button" onClick={() => editProduct(product)}>Editar</button></td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>
      {error && <div className="error-msg store-panel-wide" role="alert">{error}</div>}
    </div>
  );
}
