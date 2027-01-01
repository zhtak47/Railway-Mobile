shader_type canvas_item;
render_mode unshaded;

// All movement uses the mission clock. Changing the camera never moves the storm.
uniform sampler2D noise_map : repeat_enable, filter_linear;
uniform float clock;
uniform vec4 weather; // rain, riverside fog, dust, cloud cover
uniform float flash;
uniform bool reduced;
varying vec2 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 0., 1.)).xy;
}

float grain(vec2 cell) {
	vec3 p = fract(vec3(cell.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p += dot(p, p.yzx + 33.33);
	return fract((p.x + p.y) * p.z);
}

float streaks(vec2 p, float speed) {
	p.x -= p.y * 0.3;
	p.y -= speed * clock;
	vec2 size = vec2(32.0, 79.0);
	vec2 cell = floor(p / size);
	vec2 centre = vec2(grain(cell), grain(cell.yx + 5.));
	vec2 delta = abs(fract(p / size) - 0.18 - centre * 0.64) * size;
	return (1. - smoothstep(0.0, 1.1, delta.x)) * (1. - smoothstep(1., 13., delta.y)) * (0.55 + 0.45 * centre.x);
}

float puddle(vec2 p) {
	vec2 tile = p / vec2(61., 48.);
	vec2 cell = floor(tile);
	float t = fract(clock * 1.65 + grain(cell));
	vec2 offset = vec2(grain(cell + 11.), grain(cell.yx + 37.));
	float d = length((fract(tile) - 0.21 - 0.58 * offset) * vec2(61., 83.));
	return (1. - smoothstep(0.1, 1.2, abs(d - 9.0 * t))) * (1. - t);
}

void fragment() {
	vec2 wind = vec2(29., 6.) * clock;
	float a = texture(noise_map, (world - wind) / vec2(1670., 1180.)).r;
	float b = texture(noise_map, (world - wind * 1.73) / vec2(760., 445.)).r;
	float coverage = smoothstep(0.34, 0.68, 0.78 * a + 0.22 * b);
	float shade = (0.035 + 0.14 * weather.w) * coverage + 0.09 * weather.x;
	vec3 rgb = vec3(0.046, 0.102, 0.162) * shade;
	float opacity = shade;
	// A light veil at rail height. The dense layer follows the banks below.
	float veil = weather.y * (.016 + .048 * smoothstep(.19,.79,.65*a+.35*b));
	rgb += vec3(.72,.78,.81) * veil;
	opacity += veil;
	if (weather.z > 0.) {
		float drift = texture(noise_map, (world - wind*4.9) / vec2(930.,494.)).r;
		float dust = weather.z * (.062 + .22 * smoothstep(.31,.73,.55*drift+.45*b));
		rgb += vec3(.83,.62,.33) * dust;
		opacity += dust;
	}
	if (weather.x > 0.) {
		float spray = weather.x * streaks(world, 650.) * 0.47;
		if (!reduced) {
			spray += weather.x * (streaks(world * 1.48, 750.) * 0.29 + puddle(world) * 0.31);
		}
		rgb += vec3(0.71, 0.834, 0.94) * spray;
		opacity += spray;
	}
	float light = flash * (1. - 0.7 * SCREEN_UV.y) + (1. - coverage) * 0.032 * (1. - weather.w);
	rgb += mix(vec3(0.97, 0.82, 0.52), vec3(0.82, 0.91, 1.0), step(0.01, flash)) * light;
	opacity += light;
	COLOR = vec4(rgb / max(0.001, opacity), min(0.51, opacity));
}
