shader_type canvas_item;
render_mode unshaded;

// Map coordinates stay fixed while panning or zooming. Only the vapour drifts.
uniform sampler2D cloud : repeat_enable, filter_linear;
uniform vec2 observers[32];
uniform int observer_count = 0;
uniform float sight;
uniform vec3 scout;
uniform float clock;
varying vec2 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	float d2 = 1e10;
	for (int i = 0; i < observer_count; i++) {
		vec2 v = world - observers[i];
		d2 = min(d2, dot(v, v));
	}
	vec2 drift = vec2(9.0, 4.0) * clock;
	float haze = texture(cloud, (world + drift) / vec2(1120.0, 750.0)).r;
	float wisps = texture(cloud, (world + drift * 1.47) / vec2(440.0, 280.0)).r;
	float grain = texture(cloud, world / 156.0).r;
	float field = 0.65 * haze + 0.27 * wisps + 0.08 * grain;
	float edge = sqrt(d2) / sight;
	if (scout.z > 0.0) {
		edge = min(edge, distance(scout.xy, world) / scout.z);
	}
	edge += 0.19 * (field - 0.5);
	float bank = smoothstep(0.64, 1.15, edge);
	float far_field = smoothstep(0.96, 1.35, edge);
	vec3 ink = mix(vec3(0.07, 0.10, 0.15), vec3(0.48, 0.53, 0.56), field * field);
	COLOR = vec4(ink, bank * (0.35 + 0.30 * field) + 0.17 * far_field);
}
