import * as THREE from 'three';
import type { Surface } from './levels';

function ctx2d(size = 256) {
  const c = document.createElement('canvas');
  c.width = size;
  c.height = size;
  return { c, g: c.getContext('2d')! };
}

function hexStr(color: number) {
  return '#' + color.toString(16).padStart(6, '0');
}

function grain(g: CanvasRenderingContext2D, size: number, amount: number, alpha: number) {
  const img = g.getImageData(0, 0, size, size);
  const d = img.data;
  for (let i = 0; i < d.length; i += 4) {
    const n = (Math.random() - 0.5) * amount;
    d[i] = Math.max(0, Math.min(255, d[i] + n));
    d[i + 1] = Math.max(0, Math.min(255, d[i + 1] + n));
    d[i + 2] = Math.max(0, Math.min(255, d[i + 2] + n));
    d[i + 3] = Math.min(255, d[i + 3] * alpha + 255 * (1 - alpha));
  }
  g.putImageData(img, 0, 0);
}

function blotches(g: CanvasRenderingContext2D, size: number, n: number, color: string, maxR: number, a: number) {
  for (let i = 0; i < n; i++) {
    const x = Math.random() * size;
    const y = Math.random() * size;
    const r = Math.random() * maxR + 4;
    const grad = g.createRadialGradient(x, y, 0, x, y, r);
    grad.addColorStop(0, color);
    grad.addColorStop(1, 'rgba(0,0,0,0)');
    g.globalAlpha = a;
    g.fillStyle = grad;
    g.beginPath();
    g.arc(x, y, r, 0, Math.PI * 2);
    g.fill();
  }
  g.globalAlpha = 1;
}

