import { useCallback, useEffect, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';
import type {
  AdminStore,
  AdminStoreLinkRequest,
  AdminStoreLinkRequestsResponse,
  AdminStoresResponse,
} from '../api';

type StoreRequestStatus = AdminStoreLinkRequest['status'];
type BusinessQuestion = {
  key: string;
  label: string;
  options?: Array<{ value: string; label: string }>;
};

const STATUS_LABEL: Record<StoreRequestStatus, string> = {
  PENDING: 'Pendente',
  APPROVED: 'Aprovada',
  REJECTED: 'Recusada',
};

const CAPABILITY_LABEL: Record<string, string> = {
  products: 'Produtos',
  orders: 'Pedidos',
  pickup: 'Retirada',
  delivery: 'Entrega',
  appointments: 'Agendamentos',
  quotes: 'Orçamentos',
  at_home: 'Atendimento em domicílio',
  emergency: 'Atendimento urgente',
};

function fmtDate(value: string) {
  return new Date(value).toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'short' });
}

function parseJson<T>(value: string | null | undefined): T | null {
  if (!value) return null;
  try {
    return JSON.parse(value) as T;
  } catch {
    return null;
  }
}

function summary(value: string | null | undefined, labels: Record<string, string>) {
  const parsed = parseJson<unknown>(value);
  if (!Array.isArray(parsed) || parsed.some((item) => typeof item !== 'string')) return null;
  return parsed.map((item) => labels[item] ?? item).join(', ');
}

function profileAnswers(request: AdminStoreLinkRequest) {
  const profile = parseJson<Record<string, unknown>>(request.businessProfileJson);
  if (!profile) return [];
  const questions = parseJson<BusinessQuestion[]>(request.businessQuestionsJson) ?? [];
  const questionByKey = new Map(questions.map((question) => [question.key, question]));

  return Object.entries(profile).map(([key, answer]) => {
    const question = questionByKey.get(key);
    const options = new Map((question?.options ?? []).map((option) => [option.value, option.label]));
    const values = Array.isArray(answer) ? answer : [answer];
    const formatted = values
      .map((value) => {
        if (typeof value === 'boolean') return value ? 'Sim' : 'Não';
        if (typeof value === 'string') return options.get(value) ?? value;
        if (typeof value === 'number') return String(value);
        return null;
      })
      .filter((value): value is string => value !== null);

    return {
      label: question?.label ?? key.replace(/_/g, ' '),
      value: formatted.join(', '),
    };
  }).filter((entry) => entry.value.length > 0);
}

