import { useCallback, useEffect, useRef, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';
import type {
  AdminRideOperations,
  AdminRideIncidentQueue,
  AdminServicesResponse,
  AdminService,
  AdminServiceDetail,
  Pagination,
} from '../api';
import { useVisibilityPolling } from '../hooks/useVisibilityPolling';

function fmtDate(iso: string) {
  return new Date(iso).toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'short' });
}

function fmtPrice(v: string | number | null | undefined) {
  if (v == null || v === '') return '-';
  const n = Number(v);
  return isNaN(n) ? String(v) : n.toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' });
}

function fmtDuration(seconds: number | null | undefined) {
  if (seconds == null) return 'Sem dados';
  const hours = Math.floor(seconds / 3600);
  const minutes = Math.floor((seconds % 3600) / 60);
  const remainingSeconds = seconds % 60;
  if (hours > 0) return `${hours}h ${minutes}min`;
  if (minutes > 0) return `${minutes}min ${remainingSeconds}s`;
  return `${remainingSeconds}s`;
}

function eventLabel(action: string) {
  const labels: Record<string, string> = {
    RIDE_CREATED: 'Corrida solicitada',
    RIDE_ACCEPTED_BY_PROVIDER: 'Motorista aceitou',
    RIDE_OFFER_DECLINED: 'Oferta recusada',
    RIDE_STOP_REQUESTED: 'Parada adicionada',
    RIDE_ROUTE_CHANGED: 'Destino alterado',
    RIDE_INCIDENT_REVIEWED: 'Alerta revisado',
    RIDE_EXPIRED_NO_DRIVER: 'Sem motorista disponível',
  };
  if (labels[action]) return labels[action];
  if (action.startsWith('RIDE_STATUS_')) {
    const status = action.slice('RIDE_STATUS_'.length);
    return `${STATUS_LABEL[status] ?? status} - status atualizado`;
  }
  return action.replace(/_/g, ' ').toLocaleLowerCase('pt-BR');
}

function eventDescription(action: string, metadata: unknown) {
  if (action === 'RIDE_PIN_ATTEMPT' && typeof metadata === 'object' && metadata !== null && 'valid' in metadata) {
    return metadata.valid === true ? 'PIN validado' : 'Tentativa de PIN incorreta';
  }
  if (action === 'RIDE_INCIDENT_REVIEWED' && typeof metadata === 'object' && metadata !== null && 'note' in metadata) {
    return String(metadata.note);
  }
  return null;
}

function routePoints(
  points: Array<{ lat: number; lng: number }>,
  referencePoints = points,
  width = 640,
  height = 220,
) {
  const validReferencePoints = referencePoints.filter(({ lat, lng }) =>
    Number.isFinite(lat) && Number.isFinite(lng) && Math.abs(lat) <= 90 && Math.abs(lng) <= 180,
  );
  const validPoints = points.filter(({ lat, lng }) =>
    Number.isFinite(lat) && Number.isFinite(lng) && Math.abs(lat) <= 90 && Math.abs(lng) <= 180,
  );
  if (validReferencePoints.length < 2 || validPoints.length < 2) return '';

  const averageLatitude = validReferencePoints.reduce((sum, point) => sum + point.lat, 0) / validReferencePoints.length;
  const projected = validPoints.map(({ lat, lng }) => ({
    x: lng * Math.cos(averageLatitude * Math.PI / 180),
    y: -lat,
  }));
  const referenceProjected = validReferencePoints.map(({ lat, lng }) => ({
    x: lng * Math.cos(averageLatitude * Math.PI / 180),
    y: -lat,
  }));
  const minX = Math.min(...referenceProjected.map((point) => point.x));
  const maxX = Math.max(...referenceProjected.map((point) => point.x));
  const minY = Math.min(...referenceProjected.map((point) => point.y));
  const maxY = Math.max(...referenceProjected.map((point) => point.y));
  const scale = Math.min(
    (width - 32) / Math.max(maxX - minX, 0.000001),
    (height - 32) / Math.max(maxY - minY, 0.000001),
  );
  const offsetX = (width - (maxX - minX) * scale) / 2;
  const offsetY = (height - (maxY - minY) * scale) / 2;
  return projected
    .map(({ x, y }) => `${(offsetX + (x - minX) * scale).toFixed(1)},${(offsetY + (y - minY) * scale).toFixed(1)}`)
    .join(' ');
}

