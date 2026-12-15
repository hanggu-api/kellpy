import { useCallback, useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';
import type {
  AdminRegionalPrice,
  AdminRegionalPriceOffering,
  AdminRegionalPricesResponse,
} from '../api';

type RegionalPriceDraft = {
  serviceOfferingId: string;
  state: string;
  city: string;
  multiplier: string;
  basePrice: string;
  active: boolean;
};

const EMPTY_DRAFT: RegionalPriceDraft = {
  serviceOfferingId: '',
  state: 'MA',
  city: '',
  multiplier: '1',
  basePrice: '0.00',
  active: true,
};

function formatCurrency(cents: number) {
  return (cents / 100).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' });
}

function toDraft(price?: AdminRegionalPrice): RegionalPriceDraft {
  if (!price) return { ...EMPTY_DRAFT };
  return {
    serviceOfferingId: price.serviceOfferingId,
    state: price.state,
    city: price.city ?? '',
    multiplier: String(price.multiplier),
    basePrice: (price.basePriceCents / 100).toFixed(2),
    active: price.active,
  };
}

export default function RegionalSettings() {
  const navigate = useNavigate();
  const [offerings, setOfferings] = useState<AdminRegionalPriceOffering[]>([]);
  const [prices, setPrices] = useState<AdminRegionalPrice[]>([]);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [formError, setFormError] = useState<string | null>(null);
  const [editorOpen, setEditorOpen] = useState(false);
  const [editing, setEditing] = useState<AdminRegionalPrice | null>(null);
  const [draft, setDraft] = useState<RegionalPriceDraft>(EMPTY_DRAFT);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const response = await api.get<AdminRegionalPricesResponse>('/admin/regional-prices');
      setOfferings(response.offerings);
      setPrices(response.data);
      setError(null);
    } catch (cause) {
      if ((cause as { status?: number })?.status === 401) {
        setToken(null);
        navigate('/login', { replace: true });
        return;
      }
      setError(cause instanceof Error ? cause.message : 'Erro ao carregar configurações regionais.');
    } finally {
      setLoading(false);
    }
  }, [navigate]);

  useEffect(() => { void load(); }, [load]);

  function openEditor(price?: AdminRegionalPrice) {
    setEditing(price ?? null);
    setDraft(toDraft(price));
    setFormError(null);
    setEditorOpen(true);
  }

  async function save() {
    const multiplier = Number(draft.multiplier);
    const basePrice = Number(draft.basePrice.replace(',', '.'));
    if (!draft.serviceOfferingId || !/^[a-z]{2}$/i.test(draft.state.trim())) {
      setFormError('Selecione um serviço e informe a sigla do estado.');
      return;
    }
    if (!Number.isFinite(multiplier) || multiplier <= 0 || multiplier > 2) {
      setFormError('O multiplicador deve ser maior que zero e no máximo 2.');
      return;
    }
    if (!draft.basePrice.trim() || !Number.isFinite(basePrice) || basePrice < 0 || basePrice > 100_000) {
      setFormError('Informe um preço entre R$ 0,00 e R$ 100.000,00.');
      return;
    }

    setSaving(true);
    setFormError(null);
    const payload = {
      serviceOfferingId: draft.serviceOfferingId,
      state: draft.state.trim().toUpperCase(),
      city: draft.city.trim() || null,
      multiplier,
      basePriceCents: Math.round(basePrice * 100),
      active: draft.active,
    };
    try {
      if (editing) {
        await api.patch(`/admin/regional-prices/${editing.id}`, payload);
      } else {
        await api.post('/admin/regional-prices', payload);
      }
      setEditing(null);
      setEditorOpen(false);
      await load();
    } catch (cause) {
      setFormError(cause instanceof Error ? cause.message : 'Não foi possível salvar a regra regional.');
    } finally {
      setSaving(false);
    }
  }

  return (
    <section>
      <header className="mb-6 flex flex-wrap items-center justify-between gap-4">
        <div>
          <h1 className="text-2xl font-bold text-gray-900 dark:text-white">Configurações regionais</h1>
          <p className="text-sm text-gray-500 dark:text-slate-400">
            Gerencie preços por serviço, estado e cidade. Regras sem cidade valem para todo o estado.
          </p>
        </div>
        <button className="rounded-lg bg-blue-600 px-4 py-2.5 text-sm font-medium text-white shadow-md transition-colors hover:bg-blue-700" type="button" onClick={() => openEditor()}>
          Nova regra
        </button>
      </header>

      {error && <div className="error-msg" role="alert">{error}</div>}
      {loading && prices.length === 0 && <div className="loading">Carregando regras regionais…</div>}
      {!loading && prices.length === 0 && !error && (
        <div className="empty">
          Nenhuma regra cadastrada. Adicione uma regra para definir preço regional de um serviço.
        </div>
      )}

      {prices.length > 0 && (
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>Serviço</th>
                <th>Região</th>
                <th>Preço base</th>
                <th>Multiplicador</th>
                <th>Status</th>
                <th>Ações</th>
              </tr>
            </thead>
            <tbody>
              {prices.map((price) => (
                <tr key={price.id}>
                  <td>{price.serviceTitle}</td>
                  <td>{price.city ? `${price.city}/${price.state}` : `Todo o estado ${price.state}`}</td>
                  <td>{formatCurrency(price.basePriceCents)}</td>
                  <td>{price.multiplier.toLocaleString('pt-BR', { maximumFractionDigits: 2 })}x</td>
                  <td>
                    <span className={`badge ${price.active ? 'green' : 'gray'}`}>
                      {price.active ? 'Ativa' : 'Inativa'}
                    </span>
                  </td>
                  <td><button className="btn btn-sm" type="button" onClick={() => openEditor(price)}>Editar</button></td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {editorOpen && (
        <div className="drawer-backdrop" onClick={() => setEditorOpen(false)}>
          <aside className="drawer drawer-narrow" onClick={(event) => event.stopPropagation()}>
            <header className="drawer-head">
              <h2>{editing ? 'Editar regra regional' : 'Nova regra regional'}</h2>
              <button className="drawer-close" type="button" onClick={() => setEditorOpen(false)} aria-label="Fechar">×</button>
            </header>
            <div className="drawer-body">
              {formError && <div className="error-msg" role="alert">{formError}</div>}
              <label className="field">
                <span>Serviço</span>
                <select
                  value={draft.serviceOfferingId}
                  onChange={(event) => setDraft({ ...draft, serviceOfferingId: event.target.value })}
                  required
                >
                  <option value="">Selecione</option>
                  {offerings.map((offering) => (
                    <option key={offering.id} value={offering.id}>
                      {offering.title} ({offering.professionCode})
                    </option>
                  ))}
                </select>
              </label>
              <label className="field">
                <span>Estado (UF)</span>
                <input
                  value={draft.state}
                  maxLength={2}
                  onChange={(event) => setDraft({ ...draft, state: event.target.value.toUpperCase() })}
                  required
                />
              </label>
              <label className="field">
                <span>Cidade (opcional)</span>
                <input
                  value={draft.city}
                  onChange={(event) => setDraft({ ...draft, city: event.target.value })}
                  placeholder="Em branco para todo o estado"
                />
              </label>
              <label className="field">
                <span>Preço base (R$)</span>
                <input
                  type="number"
                  min="0"
                  max="100000"
                  step="0.01"
                  value={draft.basePrice}
                  onChange={(event) => setDraft({ ...draft, basePrice: event.target.value })}
                  required
                />
              </label>
              <label className="field">
                <span>Multiplicador regional</span>
                <input
                  type="number"
                  min="0.01"
                  max="2"
                  step="0.01"
                  value={draft.multiplier}
                  onChange={(event) => setDraft({ ...draft, multiplier: event.target.value })}
                  required
                />
              </label>
              <label className="field">
                <span>Status da regra</span>
                <select
                  value={draft.active ? 'true' : 'false'}
                  onChange={(event) => setDraft({ ...draft, active: event.target.value === 'true' })}
                >
                  <option value="true">Ativa</option>
                  <option value="false">Inativa</option>
                </select>
              </label>
              <button className="btn btn-primary" type="button" onClick={() => void save()} disabled={saving}>
                {saving ? 'Salvando…' : 'Salvar regra'}
              </button>
            </div>
          </aside>
        </div>
      )}
    </section>
  );
}
