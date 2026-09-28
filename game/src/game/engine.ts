import * as THREE from 'three';
import { LEVELS, type LevelDef, type ItemKind } from './levels';
import { hash3, smoothNoise2, clamp, lerp } from './rng';
import { makeSurfaceTexture, makeFigureTexture, makeWaterTexture, makeLabelTexture, makeNormalFromAlbedo, makeWheatTexture, makeDoorLabel } from './textures';
import { makeTearMaterial, makeTearGeometry } from './tearMaterial';
import { Ambience } from './audio';
import { loadBinds, type Action } from './binds';

export interface EngineState {
  levelIndex: number;
  anchor: number;
  sanity: number;
  clip: number;
  depth: number;
  almond: number;
  eyesClosed: boolean;
  locked: boolean;
  softNear: number;
  entityNear: number;
  airborne: boolean;
  flashlightOn: boolean;
  selected: number;
  inv: { salt: number; royal: number; pain: number; super: number; giggler: number };
  waterKind: 'none' | 'almond' | 'super' | 'pain';
  convert: number;
  pain: number;
  night: number;
  flash: number;
}

export interface EngineCallbacks {
  onState: (s: EngineState) => void;
  onClip: (levelIndex: number) => void;
  onBlink: () => void;
  onSip: () => void;
  onLockChange: (locked: boolean) => void;
}

interface Entity {
  sprite: THREE.Sprite;
  kind: string;
  vel: THREE.Vector3;
  age: number;
  look: number;
  fade: number;
  dying: boolean;
  phase: number;
  hp: number;
  stam: number;
}

type TearSurface = 'floor' | 'ceiling' | 'wall' | 'air';

interface Tear {
  mesh: THREE.Mesh;
  mat: THREE.ShaderMaterial;
  active: boolean;
  surface: TearSurface;
  dest: number; // 通向哪一层
  x: number;
  y: number;
  z: number;
  w: number; // 名义半宽（沿 u）
  h: number; // 名义半高（沿 v）
  nx: number; // 法线（墙/空中）
  nz: number;
  life: number;
  age: number;
  mode: number; // 外观行为：0 明灭 / 1 随位置 / 2 随朝向 / 3 随速度
  fade: number; // 出现/消失的透明度包络
  state: 0 | 1 | 2; // 0 淡入，1 驻留，2 淡出
}

interface AABB {
  minX: number;
  maxX: number;
  minZ: number;
  maxZ: number;
}

interface Bottle {
  group: THREE.Group;
  key: string;
  i: number;
  j: number;
  active: boolean;
}

const WALL_HALF = 0.13;
const PILLAR_HALF = 0.36;
const PLAYER_R = 0.3;
const EYE = 1.62;
const GRAVITY = 21;
const JUMP_V = 6.2;
const WALK = 2.35;
const RUN = 4.15;
const MAX_TEARS = 9;

export class Backrooms {
  canvas: HTMLCanvasElement;
  cb: EngineCallbacks;
  renderer: THREE.WebGLRenderer;
  scene = new THREE.Scene();
  camera: THREE.PerspectiveCamera;
  audio = new Ambience();

  levelIndex = 0;
  def: LevelDef = LEVELS[0];
  garage = false;
  corridor = false;
  city = false;
  travel = 0;
  purpleT = 0;
  purpleCool = 20;
  waveTimer = 3;
  purpleColor = new THREE.Color(0x6a2f8f);
  idxEx = -1; // Level ! 的下标
  clankTimer = 7;
  clipHappened = false;
  seed = 1337;
  baseSeed = 1337;
  carved = new Set<string>();
  drunk = new Set<string>();

  px = 0;
  pz = 0;
  py = 0;
  vx = 0;
  vz = 0;
  vy = 0;
  prevX = 0;
  prevZ = 0;
  grounded = true;
  jumpBoost = 1;
  yaw = 0;
  pitch = 0;
  bob = 0;
  stepAcc = 0;

  anchor = 1;
  sanity = 1;
  almond = 0;
  // 物品栏（Wiki 的 Object 条目 3/15/16/48/100；杏仁水=almond 字段）
  inv = { salt: 0, royal: 0, pain: 0, super: 0, giggler: 0 };
  painT = 0;
  painSick = 0;
  fedT = 0;
  giggleT = 0;
  attackCd = 0;
  punchK = 0;
  pgHold = 0;
  convert = 0;
  stunT = 0;
  pendingClip = -1;
  flashT = 0;
  dayT = 0;
  night = 0;
  toonAcc = 0;
  funT = 0;
  itemWild = new Map<string, number>();
  itemPool: {
    group: THREE.Group;
    body: THREE.Mesh;
    cap: THREE.Mesh;
    crystal: THREE.Mesh;
    can: THREE.Mesh;
    key: string;
    kind: string;
    active: boolean;
  }[] = [];
  itemItemsDirty = false;
  saltProj: { mesh: THREE.Mesh; vel: THREE.Vector3; t: number } | null = null;
  doors: { x: number; z: number; idx: number }[] = [];
  doorMeshes: THREE.Group[] = [];
  doorTexCache = new Map<string, THREE.CanvasTexture>();
  jerryTex: THREE.CanvasTexture | null = null;
  dust: THREE.Points | null = null;
  baseFog = new THREE.Color(0x000000);
  nightFogCol = new THREE.Color(0x0d0c0a);
  clipPress = 0;
  depth = 0;
  totalTime = 0;
  eyesClosed = false;
  eyeLid = 0;
  straightTime = 0;
  stillTime = 0;
  lastYaw = 0;
  blinkTimer = 70;
  softTouching = false;
  softFeel = 0;
  softWall: [number, number, number] | null = null;
  entityNear = 0;
  heartTimer = 0;
  litNear = 0;
  clipCooldown = 0;
  sipCooldown = 0;
  tearTimer = 5;
  // 供切出点外观用的观察者运动状态
  pSpeed = 0;
  pDirX = 0;
  pDirZ = 0;
  // 随机生成的杏仁水：key -> 消失时刻
  wild = new Map<string, number>();
  bottleTimer = 10;
  assignDirty = false;
  paused = false;
  locked = false;
  disposed = false;
  flashlightOn = false;
  selected = 0;
  binds = loadBinds();
  prevUse = false;
  prevFlash = false;
  flash!: THREE.SpotLight;
  flashTarget!: THREE.Object3D;
  flashLens!: THREE.Mesh;
  flashHeld!: THREE.Group;

  walls!: THREE.InstancedMesh;
  cars!: THREE.InstancedMesh;
  cabins!: THREE.InstancedMesh;
  panels!: THREE.InstancedMesh;
  signs!: THREE.InstancedMesh;
  floor!: THREE.Mesh;
  ceiling!: THREE.Mesh;
  water!: THREE.Mesh;
  ambientLight = new THREE.AmbientLight(0xffffff, 0.5);
  hemi = new THREE.HemisphereLight(0xffffff, 0x444444, 0.4);
  lamps: THREE.PointLight[] = [];
  litCells: THREE.Vector2[] = [];
  entities: Entity[] = [];
  tears: Tear[] = [];
  bottles: Bottle[] = [];
  figureTex: THREE.CanvasTexture;
  texCache = new Map<string, THREE.Texture>();
  wallTex: THREE.Texture | null = null;
  floorTex: THREE.Texture | null = null;
  ceilTex: THREE.Texture | null = null;

  keys = new Set<string>();
  lastCell = [9999, 9999];
  clock = new THREE.Clock();
  stateTimer = 0;
  spawnTimer = 4;
  raf = 0;

  constructor(canvas: HTMLCanvasElement, seedOrCb?: number | EngineCallbacks, maybeCb?: EngineCallbacks) {
    // 支持两种调用：new Backrooms(canvas, callbacks) 或 new Backrooms(canvas, seed, callbacks)
    let seed: number | undefined;
    let cb: EngineCallbacks;
    if (typeof seedOrCb === 'number' || seedOrCb === undefined) {
      seed = typeof seedOrCb === 'number' ? seedOrCb : undefined;
      cb = maybeCb!;
    } else {
      cb = seedOrCb;
    }
    this.canvas = canvas;
    // 不填种子 = 每次开局都是全新的世界；填了 = 同种子同格局
    this.baseSeed = seed === undefined || seed === null ? (Math.floor(Math.random() * 1e9) | 0) : Math.floor(seed) | 0;
    this.seed = this.baseSeed;
    this.cb = cb;
    this.renderer = new THREE.WebGLRenderer({ canvas, antialias: true, powerPreference: 'high-performance' });
    this.renderer.setPixelRatio(Math.min(window.devicePixelRatio, 1.75));
    this.renderer.setSize(window.innerWidth, window.innerHeight);
    this.renderer.toneMapping = THREE.ACESFilmicToneMapping;
    this.renderer.toneMappingExposure = 0.88;
    this.renderer.shadowMap.enabled = true;
    this.renderer.shadowMap.type = THREE.PCFSoftShadowMap;
    this.camera = new THREE.PerspectiveCamera(74, window.innerWidth / window.innerHeight, 0.05, 120);
    this.camera.rotation.order = 'YXZ';
    this.scene.add(this.camera);

    this.scene.add(this.ambientLight, this.hemi);
    for (let i = 0; i < 5; i++) {
      const l = new THREE.PointLight(0xffffff, 3, 22, 2);
      this.lamps.push(l);
      this.scene.add(l);
    }

    this.flash = new THREE.SpotLight(0xfff1c8, 0, 24, Math.PI / 5.4, 0.58, 1.35);
    this.flash.castShadow = true;
    this.flash.shadow.mapSize.set(512, 512);
    this.flash.shadow.camera.near = 0.2;
    this.flash.shadow.camera.far = 28;
    this.flash.shadow.bias = -0.00025;
    this.flash.position.set(0.22, -0.18, 0.12);
    this.flashTarget = new THREE.Object3D();
    this.flashTarget.position.set(0.12, -0.28, -10);
    this.camera.add(this.flash);
    this.camera.add(this.flashTarget);
    this.flash.target = this.flashTarget;

    this.flashHeld = new THREE.Group();
    this.flashHeld.position.set(0.28, -0.34, -0.48);
    this.flashHeld.rotation.set(0.18, 0.08, 0.12);
    const bodyMat = new THREE.MeshStandardMaterial({ color: 0x1a1a18, roughness: 0.45, metalness: 0.7 });
    const headMat = new THREE.MeshStandardMaterial({ color: 0x2a2a28, roughness: 0.35, metalness: 0.8 });
    const lensMat = new THREE.MeshStandardMaterial({
      color: 0xfff4cc,
      emissive: 0x000000,
      emissiveIntensity: 0,
      roughness: 0.2,
    });
    const body = new THREE.Mesh(new THREE.CylinderGeometry(0.028, 0.032, 0.22, 12), bodyMat);
    body.rotation.x = Math.PI / 2;
    const head = new THREE.Mesh(new THREE.CylinderGeometry(0.042, 0.034, 0.07, 12), headMat);
    head.rotation.x = Math.PI / 2;
    head.position.z = -0.13;
    const lens = new THREE.Mesh(new THREE.CircleGeometry(0.034, 16), lensMat);
    lens.position.z = -0.166;
    this.flashLens = lens;
    this.flashHeld.add(body, head, lens);
    this.camera.add(this.flashHeld);

    const box = new THREE.BoxGeometry(1, 1, 1);
    this.walls = new THREE.InstancedMesh(box, new THREE.MeshStandardMaterial({ roughness: 0.92, metalness: 0.02 }), 2400);
    this.walls.instanceMatrix.setUsage(THREE.DynamicDrawUsage);
    this.walls.frustumCulled = false;
    this.walls.castShadow = true;
    this.walls.receiveShadow = true;
    this.scene.add(this.walls);

    this.cars = new THREE.InstancedMesh(
      box,
      new THREE.MeshStandardMaterial({ roughness: 0.38, metalness: 0.62, color: 0xffffff }),
      160,
    );
    this.cars.instanceMatrix.setUsage(THREE.DynamicDrawUsage);
    this.cars.frustumCulled = false;
    this.cars.castShadow = true;
    this.cars.receiveShadow = true;
    this.scene.add(this.cars);
    this.cabins = new THREE.InstancedMesh(
      box,
      new THREE.MeshStandardMaterial({ roughness: 0.12, metalness: 0.7, color: 0x1a1d20 }),
      160,
    );
    this.cabins.instanceMatrix.setUsage(THREE.DynamicDrawUsage);
    this.cabins.frustumCulled = false;
    this.scene.add(this.cabins);

    this.panels = new THREE.InstancedMesh(
      new THREE.BoxGeometry(1, 0.08, 1),
      new THREE.MeshBasicMaterial({ color: 0xfff4cc, fog: true }),
      400,
    );
    this.panels.instanceMatrix.setUsage(THREE.DynamicDrawUsage);
    this.panels.frustumCulled = false;
    this.scene.add(this.panels);

    // Level 9：Wiki 页面所述的"带箭头的路牌"。游戏里不放文字，只有橙色的牌面间隔出现，
    // 顺着牌子出现的方向走，就是通往 Level 11 的方向。
    this.signs = new THREE.InstancedMesh(
      new THREE.BoxGeometry(0.9, 0.52, 0.07),
      new THREE.MeshBasicMaterial({ color: 0xd97a2e, fog: true }),
      260,
    );
    this.signs.instanceMatrix.setUsage(THREE.DynamicDrawUsage);
    this.signs.frustumCulled = false;
    this.signs.count = 0;
    this.scene.add(this.signs);

    const plane = new THREE.PlaneGeometry(1, 1);
    this.floor = new THREE.Mesh(plane, new THREE.MeshStandardMaterial({ roughness: 0.88, metalness: 0.04 }));
    this.floor.rotation.x = -Math.PI / 2;
    this.floor.receiveShadow = true;
    this.scene.add(this.floor);
    this.ceiling = new THREE.Mesh(plane, new THREE.MeshStandardMaterial({ roughness: 0.9, metalness: 0.02 }));
    this.ceiling.rotation.x = Math.PI / 2;
    this.ceiling.receiveShadow = true;
    this.scene.add(this.ceiling);

    this.water = new THREE.Mesh(
      plane,
      new THREE.MeshStandardMaterial({
        map: makeWaterTexture(),
        transparent: true,
        opacity: 0.4,
        roughness: 0.15,
        metalness: 0.2,
      }),
    );
    this.water.rotation.x = -Math.PI / 2;
    this.water.visible = false;
    this.scene.add(this.water);

    this.figureTex = makeFigureTexture('#000000');
    this.idxEx = LEVELS.findIndex((l) => l.id === 'LEX');

    this.initBottlePool();
    this.bindEvents();
    this.loadLevel(0);
  }

