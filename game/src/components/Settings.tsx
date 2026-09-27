import { useEffect, useMemo, useRef, useState } from 'react';
import { Check, Dice5, Eraser, MapPinned, RotateCcw, X } from 'lucide-react';
import { hash3, smoothNoise2 } from '../game/rng';
import { LEVELS } from '../game/levels';
import { resolveSeed, sanitizeSeedInput, seedHex } from '../game/seed';
import {
  ACTIONS,
  ACTION_LABEL,
  DEFAULT_BINDS,
  assignBind,
  codeLabel,
  saveBinds,
  type Action,
} from '../game/binds';

interface Props {
  value: string;
  onChange: (v: string) => void;
  onClose: () => void;
  onConfirm?: () => void;
  confirmLabel?: string;
  binds: Record<Action, string>;
  onBinds: (b: Record<Action, string>) => void;
}

const PRESETS = [1337, 0, 6049, 8042, 197106, 246013];
const N = 27; // 预览格数
const CELL = 10;

export default function Settings({
  value,
  onChange,
  onClose,
  onConfirm,
  confirmLabel = '确认',
  binds,
  onBinds,
}: Props) {
  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const [stats, setStats] = useState({ walls: 0, tears: 0, dark: 0 });
  const [tab, setTab] = useState<'seed' | 'keys'>('seed');
  const [listening, setListening] = useState<Action | null>(null);

  const seed = useMemo(() => {
    const r = resolveSeed(value);
    return r === undefined ? 1337 : r;
  }, [value]);
  const isRandom = resolveSeed(value) === undefined;

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (listening) {
        e.preventDefault();
        e.stopPropagation();
        if (e.code === 'Escape') {
          setListening(null);
          return;
        }
        const next = assignBind(binds, listening, e.code);
        onBinds(next);
        saveBinds(next);
        setListening(null);
        return;
      }
      if (e.key === 'Escape') onClose();
      if (e.key === 'Enter' && onConfirm && tab === 'seed') onConfirm();
    };
    window.addEventListener('keydown', onKey, true);
    return () => window.removeEventListener('keydown', onKey, true);
  }, [onClose, onConfirm, listening, binds, onBinds, tab]);

  // 用与游戏完全相同的哈希函数，算出这一层出生点周围的格局
  useEffect(() => {
    const cv = canvasRef.current;
    if (!cv) return;
    const dpr = Math.min(window.devicePixelRatio, 2);
    const px = N * CELL;
    cv.width = px * dpr;
    cv.height = px * dpr;
    const g = cv.getContext('2d');
    if (!g) return;
    g.setTransform(dpr, 0, 0, dpr, 0, 0);

    const lv = LEVELS[0];
    const s = (seed ^ (0 * 7919 + 0x7a3f)) | 0;
    const spawnSeed = (seed ^ (0 * 7919 + 0x55aa)) | 0;
    const ci = Math.floor(hash3(spawnSeed, 1, 2, 3) * 400) - 200;
    const cj = Math.floor(hash3(spawnSeed, 3, 4, 5) * 400) - 200;

    // 出生点四周在游戏里是被清空的，预览也要一致
    const carved = new Set(['0,' + ci + ',' + cj, '0,' + (ci + 1) + ',' + cj, '1,' + ci + ',' + cj, '1,' + ci + ',' + (cj + 1)]);
    const wall = (kind: number, i: number, j: number) => {
      if (carved.has(kind + ',' + i + ',' + j)) return false;
      const open = smoothNoise2(s ^ 0x5f3a7, i * 0.15, j * 0.15);
      if (open > 0.72) return false;
      const p = lv.density * (open < 0.33 ? 1.45 : 1);
      return hash3(s, i, j, kind + 1) < p;
    };
    const soft = (kind: number, i: number, j: number) => hash3(s ^ 0x7ab13, i, j, kind + 41) < lv.softChance;
    const lit = (i: number, j: number) => hash3(s ^ 0x1a2b, i, j, 7) < lv.lightChance;

    g.fillStyle = '#141309';
    g.fillRect(0, 0, px, px);

    let walls = 0;
    let tears = 0;
    let dark = 0;
    let total = 0;

    for (let a = 0; a < N; a++) {
      for (let b = 0; b < N; b++) {
        const i = ci + a - (N >> 1);
        const j = cj + b - (N >> 1);
        total++;
        if (!lit(i, j)) dark++;
        if (a < N - 1 && wall(0, i, j)) {
          if (soft(0, i, j)) tears++;
          g.fillStyle = soft(0, i, j) ? '#8ee4ff' : 'rgba(216,201,138,0.75)';
          g.fillRect((a + 1) * CELL - 1, b * CELL, 2, CELL);
          walls++;
        }
        if (b < N - 1 && wall(1, i, j)) {
          if (soft(1, i, j)) tears++;
          g.fillStyle = soft(1, i, j) ? '#8ee4ff' : 'rgba(216,201,138,0.75)';
          g.fillRect(a * CELL, (b + 1) * CELL - 1, CELL, 2);
          walls++;
        }
      }
    }

    // 出生点
    const cx = ((N - 1) / 2) * CELL + CELL / 2;
    const cy = ((N - 1) / 2) * CELL + CELL / 2;
    g.fillStyle = 'rgba(255,246,200,0.9)';
    g.beginPath();
    g.arc(cx, cy, 3.2, 0, Math.PI * 2);
    g.fill();
    g.strokeStyle = 'rgba(255,246,200,0.35)';
    g.lineWidth = 1;
    g.beginPath();
    g.arc(cx, cy, 8, 0, Math.PI * 2);
    g.stroke();

    setStats({
      walls: Math.round((walls / (total * 2)) * 100),
      tears,
      dark: Math.round((dark / total) * 100),
    });
  }, [seed]);

  return (
    <div
      className="absolute inset-0 z-50 flex items-center justify-center overflow-y-auto bg-black/80 px-5 py-10 backdrop-blur-[2px] thin-scroll"
      onClick={onClose}
    >
      <div
        className="panel-glow relative w-full max-w-3xl border border-[#3d3722] bg-[#0f0e0a]"
        onClick={(e) => e.stopPropagation()}
      >
        <div className="pointer-events-none absolute inset-0 opacity-[0.05] grain" />
        <button
          onClick={onClose}
          className="absolute right-4 top-4 text-white/25 transition-colors hover:text-white/80"
          aria-label="关闭设置"
        >
          <X size={18} />
        </button>

        <div className="relative grid gap-8 p-8 sm:p-10 md:grid-cols-[1.05fr_0.95fr]">
          {/* 左：参数 */}
          <div>
            <div className="mb-1 flex items-center gap-2 text-[10px] tracking-[0.45em] text-[#8a7b48]">
              <span className="inline-block h-[1px] w-6 bg-[#8a7b48]/60" />
              SETTINGS
            </div>
            <div className="mb-5 flex gap-5">
              {(['seed', 'keys'] as const).map((t) => (
                <button
                  key={t}
                  onClick={() => {
                    setTab(t);
                    setListening(null);
                  }}
                  className={`text-[11px] tracking-[0.35em] ${
                    tab === t ? 'text-[#e8dcae]' : 'text-white/25 hover:text-white/55'
                  }`}
                >
                  {t === 'seed' ? '生成种子' : '键位'}
                </button>
              ))}
            </div>
            {tab === 'seed' && (
              <h2 className="font-display mb-6 text-4xl font-light leading-none tracking-[0.14em] text-[#e8dcae]">
                生成种子
              </h2>
            )}
            {tab === 'keys' && (
              <h2 className="font-display mb-6 text-4xl font-light leading-none tracking-[0.14em] text-[#e8dcae]">
                键位
              </h2>
            )}

            {tab === 'keys' && (
              <div>
                <p className="mb-4 text-[11px] leading-6 text-[#7b755f]">点击一项，按下新按键。Esc 取消。冲突的键会互换。</p>
                <div className="thin-scroll max-h-[52vh] space-y-1 overflow-y-auto pr-1">
                  {ACTIONS.map((a) => (
                    <button
                      key={a}
                      onClick={() => setListening(a)}
                      className={`flex w-full items-center justify-between border px-3 py-2 text-left transition-colors ${
                        listening === a
                          ? 'border-[#a89254] bg-[#a89254]/15'
                          : 'border-[#2a2718] hover:border-[#3d3722]'
                      }`}
                    >
                      <span className="text-[11px] tracking-[0.2em] text-[#c8b985]">{ACTION_LABEL[a]}</span>
                      <span className="font-mono2 text-[11px] tracking-widest text-[#e8dcae]">
                        {listening === a ? '…' : codeLabel(binds[a])}
                      </span>
                    </button>
                  ))}
                </div>
                <button
                  onClick={() => {
                    onBinds({ ...DEFAULT_BINDS });
                    saveBinds({ ...DEFAULT_BINDS });
                    setListening(null);
                  }}
                  className="mt-4 flex items-center gap-2 text-[10px] tracking-[0.3em] text-[#6d6753] hover:text-[#c8b985]"
                >
                  <RotateCcw size={12} />
                  恢复默认
                </button>
              </div>
            )}

            {tab === 'seed' && (
              <>
            <label htmlFor="seed-input" className="mb-2 block text-[10px] tracking-[0.3em] text-[#6d6753]">
              SEED
            </label>
            <div className="mb-3 flex items-stretch border border-[#3d3722] bg-[#16150f] transition-colors focus-within:border-[#a89254]">
              <input
                id="seed-input"
                value={value}
                onChange={(e) => onChange(sanitizeSeedInput(e.target.value))}
                inputMode="numeric"
                autoComplete="off"
                spellCheck={false}
                placeholder="留空 = 每次随机"
                className="font-mono2 min-w-0 flex-1 bg-transparent px-4 py-3 text-lg tracking-[0.18em] text-[#f0e6bd] outline-none placeholder:text-[13px] placeholder:tracking-[0.1em] placeholder:text-[#4e4a3b]"
              />
              <button
                onClick={() => onChange(String(Math.floor(Math.random() * 2147483647)))}
                className="flex items-center gap-2 border-l border-[#3d3722] px-4 text-[11px] tracking-[0.2em] text-[#a89254] transition-colors hover:bg-[#a89254] hover:text-[#0f0e0a]"
                title="掷一个随机种子"
              >
                <Dice5 size={15} />
                随机
              </button>
              <button
                onClick={() => onChange('')}
                className="flex items-center border-l border-[#3d3722] px-3 text-[#6d6753] transition-colors hover:bg-[#1f1d14] hover:text-[#c8b985]"
                title="清空：每次进入都重新随机生成"
              >
                <Eraser size={15} />
              </button>
            </div>

            <div className="mb-6 flex items-center gap-3 text-[10px] tracking-[0.2em] text-[#5f5a48]">
              <span className="font-mono2">{isRandom ? 'RANDOM' : seedHex(seed)}</span>
              <span className="h-[1px] flex-1 bg-[#2a2718]" />
              <span className={isRandom ? 'text-[#c8b985]' : 'text-[#8ee4ff]'}>
                {isRandom ? '每层格局均不同' : '同数字 → 同格局'}
              </span>
            </div>

            <p className="mb-5 text-[11px] leading-6 text-[#7b755f]">
              这个世界的墙、灯、切出点、杏仁水与车辆，全部由一个整数哈希推导。
              <br />
              填同一个数字，你和朋友会在同一个位置、同一面墙前起步。
            </p>

            <div className="mb-7">
              <div className="mb-2 text-[10px] tracking-[0.3em] text-[#5f5a48]">示例种子</div>
              <div className="flex flex-wrap gap-2">
                {PRESETS.map((p) => (
                  <button
                    key={p}
                    onClick={() => onChange(String(p))}
                    className={`font-mono2 border px-3 py-1.5 text-[11px] tracking-wider transition-all hover:-translate-y-[1px] ${
                      resolveSeed(value) === p
                        ? 'border-[#a89254] bg-[#a89254] text-[#0f0e0a]'
                        : 'border-[#2f2b1c] text-[#8a8168] hover:border-[#a89254]/60 hover:text-[#e8dcae]'
                    }`}
                  >
                    {p}
                  </button>
                ))}
              </div>
            </div>

            {onConfirm && (
              <button
                onClick={onConfirm}
                className="group flex w-full items-center justify-center gap-3 border border-[#a89254] bg-[#a89254] px-6 py-3 text-[12px] tracking-[0.4em] text-[#0f0e0a] transition-all hover:bg-[#e8dcae]"
              >
                <Check size={15} strokeWidth={2.5} />
                {confirmLabel}
              </button>
            )}
              </>
            )}
          </div>

          {/* 右：布局预览 */}
          {tab === 'seed' && (
          <div className="border-t border-[#241f12] pt-7 md:border-l md:border-t-0 md:pl-8 md:pt-0">
            <div className="mb-3 flex items-center gap-2 text-[10px] tracking-[0.3em] text-[#6d6753]">
              <MapPinned size={13} className="text-[#a89254]" />
              LEVEL 0 · 出生点周边
            </div>
            <div className="relative border border-[#2f2b1c] bg-[#141309] p-2">
              <canvas ref={canvasRef} className="w-full" style={{ imageRendering: 'pixelated', aspectRatio: '1' }} />
              <div className="pointer-events-none absolute inset-0 opacity-25 scanlines" />
              <div className="pointer-events-none absolute inset-2 border border-[#e8dcae]/5" />
            </div>

            <div className="mt-3 grid grid-cols-3 gap-px border border-[#241f12] bg-[#241f12] text-center">
              {[
                { k: '墙体密度', v: stats.walls + '%', c: 'text-[#d8c98a]' },
                { k: '可切出墙', v: String(stats.tears), c: 'text-[#8ee4ff]' },
                { k: '无灯区', v: stats.dark + '%', c: 'text-[#a08f8f]' },
              ].map((s) => (
                <div key={s.k} className="bg-[#131209] px-2 py-2.5">
                  <div className={`font-mono2 text-sm ${s.c}`}>{s.v}</div>
                  <div className="mt-0.5 text-[9px] tracking-[0.2em] text-[#57523f]">{s.k}</div>
                </div>
              ))}
            </div>

            <p className="mt-3 text-[10px] leading-5 text-[#4e4a3b]">
              青色 = 比别的墙更薄、能陷进去的软墙。白点 = 落点。预览与游戏内实际生成使用同一套哈希，
              所以这里看到的格局，就是你进去后看到的格局。
            </p>
          </div>
          )}
        </div>
      </div>
    </div>
  );
}
