import { useCallback, useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';
import type { AdminVerificationCase } from '../api';

type ReviewScope = 'identity' | 'vehicle';

const STATUS_BADGE: Record<string, string> = {
  PENDING: 'yellow',
  IN_REVIEW: 'yellow',
  APPROVED: 'green',
  REJECTED: 'red',
};

const STATUS_LABEL: Record<string, string> = {
  PENDING: 'Pendente',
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
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [statusFilter, setStatusFilter] = useState('REVIEWABLE');
  const [rejectingKey, setRejectingKey] = useState<string | null>(null);
  const [reason, setReason] = useState('');
  const [previewingAsset, setPreviewingAsset] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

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

  async function approve(id: string, scope: ReviewScope, courier: boolean) {
    const key = `${id}:${scope}`;
    setBusyKey(key);
    try {
      await api.post(`/admin/verification/cases/${id}/approve`, { scope });
      setNotice(
        scope === 'vehicle'
          ? `Veículo do ${courier ? 'entregador' : 'motorista'} aprovado. A aprovação não o coloca disponível automaticamente.`
          : `Identidade do ${courier ? 'entregador' : 'motorista'} aprovada. O veículo também precisa ser aprovado antes de ficar disponível.`,
      );
      setError(null);
      load();
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Erro ao aprovar');
    } finally {
      setBusyKey(null);
    }
  }

  async function reject(id: string, scope: ReviewScope, courier: boolean) {
    const key = `${id}:${scope}`;
    if (reason.trim().length < 3) {
      setError('Informe o motivo da recusa (mínimo 3 caracteres).');
      return;
    }
    setBusyKey(key);
    try {
      await api.post(`/admin/verification/cases/${id}/reject`, { scope, reason: reason.trim() });
      setRejectingKey(null);
      setReason('');
      setNotice(
        `Documentação recusada. O ${courier ? 'entregador' : 'motorista'} precisa corrigir e reenviar os arquivos pelo app.`,
      );
      setError(null);
      load();
    } catch (e) {
      setError(e instanceof Error ? e.message : 'Erro ao recusar');
    } finally {
      setBusyKey(null);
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

      <div className="detail-note">
        Motoristas e entregadores precisam ter identidade e veículo aprovados antes de ficar disponíveis.
        A aprovação de documentos não ativa a disponibilidade automaticamente.
      </div>

      {notice && <div className="success-msg" role="status">{notice}</div>}
      {error && <div className="error-msg">{error}</div>}
      {loading && cases.length === 0 && <div className="loading">Carregando aprovações…</div>}
      {!loading && cases.length === 0 && !error && (
        <div className="empty">Nenhum caso de verificação encontrado.</div>
      )}

      {cases.length > 0 && (
        <div className="card-list">
          {cases.map((c) => {
            const courier = c.user.role === 'DELIVERY_DRIVER';
            const userLabel = courier ? 'entregador' : 'motorista';
            const vehicleProfile = courier ? c.user.deliveryCourier : c.user.provider;
            const groups: Array<{
              scope: ReviewScope;
              title: string;
              status: string;
              rejectionReason: string | null;
              assetTypes: string[];
            }> = [
              {
                scope: 'identity',
                title: `Identidade do ${userLabel}`,
                status: c.status,
                rejectionReason: c.rejectionReason,
                assetTypes: ['ID_FRONT', 'ID_BACK'],
              },
              {
                scope: 'vehicle',
                title: 'Veículo',
                status: vehicleProfile?.vehicleVerificationStatus ?? 'PENDING',
                rejectionReason: vehicleProfile?.vehicleVerificationRejectionReason ?? null,
                assetTypes: ['VEHICLE_PHOTO', 'VEHICLE_VIDEO'],
              },
            ];
            const identityStatus = c.status;
            const vehicleStatus = vehicleProfile?.vehicleVerificationStatus ?? 'PENDING';
            const vehicleDescription = vehicleProfile
              ? [
                  vehicleProfile.vehicleType,
                  vehicleProfile.vehicleBrand,
                  vehicleProfile.vehicleModel,
                  vehicleProfile.vehicleYear,
                  vehicleProfile.vehicleColor,
                  vehicleProfile.vehiclePlate,
                ]
                  .filter(Boolean)
                  .join(' · ')
              : '';

            return (
              <article key={c.id} className="list-card">
                <header className="list-card-head">
                  <div>
                    <b>{c.user.name}</b>
                    <span className="text-dim"> · {c.user.email ?? c.user.phone ?? '—'}</span>
                    {vehicleDescription && <div className="text-dim">{vehicleDescription}</div>}
                  </div>
                </header>

                {identityStatus === 'APPROVED' && vehicleStatus === 'APPROVED' && (
                  <div className="detail-note">
                    Identidade e veículo aprovados. O {userLabel} ainda precisa ativar a disponibilidade no app.
                  </div>
                )}

                {groups.map((group) => {
                  const key = `${c.id}:${group.scope}`;
                  const groupAssets = c.assets.filter((asset) => group.assetTypes.includes(asset.type));
                  const hasRequiredAssets = group.assetTypes.every((type) =>
                    groupAssets.some((asset) => asset.type === type),
                  );
                  const canReview =
                    hasRequiredAssets &&
                    (group.status === 'IN_REVIEW' || group.status === 'PENDING');
                  return (
                    <section key={group.scope} className="list-card-foot">
                      <div>
                        <b>{group.title}</b>
                        <span className={`badge ${STATUS_BADGE[group.status] ?? 'gray'}`}>
                          {group.status === 'PENDING' && hasRequiredAssets
                            ? 'Documentos enviados · revisar'
                            : STATUS_LABEL[group.status] ?? group.status}
                        </span>
                        {group.status === 'PENDING' && !hasRequiredAssets && (
                          <p className="detail-note">
                            Aguardando os arquivos obrigatórios do {userLabel}. A aprovação ficará disponível assim que todos forem enviados.
                          </p>
                        )}
                        {canReview && (
                          <p className="detail-note">Documentos enviados. Confira os arquivos antes de aprovar ou recusar.</p>
                        )}
                        <div className="asset-row">
                          {groupAssets.length === 0 && <span className="text-dim">Nenhum arquivo enviado.</span>}
                          {groupAssets.map((asset) => {
                            const assetKey = `${c.id}:${asset.type}`;
                            return (
                              <div key={asset.type} className="row-actions">
                                <span className="badge gray">
                                  {asset.type} · {fmtBytes(asset.sizeBytes)}
                                </span>
                                <button
                                  className="btn btn-sm"
                                  disabled={previewingAsset === assetKey}
                                  onClick={() => previewAsset(c.id, asset.type)}
                                >
                                  {previewingAsset === assetKey ? 'Abrindo…' : 'Ver arquivo'}
                                </button>
                              </div>
                            );
                          })}
                        </div>
                        {group.rejectionReason && (
                          <p className="detail-note">Motivo da recusa: {group.rejectionReason}</p>
                        )}
                      </div>
                      {canReview && (
                        <div className="row-actions">
                          <button
                            className="btn btn-sm"
                            disabled={busyKey === key}
                            onClick={() => approve(c.id, group.scope, courier)}
                          >
                            Aprovar {group.scope === 'identity' ? userLabel : 'veículo'}
                          </button>
                          <button
                            className="btn btn-sm danger"
                            disabled={busyKey === key}
                            onClick={() => {
                              setRejectingKey(rejectingKey === key ? null : key);
                              setReason('');
                            }}
                          >
                            Recusar
                          </button>
                        </div>
                      )}
                      {rejectingKey === key && (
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
                          <button
                            className="btn btn-sm danger"
                            disabled={busyKey === key}
                            onClick={() => reject(c.id, group.scope, courier)}
                          >
                            Confirmar recusa
                          </button>
                        </div>
                      )}
                    </section>
                  );
                })}

                <footer className="text-dim">Caso criado em {fmtDate(c.createdAt)}</footer>
              </article>
            );
          })}
        </div>
      )}
    </>
  );
}