  // ---------- 杏仁水（写实）----------

  private initBottlePool() {
    const profile = [
      [0, 0],
      [0.03, 0],
      [0.033, 0.006],
      [0.034, 0.02],
      [0.034, 0.145],
      [0.031, 0.16],
      [0.02, 0.178],
      [0.015, 0.192],
      [0.0145, 0.212],
    ].map(([r, y]) => new THREE.Vector2(r, y));
    const bodyGeo = new THREE.LatheGeometry(profile, 22);
    const liquidProfile = [
      [0, 0.004],
      [0.028, 0.004],
      [0.031, 0.02],
      [0.031, 0.128],
      [0.026, 0.14],
      [0, 0.14],
    ].map(([r, y]) => new THREE.Vector2(r, y));
    const liquidGeo = new THREE.LatheGeometry(liquidProfile, 22);
    const labelGeo = new THREE.CylinderGeometry(0.0348, 0.0348, 0.062, 22, 1, true);
    const capGeo = new THREE.CylinderGeometry(0.0158, 0.0158, 0.017, 14);
    const labelTex = makeLabelTexture();

    const glass = new THREE.MeshPhysicalMaterial({
      color: 0xe8f0f2,
      transparent: true,
      opacity: 0.32,
      roughness: 0.06,
      metalness: 0,
      clearcoat: 1,
      clearcoatRoughness: 0.08,
      depthWrite: false,
      side: THREE.DoubleSide,
    });
    const liquid = new THREE.MeshStandardMaterial({ color: 0xe9dfc9, roughness: 0.35, metalness: 0 });
    const label = new THREE.MeshStandardMaterial({ map: labelTex, roughness: 0.85 });
    const cap = new THREE.MeshStandardMaterial({ color: 0xf2efe6, roughness: 0.5 });

    for (let i = 0; i < 10; i++) {
      const group = new THREE.Group();
      const b = new THREE.Mesh(bodyGeo, glass);
      b.renderOrder = 2;
      const l = new THREE.Mesh(liquidGeo, liquid);
      const lb = new THREE.Mesh(labelGeo, label);
      lb.position.y = 0.075;
      lb.renderOrder = 1;
      const c = new THREE.Mesh(capGeo, cap);
      c.position.y = 0.2205;
      group.add(l, lb, c, b);
      group.visible = false;
      this.scene.add(group);
      this.bottles.push({ group, key: '', i: 0, j: 0, active: false });
    }
  }

  // ---------- 世界查询 ----------

  private buildingAt(i: number, j: number): boolean {
    // 街道 = 每 3 格一条；街道之外的格子按密度长"楼"（wiki：像峭壁多过像建筑）
    const si = ((i % 3) + 3) % 3;
    const sj = ((j % 3) + 3) % 3;
    if (si === 1 || sj === 1) return false;
    if (hash3(this.seed ^ 0x33c1, i, j, 17) > this.def.density) return false;
    return !this.carved.has('b,' + i + ',' + j);
  }

  private solid(i: number, j: number): boolean {
    return this.wallAt(0, i, j) || this.wallAt(1, i, j);
  }

  private wallAt(kind: 0 | 1, i: number, j: number): boolean {
    if (this.garage) return false;
    if (this.city) {
      if (kind === 0) return this.buildingAt(i - 1, j) || this.buildingAt(i, j);
      return this.buildingAt(i, j - 1) || this.buildingAt(i, j);
    }
    if (this.corridor) {
      // Level !：长走廊沿 z 方向。纵向隔墙每隔 9 行留出横向通道；
      // 每 9 行有一面带门洞的封锁墙，把走廊切成一段一段。
      if (this.carved.has(kind + ',' + i + ',' + j)) return false;
      const mj = ((j % 9) + 9) % 9;
      if (kind === 0) {
        if (mj === 3 || mj === 4) return false;
        return hash3(this.seed ^ 0x77cc, i, j, 61) > 0.05;
      }
      if (mj === 2) return hash3(this.seed ^ 0x77dd, i, j, 62) > 0.18;
      return false;
    }
    if (this.carved.has(kind + ',' + i + ',' + j)) return false;
    const open = smoothNoise2(this.seed ^ 0x5f3a7, i * 0.15, j * 0.15);
    if (open > 0.72) return false;
    const p = this.def.density * (open < 0.33 ? 1.45 : 1);
    return hash3(this.seed, i, j, kind + 1) < p;
  }

  private softAt(kind: 0 | 1, i: number, j: number): boolean {
    return hash3(this.seed ^ 0x7ab13, i, j, kind + 41) < this.def.softChance;
  }

  private carAt(i: number, j: number): 0 | 1 | 2 {
    // 0 无车，1 沿 x，2 沿 z
    if (!this.garage) return 0;
    if (this.carved.has('c,' + i + ',' + j)) return 0;
    const r = hash3(this.seed ^ 0x6c4a, i, j, 3);
    if (r > this.def.density) return 0;
    return hash3(this.seed ^ 0x6c4b, i, j, 4) < 0.5 ? 1 : 2;
  }

  private almondAt(i: number, j: number): boolean {
    const key = i + ':' + j;
    if (this.wild.has(key)) return true; // 随机刷出来的
    if (this.drunk.has(key)) return false;
    return hash3(this.seed ^ 0x2b1f3, i, j, 13) < this.def.almondChance;
  }

  private litAt(i: number, j: number): boolean {
    if (this.city) {
      const si = ((i % 3) + 3) % 3;
      const sj = ((j % 3) + 3) % 3;
      if (si !== 1 || sj !== 1) return false; // 路口才有灯
      return hash3(this.seed ^ 0x1a2b, i, j, 7) < this.def.lightChance;
    }
    if (this.corridor) {
      // 只在横向通道上零星挂白灯：那是唯一能让"它们"停下来的地方
      const mj = ((j % 9) + 9) % 9;
      if (mj !== 3) return false;
      return hash3(this.seed ^ 0x1a2c, i, j, 8) < 0.34;
    }
    if (this.garage) {
      // 灯管沿车道排布，隔行；有些坏了
      if (((j % 2) + 2) % 2 !== 0) return false;
      return hash3(this.seed ^ 0x1a2b, i, j, 7) < 0.62;
    }
    return hash3(this.seed ^ 0x1a2b, i, j, 7) < this.def.lightChance;
  }

  private darkAt(i: number, j: number): boolean {
    for (let a = -1; a <= 1; a++) for (let b = -1; b <= 1; b++) if (this.litAt(i + a, j + b)) return false;
    return true;
  }

  private destinationOf(kind: number, i: number, j: number): number {
    return this.pickDestR(hash3(0x51ee, i, j, kind * 17 + 3));
  }

  // 按 wiki 各层 Exits 表加权抽取去向；表为空则视为"通往任意层"（枢纽/逃命层）
  private pickDest(): number {
    return this.pickDestR(Math.random());
  }

  private pickExit(r0 = Math.random()) {
    const exits = this.def.exits;
    if (!exits?.length) return undefined;
    const total = exits.reduce((sum, exit) => sum + exit.w, 0);
    let roll = r0 * total;
    for (const exit of exits) {
      roll -= exit.w;
      if (roll <= 0) return exit;
    }
    return exits[exits.length - 1];
  }

  private pickDestR(r0: number): number {
    const exit = this.pickExit(r0);
    if (exit) return exit.idx;
    let d = Math.floor(r0 * (LEVELS.length - 1));
    if (d >= this.levelIndex) d++;
    return d;
  }

  // ---------- 构建 ----------

  private buildWorld() {
    const cell = this.def.cell;
    const h = this.def.wallHeight;
    const R = clamp(Math.ceil(28 / cell), 4, 11);
    const cx = Math.floor(this.px / cell);
    const cz = Math.floor(this.pz / cell);
    const m = new THREE.Matrix4();
    const col = new THREE.Color();
    let n = 0;
    let nc = 0;

    for (let i = cx - R; i <= cx + R + 1; i++) {
      for (let j = cz - R; j <= cz + R + 1; j++) {
        if (n >= 2390) break;
        if (this.garage) {
          // 柱子
          m.makeScale(PILLAR_HALF * 2, h, PILLAR_HALF * 2);
          m.setPosition(i * cell, h / 2, j * cell);
          this.walls.setMatrixAt(n, m);
          const v = 0.8 + hash3(this.seed, i, j, 91) * 0.2;
          col.setRGB(v, v, v * 0.98);
          this.walls.setColorAt(n, col);
          n++;
          // 车
          const car = this.carAt(i, j);
          if (car && nc < 158) {
            const along = car === 1;
            const ox = (hash3(this.seed, i, j, 21) - 0.5) * 0.6;
            const oz = (hash3(this.seed, i, j, 22) - 0.5) * 0.6;
            const x = i * cell + cell / 2 + ox;
            const z = j * cell + cell / 2 + oz;
            m.makeScale(along ? 4.4 : 1.85, 1.35, along ? 1.85 : 4.4);
            m.setPosition(x, 0.72, z);
            this.cars.setMatrixAt(nc, m);
            const pal = [0x2a2b2e, 0x8a8d90, 0xd8d8d4, 0x5a1e1c, 0x1c2a44, 0x3a3f3a];
            col.set(pal[Math.floor(hash3(this.seed, i, j, 23) * pal.length)]);
            this.cars.setColorAt(nc, col);
            m.makeScale(along ? 2.1 : 1.65, 0.6, along ? 1.65 : 2.1);
            m.setPosition(x + (along ? -0.25 : 0), 1.62, z + (along ? 0 : -0.25));
            this.cabins.setMatrixAt(nc, m);
            nc++;
          }
          continue;
        }
        if (this.wallAt(0, i, j)) {
          m.makeScale(WALL_HALF * 2, h, cell);
          m.setPosition(i * cell, h / 2, j * cell + cell / 2);
          this.walls.setMatrixAt(n, m);
          const v = 0.84 + hash3(this.seed, i, j, 91) * 0.24;
          const s = this.softAt(0, i, j);
          col.setRGB(v * (s ? 0.97 : 1), v * (s ? 0.955 : 1), v * (s ? 0.93 : 1));
          this.walls.setColorAt(n, col);
          n++;
        }
        if (this.wallAt(1, i, j)) {
          m.makeScale(cell, h, WALL_HALF * 2);
          m.setPosition(i * cell + cell / 2, h / 2, j * cell);
          this.walls.setMatrixAt(n, m);
          const v = 0.84 + hash3(this.seed, i, j, 113) * 0.24;
          const s = this.softAt(1, i, j);
          col.setRGB(v * (s ? 0.97 : 1), v * (s ? 0.955 : 1), v * (s ? 0.93 : 1));
          this.walls.setColorAt(n, col);
          n++;
        }
      }
    }
    this.walls.count = n;
    this.walls.instanceMatrix.needsUpdate = true;
    if (this.walls.instanceColor) this.walls.instanceColor.needsUpdate = true;
    this.cars.count = nc;
    this.cabins.count = nc;
    this.cars.instanceMatrix.needsUpdate = true;
    this.cabins.instanceMatrix.needsUpdate = true;
    if (this.cars.instanceColor) this.cars.instanceColor.needsUpdate = true;

    let p = 0;
    this.litCells.length = 0;
    const LR = clamp(R, 4, 8);
    for (let i = cx - LR; i <= cx + LR; i++) {
      for (let j = cz - LR; j <= cz + LR; j++) {
        if (!this.litAt(i, j) || p >= 390) continue;
        if (this.garage) {
          m.makeScale(cell * 0.55, 1, 0.16);
          m.setPosition(i * cell + cell / 2, h - 0.07, j * cell + cell / 2);
        } else {
          m.makeScale(Math.min(cell * 0.34, 1.5), 1, Math.min(cell * 0.6, 2.6));
          m.setPosition(i * cell + cell / 2, h - 0.07, j * cell + cell / 2);
        }
        this.panels.setMatrixAt(p, m);
        this.litCells.push(new THREE.Vector2(i * cell + cell / 2, j * cell + cell / 2));
        p++;
      }
    }
    this.panels.count = p;
    this.panels.instanceMatrix.needsUpdate = true;

    let ns = 0;
    if (this.def.travel && this.def.travel.cue === 'signs') {
      for (let i = cx - LR; i <= cx + LR; i++) {
        for (let j = cz - LR; j <= cz + LR; j++) {
          if (ns >= 258) break;
          if (((j % 9) + 9) % 9 !== 5) continue;
          if (((i % 3) + 3) % 3 !== 1) continue;
          m.makeScale(1, 1, 1);
          m.setPosition(i * cell, 2.05, j * cell + cell / 2);
          this.signs.setMatrixAt(ns++, m);
        }
      }
    }
    this.signs.count = ns;
    this.signs.instanceMatrix.needsUpdate = true;

    this.assignBottles(cx, cz);
    this.lastCell = [cx, cz];
  }

