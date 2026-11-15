import { useEffect, useState } from 'react';
import { api } from '../api';

type Audience = 'CLIENT' | 'PROVIDER';

type AppAppearance = {
  audience: Audience;
  version: number;
  updatedAt: string | null;
  primary: string;
  background: string;
  surface: string;
  text: string;
  muted: string;
  border: string;
  buttonRadius: number;
  cardRadius: number;
  inputRadius: number;
  buttonHeight: number;
};

type AppearanceColorKey = 'primary' | 'background' | 'surface' | 'text' | 'muted' | 'border';
type AppearanceNumberKey = 'buttonRadius' | 'cardRadius' | 'inputRadius' | 'buttonHeight';

const COLOR_FIELDS: Array<{ key: AppearanceColorKey; label: string }> = [
  { key: 'primary', label: 'Cor principal' },
  { key: 'background', label: 'Fundo das telas' },
  { key: 'surface', label: 'Cards e campos' },
  { key: 'text', label: 'Texto principal' },
  { key: 'muted', label: 'Texto secundário' },
  { key: 'border', label: 'Bordas' },
];

const NUMBER_FIELDS: Array<{
  key: AppearanceNumberKey;
  label: string;
  min: number;
  max: number;
  unit: string;
}> = [
  { key: 'buttonRadius', label: 'Arredondamento dos botões', min: 0, max: 32, unit: 'px' },
  { key: 'cardRadius', label: 'Arredondamento dos cards', min: 0, max: 40, unit: 'px' },
  { key: 'inputRadius', label: 'Arredondamento dos campos', min: 0, max: 32, unit: 'px' },
  { key: 'buttonHeight', label: 'Altura dos botões', min: 40, max: 80, unit: 'px' },
];

function readableTextColor(hex: string): string {
  const channels = [1, 3, 5].map((offset) => {
    const channel = Number.parseInt(hex.slice(offset, offset + 2), 16) / 255;
    return channel <= 0.03928 ? channel / 12.92 : ((channel + 0.055) / 1.055) ** 2.4;
  });
  const luminance = channels[0] * 0.2126 + channels[1] * 0.7152 + channels[2] * 0.0722;
  return luminance > 0.55 ? '#000000' : '#FFFFFF';
}

export default function AppAppearanceEditor({ audience }: { audience: Audience }) {
  const [appearance, setAppearance] = useState<AppAppearance | null>(null);
  const [loading, setLoading] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [saved, setSaved] = useState<string | null>(null);

  useEffect(() => {
    let active = true;
    setLoading(true);
    setError(null);
    setSaved(null);
    api.get<AppAppearance>(`/layout/appearance?audience=${audience}`)
      .then((config) => {
        if (active) setAppearance(config);
      })
      .catch((cause: unknown) => {
        if (active) setError(cause instanceof Error ? cause.message : 'Erro ao carregar aparência');
      })
      .finally(() => {
        if (active) setLoading(false);
      });
    return () => { active = false; };
  }, [audience]);

  function patchColor(key: AppearanceColorKey, value: string) {
    setAppearance((current) => current ? { ...current, [key]: value } : current);
    setSaved(null);
  }

  function patchNumber(key: AppearanceNumberKey, value: number) {
    setAppearance((current) => current ? { ...current, [key]: value } : current);
    setSaved(null);
  }

  async function save() {
    if (!appearance) return;
    setSaving(true);
    setError(null);
    setSaved(null);
    try {
      const updated = await api.put<AppAppearance>('/layout/appearance', appearance);
      setAppearance(updated);
      setSaved(`Publicado · versão ${updated.version}. O app atualiza em até 60 segundos.`);
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Erro ao publicar aparência');
    } finally {
      setSaving(false);
    }
  }

  return (
    <section className="appearance-editor">
      <div className="appearance-heading">
        <div>
          <h2>Aparência geral · {audience === 'CLIENT' ? 'Passageiro' : 'Motorista'}</h2>
          <p>As mudanças são publicadas ao salvar e aplicadas quando o app atualiza o tema.</p>
        </div>
        {appearance && <span className="layout-source db">Versão {appearance.version}</span>}
      </div>

      {error && <div className="error-msg">{error}</div>}
      {saved && <div className="success-msg">{saved}</div>}
      {loading && <div className="loading">Carregando aparência…</div>}
      {!loading && appearance && (
        <>
          <div className="appearance-fields">
            {COLOR_FIELDS.map(({ key, label }) => (
              <label className="field" key={key}>
                <span>{label}</span>
                <div className="appearance-color-field">
                  <input
                    type="color"
                    value={String(appearance[key])}
                    onChange={(event) => patchColor(key, event.target.value)}
                    aria-label={label}
                  />
                  <code>{String(appearance[key]).toUpperCase()}</code>
                </div>
              </label>
            ))}
            {NUMBER_FIELDS.map(({ key, label, min, max, unit }) => (
              <label className="field" key={key}>
                <span>{label}</span>
                <div className="appearance-number-field">
                  <input
                    type="number"
                    min={min}
                    max={max}
                    value={appearance[key]}
                    onChange={(event) => {
                      const value = Number(event.target.value);
                      if (Number.isFinite(value)) patchNumber(key, value);
                    }}
                  />
                  <span>{unit}</span>
                </div>
              </label>
            ))}
          </div>

          <div className="appearance-preview">
            <span className="field-label">Prévia</span>
            <div
              className="appearance-preview-card"
              style={{
                background: appearance.background,
                borderColor: appearance.border,
                borderRadius: `${appearance.cardRadius}px`,
                color: appearance.text,
              }}
            >
              <b>Kelpy</b>
              <span style={{ color: appearance.muted }}>Aparência do aplicativo</span>
              <button
                type="button"
                style={{
                  background: appearance.primary,
                  borderRadius: `${appearance.buttonRadius}px`,
                  color: readableTextColor(appearance.primary),
                  height: `${appearance.buttonHeight}px`,
                }}
              >
                Continuar
              </button>
            </div>
          </div>

          <div className="save-bar">
            <button type="button" className="primary" onClick={save} disabled={saving}>
              {saving ? 'Publicando…' : 'Salvar e aplicar'}
            </button>
            <span className="save-hint">O passageiro e o motorista têm configurações independentes.</span>
          </div>
        </>
      )}
    </section>
  );
}