export function makeSurfaceTexture(kind: Surface, color: number, repeat: number): THREE.CanvasTexture {
  const size = 256;
  const { c, g } = ctx2d(size);
  g.fillStyle = hexStr(color);
  g.fillRect(0, 0, size, size);

  switch (kind) {
    case 'carpet':
      grain(g, size, 46, 1);
      for (let i = 0; i < 900; i++) {
        g.strokeStyle = `rgba(0,0,0,${Math.random() * 0.06})`;
        const x = Math.random() * size;
        const y = Math.random() * size;
        g.beginPath();
        g.moveTo(x, y);
        g.lineTo(x + (Math.random() - 0.5) * 8, y + (Math.random() - 0.5) * 3);
        g.stroke();
      }
      blotches(g, size, 6, 'rgba(70,55,20,0.5)', 40, 0.35);
      break;
    case 'concrete':
      grain(g, size, 26, 1);
      blotches(g, size, 22, 'rgba(0,0,0,0.6)', 55, 0.16);
      blotches(g, size, 10, 'rgba(255,255,255,0.4)', 40, 0.1);
      for (let i = 0; i < 5; i++) {
        g.strokeStyle = 'rgba(0,0,0,0.22)';
        g.lineWidth = Math.random() * 1.4 + 0.3;
        g.beginPath();
        let x = Math.random() * size;
        let y = Math.random() * size;
        g.moveTo(x, y);
        for (let s = 0; s < 8; s++) {
          x += (Math.random() - 0.5) * 40;
          y += (Math.random() - 0.5) * 40;
          g.lineTo(x, y);
        }
        g.stroke();
      }
      break;
    case 'tile': {
      const t = size / 4;
      g.strokeStyle = 'rgba(120,140,145,0.55)';
      g.lineWidth = 2;
      for (let i = 0; i <= 4; i++) {
        g.beginPath();
        g.moveTo(i * t, 0);
        g.lineTo(i * t, size);
        g.stroke();
        g.beginPath();
        g.moveTo(0, i * t);
        g.lineTo(size, i * t);
        g.stroke();
      }
      for (let i = 0; i < 16; i++) {
        g.fillStyle = `rgba(255,255,255,${Math.random() * 0.12})`;
        g.fillRect((i % 4) * t + 1, Math.floor(i / 4) * t + 1, t - 2, t - 2);
      }
      grain(g, size, 12, 1);
      blotches(g, size, 5, 'rgba(90,120,110,0.5)', 26, 0.2);
      break;
    }
    case 'wallpaper':
      grain(g, size, 16, 1);
      for (let x = 0; x < size; x += 8) {
        g.fillStyle = `rgba(0,0,0,${0.03 + Math.random() * 0.02})`;
        g.fillRect(x, 0, 3, size);
      }
      blotches(g, size, 12, 'rgba(60,40,20,0.5)', 45, 0.2);
      break;
    case 'damp':
      grain(g, size, 30, 1);
      blotches(g, size, 26, 'rgba(0,0,0,0.75)', 60, 0.25);
      blotches(g, size, 12, 'rgba(40,70,40,0.6)', 40, 0.25);
      for (let i = 0; i < 30; i++) {
        g.strokeStyle = `rgba(0,0,0,${Math.random() * 0.2})`;
        g.lineWidth = Math.random() * 2;
        const x = Math.random() * size;
        g.beginPath();
        g.moveTo(x, 0);
        g.lineTo(x + (Math.random() - 0.5) * 20, size);
        g.stroke();
      }
      break;
    case 'void':
      grain(g, size, 8, 1);
      break;
    case 'garage': {
      // 一格 = 一个停车位排：左侧黄线是车道边线，两侧短白线是车位分隔
      grain(g, size, 22, 1);
      blotches(g, size, 18, 'rgba(0,0,0,0.7)', 50, 0.2);
      blotches(g, size, 6, 'rgba(20,15,10,0.9)', 30, 0.35); // 油渍
      g.fillStyle = 'rgba(214,180,60,0.55)';
      g.fillRect(2, 0, 5, size);
      g.fillStyle = 'rgba(230,230,225,0.5)';
      for (let k = 0; k <= 2; k++) {
        const y = Math.floor((k * size) / 2);
        g.fillRect(size * 0.38, y - 2, size * 0.62, 4);
      }
      g.fillStyle = 'rgba(230,230,225,0.42)';
      g.fillRect(size * 0.38, 0, 3, size);
      // 磨损
      for (let i = 0; i < 400; i++) {
        g.fillStyle = `rgba(${90 + Math.random() * 30},${90 + Math.random() * 30},${88 + Math.random() * 30},${Math.random() * 0.5})`;
        g.fillRect(Math.random() * size, Math.random() * size, 2, 2);
      }
      break;
    }
  }

  const tex = new THREE.CanvasTexture(c);
  tex.wrapS = tex.wrapT = THREE.RepeatWrapping;
  tex.repeat.set(repeat, repeat);
  tex.anisotropy = 8;
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

// 从反照率亮度做一张法线贴图，让墙面/地面有真正的凹凸，而不是一张平的纸。
export function makeNormalFromAlbedo(tex: THREE.CanvasTexture, strength = 1.8): THREE.CanvasTexture {
  const src = tex.image as HTMLCanvasElement;
  const size = src.width;
  const sg = src.getContext('2d')!;
  const srcData = sg.getImageData(0, 0, size, size).data;
  const { c, g } = ctx2d(size);
  const img = g.createImageData(size, size);
  const d = img.data;
  const lumAt = (x: number, y: number) => {
    const i = (((y + size) % size) * size + ((x + size) % size)) * 4;
    return (srcData[i] + srcData[i + 1] + srcData[i + 2]) / 765;
  };
  for (let y = 0; y < size; y++) {
    for (let x = 0; x < size; x++) {
      const nx = (lumAt(x - 1, y) - lumAt(x + 1, y)) * strength;
      const ny = (lumAt(x, y - 1) - lumAt(x, y + 1)) * strength;
      const len = Math.hypot(nx, ny, 1) || 1;
      const i = (y * size + x) * 4;
      d[i] = ((nx / len) * 0.5 + 0.5) * 255;
      d[i + 1] = ((ny / len) * 0.5 + 0.5) * 255;
      d[i + 2] = ((1 / len) * 0.5 + 0.5) * 255;
      d[i + 3] = 255;
    }
  }
  g.putImageData(img, 0, 0);
  const ntex = new THREE.CanvasTexture(c);
  ntex.wrapS = ntex.wrapT = THREE.RepeatWrapping;
  ntex.repeat.copy(tex.repeat);
  ntex.anisotropy = 8;
  ntex.colorSpace = THREE.NoColorSpace;
  return ntex;
}

// 人影：永远模糊。看清楚了就不是它了。
export function makeFigureTexture(tint: string): THREE.CanvasTexture {
  const size = 256;
  const { c, g } = ctx2d(size);
  g.clearRect(0, 0, size, size);
  g.filter = 'blur(6px)';
  g.fillStyle = tint;
  // 头
  g.beginPath();
  g.ellipse(128, 52, 21, 25, 0, 0, Math.PI * 2);
  g.fill();
  // 躯干与四肢的暗示
  g.beginPath();
  g.moveTo(128, 74);
  g.bezierCurveTo(104, 88, 96, 140, 100, 200);
  g.lineTo(120, 236);
  g.lineTo(136, 236);
  g.lineTo(156, 200);
  g.bezierCurveTo(160, 140, 152, 88, 128, 74);
  g.fill();
  g.filter = 'none';
  const img = g.getImageData(0, 0, size, size);
  const d = img.data;
  for (let i = 0; i < d.length; i += 4) {
    d[i + 3] *= 0.72 + (Math.random() - 0.5) * 0.22;
  }
  g.putImageData(img, 0, 0);
  const tex = new THREE.CanvasTexture(c);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

// 杏仁水标签：牛皮纸、细边框、一颗杏仁。没有字。
export function makeLabelTexture(): THREE.CanvasTexture {
  const w = 256;
  const h = 96;
  const c = document.createElement('canvas');
  c.width = w;
  c.height = h;
  const g = c.getContext('2d')!;
  g.fillStyle = '#e6d9bd';
  g.fillRect(0, 0, w, h);
  for (let i = 0; i < 1400; i++) {
    g.fillStyle = `rgba(120,95,60,${Math.random() * 0.12})`;
    g.fillRect(Math.random() * w, Math.random() * h, 1.5, 1.5);
  }
  g.strokeStyle = 'rgba(110,80,45,0.75)';
  g.lineWidth = 2;
  g.strokeRect(6, 6, w - 12, h - 12);
  g.strokeStyle = 'rgba(110,80,45,0.35)';
  g.lineWidth = 1;
  g.strokeRect(11, 11, w - 22, h - 22);
  // 杏仁
  g.save();
  g.translate(w / 2, h / 2);
  g.rotate(-0.5);
  const grad = g.createRadialGradient(-4, -6, 2, 0, 0, 22);
  grad.addColorStop(0, '#c9975c');
  grad.addColorStop(1, '#7a4f28');
  g.fillStyle = grad;
  g.beginPath();
  g.ellipse(0, 0, 13, 21, 0, 0, Math.PI * 2);
  g.fill();
  g.strokeStyle = 'rgba(70,40,15,0.5)';
  g.beginPath();
  g.moveTo(0, -17);
  g.quadraticCurveTo(4, 0, 0, 17);
  g.stroke();
  g.restore();
  // 水渍
  g.fillStyle = 'rgba(90,70,40,0.12)';
  g.beginPath();
  g.ellipse(w * 0.8, h * 0.75, 30, 14, 0.3, 0, Math.PI * 2);
  g.fill();
  const tex = new THREE.CanvasTexture(c);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

export function makeWaterTexture(): THREE.CanvasTexture {
  const size = 256;
  const { c, g } = ctx2d(size);
  g.fillStyle = 'rgba(200,235,240,1)';
  g.fillRect(0, 0, size, size);
  for (let i = 0; i < 220; i++) {
    g.strokeStyle = `rgba(255,255,255,${Math.random() * 0.5})`;
    g.lineWidth = Math.random() * 1.6;
    const x = Math.random() * size;
    const y = Math.random() * size;
    g.beginPath();
    g.arc(x, y, Math.random() * 18 + 4, 0, Math.PI * (0.4 + Math.random()));
    g.stroke();
  }
  const tex = new THREE.CanvasTexture(c);
  tex.wrapS = tex.wrapT = THREE.RepeatWrapping;
  tex.repeat.set(12, 12);
  tex.colorSpace = THREE.SRGBColorSpace;
  return tex;
}

// Level 10：麦田。不是水——是齐腰的金黄麦浪（Wiki 页面提到："麦子不会腐烂"）。
export function makeWheatTexture(): THREE.CanvasTexture {
  const w = 512;
  const h = 512;
  const c = document.createElement('canvas');
  c.width = w;
  c.height = h;
  const g = c.getContext('2d')!;
  g.fillStyle = '#b98f3a';
  g.fillRect(0, 0, w, h);
  for (let x = 0; x < w; x += 2) {
    for (let y = 0; y < h; y += 2) {
      const r = Math.random();
      if (r < 0.5) continue;
      const s = 150 + Math.floor(Math.random() * 90);
      g.fillStyle = `rgba(${s},${Math.floor(s * 0.72)},${Math.floor(s * 0.28)},${0.12 + Math.random() * 0.3})`;
      g.fillRect(x, y, 1.6, 5 + Math.random() * 8);
    }
  }
  // 麦穗头
  for (let i = 0; i < 2600; i++) {
    g.fillStyle = `rgba(${200 + Math.floor(Math.random() * 45)},${165 + Math.floor(Math.random() * 40)},${70 + Math.floor(Math.random() * 50)},0.5)`;
    g.beginPath();
    g.ellipse(Math.random() * w, Math.random() * h, 1.1, 3.2, Math.random() * 3.14, 0, 6.28);
    g.fill();
  }
  // 麦田土路有两道车辙，中间保留一条草带。纹理循环后形成可沿着走的路线。
  for (const x of [204, 296]) {
    g.fillStyle = 'rgba(91,68,36,0.58)';
    g.fillRect(x, 0, 12, h);
    g.fillStyle = 'rgba(176,143,83,0.18)';
    for (let y = 0; y < h; y += 19) {
      g.fillRect(x + Math.sin(y * 0.11) * 2, y, 12, 7);
    }
  }
  // 远处树篱线（田块之间以树带分界）
  g.fillStyle = 'rgba(42,58,34,0.55)';
  for (let y = 0; y < h; y += 128) {
    for (let x = 0; x < w; x += 6) {
      const hh = 8 + Math.random() * 14;
      g.fillRect(x, y - hh / 2 + Math.sin(x * 0.21 + y) * 3, 5, hh);
    }
  }
  const t = new THREE.CanvasTexture(c);
  t.wrapS = t.wrapT = THREE.RepeatWrapping;
  t.colorSpace = THREE.SRGBColorSpace;
  return t;
}

// The Hub：门牌。门是这里唯一的通道。
export function makeDoorLabel(text: string): THREE.CanvasTexture {
  const w = 256;
  const h = 64;
  const c = document.createElement('canvas');
  c.width = w;
  c.height = h;
  const g = c.getContext('2d')!;
  g.fillStyle = '#22303c';
  g.fillRect(0, 0, w, h);
  g.strokeStyle = '#c8c2ae';
  g.lineWidth = 3;
  g.strokeRect(5, 5, w - 10, h - 10);
  g.fillStyle = '#e9e4d2';
  g.font = 'bold 26px monospace';
  g.textAlign = 'center';
  g.textBaseline = 'middle';
  g.fillText(text, w / 2, h / 2 + 1);
  const t = new THREE.CanvasTexture(c);
  t.colorSpace = THREE.SRGBColorSpace;
  return t;
}
