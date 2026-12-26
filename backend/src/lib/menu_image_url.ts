const DEFAULT_PUBLIC_API_BASE_URL =
  'https://uber-backend.carrobomebarato.workers.dev/api/v1';
const MENU_IMAGE_FILE_RE = /^[A-Za-z0-9][A-Za-z0-9_-]*\.(?:jpg|jpeg|png|webp)$/i;

export function menuImageUrl(imageFile: string): string | null {
  if (!MENU_IMAGE_FILE_RE.test(imageFile)) return null;

  const configuredBase =
    process.env.PUBLIC_API_BASE_URL?.trim() || DEFAULT_PUBLIC_API_BASE_URL;
  const base = configuredBase.replace(/\/+$/, '');
  const apiBase = /\/api\/v1$/i.test(base) ? base : `${base}/api/v1`;
  const imageName = imageFile.slice(0, imageFile.lastIndexOf('.'));
  return `${apiBase}/menu-images/${imageName}_medium.webp`;
}
