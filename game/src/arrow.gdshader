shader_type spatial;
render_mode unshaded, cull_disabled, shadows_disabled, depth_draw_never;
// A curved arrow from one place to another. UV.x runs along it, UV.y across.
uniform vec3 from;
uniform vec3 to;
uniform float high = 1.0;
uniform float width = 0.30;
uniform vec4 color : source_color = vec4(1.0);
varying float len;
vec3 way(float t) {
	return mix(from, to, t) + vec3(0.0, high * 4.0 * t * (1.0 - t), 0.0);
}
void vertex() {
	vec3 here = way(UV.x);
	vec3 along = way(UV.x + 0.01) - way(UV.x - 0.01);
	vec3 side = normalize(cross(along, CAMERA_POSITION_WORLD - here));
	VERTEX = here + side * (UV.y - 0.5) * 2.0 * width;
	len = distance(from, to) + high * 1.2;
}
void fragment() {
	float left = (1.0 - UV.x) * len;
	float across = abs(UV.y - 0.5) * 2.0;
	float head = 0.74;
	float half_wide = left < head ? left / head : 0.19 * smoothstep(0.0, 0.2, UV.x) + 0.09;
	float soft = max(fwidth(across), 0.001) * 1.5;
	float body = 1.0 - smoothstep(half_wide - soft, half_wide, across);
	float rim = smoothstep(half_wide - 0.16, half_wide - 0.06, across);
	float flow = 0.5 + 0.5 * sin((UV.x * len - across * 0.35 - TIME * 3.0) * 4.5);
	ALBEDO = mix(color.rgb * (0.65 + 0.55 * flow), color.rgb * 1.5 + 0.12, rim);
	float dash = color.b > 0.75 ? smoothstep(0.15,0.27,fract(left * 1.4)) : 1.0;
	ALPHA = (left < head ? 1.0 : dash) * color.a * body * smoothstep(0.0, 0.03, UV.x) * (left < head ? 1.0 : 0.72 + 0.28 * max(rim, flow));
}
