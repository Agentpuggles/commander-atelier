shader_type spatial;
// Four woven mats on the room felt. Coordinates follow the player at each seat.
uniform sampler2D cloth : source_color, filter_linear_mipmap_anisotropic, repeat_enable, hint_default_white;
uniform sampler2D cloth_normal : hint_normal, filter_linear_mipmap_anisotropic, repeat_enable;
uniform vec2 half_size = vec2(16.9, 8.2);
uniform vec3 tint[4] : source_color;
uniform float active[4];        // 0 to 1
uniform float sweep[4];         // 0 to 1 while a turn begins, 1 = over
uniform float hurt[4];          // -1 to 1: life won or lost
uniform vec4 places[20];        // x, z, half width, half height of the piles
uniform vec3 pointer = vec3(0.0, 0.0, 0.0); // x, z, how much the places show
varying vec3 at;
void vertex() {
	at = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}
float boxdist(vec2 p, vec2 halfdim, float r){
	vec2 q = abs(p) - halfdim + r;
	return min(max(q.x,q.y),0.0)+length(max(q,vec2(0.0)))-r;
}
float stroke(float d, float w, float aa){
	return 1.0-smoothstep(w-aa,w+aa,abs(d));
}
uniform int phase_index=-1;
float fill_shape(float d, float aa) {
	return 1.0 - smoothstep(-aa, aa, d);
}
float cut_corner(vec2 p, vec2 halfdim, float cut) {
	vec2 q = abs(p) - halfdim;
	return max(max(q.x, q.y), (q.x + q.y + cut) * 0.7071);
}
float diamond(vec2 p, float size, float aa) {
	return fill_shape((abs(p.x) + abs(p.y) - size) * 0.7071, aa);
}
void fragment(){
	vec2 p = at.xz;
	int s = p.x < 0. ? (p.y > 0. ? 0 : 1) : (p.y < 0. ? 2 : 3);
	vec2 uv = vec2((abs(p.x)-12.65)*((s%2==0)?-1.:1.), 15.84-abs(p.y));
	vec2 centered = uv - vec2(0.,7.);
	vec2 q = abs(centered);
	float aa = clamp(length(fwidth(p))*0.5,0.006,0.080);
	float edge = boxdist(centered, vec2(12.4,7.), 0.54);
	float inside = fill_shape(edge,aa);
	vec3 dye = tint[s];
	vec3 weave = texture(cloth,p/6.5).rgb;
	float grain = clamp(dot(weave,vec3(11.7)),0.57,1.5);
	float turn = active[s];
	// Different depths of dye keep the four felts equally dark under the room lights.
	vec3 pigment = dye / max(0.45, max(dye.r,max(dye.g,dye.b)));
	vec3 felt = vec3(0.014,0.016,0.018) + pigment * vec3(0.085,0.065,0.080);
	felt *= grain * (1.07 - 0.19*dot(q/vec2(12.4,7.),q/vec2(12.4,7.)));
	vec3 gold = vec3(0.84,0.53,0.21);
	vec3 thread = mix(pigment,vec3(0.91,0.78,0.56),0.33);
	vec3 accent = vec3(0.);
	// Bound edge, dyed piping, and a narrow foil line with clipped corners.
	felt *= 0.36 + 0.64*fill_shape(edge+0.28,aa);
	float border = cut_corner(centered,vec2(11.94,6.55),0.52);
	float seam = stroke(edge+0.145,0.071,aa);
	accent += (0.40+turn*0.55) * (pigment+0.06)*seam;
	accent += gold * (0.30+0.48*turn) * stroke(border,0.023,aa);
	vec2 tip = q-vec2(11.48,6.09);
	float filigree = stroke((tip.x+tip.y+0.12)*0.707,0.027,aa) * fill_shape(abs(tip.x-tip.y)-0.38,aa);
	accent += gold*0.66*max(filigree,diamond(tip-0.14,0.16,aa));

	// Open playing surface with ruled sides and a diamond at the land division.
	float pillar = stroke(abs(uv.x)-7.14,0.024,aa)*fill_shape(abs(uv.y-6.46)-5.54,aa);
	float divide = stroke(uv.y-6.02,0.025,aa)*fill_shape(abs(uv.x)-6.92,aa)*smoothstep(0.21,0.42,abs(uv.x));
	vec2 pip = vec2(abs(uv.x)-7.14,uv.y-6.02);
	accent += thread * 0.34 * max(pillar,divide);
	accent += gold*0.56*(diamond(pip,0.14,aa)+diamond(vec2(uv.x,pip.y),0.19,aa));
	// Exile, library and graveyard are shaded recesses in the same felt.
	vec2 zone = uv - vec2(uv.x<0.?-9.28:9.38,uv.x>0. && uv.y>6.74?9.53:3.96);
	float well = cut_corner(zone,vec2(1.65,2.38),0.29);
	felt *= 1.-0.34*fill_shape(well,aa);
	accent += mix(thread*0.37,gold*0.79,smoothstep(3.35,3.66,abs(zone.x)+abs(zone.y)))*stroke(well,0.033,aa);
	accent += gold*0.28*stroke(zone.y+1.49,0.025,aa)*fill_shape(abs(zone.x)-1.13,aa);

	// The life counter is a brass dial, with the player's number drawn by the table.
	vec2 dial = uv-vec2(-9.28,9.76);
	float r = length(dial);
	float bevel = 0.58+0.35*dot(dial,vec2(-0.45,0.89))/max(0.1,r);
	float teeth = smoothstep(0.25,0.85,cos(atan(dial.y,dial.x+0.0001)*24.));
	felt *= 1.-0.74*fill_shape(length(dial+vec2(0.,0.085))-1.64,aa);
	accent += gold*bevel*(stroke(r-1.54,0.087,aa)+0.75*stroke(r-1.20,0.027,aa));
	accent += thread*0.72*teeth*stroke(r-1.338,0.065,aa);
	accent += gold*diamond(vec2(abs(dial.x)-1.56,dial.y),0.18,aa);
	accent += abs(hurt[s])*(hurt[s]>0.?vec3(0.1,0.6,0.3):vec3(0.9,0.12,0.06))*exp(-abs(r-1.44)*2.9);

	// Phase track just inside the far seam.
	float track = cut_corner(uv-vec2(0.,12.855),vec2(7.14,0.602),0.30);
	felt *= 1.-0.54*fill_shape(track,aa);
	accent += thread*0.37*stroke(track,0.029,aa);
	if(phase_index>=0) {
		vec2 offset = uv-vec2(float(phase_index-4)*1.54,12.855);
		float marker = cut_corner(offset,vec2(0.724,0.59),0.18);
		accent += turn*gold*(0.21*fill_shape(marker,aa)+0.66*stroke(marker,0.04,aa));
	}
	vec3 base = weave*(0.79-0.49*exp(-abs(edge)*3.5));
	if (abs(p.y)<1.8) {
		for(int i=0;i<4;i++){
			for(int j=3;j<5;j++){
				vec4 v = places[i*5+j];
				float d = boxdist(p-v.xy,v.zw,0.13);
				accent += (0.63*tint[i]+gold*0.11)*stroke(d,0.034,aa);
				base *= 1.-0.48*fill_shape(d,aa);
			}
		}
	}
	ALBEDO = mix(base,felt,inside);
	EMISSION = accent + felt*inside*0.19;
	NORMAL_MAP = texture(cloth_normal,p/6.5).rgb;
	NORMAL_MAP_DEPTH = 0.56;
	ROUGHNESS = 0.92;
	SPECULAR = 0.10;
}
