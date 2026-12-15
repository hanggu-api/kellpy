import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useNavigate } from 'react-router-dom';
import {
  api,
  setToken,
  uploadAdminAppAsset,
  type AdminAppAsset,
  type AdminAppAssetsResponse,
} from '../api';

const ACCEPTED_IMAGE_TYPES = [
  '.avif',
  '.gif',
  '.jpeg',
  '.jpg',
  '.png',
  '.svg',
  '.webp',
].join(',');
const CONTENT_TYPE_BY_EXTENSION: Record<string, string> = {
  '.avif': 'image/avif',
  '.gif': 'image/gif',
  '.jpeg': 'image/jpeg',
  '.jpg': 'image/jpeg',
  '.png': 'image/png',
  '.svg': 'image/svg+xml',
  '.webp': 'image/webp',
};

function formatBytes(bytes: number): string {
  if (bytes < 1024) return `${bytes} bytes`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
}

function previewUrl(asset: AdminAppAsset): string {
  const url = new URL(asset.url, window.location.origin);
  url.searchParams.set('v', asset.updatedAt);
  return url.toString();
}

export default function AppAssets() {
  const navigate = useNavigate();
  const fileInput = useRef<HTMLInputElement>(null);
  const [assets, setAssets] = useState<AdminAppAsset[]>([]);
  const [search, setSearch] = useState('');
  const [targetKey, setTargetKey] = useState<string | null>(null);
  const [loading, setLoading] = useState(true);
  const [busyKey, setBusyKey] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const loadAssets = useCallback(async () => {
    setLoading(true);
    setError(null);
    try {
      const response = await api.get<AdminAppAssetsResponse>('/admin/app-assets');
      setAssets(response.assets);
    } catch (cause) {
      if (cause instanceof Error && 'status' in cause && cause.status === 401) {
        setToken(null);
        navigate('/login', { replace: true });
        return;
      }
      setError(cause instanceof Error ? cause.message : 'Erro ao carregar imagens.');
    } finally {
      setLoading(false);
    }
  }, [navigate]);

  useEffect(() => {
    void loadAssets();
  }, [loadAssets]);

  const filteredAssets = useMemo(() => {
    const query = search.trim().toLocaleLowerCase('pt-BR');
    return assets.filter((asset) => asset.key.toLocaleLowerCase('pt-BR').includes(query));
  }, [assets, search]);

  function chooseReplacement(key: string) {
    setTargetKey(key);
    fileInput.current?.click();
  }

  async function replaceAsset(file: File | undefined) {
    if (!file || !targetKey) return;
    const key = targetKey;
    const extension = key.slice(key.lastIndexOf('.')).toLowerCase();
    if (file.type !== CONTENT_TYPE_BY_EXTENSION[extension]) {
      setError(`Escolha um arquivo ${extension} para substituir esta imagem.`);
      setTargetKey(null);
      if (fileInput.current) fileInput.current.value = '';
      return;
    }
    if (file.size > 10 * 1024 * 1024) {
      setError('O arquivo deve ter no máximo 10 MB.');
      setTargetKey(null);
      if (fileInput.current) fileInput.current.value = '';
      return;
    }
    setBusyKey(key);
    setError(null);
    setNotice(null);
    try {
      await uploadAdminAppAsset(key, file);
      setNotice(`Imagem atualizada: ${key}`);
      await loadAssets();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Erro ao atualizar imagem.');
    } finally {
      setBusyKey(null);
      setTargetKey(null);
      if (fileInput.current) fileInput.current.value = '';
    }
  }

  async function removeAsset(asset: AdminAppAsset) {
    if (!window.confirm(
      `Remover ${asset.key} do R2? O app usará a cópia local quando disponível.`,
    )) {
      return;
    }
    setBusyKey(asset.key);
    setError(null);
    setNotice(null);
    try {
      await api.delete(`/admin/app-assets/${encodeURIComponent(asset.key)}`);
      setNotice(`Imagem removida: ${asset.key}`);
      await loadAssets();
    } catch (cause) {
      setError(cause instanceof Error ? cause.message : 'Erro ao remover imagem.');
    } finally {
      setBusyKey(null);
    }
  }

  return (
    <section className="mx-auto max-w-5xl">
      <h1 className="mb-1 text-2xl font-bold text-gray-900 dark:text-white">Imagens do app</h1>
      <p className="mb-4 text-sm text-gray-500 dark:text-slate-400">
        Atualize as imagens compartilhadas pelo app. As cópias locais continuam disponíveis como fallback.
      </p>

      <div className="mb-4 flex flex-wrap items-center gap-3">
        <label className="flex-1">
          <span className="mb-1 block text-sm font-medium text-gray-700 dark:text-slate-300">Buscar imagem</span>
          <input
            className="w-full rounded-lg border border-gray-300 bg-white px-3 py-2 text-sm shadow-sm focus:border-blue-500 focus:outline-none focus:ring-1 focus:ring-blue-500 dark:border-slate-600 dark:bg-slate-700 dark:text-white"
            type="search"
            value={search}
            onChange={(event) => setSearch(event.target.value)}
            placeholder="Digite o nome ou caminho"
          />
        </label>
        <span className="text-sm text-gray-500 dark:text-slate-400">
          {filteredAssets.length} {filteredAssets.length === 1 ? 'imagem' : 'imagens'}
        </span>
        <button
          className="rounded-lg border border-gray-300 bg-white px-4 py-2 text-sm font-medium text-gray-700 shadow-sm transition-colors hover:bg-gray-50 dark:border-slate-600 dark:bg-slate-800 dark:text-slate-200"
          disabled={loading}
          onClick={() => void loadAssets()}
        >
          {loading ? 'Carregando...' : 'Atualizar lista'}
        </button>
      </div>

      <input
        ref={fileInput}
        type="file"
        accept={ACCEPTED_IMAGE_TYPES}
        hidden
        onChange={(event) => void replaceAsset(event.currentTarget.files?.[0])}
      />

      {error && <p className="mb-2 rounded-lg bg-red-50 p-3 text-sm text-red-600 dark:bg-red-900/20 dark:text-red-400" role="alert">{error}</p>}
      {notice && <p className="mb-2 rounded-lg bg-emerald-50 p-3 text-sm text-emerald-700 dark:bg-emerald-900/20 dark:text-emerald-400" role="status">{notice}</p>}
      {loading && <p className="text-sm text-gray-500" role="status">Carregando imagens...</p>}
      {!loading && !error && filteredAssets.length === 0 && (
        <p className="text-sm text-gray-500 dark:text-slate-400">
          {assets.length === 0
            ? 'Nenhuma imagem remota cadastrada.'
            : 'Nenhuma imagem corresponde à busca.'}
        </p>
      )}

      <div className="grid grid-cols-1 gap-4 sm:grid-cols-2 lg:grid-cols-3">
        {filteredAssets.map((asset) => (
          <article key={asset.key} className="overflow-hidden rounded-xl border border-gray-200 bg-white shadow-sm dark:border-slate-700 dark:bg-slate-800">
            <div className="aspect-video bg-gray-100 dark:bg-slate-700">
              <img src={previewUrl(asset)} alt={`Prévia de ${asset.key}`} loading="lazy" className="h-full w-full object-cover" />
            </div>
            <div className="p-3">
              <code className="block truncate text-xs text-gray-700 dark:text-slate-300" title={asset.key}>{asset.key}</code>
              <span className="text-xs text-gray-500 dark:text-slate-400">{asset.contentType} · {formatBytes(asset.sizeBytes)}</span>
              <time className="block text-xs text-gray-400 dark:text-slate-500" dateTime={asset.updatedAt}>
                Atualizada {new Date(asset.updatedAt).toLocaleDateString('pt-BR')}
              </time>
            </div>
            <div className="flex gap-2 border-t border-gray-100 p-3 dark:border-slate-700">
              <button
                className="flex-1 rounded-lg border border-gray-300 bg-white px-3 py-1.5 text-xs font-medium text-gray-700 transition-colors hover:bg-gray-50 dark:border-slate-600 dark:bg-slate-800 dark:text-slate-200"
                disabled={busyKey !== null}
                onClick={() => chooseReplacement(asset.key)}
              >
                {busyKey === asset.key ? 'Salvando...' : 'Substituir'}
              </button>
              <button
                className="flex-1 rounded-lg bg-red-600 px-3 py-1.5 text-xs font-medium text-white transition-colors hover:bg-red-700"
                disabled={busyKey !== null}
                onClick={() => void removeAsset(asset)}
              >
                Remover
              </button>
            </div>
          </article>
        ))}
      </div>
    </section>
  );
}
