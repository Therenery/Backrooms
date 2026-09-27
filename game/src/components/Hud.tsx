import type { EngineState } from '../game/engine';

interface Props {
  state: EngineState;
}

function BottleIcon({ dim, tint }: { dim: boolean; tint?: string }) {
  const liquid = tint === 'pain' ? 'rgba(214,64,84,0.72)' : tint === 'super' ? 'rgba(196,228,255,0.8)' : 'rgba(246,231,190,0.7)';
  const stroke = tint === 'pain' ? 'rgba(236,120,130,0.9)' : tint === 'super' ? 'rgba(226,244,255,0.95)' : 'rgba(246,235,200,0.9)';
  return (
    <svg width="16" height="28" viewBox="0 0 13 26">
      <path
        d="M5 1h3v4.4l2.2 2.6c.5.6.8 1.4.8 2.2V23a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V10.2c0-.8.3-1.6.8-2.2L5 5.4V1Z"
        fill={dim ? 'rgba(255,255,255,0.05)' : tint === 'pain' ? 'rgba(214,64,84,0.22)' : 'rgba(246,235,200,0.32)'}
        stroke={dim ? 'rgba(255,255,255,0.14)' : stroke}
        strokeWidth="1"
      />
      {!dim && <rect x="3.2" y="13" width="6.6" height="10.4" rx="1.4" fill={liquid} />}
    </svg>
  );
}

function FlashIcon({ on }: { on: boolean }) {
  return (
    <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke={on ? '#ffe9a8' : 'rgba(255,255,255,0.55)'} strokeWidth="1.6">
      <path d="M9 2h6v4l2 3v9a2 2 0 0 1-2 2H9a2 2 0 0 1-2-2V9l2-3V2Z" />
      <circle cx="12" cy="14" r="2.2" fill={on ? '#ffe9a8' : 'none'} />
    </svg>
  );
}

