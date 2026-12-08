shader_type canvas_item;
// 角色“霓虹棋子”：把方形头像裁成圆形，加阵营色光环与外发光，受击闪白。

uniform vec4 ring_color : source_color = vec4(0.22, 0.84, 1.0, 1.0);
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform float glow : hint_range(0.0, 2.0) = 1.0;
uniform float pulse = 0.0;      // 蓄力/预警时外圈脉冲
uniform float zoom = 0.84;      // 裁掉原图自带的彩色边框

void fragment() {
	float m = COLOR.a;
	vec2 p = UV * 2.0 - 1.0;
	float d = length(p);
	vec2 uv = (UV - 0.5) * zoom + 0.5;
	vec3 tex = texture(TEXTURE, uv).rgb;
	vec3 col = mix(tex, vec3(1.0), flash);

	float body = 1.0 - smoothstep(0.78, 0.80, d);
	float ring = smoothstep(0.76, 0.79, d) * (1.0 - smoothstep(0.86, 0.89, d));
	float halo = (1.0 - smoothstep(0.86, 1.0, d)) * smoothstep(0.80, 0.88, d);
	halo *= glow * (0.55 + 0.45 * pulse);

	vec3 rc = ring_color.rgb * (1.25 + pulse * 0.8);
	vec3 c = mix(col, rc, ring);
	float a = max(body, ring);
	c = mix(ring_color.rgb, c, a);
	a = max(a, halo);
	COLOR = vec4(c, a * m);
}