  private assignBottles(cx: number, cz: number) {
    const cell = this.def.cell;
    const found: { i: number; j: number; d: number }[] = [];
    const R = 6;
    for (let i = cx - R; i <= cx + R; i++) {
      for (let j = cz - R; j <= cz + R; j++) {
        if (!this.almondAt(i, j)) continue;
        const wx = i * cell + cell / 2;
        const wz = j * cell + cell / 2;
        found.push({ i, j, d: (wx - this.px) ** 2 + (wz - this.pz) ** 2 });
      }
    }
    found.sort((a, b) => a.d - b.d);
    for (let k = 0; k < this.bottles.length; k++) {
      const b = this.bottles[k];
      const f = found[k];
      if (!f) {
        b.active = false;
        b.group.visible = false;
        continue;
      }
      const r1 = hash3(this.seed, f.i, f.j, 71);
      const r2 = hash3(this.seed, f.i, f.j, 72);
      const r3 = hash3(this.seed, f.i, f.j, 73);
      // 停车场里别把瓶子塞进车底
      const spread = this.garage ? 0.28 : 0.55;
      const jx = (r1 - 0.5) * cell * spread;
      const jz = (r2 - 0.5) * cell * spread;
      b.active = true;
      b.i = f.i;
      b.j = f.j;
      b.key = f.i + ':' + f.j;
      b.group.visible = true;
      const lying = r3 < 0.45;
      b.group.rotation.set(0, r1 * 6.283, 0);
      if (lying) {
        b.group.rotation.z = Math.PI / 2;
        b.group.position.set(f.i * cell + cell / 2 + jx, (this.def.wheat ? 0 : this.def.water) + 0.034, f.j * cell + cell / 2 + jz);
      } else {
        b.group.position.set(f.i * cell + cell / 2 + jx, this.def.wheat ? 0 : this.def.water, f.j * cell + cell / 2 + jz);
      }
    }
  }

  private applyLevelVisuals() {
    const d = this.def;
    const cell = d.cell;
    this.scene.fog = new THREE.FogExp2(d.fogColor, d.fogDensity);
    this.renderer.setClearColor(d.fogColor);

    const applyMaps = (mat: THREE.MeshStandardMaterial, tex: THREE.CanvasTexture, nStrength: number) => {
      mat.map?.dispose();
      mat.normalMap?.dispose();
      mat.map = tex;
      mat.normalMap = makeNormalFromAlbedo(tex, nStrength);
      mat.normalScale.set(0.85, 0.85);
      mat.needsUpdate = true;
    };

    const wm = this.walls.material as THREE.MeshStandardMaterial;
    applyMaps(wm, makeSurfaceTexture(d.surface === 'carpet' ? 'wallpaper' : d.surface, d.wallColor, 1), 1.9);
    this.wallTex = wm.map;

    const tiles = Math.max(24, Math.round(230 / cell / 2) * 2);
    const size = tiles * cell;
    const fm = this.floor.material as THREE.MeshStandardMaterial;
    applyMaps(fm, makeSurfaceTexture(d.floorSurface ?? d.surface, d.floorColor, tiles), 1.4);
    this.floor.scale.set(size, size, 1);
    this.floorTex = fm.map;

    const cm = this.ceiling.material as THREE.MeshStandardMaterial;
    applyMaps(cm, makeSurfaceTexture(d.surface === 'carpet' ? 'tile' : d.surface, d.ceilColor, tiles), 1.2);
    this.ceiling.scale.set(size, size, 1);
    this.ceiling.visible = d.surface !== 'void' && !d.noCeil;
    this.ceilTex = cm.map;

    this.water.visible = d.water > 0;
    this.water.scale.set(size, size, 1);
    {
      const wmat = this.water.material as THREE.MeshStandardMaterial;
      wmat.map?.dispose();
      if (d.wheat) {
        // Level 10：所谓"水面"是齐腰的麦浪（Wiki 页面提到：麦子不会腐烂）
        const tex = makeWheatTexture();
        tex.repeat.set(tiles * 0.6, tiles * 0.6);
        wmat.map = tex;
        wmat.color.set(0xd9b95c);
        wmat.opacity = 0.96;
        wmat.roughness = 0.88;
        wmat.metalness = 0;
        wmat.emissive.set(0x241a06);
      } else {
        const tex = makeWaterTexture();
        tex.repeat.set(tiles * 0.5, tiles * 0.5);
        wmat.map = tex;
        wmat.color.set(0xffffff);
        wmat.opacity = 0.4;
        wmat.roughness = 0.15;
        wmat.metalness = 0.2;
        wmat.emissive.set(0x000000);
      }
      wmat.needsUpdate = true;
    }
    this.baseFog.set(d.fogColor);
    // 尘埃：光的实体化。酒店例外——那里"污渍几分钟后自行消失"（Wiki Level 5 页面）
    if (this.dust) {
      this.scene.remove(this.dust as unknown as THREE.Object3D);
      this.dust.geometry.dispose();
      (this.dust.material as THREE.Material).dispose();
      this.dust = null;
    }
    if (d.ambient > 0.2 && d.id !== 'L5' && !d.wheat) {
      const N = 320;
      const pos = new Float32Array(N * 3);
      for (let i = 0; i < N; i++) {
        pos[i * 3] = (Math.random() - 0.5) * 34;
        pos[i * 3 + 1] = Math.random() * 3.4;
        pos[i * 3 + 2] = (Math.random() - 0.5) * 34;
      }
      const g = new THREE.BufferGeometry();
      g.setAttribute('position', new THREE.BufferAttribute(pos, 3));
      this.dust = new THREE.Points(
        g,
        new THREE.PointsMaterial({
          color: 0xffeecf,
          size: 0.02,
          transparent: true,
          opacity: 0.35,
          depthWrite: false,
          fog: true,
        }),
      );
      this.dust.renderOrder = -1;
      this.scene.add(this.dust as unknown as THREE.Object3D);
    }

    this.ambientLight.intensity = d.ambient * 0.42;
    this.ambientLight.color.set(d.fogColor);
    this.hemi.color.set(d.lightColor);
    this.hemi.groundColor.set(d.floorColor);
    this.hemi.intensity = d.ambient * 0.28;
    (this.panels.material as THREE.MeshBasicMaterial).color.set(d.lightColor);
    for (const l of this.lamps) {
      l.color.set(d.lightColor);
      l.intensity = d.lightIntensity;
      l.distance = Math.max(14, d.cell * 4);
    }
    this.figureTex.dispose();
    this.figureTex = makeFigureTexture(d.entity.tint);
  }

  loadLevel(index: number) {
    this.levelIndex = ((index % LEVELS.length) + LEVELS.length) % LEVELS.length;
    this.def = LEVELS[this.levelIndex];
    this.garage = this.def.layout === 'garage';
    this.corridor = this.def.layout === 'corridor';
    this.city = this.def.layout === 'city';
    this.travel = 0;
    this.night = 0;
    this.dayT = 0;
    this.convert = 0;
    this.stunT = 0;
    this.pgHold = 0;
    if (this.saltProj) this.scene.remove(this.saltProj.mesh);
    this.saltProj = null;
    this.itemWild.clear();
    this.itemItemsDirty = true;
    this.purpleT = 0;
    this.purpleCool = 18 + Math.random() * 14;
    this.waveTimer = 2.5;
    this.seed = (this.baseSeed ^ (this.levelIndex * 7919 + 0x7a3f)) | 0;
    this.carved.clear();
    this.drunk.clear();
    this.wild.clear();
    this.bottleTimer = 6 + Math.random() * 8;
    this.assignDirty = false;

    const cell = this.def.cell;
    // 生成种子控制起点位置：同一基础种子下，同层的落点固定
    const spawnSeed = (this.baseSeed ^ (this.levelIndex * 7919 + 0x55aa)) | 0;
    const ri = Math.floor(hash3(spawnSeed, 1, 2, 3) * 400) - 200;
    const rj = Math.floor(hash3(spawnSeed, 3, 4, 5) * 400) - 200;
    this.px = this.prevX = ri * cell + cell / 2;
    this.pz = this.prevZ = rj * cell + cell / 2;
    this.py = 0;
    this.vy = 0;
    this.grounded = true;
    this.carveAround(ri, rj);
    this.vx = this.vz = 0;
    this.clipPress = 0;
    this.anchor = 1;
    this.clipCooldown = 2.0;
    this.straightTime = 0;
    this.blinkTimer = 55 + Math.random() * 55;
    this.softTouching = false;
    this.tearTimer = 2.0;

    for (const e of this.entities) this.scene.remove(e.sprite);
    this.entities.length = 0;
    this.spawnTimer = 6;
    for (const t of this.tears) this.killTear(t);

    this.applyLevelVisuals();
    this.buildWorld();
    this.ensureItemPool();
    this.buildExitDoors();
    this.audio.applyLevel(this.def);

    // 初始必须在周围（尤其是视野前方的走廊/墙面）立即刷出切出点，确保玩家一进图就能看到
    this.ensureTears(true);
  }

  private carveAround(i: number, j: number) {
    if (this.city) {
      // 城市格局：出生点周围一格内的"楼"整体消失（楼是抹不掉的，只能"没被生成"）
      for (const [a, b] of [[0, 0], [1, 0], [0, 1], [1, 1]] as const)
        this.carved.add('b,' + (i + a) + ',' + (j + b));
    }
    this.carved.add('0,' + i + ',' + j);
    this.carved.add('0,' + (i + 1) + ',' + j);
    this.carved.add('1,' + i + ',' + j);
    this.carved.add('1,' + i + ',' + (j + 1));
    this.carved.add('c,' + i + ',' + j);
  }

  // 切换：没有音效，没有特效。黑一下，换个地方。
  private doClip(dest: number) {
    this.cb.onClip(dest);
    this.clipHappened = true;
    this.depth++;
    this.sanity = clamp(this.sanity - 0.06, 0.05, 1);
    this.loadLevel(dest);
  }

  private blink() {
    this.seed = (Math.imul(this.seed, 1664525) + 1013904223) | 0;
    const cell = this.def.cell;
    this.carved.clear();
    this.carveAround(Math.floor(this.px / cell), Math.floor(this.pz / cell));
    for (const t of this.tears) this.killTear(t);
    this.buildWorld();
    this.ensureItemPool();
    this.buildExitDoors();
    this.cb.onBlink();
    this.blinkTimer = 55 + Math.random() * 60;
  }

  // ---------- 切出点（Level 0 黄色壁纸与 Level 1 灰色混凝土贴图打架）----------

  private killTear(t: Tear) {
    if (!t.active) return;
    t.active = false;
    this.scene.remove(t.mesh);
    t.mesh.geometry.dispose();
    t.mat.dispose();
  }

  // 每一层的墙面贴图（带缓存）：切出点要用「本层 × 目标层」这一对
  private levelWallTex(levelIndex: number): THREE.Texture {
    const lv = LEVELS[((levelIndex % LEVELS.length) + LEVELS.length) % LEVELS.length];
    const hit = this.texCache.get(lv.id);
    if (hit) return hit;
    const kind = lv.surface === 'carpet' ? 'wallpaper' : lv.surface;
    const tex = makeSurfaceTexture(kind, lv.wallColor, 1);
    this.texCache.set(lv.id, tex);
    return tex;
  }

  // 世界自己在长切出点：偏暗的格子优先，数量随理智度下降而增多
  private ensureTears(initial = false) {
    if (this.def.noTearExits) return;
    const activeCount = this.tears.filter((t) => t.active).length;
    const sanityTarget = clamp(3 + Math.round((1 - this.sanity) * 5), 3, MAX_TEARS);
    const target = Math.min(this.def.tearTarget ?? MAX_TEARS, initial ? 4 : sanityTarget);
    if (activeCount >= target) return;

    const cell = this.def.cell;
    const cx = Math.floor(this.px / cell);
    const cz = Math.floor(this.pz / cell);

    // 玩家朝向（初始那批要看得见；之后交给世界自己决定）
    const fwdX = -Math.sin(this.yaw);
    const fwdZ = -Math.cos(this.yaw);

    const candidates: { i: number; j: number; score: number }[] = [];
    const R = initial ? 3 : 5;
    for (let di = -R; di <= R; di++) {
      for (let dj = -R; dj <= R; dj++) {
        const dist = Math.hypot(di, dj);
        if (dist < 0.8 || dist > R + 0.5) continue;
        const i = cx + di;
        const j = cz + dj;
        if (this.garage && this.carAt(i, j)) continue;

        // 已经有切出点在附近的格子就跳过
        const hasNear = this.tears.some((t) => t.active && Math.hypot(t.x - (i * cell + cell / 2), t.z - (j * cell + cell / 2)) < cell * 0.55);
        if (hasNear) continue;

        // 每层的"现实强度"决定 glitch 的密度：Level 6/9 这类层，墙面基本不裂
        if (this.tears.length > 0 && Math.random() > this.def.tearChance + 0.3) continue;

        let score = 10 - dist;
        // 暗区强加分；亮格子几乎不长（灯底下现实最"结实"）
        if (this.darkAt(i, j)) score += 9;
        else score -= 4;
        // 视野前方的权重只留一点，保证偶尔能迎面撞见，而不是刷脸
        const dot = (di / dist) * fwdX + (dj / dist) * fwdZ;
        if (dot > 0.3) score += dot * (initial ? 5 : 1.2);

        candidates.push({ i, j, score: score + Math.random() * 5 });
      }
    }

    candidates.sort((a, b) => b.score - a.score);

    let needed = target - activeCount;
    for (const cand of candidates) {
      if (needed <= 0) break;
      if (this.spawnTearAt(cand.i, cand.j)) {
        needed--;
      }
    }
  }

