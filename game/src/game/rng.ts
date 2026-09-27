// 确定性哈希：同一个坐标、同一个种子，永远给出同一面墙。
// 后室不是随机的，它只是不被记住。

export function hash3(seed: number, a: number, b: number, c: number): number {
  let h = seed | 0;
  h = Math.imul(h ^ (a | 0), 0x27d4eb2d);
  h ^= h >>> 15;
  h = Math.imul(h ^ (b | 0), 0x165667b1);
  h ^= h >>> 13;
  h = Math.imul(h ^ (c | 0), 0x9e3779b1);
  h ^= h >>> 16;
  return (h >>> 0) / 4294967296;
}

export function hash2(seed: number, a: number, b: number): number {
  return hash3(seed, a, b, 0);
}

export function mulberry32(seed: number) {
  let t = seed >>> 0;
  return function () {
    t += 0x6d2b79f5;
    let r = t;
    r = Math.imul(r ^ (r >>> 15), r | 1);
    r ^= r + Math.imul(r ^ (r >>> 7), r | 61);
    return ((r ^ (r >>> 14)) >>> 0) / 4294967296;
  };
}

export function smoothNoise2(seed: number, x: number, y: number): number {
  const xi = Math.floor(x);
  const yi = Math.floor(y);
  const xf = x - xi;
  const yf = y - yi;
  const u = xf * xf * (3 - 2 * xf);
  const v = yf * yf * (3 - 2 * yf);
  const a = hash2(seed, xi, yi);
  const b = hash2(seed, xi + 1, yi);
  const c = hash2(seed, xi, yi + 1);
  const d = hash2(seed, xi + 1, yi + 1);
  return a * (1 - u) * (1 - v) + b * u * (1 - v) + c * (1 - u) * v + d * u * v;
}

export function clamp(v: number, lo: number, hi: number) {
  return v < lo ? lo : v > hi ? hi : v;
}

export function lerp(a: number, b: number, t: number) {
  return a + (b - a) * t;
}
