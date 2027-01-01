shader_type canvas_item;
render_mode unshaded;

// Strips share a single set of pigments. UV.y runs across each cut in the ground.
uniform int surface : hint_enum("Ballast", "River", "Road", "Ruts", "Furrows", "Apron", "Runway", "Platform", "Pier");
uniform sampler2D grain : repeat_enable, filter_linear;
uniform sampler2D earth : source_color, repeat_enable, filter_linear_mipmap;
uniform float river_clock;
uniform vec3 day_glint;
varying vec2 world;
varying vec3 tint;

void vertex() {
	world = VERTEX;
	tint = COLOR.rgb;
}

void fragment() {
	float wash = texture(grain, world / 476.0).r - 0.5;
	float grit = texture(grain, world / 92.0).r - 0.5;
	vec3 dirt = texture(earth, world / 411.0, -0.83).rgb * vec3(0.92,0.97,1.0);
	float dust = dot(dirt, vec3(0.35, 0.5, 0.15)) - 0.31;
	float grainy = 0.56 * wash + 0.38 * grit + dust;
	float side = abs(UV.y * 2.0 - 1.0);
	float wear = side + 0.33 * grainy;
	float alpha = 1.0;
	vec3 col = dirt;

	if (surface == 0) {
		// A broken, gravelly shoulder instead of a hard parallel outline.
		vec3 shale = vec3(0.265,0.254,0.223) + dust * 1.10 + grit * 0.13;
		col = mix(shale, dirt * 1.02, smoothstep(0.40, 0.70, wear));
		alpha = 1.0 - smoothstep(0.59, 0.91, wear);
	} else if (surface == 1) {
		float bank = side + 0.26 * wash + 0.15 * grit + 0.14 * dust;
		// Silt, cool sky reflection and broken, horizontal ripples.
		vec2 t = vec2(river_clock * 5.3, river_clock * 12.6);
		float swell = texture(grain, (world - t * .35) / vec2(1410.,1250.)).r;
		vec2 bend = (vec2(swell,wash+.5)-.5)*vec2(45.,15.);
		float eddy = texture(grain, (world + bend - t * .64) / vec2(742.,552.)).r;
		vec2 wave_uv = world + bend * .42 + t * .23;
		float wave = texture(grain, wave_uv / vec2(287.,64.)).r;
		wave = mix(wave,texture(grain,(wave_uv*vec2(1.,.88)+vec2(0.,world.x*.19)-t*.47)/vec2(204.,58.)).r,.32);
		float blink = smoothstep(0.76, 0.96, wave - 0.16 + 0.33 * eddy);
		vec3 water = mix(vec3(0.165,0.235,0.246), vec3(0.465,0.548,0.538), mix(eddy,swell,.54));
		water += .085 * (wave - .5) + .19 * blink + wash * .036;
		float streak = (1.-smoothstep(.015,.26,abs(UV.y-.50-.105*day_glint.z+.1*wash)));
		water += (vec3(.46,.21,.058)*day_glint.x + vec3(.08,.12,.18)*day_glint.y)
			* streak * (.135+.48*smoothstep(.43,.73,wave)+.35*blink) * (.65+.65*swell);
		water = mix(water, vec3(0.26,0.30,0.226) + 0.68 * dust + 0.18 * grit, smoothstep(0.27, 0.64, bank));
		vec3 stones = dirt * mix(0.63,1.29,smoothstep(0.59,0.70,bank)) + 0.15 * grit;
		col = mix(water, stones, smoothstep(0.575,0.620,bank));
		col += 0.24 * (1.0 - smoothstep(0.0,0.014,abs(bank - 0.585))) * eddy;
		alpha = 1.0 - smoothstep(0.72,0.96,bank);
	} else if (surface == 2) {
		vec3 macadam = vec3(0.329,0.315,0.277) + dust * 0.66 + 0.13 * grainy;
		float track = 1.0 - smoothstep(0.018,0.092,abs(abs(side - 0.22) - 0.105));
		col = mix(macadam - 0.065 * track, dirt * 1.12, smoothstep(0.39, 0.58, wear));
		float paint = 1.0 - smoothstep(0.005,0.021,abs(side - 0.412));
		paint += (1.0 - smoothstep(0.003,0.018,side)) * step(0.53, fract(UV.x * 91.0));
		col = mix(col, vec3(0.81,0.762,0.59), paint * smoothstep(-0.16,0.23,grainy));
		alpha = 1.0 - smoothstep(0.63,0.93,wear);
	} else if (surface == 3) {
		float wheel = abs(side - 0.35 + 0.065 * wash + 0.04 * grit);
		col = dirt * (1.16 - 0.42 * (1.0 - smoothstep(0.01,0.15,wheel)));
		alpha = (1.0 - smoothstep(0.40,0.91,wear)) * (0.74 + grit * 0.5) * (1.0 - smoothstep(0.70,0.99,UV.x + 0.12 * grainy));
	} else if (surface == 4) {
		float row = fract(UV.y * 19.0 + 0.22 * wash + 0.26 * grit);
		float ridge = smoothstep(0.1,0.37,row) - smoothstep(0.46,0.97,row);
		float border = max(abs(UV.x - 0.5)*2.0,side);
		col = mix(dirt, tint + 0.23 * grainy + 0.58 * dust, (0.22 + 0.60 * ridge) * smoothstep(-0.45,0.05,grainy));
		col *= 0.88 + 0.26 * smoothstep(0.76,0.94,border);
		alpha = 1.0 - smoothstep(0.85,1.0,border + 0.103 * grainy);
	} else if (surface == 5) {
		vec2 dist = min(UV,vec2(1.0) - UV);
		vec2 metres = dist / max(fwidth(UV),vec2(0.0001));
		float edge = min(metres.x,metres.y) + grainy * 65.0;
		vec2 joint = abs(fract((world + 0.57 * grit) / vec2(112., 75.)) - 0.5);
		float seam = smoothstep(0.485, 0.50, max(joint.x, joint.y)) * smoothstep(-0.29,0.06,grainy);
		float oil = 1.0 - smoothstep(-0.30,-0.14,0.91 * wash + dust + 0.22 * grit);
		vec3 stone = vec3(0.386,0.372,0.328) + 0.175 * grainy + 0.63 * dust - seam * 0.102 - oil * 0.077;
		col = mix(dirt * 1.20, stone, smoothstep(9.0,40.0,edge));
		alpha = smoothstep(0.0,32.0,edge);
	} else if (surface == 6) {
		col = vec3(0.257,0.25,0.23) + 0.23 * grainy + 0.30 * dust;
		float ends = abs(2.0 * UV.x - 1.0);
		float stripe = step(0.82,ends) * step(ends,0.924) * step(0.5,fract(UV.y * 11.0));
		stripe += step(side,0.027) * step(0.5,fract(UV.x * 18.0)) * step(ends,0.81);
		col = mix(col,vec3(0.79,0.75,0.65),stripe * smoothstep(-0.29,0.11,grainy));
		alpha = 1.0 - smoothstep(0.80,0.98,side + 0.13 * grainy);
	} else if (surface == 7) {
		float strip = 1.0 - smoothstep(0.0,0.044,abs(side - 0.77));
		float joint = step(0.967,fract(UV.x * 22.0));
		col = vec3(0.499,0.478,0.407) + dust * 0.65 + 0.16 * grainy - vec3(joint * 0.134);
		col = mix(col,vec3(0.96,0.743,0.34),strip * 0.81);
		col *= 1.0 - 0.51 * smoothstep(0.85,0.96,side);
	} else {
		float timber = fract(UV.x * 25.0 + 0.09 * grit);
		float fibres = texture(grain, world / vec2(14.0, 185.0)).r;
		float change = fract(floor(UV.x * 25.0) * 0.618);
		float seam = smoothstep(0.01,0.14,timber) - smoothstep(0.83,1.0,timber);
		col = vec3(0.47,0.364,0.246) + 0.48 * dust + change * 0.09 + 0.15 * (fibres - 0.5);
		col *= (0.55 + 0.45 * seam) * (1.0 - 0.63 * smoothstep(0.82,0.98,side));
	}
	COLOR = vec4(col,alpha);
}