function RideRoute({ detail }: { detail: AdminServiceDetail }) {
  const plannedPoints = detail.plannedRoute ?? [];
  const actualPoints = detail.tripLocations;
  const combined = [...plannedPoints, ...actualPoints];
  if (combined.length < 2) {
    return (
      <section className="ride-audit-section">
        <h3>Trajeto</h3>
        <p className="detail-note">
          {detail.calculated.routeDeviationMonitoringAvailable
            ? 'Ainda não há amostras suficientes para desenhar o trajeto.'
            : 'Monitoramento indisponível para esta corrida. A rota cotada ou os pontos GPS não foram registrados.'}
        </p>
      </section>
    );
  }

  const plannedLine = routePoints(plannedPoints, combined);
  const actualLine = routePoints(actualPoints, combined);
  const plannedEndpoints = plannedLine.split(' ').map((point) => point.split(','));
  const plannedStart = plannedEndpoints[0];
  const plannedEnd = plannedEndpoints[plannedEndpoints.length - 1];
  return (
    <section className="ride-audit-section">
      <div className="ride-audit-section-head">
        <h3>Trajeto</h3>
        <span className={`badge ${detail.calculated.routeDeviationMonitoringAvailable ? 'green' : 'gray'}`}>
          {detail.calculated.routeDeviationMonitoringAvailable ? 'Monitorado' : 'Sem rota de referência'}
        </span>
      </div>
      <svg className="ride-route-map" viewBox="0 0 640 220" role="img" aria-label="Comparação entre rota cotada e posições GPS registradas">
        {plannedLine && <polyline className="ride-route-planned" points={plannedLine} />}
        {actualLine && <polyline className="ride-route-actual" points={actualLine} />}
        {plannedStart?.length === 2 && <circle className="ride-route-origin" cx={plannedStart[0]} cy={plannedStart[1]} r="6" />}
        {plannedEnd?.length === 2 && <circle className="ride-route-destination" cx={plannedEnd[0]} cy={plannedEnd[1]} r="6" />}
      </svg>
      <div className="ride-route-legend">
        {plannedLine && <span><i className="route-legend-planned" /> Rota cotada</span>}
        {actualLine && <span><i className="route-legend-actual" /> GPS do motorista</span>}
      </div>
      <div className="ride-audit-inline-metrics">
        <span>Distância cotada <b>{detail.calculated.plannedDistanceM == null ? 'Sem dados' : `${(detail.calculated.plannedDistanceM / 1000).toFixed(1)} km`}</b></span>
        <span>Distância GPS <b>{detail.calculated.actualDistanceM == null ? 'Em andamento ou sem amostras' : `${(detail.calculated.actualDistanceM / 1000).toFixed(1)} km`}</b></span>
        <span>Tempo estimado <b>{detail.routeDurationS ? fmtDuration(detail.routeDurationS) : 'Sem dados de rota'}</b></span>
        <span>Velocidade média <b>{detail.calculated.averageTripSpeedKmh == null ? 'Sem dados' : `${detail.calculated.averageTripSpeedKmh} km/h`}</b></span>
        <span>Pontos GPS <b>{detail.calculated.providerLocationSamples}</b></span>
      </div>
      <p className="ride-audit-footnote">A estimativa usa a rota cotada. Dados de trânsito em tempo real não são registrados nesta corrida.</p>
    </section>
  );
}

const STATUS_BADGE: Record<string, string> = {
  PENDING: 'yellow',
  OFFERED: 'blue',
  ACCEPTED: 'blue',
  MISSED_PICKUP: 'yellow',
  ARRIVED: 'blue',
  IN_PROGRESS: 'blue',
  COMPLETED: 'green',
  CANCELLED: 'red',
};

const STATUS_LABEL: Record<string, string> = {
  PENDING: 'Pendente',
  OFFERED: 'Ofertada',
  ACCEPTED: 'Aceita',
  MISSED_PICKUP: 'Perdeu o embarque',
  ARRIVED: 'Chegou',
  IN_PROGRESS: 'Em andamento',
  COMPLETED: 'Concluída',
  CANCELLED: 'Cancelada',
};

function cancellationStatusLabel(status: string) {
  return STATUS_LABEL[status] ?? status.replace(/_/g, ' ').toLocaleLowerCase('pt-BR');
}

function cancellationStageLabel(stage: string) {
  const labels: Record<string, string> = {
    DISPATCH: 'Despacho',
    DRIVER_EN_ROUTE: 'Motorista a caminho',
    IN_PROGRESS: 'Em andamento',
  };
  return STATUS_LABEL[stage] ?? labels[stage] ?? stage.replace(/_/g, ' ').toLocaleLowerCase('pt-BR');
}

function cancellationInitiatorLabel(initiator: string) {
  const labels: Record<string, string> = {
    PASSENGER: 'Passageiro',
    DRIVER: 'Motorista',
    OPERATOR: 'Operação',
    UNKNOWN: 'Não identificado',
  };
  return labels[initiator] ?? 'Não identificado';
}

const ALL_STATUSES = Object.keys(STATUS_LABEL);

/**
 * Status que o admin pode aplicar a partir do estado atual. O backend valida
 * as mesmas transições; esta lista evita oferecer o que será rejeitado.
 */
function editableTargets(status: string): string[] {
  switch (status) {
    case 'PENDING':
    case 'OFFERED':
      return ['ACCEPTED', 'CANCELLED'];
    case 'ACCEPTED':
      return ['ARRIVED', 'IN_PROGRESS', 'CANCELLED'];
    case 'ARRIVED':
    case 'MISSED_PICKUP':
      return ['IN_PROGRESS', 'CANCELLED'];
    case 'IN_PROGRESS':
      return ['COMPLETED', 'CANCELLED'];
    default:
      return [];
  }
}

