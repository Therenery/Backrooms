// 全部声音都是实时合成的：没有音频文件，就像这里没有实体资产。
import type { LevelDef } from './levels';

export class Ambience {
  ctx: AudioContext | null = null;
  master: GainNode | null = null;
  humGain: GainNode | null = null;
  osc1: OscillatorNode | null = null;
  osc2: OscillatorNode | null = null;
  noiseGain: GainNode | null = null;
  noiseFilter: BiquadFilterNode | null = null;
  noiseSrc: AudioBufferSourceNode | null = null;
  started = false;
  muted = false;

  init() {
    if (this.started) return;
    const Ctor =
      (window as unknown as { AudioContext?: typeof AudioContext; webkitAudioContext?: typeof AudioContext })
        .AudioContext ||
      (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
    if (!Ctor) return;
    const ctx = new Ctor();
    this.ctx = ctx;
    this.started = true;

    const master = ctx.createGain();
    master.gain.value = 0.9;
    master.connect(ctx.destination);
    this.master = master;

    const humGain = ctx.createGain();
    humGain.gain.value = 0.0;
    humGain.connect(master);
    this.humGain = humGain;

    const o1 = ctx.createOscillator();
    o1.type = 'sawtooth';
    o1.frequency.value = 108;
    const lp = ctx.createBiquadFilter();
    lp.type = 'lowpass';
    lp.frequency.value = 620;
    o1.connect(lp);
    lp.connect(humGain);
    o1.start();
    this.osc1 = o1;

    const o2 = ctx.createOscillator();
    o2.type = 'sine';
    o2.frequency.value = 54;
    const g2 = ctx.createGain();
    g2.gain.value = 0.55;
    o2.connect(g2);
    g2.connect(humGain);
    o2.start();
    this.osc2 = o2;

    // 底噪
    const len = ctx.sampleRate * 3;
    const buf = ctx.createBuffer(1, len, ctx.sampleRate);
    const data = buf.getChannelData(0);
    let last = 0;
    for (let i = 0; i < len; i++) {
      const w = Math.random() * 2 - 1;
      last = (last + 0.02 * w) / 1.02;
      data[i] = last * 3.2;
    }
    const src = ctx.createBufferSource();
    src.buffer = buf;
    src.loop = true;
    const nf = ctx.createBiquadFilter();
    nf.type = 'bandpass';
    nf.frequency.value = 500;
    nf.Q.value = 0.6;
    const ng = ctx.createGain();
    ng.gain.value = 0.01;
    src.connect(nf);
    nf.connect(ng);
    ng.connect(master);
    src.start();
    this.noiseSrc = src;
    this.noiseGain = ng;
    this.noiseFilter = nf;
  }

  resume() {
    this.ctx?.resume();
  }

  setMuted(m: boolean) {
    this.muted = m;
    if (this.master && this.ctx) {
      this.master.gain.setTargetAtTime(m ? 0 : 0.9, this.ctx.currentTime, 0.2);
    }
  }

  applyLevel(l: LevelDef) {
    if (!this.ctx) return;
    const t = this.ctx.currentTime;
    this.osc1?.frequency.setTargetAtTime(l.hum.freq, t, 0.6);
    if (this.osc1) this.osc1.type = l.hum.type;
    this.osc2?.frequency.setTargetAtTime(l.hum.freq / 2.03, t, 0.8);
    this.humGain?.gain.setTargetAtTime(l.hum.gain, t, 0.8);
    this.noiseGain?.gain.setTargetAtTime(l.hum.noise, t, 0.8);
  }

  // 嗡鸣随清醒度轻微失谐
  drift(lucidity: number, time: number) {
    if (!this.ctx || !this.osc2) return;
    const d = (1 - lucidity) * 6;
    this.osc2.detune.value = Math.sin(time * 0.21) * d * 30;
  }

  step(surface: string, running: boolean) {
    const ctx = this.ctx;
    if (!ctx || this.muted) return;
    const t = ctx.currentTime;
    const dur = 0.16;
    const len = Math.floor(ctx.sampleRate * dur);
    const buf = ctx.createBuffer(1, len, ctx.sampleRate);
    const d = buf.getChannelData(0);
    for (let i = 0; i < len; i++) {
      const env = Math.pow(1 - i / len, surface === 'carpet' ? 3.4 : 2.2);
      d[i] = (Math.random() * 2 - 1) * env;
    }
    const src = ctx.createBufferSource();
    src.buffer = buf;
    const f = ctx.createBiquadFilter();
    f.type = surface === 'tile' ? 'highpass' : 'lowpass';
    f.frequency.value = surface === 'tile' ? 1200 : surface === 'carpet' ? 420 : 800;
    const g = ctx.createGain();
    g.gain.value = (running ? 0.1 : 0.06) * (surface === 'void' ? 0.3 : 1);
    src.connect(f);
    f.connect(g);
    g.connect(this.master!);
    src.start(t);
  }

  // 切出：不是爆炸，是布被撕开又合上
  clip(intensity = 1) {
    const ctx = this.ctx;
    if (!ctx || this.muted) return;
    const t = ctx.currentTime;
    const o = ctx.createOscillator();
    o.type = 'sine';
    o.frequency.setValueAtTime(420, t);
    o.frequency.exponentialRampToValueAtTime(28, t + 1.5);
    const g = ctx.createGain();
    g.gain.setValueAtTime(0.0001, t);
    g.gain.exponentialRampToValueAtTime(0.14 * intensity, t + 0.12);
    g.gain.exponentialRampToValueAtTime(0.0001, t + 1.8);
    o.connect(g);
    g.connect(this.master!);
    o.start(t);
    o.stop(t + 2);

    const len = Math.floor(ctx.sampleRate * 1.2);
    const buf = ctx.createBuffer(1, len, ctx.sampleRate);
    const d = buf.getChannelData(0);
    for (let i = 0; i < len; i++) {
      const env = Math.pow(1 - i / len, 1.6);
      d[i] = (Math.random() * 2 - 1) * env;
    }
    const src = ctx.createBufferSource();
    src.buffer = buf;
    const f = ctx.createBiquadFilter();
    f.type = 'bandpass';
    f.frequency.setValueAtTime(2600, t);
    f.frequency.exponentialRampToValueAtTime(180, t + 1.1);
    f.Q.value = 1.4;
    const g2 = ctx.createGain();
    g2.gain.value = 0.09 * intensity;
    src.connect(f);
    f.connect(g2);
    g2.connect(this.master!);
    src.start(t);
  }

  // 心跳。理智低的时候，它是唯一还在计时的东西。
  heartbeat(strength: number) {
    const ctx = this.ctx;
    if (!ctx || this.muted) return;
    const t = ctx.currentTime;
    for (const [off, f0, f1, g0] of [
      [0, 76, 34, 0.5],
      [0.19, 62, 28, 0.32],
    ] as const) {
      const o = ctx.createOscillator();
      o.type = 'sine';
      o.frequency.setValueAtTime(f0, t + off);
      o.frequency.exponentialRampToValueAtTime(f1, t + off + 0.16);
      const g = ctx.createGain();
      g.gain.setValueAtTime(0.0001, t + off);
      g.gain.exponentialRampToValueAtTime(0.16 * g0 * strength + 0.0001, t + off + 0.02);
      g.gain.exponentialRampToValueAtTime(0.0001, t + off + 0.26);
      o.connect(g);
      g.connect(this.master!);
      o.start(t + off);
      o.stop(t + off + 0.35);
    }
  }

  jump() {
    this.blip(260, 120, 0.16, 0.05, 'sine');
  }

  land(hard: boolean) {
    const ctx = this.ctx;
    if (!ctx || this.muted) return;
    const t = ctx.currentTime;
    const len = Math.floor(ctx.sampleRate * 0.22);
    const buf = ctx.createBuffer(1, len, ctx.sampleRate);
    const d = buf.getChannelData(0);
    for (let i = 0; i < len; i++) d[i] = (Math.random() * 2 - 1) * Math.pow(1 - i / len, 2.6);
    const src = ctx.createBufferSource();
    src.buffer = buf;
    const f = ctx.createBiquadFilter();
    f.type = 'lowpass';
    f.frequency.value = hard ? 520 : 320;
    const g = ctx.createGain();
    g.gain.value = hard ? 0.15 : 0.08;
    src.connect(f);
    f.connect(g);
    g.connect(this.master!);
    src.start(t);
  }

  // 杏仁水：一声很小的、几乎令人安心的玻璃声
  pickup() {
    this.blip(880, 1320, 0.22, 0.045, 'triangle');
  }

  flashClick(on: boolean) {
    this.blip(on ? 420 : 220, on ? 180 : 90, 0.07, on ? 0.06 : 0.04, 'square');
  }

  sip() {
    const ctx = this.ctx;
    if (!ctx || this.muted) return;
    const t = ctx.currentTime;
    const len = Math.floor(ctx.sampleRate * 0.9);
    const buf = ctx.createBuffer(1, len, ctx.sampleRate);
    const d = buf.getChannelData(0);
    for (let i = 0; i < len; i++) {
      const p = i / len;
      const gulp = Math.sin(p * Math.PI * 7) > 0.4 ? 1 : 0.15;
      d[i] = (Math.random() * 2 - 1) * Math.pow(1 - p, 1.2) * gulp;
    }
    const src = ctx.createBufferSource();
    src.buffer = buf;
    const f = ctx.createBiquadFilter();
    f.type = 'bandpass';
    f.frequency.value = 420;
    f.Q.value = 2.2;
    const g = ctx.createGain();
    g.gain.value = 0.2;
    src.connect(f);
    f.connect(g);
    g.connect(this.master!);
    src.start(t);
    this.blip(520, 760, 1.1, 0.02, 'sine');
  }

  // 相位墙靠近时的高频不稳定音
  phase(amount: number) {
    if (!this.ctx || !this.osc1) return;
    this.osc1.detune.setTargetAtTime(amount * 120, this.ctx.currentTime, 0.12);
  }

  private blip(f0: number, f1: number, dur: number, gain: number, type: OscillatorType) {
    const ctx = this.ctx;
    if (!ctx || this.muted) return;
    const t = ctx.currentTime;
    const o = ctx.createOscillator();
    o.type = type;
    o.frequency.setValueAtTime(f0, t);
    o.frequency.exponentialRampToValueAtTime(Math.max(20, f1), t + dur);
    const g = ctx.createGain();
    g.gain.setValueAtTime(0.0001, t);
    g.gain.exponentialRampToValueAtTime(gain, t + dur * 0.16);
    g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
    o.connect(g);
    g.connect(this.master!);
    o.start(t);
    o.stop(t + dur + 0.05);
  }

  // 墙"软掉"时的压力声
  soften(amount: number) {
    if (!this.ctx || !this.noiseFilter || !this.noiseGain) return;
    const t = this.ctx.currentTime;
    this.noiseFilter.frequency.setTargetAtTime(500 + amount * 900, t, 0.1);
  }

  // 幻听：气声般的短促噪声，左右耳随机。Level 6 里"只有你看不见"的那部分声音。
  whisper(strength = 1) {
    const ctx = this.ctx;
    if (!ctx || this.muted) return;
    const t = ctx.currentTime;
    const dur = 0.5 + Math.random() * 0.6;
    const len = Math.floor(ctx.sampleRate * dur);
    const buf = ctx.createBuffer(1, len, ctx.sampleRate);
    const d = buf.getChannelData(0);
    let s0 = 0;
    for (let i = 0; i < len; i++) {
      const p = i / len;
      const env = Math.sin(p * Math.PI) * (0.4 + 0.6 * Math.abs(Math.sin(p * 22 + Math.random())));
      s0 = (s0 + 0.35 * (Math.random() * 2 - 1)) / 1.35;
      d[i] = s0 * env * 0.9;
    }
    const src = ctx.createBufferSource();
    src.buffer = buf;
    const f = ctx.createBiquadFilter();
    f.type = 'bandpass';
    f.frequency.setValueAtTime(1600 + Math.random() * 900, t);
    f.frequency.exponentialRampToValueAtTime(480, t + dur);
    f.Q.value = 3.5;
    const g = ctx.createGain();
    g.gain.value = 0.035 * strength;
    if (ctx.createStereoPanner) {
      const pan = ctx.createStereoPanner();
      pan.pan.value = Math.random() * 1.6 - 0.8;
      src.connect(f); f.connect(g); g.connect(pan); pan.connect(this.master!);
    } else {
      src.connect(f); f.connect(g); g.connect(this.master!);
    }
    src.start(t);
  }

  // 远处管道的金属敲击声：闷、短、有回声尾巴
  clank() {
    const ctx = this.ctx;
    if (!ctx || this.muted) return;
    const t = ctx.currentTime + 0.02;
    this.blip(190, 58, 0.22, 0.028, 'square');
    const len = Math.floor(ctx.sampleRate * 0.5);
    const buf = ctx.createBuffer(1, len, ctx.sampleRate);
    const d = buf.getChannelData(0);
    for (let i = 0; i < len; i++) d[i] = (Math.random() * 2 - 1) * Math.pow(1 - i / len, 3.2);
    const src = ctx.createBufferSource();
    src.buffer = buf;
    const f = ctx.createBiquadFilter();
    f.type = 'bandpass';
    f.frequency.value = 2400;
    f.Q.value = 6;
    const g = ctx.createGain();
    g.gain.value = 0.02;
    src.connect(f); f.connect(g); g.connect(this.master!);
    src.start(t);
  }

  // 拍肩（Level 5：Wiki 页面写到"something tapping their shoulder"）
  tap() {
    this.blip(2200, 700, 0.05, 0.03, 'triangle');
  }

  // 远处的浪：一层薄薄的涌声，只在"对的方向"才更清楚
  waveTick(strength = 1) {
    const ctx = this.ctx;
    if (!ctx || this.muted) return;
    const t = ctx.currentTime;
    const dur = 1.4;
    const len = Math.floor(ctx.sampleRate * dur);
    const buf = ctx.createBuffer(1, len, ctx.sampleRate);
    const d = buf.getChannelData(0);
    let acc = 0;
    for (let i = 0; i < len; i++) {
      const p = i / len;
      const swell = Math.sin(p * p * Math.PI);
      acc = (acc + 0.02 * (Math.random() * 2 - 1)) / 1.02;
      d[i] = acc * swell * 26 * (1 + 0.4 * Math.sin(p * 9));
    }
    const src = ctx.createBufferSource();
    src.buffer = buf;
    const f = ctx.createBiquadFilter();
    f.type = 'lowpass';
    f.frequency.value = 480;
    const g = ctx.createGain();
    g.gain.value = 0.03 * strength;
    src.connect(f); f.connect(g); g.connect(this.master!);
    src.start(t);
  }

  // 电弧（Level 3）
  zap(strength = 1) {
    const ctx = this.ctx;
    if (!ctx || this.muted) return;
    const t = ctx.currentTime;
    const len = Math.floor(ctx.sampleRate * 0.12);
    const buf = ctx.createBuffer(1, len, ctx.sampleRate);
    const d = buf.getChannelData(0);
    for (let i = 0; i < len; i++) {
      const p = i / len;
      d[i] = (Math.random() * 2 - 1) * (p < 0.08 ? p / 0.08 : Math.pow(1 - (p - 0.08) / 0.92, 2.2)) * (Math.random() < 0.7 ? 1 : 0.2);
    }
    const src = ctx.createBufferSource();
    src.buffer = buf;
    const f = ctx.createBiquadFilter();
    f.type = 'highpass';
    f.frequency.value = 1800;
    const g = ctx.createGain();
    g.gain.value = 0.05 * strength;
    src.connect(f); f.connect(g); g.connect(this.master!);
    src.start(t);
    this.blip(90, 30, 0.1, 0.02 * strength, 'square');
  }


  // ---------- 第三批：近战 / 物品 / 派对 / Jerry ----------

  private noiseBurst(dur: number, fn: (p: number, i: number, len: number) => number, filter: [BiquadFilterType, number] | null, gain: number) {
    const ctx = this.ctx!;
    const t = ctx.currentTime;
    const len = Math.floor(ctx.sampleRate * dur);
    const buf = ctx.createBuffer(1, len, ctx.sampleRate);
    const d = buf.getChannelData(0);
    for (let i = 0; i < len; i++) d[i] = fn(i / len, i, len);
    const src = ctx.createBufferSource();
    src.buffer = buf;
    let node: AudioNode = src;
    if (filter) {
      const f = ctx.createBiquadFilter();
      f.type = filter[0];
      f.frequency.value = filter[1];
      node.connect(f);
      node = f;
    }
    const g = ctx.createGain();
    g.gain.value = gain;
    node.connect(g);
    g.connect(this.master!);
    src.start(t);
  }

  // 拳头砸进"人形"的闷响
  thud(strength = 1) {
    const ctx = this.ctx;
    if (!ctx || this.muted) return;
    this.noiseBurst(0.16, (p) => (Math.random() * 2 - 1) * Math.exp(-p * 26) * 0.9 + Math.sin(p * 620) * Math.exp(-p * 18) * 0.6, ['lowpass', 700], 0.16 * strength);
  }

  // 挥空的破风声
  whoosh() {
    const ctx = this.ctx;
    if (!ctx || this.muted) return;
    this.noiseBurst(0.22, (p) => (Math.random() * 2 - 1) * Math.sin(p * Math.PI) * 0.8, ['bandpass', 1300], 0.05);
  }

  // 火盐爆燃（Wiki 页面提到：碎裂即高温爆燃）
  boom() {
    const ctx = this.ctx;
    if (!ctx || this.muted) return;
    this.noiseBurst(0.8, (p) => (Math.random() * 2 - 1) * Math.exp(-p * 5.5) * 1.6 + Math.sin(p * 220) * Math.exp(-p * 4) * 0.9, ['lowpass', 2400], 0.3);
    const t = ctx.currentTime;
    const o = ctx.createOscillator();
    o.type = 'sine';
    o.frequency.setValueAtTime(70, t);
    o.frequency.exponentialRampToValueAtTime(26, t + 0.55);
    const g = ctx.createGain();
    g.gain.setValueAtTime(0.28, t);
    g.gain.exponentialRampToValueAtTime(0.001, t + 0.6);
    o.connect(g);
    g.connect(this.master!);
    o.start(t);
    o.stop(t + 0.62);
  }

  // 驱笑剂喷雾
  spray() {
    const ctx = this.ctx;
    if (!ctx || this.muted) return;
    this.noiseBurst(0.55, (p) => (Math.random() * 2 - 1) * (1 - p) * 0.7, ['highpass', 2600], 0.07);
  }

  // 吃皇家口粮（白色凝胶，"吃过最好的东西"）
  eat() {
    const ctx = this.ctx;
    if (!ctx || this.muted) return;
    this.noiseBurst(0.4, (p) => (Math.random() * 2 - 1) * Math.exp(-p * 9) * Math.sin(p * 44) * 0.8, ['lowpass', 900], 0.08);
  }

  // 派对客的"欢呼"——离近了听是噪音墙
  cheer(strength = 1) {
    const ctx = this.ctx;
    if (!ctx || this.muted) return;
    this.noiseBurst(0.7, (p) => {
      const voices = Math.sin(p * 2100 + Math.sin(p * 30) * 6) * 0.5 + Math.sin(p * 1550) * 0.3 + (Math.random() * 2 - 1) * 0.4;
      return voices * Math.sin(p * p * Math.PI) * 1.2;
    }, ['bandpass', 1500], 0.045 * strength);
  }

  // Jerry 信徒的诵念（被同化时的最后一课）
  chant() {
    const ctx = this.ctx;
    if (!ctx || this.muted) return;
    const t = ctx.currentTime;
    for (let k = 0; k < 6; k++) {
      const o = ctx.createOscillator();
      o.type = 'triangle';
      o.frequency.setValueAtTime(110 + (k % 2) * 55, t + k * 0.42);
      o.frequency.linearRampToValueAtTime(96 + (k % 3) * 40, t + k * 0.42 + 0.3);
      const g = ctx.createGain();
      g.gain.setValueAtTime(0.0001, t + k * 0.42);
      g.gain.exponentialRampToValueAtTime(0.05, t + k * 0.42 + 0.08);
      g.gain.exponentialRampToValueAtTime(0.0001, t + k * 0.42 + 0.4);
      o.connect(g);
      g.connect(this.master!);
      o.start(t + k * 0.42);
      o.stop(t + k * 0.42 + 0.42);
    }
  }

  // 液态痛苦的中途症状：咳
  cough() {
    const ctx = this.ctx;
    if (!ctx || this.muted) return;
    this.noiseBurst(0.3, (p) => (Math.random() * 2 - 1) * (p < 0.35 ? p / 0.35 : Math.exp(-(p - 0.35) * 7)) * 1.2, ['lowpass', 620], 0.09);
  }

  // Level Fun：走调的派对风琴（风琴+音乐盒之间，永远差半个音）
  organ() {
    const ctx = this.ctx;
    if (!ctx || this.muted) return;
    const t = ctx.currentTime;
    const scale = [262, 294, 330, 392, 440, 523, 587];
    const n = scale[Math.floor(Math.random() * scale.length)] * (Math.random() < 0.25 ? 2 : 1);
    const det = Math.random() < 0.3 ? n * 1.031 : n;
    for (const f of [det, det * 2.003]) {
      const o = ctx.createOscillator();
      o.type = 'square';
      o.frequency.value = f;
      const g = ctx.createGain();
      g.gain.setValueAtTime(0.0001, t);
      g.gain.exponentialRampToValueAtTime(f > 600 ? 0.012 : 0.02, t + 0.03);
      g.gain.exponentialRampToValueAtTime(0.0001, t + 0.5);
      o.connect(g);
      g.connect(this.master!);
      o.start(t);
      o.stop(t + 0.52);
    }
  }

  dispose() {
    try {
      this.osc1?.stop();
      this.osc2?.stop();
      this.noiseSrc?.stop();
      this.ctx?.close();
    } catch {
      /* noop */
    }
    this.started = false;
  }
}
