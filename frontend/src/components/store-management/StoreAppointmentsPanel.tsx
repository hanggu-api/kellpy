import { useCallback, useEffect, useState } from 'react';
import {
  createStoreAvailability,
  createStoreProfessional,
  createStoreService,
  decideStoreAppointment,
  listStoreAppointments,
  listStoreAvailability,
  listStoreProfessionals,
  listStoreServices,
} from '../../store-management.api';
import type {
  StoreAppointment,
  StoreAvailabilitySlot,
  StoreProfessional,
  StoreService,
} from '../../store-management.api';

interface Props {
  storeId: string;
}

function today() {
  return new Date().toISOString().slice(0, 10);
}

export default function StoreAppointmentsPanel({ storeId }: Props) {
  const [date, setDate] = useState(today);
  const [appointments, setAppointments] = useState<StoreAppointment[]>([]);
  const [services, setServices] = useState<StoreService[]>([]);
  const [professionals, setProfessionals] = useState<StoreProfessional[]>([]);
  const [slots, setSlots] = useState<StoreAvailabilitySlot[]>([]);
  const [serviceName, setServiceName] = useState('');
  const [servicePrice, setServicePrice] = useState('');
  const [serviceDuration, setServiceDuration] = useState('30');
  const [serviceProfessionalId, setServiceProfessionalId] = useState('');
  const [professionalName, setProfessionalName] = useState('');
  const [professionalRole, setProfessionalRole] = useState('');
  const [slotStart, setSlotStart] = useState('09:00');
  const [slotEnd, setSlotEnd] = useState('09:30');
  const [slotServiceId, setSlotServiceId] = useState('');
  const [slotProfessionalId, setSlotProfessionalId] = useState('');
  const [busyId, setBusyId] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(async () => {
    setLoading(true);
    try {
      const [nextAppointments, nextServices, nextProfessionals, nextSlots] = await Promise.all([
        listStoreAppointments(storeId),
        listStoreServices(storeId),
        listStoreProfessionals(storeId),
        listStoreAvailability(storeId, date),
      ]);
      setAppointments(nextAppointments);
      setServices(nextServices);
      setProfessionals(nextProfessionals);
      setSlots(nextSlots);
      setError(null);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Não foi possível carregar a agenda.');
    } finally {
      setLoading(false);
    }
  }, [date, storeId]);

  useEffect(() => {
    void load();
  }, [load]);

  async function decide(appointment: StoreAppointment, status: 'CONFIRMED' | 'REJECTED') {
    setBusyId(appointment.id);
    setError(null);
    try {
      await decideStoreAppointment(storeId, appointment.id, status);
      await load();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Não foi possível atualizar o agendamento.');
    } finally {
      setBusyId(null);
    }
  }

  async function addService(event: React.FormEvent) {
    event.preventDefault();
    const price = Number(servicePrice);
    const duration = Number(serviceDuration);
    if (!serviceName.trim() || !Number.isFinite(price) || price < 0 || !Number.isSafeInteger(duration)) {
      setError('Confira o nome, o preço e a duração do serviço.');
      return;
    }
    setSaving(true);
    setError(null);
    try {
      await createStoreService(storeId, {
        name: serviceName.trim(),
        description: '',
        priceCents: Math.round(price * 100),
        durationMinutes: duration,
        professionalId: serviceProfessionalId || null,
      });
      setServiceName('');
      setServicePrice('');
      await load();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Não foi possível cadastrar o serviço.');
    } finally {
      setSaving(false);
    }
  }

  async function addProfessional(event: React.FormEvent) {
    event.preventDefault();
    if (!professionalName.trim() || !professionalRole.trim()) {
      setError('Informe o nome e a função do profissional.');
      return;
    }
    setSaving(true);
    setError(null);
    try {
      await createStoreProfessional(storeId, {
        name: professionalName.trim(),
        role: professionalRole.trim(),
        bio: '',
      });
      setProfessionalName('');
      setProfessionalRole('');
      await load();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Não foi possível cadastrar o profissional.');
    } finally {
      setSaving(false);
    }
  }

  async function addSlot(event: React.FormEvent) {
    event.preventDefault();
    setSaving(true);
    setError(null);
    try {
      await createStoreAvailability(storeId, {
        date,
        startTime: slotStart,
        endTime: slotEnd,
        serviceId: slotServiceId || null,
        professionalId: slotProfessionalId || null,
      });
      await load();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Não foi possível criar o horário.');
    } finally {
      setSaving(false);
    }
  }

  return (
    <div className="store-workspace-grid">
      <section className="store-panel store-panel-wide">
        <div className="store-panel-heading">
          <div>
            <h2>Agenda de serviços</h2>
            <p className="section-subtitle">Novos horários são confirmados automaticamente; solicitações pendentes antigas ainda podem ser decididas.</p>
          </div>
          <button className="btn btn-secondary" type="button" onClick={() => void load()} disabled={loading}>Atualizar</button>
        </div>
        {appointments.length === 0 && !loading && <p className="text-dim">Nenhum agendamento cadastrado.</p>}
        {appointments.length > 0 && (
          <div className="table-wrap">
            <table>
              <thead><tr><th>Data e horário</th><th>Cliente</th><th>Serviço</th><th>Profissional</th><th>Status</th><th>Ações</th></tr></thead>
              <tbody>
                {appointments.map((appointment) => (
                  <tr key={appointment.id}>
                    <td>{new Date(`${appointment.date}T${appointment.startTime}`).toLocaleString('pt-BR', { dateStyle: 'short', timeStyle: 'short' })}</td>
                    <td>{appointment.customerName}</td>
                    <td>{appointment.serviceName}</td>
                    <td>{appointment.professionalName ?? 'Sem profissional definido'}</td>
                    <td><span className="badge gray">{appointment.status}</span></td>
                    <td>
                      {appointment.status === 'PENDING' && (
                        <div className="store-row-actions">
                          <button className="btn btn-sm" type="button" disabled={busyId === appointment.id} onClick={() => void decide(appointment, 'CONFIRMED')}>Confirmar</button>
                          <button className="btn btn-sm btn-secondary" type="button" disabled={busyId === appointment.id} onClick={() => void decide(appointment, 'REJECTED')}>Recusar</button>
                        </div>
                      )}
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>

      <section className="store-panel">
        <h2>Serviços</h2>
        <form className="store-form" onSubmit={addService}>
          <label className="field"><span>Nome</span><input required value={serviceName} onChange={(event) => setServiceName(event.target.value)} /></label>
          <label className="field"><span>Preço (R$)</span><input required type="number" min="0" step="0.01" value={servicePrice} onChange={(event) => setServicePrice(event.target.value)} /></label>
          <label className="field"><span>Duração (minutos)</span><input required type="number" min="5" max="480" step="1" value={serviceDuration} onChange={(event) => setServiceDuration(event.target.value)} /></label>
          <label className="field">
            <span>Profissional responsável</span>
            <select value={serviceProfessionalId} onChange={(event) => setServiceProfessionalId(event.target.value)}>
              <option value="">Não definido</option>
              {professionals.filter((professional) => professional.active).map((professional) => <option key={professional.id} value={professional.id}>{professional.name}</option>)}
            </select>
          </label>
          <button className="btn" type="submit" disabled={saving}>Adicionar serviço</button>
        </form>
        <div className="store-compact-list">
          {services.map((service) => (
            <div className="store-category-row" key={service.id}>
              <span>{service.name}<small>{service.durationMinutes} min, {(service.priceCents / 100).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' })}</small></span>
              <span className={`badge ${service.active ? 'green' : 'gray'}`}>{service.active ? 'Ativo' : 'Inativo'}</span>
            </div>
          ))}
        </div>
      </section>

      <section className="store-panel">
        <h2>Profissionais</h2>
        <form className="store-form" onSubmit={addProfessional}>
          <label className="field"><span>Nome</span><input required value={professionalName} onChange={(event) => setProfessionalName(event.target.value)} /></label>
          <label className="field"><span>Função</span><input required value={professionalRole} onChange={(event) => setProfessionalRole(event.target.value)} /></label>
          <button className="btn" type="submit" disabled={saving}>Adicionar profissional</button>
        </form>
        <div className="store-compact-list">
          {professionals.map((professional) => (
            <div className="store-category-row" key={professional.id}>
              <span>{professional.name}<small>{professional.role}</small></span>
              <span className={`badge ${professional.active ? 'green' : 'gray'}`}>{professional.active ? 'Ativo' : 'Inativo'}</span>
            </div>
          ))}
        </div>
      </section>

      <section className="store-panel store-panel-wide">
        <div className="store-panel-heading">
          <div>
            <h2>Disponibilidade</h2>
            <p className="section-subtitle">Crie horários disponíveis para reserva.</p>
          </div>
          <label className="field store-date-field">
            <span>Data</span>
            <input type="date" value={date} min={today()} onChange={(event) => setDate(event.target.value)} />
          </label>
        </div>
        <form className="store-inline-form" onSubmit={addSlot}>
          <label className="field"><span>Início</span><input required type="time" value={slotStart} onChange={(event) => setSlotStart(event.target.value)} /></label>
          <label className="field"><span>Fim</span><input required type="time" value={slotEnd} onChange={(event) => setSlotEnd(event.target.value)} /></label>
          <label className="field">
            <span>Serviço</span>
            <select value={slotServiceId} onChange={(event) => setSlotServiceId(event.target.value)}>
              <option value="">Qualquer serviço</option>
              {services.filter((service) => service.active).map((service) => <option key={service.id} value={service.id}>{service.name}</option>)}
            </select>
          </label>
          <label className="field">
            <span>Profissional</span>
            <select value={slotProfessionalId} onChange={(event) => setSlotProfessionalId(event.target.value)}>
              <option value="">Qualquer profissional</option>
              {professionals.filter((professional) => professional.active).map((professional) => <option key={professional.id} value={professional.id}>{professional.name}</option>)}
            </select>
          </label>
          <button className="btn" type="submit" disabled={saving}>Criar horário</button>
        </form>
        {slots.length === 0 && !loading && <p className="text-dim">Não há horários cadastrados para esta data.</p>}
        {slots.length > 0 && (
          <div className="table-wrap">
            <table>
              <thead><tr><th>Horário</th><th>Serviço</th><th>Profissional</th><th>Status</th></tr></thead>
              <tbody>
                {slots.map((slot) => (
                  <tr key={slot.id}>
                    <td>{slot.startTime} - {slot.endTime}</td>
                    <td>{slot.serviceName ?? 'Qualquer serviço'}</td>
                    <td>{slot.professionalName ?? 'Qualquer profissional'}</td>
                    <td><span className="badge gray">{slot.status}</span></td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
        )}
      </section>
      {error && <div className="error-msg store-panel-wide" role="alert">{error}</div>}
    </div>
  );
}
