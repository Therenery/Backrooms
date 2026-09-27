export type Action =
  | 'forward'
  | 'back'
  | 'left'
  | 'right'
  | 'run'
  | 'jump'
  | 'eyes'
  | 'use'
  | 'flashlight'
  | 'slot1'
  | 'slot2'
  | 'slot3'
  | 'slot4'
  | 'slot5';

export const ACTIONS: Action[] = [
  'forward',
  'back',
  'left',
  'right',
  'run',
  'jump',
  'eyes',
  'use',
  'flashlight',
  'slot1',
  'slot2',
  'slot3',
  'slot4',
  'slot5',
];

export const ACTION_LABEL: Record<Action, string> = {
  forward: '前进',
  back: '后退',
  left: '左移',
  right: '右移',
  run: '奔跑',
  jump: '跳跃',
  eyes: '闭眼',
  use: '使用物品',
  flashlight: '手电筒',
  slot1: '物品栏 1',
  slot2: '物品栏 2',
  slot3: '物品栏 3',
  slot4: '物品栏 4',
  slot5: '物品栏 5',
};

export const DEFAULT_BINDS: Record<Action, string> = {
  forward: 'KeyW',
  back: 'KeyS',
  left: 'KeyA',
  right: 'KeyD',
  run: 'ShiftLeft',
  jump: 'Space',
  eyes: 'KeyE',
  use: 'KeyF',
  flashlight: 'KeyT',
  slot1: 'Digit1',
  slot2: 'Digit2',
  slot3: 'Digit3',
  slot4: 'Digit4',
  slot5: 'Digit5',
};

const STORAGE = 'backrooms.binds';

export function codeLabel(code: string): string {
  const map: Record<string, string> = {
    Space: 'SPACE',
    ShiftLeft: 'LSHIFT',
    ShiftRight: 'RSHIFT',
    ControlLeft: 'LCTRL',
    ControlRight: 'RCTRL',
    AltLeft: 'LALT',
    AltRight: 'RALT',
    Mouse0: 'LMB',
    Mouse1: 'RMB',
    Mouse2: 'MMB',
    ArrowUp: '↑',
    ArrowDown: '↓',
    ArrowLeft: '←',
    ArrowRight: '→',
  };
  if (map[code]) return map[code];
  if (code.startsWith('Key')) return code.slice(3);
  if (code.startsWith('Digit')) return code.slice(5);
  return code.replace(/^Key/, '').toUpperCase();
}

export function loadBinds(): Record<Action, string> {
  const out = { ...DEFAULT_BINDS };
  try {
    const raw = localStorage.getItem(STORAGE);
    if (!raw) return out;
    const parsed = JSON.parse(raw) as Partial<Record<Action, string>>;
    for (const a of ACTIONS) {
      if (typeof parsed[a] === 'string') out[a] = parsed[a] as string;
    }
  } catch {
    /* ignore */
  }
  return out;
}

export function saveBinds(b: Record<Action, string>) {
  try {
    localStorage.setItem(STORAGE, JSON.stringify(b));
  } catch {
    /* ignore */
  }
}

export function assignBind(
  binds: Record<Action, string>,
  action: Action,
  code: string,
): Record<Action, string> {
  const next = { ...binds };
  for (const a of ACTIONS) {
    if (a !== action && next[a] === code) next[a] = binds[action];
  }
  next[action] = code;
  return next;
}
