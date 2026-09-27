import { useEffect, useMemo, useRef, useState } from 'react';
import { Settings2, CornerDownLeft, Eye, ArrowDownToLine } from 'lucide-react';
import Settings from './Settings';
import { LEVELS } from '../game/levels';
import { hash3 } from '../game/rng';
import { resolveSeed, saveSeed, seedHex } from '../game/seed';
import { type Action } from '../game/binds';

interface Props {
  onStart: (seed?: number) => void;
  seedText: string;
  onSeedText: (v: string) => void;
  binds: Record<Action, string>;
  onBinds: (b: Record<Action, string>) => void;
}

const VP = { x: 57, y: 45 };

export default function Intro({ onStart, seedText, onSeedText: setSeedText, binds, onBinds }: Props) {
  const [open, setOpen] = useState(false);
  const [entityHidden, setEntityHidden] = useState(false);
  const rootRef = useRef<HTMLDivElement | null>(null);
  const tearRef = useRef<HTMLDivElement | null>(null);
  const [hum, setHum] = useState(108);

  const seed = useMemo(() => resolveSeed(seedText), [seedText]);
  const seedNum = seed ?? 1337;

  // 指针视差 + 切出点补丁跟随
  useEffect(() => {
    let raf = 0;
    const target = { x: 0, y: 0 };
    const pos = { x: 0, y: 0 };
    const onMove = (e: PointerEvent) => {
      const w = window.innerWidth;
      const h = window.innerHeight;
      target.x = (e.clientX / w - 0.5) * 2;
      target.y = (e.clientY / h - 0.5) * 2;
      const near = Math.hypot(e.clientX - (VP.x / 100) * w, e.clientY - (VP.y / 100) * h);
      setEntityHidden((prev) => {
        const next = near < 190;
        return prev === next ? prev : next;
      });
    };
    const tick = () => {
      pos.x += (target.x - pos.x) * 0.07;
      pos.y += (target.y - pos.y) * 0.07;
      const r = rootRef.current;
      if (r) {
        r.style.setProperty('--px', `${(-pos.x * 16).toFixed(2)}px`);
        r.style.setProperty('--py', `${(-pos.y * 12).toFixed(2)}px`);
        r.style.setProperty('--vx', `${VP.x + pos.x * 2.4}%`);
        r.style.setProperty('--vy', `${VP.y + pos.y * 2}%`);
      }
      const t = tearRef.current;
      if (t) {
        t.style.transform = `translate3d(${pos.x * window.innerWidth * 0.5}px, ${
          pos.y * window.innerHeight * 0.5
        }px, 0) rotate(${pos.x * 6}deg) scale(${1 + Math.abs(pos.x) * 0.25})`;
      }
      raf = requestAnimationFrame(tick);
    };
    window.addEventListener('pointermove', onMove);
    raf = requestAnimationFrame(tick);
    return () => {
      window.removeEventListener('pointermove', onMove);
      cancelAnimationFrame(raf);
    };
  }, []);

  // 嗡鸣读数：随种子变化，轻微漂移
  useEffect(() => {
    const base = 100 + hash3(seedNum, 7, 3, 1) * 16;
    setHum(base);
    const id = window.setInterval(() => setHum(base + (Math.random() - 0.5) * 1.6), 800);
    return () => window.clearInterval(id);
  }, [seedNum]);

  const stats = useMemo(() => {
    const soft = Math.round(2 + hash3(seedNum, 1, 1, 2) * 6);
    const lit = Math.round(3 + hash3(seedNum, 2, 2, 3) * 6);
    const depth = Math.round(1 + hash3(seedNum, 3, 3, 4) * 5);
    return { soft, lit, depth };
  }, [seedNum]);

  const confirm = () => {
    saveSeed(seedText);
    onStart(resolveSeed(seedText));
  };

  return (
    <div
      ref={rootRef}
      className="absolute inset-0 z-30 overflow-hidden bg-[#0a0a08] text-[#e8dcae]"
      style={{ '--px': '0px', '--py': '0px', '--vx': `${VP.x}%`, '--vy': `${VP.y}%` } as React.CSSProperties}
    >
      {/* ---------- 一点透视走廊 ---------- */}
      <div
        className="absolute inset-0"
        style={{ transform: 'translate3d(var(--px), var(--py), 0) scale(1.06)' }}
      >
        {/* 天花板 */}
        <div
          className="wallpaper absolute inset-0"
          style={{
            clipPath: 'polygon(0% 0%, 100% 0%, var(--vx) var(--vy))',
            filter: 'brightness(0.5) saturate(0.7)',
            backgroundColor: '#e2d59a',
          }}
        />
        {/* 左侧墙 */}
        <div
          className="wallpaper absolute inset-0"
          style={{ clipPath: 'polygon(0% 0%, var(--vx) var(--vy), 0% 100%)', filter: 'brightness(0.72)' }}
        />
        {/* 右侧墙 */}
        <div
          className="wallpaper absolute inset-0"
          style={{ clipPath: 'polygon(100% 0%, 100% 100%, var(--vx) var(--vy))', filter: 'brightness(0.6)' }}
        />
        {/* 地毯 */}
        <div
          className="carpet absolute inset-0"
          style={{ clipPath: 'polygon(0% 100%, 100% 100%, var(--vx) var(--vy))', filter: 'brightness(0.66)' }}
        />
        {/* 走廊尽头的黑 */}
        <div
          className="absolute bg-[#050503]"
          style={{ left: 'calc(var(--vx) - 7%)', top: 'calc(var(--vy) - 6%)', width: '14%', height: '12%' }}
        />

        {/* 吊顶灯管：由近及远变小 */}
        {[0, 1, 2, 3, 4].map((k) => {
          const t = k / 5;
          const w = 30 - t * 25;
          const h = 6 - t * 5;
          return (
            <div
              key={k}
              className="lamp absolute"
              style={{
                left: `${28 + t * 26 - w / 2 + t * 4}%`,
                top: `${10 + t * 27}%`,
                width: `${w}%`,
                height: `${h}%`,
                animationDelay: `${k * 0.9}s`,
                opacity: 1 - t * 0.45,
              }}
            />
          );
        })}

        {/* 远处的人影：靠近它就没了（和游戏里同一规则） */}
        <div
          className="absolute transition-all duration-700"
          style={{
            left: 'calc(var(--vx) - 1.4%)',
            top: 'calc(var(--vy) - 5.4%)',
            width: '2.8%',
            height: '11%',
            opacity: entityHidden ? 0 : 1,
            transform: entityHidden ? 'scale(1.06)' : 'scale(1)',
          }}
        >
          <div className="loom h-full w-full" style={{ filter: 'blur(2.5px)' }}>
            <svg viewBox="0 0 24 60" className="h-full w-full">
              <ellipse cx="12" cy="7" rx="4.4" ry="5" fill="#20200f" opacity="0.85" />
              <path
                d="M12 12 C8 15 7 26 7.6 36 L9 58 L15 58 L16.4 36 C17 26 16 15 12 12 Z"
                fill="#20200f"
                opacity="0.8"
              />
            </svg>
          </div>
        </div>
      </div>

      {/* 跟随指针的贴图打架（切出点） */}
      <div className="pointer-events-none absolute inset-0 flex items-center justify-center">
        <div
          ref={tearRef}
          className="tear-patch absolute h-24 w-40 opacity-70 mix-blend-screen"
          style={{ clipPath: 'polygon(6% 12%, 94% 2%, 100% 78%, 3% 96%)' }}
        />
      </div>

      {/* 影像层 */}
      <div className="pointer-events-none absolute inset-0 opacity-[0.09] grain" />
      <div className="pointer-events-none absolute inset-0 opacity-30 scanlines" />
      <div className="vignette pointer-events-none absolute inset-0 opacity-90" />
      <div
        className="pointer-events-none absolute inset-0"
        style={{ background: 'radial-gradient(ellipse at 57% 45%, rgba(255,236,160,0.10), transparent 45%)' }}
      />

      {/* ---------- 齿轮 ---------- */}
      <div className="absolute right-6 top-6 z-20 flex items-center gap-3">
        <span className="hidden text-[10px] tracking-[0.35em] text-white/25 transition-opacity hover:opacity-100 sm:block">
          生成种子
        </span>
        <button
          onClick={() => setOpen(true)}
          className="group relative flex h-11 w-11 items-center justify-center border border-[#4a4327] bg-[#0f0e0a]/70 text-[#c8b985] transition-all hover:border-[#a89254] hover:text-[#f5ecc8]"
          aria-label="设置"
        >
          <Settings2 size={19} className="transition-transform duration-700 group-hover:rotate-180" />
          {seed !== undefined && (
            <span className="absolute -right-1 -top-1 h-2 w-2 bg-[#8ee4ff] shadow-[0_0_8px_#8ee4ff]" />
          )}
        </button>
      </div>

      {/* ---------- 主体：左下角构图 ---------- */}
      <div className="absolute inset-0 z-10 flex flex-col justify-between px-6 py-8 sm:px-12 sm:py-10">
        <div className="slide-in flex items-start gap-4 pt-2">
          <div className="mt-2 h-16 w-[2px] shrink-0 bg-gradient-to-b from-[#e8dcae]/70 to-transparent" />
          <div>
            <div className="font-mono2 text-[10px] tracking-[0.5em] text-[#a89254]">NOCLIP PROTOCOL</div>
            <h1 className="font-display relative mt-1 text-[clamp(3.6rem,13vw,11rem)] font-black leading-[0.82] tracking-[0.02em] text-[#f2e7b8]">
              <span className="absolute inset-0 translate-x-[3px] text-[#7fd8ff]/25 mix-blend-screen" aria-hidden>
                BACKROOMS
              </span>
              <span className="absolute inset-0 -translate-x-[3px] text-[#c8503c]/25 mix-blend-screen" aria-hidden>
                BACKROOMS
              </span>
              <span className="relative block">BACK<span className="font-light text-[#cdbd7e]">ROOMS</span></span>
            </h1>
          </div>
        </div>

        <div className="flex flex-wrap items-end justify-between gap-8">
          {/* 左下：操作 */}
          <div className="drift-up flex flex-wrap items-center gap-3">
            <button
              onClick={confirm}
              className="group relative flex items-center gap-3 overflow-hidden border border-[#a89254] px-9 py-4 text-[12px] tracking-[0.4em] text-[#f2e7b8] transition-colors hover:text-[#12110b]"
            >
              <span className="absolute inset-0 -translate-x-full bg-[#e8dcae] transition-transform duration-500 group-hover:translate-x-0" />
              <CornerDownLeft size={14} className="relative" />
              <span className="relative">{seed === undefined ? '切 入' : `以种子 ${seed} 切入`}</span>
            </button>

            <button
              onClick={() => setOpen(true)}
              className="font-mono2 flex items-center gap-2 border border-[#3d3722] px-4 py-4 text-[11px] tracking-[0.2em] text-[#8a8168] transition-colors hover:border-[#a89254] hover:text-[#e8dcae]"
            >
              <ArrowDownToLine size={13} />
              {seed === undefined ? 'SEED: RANDOM' : `SEED: ${seedHex(seed)}`}
            </button>

            <div className="font-mono2 text-[10px] leading-5 tracking-[0.15em] text-white/25">
              WASD 走 · SHIFT 跑 · SPACE 跳
              <br />T 手电 · F 使用 · 1–5 物品栏 · ESC 暂停
            </div>
          </div>

          {/* 右下：与种子绑定的实时读数 */}
          <div className="hidden w-56 border-l border-[#2f2b1c] pl-5 sm:block">
            {[
              { k: 'HUM', v: hum.toFixed(1) + ' Hz', bar: (hum - 96) / 24 },
              { k: 'SOFT WALLS', v: String(stats.soft), bar: stats.soft / 8 },
              { k: 'LAMPS LIT', v: `${stats.lit}/9`, bar: stats.lit / 9 },
              { k: 'DEPTH', v: 'L0 — L' + (stats.depth + 1), bar: stats.depth / 6 },
            ].map((r) => (
              <div key={r.k} className="mb-3">
                <div className="flex items-baseline justify-between">
                  <span className="text-[9px] tracking-[0.3em] text-[#5f5a48]">{r.k}</span>
                  <span className="font-mono2 text-[12px] text-[#d8c98a]">{r.v}</span>
                </div>
                <div className="mt-1 h-[2px] w-full bg-[#241f12]">
                  <div
                    className="humline h-full bg-[#a89254]"
                    style={{ width: `${Math.max(6, Math.min(100, r.bar * 100))}%`, transition: 'width 600ms ease' }}
                  />
                </div>
              </div>
            ))}
            <div className="mt-4 flex items-center gap-1.5 text-[9px] tracking-[0.25em] text-white/20">
              <Eye size={11} />
              盯着它，它就会消失
            </div>
          </div>
        </div>
      </div>

      {/* ---------- 层清单跑马灯 ---------- */}
      <div className="absolute bottom-0 left-0 z-10 w-full overflow-hidden border-t border-[#241f12] bg-[#08080600] py-2 backdrop-blur-[1px]">
        <div className="marquee flex w-max gap-10 whitespace-nowrap pl-10">
          {[0, 1].map((dup) => (
            <div key={dup} className="flex gap-10">
              {LEVELS.map((l) => (
                <span key={l.id} className="font-mono2 text-[10px] tracking-[0.35em] text-white/22">
                  <span className="text-[#a89254]">LEVEL {l.name}</span>
                  <span className="ml-2 text-white/30">{l.sub}</span>
                </span>
              ))}
            </div>
          ))}
        </div>
      </div>

      {open && (
        <Settings
          value={seedText}
          onChange={setSeedText}
          onClose={() => setOpen(false)}
          onConfirm={() => {
            setOpen(false);
            confirm();
          }}
          confirmLabel="以该种子切入"
          binds={binds}
          onBinds={onBinds}
        />
      )}
    </div>
  );
}
