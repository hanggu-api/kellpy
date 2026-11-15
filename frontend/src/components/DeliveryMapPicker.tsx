import { useEffect, useRef, useState } from 'react';
import * as L from 'leaflet';
import 'leaflet/dist/leaflet.css';
import './DeliveryMapPicker.css';

export type DeliveryCoordinate = { lat: number; lng: number };

interface DeliveryMapPickerProps {
  initialPosition: DeliveryCoordinate | null;
  onSelect: (position: DeliveryCoordinate) => void;
  onClose: () => void;
}

const defaultPosition = { lat: -5.5266, lng: -47.4777 };

export default function DeliveryMapPicker({
  initialPosition,
  onSelect,
  onClose,
}: DeliveryMapPickerProps) {
  const mapElement = useRef<HTMLDivElement>(null);
  const dialogElement = useRef<HTMLElement>(null);
  const closeHandler = useRef(onClose);
  const [selectedPosition, setSelectedPosition] =
    useState<DeliveryCoordinate | null>(initialPosition);

  useEffect(() => {
    closeHandler.current = onClose;
  }, [onClose]);

  useEffect(() => {
    const dialog = dialogElement.current;
    if (!dialog) return;
    dialog.focus();

    function handleKeyDown(event: KeyboardEvent) {
      if (event.key === 'Escape') {
        event.preventDefault();
        closeHandler.current();
        return;
      }
      if (event.key !== 'Tab') return;

      const focusable = dialog?.querySelectorAll<HTMLElement>(
        'button:not(:disabled)',
      );
      if (!focusable?.length) return;
      const first = focusable[0];
      const last = focusable[focusable.length - 1];
      if (event.shiftKey && document.activeElement === first) {
        event.preventDefault();
        last.focus();
      } else if (!event.shiftKey && document.activeElement === last) {
        event.preventDefault();
        first.focus();
      }
    }

    document.addEventListener('keydown', handleKeyDown);
    return () => document.removeEventListener('keydown', handleKeyDown);
  }, []);

  useEffect(() => {
    if (!mapElement.current) return;

    const center = initialPosition ?? defaultPosition;
    const map = L.map(mapElement.current, {
      center: [center.lat, center.lng],
      zoom: 16,
      zoomControl: true,
    });
    L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', {
      attribution: '&copy; OpenStreetMap contributors',
      maxZoom: 19,
    }).addTo(map);

    let marker: L.CircleMarker | null = null;
    if (initialPosition) {
      marker = L.circleMarker([center.lat, center.lng], {
        radius: 10,
        color: '#fff',
        weight: 3,
        fillColor: '#171717',
        fillOpacity: 1,
      }).addTo(map);
    }

    map.on('click', (event: L.LeafletMouseEvent) => {
      const position = { lat: event.latlng.lat, lng: event.latlng.lng };
      setSelectedPosition(position);
      if (marker) marker.setLatLng(event.latlng);
      else {
        marker = L.circleMarker(event.latlng, {
          radius: 10,
          color: '#fff',
          weight: 3,
          fillColor: '#171717',
          fillOpacity: 1,
        }).addTo(map);
      }
    });
    const resizeFrame = window.requestAnimationFrame(() => map.invalidateSize());

    return () => {
      window.cancelAnimationFrame(resizeFrame);
      map.remove();
    };
  }, [initialPosition?.lat, initialPosition?.lng]);

  return (
    <div className="delivery-map-backdrop">
      <section
        ref={dialogElement}
        tabIndex={-1}
        className="delivery-map-dialog"
        role="dialog"
        aria-modal="true"
        aria-labelledby="delivery-map-title"
      >
        <header className="delivery-map-header">
          <div>
            <h2 id="delivery-map-title">Local de entrega</h2>
            <p>Toque no mapa para marcar o destino.</p>
          </div>
          <button type="button" className="delivery-map-close" onClick={onClose} aria-label="Fechar mapa">
            ×
          </button>
        </header>
        <div ref={mapElement} className="delivery-map-canvas" aria-label="Mapa para selecionar o endereço" />
        <footer className="delivery-map-footer">
          <span>
            {selectedPosition
              ? `${selectedPosition.lat.toFixed(5)}, ${selectedPosition.lng.toFixed(5)}`
              : 'Marque um ponto no mapa'}
          </span>
          <button
            type="button"
            className="delivery-map-confirm"
            disabled={!selectedPosition}
            onClick={() => {
              if (selectedPosition) onSelect(selectedPosition);
            }}
          >
            Usar este local
          </button>
        </footer>
      </section>
    </div>
  );
}
