shader_type canvas_item;
render_mode unshaded;

// All movement uses the mission clock. Changing the camera never moves the storm.
uniform sampler2D noise_map : repeat_enable, filter_linear;
uniform float clock;
uniform vec4 weather; // rain, riverside fog, dust, cloud cover
uniform vec2 drift;
uniform sampler2D exposure : repeat_disable, filter_linear;
uniform sampler2D pans : repeat_disable, filter_nearest;
uniform sampler2D biomes : repeat_disable, filter_nearest;
uniform bool reduced;
uniform bool day_enabled = false;
uniform float day_sun = 0.0;
uniform float day_night = 0.0;
uniform float day_hour = 12.0;
uniform float day_cloud = 0.0;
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
	vec2 uv = world/vec2(63000.,30240.);
	vec4 zone = texture(exposure,uv);
	float pan = round(texture(pans,uv).r*255.);
	float shore = texture(biomes,uv).b*255.;
	bool damp = pan==4. || (pan==0. && shore>105.5);
	float rain = weather.x*zone.r;
	float fog = weather.y*zone.g*(damp ? 1. : .42);
	// No emission from wet brine, refinery yards, sheltered warehouses or deep water.
	float dust = weather.z*zone.b*((!damp && (pan==0. || pan==2.)) ? 1. : 0.);
	vec2 wind = drift;
	float a = texture(noise_map, (world - wind) / vec2(1670., 1180.)).r;
	float b = texture(noise_map, (world - wind * 1.73) / vec2(760., 445.)).r;
	float coverage = smoothstep(0.34, 0.68, 0.78 * a + 0.22 * b);
	float shade = (0.035 + 0.14 * weather.w) * coverage + 0.09 * rain;
	vec3 rgb = vec3(0.046, 0.102, 0.162) * shade;
	float opacity = shade;
	float dust_taper = day_enabled ? 1.-.24*clamp(day_sun,0.,1.)*(1.-.35*clamp(day_cloud,0.,1.)) : 1.;
	if (fog + dust > 0.0 && !reduced) {
		float veil = texture(noise_map, (world - wind * (2.42)) / vec2(780., 173.)).r;
		float edge = texture(noise_map, (world - wind * 4.) / vec2(250., 51.)).r;
		float ripples = smoothstep(0.3, 0.69, veil * 0.55 + b * 0.27 + edge * 0.18);
		float mist = fog * (0.06 + 0.22 * ripples);
		float plume = dust * (0.055 + 0.22 * ripples + 0.09 * smoothstep(0.56, 0.75, edge)) * dust_taper;
		rgb += vec3(0.76, 0.835, 0.87) * mist + vec3(0.83, 0.62, 0.33) * plume;
		opacity += mist + plume;
	}
	if (rain > 0.) {
		float spray = rain * streaks(world, 650.) * 0.47;
		if (!reduced) {
			spray += rain * (streaks(world * 1.48, 750.) * 0.29 + puddle(world) * 0.31);
		}
		rgb += vec3(0.71, 0.834, 0.94) * spray;
		opacity += spray;
	}
	if (reduced) {
		rgb += vec3(.76,.835,.87)*fog*.086 + vec3(.83,.62,.33)*dust*.082;
		opacity += fog*.086+dust*.082;
	}
	float light = (1.-coverage)*.028*(1.-weather.w);
	rgb += vec3(.97,.82,.52)*light;
	opacity += light;
	if (!reduced && day_enabled && day_sun + day_night > 0.001) {
		float sun = clamp(day_sun,0.,1.);
		float moon = clamp(day_night,0.,1.);
		float haze = clamp(fog + dust,0.,1.);
		float warm_mix = clamp(sun*(.14 + .10*haze)*(1.-.32*clamp(day_cloud,0.,1.)),0.,.28);
		float cool_mix = clamp(moon*(.12 + .10*haze),0.,.26);
		rgb = mix(rgb,rgb*vec3(1.22,.93,.68)+vec3(.018,.008,.002),warm_mix);
		rgb = mix(rgb,rgb*vec3(.70,.86,1.02),cool_mix);
	}
	COLOR = vec4(rgb/max(.001,opacity),min(.44,opacity));
}