export default function StoreRequests() {
  const navigate = useNavigate();
  const [status, setStatus] = useState<StoreRequestStatus>('PENDING');
  const [requests, setRequests] = useState<AdminStoreLinkRequest[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);
  const [busyRequestId, setBusyRequestId] = useState<string | null>(null);
  const [storeSearch, setStoreSearch] = useState<Record<string, string>>({});
  const [storeMatches, setStoreMatches] = useState<Record<string, AdminStore[]>>({});
  const [selectedStores, setSelectedStores] = useState<Record<string, string>>({});
  const [rejectionReasons, setRejectionReasons] = useState<Record<string, string>>({});

  const loadRequests = useCallback(() => {
    setLoading(true);
    api.get<AdminStoreLinkRequestsResponse>(
      `/admin/store-link-requests?status=${status}&take=100`,
    )
      .then((response) => {
        setRequests(response.data);
        setError(null);
      })
      .catch((cause) => {
        if (cause?.status === 401) {
          setToken(null);
          navigate('/login', { replace: true });
          return;
        }
        setError(cause instanceof Error ? cause.message : 'Erro ao carregar solicitações');
      })
      .finally(() => setLoading(false));
  }, [navigate, status]);

  useEffect(() => { loadRequests(); }, [loadRequests]);

  async function searchUnassignedStores(request: AdminStoreLinkRequest) {
    const search = (storeSearch[request.id] ?? request.storeName).trim();
    if (!search) {
      setError('Informe nome ou endereço para buscar a loja cadastrada.');
      return;
    }
    setBusyRequestId(request.id);
    setError(null);
    try {
      const params = new URLSearchParams({
        q: search,
        unassigned: 'true',
        active: 'true',
        take: '10',
      });
      const response = await api.get<AdminStoresResponse>(`/admin/stores?${params}`);
      setStoreMatches((current) => ({ ...current, [request.id]: response.data }));
      setSelectedStores((current) => ({ ...current, [request.id]: '' }));
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Erro ao buscar lojas disponíveis');
    } finally {
      setBusyRequestId(null);
    }
  }

  async function approve(request: AdminStoreLinkRequest) {
    const isCreate = request.requestType === 'CREATE';
    const storeId = request.sourcePlaceId || selectedStores[request.id];
    if (!isCreate && !storeId) {
      setError('Busque e selecione a loja correta antes de aprovar.');
      return;
    }
    setBusyRequestId(request.id);
    setError(null);
    setNotice(null);
    try {
      await api.post(
        `/admin/store-link-requests/${encodeURIComponent(request.id)}/approve`,
        storeId ? { storeId } : {},
      );
      setNotice(
        isCreate
          ? `Cadastro aprovado para ${request.userName}. A loja foi criada e vinculada ao responsável.`
          : `Vínculo aprovado para ${request.userName}.`,
      );
      loadRequests();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Erro ao aprovar a solicitação');
    } finally {
      setBusyRequestId(null);
    }
  }

  async function reject(request: AdminStoreLinkRequest) {
    const reason = (rejectionReasons[request.id] ?? '').trim();
    if (reason.length < 3 || reason.length > 500) {
      setError('Informe um motivo entre 3 e 500 caracteres para recusar.');
      return;
    }
    setBusyRequestId(request.id);
    setError(null);
    setNotice(null);
    try {
      await api.post(
        `/admin/store-link-requests/${encodeURIComponent(request.id)}/reject`,
        { reason },
      );
      setNotice(`Solicitação de ${request.userName} recusada.`);
      setRejectionReasons((current) => ({ ...current, [request.id]: '' }));
      loadRequests();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Erro ao recusar a solicitação');
    } finally {
      setBusyRequestId(null);
    }
  }

  return (
    <>
      <h1 className="page-title">Solicitações de lojas</h1>
      <p className="detail-note">
        Analise os dados enviados pelo comerciante. Ao aprovar, a loja fica vinculada à conta responsável.
      </p>

      <div className="filter-bar">
        <label className="field">
          <span>Status da solicitação</span>
          <select
            aria-label="Status da solicitação"
            value={status}
            onChange={(event) => {
              const nextStatus = event.target.value;
              if (nextStatus === 'PENDING' || nextStatus === 'APPROVED' || nextStatus === 'REJECTED') {
                setStatus(nextStatus);
              }
            }}
          >
            <option value="PENDING">Pendentes</option>
            <option value="APPROVED">Aprovadas</option>
            <option value="REJECTED">Recusadas</option>
          </select>
        </label>
        <button className="btn btn-sm" disabled={loading} onClick={loadRequests}>
          {loading ? 'Atualizando…' : 'Atualizar fila'}
        </button>
      </div>

      {notice && <div className="success-msg" role="status">{notice}</div>}
      {error && <div className="error-msg" role="alert">{error}</div>}
      {loading && requests.length === 0 && <div className="loading">Carregando solicitações…</div>}
      {!loading && requests.length === 0 && !error && (
        <div className="empty">Nenhuma solicitação {STATUS_LABEL[status].toLowerCase()}.</div>
      )}

      {requests.length > 0 && (
        <div className="card-list">
          {requests.map((request) => {
            const isCreate = request.requestType === 'CREATE';
            const answers = profileAnswers(request);
            const busy = busyRequestId === request.id;

            return (
              <article className="list-card" key={request.id}>
                <header className="list-card-head">
                  <div>
                    <b>{request.userName}</b>
                    <span className="text-dim">
                      {' · '}{request.userEmail ?? request.userPhone ?? 'Sem contato cadastrado'}
                    </span>
                    <div className="text-dim">Enviada em {fmtDate(request.createdAt)}</div>
                  </div>
                  <span className={`badge ${request.status === 'PENDING' ? 'yellow' : request.status === 'APPROVED' ? 'green' : 'red'}`}>
                    {isCreate ? 'Novo cadastro' : 'Vínculo'} · {STATUS_LABEL[request.status]}
                  </span>
                </header>

                <section className="detail-note" aria-label="Dados do estabelecimento">
                  <b>Estabelecimento</b>
                  <p><b>Nome:</b> {request.storeName}</p>
                  <p><b>Endereço:</b> {request.storeAddress}</p>
                  <p><b>Telefone:</b> {request.storePhone || 'Não informado'}</p>
                  {request.businessCategoryName && <p><b>Ramo:</b> {request.businessCategoryName}</p>}
                  {(request.placeCity || request.placeState) && (
                    <p><b>Local:</b> {[request.placeCity, request.placeState].filter(Boolean).join('/')}</p>
                  )}
                  {summary(request.capabilitiesJson, CAPABILITY_LABEL) && (
                    <p><b>Atendimentos:</b> {summary(request.capabilitiesJson, CAPABILITY_LABEL)}</p>
                  )}
                  {request.professionNames && <p><b>Profissões:</b> {request.professionNames}</p>}
                </section>

                {answers.length > 0 && (
                  <section className="detail-note" aria-label="Respostas do cadastro">
                    <b>Respostas do cadastro</b>
                    {answers.map((answer) => (
                      <p key={answer.label}><b>{answer.label}:</b> {answer.value}</p>
                    ))}
                  </section>
                )}

                {request.status === 'PENDING' && (
                  <>
                    {isCreate ? (
                      <p className="detail-note">
                        A aprovação cria ou completa o cadastro público e vincula esta conta como responsável.
                      </p>
                    ) : request.sourcePlaceId ? (
                      <p className="detail-note">
                        O comerciante confirmou um estabelecimento encontrado no sistema. A aprovação concede o vínculo a este local.
                      </p>
                    ) : (
                      <>
                        <div className="filter-bar">
                          <label className="field">
                            <span>Buscar loja para vincular</span>
                            <input
                              className="filter-search"
                              aria-label={`Buscar loja para ${request.userName}`}
                              value={storeSearch[request.id] ?? request.storeName}
                              onChange={(event) => setStoreSearch((current) => ({
                                ...current,
                                [request.id]: event.target.value,
                              }))}
                            />
                          </label>
                          <button
                            className="btn btn-sm"
                            disabled={busy}
                            onClick={() => searchUnassignedStores(request)}
                          >
                            {busy ? 'Buscando…' : 'Buscar loja'}
                          </button>
                        </div>
                        {(storeMatches[request.id]?.length ?? 0) > 0 && (
                          <label className="field">
                            <span>Loja cadastrada para vincular</span>
                            <select
                              value={selectedStores[request.id] ?? ''}
                              onChange={(event) => setSelectedStores((current) => ({
                                ...current,
                                [request.id]: event.target.value,
                              }))}
                            >
                              <option value="">Selecione após conferir os dados</option>
                              {storeMatches[request.id]!.map((store) => (
                                <option key={store.id} value={store.id}>
                                  {store.name} - {store.address}, {store.city}/{store.state}
                                </option>
                              ))}
                            </select>
                          </label>
                        )}
                        {storeMatches[request.id]?.length === 0 && (
                          <p className="detail-note">
                            Nenhuma loja ativa e ainda sem responsável corresponde à busca.
                          </p>
                        )}
                      </>
                    )}

                    <label className="field">
                      <span>Motivo da recusa, obrigatório para recusar (3 a 500 caracteres)</span>
                      <textarea
                        rows={3}
                        maxLength={500}
                        value={rejectionReasons[request.id] ?? ''}
                        onChange={(event) => setRejectionReasons((current) => ({
                          ...current,
                          [request.id]: event.target.value,
                        }))}
                      />
                    </label>
                    <footer className="row-actions">
                      <button
                        className="btn"
                        disabled={
                          busy ||
                          (!isCreate &&
                            !request.sourcePlaceId &&
                            !selectedStores[request.id])
                        }
                        onClick={() => approve(request)}
                      >
                        {busy ? 'Processando…' : isCreate ? 'Aprovar e criar loja' : 'Aprovar vínculo'}
                      </button>
                      <button
                        className="btn btn-sm danger"
                        disabled={busy || (rejectionReasons[request.id] ?? '').trim().length < 3}
                        onClick={() => reject(request)}
                      >
                        Recusar solicitação
                      </button>
                    </footer>
                  </>
                )}

                {request.status === 'REJECTED' && request.reviewReason && (
                  <p className="detail-note"><b>Motivo da recusa:</b> {request.reviewReason}</p>
                )}
              </article>
            );
          })}
        </div>
      )}
    </>
  );
}
