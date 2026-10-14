import { useState, useEffect, useRef } from 'react';
import { useNavigate } from 'react-router-dom';
import { api, logout } from '../api';
import AddressAutocomplete, { type RideAddress } from '../components/AddressAutocomplete';

export default function ClientHome() {
  const navigate = useNavigate();
  const [user, setUser] = useState<{ name: string; email: string | null; phone: string | null } | null>(null);
  const [loading, setLoading] = useState(true);
  const [origin, setOrigin] = useState<RideAddress>({ address: '', lat: null, lng: null });
  const [destination, setDestination] = useState<RideAddress>({ address: '', lat: null, lng: null });
  const [category, setCategory] = useState('carro');
  const [creating, setCreating] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const rideRequestAttempt = useRef<{ fingerprint: string; key: string } | null>(null);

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

  const handleCreateRequest = async () => {
    if (!origin.address || origin.lat == null || origin.lng == null ||
        !destination.address || destination.lat == null || destination.lng == null) {
      setError('Selecione origem e destino nas sugestões de endereço');
      return;
    }
    setCreating(true); setError(null);
    try {
      const payload = {
        title: 'Corrida Flowai',
        category,
        originAddress: origin.address,
        originLat: origin.lat,
        originLng: origin.lng,
        destAddress: destination.address,
        destLat: destination.lat,
        destLng: destination.lng,
        paymentMethod: 'CARD',
      };
      const fingerprint = JSON.stringify(payload);
      if (rideRequestAttempt.current?.fingerprint !== fingerprint) {
        rideRequestAttempt.current = { fingerprint, key: crypto.randomUUID() };
      }
      const response = await api.post<{ id: string }>('/services', payload, {
        'Idempotency-Key': rideRequestAttempt.current.key,
      });
      rideRequestAttempt.current = null;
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
          <button className="btn btn-secondary" onClick={() => void logout().then(() => navigate('/login'))}>Sair</button>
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
          <AddressAutocomplete
            id="ride-origin"
            label="Origem"
            value={origin.address}
            onChange={(address) => setOrigin({ address, lat: null, lng: null })}
            onSelect={(address) => {
              setOrigin(address);
            }}
          />
          <AddressAutocomplete
            id="ride-destination"
            label="Destino"
            value={destination.address}
            onChange={(address) => setDestination({ address, lat: null, lng: null })}
            onSelect={(address) => {
              setDestination(address);
            }}
          />
          <div className="form-group">
            <label>Tipo de veículo</label>
            <div className="radio-group">
              <label className="radio-option"><input type="radio" name="vehicle" value="carro" checked={category === 'carro'} onChange={(e) => setCategory(e.target.value)} /><span className="radio-content"><span className="radio-icon">🚗</span><span className="radio-label">Carro</span></span></label>
              <label className="radio-option"><input type="radio" name="vehicle" value="moto" checked={category === 'moto'} onChange={(e) => setCategory(e.target.value)} /><span className="radio-content"><span className="radio-icon">🏍️</span><span className="radio-label">Moto</span></span></label>
            </div>
          </div>
          <div className="payment-notice">
            <strong>Cartão na maquininha do motorista</strong>
            <p>O cartão é cobrado presencialmente pelo motorista. Cartão salvo e cobrança automática após a corrida ainda não estão disponíveis aqui.</p>
          </div>
          {error && <div className="error-msg">{error}</div>}
          <button className="btn btn-primary btn-full" disabled={creating || origin.lat == null || destination.lat == null} onClick={handleCreateRequest}>
            {creating ? 'Preparando...' : 'Solicitar Corrida'}
          </button>
        </div>
      </div>
    </div>
  );
}
