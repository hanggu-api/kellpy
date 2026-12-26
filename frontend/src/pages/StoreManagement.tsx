import { useCallback, useEffect, useState } from 'react';
import StoreAppointmentsPanel from '../components/store-management/StoreAppointmentsPanel';
import StoreCatalogPanel from '../components/store-management/StoreCatalogPanel';
import StoreOrdersPanel from '../components/store-management/StoreOrdersPanel';
import StoreProfilePanel from '../components/store-management/StoreProfilePanel';
import UniversalCatalogProductPanel from '../components/store-management/UniversalCatalogProductPanel';
import VehicleListingsPanel from '../components/store-management/VehicleListingsPanel';
import { listManagedStores } from '../store-management.api';
import type { ManagedStore } from '../store-management.api';

type StoreTab = 'profile' | 'catalog' | 'universal-catalog' | 'vehicles' | 'orders' | 'appointments';

const TABS: Array<{ id: StoreTab; label: string }> = [
  { id: 'profile', label: 'Dados da loja' },
  { id: 'catalog', label: 'Cardápio' },
  { id: 'universal-catalog', label: 'Catálogo universal' },
  { id: 'vehicles', label: 'Veículos' },
  { id: 'orders', label: 'Pedidos' },
  { id: 'appointments', label: 'Agenda' },
];

export default function StoreManagement() {
  const [stores, setStores] = useState<ManagedStore[]>([]);
  const [selectedStoreId, setSelectedStoreId] = useState('');
  const [tab, setTab] = useState<StoreTab>('profile');
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  const loadStores = useCallback(async () => {
    setLoading(true);
    try {
      const result = await listManagedStores();
      setStores(result);
      setSelectedStoreId((current) => result.some((store) => store.id === current)
        ? current
        : result[0]?.id ?? '');
      setError(null);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Não foi possível carregar sua loja.');
    } finally {
      setLoading(false);
    }
  }, []);

  useEffect(() => {
    void loadStores();
  }, [loadStores]);

  const selectedStore = stores.find((store) => store.id === selectedStoreId);

  function updateStore(updated: ManagedStore) {
    setStores((current) => current.map((store) => store.id === updated.id ? updated : store));
  }

  return (
    <>
      <header className="store-management-header">
        <div>
          <h1 className="page-title">Operação da loja</h1>
          <p className="section-subtitle">Gerencie os dados, o cardápio, os pedidos e a agenda da loja vinculada ao seu perfil.</p>
        </div>
        {stores.length > 1 && (
          <label className="field store-select-field">
            <span>Loja</span>
            <select value={selectedStoreId} onChange={(event) => setSelectedStoreId(event.target.value)}>
              {stores.map((store) => <option key={store.id} value={store.id}>{store.name}</option>)}
            </select>
          </label>
        )}
      </header>

      {error && <div className="error-msg" role="alert">{error}</div>}
      {loading && !selectedStore && <div className="loading">Carregando os dados da loja...</div>}
      {!loading && !selectedStore && !error && (
        <div className="empty">
          Não há uma loja vinculada a este perfil. Peça ao administrador da plataforma para revisar o vínculo.
        </div>
      )}

      {selectedStore && (
        <>
          <div className="store-overview-strip">
            <div className="store-brand-swatch" style={{ backgroundColor: selectedStore.brandColor }} aria-hidden="true" />
            <div>
              <strong>{selectedStore.name}</strong>
              <span>{selectedStore.address}, {selectedStore.city}/{selectedStore.state}</span>
            </div>
            <span className={`badge ${selectedStore.status === 'active' ? 'green' : 'gray'}`}>
              {selectedStore.status === 'active' ? 'Ativa' : selectedStore.status}
            </span>
          </div>

          <div className="store-management-tabs" role="tablist" aria-label="Áreas de gestão da loja">
            {TABS.map((item) => (
              <button
                key={item.id}
                type="button"
                role="tab"
                aria-selected={tab === item.id}
                className={tab === item.id ? 'active' : ''}
                onClick={() => setTab(item.id)}
              >
                {item.label}
              </button>
            ))}
          </div>

          {tab === 'profile' && <StoreProfilePanel key={selectedStore.id} store={selectedStore} onSaved={updateStore} />}
          {tab === 'catalog' && <StoreCatalogPanel storeId={selectedStore.id} />}
          {tab === 'universal-catalog' && <UniversalCatalogProductPanel storeId={selectedStore.id} />}
          {tab === 'vehicles' && <VehicleListingsPanel storeId={selectedStore.id} />}
          {tab === 'orders' && <StoreOrdersPanel storeId={selectedStore.id} />}
          {tab === 'appointments' && <StoreAppointmentsPanel storeId={selectedStore.id} />}
        </>
      )}
    </>
  );
}
