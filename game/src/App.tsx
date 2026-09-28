import { useCallback, useEffect, useRef, useState } from 'react';
import { Settings2 } from 'lucide-react';
import { Backrooms, type EngineState } from './game/engine';
import { LEVELS } from './game/levels';
import Wiki from './components/Wiki';
import Intro from './components/Intro';
import Hud from './components/Hud';
import Settings from './components/Settings';
import { loadSavedSeed, resolveSeed, saveSeed } from './game/seed';
import { loadBinds, type Action } from './game/binds';

const EMPTY: EngineState = {
  levelIndex: 0,
  anchor: 1,
  sanity: 1,
  clip: 0,
  depth: 0,
  almond: 0,
  eyesClosed: false,
  locked: false,
  softNear: 0,
  entityNear: 0,
  airborne: false,
  flashlightOn: false,
  selected: 0,
  inv: { salt: 0, royal: 0, pain: 0, super: 0, giggler: 0 },
  waterKind: 'none',
  convert: 0,
  pain: 0,
  night: 0,
  flash: 0,
};

export default function App() {
  const [started, setStarted] = useState(false);
  const [paused, setPaused] = useState(false);
  const [state, setState] = useState<EngineState>(EMPTY);
  const [startSeed, setStartSeed] = useState<number | undefined>(() => resolveSeed(loadSavedSeed()));
  const [seedText, setSeedText] = useState(() => loadSavedSeed());
  const [showSettings, setShowSettings] = useState(false);
  const [binds, setBinds] = useState<Record<Action, string>>(() => loadBinds());
  const [blinkKey, setBlinkKey] = useState(0);
  const [blackout, setBlackout] = useState(false);
  const [sipKey, setSipKey] = useState(0);
  const [showWiki, setShowWiki] = useState(false);
  const [battery, setBattery] = useState(100);
  const wikiRef = useRef(false);
  wikiRef.current = showWiki;
  const batteryRef = useRef(100);
  batteryRef.current = battery;

  const canvasRef = useRef<HTMLCanvasElement | null>(null);
  const engineRef = useRef<Backrooms | null>(null);
  const pausedRef = useRef(false);

  useEffect(() => {
    if (!started || !canvasRef.current || engineRef.current) return;
    const engine = new Backrooms(canvasRef.current, startSeed, {
      onState: setState,
      onClip: () => {
        setBlackout(true);
        window.setTimeout(() => setBlackout(false), 380);
      },
      onBlink: () => setBlinkKey((k) => k + 1),
      onSip: () => {
        setSipKey((k) => k + 1);
        window.setTimeout(() => setSipKey(0), 1200);
      },
      onLockChange: (locked) => {
        if (!locked && !pausedRef.current && !wikiRef.current) {
          pausedRef.current = true;
          setPaused(true);
          engineRef.current?.setPaused(true);
        }
      },
    });
    engineRef.current = engine;
    engine.setBinds(binds);
    engine.start();
    engine.lock();
    return () => {
      engine.dispose();
      engineRef.current = null;
    };
  }, [started]);

  const resume = useCallback(() => {
    pausedRef.current = false;
    setPaused(false);
    engineRef.current?.setPaused(false);
    engineRef.current?.lock();
  }, []);

  // P.D.C. Wiki 页面提到：电池不足以长时间使用；合盖（关掉面板）才回电
  useEffect(() => {
    const iv = window.setInterval(() => {
      setBattery((b) => (showWiki ? Math.max(0, b - 100 / 360) : Math.min(100, b + 100 / 420)));
    }, 1000);
    return () => window.clearInterval(iv);
  }, [showWiki]);

  useEffect(() => {
    const onTab = (e: KeyboardEvent) => {
      if (e.code !== 'Tab' || !started) return;
      e.preventDefault();
      if (showWiki) {
        setShowWiki(false);
        engineRef.current?.setPaused(false);
        engineRef.current?.lock();
      } else {
        if (batteryRef.current <= 1) return; // Wiki 页面提到：没电就是没电
        setShowWiki(true);
        engineRef.current?.setPaused(true);
        document.exitPointerLock?.();
      }
    };
    window.addEventListener('keydown', onTab);
    return () => window.removeEventListener('keydown', onTab);
  }, [started, showWiki]);

  useEffect(() => {
    let lastEsc = 0;
    const onKey = (e: KeyboardEvent) => {
      if (e.code !== 'Escape' || !started) return;
      if (wikiRef.current) return; // Tab 管 wiki，Esc 不抢
      const now = Date.now();
      if (now - lastEsc < 400) return;
      lastEsc = now;
      if (pausedRef.current) resume();
      else {
        pausedRef.current = true;
        setPaused(true);
        engineRef.current?.setPaused(true);
        document.exitPointerLock?.();
      }
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [started, resume]);

  if (!started)
    return (
      <Intro
        seedText={seedText}
        onSeedText={(v) => {
          setSeedText(v);
          setStartSeed(resolveSeed(v));
        }}
        onStart={(s) => {
          setStartSeed(s);
          setStarted(true);
        }}
        binds={binds}
        onBinds={setBinds}
      />
    );

  const mad = (1 - state.sanity) ** 2;
  const def = LEVELS[state.levelIndex];
  const grade = def?.grade ? ` ${def.grade}` : '';
  const toon = !!def?.toon;
  const nightK = def?.dayNight ? state.night : 0;

  return (
    <div className="absolute inset-0 overflow-hidden bg-black">
      <div
        className="h-full w-full"
        style={{
          filter: `saturate(${1 - state.clip * 0.5 - mad * 0.45}) contrast(${1 + state.clip * 0.25 + mad * 0.3}) blur(${state.clip * 1.6 + mad * 0.9}px) brightness(${(1 + (sipKey ? 0.28 : 0)) * (1 - nightK * 0.18) - state.pain * (state.pain < 0.34 ? 0.15 : 0)}) ${grade}`,
          transform: `scale(${1 + state.clip * 0.04})`,
          transition: toon ? 'none' : 'filter 200ms linear',
        }}
      >
        <canvas
          ref={canvasRef}
          className="h-full w-full"
          style={toon ? { filter: 'contrast(1.12) brightness(1.02)', imageRendering: 'auto' } : undefined}
          onClick={() => !paused && !showWiki && engineRef.current?.lock()}
        />
      </div>

      {toon && (
        <>
          {/* 定格动画的胶片颗粒与闪烁（Level 94 的风格化页面描述要求——写实规则在此让位） */}
          <div className="pointer-events-none absolute inset-0 z-10 opacity-[0.16] grain toon-grain" />
          <div className="pointer-events-none absolute inset-0 z-10 toon-flicker bg-[#f6e9c8] mix-blend-overlay" />
          {nightK > 0.5 && <div className="pointer-events-none absolute inset-0 z-10 bg-[#0a0f1a]/25" />}
        </>
      )}

      {/* 火盐爆燃的白光：这是世界内的光，不是过场特效 */}
      <div className="pointer-events-none absolute inset-0 z-30 bg-[#fff6e0]" style={{ opacity: Math.min(1, state.flash * 4.2) }} />

      {state.pain > 0 && (
        <div
          className="pointer-events-none absolute inset-0 z-20"
          style={{ background: 'radial-gradient(ellipse at center, transparent 42%, rgba(160,20,36,0.4) 100%)', opacity: state.pain < 0.34 ? 0.9 : 0.35 }}
        />
      )}

      <Hud state={state} />

      <div key={blinkKey} className="pointer-events-none absolute inset-0 z-30">
        {blinkKey > 0 && (
          <>
            <div className="blink-lid absolute left-0 top-0 h-1/2 w-full bg-black" />
            <div className="blink-lid-b absolute bottom-0 left-0 h-1/2 w-full bg-black" />
          </>
        )}
      </div>

      <div
        className="pointer-events-none absolute inset-0 z-30 bg-black"
        style={{ opacity: blackout ? 1 : 0, transition: blackout ? 'none' : 'opacity 260ms ease-out' }}
      />

      {/* 未锁定指针：轻量遮罩 */}
      {!state.locked && !paused && (
        <button
          onClick={resume}
          className="group absolute inset-0 z-40 flex cursor-pointer items-center justify-center bg-black/70"
        >
          <span className="font-mono2 border border-[#4a4327] px-8 py-3 text-[11px] tracking-[0.4em] text-[#c8b985] transition-colors group-hover:border-[#a89254] group-hover:bg-[#e8dcae] group-hover:text-[#12110b]">
            CLICK TO RESUME
          </span>
        </button>
      )}

      {paused && !showSettings && (
        <div className="absolute inset-0 z-40 flex items-center justify-center bg-[#0a0906]/92 backdrop-blur-[2px]">
          <div className="pointer-events-none absolute inset-0 opacity-[0.07] grain" />
          <div className="relative flex w-full max-w-xl flex-col items-start gap-8 px-8">
            <div>
              <div className="font-mono2 text-[10px] tracking-[0.5em] text-[#8a7b48]">PAUSED · 暂停</div>
              <h1 className="font-display title-flick mt-2 text-[clamp(2.6rem,9vw,5.2rem)] font-black leading-none tracking-[0.06em] text-[#f2e7b8]">
                BACK<span className="font-light text-[#a89254]">ROOMS</span>
              </h1>
            </div>

            <div className="grid w-full grid-cols-2 gap-x-8 gap-y-2 border-l border-[#2f2b1c] pl-5 text-[11px] sm:grid-cols-3">
              {[
                ['WASD', '移动'],
                ['MOUSE', '视角'],
                ['SHIFT', '跑'],
                ['SPACE', '跳（跑跳更远）'],
                ['E', '闭眼'],
                ['T / 右键', '手电筒'],
                ['F / 左键', '使用物品（空手时左键=挥拳）'],
                ['1–5 / 滚轮', '物品栏：水·火盐·口粮·驱笑剂'],
                ['TAB', '随身电脑：查阅层级资料'],
              ].map(([k, v]) => (
                <div key={k} className="flex items-baseline gap-2">
                  <span className="font-mono2 text-[#d8c98a]">{k}</span>
                  <span className="text-white/35">{v}</span>
                </div>
              ))}
            </div>

            <div className="flex w-full flex-wrap items-center gap-3">
              <button
                onClick={resume}
                className="group relative flex items-center gap-3 overflow-hidden border border-[#a89254] px-8 py-3 text-[11px] tracking-[0.4em] text-[#f2e7b8] transition-colors hover:text-[#12110b]"
              >
                <span className="absolute inset-0 -translate-x-full bg-[#e8dcae] transition-transform duration-500 group-hover:translate-x-0" />
                <span className="relative">继 续</span>
              </button>
              <button
                onClick={() => {
                  resume();
                  setShowWiki(true);
                }}
                className="group flex items-center gap-2 border border-[#3d3722] px-5 py-3 text-[11px] tracking-[0.25em] text-[#8a8168] transition-colors hover:border-[#a89254] hover:text-[#e8dcae]"
              >
                手册
              </button>
              <button
                onClick={() => setShowSettings(true)}
                className="group flex items-center gap-2 border border-[#3d3722] px-5 py-3 text-[11px] tracking-[0.25em] text-[#8a8168] transition-colors hover:border-[#a89254] hover:text-[#e8dcae]"
              >
                <Settings2 size={14} className="transition-transform duration-700 group-hover:rotate-180" />
                种子
              </button>
              <span className="font-mono2 ml-auto text-[10px] tracking-[0.2em] text-white/25">
                {startSeed === undefined ? 'SEED: RANDOM' : 'SEED: ' + startSeed}
              </span>
            </div>
          </div>
        </div>
      )}

      {showWiki && (
        <Wiki
          levelId={def?.id ?? 'L0'}
          battery={battery}
          onClose={() => {
            setShowWiki(false);
            if (paused) {
              // 从暂停菜单进来的：回菜单，不锁指针
              return;
            }
            engineRef.current?.setPaused(false);
            engineRef.current?.lock();
          }}
        />
      )}

      {paused && !showWiki && showSettings && (
        <Settings
          value={seedText}
          onChange={setSeedText}
          onClose={() => setShowSettings(false)}
          onConfirm={() => {
            const s = resolveSeed(seedText);
            saveSeed(seedText);
            setStartSeed(s);
            setShowSettings(false);
            engineRef.current?.reseed(s);
            resume();
          }}
          confirmLabel="应用并重置世界"
          binds={binds}
          onBinds={(b) => {
            setBinds(b);
            engineRef.current?.setBinds(b);
          }}
        />
      )}
    </div>
  );
}
