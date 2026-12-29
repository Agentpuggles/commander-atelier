shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never, blend_add;
// Light that runs outwards over the table, or a pillar of it.
uniform vec4 color : source_color = vec4(1.0);
uniform float t = 0.0;      // 0 to 1
uniform float rays = 0.0;
uniform bool pillar = false;
void fragment() {
	float a;
	if (pillar) {
		a = pow(UV.y, 2.2) * (0.6 + 0.4 * sin(UV.x * 50.0 + t * 9.0)) * sin(3.14159 * sqrt(t)) * 0.4;
	} else {
		vec2 p = (UV - 0.5) * 2.0;
		float r = length(p);
		float ring = exp(-pow((r - 0.15 - 0.75 * sqrt(t)) / (0.05 + 0.05 * t), 2.0));
		float star = rays * pow(0.5 + 0.5 * cos(atan(p.y, p.x) * 12.0 + t * 2.0), 6.0) * smoothstep(1.0, 0.1, r);
		a = (ring * 0.8 + star * 0.45 + 0.25 * exp(-r * r * 9.0)) * (1.0 - t) * smoothstep(1.0, 0.85, r);
	}
	ALBEDO = color.rgb * 1.3;
	ALPHA = clamp(a * color.a, 0.0, 1.0);
}
