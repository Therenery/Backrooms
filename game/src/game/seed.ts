// 种子的解析与持久化。空 = 每次随机；填了 = 同种子同格局。

export const SEED_KEY = 'backrooms.seed';

export function resolveSeed(value: string): number | undefined {
  const t = value.trim();
  if (t === '') return undefined;
  const n = Number(t);
  if (!Number.isFinite(n)) return undefined;
  return Math.trunc(n) | 0;
}

export function seedHex(seed: number): string {
  return '0x' + (seed >>> 0).toString(16).toUpperCase().padStart(8, '0');
}

export function sanitizeSeedInput(raw: string): string {
  const cleaned = raw.replace(/[^0-9-]/g, '');
  const neg = cleaned.startsWith('-') ? '-' : '';
  return neg + cleaned.replace(/-/g, '').slice(0, 10);
}

export function loadSavedSeed(): string {
  try {
    return localStorage.getItem(SEED_KEY) ?? '';
  } catch {
    return '';
  }
}

export function saveSeed(value: string) {
  try {
    if (value.trim() === '') localStorage.removeItem(SEED_KEY);
    else localStorage.setItem(SEED_KEY, value.trim());
  } catch {
    /* 隐私模式下忽略 */
  }
}

export function randomSeed(): number {
  return Math.floor(Math.random() * 2147483647);
}
