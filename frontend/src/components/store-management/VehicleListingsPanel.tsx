import { useEffect, useState } from 'react';
import { createVehicleListing, listVehicleListings, updateVehicleListing } from '../../store-management.api';
import type { VehicleListing } from '../../store-management.api';

export default function VehicleListingsPanel({ storeId }: { storeId: string }) {
  const [items, setItems] = useState<VehicleListing[]>([]);
  const [selected, setSelected] = useState<VehicleListing | null>(null);
  const [title, setTitle] = useState('');
  const [category, setCategory] = useState('CAR');
  const [brand, setBrand] = useState('');
  const [model, setModel] = useState('');
  const [price, setPrice] = useState('');
  const [city, setCity] = useState('');
  const [state, setState] = useState('');
  const [fuelType, setFuelType] = useState('FLEX');
  const [powerValue, setPowerValue] = useState('');
  const [powerUnit, setPowerUnit] = useState('CV');
  const [mileageKm, setMileageKm] = useState('');
  const [color, setColor] = useState('');
  const [electric, setElectric] = useState(false);
  const [status, setStatus] = useState('DRAFT');
  const [message, setMessage] = useState<string | null>(null);

  async function load() { try { setItems(await listVehicleListings(storeId)); } catch (error) { setMessage(error instanceof Error ? error.message : 'Não foi possível carregar os anúncios.'); } }
  useEffect(() => { void load(); }, [storeId]);

  function edit(item: VehicleListing) {
    setSelected(item); setTitle(item.title); setCategory(item.category); setBrand(item.brand ?? ''); setModel(item.model ?? ''); setPrice((item.priceCents / 100).toFixed(2)); setCity(item.city); setState(item.state); setStatus(item.status); setFuelType(item.fuelType ?? 'FLEX'); setPowerValue(item.powerValue == null ? '' : String(item.powerValue)); setPowerUnit(item.powerUnit ?? 'CV'); setMileageKm(item.mileageKm == null ? '' : String(item.mileageKm)); setColor(item.color ?? ''); setElectric(Boolean(item.electric));
  }

  async function save(event: React.FormEvent) {
    event.preventDefault();
    const priceCents = Math.round(Number(price.replace(',', '.')) * 100);
    if (!title.trim() || !city.trim() || !state.trim() || !Number.isSafeInteger(priceCents) || priceCents < 0) return;
    try {
      const vehicleData = { title: title.trim(), priceCents, status, description: selected?.description ?? null, brand: brand.trim() || null, model: model.trim() || null, fuelType, powerValue: powerValue ? Number(powerValue) : null, powerUnit, mileageKm: mileageKm ? Number(mileageKm) : null, color: color.trim() || null, electric };
      if (selected) await updateVehicleListing(selected.id, vehicleData);
      else await createVehicleListing({ storeId, category, ...vehicleData, city: city.trim(), state: state.trim().toUpperCase() });
      setMessage(selected ? 'Anúncio atualizado.' : 'Anúncio salvo como rascunho.'); setSelected(null); setTitle(''); setBrand(''); setModel(''); setPrice(''); await load();
    } catch (error) { setMessage(error instanceof Error ? error.message : 'Não foi possível salvar o anúncio.'); }
  }

  return <section className="store-panel">
    <h2>Anúncios de veículos</h2>
    <p className="text-dim">Cadastre carros, motos e veículos elétricos com ficha técnica e publicação controlada.</p>
    <div className="store-category-list">{items.map((item) => <button className="store-category-row" type="button" key={item.id} onClick={() => edit(item)}><span>{item.title}<small>{item.category} · {item.status} · {(item.priceCents / 100).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' })}</small></span></button>)}</div>
    <form className="store-form-grid" onSubmit={save}>
      <label className="field"><span>Categoria</span><select value={category} onChange={(event) => setCategory(event.target.value)} disabled={Boolean(selected)}><option value="CAR">Carro</option><option value="MOTORCYCLE">Moto</option><option value="ELECTRIC">Elétrico</option><option value="OTHER">Outro</option></select></label>
      <label className="field"><span>Título</span><input value={title} onChange={(event) => setTitle(event.target.value)} maxLength={180} required /></label>
      <label className="field"><span>Marca</span><input value={brand} onChange={(event) => setBrand(event.target.value)} /></label>
      <label className="field"><span>Modelo</span><input value={model} onChange={(event) => setModel(event.target.value)} /></label>
      <label className="field"><span>Preço</span><input value={price} onChange={(event) => setPrice(event.target.value)} inputMode="decimal" required /></label>
      <label className="field"><span>Cidade</span><input value={city} onChange={(event) => setCity(event.target.value)} required /></label>
      <label className="field"><span>Estado</span><input value={state} onChange={(event) => setState(event.target.value)} maxLength={2} required /></label>
      <label className="field"><span>Combustível</span><select value={fuelType} onChange={(event) => setFuelType(event.target.value)}><option value="FLEX">Flex</option><option value="GASOLINE">Gasolina</option><option value="ETHANOL">Etanol</option><option value="DIESEL">Diesel</option><option value="HYBRID">Híbrido</option><option value="ELECTRIC">Elétrico</option></select></label>
      <label className="field"><span>Potência</span><input value={powerValue} onChange={(event) => setPowerValue(event.target.value)} type="number" min="0" step="0.1" /></label>
      <label className="field"><span>Unidade da potência</span><select value={powerUnit} onChange={(event) => setPowerUnit(event.target.value)}><option value="CV">CV</option><option value="KW">kW</option><option value="HP">HP</option></select></label>
      <label className="field"><span>Quilometragem</span><input value={mileageKm} onChange={(event) => setMileageKm(event.target.value)} type="number" min="0" step="1" /></label>
      <label className="field"><span>Cor</span><input value={color} onChange={(event) => setColor(event.target.value)} /></label>
      <label className="field"><span><input checked={electric} onChange={(event) => setElectric(event.target.checked)} type="checkbox" /> Veículo elétrico</span></label>
      {selected && <label className="field"><span>Status</span><select value={status} onChange={(event) => setStatus(event.target.value)}><option value="DRAFT">Rascunho</option><option value="ACTIVE">Publicado</option><option value="SOLD">Vendido</option><option value="ARCHIVED">Arquivado</option></select></label>}
      <div className="field-wide"><button className="btn" type="submit">{selected ? 'Salvar anúncio' : 'Criar anúncio'}</button>{message && <span className="text-dim"> {message}</span>}</div>
    </form>
  </section>;
}