  private spawnTearAt(i: number, j: number): boolean {
    const cell = this.def.cell;
    const h = this.def.wallHeight;

    // 可用的墙面
    const wallOptions: { kind: 0 | 1; i: number; j: number; side: number }[] = [];
    if (!this.garage) {
      if (this.wallAt(0, i, j)) wallOptions.push({ kind: 0, i, j, side: 1 });
      if (this.wallAt(0, i + 1, j)) wallOptions.push({ kind: 0, i: i + 1, j, side: -1 });
      if (this.wallAt(1, i, j)) wallOptions.push({ kind: 1, i, j, side: 1 });
      if (this.wallAt(1, i, j + 1)) wallOptions.push({ kind: 1, i, j: j + 1, side: -1 });
    }

    // 出口去向与表面按本层配置选择；没有指定表面时才随机生成。
    const route = this.pickExit();
    const dest = route?.idx ?? this.pickDest();
    const wallPossible = wallOptions.length > 0 || this.garage || this.city;
    if (this.def.wallOnlyTears && wallOptions.length === 0) return false;
    if (route?.surface === 'wall' && wallOptions.length === 0 && !this.city && !this.garage) return false;
    const r = this.def.biasFloor && Math.random() < 0.62 ? 0 : Math.random();
    let surface: TearSurface;
    if (this.def.wallOnlyTears) surface = 'wall';
    else if (route?.surface) surface = route.surface;
    else if (r < 0.3) surface = 'floor';
    else if (r < 0.52) surface = wallPossible ? 'wall' : 'floor';
    else if (r < 0.78) surface = 'air';
    else if (r < 0.9) surface = 'ceiling';
    else surface = wallPossible ? 'wall' : 'floor';

    // 行为模式：0 明灭 / 1 随观察者位置 / 2 随观察朝向 / 3 随移动速度
    const mode = Math.floor(Math.random() * 4);

    const seedU = Math.random() * 20.0;
    let w = cell / 2; // 名义半宽（沿面）
    let hh = h / 2; // 名义半高（竖直）

    const cxw = i * cell + cell / 2;
    const czw = j * cell + cell / 2;

    const t: Tear = {
      mesh: null as unknown as THREE.Mesh,
      mat: null as unknown as THREE.ShaderMaterial,
      active: true,
      surface,
      dest,
      x: 0,
      y: 0,
      z: 0,
      w,
      h: hh,
      nx: 0,
      nz: 0,
      // 随机寿命：短的十几秒就烂掉，长的能挂一分多钟；到期随机淡出消失
      life: 14 + Math.random() * Math.random() * 90,
      age: 0,
      mode,
      fade: 0,
      state: 0,
    };

    // 同层内的随机偏移：不必死板地居中在格子中央，墙角、柱边都能翘起来
    const jx = (Math.random() - 0.5) * cell * 0.36;
    const jz = (Math.random() - 0.5) * cell * 0.36;
    if (surface === 'floor') {
      // 占满这一整块地砖（可偏移）
      w = cell / 2;
      hh = cell / 2;
      t.x = cxw + jx * 0.5;
      t.z = czw + jz * 0.5;
      t.y = (this.def.wheat ? 0 : this.def.water) + 0.015;
    } else if (surface === 'ceiling') {
      w = cell / 2;
      hh = cell / 2;
      t.x = cxw + jx * 0.5;
      t.z = czw + jz * 0.5;
      t.y = h - 0.015;
    } else if (surface === 'wall') {
      if (this.city) {
        // 贴在紧贴本街道格的那栋楼的立面上（wiki：楼是"峭壁"，进不去，错贴只能长在表面）
        const faces = [
          { bi: i - 1, bj: j, nx: 1, nz: 0 },
          { bi: i + 1, bj: j, nx: -1, nz: 0 },
          { bi: i, bj: j - 1, nx: 0, nz: 1 },
          { bi: i, bj: j + 1, nx: 0, nz: -1 },
        ].filter((f) => this.buildingAt(f.bi, f.bj));
        if (faces.length === 0) {
          if (route?.surface) return false;
          surface = 'floor';
          w = cell / 2;
          hh = cell / 2;
          t.x = cxw + jx * 0.5;
          t.z = czw + jz * 0.5;
          t.y = (this.def.wheat ? 0 : this.def.water) + 0.015;
        } else {
          const f = faces[Math.floor(Math.random() * faces.length)];
          w = cell / 2 - 0.06;
          hh = 1.1 + Math.random() * 1.4;
          t.nx = f.nx;
          t.nz = f.nz;
          t.x = f.nx !== 0 ? (f.bi + (f.nx > 0 ? 1 : 0)) * cell + f.nx * 0.18 : f.bi * cell + cell / 2;
          t.z = f.nz !== 0 ? (f.bj + (f.nz > 0 ? 1 : 0)) * cell + f.nz * 0.18 : f.bj * cell + cell / 2;
          t.y = Math.max(1.2, hh + 0.2 + Math.random() * Math.max(0, this.def.wallHeight - 2 * hh - 1.4));
        }
      } else if (this.garage) {
        // 占满柱子的一整面
        const pi = i + (Math.random() < 0.5 ? 0 : 1);
        const pj = j + (Math.random() < 0.5 ? 0 : 1);
        const face = Math.floor(Math.random() * 4);
        const nx = face === 0 ? 1 : face === 1 ? -1 : 0;
        const nz = face === 2 ? 1 : face === 3 ? -1 : 0;
        w = PILLAR_HALF;
        hh = h / 2;
        t.nx = nx;
        t.nz = nz;
        t.x = pi * cell + nx * (PILLAR_HALF + 0.015);
        t.z = pj * cell + nz * (PILLAR_HALF + 0.015);
        t.y = h / 2;
      } else {
        // 占满这一整面墙板（宽 = 一格，高 = 整个墙高）
        const o = wallOptions[Math.floor(Math.random() * wallOptions.length)];
        w = cell / 2;
        hh = h / 2;
        if (o.kind === 0) {
          t.nx = o.side;
          t.nz = 0;
          t.x = o.i * cell + o.side * (WALL_HALF + 0.015);
          t.z = o.j * cell + cell / 2;
        } else {
          t.nx = 0;
          t.nz = o.side;
          t.z = o.j * cell + o.side * (WALL_HALF + 0.015);
          t.x = o.i * cell + cell / 2;
        }
        t.y = h / 2;
      }
    } else {
      // 悬在半空中：没有天然表面可以贴合，保留成一块自由漂浮的中等尺寸破损
      w = 0.7 + Math.random() * 0.6;
      hh = 0.6 + Math.random() * 0.5;
      const ang = (Math.floor(Math.random() * 4) * Math.PI) / 2;
      t.nx = Math.cos(ang);
      t.nz = Math.sin(ang);
      t.x = cxw + jx;
      t.z = czw + jz;
      t.y = 1.35;
    }
    t.w = w;
    t.h = hh;
    const geo =
      surface === 'air' ? makeTearGeometry(w, hh, seedU * 1000) : new THREE.PlaneGeometry(w * 2, hh * 2);

    // 核心：把「你所在的这一层」和「这个切出点通向的那一层」的墙面贴图强行叠在同一面上
    const mat = makeTearMaterial(this.levelWallTex(this.levelIndex), this.levelWallTex(dest));
    mat.uniforms.seed.value = seedU;
    mat.uniforms.size.value.set(t.w, t.h);
    mat.uniforms.mode.value = mode;
    mat.uniforms.opacity.value = 0;
    mat.uniforms.repSrc.value.set(0.85 + seedU * 0.05, 0.85 + seedU * 0.03);
    mat.uniforms.repDst.value.set(1.15 + seedU * 0.09, 1.05 + seedU * 0.06);
    mat.uniforms.rotDst.value = (hash3(seedU, 1, 2, 3) - 0.5) * 0.5;

    const mesh = new THREE.Mesh(geo, mat);
    mesh.position.set(t.x, t.y, t.z);
    if (surface === 'floor') mesh.rotation.x = -Math.PI / 2;
    else if (surface === 'ceiling') mesh.rotation.x = Math.PI / 2;
    else mesh.rotation.y = Math.atan2(t.nx, t.nz);
    mesh.frustumCulled = false;
    this.scene.add(mesh);
    t.mesh = mesh;
    t.mat = mat;

    const slot = this.tears.find((x) => !x.active);
    if (slot) Object.assign(slot, t);
    else this.tears.push(t);
    return true;
  }

  private updateTears(dt: number): boolean {
    for (const t of this.tears) {
      if (!t.active) continue;
      t.age += dt;
      t.mat.uniforms.time.value = this.totalTime;
      t.mat.uniforms.playerSpeed.value = this.pSpeed;
      t.mat.uniforms.playerDir.value.set(this.pDirX, this.pDirZ);

      // 出现 → 驻留 → 消失。寿命到期或被"随机吃掉"时淡出，不是硬切。
      if (t.state === 1 && (t.age > t.life || Math.random() < dt * 0.02)) t.state = 2;
      if (t.state === 0) {
        t.fade = Math.min(1, t.fade + dt / 1.4);
        if (t.fade >= 1) t.state = 1;
      } else if (t.state === 2) {
        t.fade = Math.max(0, t.fade - dt / 1.1);
        if (t.fade <= 0) {
          this.killTear(t);
          continue;
        }
      }
      t.mat.uniforms.opacity.value = t.fade;

      if (this.clipCooldown > 0 || t.fade < 0.45) continue;

      let hit = false;
      const dx = this.px - t.x;
      const dz = this.pz - t.z;
      if (t.surface === 'floor') {
        hit = Math.abs(dx) < t.w + 0.1 && Math.abs(dz) < t.h + 0.1 && this.py < 0.25;
      } else if (t.surface === 'ceiling') {
        const headY = EYE + this.py + 0.22;
        hit = Math.abs(dx) < t.w + 0.1 && Math.abs(dz) < t.h + 0.1 && headY > t.y - 0.05;
      } else {
        // 墙面 / 空中：与平面的有符号距离 + 在矩形范围内
        const dist = dx * t.nx + dz * t.nz;
        const prevDist = (this.prevX - t.x) * t.nx + (this.prevZ - t.z) * t.nz;
        const ux = -t.nz;
        const uz = t.nx;
        const along = dx * ux + dz * uz;
        const bodyLow = this.py;
        const bodyHigh = this.py + EYE + 0.2;
        const inRect = Math.abs(along) < t.w + PLAYER_R * 0.5 && bodyHigh > t.y - t.h && bodyLow < t.y + t.h;
        // 墙上：要真正压进 glitch 面（或穿过它），贴着边走不算
        if (t.surface === 'wall') hit = inRect && Math.abs(dist) < PLAYER_R + 0.05;
        else hit = inRect && (prevDist * dist < 0 || Math.abs(dist) < 0.18);
      }
      if (hit) {
        this.doClip(t.dest);
        return true;
      }
    }
    return false;
  }

  // ---------- 碰撞 ----------

  private garageObstacles(x: number, z: number): AABB[] {
    const cell = this.def.cell;
    const ci = Math.round(x / cell);
    const cj = Math.round(z / cell);
    const out: AABB[] = [];
    for (let i = ci - 1; i <= ci + 1; i++) {
      for (let j = cj - 1; j <= cj + 1; j++) {
        out.push({
          minX: i * cell - PILLAR_HALF,
          maxX: i * cell + PILLAR_HALF,
          minZ: j * cell - PILLAR_HALF,
          maxZ: j * cell + PILLAR_HALF,
        });
      }
    }
    const fi = Math.floor(x / cell);
    const fj = Math.floor(z / cell);
    for (let i = fi - 1; i <= fi + 1; i++) {
      for (let j = fj - 1; j <= fj + 1; j++) {
        const car = this.carAt(i, j);
        if (!car) continue;
        const ox = (hash3(this.seed, i, j, 21) - 0.5) * 0.6;
        const oz = (hash3(this.seed, i, j, 22) - 0.5) * 0.6;
        const cx = i * cell + cell / 2 + ox;
        const cz = j * cell + cell / 2 + oz;
        const hx = car === 1 ? 2.2 : 0.925;
        const hz = car === 1 ? 0.925 : 2.2;
        out.push({ minX: cx - hx, maxX: cx + hx, minZ: cz - hz, maxZ: cz + hz });
      }
    }
    return out;
  }

  private collideGarage(axis: 0 | 1, from: number, to: number, other: number): number {
    let result = to;
    const boxes = this.garageObstacles(axis === 0 ? to : other, axis === 0 ? other : to);
    for (const b of boxes) {
      const minL = (axis === 0 ? b.minX : b.minZ) - PLAYER_R;
      const maxL = (axis === 0 ? b.maxX : b.maxZ) + PLAYER_R;
      const minO = (axis === 0 ? b.minZ : b.minX) - PLAYER_R;
      const maxO = (axis === 0 ? b.maxZ : b.maxX) + PLAYER_R;
      if (other <= minO || other >= maxO) continue;
      if (result <= minL || result >= maxL) continue;
      result = from <= (minL + maxL) / 2 ? minL : maxL;
    }
    return result;
  }

  private collide(axis: 0 | 1, from: number, to: number, other: number): number {
    if (this.garage) return this.collideGarage(axis, from, to, other);
    const cell = this.def.cell;
    let result = to;
    const dir = Math.sign(to - from) || 1;
    const oMin = Math.floor((other - PLAYER_R) / cell);
    const oMax = Math.floor((other + PLAYER_R) / cell);
    const lMin = Math.floor((Math.min(from, to) - PLAYER_R - 0.2) / cell);
    const lMax = Math.floor((Math.max(from, to) + PLAYER_R + 0.2) / cell) + 1;
    for (let li = lMin; li <= lMax; li++) {
      const wpos = li * cell;
      for (let oi = oMin; oi <= oMax; oi++) {
        const kind: 0 | 1 = axis === 0 ? 0 : 1;
        const i = axis === 0 ? li : oi;
        const j = axis === 0 ? oi : li;
        if (!this.wallAt(kind, i, j)) continue;
        const soft = this.softAt(kind, i, j);
        const give = soft ? this.clipPress * 0.38 : 0;
        const minDist = Math.max(0.06, PLAYER_R + WALL_HALF - give);
        const d = result - wpos;
        if (Math.abs(d) < minDist) {
          if (soft) {
            this.softTouching = true;
            this.softWall = [kind, i, j];
          }
          result = wpos + (d === 0 ? -dir : Math.sign(d)) * minDist;
        }
      }
    }
    return result;
  }

