import { useEffect, useRef, useState } from 'react';
import { api } from '../api';

export interface RideAddress {
  address: string;
  lat: number | null;
  lng: number | null;
}

interface AddressPrediction {
  place_id: string;
  description: string;
  structured_formatting?: { main_text?: string; secondary_text?: string };
  meta?: { lat?: number | null; lng?: number | null; sessionToken?: string };
}

interface AddressAutocompleteProps {
  id: string;
  label: string;
  value: string;
  onChange: (value: string) => void;
  onSelect: (address: RideAddress) => void;
}

export default function AddressAutocomplete({
  id,
  label,
  value,
  onChange,
  onSelect,
}: AddressAutocompleteProps) {
  const [predictions, setPredictions] = useState<AddressPrediction[]>([]);
  const [loading, setLoading] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [sessionToken, setSessionToken] = useState('');
  const requestSequence = useRef(0);
  const selectedAddress = useRef('');

  useEffect(() => {
    const query = value.trim();
    if (query && query === selectedAddress.current) {
      setPredictions([]);
      setLoading(false);
      return;
    }
    if (query.length < 3) {
      setPredictions([]);
      setLoading(false);
      return;
    }

    const sequence = ++requestSequence.current;
    const timer = window.setTimeout(async () => {
      setLoading(true);
      setError(null);
      try {
        const params = new URLSearchParams({
          input: query,
          lat: '-5.5266',
          lng: '-47.4777',
          radius: '50000',
          ...(sessionToken ? { sessionToken } : {}),
        });
        const result = await api.get<{ predictions?: AddressPrediction[] }>(
          `/geo/places/autocomplete?${params}`,
        );
        if (sequence === requestSequence.current) {
          setPredictions(result.predictions ?? []);
        }
      } catch (requestError) {
        if (sequence === requestSequence.current) {
          setPredictions([]);
          setError(requestError instanceof Error ? requestError.message : 'Falha na busca de endereços');
        }
      } finally {
        if (sequence === requestSequence.current) setLoading(false);
      }
    }, 300);

    return () => window.clearTimeout(timer);
  }, [sessionToken, value]);

  const beginSearch = () => {
    if (!sessionToken) setSessionToken(crypto.randomUUID());
  };

  const selectPrediction = async (prediction: AddressPrediction) => {
    requestSequence.current += 1;
    setPredictions([]);
    setLoading(true);
    setError(null);
    try {
      const lat = prediction.meta?.lat;
      const lng = prediction.meta?.lng;
      if (typeof lat === 'number' && typeof lng === 'number') {
        selectedAddress.current = prediction.description;
        onSelect({ address: prediction.description, lat, lng });
      } else {
        const params = new URLSearchParams({ placeId: prediction.place_id });
        const token = prediction.meta?.sessionToken || sessionToken;
        if (token) params.set('sessionToken', token);
        const details = await api.get<{ address: string; lat: number; lng: number }>(
          `/geo/places/details?${params}`,
        );
        selectedAddress.current = details.address || prediction.description;
        onSelect({
          address: selectedAddress.current,
          lat: details.lat,
          lng: details.lng,
        });
      }
      setSessionToken('');
    } catch (selectionError) {
      setError(selectionError instanceof Error ? selectionError.message : 'Não foi possível localizar esse endereço');
    } finally {
      setLoading(false);
    }
  };

  return (
    <div className="form-group address-autocomplete">
      <label htmlFor={id}>{label}</label>
      <input
        id={id}
        type="text"
        className="form-input"
        placeholder={`Buscar ${label.toLowerCase()}`}
        value={value}
        autoComplete="off"
        onFocus={beginSearch}
        onChange={(event) => {
          selectedAddress.current = '';
          onChange(event.target.value);
        }}
        aria-autocomplete="list"
        aria-expanded={predictions.length > 0}
        aria-controls={`${id}-suggestions`}
      />
      {loading && <span className="address-search-state">Buscando endereço...</span>}
      {error && <span className="address-search-error" role="alert">{error}</span>}
      {predictions.length > 0 && (
        <ul className="address-suggestions" id={`${id}-suggestions`} role="listbox">
          {predictions.map((prediction) => (
            <li key={prediction.place_id} role="presentation">
              <button
                type="button"
                role="option"
                className="address-suggestion"
                onClick={() => void selectPrediction(prediction)}
              >
                <strong>{prediction.structured_formatting?.main_text || prediction.description}</strong>
                {prediction.structured_formatting?.secondary_text && (
                  <span>{prediction.structured_formatting.secondary_text}</span>
                )}
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}