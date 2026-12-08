shader_type canvas_item;
// 全屏后处理：冷月光调色 + 暗角 + 轻微色差 + 扫描线。F3 关闭即为“画面变平”。

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform vec3 tint = vec3(0.90, 1.0, 1.14);
uniform float vignette = 1.35;
uniform float aberration = 0.0014;

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 q = uv - 0.5;
	float edge = dot(q, q);
	vec2 off = vec2(aberration * (0.4 + edge * 3.0), 0.0);
	vec3 c;
	c.r = texture(screen_tex, uv + off).r;
	c.g = texture(screen_tex, uv).g;
	c.b = texture(screen_tex, uv - off).b;

	c = c * tint + vec3(0.0, 0.006, 0.02);
	// 高光轻微泛光：亮部向白色推一点，霓虹更“发光”
	float lum = dot(c, vec3(0.299, 0.587, 0.114));
	c += c * smoothstep(0.55, 1.0, lum) * 0.25;

	c *= clamp(1.0 - edge * vignette, 0.0, 1.0);
	float scan = 0.965 + 0.035 * sin(uv.y * 1200.0);
	c *= scan;
	COLOR = vec4(c, 1.0);
}