  private probeSoft(): number {
    if (this.garage) return 0;
    const cell = this.def.cell;
    const fx = -Math.sin(this.yaw);
    const fz = -Math.cos(this.yaw);
    let best = 0;
    for (const t of [0.85, 1.5, 2.3]) {
      const x = this.px + fx * t;
      const z = this.pz + fz * t;
      const i0 = Math.floor(x / cell);
      const j0 = Math.floor(z / cell);
      const iN = Math.round(x / cell);
      const jN = Math.round(z / cell);
      if (Math.abs(x - iN * cell) < 0.8 && this.wallAt(0, iN, j0) && this.softAt(0, iN, j0))
        best = Math.max(best, 1 - t / 3.2);
      if (Math.abs(z - jN * cell) < 0.8 && this.wallAt(1, i0, jN) && this.softAt(1, i0, jN))
        best = Math.max(best, 1 - t / 3.2);
    }
    return best;
  }

  // ---------- 杏仁水 ----------

  // 随机生成：世界时不时在附近某格里"多出"一瓶。位置随机，偏暗优先；
  // 到了时间没人喝，就随机消失。
  private spawnWildBottle() {
    const cell = this.def.cell;
    const cx = Math.floor(this.px / cell);
    const cz = Math.floor(this.pz / cell);
    for (let tries = 0; tries < 12; tries++) {
      const di = Math.floor(Math.random() * 9) - 4;
      const dj = Math.floor(Math.random() * 9) - 4;
      const i = cx + di;
      const j = cz + dj;
      if (Math.hypot(di, dj) < 1 || Math.hypot(di, dj) > 4.6) continue;
      if (this.garage && this.carAt(i, j)) continue;
      const key = i + ':' + j;
      if (this.wild.has(key) || this.drunk.has(key) || this.almondAt(i, j)) continue;
      this.wild.set(key, this.totalTime + 50 + Math.random() * Math.random() * 160);
      this.assignDirty = true;
      return;
    }
  }

  private updateBottles() {
    // 过期回收：随机刷的瓶子会被"收走"
    if (this.wild.size > 0) {
      for (const [key, exp] of this.wild) {
        if (this.totalTime > exp) {
          this.wild.delete(key);
          this.assignDirty = true;
        }
      }
    }
    if (this.assignDirty) {
      const cell = this.def.cell;
      this.assignBottles(Math.floor(this.px / cell), Math.floor(this.pz / cell));
      this.assignDirty = false;
    }
    for (const b of this.bottles) {
      if (!b.active) continue;
      const dx = b.group.position.x - this.px;
      const dz = b.group.position.z - this.pz;
      if (dx * dx + dz * dz < 0.7 && this.py < 1.0 && this.almond < 5) {
        this.almond++;
        if (this.wild.has(b.key)) this.wild.delete(b.key);
        else this.drunk.add(b.key);
        b.active = false;
        b.group.visible = false;
        this.audio.pickup();
      }
    }
  }

  private drink() {
    const k = this.topWater();
    if (k === 'none') return;
    if (k === 'pain') {
      // 原文：摄入后约 3 小时死亡。本作的"死亡"= 世界在你眼前重写，你在另一层醒来。
      this.sipCooldown = 1.4;
      this.inv.pain--;
      this.painT = 210;
      this.audio.sip();
      this.cb.onSip();
      return;
    }
    if (this.sanity > 0.985) return;
    this.sipCooldown = 1.4;
    if (k === 'almond') {
      this.almond--;
      this.sanity = clamp(this.sanity + 0.5, 0, 1);
      this.anchor = clamp(this.anchor + 0.3, 0, 1);
    } else {
      // Object 100：几乎全量回冲
      this.inv.super--;
      this.sanity = 1;
      this.anchor = clamp(this.anchor + 0.55, 0, 1);
      if (this.painT > 0) this.painT = Math.min(this.painT, 60); // "立刻把它吐出来"——物品条目中的处置方案的精神
    }
    this.audio.sip();
    this.cb.onSip();
  }

  // ---------- 火盐 / 皇家口粮 / 驱笑剂（Object 15/16/3） ----------

  private throwSalt() {
    if (this.inv.salt <= 0 || this.attackCd > 0) return;
    this.inv.salt--;
    this.attackCd = 0.45;
    // 物品条目提醒：它可能"自发爆燃"。概率按原文的恐惧感给足。
    if (Math.random() < 0.08) {
      this.explodeSalt(this.px, 1.2, this.pz, 3.0);
      this.sanity = clamp(this.sanity - 0.05, 0.05, 1);
      return;
    }
    const fwd = new THREE.Vector3();
    this.camera.getWorldDirection(fwd);
    const mesh = new THREE.Mesh(
      new THREE.IcosahedronGeometry(0.09, 0),
      new THREE.MeshStandardMaterial({ color: 0xff5a2a, emissive: 0xd43a10, emissiveIntensity: 1.6, roughness: 0.2 }),
    );
    mesh.position.copy(this.camera.position).addScaledVector(fwd, 0.7);
    this.scene.add(mesh);
    this.saltProj = { mesh, vel: fwd.multiplyScalar(11.5).add(new THREE.Vector3(0, 1.6, 0)), t: 5 };
    this.audio.whoosh();
  }

  private explodeSalt(x: number, _y: number, z: number, r: number) {
    this.audio.boom();
    this.flashT = 0.24;
    for (const e of this.entities) {
      const d = Math.hypot(e.sprite.position.x - x, e.sprite.position.z - z);
      if (d < r && e.kind !== 'jerry' && e.kind !== 'duller') {
        e.hp = -1;
        e.dying = true;
      } else if (d < r && e.kind === 'jerry') {
        e.dying = true; // 鸟飞了
      }
    }
    const pd = Math.hypot(this.px - x, this.pz - z);
    if (pd < r * 0.7) this.sanity = clamp(this.sanity - 0.04, 0.05, 1);
  }

  private eatRoyal() {
    if (this.inv.royal <= 0) return;
    this.inv.royal--;
    // 一勺=三顿正餐。本作没有饥饿系统，折算为理智+饱腹期。
    this.sanity = clamp(this.sanity + 0.8, 0, 1);
    this.anchor = clamp(this.anchor + 0.35, 0, 1);
    this.fedT = 180;
    this.audio.eat();
  }

  private sprayGiggle() {
    if (this.inv.giggler <= 0 || this.giggleT > 20) return;
    this.inv.giggler--;
    this.giggleT = 60;
    this.audio.spray();
  }

  // ---------- 赤手空拳（派对客的体能与成年人相近） ----------

  private punch() {
    if (this.attackCd > 0 || this.stunT > 0) return;
    this.attackCd = 0.5;
    this.punchK = 0.26;
    const fwd = new THREE.Vector3();
    this.camera.getWorldDirection(fwd);
    fwd.y = 0;
    if (fwd.lengthSq() > 0) fwd.normalize();
    let best: Entity | null = null;
    let bd = 2.15;
    for (const e of this.entities) {
      if (e.dying || e.fade < 0.22) continue;
      const dx = e.sprite.position.x - this.px;
      const dz = e.sprite.position.z - this.pz;
      const d = Math.hypot(dx, dz);
      if (d > bd) continue;
      const dot = (dx * fwd.x + dz * fwd.z) / (d || 1);
      if (dot < 0.35) continue;
      best = e;
      bd = d;
    }
    if (!best) {
      this.audio.whoosh();
      return;
    }
    const dirx = (best.sprite.position.x - this.px) / (bd || 1);
    const dirz = (best.sprite.position.z - this.pz) / (bd || 1);
    const k = best.kind;
    if (k === 'smiler') {
      // 黑暗里的一口笑没有实体可打——Wiki 页面提到：对付它们只有光和驱笑剂
      this.audio.thud(0.35);
      best.vel.x += dirx * 2.5;
      best.vel.z += dirz * 2.5;
      return;
    }
    if (k === 'duller') {
      best.dying = true; // 它只是……走了
      this.audio.thud(0.4);
      return;
    }
    if (k === 'jerry') {
      best.dying = true; // 你挥慢了，鸟腾空了
      this.audio.whoosh();
      return;
    }
    best.hp -= k === 'partygoer' ? 34 : k === 'animation' ? 26 : 15;
    best.vel.x += dirx * 4.2;
    best.vel.z += dirz * 4.2;
    this.audio.thud();
    if (best.hp <= 0) {
      best.dying = true;
      if (k === 'partygoer') {
        this.sanity = clamp(this.sanity + 0.05, 0, 1); // 你把它打退了一步。围观的"派对"安静了两秒。
        this.convert = Math.max(0, this.convert - 0.5);
      }
    }
  }

  // ---------- 物品刷新 ----------

  private itemAt(i: number, j: number): ItemKind | null {
    const it = this.def.items;
    if (!it) return null;
    const kinds: ItemKind[] = ['salt', 'royal', 'pain', 'super', 'giggler'];
    for (let k = 0; k < kinds.length; k++) {
      const ch = it[kinds[k]] ?? 0;
      if (ch > 0 && hash3(this.seed ^ (0x9e37 + k * 7723), i, j, 29) < ch) return kinds[k];
    }
    return null;
  }

  private ensureItemPool() {
    if (this.itemPool.length > 0) return;
    const cyl = new THREE.CylinderGeometry(0.07, 0.095, 0.3, 10);
    const capG = new THREE.CylinderGeometry(0.045, 0.045, 0.06, 8);
    const ico = new THREE.IcosahedronGeometry(0.13, 0);
    const box = new THREE.BoxGeometry(0.11, 0.24, 0.09);
    for (let n = 0; n < 12; n++) {
      const group = new THREE.Group();
      const body = new THREE.Mesh(
        cyl,
        new THREE.MeshStandardMaterial({ color: 0xbfe8e6, transparent: true, opacity: 0.78, roughness: 0.08, metalness: 0.05 }),
      );
      body.position.y = 0.15;
      const cap = new THREE.Mesh(capG, new THREE.MeshStandardMaterial({ color: 0x6b4a2c, roughness: 0.7 }));
      cap.position.y = 0.33;
      const crystal = new THREE.Mesh(
        ico,
        new THREE.MeshStandardMaterial({ color: 0xff5a2a, emissive: 0xd43a10, emissiveIntensity: 1.1, roughness: 0.25 }),
      );
      crystal.position.y = 0.11;
      crystal.rotation.set(0.6, 0.9, 0.3);
      const can = new THREE.Mesh(box, new THREE.MeshStandardMaterial({ color: 0xf2a4c0, roughness: 0.35, metalness: 0.3 }));
      can.position.y = 0.12;
      group.add(body, cap, crystal, can);
      group.visible = false;
      this.scene.add(group);
      this.itemPool.push({ group, body, cap, crystal, can, key: '', kind: '', active: false });
    }
  }

  private assignItems(cx: number, cz: number) {
    if (this.itemPool.length === 0) return;
    const cell = this.def.cell;
    const found: { i: number; j: number; kind: ItemKind; d: number }[] = [];
    for (let i = cx - 4; i <= cx + 4; i++) {
      for (let j = cz - 4; j <= cz + 4; j++) {
        if (Math.hypot(i - cx, j - cz) > 4.3) continue;
        if (this.solid(i, j)) continue;
        if (this.garage && this.carAt(i, j)) continue;
        const key = i + ':' + j;
        if (this.itemWild.has(key)) continue;
        const kind = this.itemAt(i, j);
        if (!kind) continue;
        const wx = i * cell + cell / 2;
        const wz = j * cell + cell / 2;
        found.push({ i, j, kind, d: (wx - this.px) ** 2 + (wz - this.pz) ** 2 });
      }
    }
    found.sort((a, b) => a.d - b.d);
    for (let k = 0; k < this.itemPool.length; k++) {
      const p = this.itemPool[k];
      const f = found[k];
      if (!f) {
        p.active = false;
        p.group.visible = false;
        continue;
      }
      const r1 = hash3(this.seed, f.i, f.j, 81);
      const cellJ = this.def.wheat ? 0 : this.def.water;
      p.active = true;
      p.kind = f.kind;
      p.key = f.i + ':' + f.j;
      p.group.visible = true;
      p.group.position.set(f.i * cell + cell / 2 + (r1 - 0.5) * cell * 0.5, cellJ, f.j * cell + cell / 2 + (hash3(this.seed, f.i, f.j, 82) - 0.5) * cell * 0.5);
      p.group.rotation.y = r1 * 6.283;
      const bm = p.body.material as THREE.MeshStandardMaterial;
      p.body.visible = f.kind !== 'salt' && f.kind !== 'giggler';
      p.cap.visible = p.body.visible;
      p.crystal.visible = f.kind === 'salt';
      p.can.visible = f.kind === 'giggler';
      if (f.kind === 'pain') bm.color.set(0xd23444); // 半透明红色酸液——"很像，但别碰"
      else if (f.kind === 'super') bm.color.set(0xeaf6ff);
      else if (f.kind === 'royal') bm.color.set(0xf5f2ea);
      else bm.color.set(0xbfe8e6);
      bm.opacity = f.kind === 'royal' ? 0.95 : 0.78;
    }
  }

  private updateItems(dt: number) {
    if (this.itemPool.length === 0) return;
    if (this.itemWild.size > 0) {
      for (const [key, exp] of this.itemWild) {
        if (this.totalTime > exp) {
          this.itemWild.delete(key);
          this.itemItemsDirty = true;
        }
      }
    }
    if (this.itemItemsDirty) {
      const cell = this.def.cell;
      this.assignItems(Math.floor(this.px / cell), Math.floor(this.pz / cell));
      this.itemItemsDirty = false;
    }
    for (const p of this.itemPool) {
      if (!p.active) continue;
      const dx = p.group.position.x - this.px;
      const dz = p.group.position.z - this.pz;
      if (dx * dx + dz * dz > 0.85 || this.py > 1.0) continue;
      const k = p.kind as ItemKind;
      let ok = false;
      if (k === 'pain' || k === 'super') ok = this.almond + this.inv.super + this.inv.pain < 7;
      else if (k === 'salt' || k === 'royal' || k === 'giggler') ok = this.inv[k] < 3;
      if (!ok) continue;
      if (k === 'super') this.inv.super++;
      else if (k === 'pain') this.inv.pain++;
      else if (k === 'salt') this.inv.salt++;
      else if (k === 'royal') this.inv.royal++;
      else this.inv.giggler++;
      if (this.itemWild.has(p.key)) this.itemWild.delete(p.key);
      p.active = false;
      p.group.visible = false;
      this.audio.pickup();
      void dt;
    }
  }

