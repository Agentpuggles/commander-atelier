shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;

// A camera-facing glint anchored in world space. The hollow centre keeps life totals legible.
uniform vec4 tint : source_color = vec4(1.0);
uniform float progress : hint_range(0, 1) = 0.0;
uniform float seed = 0.0;
uniform bool hollow = false;

void vertex() {
	MODELVIEW_MATRIX = mat4(1.0);
	MODELVIEW_MATRIX[3] = VIEW_MATRIX * MODEL_MATRIX[3];
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float t = progress;
	float fade = smoothstep(0.0, 0.065, t) * (1.0 - smoothstep(0.18, 1.0, t));
	float pulse = exp(-6.0 * t);
	float glint = exp(-abs(p.y) * 95.0 - abs(p.x) * 2.7);
	float halo = exp(-r * 6.0);
	// Each angular sector carries one tapered streak, slowing as it moves away.
	float angle = atan(p.y, p.x + 0.00001) * (38.0 / TAU) + seed;
	float noise = fract(sin(floor(angle) * 91.17 + seed) * 3412.3);
	float head = mix(0.32, 0.96, noise) * (1.0 - (1.0 - t) * (1.0 - t));
	float w = max(fwidth(r), 0.002);
	float side = abs(fract(angle) - 0.5) * r * TAU / 38.0;
	float ray = 1.0 - smoothstep(0.001, 0.004 + w, side);
	float trail = smoothstep(head - 0.15 + 0.11*t, head, r) * (1.0 - smoothstep(head, head + w, r));
	float sparks = ray * trail * smoothstep(0.065, 0.23, r) * (0.4 + noise);
	float mask = hollow ? smoothstep(0.12, 0.25, r) : 1.0;
	float light = pulse * (glint * 3.2 + halo * 1.8) + sparks;
	ALBEDO = mix(tint.rgb, vec3(1.0), glint * pulse) * 1.8;
	ALPHA = clamp(light * fade * mask * tint.a * (1.0 - smoothstep(0.85, 1.0, r)), 0.0, 1.0);
}
