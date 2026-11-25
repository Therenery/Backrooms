shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;

// 平面镜。mirror_tex 是镜像相机渲染出来的一整帧。
// 四个角在镜像纹理里的 UV 由 CPU 每帧算好传进来，片元里按 Quad 的 UV 双线性插值。
// 镜面是平面，四点映射就是精确的，也不依赖 MODEL_MATRIX 在不同渲染模式下的行为。
uniform sampler2D mirror_tex : filter_linear, repeat_disable;
uniform vec2 uv_tl = vec2(0.0, 0.0);
uniform vec2 uv_tr = vec2(1.0, 0.0);
uniform vec2 uv_bl = vec2(0.0, 1.0);
uniform vec2 uv_br = vec2(1.0, 1.0);
uniform vec4 tint : source_color = vec4(0.94, 0.96, 0.93, 1.0);
// 镜面不是完美的：边缘一圈略暗，像用久了的镀银层。
uniform float edge_dark : hint_range(0.0, 0.5) = 0.16;

void fragment() {
	vec2 top = mix(uv_tl, uv_tr, UV.x);
	vec2 bot = mix(uv_bl, uv_br, UV.x);
	vec2 suv = mix(top, bot, UV.y);
	vec3 c = texture(mirror_tex, suv).rgb;
	float edge = smoothstep(0.0, 0.05, UV.x) * smoothstep(0.0, 0.05, 1.0 - UV.x)
		* smoothstep(0.0, 0.05, UV.y) * smoothstep(0.0, 0.05, 1.0 - UV.y);
	c *= mix(1.0 - edge_dark, 1.0, edge);
	ALBEDO = c * tint.rgb;
	ALPHA = 1.0;
}
