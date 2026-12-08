shader_type canvas_item;
render_mode unshaded;
uniform bool animate = true;

// 世界坐标固定的稀疏星点与深靛蓝雾，低画质冻结时间。
void fragment() {
	vec2 p = UV * vec2(192.0, 192.0);
	vec2 cell = floor(p);
	float h = fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);
	float t = animate ? TIME : 0.0;
	float mist = sin(UV.x * 13.0 + t * 0.035) * sin(UV.y * 17.0 - t * 0.025) * 0.5 + 0.5;
	vec3 base = mix(vec3(0.006, 0.008, 0.025), vec3(0.018, 0.025, 0.065), UV.y * 0.5 + mist * 0.5);
	float star = (1.0 - smoothstep(0.015, 0.07, length(fract(p) - vec2(0.5)))) * step(0.982, h);
	float pulse = 0.45 + 0.25 * sin(t * 0.65 + h * 50.0);
	COLOR = vec4(base + vec3(0.06, 0.45, 0.55) * star * pulse, 1.0);
}
