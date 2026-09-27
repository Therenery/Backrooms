// 层的定义。没有文本，没有旁白。只有材质、光、声音和密度。
//
// 层名与进出方式对齐 backrooms-wiki.wikidot.com（Wikidot 正典）：
//   每一层的 exits = wiki "Exits" 段落里、我们能实现的 no-clip 去向；
//   wiki 里靠"门/电梯/楼梯"的通道，一律实现为"贴图没贴好的墙/地面" —— 本游戏没有门。
//   标注 [canon] 的有原文依据；[推断] 的是原文未能直接核实、按主群邻接关系保守处理。
export type Surface = 'carpet' | 'concrete' | 'tile' | 'wallpaper' | 'void' | 'damp' | 'garage';
export type Layout = 'maze' | 'garage' | 'corridor' | 'city';

export type ItemKind = 'salt' | 'royal' | 'pain' | 'super' | 'giggler';
export interface ItemChances { salt?: number; royal?: number; pain?: number; super?: number; giggler?: number; }

export interface EntityDef {
  kind: 'distant' | 'still' | 'drifting' | 'reflection' | 'smiler' | 'chaser' | 'partygoer' | 'duller' | 'jerry' | 'animation' | 'none';
  chance: number;
  tint: string;
  scale: number;
}

export interface ExitLink {
  idx: number; // 目标层在 LEVELS 里的下标
  w: number; // 权重
}

export interface LevelDef {
  id: string;
  name: string; // 仅用于标题页/设置页展示，游戏内不出现任何文字
  sub: string;
  layout: Layout;
  surface: Surface;
  floorSurface?: Surface;
  tearChance: number; // 每次生成检定时出现切出点的概率
  wallColor: number;
  floorColor: number;
  ceilColor: number;
  fogColor: number;
  fogDensity: number;
  cell: number;
  wallHeight: number;
  density: number;
  softChance: number;
  almondChance: number;
  lightChance: number;
  lightColor: number;
  lightIntensity: number;
  ambient: number;
  flicker: number;
  sanityDrain: number;
  hum: { freq: number; type: OscillatorType; gain: number; noise: number };
  entity: EntityDef;
  water: number;
  noFlash?: boolean; // [canon] Level 6：任何光源在这层不起作用
  silence?: boolean; // [canon] Level 6：隔音室般的死寂 + 幻听
  calmWater?: boolean; // [canon] Level 37：Epsom 盐水，泡着回理智
  pipes?: boolean; // [canon] Level 1/2：头顶管道随机传来金属敲击声
  safeLight?: boolean; // [canon] Level !：灯下的安全点，追你的东西不敢进
  purple?: boolean; // [canon] Level 3：周期性"紫化"（purpification）
  halluc?: boolean; // [canon] Level 5：耳语、拍肩、画里的注视
  noCeil?: boolean; // 露天（城市/洞穴顶部）
  biasFloor?: boolean; // [canon] Level 8：主要出路是"掉下去"（floor no-clip）
  hub?: boolean; // [canon] Level 11：非正式枢纽层，切出点通向所有层
  // [canon] "步行式"出口：靠走而不是靠 glitch —— 见各层原文
  travel?: { to: number; meters: number; cue: 'signs' | 'waves' };
  exits?: ExitLink[];
  wheat?: boolean; // Level 10：金色的"水位"其实是麦浪
  toon?: boolean; // Level 94：定格动画的抖帧渲染
  dayNight?: boolean; // Level 94：昼夜循环，夜里才"放映"
  doors?: boolean; // The Hub：标着楼层号的门是唯一正典通道
  recovers?: boolean; // Hub：灯永远亮，理智缓慢自愈
  funMusic?: boolean; // Level Fun：派对风琴小曲（跑调版）
  grade?: string; // 各层的"调色"（CSS filter），写实为主、94 例外
  items?: ItemChances; // 该层能刷出的物品及权重（canon 出处见各页）
  extraEntity?: { kind: EntityDef['kind']; chance: number }; // 第二种群（如 L1 的 Jerry）
}

