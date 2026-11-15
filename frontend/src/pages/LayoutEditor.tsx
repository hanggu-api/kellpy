import { useCallback, useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';
import type { HomeLayout, LayoutBlock, ScreenDefinition } from '../api';
import AppAppearanceEditor from './AppAppearanceEditor';
import PushNotificationComposer from './PushNotificationComposer';

/** Blocos que o app Flutter sabe renderizar, com a descrição para o admin. */
const CLIENT_BLOCK_TYPES: Record<string, string> = {
  destination: 'Campo de destino',
  route_summary: 'Resumo da rota',
  ride_options: 'Meios de transporte',
  payment_selector: 'Formas de pagamento',
  map_appearance: 'Aparência do mapa',
  banner: 'Banner promocional',
};

const PROVIDER_BLOCK_TYPES: Record<string, string> = {
  banner: 'Banner promocional',
  availability_toggle: 'Toggle disponível/offline',
  earnings_summary: 'Resumo de ganhos',
  offer_feed: 'Feed de chamadas',
  offer_modal: 'Modal de oferta (mapa x card)',
};

const SCREEN_FIELDS: Record<string, Array<{ name: string; label: string; keyboard?: string; obscure?: boolean }>> = {
  login: [
    { name: 'identifier', label: 'Telefone ou e-mail' },
    { name: 'password', label: 'Senha', obscure: true },
  ],
  register: [
    { name: 'role', label: 'Tipo de conta' },
    { name: 'name', label: 'Nome completo' },
    { name: 'phone', label: 'Telefone', keyboard: 'phone' },
    { name: 'email', label: 'E-mail', keyboard: 'email' },
    { name: 'password', label: 'Senha', obscure: true },
    { name: 'vehicleType', label: 'Tipo de veículo' },
    { name: 'vehicleBrand', label: 'Marca do veículo' },
    { name: 'vehicleModel', label: 'Modelo do veículo' },
    { name: 'vehicleColor', label: 'Cor do veículo' },
    { name: 'vehicleYear', label: 'Ano do veículo' },
  ],
  client_profile: [
    { name: 'name', label: 'Nome completo' },
    { name: 'phone', label: 'Telefone', keyboard: 'phone' },
    { name: 'email', label: 'E-mail', keyboard: 'email' },
    { name: 'currentPassword', label: 'Senha atual', obscure: true },
    { name: 'newPassword', label: 'Nova senha', obscure: true },
    { name: 'subject', label: 'Assunto' },
    { name: 'message', label: 'Mensagem' },
  ],
  client_ride_status: [{ name: 'cancelReason', label: 'Motivo do cancelamento' }],
  client_food: [
    { name: 'query', label: 'Buscar estabelecimento' },
    { name: 'category', label: 'Categoria' },
  ],
  client_pharmacies: [
    { name: 'query', label: 'Buscar medicamento' },
    { name: 'medicineId', label: 'Medicamento selecionado' },
    { name: 'pharmacyId', label: 'Farmácia selecionada' },
  ],
  client_rating: [
    { name: 'rating', label: 'Nota' },
    { name: 'comment', label: 'Comentário' },
  ],
  client_notifications: [{ name: 'filter', label: 'Filtro' }],
  provider_verification: [
    { name: 'vehicleType', label: 'Tipo de veículo' },
    { name: 'vehicleModel', label: 'Modelo do veículo' },
    { name: 'vehicleColor', label: 'Cor do veículo' },
    { name: 'vehiclePlate', label: 'Placa' },
    { name: 'assetType', label: 'Documento para enviar' },
  ],
  provider_profile: [
    { name: 'bio', label: 'Apresentação' },
    { name: 'radius', label: 'Raio de atendimento' },
    { name: 'vehicleType', label: 'Tipo de veículo' },
    { name: 'vehicleModel', label: 'Modelo do veículo' },
    { name: 'vehicleColor', label: 'Cor do veículo' },
    { name: 'vehiclePlate', label: 'Placa' },
  ],
};

const SCREEN_SELECTS: Record<string, Record<string, { label: string; options: Array<{ key: string; label: string }> }>> = {
  register: {
    role: {
      label: 'Tipo de conta',
      options: [
        { key: 'CLIENT', label: 'Passageiro' },
        { key: 'PROVIDER', label: 'Motorista' },
      ],
    },
    vehicleType: {
      label: 'Tipo de veículo',
      options: [
        { key: 'carro', label: 'Carro' },
        { key: 'moto', label: 'Moto' },
      ],
    },
  },
  client_rating: {
    rating: {
      label: 'Nota',
      options: [1, 2, 3, 4, 5].map((value) => ({
        key: String(value),
        label: `${value} estrelas`,
      })),
    },
  },
  client_food: {
    category: {
      label: 'Categoria',
      options: [
        { key: '', label: 'Todas' },
        { key: 'restaurant', label: 'Restaurante' },
        { key: 'pizza', label: 'Pizza' },
        { key: 'burger', label: 'Hambúrguer' },
        { key: 'cafe', label: 'Café' },
        { key: 'bakery', label: 'Padaria' },
      ],
    },
  },
  client_notifications: {
    filter: {
      label: 'Filtro',
      options: [
        { key: 'all', label: 'Todas' },
        { key: 'ride', label: 'Viagens' },
        { key: 'system', label: 'Sistema' },
      ],
    },
  },
  provider_verification: {
    vehicleType: {
      label: 'Tipo de veículo',
      options: [
        { key: 'carro', label: 'Carro' },
        { key: 'moto', label: 'Moto' },
      ],
    },
    assetType: {
      label: 'Documento',
      options: [
        { key: 'ID_FRONT', label: 'Documento — frente' },
        { key: 'ID_BACK', label: 'Documento — verso' },
        { key: 'VEHICLE_PHOTO', label: 'Foto do veículo' },
        { key: 'VEHICLE_VIDEO', label: 'Vídeo do veículo' },
      ],
    },
  },
  provider_profile: {
    vehicleType: {
      label: 'Tipo de veículo',
      options: [
        { key: 'carro', label: 'Carro' },
        { key: 'moto', label: 'Moto' },
      ],
    },
  },
};
const SCREEN_BLOCK_TYPES: Record<string, string> = {
  screen_title: 'Título da tela',
  native_content: 'Conteúdo funcional do app',
  text_block: 'Texto',
  field: 'Campo de formulário',
  select: 'Lista de opções',
  action_button: 'Botão de ação',
  list_row: 'Linha informativa',
  banner: 'Banner informativo',
  spacer: 'Espaçamento',
  divider: 'Separador',
  section: 'Seção',
  card: 'Cartão informativo',
  key_value: 'Rótulo e valor',
  status_badge: 'Indicador de status',
};

type EditableBlock = {
  type: string;
  order: number;
  title: string;
  enabled: boolean;
  props: Record<string, unknown>;
  visibleWhen: Record<string, unknown>;
};

/** Converte o bloco do servidor para o estado editável da tela. */
function toEditable(block: LayoutBlock): EditableBlock {
  return {
    type: block.type,
    order: block.order,
    title: block.title ?? '',
    enabled: block.enabled !== false,
    props: { ...block.props },
    visibleWhen: { ...block.visibleWhen },
  };
}

/** Lê uma lista de objetos simples (options/methods) dentro de props. */
function readList(props: Record<string, unknown>, key: string): Array<Record<string, unknown>> {
  const raw = props[key];
  return Array.isArray(raw) ? (raw as Array<Record<string, unknown>>) : [];
}

/** Converte o input numérico em inteiro, respeitando a faixa do backend. */
function toInt(raw: string, fallback: number, min = 1, max = 12): number {
  const value = Number.parseInt(raw, 10);
  if (Number.isNaN(value)) return fallback;
  return Math.min(max, Math.max(min, value));
}

function createBlock(type: string, order: number, actionIds: readonly string[] = [], screenKey = ''): EditableBlock {
  const titles: Record<string, string> = { 
    destination: 'Para onde vamos?',
    route_summary: 'Resumo da rota',
    ride_options: 'Meios de transporte',
    payment_selector: 'Forma de pagamento',
    map_appearance: 'Aparência do mapa',
    banner: 'Aviso',
    availability_toggle: 'Disponibilidade',
    earnings_summary: 'Ganhos de hoje',
    offer_feed: 'Chamadas por perto',
    offer_modal: 'Modal de oferta',
    login: 'Tela de Login',
    register: 'Tela de Registro',
    section: 'Seção',
    card: 'Informação',
    key_value: 'Detalhe',
    status_badge: 'Status',
  };
  const props: Record<string, unknown> = {
    ...(type === 'destination' ? { placeholder: 'Digite o destino' } : {}),
    ...(type === 'route_summary' ? { showDistance: true, showDuration: true } : {}),
    ...(type === 'ride_options'
      ? {
          options: [
            {
              key: 'carro',
              label: 'Carro',
              icon: 'directions_car',
              color: '#1565C0',
              enabled: true,
            },
            {
              key: 'moto',
              label: 'Moto',
              icon: 'two_wheeler',
              color: '#0B8F72',
              enabled: true,
            },
          ],
        }
      : {}),
    ...(type === 'payment_selector'
      ? {
          defaultMethod: 'PIX',
          methods: [
      { key: 'PIX', label: 'Pix', icon: 'pix', enabled: true },
            {
              key: 'CARD',
              label: 'Cartão',
              icon: 'credit_card',
              enabled: true,
            },
          ],
        }
      : {}),
    ...(type === 'map_appearance'
      ? {
      originIcon: 'trip_origin_rounded',
      originColor: '#1565C0',
      destinationIcon: 'flag_rounded',
      destinationColor: '#D32F2F',
      routeColor: '#1565C0',
      routeWidth: 5,
        }
      : {}),
    ...(type === 'banner' ? { text: '', backgroundColor: '#E8F2FF', textColor: '#123B66' } : {}),
    ...(type === 'availability_toggle' ? { onlineLabel: 'VOCÊ ESTÁ ONLINE', offlineLabel: 'VOCÊ ESTÁ OFFLINE' } : {}),
    ...(type === 'earnings_summary' ? { showTrips: true, showAverage: true } : {}),
    ...(type === 'offer_feed' ? { searchingText: 'Procurando corridas na sua área…' } : {}),
    ...(type === 'offer_modal'
      ? {
          mapFlex: 5,
          cardFlex: 1,
          cardAtTop: false,
          declineWidth: 110,
          buttonHeight: 54,
          showFareCard: true,
          showFinancialSummary: true,
        }
      : {}),
    ...(type === 'text_block' ? { text: '', style: 'body' } : {}),
    ...(type === 'field'
      ? (() => {
          const field = SCREEN_FIELDS[screenKey]?.find(
            (candidate) => !['role', 'vehicleType', 'rating', 'category', 'filter', 'assetType'].includes(candidate.name),
      ) ?? { name: 'custom', label: 'Campo' };
      return {
        name: field.name,
        label: field.label,
        keyboard: field.keyboard ?? 'text',
        obscureText: field.obscure ?? false,
        required: true,
        maxLength: field.name === 'message' ? 1000 : 120,
        maxLines: field.name === 'message' ? 4 : 1,
      };
        })()
      : {}),
    ...(type === 'select'
      ? (() => {
      const firstSelection = Object.entries(SCREEN_SELECTS[screenKey] ?? {})[0];
      const [name, selection] = firstSelection ?? ['custom', { label: 'Opção', options: [] }];
      return {
        name,
        label: selection.label,
        required: true,
            options: selection.options.map((option) => ({
              ...option,
              enabled: true,
            })),
      };
        })()
      : {}),
    ...(type === 'action_button'
      ? {
          actionId: actionIds[0] ?? '',
          label: 'Continuar',
          labelSaving: 'Aguarde…',
        }
      : {}),
    ...(type === 'list_row' ? { text: '', subtitle: '', icon: 'info', showChevron: false } : {}),
    ...(type === 'section' ? { subtitle: '' } : {}),
    ...(type === 'card' ? { text: '', subtitle: '', backgroundColor: '#FFFFFF' } : {}),
    ...(type === 'key_value' ? { label: 'Rótulo', value: '' } : {}),
    ...(type === 'status_badge' ? { text: 'Ativo', backgroundColor: '#E8F5E9', textColor: '#1B5E20' } : {}),
    ...(type === 'spacer' ? { size: 16 } : {}),
    ...(type === 'divider' ? { height: 1 } : {}),
  };
  return {
    type,
    order,
    title: titles[type] ?? type,
    enabled: true,
    props,
    visibleWhen: ['route_summary', 'ride_options', 'payment_selector'].includes(type)
      ? { requiresDestination: true }
      : type === 'offer_feed'
        ? { requiresAvailable: true }
        : {},
  };
}

export default function LayoutEditor() {
  const navigate = useNavigate();
  const [mode, setMode] = useState<'LAYOUT' | 'APPEARANCE' | 'PUSH'>('LAYOUT');
  const [audience, setAudience] = useState<'CLIENT' | 'PROVIDER' | 'SCREEN'>('CLIENT');
  const [newBlockType, setNewBlockType] = useState('banner');
  const [screenKey, setScreenKey] = useState('login');
  const [screens, setScreens] = useState<ScreenDefinition[]>([]);
  const [layout, setLayout] = useState<HomeLayout | null>(null);
  const [blocks, setBlocks] = useState<EditableBlock[]>([]);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [saved, setSaved] = useState<string | null>(null);

  const load = useCallback(
    async (target: 'CLIENT' | 'PROVIDER' | 'SCREEN') => {
    setLoading(true);
    setError(null);
    try {
      let data: HomeLayout;
      if (target === 'SCREEN') {
          const definitions = screens.length > 0 ? screens : await api.get<ScreenDefinition[]>('/layout/screens');
        if (screens.length === 0) setScreens(definitions);
          const selectedKey = definitions.some((screen) => screen.key === screenKey) ? screenKey : definitions[0]?.key;
        if (!selectedKey) throw new Error('O backend não publicou telas configuráveis.');
        if (selectedKey !== screenKey) setScreenKey(selectedKey);
          const query = new URLSearchParams({
            key: selectedKey,
            includeDisabled: 'true',
          });
        data = await api.get<HomeLayout>(`/layout/screen?${query}`);
      } else {
        data = await api.get<HomeLayout>(`/layout/home?audience=${target}&includeDisabled=true`);
      }
      setLayout(data);
      setBlocks([...data.blocks].sort((a, b) => a.order - b.order).map(toEditable));
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Erro ao carregar o layout');
    } finally {
      setLoading(false);
    }
    },
    [screenKey, screens],
  );

  useEffect(() => {
    if (mode === 'LAYOUT') load(audience);
  }, [audience, load, mode]);
  const selectedScreen = screens.find((screen) => screen.key === screenKey);
  const bindingListId = `sdui-bindings-${screenKey}`;

  function patch(index: number, changes: Partial<EditableBlock>) {
    setBlocks((prev) => prev.map((b, i) => (i === index ? { ...b, ...changes } : b)));
  }

  function patchProps(index: number, changes: Record<string, unknown>) {
    setBlocks((prev) => prev.map((b, i) => (i === index ? { ...b, props: { ...b.props, ...changes } } : b)));
  }

  function addBlock() {
    const actions = screens.find((screen) => screen.key === screenKey)?.actions ?? [];
    setBlocks((prev) => [...prev, createBlock(newBlockType, (prev.length + 1) * 10, actions, screenKey)]);
  }

  /** Atualiza um item de props.options / props.methods sem perder os demais campos. */
  function patchListItem(index: number, listKey: string, itemKey: string, changes: Record<string, unknown>) {
    setBlocks((prev) =>
      prev.map((b, i) => {
      if (i !== index) return b;
      const list = readList(b.props, listKey).map((o) => (o.key === itemKey ? { ...o, ...changes } : o));
      return { ...b, props: { ...b.props, [listKey]: list } };
      }),
    );
  }

  function move(index: number, delta: number) {
    setBlocks((prev) => {
      const next = [...prev];
      const target = index + delta;
      if (target < 0 || target >= next.length) return prev;
      [next[index], next[target]] = [next[target], next[index]];
      return next.map((b, i) => ({ ...b, order: (i + 1) * 10 }));
    });
  }

  async function save() {
    if (!layout) return;
    setSaving(true);
    setError(null);
    setSaved(null);
    try {
      const payload = {
        key: layout.key,
        title: layout.title,
        audience: audience === 'SCREEN' ? 'BOTH' : audience,
        active: true,
        blocks: blocks.map((b, i) => ({
          type: b.type,
          order: (i + 1) * 10,
          enabled: b.enabled,
          title: b.title || undefined,
          props: b.props,
          visibleWhen: b.visibleWhen,
        })),
      };
      const updated = await api.put<HomeLayout>(audience === 'SCREEN' ? '/layout/screen' : '/layout/home', payload);
      setLayout(updated);
      setBlocks([...updated.blocks].sort((a, b) => a.order - b.order).map(toEditable));
      setSaved(`Salvo. Versão ${updated.version} — o app recebe em até 60s.`);
    } catch (e) {
      const message = e instanceof Error ? e.message : 'Erro ao salvar';
      if (message.includes('401')) {
        setToken(null);
        navigate('/login', { replace: true });
        return;
      }
      setError(message);
    } finally {
      setSaving(false);
    }
  }
  return (
    <>
      <h1 className="page-title">Layout do App</h1>
      <p className="page-subtitle">Gerencie conteúdo e aparência dos apps de passageiro e motorista por aqui.</p>

      <div className="layout-mode-switch audience-switch">
        <button className={mode === 'LAYOUT' ? 'active' : ''} onClick={() => setMode('LAYOUT')}>
          Conteúdo das telas
        </button>
        <button
          className={mode === 'APPEARANCE' ? 'active' : ''}
          onClick={() => {
            if (audience === 'SCREEN') setAudience('CLIENT');
            setMode('APPEARANCE');
          }}
        >
          Aparência geral
        </button>
        <button
          className={mode === 'PUSH' ? 'active' : ''}
          onClick={() => {
            if (audience === 'SCREEN') setAudience('CLIENT');
            setMode('PUSH');
          }}
        >
          Notificações push
        </button>
      </div>

      <div className="layout-toolbar">
        {mode !== 'PUSH' && (
        <div className="audience-switch">
          {(['CLIENT', 'PROVIDER'] as const).map((value) => (
              <button key={value} className={audience === value ? 'active' : ''} onClick={() => setAudience(value)}>
              {value === 'CLIENT' ? 'Passageiro' : 'Motorista'}
            </button>
          ))}
            {mode === 'LAYOUT' && (
              <button className={audience === 'SCREEN' ? 'active' : ''} onClick={() => setAudience('SCREEN')}>
            Perfil do motorista
          </button>
            )}
        </div>
        )}
        {mode === 'LAYOUT' && audience === 'SCREEN' && screens.length > 0 && (
          <label className="field">
            <span>Tela</span>
            <select value={screenKey} onChange={(event) => setScreenKey(event.target.value)}>
              {screens.map((screen) => (
                <option key={screen.key} value={screen.key}>
                  {screen.title}
                </option>
              ))}
            </select>
          </label>
        )}
        {mode === 'LAYOUT' && layout && (
          <span className={`layout-source ${layout.source}`}>
            {layout.source === 'db'
              ? `No banco · v${layout.version} · schema ${layout.schemaVersion ?? 1}`
              : 'Padrão do servidor (ainda sem layout salvo)'}
          </span>
        )}
      </div>
      {mode === 'LAYOUT' && audience === 'SCREEN' && (
        <datalist id={bindingListId}>
          {(selectedScreen?.bindings ?? []).map((binding) => (
            <option key={binding} value={binding} />
          ))}
        </datalist>
      )}

      {mode === 'APPEARANCE' && audience !== 'SCREEN' && <AppAppearanceEditor audience={audience} />}
      {mode === 'PUSH' && <PushNotificationComposer />}

      {mode === 'LAYOUT' && !loading && layout && (
        <div className="block-actions">
          <select value={newBlockType} onChange={(event) => setNewBlockType(event.target.value)}>
            {Object.entries(
              audience === 'SCREEN' ? SCREEN_BLOCK_TYPES : audience === 'PROVIDER' ? PROVIDER_BLOCK_TYPES : CLIENT_BLOCK_TYPES,
            ).map(([type, label]) => (
              <option key={type} value={type}>
                {label}
              </option>
            ))}
          </select>
          <button type="button" onClick={addBlock}>
            Adicionar bloco
          </button>
        </div>
      )}

      {mode === 'LAYOUT' && error && <div className="error-msg">{error}</div>}
      {mode === 'LAYOUT' && saved && <div className="success-msg">{saved}</div>}
      {mode === 'LAYOUT' && loading && <div className="loading">Carregando layout…</div>}
      {mode === 'LAYOUT' && !loading && blocks.length === 0 && <div className="empty">Nenhum bloco para esta tela.</div>}

      {mode === 'LAYOUT' &&
        blocks.map((block, index) => (
        <div key={`${block.type}-${index}`} className={`block-card${block.enabled ? '' : ' disabled'}`}>
          <div className="block-head">
            <div className="block-id">
              <span className="block-order">{index + 1}</span>
                <b>
                  {(audience === 'SCREEN' ? SCREEN_BLOCK_TYPES : audience === 'PROVIDER' ? PROVIDER_BLOCK_TYPES : CLIENT_BLOCK_TYPES)[
                    block.type
                  ] ?? block.type}
                </b>
              <code>{block.type}</code>
            </div>
            <div className="block-actions">
                <button onClick={() => move(index, -1)} disabled={index === 0} title="Subir">
                  ↑
                </button>
                <button onClick={() => move(index, 1)} disabled={index === blocks.length - 1} title="Descer">
                ↓
              </button>
              <button
                onClick={() => patch(index, { enabled: !block.enabled })}
                disabled={audience === 'SCREEN' && selectedScreen?.nativeContentRequired === true && block.type === 'native_content'}
                  title={
                    selectedScreen?.nativeContentRequired && block.type === 'native_content' ? 'Conteúdo seguro obrigatório' : undefined
                  }
              >
                {block.enabled ? 'Desativar' : 'Ativar'}
              </button>
            </div>
          </div>

          <label className="field">
            <span>Título exibido</span>
              <input value={block.title} onChange={(e) => patch(index, { title: e.target.value })} placeholder="Sem título" />
          </label>
          {block.type === 'ride_options' && (
            <div className="option-list">
              <span className="field-label">Meios exibidos</span>
              {readList(block.props, 'options').map((opt) => (
                <div key={String(opt.key)} className="option-row">
                  <input
                    value={String(opt.label ?? '')}
                      onChange={(e) =>
                        patchListItem(index, 'options', String(opt.key), {
                          label: e.target.value,
                        })
                      }
                  />
                  <input
                    type="color"
                    value={String(opt.color ?? '#1565C0')}
                      onChange={(e) =>
                        patchListItem(index, 'options', String(opt.key), {
                          color: e.target.value,
                        })
                      }
                    title="Cor do card"
                  />
                  <code>{String(opt.key)}</code>
                  <button
                    type="button"
                      onClick={() =>
                        patchListItem(index, 'options', String(opt.key), {
                      enabled: opt.enabled === false,
                        })
                      }
                  >
                    {opt.enabled === false ? 'Ativar' : 'Desativar'}
                  </button>
                </div>
              ))}
            </div>
          )}

          {block.type === 'payment_selector' && (
            <div className="option-list">
              <span className="field-label">Formas de pagamento (na ordem exibida)</span>
              <label className="field">
                <span>Forma selecionada inicialmente</span>
                <select
                  value={String(block.props.defaultMethod ?? '')}
                  onChange={(event) => patchProps(index, { defaultMethod: event.target.value })}
                >
                  {readList(block.props, 'methods')
                    .filter((opt) => opt.enabled !== false)
                    .map((opt) => (
                      <option key={String(opt.key)} value={String(opt.key)}>
                        {String(opt.label ?? opt.key)}
                      </option>
                    ))}
                </select>
              </label>
              {readList(block.props, 'methods').map((opt) => (
                <div key={String(opt.key)} className="option-row">
                  <input
                    value={String(opt.label ?? '')}
                      onChange={(e) =>
                        patchListItem(index, 'methods', String(opt.key), {
                          label: e.target.value,
                        })
                      }
                  />
                  <code>{String(opt.key)}</code>
                  <button
                    type="button"
                      onClick={() =>
                        patchListItem(index, 'methods', String(opt.key), {
                      enabled: opt.enabled === false,
                        })
                      }
                  >
                    {opt.enabled === false ? 'Ativar' : 'Desativar'}
                  </button>
                </div>
              ))}
            </div>
          )}

          {block.type === 'map_appearance' && (
            <>
              <div className="two-fields">
                <label className="field">
                  <span>Ícone de origem</span>
                  <select
                    value={String(block.props.originIcon ?? 'trip_origin_rounded')}
                    onChange={(event) => patchProps(index, { originIcon: event.target.value })}
                  >
                    {[
                        'trip_origin_rounded',
                        'location_on_rounded',
                        'flag_rounded',
                        'place_rounded',
                        'home_rounded',
                        'store_rounded',
                        'local_taxi_rounded',
                        'pin_drop_rounded',
                        'navigation_rounded',
                        'my_location_rounded',
                        'gps_fixed_rounded',
                        'map_rounded',
                    ].map((icon) => (
                        <option key={icon} value={icon}>
                          {icon}
                        </option>
                    ))}
                  </select>
                </label>
                <label className="field">
                  <span>Cor da origem</span>
                  <input
                    type="color"
                    value={String(block.props.originColor ?? '#1565C0')}
                    onChange={(event) => patchProps(index, { originColor: event.target.value })}
                  />
                </label>
              </div>
              <div className="two-fields">
                <label className="field">
                  <span>Ícone de destino</span>
                  <select
                    value={String(block.props.destinationIcon ?? 'flag_rounded')}
                      onChange={(event) =>
                        patchProps(index, {
                          destinationIcon: event.target.value,
                        })
                      }
                  >
                    {[
                        'trip_origin_rounded',
                        'location_on_rounded',
                        'flag_rounded',
                        'place_rounded',
                        'home_rounded',
                        'store_rounded',
                        'local_taxi_rounded',
                        'pin_drop_rounded',
                        'navigation_rounded',
                        'my_location_rounded',
                        'gps_fixed_rounded',
                        'map_rounded',
                    ].map((icon) => (
                        <option key={icon} value={icon}>
                          {icon}
                        </option>
                    ))}
                  </select>
                </label>
                <label className="field">
                  <span>Cor do destino</span>
                  <input
                    type="color"
                    value={String(block.props.destinationColor ?? '#D32F2F')}
                      onChange={(event) =>
                        patchProps(index, {
                          destinationColor: event.target.value,
                        })
                      }
                  />
                </label>
              </div>
              <div className="two-fields">
                <label className="field">
                  <span>Cor da rota</span>
                  <input
                    type="color"
                    value={String(block.props.routeColor ?? '#1565C0')}
                    onChange={(event) => patchProps(index, { routeColor: event.target.value })}
                  />
                </label>
                <label className="field">
                  <span>Espessura da rota (px)</span>
                  <input
                    type="number"
                    min={2}
                    max={12}
                    step={0.5}
                    value={Number(block.props.routeWidth ?? 5)}
                      onChange={(event) =>
                        patchProps(index, {
                          routeWidth: Number(event.target.value) || 5,
                        })
                      }
                  />
                </label>
              </div>
            </>
          )}

          {block.type === 'banner' && (
            <>
              <label className="field">
                <span>Mensagem do banner</span>
                <textarea
                  value={String(block.props.text ?? '')}
                  maxLength={500}
                  onChange={(event) => patchProps(index, { text: event.target.value })}
                />
              </label>
              <div className="two-fields">
                <label className="field">
                  <span>Fundo</span>
                  <input
                    type="color"
                    value={String(block.props.backgroundColor ?? '#E8F2FF')}
                      onChange={(event) =>
                        patchProps(index, {
                          backgroundColor: event.target.value,
                        })
                      }
                  />
                </label>
                <label className="field">
                  <span>Texto</span>
                  <input
                    type="color"
                    value={String(block.props.textColor ?? '#123B66')}
                    onChange={(event) => patchProps(index, { textColor: event.target.value })}
                  />
                </label>
              </div>
            </>
          )}

          {block.type === 'text_block' && (
            <div className="two-fields">
              <label className="field">
                <span>Texto</span>
                <textarea
                  value={String(block.props.text ?? '')}
                  maxLength={1000}
                  onChange={(event) => patchProps(index, { text: event.target.value })}
                />
              </label>
              <label className="field">
                <span>Estilo</span>
                <select
                  value={String(block.props.style ?? 'body')}
                  onChange={(event) => patchProps(index, { style: event.target.value })}
                >
                  {['body', 'headline', 'subtitle', 'caption', 'button'].map((style) => (
                      <option key={style} value={style}>
                        {style}
                      </option>
                  ))}
                </select>
              </label>
                <label className="field">
                  <span>Vincular a dado do app (opcional)</span>
                  <input
                    value={String(block.props.binding ?? '')}
                    list={bindingListId}
                    onChange={(event) => patchProps(index, { binding: event.target.value })}
                    placeholder="provider.name"
                  />
                </label>
            </div>
          )}

          {block.type === 'field' && (
            <div className="two-fields">
              <label className="field">
                <span>Campo do formulário</span>
                  <select value={String(block.props.name ?? 'bio')} onChange={(event) => patchProps(index, { name: event.target.value })}>
                    {(SCREEN_FIELDS[screenKey] ?? [{ name: 'custom', label: 'Campo livre' }]).map(({ name, label }) => (
                      <option key={name} value={name}>
                        {label}
                      </option>
                    ))}
                </select>
              </label>
              <label className="field">
                <span>Rótulo</span>
                  <input value={String(block.props.label ?? '')} onChange={(event) => patchProps(index, { label: event.target.value })} />
              </label>
              <label className="field">
                <span>Texto de ajuda</span>
                  <input value={String(block.props.helper ?? '')} onChange={(event) => patchProps(index, { helper: event.target.value })} />
              </label>
              <label className="field">
                <span>Máximo de caracteres</span>
                <input
                  type="number"
                  min={1}
                  max={500}
                  value={Number(block.props.maxLength ?? 120)}
                    onChange={(event) =>
                      patchProps(index, {
                        maxLength: toInt(event.target.value, 120, 1, 500),
                      })
                    }
                />
              </label>
              <label className="check-inline">
                <input
                  type="checkbox"
                  checked={block.props.required === true}
                  onChange={(event) => patchProps(index, { required: event.target.checked })}
                />
                Campo obrigatório
              </label>
              <label className="check-inline">
                <input
                  type="checkbox"
                  checked={block.props.obscureText === true}
                  onChange={(event) => patchProps(index, { obscureText: event.target.checked })}
                />
                Ocultar texto digitado
              </label>
              <label className="field">
                <span>Teclado</span>
                <select
                  value={String(block.props.keyboard ?? 'text')}
                  onChange={(event) => patchProps(index, { keyboard: event.target.value })}
                >
                  {['text', 'number', 'email', 'phone', 'plate'].map((keyboard) => (
                      <option key={keyboard} value={keyboard}>
                        {keyboard}
                      </option>
                  ))}
                </select>
              </label>
            </div>
          )}

          {block.type === 'select' && (
            <>
              <label className="field">
                <span>Campo controlado</span>
                <select
                  value={String(block.props.name ?? '')}
                  onChange={(event) => {
                    const selection = SCREEN_SELECTS[screenKey]?.[event.target.value];
                      if (selection)
                        patchProps(index, {
                      name: event.target.value,
                      label: selection.label,
                          options: selection.options.map((option) => ({
                            ...option,
                            enabled: true,
                          })),
                      defaultValue: '',
                    });
                  }}
                >
                  {Object.entries(SCREEN_SELECTS[screenKey] ?? {}).map(([name, selection]) => (
                      <option key={name} value={name}>
                        {selection.label}
                      </option>
                  ))}
                </select>
              </label>
              <label className="field">
                <span>Rótulo</span>
                  <input value={String(block.props.label ?? '')} onChange={(event) => patchProps(index, { label: event.target.value })} />
              </label>
              <label className="field">
                <span>Valor inicial</span>
                <select
                  value={String(block.props.defaultValue ?? '')}
                  onChange={(event) => patchProps(index, { defaultValue: event.target.value })}
                >
                  <option value="">Nenhum</option>
                  {readList(block.props, 'options')
                    .filter((option) => option.enabled !== false)
                    .map((option) => (
                      <option key={String(option.key)} value={String(option.key)}>
                        {String(option.label ?? option.key)}
                      </option>
                    ))}
                </select>
              </label>
              <div className="option-list">
                <span className="field-label">Opções</span>
                {readList(block.props, 'options').map((option) => (
                  <div className="option-row" key={String(option.key)}>
                    <input
                      value={String(option.label ?? option.key)}
                        onChange={(event) =>
                          patchListItem(index, 'options', String(option.key), {
                            label: event.target.value,
                          })
                        }
                    />
                    <code>{String(option.key)}</code>
                    <button
                      type="button"
                        onClick={() =>
                          patchListItem(index, 'options', String(option.key), {
                            enabled: option.enabled === false,
                          })
                        }
                    >
                      {option.enabled === false ? 'Ativar' : 'Desativar'}
                    </button>
                  </div>
                ))}
              </div>
            </>
          )}

          {block.type === 'action_button' && (
            <div className="two-fields">
              <label className="field">
                <span>Ação permitida</span>
                <select
                  value={String(block.props.actionId ?? '')}
                  onChange={(event) => patchProps(index, { actionId: event.target.value })}
                >
                  {(screens.find((screen) => screen.key === screenKey)?.actions ?? []).map((action) => (
                      <option key={action} value={action}>
                        {action}
                      </option>
                  ))}
                </select>
              </label>
              <label className="field">
                <span>Texto do botão</span>
                  <input value={String(block.props.label ?? '')} onChange={(event) => patchProps(index, { label: event.target.value })} />
                </label>
                <label className="field">
                  <span>Estilo do botão</span>
                  <select
                    value={String(block.props.style ?? 'filled')}
                    onChange={(event) => patchProps(index, { style: event.target.value })}
                  >
                    <option value="filled">Preenchido</option>
                    <option value="outlined">Contornado</option>
                    <option value="text">Texto</option>
                  </select>
                </label>
              </div>
            )}

            {block.type === 'section' && (
              <label className="field">
                <span>Complemento</span>
                <input
                  value={String(block.props.subtitle ?? '')}
                  onChange={(event) => patchProps(index, { subtitle: event.target.value })}
                />
              </label>
            )}

            {(block.type === 'card' || block.type === 'status_badge') && (
              <div className="two-fields">
                <label className="field">
                  <span>{block.type === 'card' ? 'Texto do cartão' : 'Texto do status'}</span>
                  <input value={String(block.props.text ?? '')} onChange={(event) => patchProps(index, { text: event.target.value })} />
                </label>
                {block.type === 'card' && (
                  <label className="field">
                    <span>Complemento</span>
                    <input
                      value={String(block.props.subtitle ?? '')}
                      onChange={(event) => patchProps(index, { subtitle: event.target.value })}
                    />
                  </label>
                )}
                {block.type === 'card' && (
                  <label className="field">
                    <span>Vincular texto a dado do app (opcional)</span>
                    <input
                      value={String(block.props.binding ?? '')}
                      list={bindingListId}
                      onChange={(event) => patchProps(index, { binding: event.target.value })}
                      placeholder="provider.name"
                    />
                  </label>
                )}
                <label className="field">
                  <span>Cor de fundo</span>
                <input
                    type="color"
                    value={String(block.props.backgroundColor ?? '#FFFFFF')}
                    onChange={(event) => patchProps(index, { backgroundColor: event.target.value })}
                  />
                </label>
                {block.type === 'status_badge' && (
                  <label className="field">
                    <span>Cor do texto</span>
                    <input
                      type="color"
                      value={String(block.props.textColor ?? '#1B5E20')}
                      onChange={(event) => patchProps(index, { textColor: event.target.value })}
                    />
                  </label>
                )}
                {block.type === 'status_badge' && (
                  <label className="field">
                    <span>Vincular a dado do app (opcional)</span>
                    <input
                      value={String(block.props.binding ?? '')}
                      list={bindingListId}
                      onChange={(event) => patchProps(index, { binding: event.target.value })}
                      placeholder="provider.available"
                    />
                  </label>
                )}
              </div>
            )}

            {block.type === 'key_value' && (
              <div className="two-fields">
                <label className="field">
                  <span>Rótulo</span>
                  <input value={String(block.props.label ?? '')} onChange={(event) => patchProps(index, { label: event.target.value })} />
                </label>
                <label className="field">
                  <span>Valor</span>
                  <input value={String(block.props.value ?? '')} onChange={(event) => patchProps(index, { value: event.target.value })} />
                </label>
                <label className="field">
                  <span>Vincular valor a dado do app (opcional)</span>
                  <input
                    value={String(block.props.binding ?? '')}
                    onChange={(event) => patchProps(index, { binding: event.target.value })}
                    placeholder="history.count"
                />
              </label>
            </div>
          )}

          {block.type === 'list_row' && (
            <>
              <label className="field">
                <span>Texto</span>
                  <input value={String(block.props.text ?? '')} onChange={(event) => patchProps(index, { text: event.target.value })} />
              </label>
              <label className="field">
                <span>Complemento</span>
                <input
                  value={String(block.props.subtitle ?? '')}
                  onChange={(event) => patchProps(index, { subtitle: event.target.value })}
                />
              </label>
            </>
          )}

          {(block.type === 'spacer' || block.type === 'divider') && (
            <label className="field">
              <span>{block.type === 'spacer' ? 'Altura (px)' : 'Altura do separador (px)'}</span>
              <input
                type="number"
                min={1}
                max={200}
                value={Number(block.props[block.type === 'spacer' ? 'size' : 'height'] ?? (block.type === 'spacer' ? 16 : 1))}
                  onChange={(event) =>
                    patchProps(index, {
                  [block.type === 'spacer' ? 'size' : 'height']: toInt(event.target.value, block.type === 'spacer' ? 16 : 1, 1, 200),
                    })
                  }
              />
            </label>
          )}

          {block.type === 'availability_toggle' && (
            <div className="two-fields">
              <label className="field">
                <span>Texto quando online</span>
                <input
                  value={String(block.props.onlineLabel ?? '')}
                  onChange={(e) => patchProps(index, { onlineLabel: e.target.value })}
                />
              </label>
              <label className="field">
                <span>Texto quando offline</span>
                <input
                  value={String(block.props.offlineLabel ?? '')}
                  onChange={(e) => patchProps(index, { offlineLabel: e.target.value })}
                />
              </label>
            </div>
          )}

          {block.type === 'earnings_summary' && (
            <div className="checkboxes">
              <label>
                <input
                  type="checkbox"
                  checked={block.props.showTrips !== false}
                  onChange={(e) => patchProps(index, { showTrips: e.target.checked })}
                />
                Mostrar quantidade de viagens
              </label>
              <label>
                <input
                  type="checkbox"
                  checked={block.props.showAverage !== false}
                  onChange={(e) => patchProps(index, { showAverage: e.target.checked })}
                />
                Mostrar média por viagem
              </label>
            </div>
          )}

          {block.type === 'offer_modal' && (
            <div className="option-list">
              <span className="field-label">Proporção da tela do modal de oferta</span>
              <div className="two-fields">
                <label className="field">
                  <span>Peso do mapa (1–12)</span>
                  <input
                    type="number"
                    min={1}
                    max={12}
                    value={Number(block.props.mapFlex ?? 6)}
                    onChange={(e) => patchProps(index, { mapFlex: toInt(e.target.value, 6) })}
                  />
                </label>
                <label className="field">
                  <span>Peso do card (1–12)</span>
                  <input
                    type="number"
                    min={1}
                    max={12}
                    value={Number(block.props.cardFlex ?? 6)}
                      onChange={(e) =>
                        patchProps(index, {
                          cardFlex: toInt(e.target.value, 6),
                        })
                      }
                  />
                </label>
              </div>
              <div className="flex-preview">
                <div className="flex-preview-map" style={{ flex: Number(block.props.mapFlex ?? 6) }}>
                  Mapa
                </div>
                <div className="flex-preview-card" style={{ flex: Number(block.props.cardFlex ?? 6) }}>
                  Card
                </div>
              </div>
              <div className="two-fields">
                <label className="field">
                  <span>Largura do botão Recusar (60–200)</span>
                  <input
                    type="number"
                    min={60}
                    max={200}
                    value={Number(block.props.declineWidth ?? 110)}
                      onChange={(e) =>
                        patchProps(index, {
                          declineWidth: toInt(e.target.value, 110, 60, 200),
                        })
                      }
                  />
                </label>
                <label className="field">
                  <span>Altura dos botões (40–80)</span>
                  <input
                    type="number"
                    min={40}
                    max={80}
                    value={Number(block.props.buttonHeight ?? 54)}
                      onChange={(e) =>
                        patchProps(index, {
                          buttonHeight: toInt(e.target.value, 54, 40, 80),
                        })
                      }
                  />
                </label>
              </div>
              <div className="checkboxes">
                <label>
                  <input
                    type="checkbox"
                    checked={block.props.cardAtTop === true}
                    onChange={(e) => patchProps(index, { cardAtTop: e.target.checked })}
                  />
                  Card no topo (mapa embaixo)
                </label>
                <label>
                  <input
                    type="checkbox"
                    checked={block.props.showFareCard !== false}
                    onChange={(e) => patchProps(index, { showFareCard: e.target.checked })}
                  />
                  Mostrar "Valor da corrida"
                </label>
                <label>
                  <input
                    type="checkbox"
                    checked={block.props.showFinancialSummary !== false}
                      onChange={(e) =>
                        patchProps(index, {
                          showFinancialSummary: e.target.checked,
                        })
                      }
                  />
                  Mostrar resumo financeiro
                </label>
              </div>
            </div>
          )}

          {block.type === 'offer_feed' && (
            <label className="field">
              <span>Texto enquanto procura corridas</span>
              <input
                value={String(block.props.searchingText ?? '')}
                onChange={(e) => patchProps(index, { searchingText: e.target.value })}
                placeholder="Procurando corridas na sua área…"
              />
            </label>
          )}

          <label className="check-inline">
            <input
              type="checkbox"
              checked={block.visibleWhen.requiresAvailable === true}
                onChange={(e) =>
                  patch(index, {
                visibleWhen: e.target.checked
                  ? { ...block.visibleWhen, requiresAvailable: true }
                  : (() => {
                    const { requiresAvailable, ...rest } = block.visibleWhen;
                    return rest;
                  })(),
                  })
                }
            />
            Exibir somente quando o motorista estiver disponível
          </label>
          <label className="check-inline">
            <input
              type="checkbox"
              checked={block.visibleWhen.requiresDestination === true}
                onChange={(e) =>
                  patch(index, {
                visibleWhen: e.target.checked
                  ? { ...block.visibleWhen, requiresDestination: true }
                  : (() => {
                    const { requiresDestination, ...rest } = block.visibleWhen;
                    return rest;
                  })(),
                  })
                }
            />
            Exibir somente após escolher destino
          </label>
        </div>
      ))}

      {blocks.length > 0 && (
        <div className="save-bar">
          <button className="primary" onClick={save} disabled={saving}>
            {saving ? 'Salvando…' : 'Publicar layout'}
          </button>
          <span className="save-hint">O app aplica em até 60 segundos.</span>
        </div>
      )}
    </>
  );
}
