shader_type spatial;
render_mode cull_disabled, shadows_disabled;
// A card that leaves the table: it burns away from the edge, or fades into light.
uniform sampler2D picture : source_color, filter_linear_mipmap, hint_default_black;
uniform sampler2D pattern : filter_linear, repeat_enable, hint_default_white;
uniform vec4 color : source_color = vec4(1.0, 0.4, 0.08, 1.0);
uniform float t = 0.0;
void fragment() {
	float n = texture(pattern, UV * 1.7).r * 0.75 + 0.35 * length(UV - 0.5);
	float left = 1.05 - t * 1.15 - n;
	if (left < 0.0) discard;
	ALBEDO = texture(picture, UV).rgb * 0.7;
	EMISSION = ALBEDO * 0.4 + color.rgb * 3.0 * smoothstep(0.12, 0.0, left);
}
