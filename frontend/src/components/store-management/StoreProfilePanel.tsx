import { useState } from 'react';
import { saveManagedStore } from '../../store-management.api';
import type { ManagedStore } from '../../store-management.api';

interface Props {
  store: ManagedStore;
  onSaved: (store: ManagedStore) => void;
}

type StoreDraft = Pick<
  ManagedStore,
  | 'name'
  | 'description'
  | 'whatsapp'
  | 'website'
  | 'brandColor'
  | 'bookingEnabled'
  | 'pickupEnabled'
  | 'deliveryEnabled'
  | 'deliveryFeeCents'
>;

export default function StoreProfilePanel({ store, onSaved }: Props) {
  const [draft, setDraft] = useState<StoreDraft>({
    name: store.name,
    description: store.description,
    whatsapp: store.whatsapp,
    website: store.website,
    brandColor: store.brandColor,
    bookingEnabled: store.bookingEnabled,
    pickupEnabled: store.pickupEnabled,
    deliveryEnabled: store.deliveryEnabled,
    deliveryFeeCents: store.deliveryFeeCents,
  });
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [saved, setSaved] = useState(false);

  function update<K extends keyof StoreDraft>(key: K, value: StoreDraft[K]) {
    setDraft((current) => ({ ...current, [key]: value }));
    setSaved(false);
  }

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    setSaving(true);
    setError(null);
    setSaved(false);
    try {
      const updated = await saveManagedStore(store.id, {
        ...draft,
        website: draft.website?.trim() || null,
        whatsapp: draft.whatsapp?.trim() || null,
        description: draft.description?.trim() || null,
      });
      onSaved({ ...store, ...updated });
      setSaved(true);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Não foi possível salvar os dados da loja.');
    } finally {
      setSaving(false);
    }
  }

  return (
    <section className="store-panel">
      <h2>Dados da loja</h2>
      <p className="section-subtitle">{store.address}, {store.city}/{store.state}</p>
      <form className="store-form" onSubmit={submit}>
        <label className="field">
          <span>Nome da loja</span>
          <input required maxLength={120} value={draft.name} onChange={(event) => update('name', event.target.value)} />
        </label>
        <label className="field">
          <span>Descrição</span>
          <textarea maxLength={2000} rows={3} value={draft.description ?? ''} onChange={(event) => update('description', event.target.value)} />
        </label>
        <label className="field">
          <span>WhatsApp</span>
          <input type="tel" maxLength={30} value={draft.whatsapp ?? ''} onChange={(event) => update('whatsapp', event.target.value)} />
        </label>
        <label className="field">
          <span>Site (HTTPS)</span>
          <input type="url" value={draft.website ?? ''} onChange={(event) => update('website', event.target.value)} />
        </label>
        <label className="field">
          <span>Cor da marca</span>
          <input type="color" value={draft.brandColor} onChange={(event) => update('brandColor', event.target.value)} />
        </label>
        <label className="field">
          <span>Taxa de entrega (R$)</span>
          <input
            type="number"
            min="0"
            step="0.01"
            value={(draft.deliveryFeeCents / 100).toFixed(2)}
            onChange={(event) => update('deliveryFeeCents', Math.max(0, Math.round(Number(event.target.value) * 100)))}
          />
        </label>
        <div className="store-toggle-list">
          <label><input type="checkbox" checked={draft.bookingEnabled} onChange={(event) => update('bookingEnabled', event.target.checked)} /> Aceita agendamentos</label>
          <label><input type="checkbox" checked={draft.pickupEnabled} onChange={(event) => update('pickupEnabled', event.target.checked)} /> Aceita retirada</label>
          <label><input type="checkbox" checked={draft.deliveryEnabled} onChange={(event) => update('deliveryEnabled', event.target.checked)} /> Oferece entrega</label>
        </div>
        {error && <div className="error-msg" role="alert">{error}</div>}
        {saved && <p className="store-success" role="status">Dados da loja atualizados.</p>}
        <button className="btn" type="submit" disabled={saving}>
          {saving ? 'Salvando...' : 'Salvar dados'}
        </button>
      </form>
    </section>
  );
}
