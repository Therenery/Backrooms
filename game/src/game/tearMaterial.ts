import * as THREE from 'three';
import { hash3, smoothNoise2, clamp } from './rng';

// 切出点的几何：不是矩形。是一块边缘参差、带豁口的碎片。
// 用极坐标 + 低频噪声定大形 + 高频哈希打豁口，生成凹凸多边形再三角剖分。
export function makeTearGeometry(w: number, h: number, seed: number): THREE.ShapeGeometry {
  const N = 38;
  const pts: THREE.Vector2[] = [];
  for (let k = 0; k < N; k++) {
    const a = (k / N) * Math.PI * 2;
    const ca = Math.cos(a);
    const sa = Math.sin(a);
    // 2~4 个大瓣：让整体轮廓明显偏斜，而不是圆
    const lobes = 0.68 + 0.32 * Math.sin(a * 3 + seed * 1.7) * Math.cos(a * 2 - seed);
    // 低频噪声：轮廓的起伏
    const n = smoothNoise2(seed, ca * 1.9, sa * 1.9);
    // 高频哈希：撕裂的毛边与豁口
    const jag = hash3(seed, k * 7 + 1, k * 13 + 3, 5);
    const notch = hash3(seed, k * 3 + 11, k * 5 + 17, 9) < 0.13 ? -0.3 : 0;
    const r = clamp(lobes * (0.6 + 0.52 * n) + (jag - 0.5) * 0.3 + notch, 0.32, 1.14);
    pts.push(new THREE.Vector2(ca * r * w, sa * r * h));
  }
  const geo = new THREE.ShapeGeometry(new THREE.Shape(pts), 3);
  // ShapeGeometry 的 uv 直接等于顶点坐标，重映射到 0..1
  const pos = geo.attributes.position as THREE.BufferAttribute;
  const uv = geo.attributes.uv as THREE.BufferAttribute;
  for (let i = 0; i < pos.count; i++) {
    uv.setXY(i, pos.getX(i) / (2 * w) + 0.5, pos.getY(i) / (2 * h) + 0.5);
  }
  uv.needsUpdate = true;
  return geo;
}