  private spawnWildItem() {
    const it = this.def.items;
    if (!it) return;
    const cell = this.def.cell;
    const cx = Math.floor(this.px / cell);
    const cz = Math.floor(this.pz / cell);
    for (let tries = 0; tries < 10; tries++) {
      const di = Math.floor(Math.random() * 9) - 4;
      const dj = Math.floor(Math.random() * 9) - 4;
      const m = Math.hypot(di, dj);
      if (m < 1.5 || m > 4.5) continue;
      const i = cx + di;
      const j = cz + dj;
      if (this.solid(i, j)) continue;
      if (this.garage && this.carAt(i, j)) continue;
      const key = i + ':' + j;
      if (this.itemWild.has(key)) continue;
      const kind = this.itemAt(i, j);
      if (!kind) continue;
      this.itemWild.set(key, this.totalTime + 40 + Math.random() * Math.random() * 150);
      this.itemItemsDirty = true;
      return;
    }
  }


  private updateSalt(dt: number) {
    const sp = this.saltProj;
    if (!sp) return;
    sp.t -= dt;
    sp.vel.y -= 9.6 * dt;
    sp.mesh.position.addScaledVector(sp.vel, dt);
    sp.mesh.rotation.x += dt * 7;
    sp.mesh.rotation.y += dt * 5;
    const gp = sp.mesh.position;
    let hit = sp.t <= 0 || gp.y <= (this.def.wheat ? 0 : this.def.water) + 0.07;
    if (!hit) {
      const cell = this.def.cell;
      if (this.solid(Math.floor(gp.x / cell), Math.floor(gp.z / cell))) {
        sp.vel.x *= -0.35;
        sp.vel.z *= -0.35;
        gp.x += sp.vel.x * dt * 2;
        gp.z += sp.vel.z * dt * 2;
      }
    }
    if (!hit) {
      for (const e of this.entities) {
        if (e.fade < 0.2) continue;
        if (e.sprite.position.distanceTo(gp) < 0.7) {
          hit = true;
          break;
        }
      }
    }
    if (hit) {
      this.scene.remove(sp.mesh);
      (sp.mesh.material as THREE.Material).dispose();
      sp.mesh.geometry.dispose();
      this.saltProj = null;
      this.explodeSalt(gp.x, Math.max(gp.y, 0.2), gp.z, 4.2);
    }
  }

  private updateDayNight(dt: number) {
    // [Wiki Level 94 页面] 白天是乡镇宣传片，夜里"放映"开始：音乐停、房子落锁、动画出来。
    this.dayT += dt;
    const cyc = this.dayT % 150;
    const target = cyc > 95 ? 1 : 0;
    this.night = lerp(this.night, target, dt * 0.3);
    const nk = this.night;
    const dim = 1 - nk * 0.78;
    this.ambientLight.intensity = this.def.ambient * 0.42 * dim;
    this.hemi.intensity = this.def.ambient * 0.28 * dim;
    if (this.scene.fog instanceof THREE.FogExp2) {
      this.scene.fog.density = this.def.fogDensity * (1 + nk * 0.5);
      this.scene.fog.color.copy(this.baseFog).lerp(this.nightFogCol, nk);
    }
    for (const l of this.lamps) l.intensity = this.def.lightIntensity * (0.55 + nk * 0.75);
  }

  private doorLabelTex(name: string): THREE.CanvasTexture {
    let t = this.doorTexCache.get(name);
    if (!t) {
      const marks = ['///', '||/', '><', '+..+', ':::', '//\\', 'o=o', '|x|'];
      const code = [...name].reduce((sum, char) => sum + char.charCodeAt(0), 0);
      t = makeDoorLabel(marks[code % marks.length]);
      this.doorTexCache.set(name, t);
    }
    return t;
  }

  private buildExitDoors() {
    for (const g of this.doorMeshes) this.scene.remove(g);
    this.doorMeshes = [];
    this.doors = [];
    if (!this.def.doors) return;
    const cell = this.def.cell;
    const geo = new THREE.BoxGeometry(cell * 0.4, 2.3, 0.16);
    const labGeo = new THREE.PlaneGeometry(cell * 0.34, 0.3);
    const dirs: [number, number][] = [
      [1, 0],
      [0, 1],
      [-1, 0],
      [0, -1],
    ];
    for (let i = -9; i <= 9; i++) {
      for (let j = -9; j <= 9; j++) {
        if (this.solid(i, j)) continue;
        const r = hash3(this.seed ^ 0x5d00, i, j, 41);
        if (r > 0.3) continue;
        let placed = false;
        for (let k = 0; k < 4 && !placed; k++) {
          const ni = i + dirs[k][0];
          const nj = j + dirs[k][1];
          if (!this.solid(ni, nj)) continue;
          placed = true;
          const rr = hash3(this.seed ^ 0x5d11, i, j, k * 7 + 42);
          let idx = this.def.id === 'L2' ? this.pickExit(rr)?.idx ?? 1 : Math.floor(rr * LEVELS.length) % LEVELS.length;
          if (idx === this.levelIndex) idx = (idx + 3) % LEVELS.length;
          const xp = i * cell + cell / 2 + dirs[k][0] * (cell / 2 - 0.12);
          const zp = j * cell + cell / 2 + dirs[k][1] * (cell / 2 - 0.12);
          const g = new THREE.Group();
          const wood = new THREE.Mesh(
            geo,
            new THREE.MeshStandardMaterial({ color: 0x6b4a2c, roughness: 0.6, metalness: 0.04 }),
          );
          wood.position.y = 1.16;
          const knob = new THREE.Mesh(
            new THREE.SphereGeometry(0.045, 8, 6),
            new THREE.MeshStandardMaterial({ color: 0xc9a84c, roughness: 0.25, metalness: 0.85 }),
          );
          knob.position.set(cell * 0.13, 1.1, 0.1);
          const lab = new THREE.Mesh(labGeo, new THREE.MeshBasicMaterial({ map: this.doorLabelTex(LEVELS[idx].name) }));
          lab.position.set(0, 1.92, 0.1);
          g.add(wood, knob, lab);
          g.position.set(xp, 0, zp);
          g.rotation.y = dirs[k][0] !== 0 ? (dirs[k][0] > 0 ? -Math.PI / 2 : Math.PI / 2) : dirs[k][1] > 0 ? Math.PI : 0;
          this.scene.add(g);
          this.doorMeshes.push(g);
          this.doors.push({ x: xp + dirs[k][0] * 0.22, z: zp + dirs[k][1] * 0.22, idx });
        }
      }
    }
  }

  private updateExitDoors() {
    if (this.doors.length === 0) return;
    for (const dr of this.doors) {
      if ((dr.x - this.px) ** 2 + (dr.z - this.pz) ** 2 < 0.55) {
        this.doClip(dr.idx);
        return;
      }
    }
  }

  // ---------- 实体 ----------

  private spawnEntity(kindOverride?: string) {
    const d = this.def.entity;
    const kind = kindOverride ?? d.kind;
    if (kind === 'none') return;
    const cap = d.kind === 'partygoer' ? 5 : kind === 'jerry' ? 1 : 3;
    if (this.entities.length >= cap) return;
    if (kind === 'animation' && this.night < 0.6) return; // 白天"不放映"（Wiki Level 94 页面）
    const mat = new THREE.SpriteMaterial({
      map: this.figureTex,
      transparent: true,
      opacity: 0,
      depthWrite: false,
      fog: true,
    });
    const sp = new THREE.Sprite(mat);
    let h = kind === 'jerry' ? 0.62 : kind === 'duller' ? 2.1 : d.scale;
    if (kind === 'animation') h = 2.05;
    if (kind === 'partygoer') h = d.scale;
    sp.scale.set(kind === 'animation' ? h * 0.75 : h * 0.55, h, 1);
    if (kind === 'jerry') {
      if (!this.jerryTex) this.jerryTex = makeFigureTexture('#4a72c9'); // 风信子金刚鹦鹉的蓝
      mat.map = this.jerryTex;
    }
    let ang = Math.random() * Math.PI * 2;
    if (kind === 'reflection' || kind === 'chaser' || kind === 'animation') ang = this.yaw + Math.PI + (Math.random() - 0.5);
    if (kind === 'partygoer') ang = this.yaw + (Math.random() - 0.5) * 2.4; // 它们乐意被你看见 =)
    const dist = kind === 'smiler' ? 9 + Math.random() * 8 : kind === 'jerry' ? 10 + Math.random() * 8 : 14 + Math.random() * 12;
    sp.position.set(this.px + Math.cos(ang) * dist, h / 2 + (this.def.wheat ? 0 : this.def.water), this.pz + Math.sin(ang) * dist);
    this.scene.add(sp);
    const hp0 = kind === 'partygoer' ? 100 : kind === 'animation' ? 84 : kind === 'chaser' ? 45 : kind === 'jerry' ? 1 : 24;
    this.entities.push({
      sprite: sp,
      kind,
      vel: new THREE.Vector3(),
      age: 0,
      look: 0,
      fade: 0,
      dying: false,
      phase: Math.random() * 6.28,
      hp: hp0,
      stam: 0,
    });
  }

  private updateEntities(dt: number, fwd: THREE.Vector3) {
    this.entityNear = 0;
    const tmp = new THREE.Vector3();
    for (let k = this.entities.length - 1; k >= 0; k--) {
      const e = this.entities[k];
      e.age += dt;
      const p = e.sprite.position;
      tmp.set(p.x - this.px, 0, p.z - this.pz);
      const dist = tmp.length();
      tmp.normalize();
      const facing = tmp.dot(fwd);
      const looked = facing > 0.96 && dist < 30;
      e.look = looked ? e.look + dt : Math.max(0, e.look - dt * 0.6);

      const giggle = this.giggleT > 0; // 驱笑剂气味：笑的生物暂时恨你（Wiki 的 Object 条目 3）
      const speed = 0.55;
      if (e.kind === 'distant') {
        const away = dist < 11 ? 1 : -0.25;
        e.vel.set(tmp.x * away, 0, tmp.z * away).multiplyScalar(speed);
        e.vel.x += Math.sin(e.age * 0.4 + e.phase) * 0.3;
        e.vel.z += Math.cos(e.age * 0.33 + e.phase) * 0.3;
      } else if (e.kind === 'still') {
        e.vel.set(0, 0, 0);
      } else if (e.kind === 'drifting') {
        e.vel.set(Math.cos(e.phase), 0, Math.sin(e.phase)).multiplyScalar(speed * 0.8);
      } else if (e.kind === 'reflection') {
        e.vel.set(0, 0, 0);
        if (facing > 0.86) e.dying = true;
      } else if (e.kind === 'smiler') {
        // Wiki 页面提到：笑脸者只在黑暗中出现，光会让它退开。驱笑剂同理。
        const exposed = (this.flashlightOn && !this.eyesClosed) || this.litNear > 0.3 || giggle;
        const spd = exposed ? -2.3 : 0.95;
        e.vel.set(tmp.x * spd, 0, tmp.z * spd);
        if (exposed && dist > 22) e.dying = true;
      } else if (e.kind === 'partygoer') {
        // [Wiki Entity 67 页面] 成群、聪明、会用歌吓你；但成年个体跑不过成年人、也打不过。
        if (giggle) {
          e.vel.set(-tmp.x * 2.4, 0, -tmp.z * 2.4);
          if (dist > 20) e.dying = true;
        } else if (dist < 16) {
          e.stam += dt;
          if (e.stam < 4.2) {
            e.vel.set(tmp.x * 2.35, 0, tmp.z * 2.35);
            if (dist < 13 && Math.floor(e.age * 0.5) !== Math.floor((e.age - dt) * 0.5)) this.audio.cheer(1 - dist / 16);
          } else if (e.stam < 9) {
            e.vel.multiplyScalar(0.8); // 跑不动了：它们体能真的不行（原文承认的）
          } else e.stam = 0;
          if (dist < 1.15 && e.fade > 0.3 && e.stam < 9) {
            this.pgHold = dt * 1.15; // 被贴住了：转化开始得很慢，够你挣开或给它一拳
            if (Math.random() < dt * 2) this.audio.cheer(1);
          }
        } else {
          e.vel.set(Math.cos(e.phase * 3 + e.age * 0.2) * 0.7, 0, Math.sin(e.phase * 3 + e.age * 0.2) * 0.7);
          e.stam = Math.max(0, e.stam - dt * 2);
        }
        if (e.hp <= 0) e.dying = true;
      } else if (e.kind === 'duller') {
        // 温和：不追、不攻，只是站在你的理智旁边
        e.vel.set(0, 0, 0);
        if (dist < 8) this.sanity = clamp(this.sanity - dt * 0.0035 * 1.4, 0.02, 1);
      } else if (e.kind === 'jerry') {
        // [Wiki Entity 7 页面] 它是鸟。追你是因为被你看见了；跑得过它；杏仁水能"待客"。
        const spd = dist < 13 ? 2.05 : -3.4;
        e.vel.set(tmp.x * spd, 0, tmp.z * spd);
        if (dist > 30) e.dying = true;
        if (dist < 0.95 && e.fade > 0.25) {
          if (this.almond > 0) {
            this.almond--;
            e.dying = true;
            this.audio.sip(); // 你泼了它半瓶水。它怪叫一声飞走了。下次带葵花籽。
          } else {
            e.dying = true;
            this.stunT = 2.4; // 恍惚：回过神来，你已经在向一只鸟行礼
            this.pendingClip = Math.floor(Math.random() * LEVELS.length);
            this.sanity = clamp(this.sanity - 0.22, 0.05, 1);
            this.audio.chant();
          }
        }
      } else if (e.kind === 'animation') {
        // [Wiki Level 94 页面] 夜里才"放映"；攻击一切不像动画的东西；灯下安全。
        if (this.night < 0.55) {
          e.dying = true;
        } else if (this.litNear > 0.32) {
          e.dying = true;
        } else {
          e.vel.set(tmp.x * 2.95, 0, tmp.z * 2.95);
        }
      } else if (e.kind === 'chaser') {
        // Level !：追你。灯下它进不来；被抓到=被吞进随机一层，不是死亡。
        if (this.def.safeLight && this.litNear > 0.25) {
          e.dying = true;
          e.vel.set(0, 0, 0);
        } else {
          e.vel.set(tmp.x * 2.15, 0, tmp.z * 2.15);
        }
      }
      p.x += e.vel.x * dt;
      p.z += e.vel.z * dt;
      p.y =
        e.sprite.scale.y / 2 +
        (this.def.wheat ? 0 : this.def.water) +
        Math.sin(e.age * 1.6 + e.phase) * 0.015 +
        (e.kind === 'jerry' ? Math.abs(Math.sin(e.age * 6.5)) * 0.32 : 0);

      if (e.look > 3.2 && !e.dying) e.dying = true;
      if (dist > 38 || e.age > 150) e.dying = true;

      const target = e.dying ? 0 : clamp((dist - 1.6) / 4, 0, 1) * clamp((32 - dist) / 10, 0, 1) * 0.85;
      e.fade = lerp(e.fade, target, dt * (e.dying ? 1.6 : 0.8));
      (e.sprite.material as THREE.SpriteMaterial).opacity = e.fade;

      if (
        (e.kind === 'smiler' || e.kind === 'chaser' || e.kind === 'animation') &&
        !e.dying &&
        dist < 1.15 &&
        e.fade > 0.35
      ) {
        this.sanity = clamp(this.sanity - (e.kind === 'chaser' ? 0.15 : e.kind === 'animation' ? 0.2 : 0.12), 0.05, 1);
        this.doClip(Math.floor(Math.random() * LEVELS.length));
        return;
      }
      if (dist < 25) this.entityNear = Math.max(this.entityNear, clamp((25 - dist) / 22, 0, 1) * e.fade);
      if (e.dying && e.fade < 0.02) {
        this.scene.remove(e.sprite);
        (e.sprite.material as THREE.SpriteMaterial).dispose();
        this.entities.splice(k, 1);
      }
    }
  }

