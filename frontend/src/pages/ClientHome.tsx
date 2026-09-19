import { useState, useEffect, useCallback } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, setToken } from '../api';

export default function ClientHome() {
  const navigate = useNavigate();
  const [user, setUser] = useState<{ name: string; email: string | null; phone: string | null } | null>(null);
  const [loading, setLoading] = useState(true);
  const [origin, setOrigin] = useState({ address: '', lat: -5.5266, lng: -47.4777 });
  const [destination, setDestination] = useState({ address: '', lat: -5.5300, lng: -47.4800 });
  const [category, setCategory] = useState('carro');
  const [priceEstimate, setPriceEstimate] = useState<number | null>(null);
  const [creating, setCreating] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    const loadData = async () => {
      try {
        const userData = await api.get<{ id: string; name: string; email: string | null; phone: string | null }>('/auth/me');
        setUser(userData);
      } catch (err) {
        console.error('[ClientHome] Erro:', err);
      } finally {
        setLoading(false);
      }
    };
    loadData();
  }, []);

  const calculatePrice = useCallback(() => {
    const dx = (destination.lat - origin.lat) * 111000;
    const dy = (destination.lng - origin.lng) * 111000 * Math.cos((origin.lat * Math.PI) / 180);
    const distanceKm = Math.sqrt(dx * dx + dy * dy) / 1000;
    const base = category === 'moto' ? 3.8 : 5.5;
    const perKm = category === 'moto' ? 1.4 : 1.65;
    setPriceEstimate(Math.max(8, base + distanceKm * perKm));
  }, [origin, destination, category]);

  useEffect(() => { calculatePrice(); }, [calculatePrice]);

  const handleCreateRequest = async () => {
    if (!origin.address || !destination.address) { setError('Preencha origem e destino'); return; }
    setCreating(true); setError(null);
    try {
      const response = await api.post<{ id: string }>('/services', {
        title: 'Corrida VeloDireto',
        category,
        originAddress: origin.address,
        originLat: origin.lat,
        originLng: origin.lng,
        destAddress: destination.address,
        destLat: destination.lat,
        destLng: destination.lng,
        suggestedPrice: priceEstimate,
      });
      navigate(`/client/ride/${response.id}`);
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Erro ao criar pedido');
    } finally {
      setCreating(false);
    }
  };

  if (loading) return <div className="page-wrapper"><div className="loading">Carregando...</div></div>;

  return (
    <div className="page-wrapper">
      <header className="page-header">
        <div>
          <h1>Bem-vindo, {user?.name || 'Passageiro'}</h1>
          <p className="text-dim">Solicite sua corrida abaixo</p>
        </div>
        <div className="header-actions">
          <span className="user-badge">{user?.email || user?.phone || 'Sem contato'}</span>
          <button className="btn btn-secondary" onClick={() => { setToken(null); navigate('/login'); }}>Sair</button>
        </div>
      </header>
      <div className="client-home-grid">
        <div className="map-container">
          <div className="map-placeholder">
            <div className="map-overlay">
              <div className="map-markers">
                <div className="marker origin-marker">
                  <div className="marker-pin"></div>
                  <div className="marker-label"><strong>Origem</strong><span className="text-xs text-dim">{origin.address || 'Sem endereço'}</span></div>
                </div>
                <div className="marker dest-marker">
                  <div className="marker-pin"></div>
                  <div className="marker-label"><strong>Destino</strong><span className="text-xs text-dim">{destination.address || 'Sem endereço'}</span></div>
                </div>
              </div>
              <div className="route-line"></div>
              <div className="map-center-label"><span>📍</span><span className="text-xs text-dim">Mapa Interativo</span></div>
            </div>
          </div>
        </div>
        <div className="request-panel">
          <h2 className="section-title">Nova Corrida</h2>
          <div className="form-group">
            <label>Origem</label>
            <input type="text" className="form-input" placeholder="Endereço de origem" value={origin.address} onChange={(e) => setOrigin({ ...origin, address: e.target.value })} />
          </div>
          <div className="form-group">
            <label>Destino</label>
            <input type="text" className="form-input" placeholder="Endereço de destino" value={destination.address} onChange={(e) => setDestination({ ...destination, address: e.target.value })} />
          </div>
          <div className="form-group">
            <label>Tipo de veículo</label>
            <div className="radio-group">
              <label className="radio-option"><input type="radio" name="vehicle" value="carro" checked={category === 'carro'} onChange={(e) => setCategory(e.target.value)} /><span className="radio-content"><span className="radio-icon">🚗</span><span className="radio-label">Carro</span></span></label>
              <label className="radio-option"><input type="radio" name="vehicle" value="moto" checked={category === 'moto'} onChange={(e) => setCategory(e.target.value)} /><span className="radio-content"><span className="radio-icon">🏍️</span><span className="radio-label">Moto</span></span></label>
            </div>
          </div>
          {priceEstimate !== null && (
            <div className="price-estimate">
              <span className="price-label">Estimativa</span>
              <span className="price-value">R$ {priceEstimate.toFixed(2)}</span>
              <span className="price-note text-xs text-dim">* Preço pode variar</span>
            </div>
          )}
          {error && <div className="error-msg">{error}</div>}
          <button className="btn btn-primary btn-full" disabled={creating || !origin.address || !destination.address} onClick={handleCreateRequest}>
            {creating ? 'Criando...' : 'Solicitar Corrida'}
          </button>
        </div>
      </div>
    </div>
  );
}
