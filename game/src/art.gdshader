shader_type canvas_item;
// The painting of a card, cut to the shape of the panel, with round corners and a shade for the words on it.
uniform vec2 size = vec2(216.0, 132.0);
uniform float round_by = 9.0;
uniform float zoom = 1.0;
uniform int shade = 0;            // 0: dark below, 1: dark on the left, 2: none
uniform float light = 1.0;
const float ART = 0.83 * 63.0 / (0.395 * 88.0);

void fragment() {
	float want = size.x / size.y;
	float have = ART;
	vec2 uv = UV - vec2(0.5, 0.42);
	if (want > have) uv.y *= have / want; else uv.x *= want / have;
	uv = uv / zoom + vec2(0.5, 0.42);
	vec3 c = texture(TEXTURE, clamp(uv, 0.0, 1.0)).rgb;
	if (shade == 0) c *= mix(1.0, 0.10, smoothstep(0.30, 0.96, UV.y));
	else if (shade == 1) c *= mix(0.12, 0.92, smoothstep(0.12, 0.92, UV.x));
	vec2 d = abs(UV - 0.5) * size - size * 0.5 + round_by;
	float far = length(max(d, 0.0)) + min(max(d.x, d.y), 0.0) - round_by;
	COLOR = vec4(c * light, COLOR.a * (1.0 - smoothstep(-1.0, 0.3, far)));
}