  private held(action: Action): boolean {
    const c = this.binds[action];
    if (this.keys.has(c)) return true;
    if (c === 'ShiftLeft' && this.keys.has('ShiftRight')) return true;
    if (c === 'ControlLeft' && this.keys.has('ControlRight')) return true;
    if (c === 'KeyW' && this.keys.has('ArrowUp')) return true;
    if (c === 'KeyS' && this.keys.has('ArrowDown')) return true;
    if (c === 'KeyA' && this.keys.has('ArrowLeft')) return true;
    if (c === 'KeyD' && this.keys.has('ArrowRight')) return true;
    return false;
  }

  private edge(action: Action, prev: boolean): boolean {
    return this.held(action) && !prev;
  }

  setBinds(b: Record<Action, string>) {
    this.binds = b;
  }

  private toggleFlash() {
    if (this.def.noFlash) {
      // Wiki 页面提到：Level 6 中"带入的光源不起作用"。只有开关的咔哒声回应你。
      this.audio.flashClick(false);
      return;
    }
    this.flashlightOn = !this.flashlightOn;
    this.audio.flashClick(this.flashlightOn);
    const mat = this.flashLens.material as THREE.MeshStandardMaterial;
    mat.emissive.set(this.flashlightOn ? 0xfff1c8 : 0x000000);
    mat.emissiveIntensity = this.flashlightOn ? 2.4 : 0;
  }

  // 槽位：0 手电 | 1 饮水 | 2 火盐 | 3 皇家口粮 | 4 驱笑剂
  private useSelected() {
    if (this.selected === 0) this.toggleFlash();
    else if (this.selected === 1) {
      if (this.sipCooldown <= 0) this.drink();
    } else if (this.selected === 2) this.throwSalt();
    else if (this.selected === 3) this.eatRoyal();
    else if (this.selected === 4) this.sprayGiggle();
  }

  // "水"槽里最优先的是干净的那瓶。如果只剩液态痛苦……那它看起来也很像杏仁水（Wiki 的 Object 条目 48）。
  private topWater(): 'none' | 'almond' | 'super' | 'pain' {
    if (this.almond > 0) return 'almond';
    if (this.inv.super > 0) return 'super';
    if (this.inv.pain > 0) return 'pain';
    return 'none';
  }

  // ---------- 主循环 ----------

