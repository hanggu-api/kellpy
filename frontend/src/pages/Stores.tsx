import { useCallback, useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';
import type { AdminStore, AdminStoresResponse, Pagination } from '../api';

type StoreDraft = Omit<AdminStore, 'id' | 'openNow' | 'active' | 'source' | 'updatedAt'> & {
  active: boolean;
};
type StoreDetail = AdminStore & {
  storeAdmin?: { id: string; name: string; email: string | null } | null;
  metrics?: Record<string, number>;
};

const emptyDraft: StoreDraft = {
  name: '', address: '', neighborhood: '', city: 'Imperatriz', state: 'MA', postcode: '',
  lat: 0, lng: 0, category: 'geral', phone: '', website: '', openingHours: '',
  email: '', instagram: '', facebook: '', whatsapp: '', social: '', active: true,
};

function fmtDate(value: string) {
  return new Date(value).toLocaleDateString('pt-BR');
}

function publicStoreSlug(value: string) {
  return value.normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, '-')
    .replace(/^-+|-+$/g, '') || 'loja';
}

function publicStoreUrl(store: Pick<AdminStore, 'name'>) {
  return `https://velodireto-passageiro.pages.dev/${encodeURIComponent(publicStoreSlug(store.name))}`;
}

export default function Stores() {
  const navigate = useNavigate();
  const [stores, setStores] = useState<AdminStore[]>([]);
  const [pagination, setPagination] = useState<Pagination | null>(null);
  const [page, setPage] = useState(1);
  const [query, setQuery] = useState('');
  const [active, setActive] = useState('');
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [editing, setEditing] = useState<AdminStore | null>(null);
  const [editorOpen, setEditorOpen] = useState(false);
  const [draft, setDraft] = useState<StoreDraft>(emptyDraft);
  const [saving, setSaving] = useState(false);
  const [detail, setDetail] = useState<StoreDetail | null>(null);

  const load = useCallback((pageNumber: number) => {
    const params = new URLSearchParams({ page: String(pageNumber), take: '50' });
    if (query.trim()) params.set('q', query.trim());
    if (active) params.set('active', active);
    setLoading(true);
    api.get<AdminStoresResponse>(`/admin/stores?${params}`)
      .then((response) => {
        setStores(response.data);
        setPagination(response.pagination);
        setError(null);
      })
      .catch((cause) => {
        if (cause?.status === 401) {
          setToken(null);
          navigate('/login', { replace: true });
          return;
        }
        setError(cause instanceof Error ? cause.message : 'Erro ao carregar lojas');
      })
      .finally(() => setLoading(false));
  }, [active, navigate, query]);

  useEffect(() => { setPage(1); }, [active, query]);
  useEffect(() => { load(page); }, [load, page]);

  function openEditor(store?: AdminStore) {
    setEditing(store ?? null);
    setEditorOpen(true);
    setDraft(store ? {
      name: store.name, address: store.address, neighborhood: store.neighborhood ?? '',
      city: store.city, state: store.state, postcode: store.postcode ?? '',
      lat: store.lat, lng: store.lng, category: store.category, phone: store.phone ?? '',
      website: store.website ?? '', openingHours: store.openingHours ?? '',
      email: store.email ?? '', instagram: store.instagram ?? '', facebook: store.facebook ?? '',
      whatsapp: store.whatsapp ?? '', social: store.social ?? '', active: store.active,
    } : { ...emptyDraft });
  }

  async function openDetail(store: AdminStore) {
    try {
      const response = await api.get<StoreDetail>(`/admin/stores/${store.id}`);
      setDetail(response);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Erro ao carregar detalhes da loja');
    }

  }

  async function save() {
    if (!draft.name.trim() || !draft.address.trim() || !draft.category.trim()) {
      setError('Nome, endereço e categoria são obrigatórios.');
      return;
    }
    setSaving(true);
    try {
      const path = editing ? `/admin/stores/${editing.id}` : '/admin/stores';
      await (editing ? api.patch(path, draft) : api.post(path, draft));
      setEditing(null);
      setEditorOpen(false);
      load(page);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Erro ao salvar loja');
    } finally {
      setSaving(false);
    }
  }

  const totalPages = pagination ? Math.max(1, Math.ceil(pagination.total / pagination.take)) : 1;
  const field = (key: keyof StoreDraft, label: string, type = 'text') => (
    <label className="field" key={key}>
      <span>{label}</span>
      <input
        type={type}
        value={String(draft[key] ?? '')}
        onChange={(event) => setDraft({ ...draft, [key]: type === 'number' ? Number(event.target.value) : event.target.value })}
      />
    </label>
  );

  return (
    <>
      <h1 className="page-title">Lojas e estabelecimentos</h1>
      <div className="filter-bar">
        <input className="filter-search" placeholder="Buscar por nome, endereço, categoria ou telefone…" value={query} onChange={(event) => setQuery(event.target.value)} />
        <select value={active} onChange={(event) => setActive(event.target.value)}>
          <option value="">Todas</option><option value="true">Ativas</option><option value="false">Inativas</option>
        </select>
        <button className="btn" onClick={() => openEditor()}>Nova loja</button>
      </div>
      {error && <div className="error-msg">{error}</div>}
      {loading && stores.length === 0 && <div className="loading">Carregando lojas…</div>}
      {!loading && stores.length === 0 && !error && <div className="empty">Nenhuma loja encontrada.</div>}
      {stores.length > 0 && (
        <div className="table-wrap">
          <table>
            <thead><tr><th>Nome</th><th>Endereço</th><th>Categoria</th><th>Contato</th><th>Origem</th><th>Status</th><th>Atualização</th><th>Ações</th></tr></thead>
            <tbody>{stores.map((store) => (
              <tr key={store.id}>
                <td><button className="link-button" onClick={() => openDetail(store)}><b>{store.name}</b></button></td><td>{store.address}, {store.city}/{store.state}</td>
                <td><span className="badge gray">{store.category}</span></td><td>{store.phone ?? store.email ?? '—'}</td>
                <td>{store.source}</td><td><span className={`badge ${store.active ? 'green' : 'red'}`}>{store.active ? 'Ativa' : 'Inativa'}</span></td>
                <td>{fmtDate(store.updatedAt)}</td><td><button className="btn btn-sm" onClick={() => openEditor(store)}>Editar</button></td>
              </tr>
            ))}</tbody>
          </table>
        </div>
      )}
      {pagination && <div className="pagination">
        <button className="btn btn-sm" disabled={page <= 1} onClick={() => setPage((value) => value - 1)}>← Anterior</button>
        <span className="pagination-info">Página {page} de {totalPages} ({pagination.total} lojas)</span>
        <button className="btn btn-sm" disabled={!pagination.hasMore} onClick={() => setPage((value) => value + 1)}>Próxima →</button>
      </div>}
      {editorOpen && (
        <div className="drawer-backdrop" onClick={() => setEditorOpen(false)}>
          <aside className="drawer" onClick={(event) => event.stopPropagation()}>
            <header className="drawer-head"><h2>{editing ? 'Editar loja' : 'Nova loja'}</h2><button className="drawer-close" onClick={() => setEditorOpen(false)} aria-label="Fechar">×</button></header>
            <div className="drawer-body">
              {field('name', 'Nome')}
              {field('address', 'Endereço')}
              {field('neighborhood', 'Bairro')}
              {field('city', 'Cidade')}
              {field('state', 'Estado')}
              {field('postcode', 'CEP')}
              {field('category', 'Categoria')}
              {field('lat', 'Latitude', 'number')}
              {field('lng', 'Longitude', 'number')}
              {field('phone', 'Telefone')}
              {field('email', 'E-mail', 'email')}
              {field('website', 'Site')}
              {field('openingHours', 'Horário de funcionamento')}
              {field('instagram', 'Instagram')}
              {field('facebook', 'Facebook')}
              {field('whatsapp', 'WhatsApp')}
              {field('social', 'Outras redes')}
              <label className="field"><span>Status</span><select value={draft.active ? 'true' : 'false'} onChange={(event) => setDraft({ ...draft, active: event.target.value === 'true' })}><option value="true">Ativa</option><option value="false">Inativa</option></select></label>
              <button className="btn" disabled={saving} onClick={save}>{saving ? 'Salvando…' : 'Salvar loja'}</button>
            </div>
          </aside>
        </div>
      )}
      {detail && (
        <div className="drawer-backdrop" onClick={() => setDetail(null)}>
          <aside className="drawer drawer-narrow" onClick={(event) => event.stopPropagation()}>
            <header className="drawer-head"><h2>{detail.name}</h2><button className="drawer-close" onClick={() => setDetail(null)} aria-label="Fechar">×</button></header>
            <div className="drawer-body">
              <p>{detail.address}, {detail.city}/{detail.state}</p>
              <p><b>Perfil público:</b> <a href={publicStoreUrl(detail)} target="_blank" rel="noreferrer">{publicStoreUrl(detail)}</a></p>
              <p><b>Administrador:</b> {detail.storeAdmin?.name ?? 'Não vinculado'}</p>
              <h3>Métricas acumuladas</h3>
              {Object.entries(detail.metrics ?? {}).map(([event, count]) => (
                <p key={event}><b>{event}:</b> {count}</p>
              ))}
              <button className="btn" onClick={() => { setDetail(null); openEditor(detail); }}>Editar dados</button>
            </div>
          </aside>
        </div>
      )}
    </>
  );
}
