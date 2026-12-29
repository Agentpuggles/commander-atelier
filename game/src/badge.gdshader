shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
// The plate behind a number on a card.
uniform vec4 color : source_color = vec4(0.05, 0.05, 0.08, 1.0);
uniform vec4 border : source_color = vec4(0.9, 0.85, 0.7, 1.0);
uniform vec2 size = vec2(1.0, 0.5);
void fragment() {
	vec2 p = (UV - 0.5) * size;
	float r = size.y * 0.36;
	vec2 q = abs(p) - (size * 0.5 - r - 0.01);
	float away = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
	float soft = max(fwidth(away), 0.0001);
	float rim = smoothstep(-soft, soft, away + 0.045);
	ALBEDO = mix(color.rgb * (1.25 - 0.6 * UV.y), border.rgb, rim);
	ALPHA = clamp(0.5 - away / soft, 0.0, 1.0) * color.a;
}
