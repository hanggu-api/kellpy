import { useCallback, useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';
import type { AdminVerificationCase } from '../api';

const STATUS_BADGE: Record<string, string> = {
  PENDING: 'yellow',
  IN_REVIEW: 'yellow',
  APPROVED: 'green',
  REJECTED: 'red',
};

const STATUS_LABEL: Record<string, string> = {
  PENDING: 'Aguardando revisão',
  IN_REVIEW: 'Em análise',
  APPROVED: 'Aprovado',
  REJECTED: 'Recusado',
};

function fmtDate(iso: string) {
  return new Date(iso).toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'short' });
}

function fmtBytes(bytes: number) {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(0)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

export default function Approvals() {
  const navigate = useNavigate();
  const [cases, setCases] = useState<AdminVerificationCase[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [busyId, setBusyId] = useState<string | null>(null);
  const [statusFilter, setStatusFilter] = useState('REVIEWABLE');
  const [rejectingId, setRejectingId] = useState<string | null>(null);
  const [reason, setReason] = useState('');
  const [previewingAsset, setPreviewingAsset] = useState<string | null>(null);

  const load = useCallback(() => {
    setLoading(true);
    const params = statusFilter ? `?status=${statusFilter}` : '';
    api.get<AdminVerificationCase[]>(`/admin/verification/cases${params}`)
      .then((res) => {
        setCases(res);
        setError(null);
      })
      .catch((e) => {
        if (e?.status === 401) { setToken(null); navigate('/login', { replace: true }); return; }
        setError(e instanceof Error ? e.message : 'Erro ao carregar aprovações');
      })
      .finally(() => setLoading(false));
  }, [navigate, statusFilter]);

  useEffect(() => { load(); }, [load]);

  async function approve(id: string) {
    setBusyId(id);
    try {
      await api.post(`/admin/verification/cases/${id}/approve`);
      load();
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Erro ao aprovar');
    } finally {
      setBusyId(null);
    }
  }

  async function reject(id: string) {
    if (reason.trim().length < 3) {
      setError('Informe o motivo da recusa (mínimo 3 caracteres).');
      return;
    }
    setBusyId(id);
    try {
      await api.post(`/admin/verification/cases/${id}/reject`, { reason: reason.trim() });
      setRejectingId(null);
      setReason('');
      load();
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Erro ao recusar');
    } finally {
      setBusyId(null);
    }
  }

  async function previewAsset(caseId: string, type: string) {
    const previewWindow = window.open('about:blank', '_blank');
    if (!previewWindow) {
      setError('Permita a abertura de uma nova aba para ver o documento.');
      return;
    }
    previewWindow.opener = null;
    const key = `${caseId}:${type}`;
    setPreviewingAsset(key);
    try {
      const result = await api.get<{ url: string }>(
        `/admin/verification/cases/${encodeURIComponent(caseId)}/assets/${encodeURIComponent(type)}/url`,
      );
      previewWindow.location.replace(result.url);
    } catch (e) {
      previewWindow.close();
      setError(e instanceof Error ? e.message : 'Erro ao abrir o documento');
    } finally {
      setPreviewingAsset(null);
    }
  }


  return (
    <>
      <h1 className="page-title">Aprovações</h1>

      <div className="filter-bar">
        <select value={statusFilter} onChange={(e) => setStatusFilter(e.target.value)}>
          <option value="">Todos</option>
          <option value="REVIEWABLE">Fila de revisão</option>
          <option value="PENDING">Aguardando revisão</option>
          <option value="IN_REVIEW">Em análise</option>
          <option value="APPROVED">Aprovados</option>
          <option value="REJECTED">Recusados</option>
        </select>
      </div>

      {error && <div className="error-msg">{error}</div>}
      {loading && cases.length === 0 && <div className="loading">Carregando aprovações…</div>}
      {!loading && cases.length === 0 && !error && (
        <div className="empty">Nenhum caso de verificação encontrado.</div>
      )}

      {cases.length > 0 && (
        <div className="card-list">
          {cases.map((c) => (
            <article key={c.id} className="list-card">
              <header className="list-card-head">
                <div>
                  <b>{c.user.name}</b>
                  <span className="text-dim"> · {c.user.email ?? c.user.phone ?? '—'}</span>
                </div>
                <span className={`badge ${STATUS_BADGE[c.status] ?? 'gray'}`}>
                  {STATUS_LABEL[c.status] ?? c.status}
                </span>
              </header>

              <div className="asset-row">
                {c.assets.length === 0 && <span className="text-dim">Nenhum documento enviado.</span>}
                {c.assets.map((a, i) => {
                  const key = `${c.id}:${a.type}`;
                  return (
                    <div key={`${a.type}-${i}`} className="row-actions">
                      <span className="badge gray">
                        {a.type} · {fmtBytes(a.sizeBytes)}
                      </span>
                      <button
                        className="btn btn-sm"
                        disabled={previewingAsset === key}
                        onClick={() => previewAsset(c.id, a.type)}
                      >
                        {previewingAsset === key ? 'Abrindo…' : 'Ver arquivo'}
                      </button>
                    </div>
                  );
                })}
              </div>

              <div className="list-card-foot">
                <span className="text-dim">Enviado em {fmtDate(c.createdAt)}</span>
                {['PENDING', 'IN_REVIEW'].includes(c.status) && (
                  <div className="row-actions">
                    <button className="btn btn-sm" disabled={busyId === c.id} onClick={() => approve(c.id)}>
                      Aprovar
                    </button>
                    <button
                      className="btn btn-sm danger"
                      disabled={busyId === c.id}
                      onClick={() => {
                        setRejectingId(rejectingId === c.id ? null : c.id);
                        setReason('');
                      }}
                    >
                      Recusar
                    </button>
                  </div>
                )}
              </div>

              {c.rejectionReason && <p className="detail-note">Motivo: {c.rejectionReason}</p>}

              {rejectingId === c.id && (
                <div className="drawer-form">
                  <label className="field">
                    <span>Motivo da recusa</span>
                    <textarea
                      rows={2}
                      value={reason}
                      onChange={(e) => setReason(e.target.value)}
                      placeholder="Ex.: documento ilegível"
                    />
                  </label>
                  <button className="btn btn-sm danger" disabled={busyId === c.id} onClick={() => reject(c.id)}>
                    Confirmar recusa
                  </button>
                </div>
              )}
            </article>
          ))}
        </div>
      )}
    </>
  );
}
