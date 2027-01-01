shader_type canvas_item;
// Over the room and under the panels: the corners step back, and glow red when you lose life.
uniform float dark = 0.5;
uniform float hurt = 0.0;
void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float far = dot(p * vec2(0.80, 0.66), p * vec2(0.80, 0.66));
	float shade = dark * smoothstep(0.30, 1.12, far);
	float red = hurt * smoothstep(0.34, 1.25, dot(p, p) * 0.72);
	COLOR = vec4(mix(vec3(0.012, 0.008, 0.008), vec3(0.62, 0.03, 0.02), red / max(0.001, max(shade, red))), max(shade, red * 0.72));
}
