shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
// A soft light around a card: it can be used, is chosen, or is a target.
uniform vec4 color : source_color = vec4(1.0);
void fragment() {
	vec2 size = vec2(63.0, 88.0) + 18.0;
	vec2 p = abs((UV - 0.5) * size) - (vec2(63.0, 88.0) * 0.5 - 3.2);
	float away = length(max(p, 0.0)) + min(max(p.x, p.y), 0.0) - 3.2;
	float line = 1.0 - smoothstep(1.2, 2.6, away);
	ALBEDO = color.rgb * 1.5;
	ALPHA = color.a * max(line, 0.7 * pow(clamp(1.0 - away / 9.0, 0.0, 1.0), 2.0)) * (0.85 + 0.15 * sin(TIME * 4.0));
}
