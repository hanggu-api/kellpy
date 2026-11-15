import { useEffect, useState } from 'react';
import { api } from '../api';

type Audience = 'ALL' | 'CLIENT' | 'PROVIDER';
type PushStatus = {
  firebaseConfigured: boolean;
  eligibleDevices: { CLIENT: number; PROVIDER: number };
};
type PushResult = {
  broadcastId: string;
  targetedCount: number;
  deliveredCount: number;
  failedCount: number;
};

const AUDIENCE_LABELS: Record<Audience, string> = {
  ALL: 'Passageiros e motoristas',
  CLIENT: 'Somente passageiros',
  PROVIDER: 'Somente motoristas',
};

export default function PushNotificationComposer() {
  const [audience, setAudience] = useState<Audience>('ALL');
  const [title, setTitle] = useState('');
  const [message, setMessage] = useState('');
  const [status, setStatus] = useState<PushStatus | null>(null);
  const [loading, setLoading] = useState(true);
  const [sending, setSending] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [result, setResult] = useState<PushResult | null>(null);

  useEffect(() => {
    let active = true;
    api.get<PushStatus>('/admin/push-notifications/status')
      .then((value) => {
        if (active) setStatus(value);
      })
      .catch((cause: unknown) => {
        if (active) setError(cause instanceof Error ? cause.message : 'Erro ao verificar push');
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => { active = false; };
  }, []);

  const eligibleDevices = !status
    ? 0
    : audience === 'ALL'
      ? status.eligibleDevices.CLIENT + status.eligibleDevices.PROVIDER
      : status.eligibleDevices[audience];

  async function send() {
    if (!status?.firebaseConfigured || eligibleDevices === 0) return;
    const confirmed = window.confirm(
      `Enviar este aviso para ${eligibleDevices} dispositivo(s) habilitado(s) em "${AUDIENCE_LABELS[audience]}"?`,
    );
    if (!confirmed) return;

    setSending(true);
    setError(null);
    setResult(null);
    try {
      const response = await api.post<PushResult>('/admin/push-notifications', {
        audience,
        title: title.trim(),
        body: message.trim(),
      });
      setResult(response);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Não foi possível enviar o push');
    } finally {
      setSending(false);
    }
  }

  return (
    <section className="push-composer">
      <div className="appearance-heading">
        <div>
          <h2>Notificações push</h2>
          <p>Envie um aviso geral aos dispositivos que aceitaram receber notificações.</p>
        </div>
      </div>

      {error && <div className="error-msg" role="alert">{error}</div>}
      {loading && <div className="loading">Verificando configuração do push…</div>}
      {!loading && status && (
        <div className={`push-status ${status.firebaseConfigured ? 'ready' : 'missing'}`} role="status">
          <span>
            FCM no Worker: {status.firebaseConfigured ? 'autorizado' : 'sem autorização'}
          </span>
          <span>{eligibleDevices} dispositivo(s) elegível(is) para este público</span>
        </div>
      )}
      {!loading && status && !status.firebaseConfigured && (
        <p className="push-help">
          Configure ou corrija o secret <code>FIREBASE_SERVICE_ACCOUNT_JSON</code> no Worker Cloudflare antes de enviar.
        </p>
      )}

      <div className="push-fields">
        <label className="field">
          <span>Público</span>
          <select
            value={audience}
            onChange={(event) => {
              setAudience(event.target.value as Audience);
              setResult(null);
            }}
          >
            {Object.entries(AUDIENCE_LABELS).map(([value, label]) => (
              <option key={value} value={value}>{label}</option>
            ))}
          </select>
        </label>
        <label className="field">
          <span>Título ({title.length}/80)</span>
          <input
            value={title}
            maxLength={80}
            onChange={(event) => {
              setTitle(event.target.value);
              setResult(null);
            }}
            placeholder="Ex.: Atualização importante"
          />
        </label>
        <label className="field push-message">
          <span>Mensagem ({message.length}/500)</span>
          <textarea
            value={message}
            maxLength={500}
            rows={4}
            onChange={(event) => {
              setMessage(event.target.value);
              setResult(null);
            }}
            placeholder="Escreva o aviso que aparecerá no celular."
          />
        </label>
      </div>

      {result && (
        <div className={result.failedCount === 0 ? 'success-msg' : 'error-msg'} role="status">
          {result.deliveredCount} de {result.targetedCount} push(es) entregues.
          {result.failedCount > 0 && ` ${result.failedCount} falharam; verifique os logs do Worker.`}
        </div>
      )}
      <div className="save-bar">
        <button
          type="button"
          className="primary"
          onClick={send}
          disabled={
            loading || sending || !status?.firebaseConfigured || eligibleDevices === 0 ||
            eligibleDevices > 500 || title.trim().length < 3 || message.trim().length < 3
          }
        >
          {sending ? 'Enviando…' : `Enviar push · ${eligibleDevices}`}
        </button>
        <span className="save-hint">O envio é imediato e fica registrado nas notificações do app.</span>
      </div>
      {eligibleDevices > 500 && (
        <p className="push-help">
          O Worker limita cada envio a 500 dispositivos. Reduza o público antes de enviar.
        </p>
      )}
    </section>
  );
}
