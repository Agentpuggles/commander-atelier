shader_type spatial;
// The back and the edge of a card: a sleeve in the colour of its owner. On a pile the edge shows the single cards.
uniform sampler2D pattern : filter_linear_mipmap_anisotropic, hint_default_white; // red: shade, green: gold, blue: light on the gold
uniform vec4 color : source_color = vec4(0.1, 0.15, 0.4, 1.0);
uniform float own_light = 0.22;
uniform float cards = 1.0;
uniform bool edge = false;
void fragment() {
	vec3 c;
	if (edge) {
		float n = UV.y * cards;
		float one = fract(sin(floor(n) * 91.7) * 437.5);
		float line = smoothstep(0.0, 0.25, fract(n)) * smoothstep(1.0, 0.75, fract(n));
		float seen = clamp(1.0 - fwidth(n) * 0.9, 0.0, 1.0);
		c = mix(color.rgb * 0.55, vec3(0.8, 0.76, 0.68), 0.30 + 0.25 * one) * mix(0.75, 0.45 + 0.65 * line, seen);
	} else {
		vec3 t = texture(pattern, UV).rgb;
		c = mix(color.rgb * (0.25 + 0.75 * t.r), vec3(0.88, 0.72, 0.42) * (0.35 + 0.65 * t.b), t.g);
	}
	ALBEDO = c * 0.85;
	EMISSION = c * own_light;
	ROUGHNESS = 0.45;
	SPECULAR = 0.35;
}