export default function Hud({ state }: Props) {
  const { clip, anchor, sanity, softNear, almond, flashlightOn, selected } = state;
  const mad = (1 - sanity) ** 2;
  const R = 15;
  const C = 2 * Math.PI * R;
  const inv = state.inv;
  const waterTotal = almond + inv.super + inv.pain;
  // 槽位与引擎 useSelected 一一对应：0 手电 1 饮水 2 火盐 3 皇家口粮 4 驱笑剂
  const slots: { kind: 'flash' | 'water' | 'salt' | 'royal' | 'gig'; dim?: boolean; count?: number }[] = [
    { kind: 'flash' },
    { kind: 'water', dim: waterTotal <= 0, count: waterTotal },
    { kind: 'salt', dim: inv.salt <= 0, count: inv.salt },
    { kind: 'royal', dim: inv.royal <= 0, count: inv.royal },
    { kind: 'gig', dim: inv.giggler <= 0, count: inv.giggler },
  ];

  return (
    <div className="pointer-events-none absolute inset-0 z-20 select-none">
      <div className="absolute inset-0 opacity-[0.04] grain" />
      <div className="absolute inset-0 opacity-28 scanlines" />
      <div className="absolute inset-0 vignette" style={{ opacity: 0.48 + (1 - anchor) * 0.28 + mad * 0.5 }} />

      {flashlightOn && !state.eyesClosed && (
        <div
          className="absolute inset-0"
          style={{
            background:
              'radial-gradient(ellipse 42% 36% at 50% 46%, rgba(255,241,200,0.07) 0%, transparent 62%)',
            mixBlendMode: 'screen',
          }}
        />
      )}

      {mad > 0.02 && (
        <div
          className="absolute inset-0 mix-blend-screen"
          style={{
            opacity: Math.min(0.6, mad * 1.5),
            background:
              'repeating-linear-gradient(0deg, rgba(255,40,40,0.07) 0px, rgba(40,90,255,0.07) 3px, transparent 4px, transparent 11px)',
          }}
        />
      )}

      <div
        className="absolute inset-0 transition-opacity duration-200"
        style={{
          opacity: clip,
          background:
            'radial-gradient(ellipse at center, rgba(255,255,255,0.05) 0%, rgba(0,0,0,0) 35%, rgba(10,8,4,0.85) 100%)',
        }}
      />

      <div className="absolute left-1/2 top-1/2 -translate-x-1/2 -translate-y-1/2">
        {clip > 0.04 ? (
          <svg width="76" height="76" viewBox="0 0 40 40" className="-rotate-90">
            <circle cx="20" cy="20" r={R} fill="none" stroke="rgba(255,255,255,0.12)" strokeWidth="1.4" />
            <circle
              cx="20"
              cy="20"
              r={R}
              fill="none"
              stroke="rgba(255,255,255,0.9)"
              strokeWidth="1.4"
              strokeDasharray={C}
              strokeDashoffset={C * (1 - clip)}
              strokeLinecap="round"
            />
          </svg>
        ) : (
          <div
            className="h-[3px] w-[3px] rounded-full bg-white/60 transition-all duration-300"
            style={{
              opacity: 0.22 + softNear * 0.75,
              boxShadow: `0 0 ${6 + softNear * 22}px ${1 + softNear * 6}px rgba(255,255,255,${0.1 + softNear * 0.25})`,
            }}
          />
        )}
      </div>

      <div className="absolute bottom-7 left-8">
        <svg width="46" height="46" viewBox="0 0 40 40" className="-rotate-90">
          <circle cx="20" cy="20" r={R} fill="none" stroke="rgba(255,255,255,0.07)" strokeWidth="1.6" />
          <circle
            cx="20"
            cy="20"
            r={R}
            fill="none"
            stroke={sanity > 0.5 ? 'rgba(235,228,200,0.6)' : sanity > 0.25 ? 'rgba(226,170,110,0.75)' : 'rgba(214,96,80,0.9)'}
            strokeWidth="1.6"
            strokeDasharray={C}
            strokeDashoffset={C * (1 - sanity)}
            strokeLinecap="round"
            className={sanity < 0.3 ? 'slow-pulse' : ''}
          />
        </svg>
      </div>

      {/* 物品栏 */}
      <div className="absolute bottom-7 left-1/2 flex -translate-x-1/2 items-end gap-1.5">
        {slots.map((slot, i) => {
          const active = selected === i;
          return (
            <div
              key={i}
              className="relative flex h-12 w-12 items-center justify-center"
              style={{
                border: active ? '1px solid rgba(232,220,174,0.85)' : '1px solid rgba(255,255,255,0.12)',
                background: active ? 'rgba(20,18,12,0.72)' : 'rgba(8,8,6,0.55)',
                boxShadow: active ? '0 0 18px rgba(232,220,174,0.18)' : 'none',
              }}
            >
              {slot.kind === 'flash' && <FlashIcon on={flashlightOn} />}
              {slot.kind === 'water' && <BottleIcon dim={!!slot.dim} tint={state.waterKind} />}
              {slot.count !== undefined && slot.count > 0 && (
                <span className="font-mono2 absolute bottom-0.5 right-1 text-[9px] text-[#f0e6bd]/80">×{slot.count}</span>
              )}
              {slot.kind === 'salt' && (
                <span className={slot.dim ? 'opacity-35' : ''} title="火盐：捏碎即爆，投掷引爆，也可能在你手里先炸">
                  <svg width="18" height="18" viewBox="0 0 20 20"><path d="M10 1 17 8 12 19 4 16 2 7Z" fill="rgba(255,106,44,0.5)" stroke="#ff8a4a" strokeWidth="1" /></svg>
                </span>
              )}
              {slot.kind === 'royal' && (
                <span className={slot.dim ? 'opacity-35' : ''} title="皇家口粮：一勺三顿饭；吃过的都还想吃">
                  <svg width="18" height="16" viewBox="0 0 20 18"><rect x="2" y="4" width="16" height="12" rx="1.5" fill="rgba(246,242,230,0.75)" stroke="rgba(180,170,140,0.9)" /><path d="M2 7h16" stroke="rgba(140,130,100,0.8)" /></svg>
                </span>
              )}
              {slot.kind === 'gig' && (
                <span className={slot.dim ? 'opacity-35' : ''} title="驱笑剂：60 秒内，笑的生物恨你">
                  <svg width="14" height="20" viewBox="0 0 14 20"><rect x="3" y="6" width="8" height="13" rx="2" fill="rgba(242,164,192,0.7)" stroke="#f2a4c0" /><rect x="5" y="2" width="4" height="4" fill="rgba(242,164,192,0.4)" stroke="#f2a4c0" /></svg>
                </span>
              )}
              {flashlightOn && slot.kind === 'flash' && (
                <span className="absolute left-1 top-1 h-1.5 w-1.5 rounded-full bg-[#ffe9a8] shadow-[0_0_6px_#ffe9a8]" />
              )}
              <span className="font-mono2 absolute -bottom-4 left-1/2 -translate-x-1/2 text-[8px] tracking-widest text-white/25">
                {i + 1}
              </span>
            </div>
          );
        })}
      </div>

      {state.convert > 0.01 && (
        <div className="absolute left-1/2 top-[16%] -translate-x-1/2 text-center">
          <div className="font-mono2 mb-1 text-[10px] tracking-[0.35em] text-[#ffe27a] drop-shadow-[0_0_8px_rgba(255,226,122,0.5)]">
            它 把 手 臂 贴 在 了 你 脸 上 =)
          </div>
          <div className="mx-auto h-[3px] w-52 bg-white/10">
            <div className="h-full bg-[#ffe27a] transition-[width] duration-150" style={{ width: `${state.convert * 100}%` }} />
          </div>
          <div className="font-mono2 mt-1 text-[8px] tracking-[0.2em] text-white/40">挣开：拉开距离 · 或给它一拳（LMB）</div>
        </div>
      )}

      {state.pain > 0 && (
        <div className="absolute right-8 top-8 text-right">
          <div className="font-mono2 text-[9px] tracking-[0.3em] text-[#e0596a]">LIQUID PAIN — 液态痛苦</div>
          <div className={'font-mono2 mt-1 text-[15px] text-[#ff8a96] ' + (state.pain < 0.33 ? 'slow-pulse' : '')}>
            {String(Math.floor((state.pain * 210) / 60)).padStart(2, '0')}:
            {String(Math.floor(state.pain * 210) % 60).padStart(2, '0')}
          </div>
          <div className="font-mono2 mt-0.5 text-[8px] tracking-[0.2em] text-white/35">正典：摄入后约3小时——已按本作缩放</div>
        </div>
      )}

      <div className="absolute bottom-0 left-0 h-[2px] w-full bg-white/5">
        <div
          className="h-full bg-gradient-to-r from-transparent via-white/40 to-white/10 transition-[width] duration-200"
          style={{ width: `${anchor * 100}%` }}
        />
      </div>

      <div
        className="absolute inset-0 bg-black transition-opacity duration-150"
        style={{ opacity: state.eyesClosed ? 0.94 : 0 }}
      />
    </div>
  );
}