  private update(dt: number) {
    const d = this.def;
    this.clipHappened = false;
    this.totalTime += dt;
    this.clipCooldown = Math.max(0, this.clipCooldown - dt);
    this.sipCooldown = Math.max(0, this.sipCooldown - dt);
    this.attackCd = Math.max(0, this.attackCd - dt);
    this.punchK = Math.max(0, this.punchK - dt);
    this.flashT = Math.max(0, this.flashT - dt);
    this.fedT = Math.max(0, this.fedT - dt);
    this.giggleT = Math.max(0, this.giggleT - dt);
    // 被派对客"贴住"：挣开（拉开距离）或被拖进派对（Wiki Entity 67 页面 的转化，缩放为 2 秒挣扎）
    this.convert = Math.max(0, this.convert + this.pgHold - dt * 0.55);
    this.pgHold = 0;
    if (this.convert >= 1) {
      this.convert = 0;
      this.sanity = 0.35;
      this.doClip(Math.floor(Math.random() * LEVELS.length));
      return;
    }
    if (this.stunT > 0) {
      // Jerry 的恍惚：你站着不动，向它行礼。回神时在别处（Wiki Entity 7 页面 的同化，本作的世界观化处理）。
      this.stunT -= dt;
      if (this.stunT <= 0) {
        const pc = this.pendingClip;
        this.pendingClip = -1;
        this.doClip(pc >= 0 ? pc : Math.floor(Math.random() * LEVELS.length));
        return;
      }
    }

    let fx = 0;
    let fz = 0;
    if (this.held('forward')) fz += 1;
    if (this.held('back')) fz -= 1;
    if (this.held('left')) fx -= 1;
    if (this.held('right')) fx += 1;
    if (this.stunT > 0) {
      fx = 0;
      fz = 0;
    }
    const mag = Math.hypot(fx, fz);
    if (mag > 0) {
      fx /= mag;
      fz /= mag;
    }
    const running = this.held('run');
    this.eyesClosed = this.held('eyes');
    this.eyeLid = lerp(this.eyeLid, this.eyesClosed ? 1 : 0, dt * 7);

    if (this.edge('flashlight', this.prevFlash)) this.toggleFlash();
    this.prevFlash = this.held('flashlight');
    if (this.edge('use', this.prevUse)) this.useSelected();
    this.prevUse = this.held('use');
    for (let s = 0; s < 5; s++) {
      if (this.held((['slot1', 'slot2', 'slot3', 'slot4', 'slot5'] as const)[s])) this.selected = s;
    }

    const sy = Math.sin(this.yaw);
    const cy = Math.cos(this.yaw);
    const fwd = new THREE.Vector3(-sy, 0, -cy);

    let base = this.eyesClosed ? 1.1 : running ? RUN : WALK;
    if (d.water > 0) base *= 0.86;
    if (this.convert > 0) base *= 1 - this.convert * 0.55;
    const speedTarget = base * this.jumpBoost;
    const wishX = (fx * cy - fz * sy) * speedTarget;
    const wishZ = (-fx * sy - fz * cy) * speedTarget;
    const accel = 1 - Math.exp(-dt * (this.grounded ? 11 : 2.2));
    this.vx = lerp(this.vx, wishX, accel);
    this.vz = lerp(this.vz, wishZ, accel);

    if (this.held('jump') && this.grounded) {
      this.vy = JUMP_V;
      this.grounded = false;
      this.jumpBoost = running ? 1.42 : 1.08;
      this.vx *= running ? 1.22 : 1.04;
      this.vz *= running ? 1.22 : 1.04;
      this.audio.jump();
    }
    if (!this.grounded) {
      this.vy -= GRAVITY * dt;
      this.py += this.vy * dt;
      const maxPy = Math.max(0, d.wallHeight - 0.16 - EYE);
      if (this.py > maxPy) {
        this.py = maxPy;
        this.vy = Math.min(this.vy, 0);
      }
      if (this.py <= 0) {
        const hard = this.vy < -6;
        this.py = 0;
        this.vy = 0;
        this.grounded = true;
        this.jumpBoost = 1;
        this.audio.land(hard);
      }
    }

    this.prevX = this.px;
    this.prevZ = this.pz;
    this.softTouching = false;
    const tx = this.px + this.vx * dt;
    const nx = this.collide(0, this.px, tx, this.pz);
    if (Math.abs(nx - tx) > 1e-6) this.vx *= 0.2;
    this.px = nx;
    const tz = this.pz + this.vz * dt;
    const nz = this.collide(1, this.pz, tz, this.px);
    if (Math.abs(nz - tz) > 1e-6) this.vz *= 0.2;
    this.pz = nz;

    const moving = Math.hypot(this.vx, this.vz);
    this.pSpeed = moving;
    if (moving > 0.05) {
      this.pDirX = this.vx / moving;
      this.pDirZ = this.vz / moving;
    }

    // 杏仁水随机生成
    this.bottleTimer -= dt;
    if (this.bottleTimer <= 0) {
      this.bottleTimer = 12 + Math.random() * 24;
      if (this.wild.size < 4) this.spawnWildBottle();
      if (this.def.items && this.itemWild.size < 4) this.spawnWildItem();
    }

    // 切出点
    this.tearTimer -= dt;
    if (this.tearTimer <= 0) {
      this.tearTimer = 2.0 + Math.random() * 2.0;
      this.ensureTears(false);
    }
    if (this.updateTears(dt)) return;

    // 软墙
    const pressing = this.softTouching && (moving > 0.25 || this.eyesClosed);
    if (pressing) {
      this.clipPress = clamp(this.clipPress + dt * (this.eyesClosed ? 0.62 : 0.3), 0, 1.0001);
      this.audio.soften(this.clipPress);
      if (this.clipPress >= 1 && this.softWall) {
        const [k, i, j] = this.softWall;
        this.doClip(this.destinationOf(k, i, j));
        return;
      }
    } else {
      this.clipPress = Math.max(0, this.clipPress - dt * 0.55);
      this.audio.soften(this.clipPress);
    }
    this.softFeel = lerp(this.softFeel, Math.max(this.probeSoft(), this.softTouching ? 1 : 0), dt * 4);

    // 锚定
    const turning = Math.abs(this.yaw - this.lastYaw);
    this.lastYaw = this.yaw;
    if (moving > 0.4 && turning < 0.004) this.straightTime += dt;
    else this.straightTime = Math.max(0, this.straightTime - dt * 2);
    if (moving < 0.15) this.stillTime += dt;
    else this.stillTime = 0;

    let drain = 0.0055;
    if (this.eyesClosed) drain *= 7;
    if (this.straightTime > 6) drain *= 2.1;
    if (d.surface === 'void') drain *= 2.4;
    if (this.stillTime > 8) drain *= 1.8;
    if (turning > 0.02) drain *= 0.35;
    drain *= 1 + (1 - this.sanity) * 1.4;
    this.anchor = clamp(this.anchor - drain * dt, 0, 1);
    if (this.anchor <= 0) {
      this.doClip(Math.floor(Math.random() * LEVELS.length));
      return;
    }

    // 世界
    const cell = d.cell;
    const cx = Math.floor(this.px / cell);
    const cz = Math.floor(this.pz / cell);
    if (cx !== this.lastCell[0] || cz !== this.lastCell[1]) this.buildWorld();

    const sx = Math.round(this.px / cell) * cell;
    const sz = Math.round(this.pz / cell) * cell;
    this.floor.position.set(sx, 0, sz);
    this.ceiling.position.set(sx, d.wallHeight, sz);
    if (d.water > 0) {
      this.water.position.set(sx, d.water, sz);
      const wm = this.water.material as THREE.MeshStandardMaterial;
      if (wm.map) {
        wm.map.offset.x = Math.sin(this.totalTime * 0.05) * 0.02;
        wm.map.offset.y = this.totalTime * 0.004;
      }
    }

    // 灯
    this.litCells.sort(
      (a, b) => (a.x - this.px) ** 2 + (a.y - this.pz) ** 2 - ((b.x - this.px) ** 2 + (b.y - this.pz) ** 2),
    );
    this.litNear = 0;
    for (let i = 0; i < this.lamps.length; i++) {
      const c = this.litCells[i];
      const lamp = this.lamps[i];
      if (!c) {
        lamp.intensity = 0;
        continue;
      }
      lamp.position.set(c.x, d.wallHeight - 0.2, c.y);
      const f = d.flicker;
      const n = smoothNoise2(this.seed + i, c.x * 0.3, this.totalTime * (2 + i));
      const flick = 1 - f * (n > 0.62 ? (n - 0.62) * 6 : 0) - (Math.random() < f * 0.004 ? 0.9 : 0);
      lamp.intensity = d.lightIntensity * clamp(flick, 0.05, 1.2) * (1 - this.eyeLid * 0.85);
      if (i === 0) {
        const dd = Math.hypot(c.x - this.px, c.y - this.pz);
        this.litNear = clamp(1 - dd / 3.4, 0, 1) * clamp(flick, 0, 1);
      }
    }

    // 液态痛苦的三小时倒计时（本作缩放 3 分钟，症状按原文推进）
    if (this.painT > 0) {
      this.painT -= dt;
      this.painSick = this.painT < 70 ? 1 : 0.45;
      if (Math.random() < dt * (this.painT < 70 ? 0.9 : 0.3)) this.audio.cough();
      if (this.painT <= 0) {
        // 原文：摄入者约3小时后死亡。这个世界的"死亡"= 被世界改写、在另一层醒来（no-clip 神学）。
        this.painSick = 0;
        this.sanity = 0.3;
        this.doClip(Math.floor(Math.random() * LEVELS.length));
        return;
      }
    } else this.painSick = 0;

    // 理智
    let sDrain = 0.0035 * d.sanityDrain;
    if (this.fedT > 0) sDrain *= 0.7;
    if (this.painSick > 0) sDrain += 0.0045 * this.painSick;
    if (d.dayNight) sDrain += this.night * 0.005;
    sDrain += this.entityNear * 0.022;
    sDrain += (1 - clamp(this.litNear * 2.2 + d.ambient, 0, 1)) * 0.004;
    sDrain += this.clipPress * 0.012;
    if (this.eyesClosed) sDrain += 0.01;
    if (this.litNear > 0.35 && moving < 0.2 && !this.eyesClosed) sDrain = -0.012 * this.litNear;
    if (d.recovers) this.anchor = clamp(this.anchor + dt * 0.02, 0, 1); // Hub：熟悉的门厅感
    // Wiki 页面提到：37 层的水含 Epsom 盐，泡在里面本身就在治愈
    if (this.def.calmWater && this.def.water > 0 && this.grounded && this.py < 0.02) {
      sDrain -= 0.02;
      this.anchor = clamp(this.anchor + dt * 0.08, 0, 1);
    }
    this.sanity = clamp(this.sanity - sDrain * dt, 0, 1);
    if (this.sanity <= 0) {
      this.sanity = 0.42;
      this.doClip(Math.floor(Math.random() * LEVELS.length));
      return;
    }
    if (this.sanity < 0.55) {
      this.heartTimer -= dt;
      if (this.heartTimer <= 0) {
        this.heartTimer = lerp(1.35, 0.52, 1 - this.sanity / 0.55);
        this.audio.heartbeat(clamp(1 - this.sanity / 0.55, 0.15, 1));
      }
    }

    this.updateBottles();
    this.updateItems(dt);
    this.updateSalt(dt);
    this.updateExitDoors();
    if (this.dust) {
      this.dust.position.set(this.px, 0.35, this.pz);
      this.dust.rotation.y += dt * 0.012;
    }
    if (d.wheat && this.water.visible) {
      const wtx = (this.water.material as THREE.MeshStandardMaterial).map;
      if (wtx) {
        wtx.offset.x += dt * 0.05;
        wtx.offset.y += dt * 0.013;
      }
    }
    if (d.funMusic) {
      this.funT -= dt;
      if (this.funT <= 0) {
        this.funT = 0.4 + Math.random() * 0.55;
        this.audio.organ();
      }
    }
    if (d.dayNight) this.updateDayNight(dt);
    void d;

    // 眨眼
    this.blinkTimer -= dt * (this.anchor < 0.5 ? 1.8 : 1) * (1 + (1 - this.sanity));
    if (this.blinkTimer <= 0) this.blink();

    // 相机
    this.bob += moving * dt * 2.6;
    if (this.grounded) {
      this.stepAcc += moving * dt;
      if (this.stepAcc > 1.7) {
        this.stepAcc = 0;
        this.audio.step(d.water > 0 ? 'tile' : this.garage ? 'concrete' : d.surface, running);
      }
    }
    const g = this.grounded ? 1 : 0;
    const bobY = Math.sin(this.bob * 2) * 0.028 * (moving > 0.2 ? 1 : 0) * g;
    const sway = Math.sin(this.bob) * 0.012 * (moving > 0.2 ? 1 : 0) * g;
    let madness = (1 - this.sanity) ** 2;
    if (this.painSick > 0) madness = Math.min(1.6, madness + this.painSick * 0.35);
    if (this.def.toon) {
      const ft = Math.floor(this.totalTime * 13);
      const jx = (hash3(this.seed, ft, 71, 3) - 0.5) * 0.022;
      const jy = (hash3(this.seed, ft, 72, 3) - 0.5) * 0.016;
      this.camera.position.x += jx;
      this.camera.position.y += jy;
    }
    const roll = Math.sin(this.totalTime * 0.37) * madness * 0.05;
    this.camera.position.set(this.px, EYE + this.py + bobY - this.clipPress * 0.12, this.pz);
    this.camera.rotation.set(
      this.pitch + Math.sin(this.totalTime * 0.53) * madness * 0.02,
      this.yaw,
      sway + roll + this.clipPress * 0.06,
    );
    if (this.punchK > 0) this.camera.translateZ(Math.sin((1 - this.punchK / 0.26) * Math.PI) * 0.075);
    const fovTarget = 74 + this.clipPress * 16 + (running ? 4 : 0) + (this.grounded ? 0 : 2.5) + madness * 6;
    this.camera.fov = lerp(this.camera.fov, fovTarget, dt * 3);
    this.camera.updateProjectionMatrix();

    const flashWant = this.flashlightOn && !this.eyesClosed && !d.noFlash ? 9.2 : 0;
    this.flash.intensity = lerp(this.flash.intensity, flashWant, dt * 14);
    this.flashHeld.visible = !this.eyesClosed;
    this.flashHeld.position.set(0.28 + sway * 0.4, -0.34 + bobY * 0.6, -0.48);

    const fog = this.scene.fog as THREE.FogExp2;
    if (d.purple) {
      const k = clamp(Math.sin((1 - Math.max(0, this.purpleT) / 8) * Math.PI) * 0.9, 0, 1);
      fog.color.lerp(this.purpleColor, k * 0.8);
      this.renderer.setClearColor(fog.color);
    }
    fog.density =
      d.fogDensity * (1 + this.clipPress * 1.6 + (1 - this.anchor) * 0.5 + this.eyeLid * 2.5 + madness * 1.1);

    // Wiki 页面提到：Level 6 的"隔音室"——极静，只剩自己的脚步和幻听；Level 5 的耳语与拍肩
    if ((d.silence || d.halluc) && Math.random() < dt * (d.silence ? 0.16 : 0.05))
      this.audio.whisper(clamp(1 - this.sanity, 0.3, 1) * (d.silence ? 1 : 0.6));
    if (d.halluc && Math.random() < dt * 0.03) {
      this.pitch = clamp(this.pitch + (Math.random() - 0.5) * 0.016, -1.35, 1.35);
      this.audio.tap();
    }

    // [Wiki 页面] "步行式"出口：L6 循海浪声、L9 跟路牌——一直朝 +z 走
    if (d.travel) {
      this.travel += Math.max(0, this.vz) * dt;
      if (d.travel.cue === 'waves') {
        // 面向 +z（出口在"北边"）且真的在往前走时，浪最清楚
        const facing = Math.max(0, -Math.cos(this.yaw));
        const align = facing * clamp(moving / 1.6, 0, 1);
        this.waveTimer -= dt * (0.4 + align * 2.2);
        if (this.waveTimer <= 0) {
          this.waveTimer = 2.2 + Math.random() * 2.6;
          this.audio.waveTick(0.25 + align * 0.75);
        }
      }
      if (this.travel >= d.travel.meters) {
        this.travel = 0;
        this.doClip(d.travel.to);
        return;
      }
    }

    // [Wiki 页面] Level 3 的"紫化"：周期性，雾和底光发紫，伴随电弧声
    if (d.purple) {
      if (this.purpleT > 0) {
        this.purpleT -= dt;
        if (Math.random() < dt * 0.9) this.audio.zap(0.4 + Math.random() * 0.6);
      } else {
        this.purpleCool -= dt;
        if (this.purpleCool <= 0) {
          this.purpleT = 7 + Math.random() * 8;
          this.purpleCool = 38 + Math.random() * 50;
        }
      }
    }
    // Wiki 页面提到：Level 1/2 头顶管道随机传来金属敲击声
    if (d.pipes) {
      this.clankTimer -= dt;
      if (this.clankTimer <= 0) {
        this.clankTimer = 5 + Math.random() * 14;
        this.audio.clank();
      }
    }

    // 实体
    this.spawnTimer -= dt;
    if (this.spawnTimer <= 0) {
      this.spawnTimer = 8 + Math.random() * 14;
      if (Math.random() < d.entity.chance + (1 - this.sanity) * 0.45) this.spawnEntity();
      if (d.extraEntity && this.entities.length < 4 && Math.random() < d.extraEntity.chance * 0.2) this.spawnEntity(d.extraEntity.kind);
    }
    this.updateEntities(dt, fwd);
    if (this.clipHappened) {
      this.clipHappened = false;
      return;
    }
    this.audio.drift(this.anchor * this.sanity, this.totalTime);

    this.stateTimer -= dt;
    if (this.stateTimer <= 0) {
      this.stateTimer = 0.08;
      this.cb.onState({
        levelIndex: this.levelIndex,
        anchor: this.anchor,
        sanity: this.sanity,
        clip: this.clipPress,
        depth: this.depth,
        almond: this.almond,
        eyesClosed: this.eyesClosed,
        locked: this.locked,
        softNear: this.softFeel,
        entityNear: this.entityNear,
        airborne: !this.grounded,
        flashlightOn: this.flashlightOn,
        selected: this.selected,
        inv: { ...this.inv },
        waterKind: this.topWater(),
        convert: this.convert,
        pain: this.painT > 0 ? this.painT / 210 : 0,
        night: this.night,
        flash: this.flashT,
      });
    }
  }

  // ---------- 生命周期 ----------

  private onKeyDown = (e: KeyboardEvent) => {
    if (['ArrowUp', 'ArrowDown', 'Space'].includes(e.code)) e.preventDefault();
    this.keys.add(e.code);
  };
  private onKeyUp = (e: KeyboardEvent) => this.keys.delete(e.code);
  private onMouseMove = (e: MouseEvent) => {
    if (!this.locked || this.paused) return;
    const s = 0.0021;
    this.yaw -= e.movementX * s;
    this.pitch = clamp(this.pitch - e.movementY * s, -1.35, 1.35);
  };
  private onMouseDown = (e: MouseEvent) => {
    if (!this.locked || this.paused) return;
    if (e.button === 0) {
      if (this.selected === 0) this.punch();
      else this.useSelected();
    }
    if (e.button === 2) this.toggleFlash();
  };
  private onWheel = (e: WheelEvent) => {
    if (!this.locked || this.paused) return;
    this.selected = ((this.selected + (e.deltaY > 0 ? 1 : -1)) % 5 + 5) % 5;
  };
  private onContext = (e: Event) => e.preventDefault();
  private onLockChange = () => {
    this.locked = document.pointerLockElement === this.canvas;
    this.cb.onLockChange(this.locked);
    if (!this.locked) this.keys.clear();
  };
  private onResize = () => {
    this.renderer.setSize(window.innerWidth, window.innerHeight);
    this.camera.aspect = window.innerWidth / window.innerHeight;
    this.camera.updateProjectionMatrix();
  };

  private bindEvents() {
    window.addEventListener('keydown', this.onKeyDown);
    window.addEventListener('keyup', this.onKeyUp);
    document.addEventListener('mousemove', this.onMouseMove);
    document.addEventListener('mousedown', this.onMouseDown);
    document.addEventListener('wheel', this.onWheel, { passive: true });
    document.addEventListener('contextmenu', this.onContext);
    document.addEventListener('pointerlockchange', this.onLockChange);
    window.addEventListener('resize', this.onResize);
  }

  lock() {
    const first = !this.audio.started;
    this.audio.init();
    this.audio.resume();
    if (first) this.audio.applyLevel(this.def);
    this.canvas.requestPointerLock();
  }

  setPaused(p: boolean) {
    this.paused = p;
    this.audio.setMuted(p);
  }

  setMuted(m: boolean) {
    this.audio.setMuted(m);
  }

  // 换种子 = 重开世界（黑一下，换个地方）
  reseed(seed?: number) {
    this.baseSeed = seed === undefined ? Math.floor(Math.random() * 1e9) | 0 : Math.floor(seed) | 0;
    this.sanity = 1;
    this.anchor = 1;
    this.almond = 0;
    this.inv = { salt: 0, royal: 0, pain: 0, super: 0, giggler: 0 };
    this.painT = 0;
    this.painSick = 0;
    this.fedT = 0;
    this.giggleT = 0;
    this.convert = 0;
    this.depth = 0;
    this.texCache.clear();
    this.doClip(this.levelIndex);
  }

  start() {
    const loop = () => {
      if (this.disposed) return;
      this.raf = requestAnimationFrame(loop);
      const dt = Math.min(this.clock.getDelta(), 0.05);
      if (!this.paused) this.update(dt);
      // Level 94：物理照常跑，画面按 13fps 手工翻页——定格动画不是滤镜，是节奏。
      let renderNow = true;
      if (this.def.toon && !this.paused) {
        this.toonAcc += dt;
        if (this.toonAcc < 1 / 13) renderNow = false;
        else this.toonAcc = 0;
      }
      if (renderNow) this.renderer.render(this.scene, this.camera);
    };
    loop();
  }

  dispose() {
    this.disposed = true;
    cancelAnimationFrame(this.raf);
    window.removeEventListener('keydown', this.onKeyDown);
    window.removeEventListener('keyup', this.onKeyUp);
    document.removeEventListener('mousemove', this.onMouseMove);
    document.removeEventListener('mousedown', this.onMouseDown);
    document.removeEventListener('wheel', this.onWheel);
    document.removeEventListener('contextmenu', this.onContext);
    document.removeEventListener('pointerlockchange', this.onLockChange);
    window.removeEventListener('resize', this.onResize);
    this.audio.dispose();
    this.renderer.dispose();
}
}