// 下标即层号映射：0,1,2,3,4,5,6,7,8,9,11,37,188,!
export const LEVELS: LevelDef[] = [
  {
    // [canon] Level 0 "The Lobby"：单调的黄色房间、湿地毯、永不停歇的荧蜂鸣。
    // 出口：no-clip 穿过墙/天花板到 1；踩有裂缝的地面到更深处。极罕见的发红 glitch → !
    id: 'L0',
    name: '0',
    sub: '黄色的房间',
    layout: 'maze',
    tearChance: 0.5,
    surface: 'carpet',
    wallColor: 0xd8c98a,
    floorColor: 0xbfae72,
    ceilColor: 0xe4d79c,
    fogColor: 0xc8b87e,
    fogDensity: 0.05,
    cell: 4.2,
    wallHeight: 2.9,
    density: 0.4,
    softChance: 0.085,
    almondChance: 0.07,
    lightChance: 0.33,
    lightColor: 0xfff2c0,
    lightIntensity: 3.2,
    ambient: 0.55,
    flicker: 0.35,
    sanityDrain: 1,
    hum: { freq: 108, type: 'sawtooth', gain: 0.035, noise: 0.012 },
    entity: { kind: 'distant', chance: 0.35, tint: '#3b3522', scale: 1.9 },
    water: 0,
    exits: [
      { idx: 1, w: 0.86 },
      { idx: 13, w: 0.14 }, // 发红的墙 → Level !
    ],
  },
  {
    // [canon] Level 1 "The Habitable Zone"：废弃停车场+混凝土，头顶管道随机敲击声，
    // 地面上有零散的水洼。进这层的正统方式就是"盯着闪烁的墙 no-clip 进来"。
    id: 'L1',
    name: '1',
    sub: '可居区',
    layout: 'garage',
    tearChance: 0.55,
    surface: 'concrete',
    floorSurface: 'garage',
    wallColor: 0x9a9a94,
    floorColor: 0x5e5e5a,
    ceilColor: 0x6a6a66,
    fogColor: 0x4a4a47,
    fogDensity: 0.03,
    cell: 8,
    wallHeight: 3.3,
    density: 0.28,
    softChance: 0.07,
    almondChance: 0.09,
    lightChance: 0.16,
    lightColor: 0xc9d6e0,
    lightIntensity: 4.4,
    ambient: 0.36,
    flicker: 0.14,
    sanityDrain: 1.35,
    hum: { freq: 62, type: 'triangle', gain: 0.05, noise: 0.022 },
    entity: { kind: 'still', chance: 0.34, tint: '#20242a', scale: 2.6 },
    water: 0,
    pipes: true,
    items: { salt: 0.05 },
    extraEntity: { kind: 'jerry', chance: 0.5 },
    exits: [{ idx: 2, w: 1 }], // [主群邻接] no-clip 闪烁的墙 → 2
  },
  {
    // [canon] Level 2 "Pipe Dreams"：管道迷宫。wiki 明确：Level 4 的入口之一是
    // "在 Level 2 找到一扇没锁的门"——我们把它实现成：某些切出点长在这类门面附近。
    id: 'L2',
    name: '2',
    sub: '管道',
    layout: 'maze',
    tearChance: 0.5,
    surface: 'damp',
    wallColor: 0x5c6357,
    floorColor: 0x3e443c,
    ceilColor: 0x474d43,
    fogColor: 0x2c322c,
    fogDensity: 0.1,
    cell: 2.9,
    wallHeight: 2.4,
    density: 0.52,
    softChance: 0.075,
    almondChance: 0.05,
    lightChance: 0.2,
    lightColor: 0xffd9a0,
    lightIntensity: 2.0,
    ambient: 0.18,
    flicker: 0.55,
    sanityDrain: 1.8,
    hum: { freq: 84, type: 'square', gain: 0.03, noise: 0.045 },
    entity: { kind: 'smiler', chance: 0.3, tint: '#12100e', scale: 1.4 }, // [canon] 这层黑暗、有笑脸者
    water: 0,
    pipes: true,
    exits: [
      { idx: 3, w: 0.65 },
      { idx: 4, w: 0.35 }, // "没锁的门" → 4 [canon]
    ],
  },
  {
    // [canon] Level 3 "Electrical Station"：漆黑的电线隧道 → 越往里越"紫化"。
    // 出口主要是电梯/步行 → Level 4。（电梯 = 发紫的贴图错位面，本游戏没有门。）
    id: 'L3',
    name: '3',
    sub: '电站',
    layout: 'maze',
    tearChance: 0.55,
    surface: 'concrete',
    wallColor: 0x33363d,
    floorColor: 0x24262b,
    ceilColor: 0x2b2e34,
    fogColor: 0x14151c,
    fogDensity: 0.13,
    cell: 3.6,
    wallHeight: 3.1,
    density: 0.44,
    softChance: 0.07,
    almondChance: 0.05,
    lightChance: 0.1,
    lightColor: 0xcfd6e8,
    lightIntensity: 2.2,
    ambient: 0.1,
    flicker: 0.75,
    sanityDrain: 1.5,
    hum: { freq: 120, type: 'square', gain: 0.03, noise: 0.038 },
    entity: { kind: 'drifting', chance: 0.3, tint: '#17142a', scale: 1.7 }, // Clump 类 [canon]
    water: 0,
    purple: true,
    items: { salt: 0.1, royal: 0.07, pain: 0.05, super: 0.05, giggler: 0.06 },
    extraEntity: { kind: 'jerry', chance: 0.25 }, // 传说 L3 也偶见蓝鸟
    exits: [
      { idx: 4, w: 0.85 },
      { idx: 2, w: 0.15 },
    ],
  },
  {
    // [canon] Level 4 "Abandoned Office"：空得几乎没家具的办公楼层，全找杏仁水的地方
    // （饮水机/售货机/喷泉）。出口：办公室式的楼梯/电梯 → 5、6，偶尔回 3。
    // wiki 原话："和所有后室出口一样，一旦失去视线它们就可能消失"——
    // 所以这里的切出点生命周期更短、消失更随机。
    id: 'L4',
    name: '4',
    sub: '空办公室',
    layout: 'maze',
    tearChance: 0.5,
    surface: 'wallpaper',
    floorSurface: 'carpet',
    wallColor: 0xcfc9b4,
    floorColor: 0x8f8a78,
    ceilColor: 0xd9d4c2,
    fogColor: 0xb0aa92,
    fogDensity: 0.045,
    cell: 4.6,
    wallHeight: 2.75,
    density: 0.34,
    softChance: 0.09,
    almondChance: 0.16, // [canon] 杏仁水出现频率最高的一层
    lightChance: 0.55,
    lightColor: 0xf4f8ff,
    lightIntensity: 2.8,
    ambient: 0.62,
    flicker: 0.18,
    sanityDrain: 0.7,
    hum: { freq: 100, type: 'sine', gain: 0.026, noise: 0.01 },
    entity: { kind: 'distant', chance: 0.16, tint: '#3a3a36', scale: 1.8 }, // 几乎无实体 [canon]
    water: 0,
    items: { royal: 0.05, super: 0.06 },
    exits: [
      { idx: 5, w: 0.46 },
      { idx: 6, w: 0.32 },
      { idx: 3, w: 0.14 },
      { idx: 16, w: 0.08 }, // "有人告诉你 4 层的这块地板很友善 =)" —— 是的，那是诱饵
    ],
  },
  {
    // [canon] Level 5 "Terror Hotel"：1930s 无限酒店。红木+金箔壁纸，老式留声机爵士，
    // 耳语/拍肩/画里的眼睛；锅炉房通往 Level 6。干净得反常。
    id: 'L5',
    name: '5',
    sub: '恐怖酒店',
    layout: 'maze',
    tearChance: 0.45,
    surface: 'wallpaper',
    floorSurface: 'carpet',
    wallColor: 0x6b2c28,
    floorColor: 0x3c1a18,
    ceilColor: 0x8a6a3c,
    fogColor: 0x4a2a24,
    fogDensity: 0.06,
    cell: 4.0,
    wallHeight: 3.2,
    density: 0.42,
    softChance: 0.08,
    almondChance: 0.06,
    lightChance: 0.4,
    lightColor: 0xffd9a8,
    lightIntensity: 2.6,
    ambient: 0.4,
    flicker: 0.22,
    sanityDrain: 1.2,
    hum: { freq: 96, type: 'triangle', gain: 0.03, noise: 0.02 },
    entity: { kind: 'duller', chance: 0.45, tint: '#241010', scale: 2.0 },
    water: 0,
    halluc: true,
    exits: [
      { idx: 6, w: 0.7 }, // 锅炉房 → 6 [canon]
      { idx: 4, w: 0.3 },
    ],
  },
  {
    // [canon] Level 6 "Lights Out"：全黑；任何光源不起作用；隔音般的死寂+幻听；
    // "没有发现实体，但很少有人走出来"。出口：听见海浪声的方向一直走 → 楼梯下 → Level 7。
    id: 'L6',
    name: '6',
    sub: '熄灯',
    layout: 'maze',
    tearChance: 0.18, // 这层的切出点稀少——正统出路是"走"
    surface: 'concrete',
    wallColor: 0x2c2e31,
    floorColor: 0x1f2124,
    ceilColor: 0x181a1d,
    fogColor: 0x050608,
    fogDensity: 0.34,
    cell: 2.6,
    wallHeight: 2.35,
    density: 0.62,
    softChance: 0.05,
    almondChance: 0.045,
    lightChance: 0,
    lightColor: 0x000000,
    lightIntensity: 0,
    ambient: 0.0,
    flicker: 0,
    sanityDrain: 1.7,
    hum: { freq: 40, type: 'sine', gain: 0.003, noise: 0.0015 },
    entity: { kind: 'none', chance: 0, tint: '#000000', scale: 1 },
    water: 0,
    noFlash: true,
    silence: true,
    travel: { to: 7, meters: 220, cue: 'waves' }, // [canon] 循海浪声
  },
  {
    // [canon] Level 7 "Thalassophobia"：淹没的黑暗大厅，深到胸口的水，
    // 恐惧不在实体而在"水下面是什么"。
    id: 'L7',
    name: '7',
    sub: '深海恐惧',
    layout: 'maze',
    tearChance: 0.45,
    surface: 'tile',
    wallColor: 0x3c5558,
    floorColor: 0x223135,
    ceilColor: 0x31474b,
    fogColor: 0x122026,
    fogDensity: 0.11,
    cell: 4.8,
    wallHeight: 3.8,
    density: 0.3,
    softChance: 0.07,
    almondChance: 0.05,
    lightChance: 0.12,
    lightColor: 0x9fd0e0,
    lightIntensity: 2.2,
    ambient: 0.14,
    flicker: 0.3,
    sanityDrain: 1.45,
    hum: { freq: 52, type: 'sine', gain: 0.02, noise: 0.05 },
    entity: { kind: 'none', chance: 0, tint: '#0c1418', scale: 2.2 }, // [推断] 危险来自水本身
    water: 1.45,
    exits: [
      { idx: 8, w: 0.6 }, // [推断] 游向"隧道尽头" → 洞穴群
      { idx: 11, w: 0.4 }, // 浅水相连 → 37
    ],
  },
  {
    // [canon] Level 8 "Cave Systems"：潮湿的岩石洞穴，无顶。
    // wiki 原文：进入 Level 9 的主要方式 = "在 Level 8 随机掉穿地板"。
    // → 这层的切出点大量长在地面，且踩上地面型切出点判定放宽。
    id: 'L8',
    name: '8',
    sub: '洞穴系统',
    layout: 'maze',
    tearChance: 0.5,
    surface: 'damp',
    floorSurface: 'concrete',
    wallColor: 0x4a4640,
    floorColor: 0x35322d,
    ceilColor: 0x2b2925,
    fogColor: 0x1d1c19,
    fogDensity: 0.1,
    cell: 3.1,
    wallHeight: 2.6,
    density: 0.55,
    softChance: 0.05,
    almondChance: 0.06,
    lightChance: 0.05,
    lightColor: 0xe8d8b0,
    lightIntensity: 1.6,
    ambient: 0.1,
    flicker: 0.4,
    sanityDrain: 1.2,
    hum: { freq: 46, type: 'sine', gain: 0.016, noise: 0.05 },
    entity: { kind: 'smiler', chance: 0.34, tint: '#100f0c', scale: 1.5 }, // [canon] 洞穴有笑脸者
    water: 0,
    noCeil: true,
    biasFloor: true,
    exits: [
      { idx: 9, w: 0.7 }, // [canon] "掉穿地板" → 9
      { idx: 4, w: 0.3 },
    ],
  },
  {
    // [canon] Level 9 "The Suburbs"：永夜的郊区，枯树，"Level 6 的上头版"——
    // 对心智的侵蚀极强（"脑子里像电视雪花"）。出口：跟着带箭头的路牌走
    // "100~200 英里" → Level 11。这层的切出点反而罕见（wiki 没把 no-clip 当主路）。
    id: 'L9',
    name: '9',
    sub: '郊区',
    layout: 'city',
    tearChance: 0.2,
    surface: 'concrete',
    floorSurface: 'garage',
    wallColor: 0x55504a,
    floorColor: 0x30322f,
    ceilColor: 0x1a1c20,
    fogColor: 0x16181d,
    fogDensity: 0.055,
    cell: 5.2,
    wallHeight: 2.2,
    density: 0.5, // 房屋密度
    softChance: 0.04,
    almondChance: 0.05,
    lightChance: 0.1,
    lightColor: 0xcfd8e6,
    lightIntensity: 3.0,
    ambient: 0.16,
    flicker: 0.45,
    sanityDrain: 1.75,
    hum: { freq: 38, type: 'sine', gain: 0.012, noise: 0.03 },
    entity: { kind: 'distant', chance: 0.4, tint: '#141312', scale: 2.0 },
    water: 0,
    noCeil: true,
    halluc: true,
    travel: { to: 10, meters: 340, cue: 'signs' }, // [canon] 跟路牌走（里程按比例缩放）
    exits: [{ idx: 14, w: 0.2 }], // 走进一小片颜色不对的麦子 → L10
  },
  {
    // [canon] Level 11 "The City That Never Sleeps"：空城，Class 2，安全、实体少。
    // wiki 原话：结构"更像高墙而不是建筑"、1/3 楼体不可摧毁不可进入、
    // 门窗是"黑曜石般的镜子"；物资在无人注视时靠 no-clip 流动；
    // "后室的非正式枢纽"——本层切出点通向任意层；商店 stocked，杏仁水充足。
    id: 'L11',
    name: '11',
    sub: '不夜城',
    layout: 'city',
    tearChance: 0.42,
    surface: 'concrete',
    floorSurface: 'garage',
    wallColor: 0x3c4046,
    floorColor: 0x2a2c30,
    ceilColor: 0x2a2e36,
    fogColor: 0x252a38,
    fogDensity: 0.024,
    cell: 5.5,
    wallHeight: 11,
    density: 0.62, // 楼体密度
    softChance: 0.03,
    almondChance: 0.14, // [canon] 商店永远有货，"补给再走"
    lightChance: 0.42,
    lightColor: 0xbfd0e8,
    lightIntensity: 3.4,
    ambient: 0.3,
    flicker: 0.1,
    sanityDrain: 0.22, // Class 2 安全层：理智缓慢自愈在下方代码里
    hum: { freq: 58, type: 'sine', gain: 0.016, noise: 0.02 },
    entity: { kind: 'distant', chance: 0.14, tint: '#232630', scale: 2.1 }, // 低实体数 [canon]
    water: 0,
    noCeil: true,
    hub: true,
    exits: [], // 空 + hub = 通向任意层
  },
  {
    // [canon] Level 37 "Sublimity / Poolrooms"：完全无生命；白瓷砖一尘不染；
    // 水含 Epsom 盐 → 泡水回理智；声音会被"压扁"。
    id: 'L37',
    name: '37',
    sub: '浅水',
    layout: 'maze',
    tearChance: 0.5,
    surface: 'tile',
    wallColor: 0xd9e7e6,
    floorColor: 0xbfd6d6,
    ceilColor: 0xe6f2f1,
    fogColor: 0xa8c8c9,
    fogDensity: 0.043,
    cell: 5.2,
    wallHeight: 3.6,
    density: 0.33,
    softChance: 0.08,
    almondChance: 0.1,
    lightChance: 0.28,
    lightColor: 0xd8f4ff,
    lightIntensity: 3.0,
    ambient: 0.6,
    flicker: 0.06,
    sanityDrain: 0.55,
    hum: { freq: 140, type: 'sine', gain: 0.025, noise: 0.03 },
    entity: { kind: 'none', chance: 0, tint: '#7f9c9e', scale: 1.8 },
    water: 0.26,
    calmWater: true,
    exits: [
      { idx: 0, w: 0.34 }, // [推断] 水的深处回到最初
      { idx: 1, w: 0.33 },
      { idx: 10, w: 0.33 }, // 枢纽层互通
    ],
  },
  {
    // [canon] Level 188 "The Windows"：整面整面的窗，窗外是别的层的风景。
    // wiki 的出口方式就是"走进你认得的那扇窗景"——我们让切出点的目标层
    // 贴图直接透进这层的"窗"里：先看见，再决定钻不钻。
    id: 'L188',
    name: '188',
    sub: '窗',
    layout: 'maze',
    tearChance: 0.5,
    surface: 'wallpaper',
    wallColor: 0xb0a18f,
    floorColor: 0x6b5b48,
    ceilColor: 0xc4b7a4,
    fogColor: 0x9a8d7c,
    fogDensity: 0.053,
    cell: 3.6,
    wallHeight: 3.1,
    density: 0.46,
    softChance: 0.085,
    almondChance: 0.08,
    lightChance: 0.3,
    lightColor: 0xffe6bb,
    lightIntensity: 2.6,
    ambient: 0.42,
    flicker: 0.1,
    sanityDrain: 0.8,
    hum: { freq: 96, type: 'sine', gain: 0.03, noise: 0.016 },
    entity: { kind: 'still', chance: 0.2, tint: '#2e2519', scale: 1.7 },
    water: 0,
    exits: [
      { idx: 0, w: 0.4 }, // [推断] 窗外最常见的两套风景
      { idx: 1, w: 0.3 },
      { idx: 10, w: 0.3 },
    ],
  },
  {
    // [canon] Level ! "Run for Your Life"：红色警报走廊；safe spot；被抓不等于死，
    // 这层的"死亡"在 wiki 里本来就不明说。切出去向：wiki 原文未能直接核实 →
    // 保守处理为随机层（hub 式），但终点安全屋亮灯时切出点密度最高。
    id: 'LEX',
    name: '!',
    sub: '逃命',
    layout: 'corridor',
    tearChance: 0.62,
    surface: 'concrete',
    wallColor: 0x77362d,
    floorColor: 0x40312b,
    ceilColor: 0x4b2620,
    fogColor: 0x230c0a,
    fogDensity: 0.07,
    cell: 3.4,
    wallHeight: 2.6,
    density: 0,
    softChance: 0.02,
    almondChance: 0.03,
    lightChance: 0.04,
    lightColor: 0xd9e4ea,
    lightIntensity: 3.6,
    ambient: 0.34,
    flicker: 0.55,
    sanityDrain: 1.15,
    hum: { freq: 74, type: 'sawtooth', gain: 0.062, noise: 0.028 },
    entity: { kind: 'chaser', chance: 0.85, tint: '#2a0f0c', scale: 2.2 },
    water: 0,
    safeLight: true,
    exits: [],
  },
  {
    // [canon] Level 10 "Bumper Crop"：无边麦田，阴天正午，偶有细雨。
    id: 'L10',
    name: '10',
    sub: '麦田',
    layout: 'maze',
    tearChance: 0.34,
    surface: 'wallpaper',
    floorSurface: 'carpet',
    wallColor: 0xb9a86a,
    floorColor: 0xc9a44e,
    ceilColor: 0xbfc6cb,
    fogColor: 0xaeb6bd,
    fogDensity: 0.022,
    cell: 6.4,
    wallHeight: 2.4,
    density: 0, // 没有墙：整个地平线都是麦茬与土路
    softChance: 0.04,
    almondChance: 0.1, // [canon] 麦田里散着"甜味杏仁水水洼"
    lightChance: 0,
    lightColor: 0xf2ecda,
    lightIntensity: 2.2,
    ambient: 0.72,
    flicker: 0,
    sanityDrain: 0.35,
    hum: { freq: 66, type: 'sine', gain: 0.012, noise: 0.03 }, // 风声为主
    entity: { kind: 'none', chance: 0, tint: '#000', scale: 1 },
    water: 1.05, // 麦浪的"水位"：到腰，拨麦而行
    noCeil: true,
    wheat: true,
    items: { royal: 0.05, pain: 0.04 },
    exits: [
      { idx: 9, w: 0.25 },
      { idx: 10, w: 0.35 },
      { idx: 15, w: 0.2 },
      { idx: 17, w: 0.2 }, // [canon] 油菜花丛 → 184：本作未实装，"花丛里的错贴"偶尔更深
    ],
  },
  {
    // [canon] The Hub：无限中转厅，门通向几乎每一层；地上会开出去往 94 的洞。
    id: 'HUB',
    name: 'HUB',
    sub: '枢纽厅',
    layout: 'maze',
    tearChance: 0.1, // 这里不需要 glitch：门就是通道；地面洞也归 door 系统管
    surface: 'tile',
    wallColor: 0xd6d2c4,
    floorColor: 0xc8c3b2,
    ceilColor: 0xe6e2d4,
    fogColor: 0xc4c8ce,
    fogDensity: 0.012,
    cell: 5.4,
    wallHeight: 4.2,
    density: 0.5,
    softChance: 0.02,
    almondChance: 0.08,
    lightChance: 0.85,
    lightColor: 0xfaf6e8,
    lightIntensity: 3.4,
    ambient: 0.95,
    flicker: 0,
    sanityDrain: -0.4,
    hum: { freq: 108, type: 'sine', gain: 0.02, noise: 0.006 },
    entity: { kind: 'none', chance: 0, tint: '#888', scale: 1 },
    water: 0,
    doors: true,
    recovers: true,
    grade: 'saturate(0.96) contrast(1.02) brightness(1.03)',
    exits: [
      { idx: 17, w: 0.4 }, // 地面洞 → 94（canon，且"会缓缓合拢"：这里的切出点寿命很短）
      { idx: 1, w: 0.3 },
      { idx: 10, w: 0.3 },
    ],
  },
  {
    // [canon] Level Fun =)：派对陷阱。蛋糕不要问原料。
    id: 'LFUN',
    name: 'Fun',
    sub: '派对 =)',
    layout: 'maze',
    tearChance: 0.3,
    surface: 'wallpaper',
    floorSurface: 'carpet',
    wallColor: 0xc2b04a,
    floorColor: 0x8f5a68,
    ceilColor: 0xd6c56a,
    fogColor: 0x9d8440,
    fogDensity: 0.05,
    cell: 4.4,
    wallHeight: 3.0,
    density: 0.3,
    softChance: 0.05,
    almondChance: 0.05,
    lightChance: 0.45,
    lightColor: 0xffe27a,
    lightIntensity: 3.0,
    ambient: 0.6,
    flicker: 0.12,
    sanityDrain: 0.3, // 它"善待"你：理智掉得慢——这才是最吓人的部分
    hum: { freq: 148, type: 'square', gain: 0.04, noise: 0.012 },
    entity: { kind: 'partygoer', chance: 1.0, tint: '#c9b53f', scale: 2.15 },
    water: 0,
    funMusic: true,
    grade: 'saturate(1.35) contrast(1.05)',
    exits: [
      { idx: 4, w: 0.8 }, // 真实逃生通道（archive 版：逃回 L4）
      { idx: 15, w: 0.2 },
    ],
  },
  {
    // [canon] Level 94 "Motion"：定格动画镇。入夜"放映"开始。
    id: 'L94',
    name: '94',
    sub: '动画镇',
    layout: 'city',
    tearChance: 0.3,
    surface: 'concrete',
    floorSurface: 'carpet',
    wallColor: 0x9a8b6d,
    floorColor: 0x74823f,
    ceilColor: 0x8f8a70,
    fogColor: 0xb3a888,
    fogDensity: 0.02,
    cell: 5.8,
    wallHeight: 2.1, // 小屋高度
    density: 0.52,
    softChance: 0.03,
    almondChance: 0.13, // [canon] 水塔里全是杏仁水
    lightChance: 0.22,
    lightColor: 0xffe9b0,
    lightIntensity: 2.8,
    ambient: 0.85,
    flicker: 0.05,
    sanityDrain: 0.5,
    hum: { freq: 88, type: 'triangle', gain: 0.03, noise: 0.018 },
    entity: { kind: 'animation', chance: 0.9, tint: '#191512', scale: 1.9 }, // 夜里才出现
    water: 0,
    noCeil: true,
    toon: true,
    dayNight: true,
    grade: 'sepia(0.55) saturate(0.55) contrast(1.3) brightness(1.02)',
    exits: [
      { idx: 7, w: 0.3 }, // [canon] 有些房子通向 7
      { idx: 9, w: 0.35 }, // 有些通向 9
      { idx: 15, w: 0.35 }, // "完成动画之王的试炼 → 随机主层"：保守为回 Hub/任意
    ],
  },
];

export const LEVEL_ONE = 1;
