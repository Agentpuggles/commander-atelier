shader_type spatial;
// The front of a card in its sleeve. Lit partly by itself, so that it can be read in a dim room.
uniform sampler2D picture : source_color, filter_linear_mipmap_anisotropic, hint_default_black;
uniform vec4 sleeve : source_color = vec4(0.03, 0.03, 0.04, 1.0);
uniform float own_light = 0.42;
uniform float grey = 0.0;   // cannot attack yet
uniform float dim = 0.0;    // tapped
uniform vec4 flash : source_color = vec4(1.0, 0.1, 0.05, 0.0);
void fragment() {
	vec2 size = vec2(63.0, 88.0);
	vec2 p = abs((UV - 0.5) * size) - (size * 0.5 - 3.2);
	float inside = 3.2 - length(max(p, 0.0)) - min(max(p.x, p.y), 0.0);
	vec3 c = texture(picture, UV).rgb;
	c = mix(c, vec3(dot(c, vec3(0.3, 0.6, 0.1))) * 0.7, grey) * (1.0 - dim);
	float edge = 1.0 - smoothstep(1.0, 1.0 + max(fwidth(inside), 0.05), inside);
	c = mix(c, sleeve.rgb * 0.75, edge);
	ALBEDO = c * 0.8;
	EMISSION = c * own_light + flash.rgb * flash.a;
	ROUGHNESS = 0.5;
	SPECULAR = 0.3;
}
