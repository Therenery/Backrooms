import { useState } from 'react';
import { BatteryCharging, BatteryWarning, X } from 'lucide-react';
import { ENTITY_WIKI, LEVEL_WIKI, LICENSE_NOTE, OBJECT_WIKI, type WikiEntry } from '../game/wiki';

// Object 93 —— "后室第一台便携式数字计算机"。
// 你拿它读 wiki。正典设定：电池撑不了几分钟，用完得合盖充电。
type Tab = 'level' | 'entities' | 'objects' | 'license';

function Page({ e }: { e: WikiEntry }) {
  return (
    <article className="mb-5 border-b border-[#3a3f2c] pb-5 last:border-0">
      <h3 className="font-mono2 mb-1 text-[13px] tracking-[0.12em] text-[#cfe3a8]">{e.title}</h3>
      <a
        className="font-mono2 mb-2 block text-[9px] tracking-[0.15em] text-[#6b7a52] hover:text-[#9fb877]"
        href={e.url}
        target="_blank"
        rel="noreferrer"
      >
        SOURCE: {e.source} ↗
      </a>
      <p className="whitespace-pre-line text-[12px] leading-[1.9] text-[#b8c4a0]">{e.text}</p>
    </article>
  );
}

export default function Wiki({
  levelId,
  battery,
  onClose,
}: {
  levelId: string;
  battery: number;
  onClose: () => void;
}) {
  const [tab, setTab] = useState<Tab>('level');
  const dead = battery <= 0.5;
  const dim = battery < 25;

  return (
    <div className="absolute inset-0 z-50 flex items-center justify-center bg-black/85 p-4 backdrop-blur-[3px]">
      <div
        className="relative flex max-h-[92vh] w-full max-w-3xl flex-col border-[10px] border-[#2c2f28] bg-[#0e1108] shadow-[0_0_80px_rgba(0,0,0,0.9)]"
        style={{ borderRadius: 14, opacity: dim ? 0.72 : 1, filter: dim ? 'brightness(0.75)' : undefined }}
      >
        {/* 外壳细节 */}
        <div className="pointer-events-none absolute inset-0 z-10 scanlines opacity-40" />
        <div className="flex items-center gap-3 border-b border-[#2f3524] bg-[#171a10] px-4 py-2">
          <span className="font-mono2 text-[10px] tracking-[0.3em] text-[#8ea860]">
            P.D.C. — OBJECT 93 <span className="text-[#556040]">/ BRC 1971</span>
          </span>
          <span className="ml-auto flex items-center gap-1">
            {dead ? <BatteryWarning size={13} className="text-[#c0563a]" /> : <BatteryCharging size={13} className="text-[#8ea860]" />}
            <span className="font-mono2 text-[9px] text-[#6b7a52]">{Math.round(battery)}%</span>
            <span className="ml-2 inline-block h-[7px] w-16 border border-[#3d452c]">
              <span className="block h-full bg-[#8ea860] transition-all" style={{ width: `${battery}%` }} />
            </span>
          </span>
          <button onClick={onClose} className="ml-3 text-[#6b7a52] transition-colors hover:text-[#e8dcae]" title="合盖（TAB）">
            <X size={15} />
          </button>
        </div>

        {dead ? (
          <div className="flex min-h-[320px] flex-col items-center justify-center gap-3 p-8 text-center">
            <p className="font-mono2 text-[11px] tracking-[0.25em] text-[#c0563a]">[ BATTERY DEPLETED ]</p>
            <p className="text-[11px] leading-relaxed text-[#6b7a52]">
              正典设定：这台机器的电池"不足以支撑长时间使用"。
              <br />
              合上盖子（TAB），带着它回灯下待一会儿——它会充电。大概。
            </p>
            <button
              onClick={onClose}
              className="font-mono2 mt-2 border border-[#3d452c] px-6 py-2 text-[10px] tracking-[0.3em] text-[#8ea860] hover:bg-[#8ea860] hover:text-[#0e1108]"
            >
              合 盖
            </button>
          </div>
        ) : (
          <>
            <div className="flex gap-1 border-b border-[#2f3524] bg-[#12150c] px-3 pt-2">
              {(
                [
                  ['level', '本层'],
                  ['entities', '实体'],
                  ['objects', '物品'],
                  ['license', '许可'],
                ] as [Tab, string][]
              ).map(([k, label]) => (
                <button
                  key={k}
                  onClick={() => setTab(k)}
                  className={
                    'font-mono2 px-4 py-2 text-[10px] tracking-[0.25em] transition-colors ' +
                    (tab === k
                      ? 'border border-b-0 border-[#3d452c] bg-[#0e1108] text-[#cfe3a8]'
                      : 'text-[#556040] hover:text-[#8ea860]')
                  }
                >
                  {label}
                </button>
              ))}
            </div>
            <div className="min-h-0 flex-1 overflow-y-auto px-6 py-5">
              {tab === 'level' && (
                <Page
                  e={
                    LEVEL_WIKI[levelId] ?? {
                      title: levelId,
                      source: 'backrooms-wiki',
                      url: 'http://backrooms-wiki.wikidot.com',
                      text: '该页在本机缓存中不存在。RAM 不足是设计问题，别怪你（Object 93 正文）。',
                    }
                  }
                />
              )}
              {tab === 'entities' && ENTITY_WIKI.map((e) => <Page key={e.title} e={e} />)}
              {tab === 'objects' && OBJECT_WIKI.map((e) => <Page key={e.title} e={e} />)}
              {tab === 'license' && (
                <div className="flex min-h-[280px] flex-col items-center justify-center gap-6 text-center">
                  <p className="whitespace-pre-line text-[11px] leading-[2] text-[#8ea860]">{LICENSE_NOTE}</p>
                  <p className="font-mono2 text-[9px] tracking-[0.3em] text-[#556040]">
                    WIKI 原文以 Wikidot 页面为准 — 本面板只做窗口，不做改写。
                  </p>
                </div>
              )}
            </div>
            <div className="border-t border-[#2f3524] bg-[#171a10] px-4 py-1.5">
              <p className="font-mono2 text-[9px] tracking-[0.2em] text-[#556040]">
                TAB 合盖 · 电池在读的时候持续下降（正典）· 本层条目随你所在层自动切换
              </p>
            </div>
          </>
        )}
      </div>
    </div>
  );
}
