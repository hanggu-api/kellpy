import { useEffect, useState } from 'react';
import { api } from '../api';

type Gateway = 'MERCADOPAGO' | 'PAGBANK';
type GatewaySettings = {
  gateway: Gateway;
  available: Record<Gateway, boolean>;
  updatedAt: string | null;
};
type PagBankSetup = {
  sandbox: boolean;
  applicationConfigured: boolean;
  publicKeyConfigured: boolean;
  canCreateApplication: boolean;
  canCreatePublicKey: boolean;
  paymentsEnabled: boolean;
};

const GATEWAYS: Array<{ id: Gateway; title: string; description: string }> = [
  {
    id: 'MERCADOPAGO',
    title: 'Mercado Pago',
    description: 'Pix e cartão cobrados após a conclusão, com 2,5% para a plataforma e o restante para o motorista.',
  },
  {
    id: 'PAGBANK',
    title: 'PagBank',
    description: 'Pix e cartão tokenizado, cobrados após a corrida e divididos entre plataforma e motorista.',
  },
];

export default function PaymentGatewaySettings() {
  const [settings, setSettings] = useState<GatewaySettings | null>(null);
  const [selected, setSelected] = useState<Gateway | null>(null);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [pagBankSetup, setPagBankSetup] = useState<PagBankSetup | null>(null);
  const [setupBusy, setSetupBusy] = useState<'application' | 'key' | null>(null);

  async function loadPagBankSetup() {
    try {
      const result = await api.get<PagBankSetup>(
        '/payments/pagbank/admin/configuration',
      );
      setPagBankSetup(result);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Não foi possível carregar a configuração PagBank.');
    }
  }

  useEffect(() => {
    let active = true;
    api.get<GatewaySettings>('/admin/payment-gateway')
      .then((result) => {
        if (!active) return;
        setSettings(result);
        setSelected(result.gateway);
      })
      .catch((cause) => {
        if (active) {
          setError(cause instanceof Error ? cause.message : 'Não foi possível carregar a configuração.');
        }
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => { active = false; };
  }, []);

  useEffect(() => {
    void loadPagBankSetup();
  }, []);

  async function createPagBankSetup(step: 'application' | 'key') {
    if (setupBusy) return;
    setSetupBusy(step);
    setError(null);
    try {
      await api.post(
        step === 'application'
          ? '/payments/pagbank/admin/application'
          : '/payments/pagbank/admin/public-key',
        {},
      );
      await loadPagBankSetup();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Não foi possível configurar o PagBank.');
    } finally {
      setSetupBusy(null);
    }
  }

  async function save() {
    if (!selected || !settings || selected === settings.gateway || saving) return;
    setSaving(true);
    setError(null);
    try {
      const updated = await api.put<GatewaySettings>('/admin/payment-gateway', {
        gateway: selected,
      });
      setSettings(updated);
      setSelected(updated.gateway);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Não foi possível alterar o gateway.');
    } finally {
      setSaving(false);
    }
  }

  return (
    <>
      <header className="page-header">
        <h1 className="page-title">Gateway de pagamentos</h1>
      </header>
      <p className="detail-note">
        A escolha vale para novas cobranças online, iniciadas após a conclusão da corrida.
        Corridas existentes mantêm o gateway registrado quando foram criadas.
        A maquininha do motorista continua no fluxo separado do Mercado Pago Point.
      </p>
      {pagBankSetup && (
        <section className="detail-note" aria-labelledby="pagbank-setup-title">
          <h2 id="pagbank-setup-title">Configuração do PagBank</h2>
          <p>
            Ambiente: {pagBankSetup.sandbox ? 'Sandbox' : 'Produção'}.
            {' '}Cobranças: {pagBankSetup.paymentsEnabled ? 'habilitadas no servidor' : 'desabilitadas no servidor'}.
          </p>
          <p>
            Aplicação Connect: {pagBankSetup.applicationConfigured ? 'configurada' : 'não configurada'}.
            {' '}Chave pública: {pagBankSetup.publicKeyConfigured ? 'configurada' : 'não configurada'}.
          </p>
          {pagBankSetup.canCreateApplication && (
            <button
              className="btn"
              disabled={setupBusy !== null}
              onClick={() => void createPagBankSetup('application')}
            >
              {setupBusy === 'application' ? 'Criando aplicação…' : 'Criar aplicação Connect no Sandbox'}
            </button>
          )}
          {pagBankSetup.canCreatePublicKey && (
            <button
              className="btn"
              disabled={setupBusy !== null}
              onClick={() => void createPagBankSetup('key')}
            >
              {setupBusy === 'key' ? 'Gerando chave…' : 'Gerar chave pública de cartão'}
            </button>
          )}
        </section>
      )}
      {error && <div className="error-msg">{error}</div>}
      {loading && <div className="loading">Carregando configuração…</div>}
      {!loading && settings && (
        <>
          <div className="gateway-options" role="radiogroup" aria-label="Gateway de pagamentos online">
            {GATEWAYS.map((gateway) => {
              const available = settings.available[gateway.id];
              return (
                <label
                  className={`gateway-option${selected === gateway.id ? ' selected' : ''}${available ? '' : ' unavailable'}`}
                  key={gateway.id}
                >
                  <input
                    type="radio"
                    name="payment-gateway"
                    value={gateway.id}
                    checked={selected === gateway.id}
                    disabled={!available || saving}
                    onChange={() => setSelected(gateway.id)}
                  />
                  <span>
                    <strong>{gateway.title}</strong>
                    <span>{gateway.description}</span>
                    <small>
                      {available
                        ? selected === gateway.id ? 'Selecionado' : 'Disponível'
                        : gateway.id === 'PAGBANK'
                          ? 'Indisponível até a integração estar configurada e habilitada no servidor.'
                          : 'Credenciais OAuth do Mercado Pago não configuradas no servidor.'}
                    </small>
                  </span>
                </label>
              );
            })}
          </div>
          <button
            className="btn"
            disabled={!selected || selected === settings.gateway || !settings.available[selected] || saving}
            onClick={() => void save()}
          >
            {saving ? 'Salvando…' : 'Aplicar às novas corridas'}
          </button>
          {settings.updatedAt && (
            <p className="detail-note">
              Última alteração: {new Date(settings.updatedAt).toLocaleString('pt-BR')}
            </p>
          )}
        </>
      )}
    </>
  );
}