export default function Services() {
  const navigate = useNavigate();
  const [services, setServices] = useState<AdminService[]>([]);
  const [pagination, setPagination] = useState<Pagination | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [page, setPage] = useState(1);
  const [status, setStatus] = useState('');
  const [query, setQuery] = useState('');
  const [live, setLive] = useState(false);
  const [operationsDays, setOperationsDays] = useState(30);
  const [operations, setOperations] = useState<AdminRideOperations | null>(null);
  const [operationsError, setOperationsError] = useState<string | null>(null);
  const [incidentQueue, setIncidentQueue] = useState<AdminRideIncidentQueue | null>(null);
  const [incidentQueueError, setIncidentQueueError] = useState<string | null>(null);

  const [selected, setSelected] = useState<AdminServiceDetail | null>(null);
  const drawerOpen = selected !== null;
  const drawerRef = useRef<HTMLElement | null>(null);
  const drawerCloseRef = useRef<HTMLButtonElement | null>(null);
  const previousFocusRef = useRef<HTMLElement | null>(null);
  const [detailLoading, setDetailLoading] = useState(false);
  const [detailError, setDetailError] = useState<string | null>(null);
  const [actionError, setActionError] = useState<string | null>(null);
  const [cancelReason, setCancelReason] = useState('');
  const [newStatus, setNewStatus] = useState('');
  const [finalAmount, setFinalAmount] = useState('');
  const [saving, setSaving] = useState(false);
  const [deleting, setDeleting] = useState(false);
  const [incidentNotes, setIncidentNotes] = useState<Record<string, string>>({});
  const [reviewingIncidentId, setReviewingIncidentId] = useState<string | null>(null);

  const load = useCallback((pageNum: number) => {
    const params = new URLSearchParams({ page: String(pageNum), take: '50' });
    if (status) params.set('status', status);
    if (query.trim()) params.set('q', query.trim());
    setLoading(true);
    api.get<AdminServicesResponse>(`/admin/services?${params}`)
      .then((res) => {
        setServices(res.data);
        setPagination(res.pagination);
        setError(null);
      })
      .catch((e) => {
        if (e?.status === 401) { setToken(null); navigate('/login', { replace: true }); return; }
        setError(e instanceof Error ? e.message : 'Erro ao carregar viagens');
      })
      .finally(() => setLoading(false));
  }, [navigate, status, query]);

  const loadOperations = useCallback(() => {
    api.get<AdminRideOperations>(`/admin/ride-operations?days=${operationsDays}`)
      .then((data) => {
        setOperations(data);
        setOperationsError(null);
      })
      .catch((e) => {
        if (e?.status === 401) { setToken(null); navigate('/login', { replace: true }); return; }
        setOperations(null);
        setOperationsError(e instanceof Error ? e.message : 'Erro ao carregar o resumo operacional');
      });
  }, [navigate, operationsDays]);

  const loadIncidentQueue = useCallback(() => {
    api.get<AdminRideIncidentQueue>('/admin/ride-operations/incidents')
      .then((queue) => {
        setIncidentQueue(queue);
        setIncidentQueueError(null);
      })
      .catch((e) => {
        if (e?.status === 401) { setToken(null); navigate('/login', { replace: true }); return; }
        setIncidentQueue(null);
        setIncidentQueueError(e instanceof Error ? e.message : 'Erro ao carregar alertas pendentes');
      });
  }, [navigate]);

  // Mudar o filtro reinicia a paginação: a página 7 do resultado anterior não
  // corresponde a nada na consulta nova.
  useEffect(() => { setPage(1); }, [status, query]);
  useEffect(() => { load(page); }, [page, load]);
  useEffect(() => { loadOperations(); }, [loadOperations]);
  useEffect(() => { loadIncidentQueue(); }, [loadIncidentQueue]);

  // Monitoramento ao vivo: a lista se atualiza sozinha enquanto o admin está olhando.
  useVisibilityPolling(() => {
    void load(page);
    void loadOperations();
    void loadIncidentQueue();
  }, 15000, live);

  useVisibilityPolling(() => {
    if (!selected) return;
    return api.get<AdminServiceDetail>(`/admin/services/${selected.id}`)
        .then((detail) => {
          setSelected(detail);
          setActionError(null);
        })
        .catch((e) => setActionError(e instanceof Error ? e.message : 'Erro ao atualizar o detalhe da viagem'));
  }, 15000, live && Boolean(selected));

  useEffect(() => {
    if (!drawerOpen) {
      previousFocusRef.current?.focus();
      previousFocusRef.current = null;
      return;
    }

    previousFocusRef.current = document.activeElement instanceof HTMLElement
      ? document.activeElement
      : null;
    drawerCloseRef.current?.focus();

    function handleDrawerKeys(event: KeyboardEvent) {
      if (event.key === 'Escape') {
        setSelected(null);
        return;
      }
      if (event.key !== 'Tab' || !drawerRef.current) return;

      const focusable = Array.from(drawerRef.current.querySelectorAll<HTMLElement>(
        'button:not(:disabled), a[href], input:not(:disabled), select:not(:disabled), textarea:not(:disabled), [tabindex]:not([tabindex="-1"])',
      ));
      if (focusable.length === 0) {
        event.preventDefault();
        drawerRef.current.focus();
        return;
      }

      const first = focusable[0];
      const last = focusable[focusable.length - 1];
      if (event.shiftKey && document.activeElement === first) {
        event.preventDefault();
        last?.focus();
      } else if (!event.shiftKey && document.activeElement === last) {
        event.preventDefault();
        first?.focus();
      }
    }

    document.addEventListener('keydown', handleDrawerKeys);
    return () => document.removeEventListener('keydown', handleDrawerKeys);
  }, [drawerOpen]);

  async function openDetail(id: string) {
    setDetailLoading(true);
    setDetailError(null);
    setActionError(null);
    setCancelReason('');
    setNewStatus('');
    try {
      const detail = await api.get<AdminServiceDetail>(`/admin/services/${id}`);
      setSelected(detail);
      setFinalAmount(detail.finalAmount != null ? String(detail.finalAmount) : '');
    } catch (e) {
      setDetailError(e instanceof Error ? e.message : 'Erro ao carregar a viagem');
    } finally {
      setDetailLoading(false);
    }
  }

  async function saveChange() {
    if (!selected) return;
    const body: Record<string, unknown> = {};
    if (newStatus) {
      body.status = newStatus;
      if (newStatus === 'CANCELLED') body.cancellationReason = cancelReason;
    }
    if (finalAmount !== '') body.finalAmount = finalAmount;

    if (Object.keys(body).length === 0) {
      setActionError('Escolha um novo status ou informe um valor final.');
      return;
    }

    setSaving(true);
    setActionError(null);
    try {
      await api.patch<AdminServiceDetail>(`/admin/services/${selected.id}`, body);
      const detail = await api.get<AdminServiceDetail>(`/admin/services/${selected.id}`);
      setSelected(detail);
      setFinalAmount(detail.finalAmount != null ? String(detail.finalAmount) : '');
      setNewStatus('');
      load(page);
      loadOperations();
    } catch (e) {
      setActionError(e instanceof Error ? e.message : 'Erro ao salvar a viagem');
    } finally {
      setSaving(false);
    }
  }

  async function deleteSelected() {
    if (!selected) return;

    const confirmed = window.confirm(
      'Remover esta corrida permanentemente? Os pagamentos e registros do app, notificações pendentes e histórico relacionados serão apagados. Também serão zerados todos os saldos pendentes agregados deste passageiro, inclusive valores de outras corridas. Esta ação não estorna pagamentos na Stripe, não apaga registros do processador e não remove notificações já entregues.',
    );
    if (!confirmed) return;

    setDeleting(true);
    setActionError(null);
    try {
      await api.delete(`/admin/services/${selected.id}`);
      setSelected(null);
      load(page);
      loadOperations();
      loadIncidentQueue();
    } catch (e) {
      setActionError(e instanceof Error ? e.message : 'Erro ao remover a corrida');
    } finally {
      setDeleting(false);
    }
  }

  async function reviewIncident(incidentId: string, nextStatus: 'CONFIRMED' | 'DISMISSED') {
    if (!selected) return;
    const note = incidentNotes[incidentId]?.trim() ?? '';
    if (note.length < 3) {
      setActionError('Descreva o motivo da revisão com pelo menos 3 caracteres.');
      return;
    }
    setReviewingIncidentId(incidentId);
    setActionError(null);
    try {
      const updated = await api.patch<AdminServiceDetail['incidents'][number]>(
        `/admin/services/${selected.id}/incidents/${incidentId}`,
        { status: nextStatus, note },
      );
      setSelected((current) => current ? {
        ...current,
        incidents: current.incidents.map((incident) => incident.id === incidentId ? updated : incident),
      } : current);
      loadOperations();
      loadIncidentQueue();
    } catch (e) {
      setActionError(e instanceof Error ? e.message : 'Não foi possível revisar o alerta');
    } finally {
      setReviewingIncidentId(null);
    }
  }

  const totalPages = pagination ? Math.max(1, Math.ceil(pagination.total / pagination.take)) : 1;
  const targets = selected ? editableTargets(selected.status) : [];
  const activeRides = operations
    ? Object.values(operations.activeByStatus).reduce((sum, count) => sum + count, 0)
    : null;

  return (
    <>
      <div className="page-header">
        <h1 className="page-title">Viagens</h1>
        <div className="ride-page-controls">
          <label className="switch-inline">
            <input type="checkbox" checked={live} onChange={(e) => setLive(e.target.checked)} />
            Monitorar ao vivo
          </label>
          <label className="ride-period-control">
            <span>Resumo dos últimos</span>
            <select value={operationsDays} onChange={(e) => setOperationsDays(Number(e.target.value))}>
              <option value={7}>7 dias</option>
              <option value={30}>30 dias</option>
              <option value={90}>90 dias</option>
            </select>
          </label>
        </div>
      </div>

      {operationsError && <div className="error-msg">{operationsError}</div>}
      <section className="ride-operations-summary" aria-label="Resumo operacional" aria-busy={!operations}>
        <div className="ride-summary-item"><span>Corridas ativas</span><b>{activeRides ?? '...'}</b></div>
        <div className="ride-summary-item"><span>Alertas para revisar</span><b>{operations?.incidentsToReview ?? '...'}</b></div>
        <div className="ride-summary-item"><span>Pagamentos falhos</span><b>{operations?.failedPayments ?? '...'}</b></div>
        <div className="ride-summary-item"><span>Concluídas sem pagamento</span><b>{operations?.completedUnpaid ?? '...'}</b></div>
        <div className="ride-summary-item"><span>Média até aceite</span><b>{fmtDuration(operations?.averages.requestToAcceptance.seconds)}</b></div>
        <div className="ride-summary-item"><span>Média da viagem</span><b>{fmtDuration(operations?.averages.tripDuration.seconds)}</b></div>
      </section>

      <section className="ride-incident-queue ride-cancellation-monitor" aria-labelledby="ride-cancellation-monitor-title" aria-busy={!operations}>
        <div className="ride-audit-section-head">
          <h2 id="ride-cancellation-monitor-title">Monitoramento de cancelamentos</h2>
          {operations && <span>{operations.cancellations.length} registros</span>}
        </div>
        {!operations && !operationsError && <p className="detail-note">Carregando cancelamentos...</p>}
        {operations?.cancellations.length === 0 && (
          <p className="detail-note">Nenhum cancelamento ou proposta no período selecionado.</p>
        )}
        {operations?.cancellations.map((cancellation) => (
          <div className="ride-incident-queue-row" key={cancellation.id}>
            <div className="ride-incident-queue-route">
              <b>{cancellation.title}</b>
              <span>
                {cancellation.clientName} · {cancellation.providerName ?? 'Motorista não atribuído'} · {cancellationInitiatorLabel(cancellation.initiator)}
              </span>
              <span>
                {cancellation.type === 'PROPOSAL' ? 'Proposta' : 'Cancelamento'} · {cancellation.reason ?? 'Motivo não informado'}
              </span>
            </div>
            <div className="ride-incident-queue-meta">
              <span className={`badge ${STATUS_BADGE[cancellation.status] ?? 'yellow'}`}>
                {cancellationStatusLabel(cancellation.status)}
              </span>
              <span>Etapa: {cancellationStageLabel(cancellation.stage)}</span>
              <span>{fmtDate(cancellation.activityAt)}</span>
              <button className="btn btn-sm" disabled={detailLoading} onClick={() => openDetail(cancellation.serviceId)}>
                Ver viagem
              </button>
            </div>
          </div>
        ))}
      </section>

      <section className="ride-incident-queue" aria-labelledby="ride-incident-queue-title" aria-busy={!incidentQueue}>
        <div className="ride-audit-section-head">
          <h2 id="ride-incident-queue-title">Alertas aguardando revisão</h2>
          {incidentQueue && <span>{incidentQueue.total} pendentes</span>}
        </div>
        {incidentQueueError && <div className="error-msg">{incidentQueueError}</div>}
        {!incidentQueue && !incidentQueueError && <p className="detail-note">Carregando alertas...</p>}
        {incidentQueue?.data.length === 0 && (
          <p className="detail-note">Nenhum alerta de rota aguarda revisão.</p>
        )}
        {incidentQueue?.data.map((incident) => (
          <div className="ride-incident-queue-row" key={incident.id}>
            <div className="ride-incident-queue-route">
              <b>{incident.serviceRequest.title}</b>
              <span>{incident.serviceRequest.client.name} - {incident.serviceRequest.provider?.user.name ?? 'Motorista não atribuído'}</span>
              <span>{incident.serviceRequest.originAddress} → {incident.serviceRequest.destAddress ?? 'Destino indisponível'}</span>
            </div>
            <div className="ride-incident-queue-meta">
              <span>Início {fmtDate(incident.startedAt)}</span>
              <span>Maior desvio {incident.maxDistanceM == null ? 'sem dados' : `${Math.round(incident.maxDistanceM)} m`}</span>
              <button className="btn btn-sm" disabled={detailLoading} onClick={() => openDetail(incident.serviceRequest.id)}>
                Ver corrida
              </button>
            </div>
          </div>
        ))}
        {incidentQueue && incidentQueue.total > incidentQueue.data.length && (
          <p className="ride-audit-footnote">Mostrando {incidentQueue.data.length} de {incidentQueue.total} alertas. Revise os mais antigos primeiro.</p>
        )}
      </section>

      <div className="filter-bar">
        <input
          className="filter-search"
          placeholder="Buscar por título, endereço, passageiro ou motorista…"
          value={query}
          onChange={(e) => setQuery(e.target.value)}
        />
        <select value={status} onChange={(e) => setStatus(e.target.value)}>
          <option value="">Todos os status</option>
          {ALL_STATUSES.map((s) => (
            <option key={s} value={s}>{STATUS_LABEL[s]}</option>
          ))}
        </select>
      </div>

      {error && <div className="error-msg">{error}</div>}
      {detailError && <div className="error-msg">{detailError}</div>}
      {loading && services.length === 0 && <div className="loading">Carregando viagens…</div>}
      {!loading && services.length === 0 && !error && (
        <div className="empty">Nenhuma viagem encontrada.</div>
      )}

      {services.length > 0 && (
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>Viagem</th><th>Passageiro</th><th>Motorista</th><th>Origem → Destino</th>
                <th>Valor</th><th>Status</th><th>Data</th><th>Ações</th>
              </tr>
            </thead>
            <tbody>
              {services.map((s) => (
                <tr key={s.id}>
                  <td>{s.title}</td>
                  <td>{s.client?.name ?? 'Sem passageiro'}</td>
                    <td>{s.provider?.user?.name ?? 'Não atribuído'}</td>
                    <td className="cell-route">{s.originAddress ?? 'Origem indisponível'} → {s.destAddress ?? 'Destino indisponível'}</td>
                  <td>{fmtPrice(s.suggestedPrice)}</td>
                  <td>
                    <span className={`badge ${STATUS_BADGE[s.status] ?? 'gray'}`}>
                      {STATUS_LABEL[s.status] ?? s.status}
                    </span>
                  </td>
                  <td>{fmtDate(s.createdAt)}</td>
                  <td>
                    <button className="btn btn-sm" onClick={() => openDetail(s.id)} disabled={detailLoading}>
                      {detailLoading ? 'Abrindo...' : 'Editar corrida'}

                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}

      {pagination && (
        <div className="pagination">
          <button className="btn btn-sm" disabled={page <= 1} onClick={() => setPage((p) => p - 1)}>
            ← Anterior
          </button>
          <span className="pagination-info">
            Página {page} de {totalPages} ({pagination.total} viagens)
          </span>
          <button className="btn btn-sm" disabled={!pagination.hasMore} onClick={() => setPage((p) => p + 1)}>
            Próxima →
          </button>
        </div>
      )}

      {selected && (
        <div className="drawer-backdrop" onClick={() => setSelected(null)}>
          <aside
            ref={drawerRef}
            className="drawer"
            role="dialog"
            aria-modal="true"
            aria-labelledby="ride-detail-title"
            tabIndex={-1}
            onClick={(e) => e.stopPropagation()}
          >
            <header className="drawer-head">
              <div>
                <h2 id="ride-detail-title">{selected.title}</h2>
                <span className={`badge ${STATUS_BADGE[selected.status] ?? 'gray'}`}>
                  {STATUS_LABEL[selected.status] ?? selected.status}
                </span>
              </div>
              <button ref={drawerCloseRef} className="drawer-close" onClick={() => setSelected(null)} aria-label="Fechar">×</button>
            </header>

            <div className="drawer-body">
              {live && <p className="ride-live-note">Detalhe atualizado automaticamente a cada 15 segundos.</p>}
              {actionError && <div className="error-msg">{actionError}</div>}

              <section className="ride-audit-section">
                <h3>Indicadores da corrida</h3>
                <div className="ride-audit-metrics">
                  <div><span>Pedido até aceite</span><b>{fmtDuration(selected.calculated.secondsFromRequestToAcceptance)}</b></div>
                  <div><span>Deslocamento até embarque</span><b>{fmtDuration(selected.calculated.secondsFromDriverDepartureToPickup)}</b></div>
                  <div><span>Espera para embarque</span><b>{fmtDuration(selected.calculated.secondsFromArrivalToBoarding)}</b></div>
                  <div><span>Duração da viagem</span><b>{fmtDuration(selected.calculated.tripDurationSeconds)}</b></div>
                  <div><span>Desembarque até pagamento</span><b>{fmtDuration(selected.calculated.secondsFromDropoffToPayment)}</b></div>
                  <div><span>Até voltar a circular</span><b>{fmtDuration(selected.calculated.secondsFromDropoffToNextMovement)}</b></div>
                </div>
                <p className="ride-audit-footnote">Métricas sem marcos registrados aparecem como indisponíveis, sem estimativas.</p>
              </section>

              <dl className="detail-list">
                <dt>Passageiro</dt>
                <dd>
                  {selected.client.name}
                  {selected.client.phone ? ` - ${selected.client.phone}` : ''}
                  {!selected.client.active && <span className="badge red inline-badge">suspenso</span>}
                </dd>
                <dt>Motorista</dt>
                <dd>
                  {selected.provider
                    ? `${selected.provider.user.name}${selected.provider.vehiclePlate ? ` - ${selected.provider.vehiclePlate}` : ''} (${selected.provider.available ? 'disponível' : 'indisponível'})`
                    : 'Não atribuído'}
                </dd>
                {selected.provider && (
                  <>
                    <dt>Avaliação do motorista</dt>
                    <dd>{selected.provider.ratingCount > 0
                      ? `${selected.provider.ratingAvg.toFixed(1)} de 5 (${selected.provider.ratingCount} avaliações)`
                      : 'Sem avaliações registradas'}</dd>
                  </>
                )}
                <dt>Origem</dt>
                <dd>{selected.originAddress ?? 'Indisponível'}</dd>
                <dt>Destino</dt>
                <dd>{selected.destAddress ?? 'Indisponível'}</dd>
                <dt>Pagamento</dt>
                <dd>{selected.paymentMethod} - {selected.paymentStatus}</dd>
                <dt>Valor sugerido</dt>
                <dd>{fmtPrice(selected.suggestedPrice)}</dd>
                <dt>Valor final</dt>
                <dd>{fmtPrice(selected.finalAmount)}</dd>
                <dt>Criada em</dt>
                <dd>{fmtDate(selected.createdAt)}</dd>
                {selected.provider && (
                  <>
                    <dt>Veículo</dt>
                    <dd>{selected.provider.vehicleModel ?? 'Modelo indisponível'}</dd>
                  </>
                )}
              </dl>

              <RideRoute detail={selected} />

              {selected.cancellationReason && (
                <p className="detail-note">Cancelada: {selected.cancellationReason}</p>
              )}

              <section className="ride-audit-section">
                <h3>Ofertas e aceite</h3>
                {selected.offers.length === 0 ? (
                  <p className="detail-note">Nenhuma oferta registrada para esta corrida.</p>
                ) : (
                  <div className="ride-audit-list">
                    {selected.offers.map((offer) => (
                      <div className="ride-audit-row" key={offer.id}>
                        <div>
                          <b>{offer.provider.name}</b>
                          <span>{fmtDate(offer.createdAt)}</span>
                        </div>
                        <div>
                          <span className={`badge ${offer.status === 'ACCEPTED' ? 'green' : 'gray'}`}>
                            {offer.status === 'ACCEPTED' ? 'Aceitou' : offer.status.replace(/_/g, ' ')}
                          </span>
                          {offer.respondedAt && <span>Resposta {fmtDate(offer.respondedAt)}</span>}
                          <b>{fmtPrice(offer.price)}</b>
                        </div>
                      </div>
                    ))}
                  </div>
                )}
              </section>

              <section className="ride-audit-section">
                <h3>Paradas e ajustes de tarifa</h3>
                {selected.stops.length === 0 && selected.fareAdjustments.length === 0 ? (
                  <p className="detail-note">Nenhuma parada ou ajuste registrado.</p>
                ) : (
                  <div className="ride-audit-list">
                    {selected.stops.map((stop) => (
                      <div className="ride-audit-row" key={stop.id}>
                          <div>
                            <b>{stop.address}</b>
                            <span>Solicitada em {fmtDate(stop.requestedAt)}</span>
                            <span>{stop.arrivedAt ? `Chegada ${fmtDate(stop.arrivedAt)}` : 'Chegada sem registro'}</span>
                            {stop.completedAt && <span>Concluída em {fmtDate(stop.completedAt)}</span>}
                          </div>
                          <b>{fmtPrice(stop.routeFee)}</b>
                        </div>
                    ))}
                    {selected.fareAdjustments.map((adjustment) => (
                      <div className="ride-audit-row" key={adjustment.id}>
                        <div><b>{adjustment.type.replace(/_/g, ' ')}</b><span>{adjustment.reason} - {fmtDate(adjustment.createdAt)}</span></div>
                        <b>{fmtPrice(adjustment.amount)}</b>
                      </div>
                    ))}
                  </div>
                )}
              </section>

              <section className="ride-audit-section">
                <h3>Pagamento</h3>
                <p className="ride-audit-footnote">
                  Estado atual: {selected.paymentStatus}. Método: {selected.paymentMethod}. Pagamento registrado em {selected.paidAt ? fmtDate(selected.paidAt) : 'sem data'}.
                </p>
                {selected.paymentTransactions.length === 0 ? (
                  <p className="detail-note">Nenhuma transação registrada.</p>
                ) : (
                  <div className="ride-audit-list">
                    {selected.paymentTransactions.map((transaction) => (
                      <div className="ride-audit-row" key={transaction.id}>
                        <div>
                          <b>{transaction.method} - {transaction.status}</b>
                          <span>{fmtDate(transaction.createdAt)}{transaction.externalId ? ` - Referência ${transaction.externalId}` : ''}</span>
                        </div>
                        <b>{fmtPrice(transaction.amount)}</b>
                      </div>
                    ))}
                  </div>
                )}
              </section>

              <section className="ride-audit-section">
                <h3>Validação de embarque</h3>
                <p className="ride-audit-footnote">Por segurança, os PINs digitados nunca são exibidos nem armazenados.</p>
                <div className="ride-audit-inline-metrics">
                  <span>Tentativas <b>{selected.calculated.pinAttempts?.total ?? 'Sem registro'}</b></span>
                  <span>Incorretas <b>{selected.calculated.pinAttempts?.incorrect ?? 'Sem registro'}</b></span>
                  <span>PIN validado em <b>{selected.pinVerifiedAt ? fmtDate(selected.pinVerifiedAt) : 'Sem registro'}</b></span>
                </div>
              </section>

              <section className="ride-audit-section">
                <h3>Alertas de operação</h3>
                {selected.incidents.length === 0 ? (
                  <p className="detail-note">Nenhum alerta registrado.</p>
                ) : (
                  <div className="ride-audit-list">
                    {selected.incidents.map((incident) => (
                      <div className="ride-incident" key={incident.id}>
                        <div className="ride-audit-row">
                          <div>
                            <b>{incident.type.replace(/_/g, ' ')}</b>
                            <span>Início {fmtDate(incident.startedAt)}{incident.endedAt ? ` - fim ${fmtDate(incident.endedAt)}` : ''}</span>
                          </div>
                          <span className={`badge ${incident.status === 'NEEDS_REVIEW' ? 'yellow' : incident.status === 'CONFIRMED' ? 'red' : 'gray'}`}>
                            {incident.status === 'NEEDS_REVIEW' ? 'Revisão pendente' : incident.status === 'CONFIRMED' ? 'Confirmado' : incident.status === 'DISMISSED' ? 'Descartado' : incident.status === 'CLEARED' ? 'Encerrado' : incident.status}
                          </span>
                        </div>
                        {incident.maxDistanceM != null && <p>Maior distância da rota: {incident.maxDistanceM} m</p>}
                        {selected.calculated.routeDeviationMonitoringAvailable && (
                          <p className="ride-audit-footnote">Alerta criado após mais de 150 m fora da rota por pelo menos 2 minutos.</p>
                        )}
                        {incident.reviewNote && <p className="ride-audit-footnote">Revisão: {incident.reviewNote}</p>}
                        {incident.status === 'NEEDS_REVIEW' && (
                          <>
                            <label className="field">
                              <span>Motivo da revisão</span>
                              <textarea
                                rows={2}
                                value={incidentNotes[incident.id] ?? ''}
                                onChange={(e) => setIncidentNotes((current) => ({ ...current, [incident.id]: e.target.value }))}
                                placeholder="Explique a confirmação ou o descarte"
                              />
                            </label>
                            <div className="ride-incident-actions">
                              <button className="btn btn-sm" disabled={reviewingIncidentId === incident.id} onClick={() => reviewIncident(incident.id, 'CONFIRMED')}>
                                Confirmar alerta
                              </button>
                              <button className="btn btn-sm btn-secondary" disabled={reviewingIncidentId === incident.id} onClick={() => reviewIncident(incident.id, 'DISMISSED')}>
                                Descartar alerta
                              </button>
                            </div>
                          </>
                        )}
                      </div>
                    ))}
                  </div>
                )}
              </section>

              <section className="ride-audit-section">
                <h3>Linha do tempo</h3>
                {selected.events.length === 0 ? (
                  <p className="detail-note">Esta corrida não possui eventos de auditoria registrados.</p>
                ) : (
                  <ol className="ride-timeline">
                    {selected.events.map((event) => (
                      <li key={event.id}>
                        <time dateTime={event.createdAt}>{fmtDate(event.createdAt)}</time>
                        <b>{eventLabel(event.action)}</b>
                        <span>{eventDescription(event.action, event.metadata) ?? event.actor?.name ?? 'Sistema'}</span>
                      </li>
                    ))}
                  </ol>
                )}
              </section>

              {targets.length > 0 ? (
                <div className="drawer-form">
                  <h3>Editar corrida</h3>
                  <label className="field">
                    <span>Novo status</span>
                    <select value={newStatus} onChange={(e) => setNewStatus(e.target.value)}>
                      <option value="">Manter como está</option>
                      {targets.map((s) => (
                        <option key={s} value={s}>{STATUS_LABEL[s]}</option>
                      ))}
                    </select>
                  </label>

                  {newStatus === 'CANCELLED' && (
                    <label className="field">
                      <span>Motivo do cancelamento</span>
                      <textarea
                        rows={2}
                        value={cancelReason}
                        onChange={(e) => setCancelReason(e.target.value)}
                        placeholder="Obrigatório para cancelar"
                      />
                    </label>
                  )}

                  <label className="field">
                    <span>Valor final cobrado</span>
                    <input
                      type="number"
                      min={0}
                      step="0.01"
                      value={finalAmount}
                      onChange={(e) => setFinalAmount(e.target.value)}
                      placeholder="Deixe vazio para manter"
                    />
                  </label>

                  <button className="btn" onClick={saveChange} disabled={saving || deleting}>
                    {saving ? 'Salvando…' : 'Salvar alterações'}
                  </button>
                </div>
              ) : (
                <p className="detail-note">
                  Viagem encerrada - não aceita mais alterações de status.
                </p>
              )}

              <section className="ride-audit-section">
                <h3>Remover corrida</h3>
                <p className="detail-note">
                  A remoção apaga os registros relacionados no app e zera todos os saldos
                  pendentes agregados do passageiro, inclusive valores de outras corridas.
                  Não pode ser desfeita; pagamentos processados e notificações já entregues
                  não são revertidos.
                </p>
                <button
                  className="btn danger"
                  onClick={deleteSelected}
                  disabled={deleting || saving}
                >
                  {deleting ? 'Removendo…' : 'Remover corrida'}
                </button>
              </section>

              {selected.reviews.length > 0 && (
                <>
                  <h3>Avaliações</h3>
                  {selected.reviews.map((r) => (
                    <p key={r.id} className="detail-note">Nota {r.rating} - {r.comment ?? 'Sem comentário'}</p>
                  ))}
                </>
              )}
            </div>
          </aside>
        </div>
      )}
    </>
  );
}
