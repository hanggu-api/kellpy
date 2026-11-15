import { useState, useEffect } from 'react';
import { useParams, useNavigate } from 'react-router-dom';
import { api } from '../api';

export interface PublicPlaceSocial {
  instagram: string | null;
  facebook: string | null;
  whatsapp: string | null;
  email: string | null;
  orderUrl: string | null;
}

export interface PublicPlaceProfile {
  placeId: string;
  name: string;
  address: string;
  lat: number | null;
  lng: number | null;
  rating: number | null;
  userRatingsTotal: number | null;
  category: string | null;
  editorial: string | null;
  phone: string | null;
  website: string | null;
  openNow: boolean | null;
  openingHours: string[];
  priceLevel: number | null;
  businessStatus: string | null;
  mapsUri: string | null;
  directionsUrl: string;
  streetViewUrl: string | null;
  profileImageUrl: string | null;
  photos: { uri: string }[];
  types: string[];
  social: PublicPlaceSocial;
  cached: boolean;
  source: string;
}

export default function PublicPlace() {
  const { slug } = useParams<{ slug: string }>();
  const navigate = useNavigate();
  const [profile, setProfile] = useState<PublicPlaceProfile | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    if (!slug) {
      setLoading(false);
      setError('Estabelecimento não informado.');
      return;
    }
    let active = true;
    async function load() {
      try {
        const data = await api.get<PublicPlaceProfile>(
          `/geo/places/public-links/${encodeURIComponent(slug ?? '')}/profile`
        );
        if (!active) return;
        setProfile(data);
      } catch (err: any) {
        if (!active) return;
        if (err?.status === 404) {
          setError('Esta página de loja não existe.');
        } else {
          setError('Não foi possível carregar esta loja.');
        }
      } finally {
        if (active) setLoading(false);
      }
    }
    void load();
    return () => { active = false; };
  }, [slug]);

  const whatsappRaw = profile?.social?.whatsapp ?? null;
  const whatsappUrl = whatsappRaw
    ? `https://wa.me/${String(whatsappRaw).replace(/\D/g, '')}`
    : null;

  const coverUrl =
    profile?.streetViewUrl ??
    profile?.photos?.[0]?.uri ??
    profile?.profileImageUrl ??
    null;

  const orderUrl = profile?.social?.orderUrl ?? profile?.website ?? null;

  const shareUrl = typeof window !== 'undefined' ? window.location.href : '';

  const handleRequestRide = () => {
    if (!profile?.lat || profile.lng == null) return;
    const route =
      `/client/home?rideLat=${profile.lat}&rideLng=${profile.lng}&rideName=${encodeURIComponent(
        profile.name ?? ''
      )}&rideAddress=${encodeURIComponent(profile.address ?? '')}`;
    const token = localStorage.getItem('vd_token');
    if (!token) {
      try {
        localStorage.setItem('vd_ride_recovery', JSON.stringify({ path: route }));
      } catch {
        /* ignore */
      }
      navigate('/login', { replace: true });
      return;
    }
    navigate(route, { replace: true });
  };

  if (loading) {
    return (
      <div
        style={{
          display: 'flex',
          justifyContent: 'center',
          alignItems: 'center',
          height: '60vh',
          fontFamily: 'system-ui, sans-serif',
          color: '#666',
        }}
      >
        Carregando loja…
      </div>
    );
  }

  if (error || !profile) {
    return (
      <div
        style={{
          padding: 40,
          fontFamily: 'system-ui, sans-serif',
          textAlign: 'center',
          color: '#333',
        }}
      >
        <div style={{ fontSize: 56, marginBottom: 12 }}>{'🏪'}</div>
        <h2 style={{ margin: '0 0 8 0', fontSize: 20, fontWeight: 600 }}>
          {error || 'Esta página de loja não existe.'}
        </h2>
        {error === 'Esta página de loja não existe.' && (
          <p style={{ margin: 0, color: '#666' }}>
            O endereço solicitado não corresponde a uma loja cadastrada.
          </p>
        )}
        <button
          onClick={() => navigate('/', { replace: true })}
          style={{
            marginTop: 18,
            padding: '10px 22px',
            background: '#1a1a1a',
            color: '#fff',
            border: 'none',
            borderRadius: 10,
            cursor: 'pointer',
            fontSize: 14,
            fontWeight: 600,
          }}
        >
          Ir para o início
        </button>
      </div>
    );
  }

  const isOpen = profile.openNow ?? null;
  const hoursText = profile.openingHours?.length
    ? profile.openingHours.join(' • ')
    : '';
  const ratingText = profile.rating != null ? profile.rating.toFixed(1) : null;

  return (
    <div style={{ fontFamily: 'system-ui, sans-serif', color: '#1a1a1a' }}>
      <header style={{ padding: 16, position: 'relative' }}>
        {coverUrl && (
          <img
            src={coverUrl}
            alt={profile.name}
            style={{
              width: '100%',
              height: 300,
              objectFit: 'cover',
              borderRadius: 12,
              background: '#eaeaea',
              display: 'block',
            }}
          />
        )}
        <div
          style={{
            position: 'absolute',
            top: 16,
            left: 16,
            right: 16,
            display: 'flex',
            justifyContent: 'space-between',
            alignItems: 'center',
            gap: 8,
          }}
        >
          {ratingText && (
            <span
              style={{
                background: 'rgba(0,0,0,0.6)',
                color: '#fff',
                padding: '4px 10px',
                borderRadius: 20,
                fontSize: 13,
                fontWeight: 600,
              }}
            >
              {ratingText}
              {profile.userRatingsTotal != null ? ` (${profile.userRatingsTotal})` : ''}
            </span>
          )}
          <button
            onClick={() => {
              if (navigator.share) {
                navigator.share({ title: profile.name, url: shareUrl }).catch(() => {});
              } else {
                navigator.clipboard.writeText(shareUrl);
              }
            }}
            style={{
              background: 'rgba(255,255,255,0.9)',
              border: 'none',
              width: 36,
              height: 36,
              borderRadius: '50%',
              cursor: 'pointer',
              display: 'flex',
              alignItems: 'center',
              justifyContent: 'center',
              fontSize: 18,
            }}
            title="Compartilhar"
          >
            {'↗'}
          </button>
        </div>
        <div style={{ padding: 16 }}>
          <h1 style={{ margin: '0 0 8 0', fontSize: 22, fontWeight: 700 }}>
            {profile.name}
          </h1>
          <div
            style={{
              display: 'flex',
              alignItems: 'center',
              gap: 10,
              fontSize: 13,
              color: '#555',
              marginBottom: 6,
              flexWrap: 'wrap',
            }}
          >
            {profile.category && <span>{profile.category}</span>}
            {isOpen != null && (
              <span style={{ color: isOpen ? '#16a34a' : '#dc2626', fontWeight: 600 }}>
                {isOpen ? 'Aberto' : 'Fechado'}
              </span>
            )}
            {hoursText && <span>{hoursText}</span>}
          </div>
          {profile.address && (
            <div style={{ fontSize: 13, color: '#666', marginBottom: 12 }}>
              {profile.address}
            </div>
          )}
          <div style={{ display: 'flex', gap: 10, flexWrap: 'wrap' }}>
            {whatsappUrl && (
              <a
                href={whatsappUrl}
                target="_blank"
                rel="noopener noreferrer"
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: 6,
                  padding: '8px 14px',
                  background: '#128c7e',
                  color: '#fff',
                  borderRadius: 10,
                  textDecoration: 'none',
                  fontSize: 14,
                  fontWeight: 600,
                }}
              >
                {'💬'} WhatsApp
              </a>
            )}
            {orderUrl && (
              <a
                href={orderUrl}
                target="_blank"
                rel="noopener noreferrer"
                style={{
                  display: 'inline-flex',
                  alignItems: 'center',
                  gap: 6,
                  padding: '8px 14px',
                  background: '#f3f4f6',
                  color: '#111827',
                  borderRadius: 10,
                  textDecoration: 'none',
                  fontSize: 14,
                  fontWeight: 600,
                }}
              >
                {profile.social.orderUrl ? '🛒 Pedir online' : '🌐 Website'}
              </a>
            )}
            <button
              onClick={handleRequestRide}
              disabled={!profile.lat || profile.lng == null}
              style={{
                padding: '8px 14px',
                background: '#1a1a1a',
                color: '#fff',
                border: 'none',
                borderRadius: 10,
                cursor: profile.lat && profile.lng != null ? 'pointer' : 'not-allowed',
                fontSize: 14,
                fontWeight: 600,
                opacity: profile.lat && profile.lng != null ? 1 : 0.5,
              }}
            >
              {'🚗'} Chamar carro até aqui
            </button>
          </div>
        </div>
      </header>

      <section style={{ padding: '0 16px 24px 16px' }}>
        <h2 style={{ fontSize: 16, fontWeight: 700, margin: '0 0 10 0', color: '#374151' }}>
          Cardápio
        </h2>
        <div
          style={{
            padding: 16,
            border: '1px solid #e5e7eb',
            borderRadius: 10,
            background: '#fafafa',
            color: '#666',
            fontSize: 14,
          }}
        >
          Cardápio ainda não disponível por aqui.
        </div>
      </section>

      {profile.mapsUri && (
        <section style={{ padding: '0 16px 32px 16px' }}>
          <a
            href={profile.mapsUri}
            target="_blank"
            rel="noopener noreferrer"
            style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: 8,
              padding: '10px 16px',
              background: '#e5e7eb',
              color: '#111827',
              borderRadius: 10,
              textDecoration: 'none',
              fontSize: 14,
              fontWeight: 600,
            }}
          >
            {'🗺️'} Abrir no Google Maps
          </a>
        </section>
      )}
    </div>
  );
}