// 切出点材质：模拟两张贴图在同一个面上"叠错了"的显示错误（Z-fighting）。
// 不是条纹。做法是把片元的屏幕深度按低精度量化：两层共面的贴图各偏移
// ±eps，量化后谁大谁显形，打平的区域退化成像素级噪声——离得越远块越大，
// 视角一动整个图案就翻一遍，这正是显卡深度精度不足时的真实故障感。
//
// 每种切出点随机绑一个"相位源"（mode），决定它如何响应观察者：
//   0 明灭     —— 亮度/可见性随机爆闪，有时整块隐进墙里
//   1 位置     —— 花纹相位绑定观察者的空间坐标，走动即翻面
//   2 朝向     —— 相位绑定视线方向角，头转一丝，全局翻转
//   3 速度     —— 静止时近似冻结，移动越快花纹沸腾、沿移动方向拖行
export function makeTearMaterial(texSrc: THREE.Texture, texDst: THREE.Texture): THREE.ShaderMaterial {
  const uniforms = THREE.UniformsUtils.merge([
    THREE.UniformsLib.fog,
    {
      texSrc: { value: texSrc },
      texDst: { value: texDst },
      repSrc: { value: new THREE.Vector2(1, 1) },
      repDst: { value: new THREE.Vector2(1, 1) },
      size: { value: new THREE.Vector2(1, 1) },
      rotDst: { value: 0 },
      time: { value: 0 },
      seed: { value: 0 },
      mode: { value: 0 },
      opacity: { value: 1 },
      playerSpeed: { value: 0 },
      playerDir: { value: new THREE.Vector2(0, 0) },
    },
  ]);

  return new THREE.ShaderMaterial({
    uniforms,
    fog: true,
    side: THREE.DoubleSide,
    transparent: true,
    depthWrite: false,
    // 相对真实墙面轻微前推，保证"错误"显示在墙皮之上，
    // 打架只发生在贴图的这两层之间，而不是和几何体本身。
    polygonOffset: true,
    polygonOffsetFactor: -2,
    polygonOffsetUnits: -2,
    vertexShader: /* glsl */ `
      #include <fog_pars_vertex>
      varying vec2 vUv;
      varying vec2 vLocal;
      varying vec3 vWorld;
      varying vec3 vNormalW;
      varying float vDepth;
      void main() {
        vUv = uv;
        vLocal = position.xy;
        vec4 wp = modelMatrix * vec4(position, 1.0);
        vWorld = wp.xyz;
        vNormalW = normalize(mat3(modelMatrix) * normal);
        vec4 mvPosition = viewMatrix * wp;
        vDepth = -mvPosition.z;
        gl_Position = projectionMatrix * mvPosition;
        #include <fog_vertex>
      }
    `,
    fragmentShader: /* glsl */ `
      #include <fog_pars_fragment>
      uniform sampler2D texSrc; // 你现在所在的这一层
      uniform sampler2D texDst; // 这个切出点通向的那一层
      uniform vec2 repSrc;
      uniform vec2 repDst;
      uniform vec2 size;
      uniform float rotDst;
      uniform float time;
      uniform float seed;
      uniform float mode;
      uniform float opacity;
      uniform float playerSpeed;
      uniform vec2 playerDir;
      varying vec2 vUv;
      varying vec2 vLocal;
      varying vec3 vWorld;
      varying vec3 vNormalW;
      varying float vDepth;

      float hash12(vec2 p) {
        vec3 p3 = fract(vec3(p.xyx) * 0.1031);
        p3 += dot(p3, p3.yzx + 33.33);
        return fract((p3.x + p3.y) * p3.z);
      }

      void main() {
        vec3 viewDir = normalize(cameraPosition - vWorld);
        float ndv = dot(viewDir, vNormalW);

        // ---------- 深度打架：两共面层 ±eps，量化到低精度，比谁赢 ----------
        // 掠射时层间距被透视压扁，用更大的 eps 补偿，保证斜看也在打
        float eps = 0.0000035 + 0.000012 * (1.0 - abs(ndv));
        // 深度越远，量化网格越粗：远处是成片的错块，近处是细密噪点
        float prec = exp2(17.0) / (1.0 + vDepth * 0.85);

        // 相位源：mode 决定"什么在扰动这场打架"
        float phase = 0.0;
        float boilRate = 8.0;
        vec2 drift = vec2(0.0);
        if (mode < 0.5) {
          // 明灭：相位纯粹由时间驱动
          phase = floor(time * 30.0 + seed * 11.0);
          boilRate = 26.0;
        } else if (mode < 1.5) {
          // 位置：观察者站哪、走到哪，花纹就跟到哪
          phase = floor(dot(cameraPosition, vec3(9.13, 5.37, 7.51)) * 6.0);
          boilRate = 6.0 + playerSpeed * 10.0;
        } else if (mode < 2.5) {
          // 朝向：视线方向量化成 ~0.3° 的档位，转一点点就整片翻面
          float ang = atan(viewDir.z, viewDir.x);
          phase = floor(ang * 927.0 + ndv * 340.0);
          boilRate = 9.0 + abs(fract(ang * 58.0) - 0.5) * 22.0;
        } else {
          // 速度：静止近乎冻结，动起来沿移动方向拖行、越动越沸
          phase = floor(dot(vWorld.xz, vec2(3.7, 5.1)) * 2.0);
          drift = playerDir * floor(time * (0.5 + playerSpeed * 7.0)) * 0.033;
          boilRate = 0.6 + playerSpeed * 26.0;
        }

        float zA = floor((gl_FragCoord.z + eps) * prec);
        float zB = floor((gl_FragCoord.z - eps) * prec);
        float tie = step(abs(zA - zB), 0.5); // 量化分不出胜负 → 像素噪声裁决

        float px = hash12(floor(gl_FragCoord.xy * 0.85) + drift + phase + seed * 7.0);
        float fight = step(0.5, mix(step(0.5, zA - zB), step(0.5, px), tie));

        // 沸腾：故障画面永远在抖，量化边界上的像素逐帧翻转
        float jitter = step(0.72, hash12(floor(gl_FragCoord.xy * 0.5) + floor(time * boilRate) * 3.1 + seed));
        fight = mix(fight, 1.0 - fight, jitter);

        // 偶发的大块错帧（像显存被改写了几十个像素）
        float blkN = hash12(floor(gl_FragCoord.xy / 9.0) + floor(time * 7.0) * 0.731 + phase * 0.137 + seed);
        fight = mix(fight, step(0.5, hash12(blkN + floor(time * 7.0))), step(0.9, blkN));

        // ---------- 两层贴图 ----------
        vec4 cSrc = texture2D(texSrc, vUv * repSrc);
        vec2 uvD = vUv - 0.5;
        float cs = cos(rotDst), sn = sin(rotDst);
        vec2 uvR = vec2(uvD.x * cs - uvD.y * sn, uvD.x * sn + uvD.y * cs) + 0.5
                 + vec2(seed * 0.23, seed * 0.17);
        vec4 cDst = texture2D(texDst, uvR * repDst);

        vec3 col = mix(cSrc.rgb, cDst.rgb, fight);

        // 掠射角：目标层多露一点脸（深度测试输得越多）
        col = mix(col, cDst.rgb, (1.0 - abs(ndv)) * 0.25 * fight);

        // ---------- 明灭闪烁（仅 mode 0 显著，其余模式保留一点呼吸） ----------
        float g = floor(time * 4.5 + seed * 3.0);
        float burst = hash12(vec2(g, floor(time * 0.9) + seed * 1.7));
        float fast = hash12(vec2(floor(time * 24.0), g + seed));
        float off = mode < 0.5
          ? step(0.55, burst) * step(0.42, fast)
          : step(0.93, hash12(vec2(floor(time * 3.0), g)));
        col *= 1.0 - off * 0.82;
        float alpha = opacity * (1.0 - off * 0.72);

        // 边缘：参差轮廓的毛边，略微压暗并撕裂
        float rad = length(vLocal / max(size, vec2(1e-4)));
        float rim = smoothstep(0.62, 1.02, rad);
        col *= 1.0 - rim * 0.35;
        col = mix(col, cDst.rgb * 0.75, rim * step(0.5, hash12(vLocal * 40.0 + time)));
        alpha *= 1.0 - rim * 0.35;

        if (alpha < 0.02) discard;
        gl_FragColor = vec4(col, clamp(alpha, 0.0, 1.0));
        #include <fog_fragment>
      }
    `,
  });
}
