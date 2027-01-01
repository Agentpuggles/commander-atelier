shader_type spatial;
render_mode unshaded, shadows_disabled, depth_draw_never, blend_add;
// Lights up the part of your mat where the card you hold will lie.
uniform vec2 size = vec2(14.0, 5.0);
uniform float lit = 0.0;
void fragment() {
	vec2 p = abs((UV - 0.5) * size) - size * 0.5 + 0.3;
	float edge = -(length(max(p, 0.0)) + min(max(p.x, p.y), 0.0) - 0.3);
	float rim = exp(-max(edge, 0.0) * 3.4) * (0.75 + 0.25 * sin(TIME * 4.0));
	ALBEDO = vec3(0.25, 0.95, 0.80);
	ALPHA = lit * (0.05 + 0.45 * rim) * smoothstep(0.0, 0.05, edge);
}
