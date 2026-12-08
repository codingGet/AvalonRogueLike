shader_type canvas_item;
// 角色精灵：受击闪白 + 阵营色霓虹描边（F3 光影关闭时 glow=0）。

uniform vec4 flash_color : source_color = vec4(1.0);
uniform float flash : hint_range(0.0, 1.0) = 0.0;
uniform vec4 outline_color : source_color = vec4(0.22, 0.84, 1.0, 1.0);
uniform float glow : hint_range(0.0, 2.0) = 1.0;
uniform float pulse = 0.0;
varying vec4 vmod;

void vertex() {
	vmod = COLOR;
}

void fragment() {
	vec4 c = texture(TEXTURE, UV);
	vec2 px = TEXTURE_PIXEL_SIZE * 3.0;
	float around = 0.0;
	around = max(around, texture(TEXTURE, UV + vec2(px.x, 0.0)).a);
	around = max(around, texture(TEXTURE, UV - vec2(px.x, 0.0)).a);
	around = max(around, texture(TEXTURE, UV + vec2(0.0, px.y)).a);
	around = max(around, texture(TEXTURE, UV - vec2(0.0, px.y)).a);
	float edge = clamp(around - c.a, 0.0, 1.0) * glow * (0.55 + 0.45 * pulse);
	vec3 rgb = mix(c.rgb, flash_color.rgb, flash * c.a);
	vec3 col = mix(outline_color.rgb * 1.3, rgb, c.a);
	COLOR = vec4(col, max(c.a, edge)) * vec4(1.0, 1.0, 1.0, vmod.a);
}
