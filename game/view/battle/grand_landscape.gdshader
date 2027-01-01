shader_type canvas_item;
render_mode unshaded;

uniform sampler2D earth : source_color, repeat_enable, filter_linear_mipmap;
uniform sampler2D grain : repeat_enable, filter_linear;
uniform sampler2D regions : repeat_disable, filter_linear;
uniform vec2 extent;
varying vec2 world;

void vertex() {
	world = VERTEX;
}

void fragment() {
	// All three scales stay fixed to the map when the train or camera moves.
	vec2 p = world * vec2(0.94, 1.17);
	float wash = texture(grain, p / 3770.0).r - 0.5;
	float brush = texture(grain, p / 714.0).r - 0.5;
	float cut = texture(grain, p / 133.0).r - 0.5;
	vec3 region = texture(regions, (world + vec2(245.0, 158.0) * (brush + 0.36 * cut)) / extent).rgb;
	float woods = region.g;
	float dry = region.r;
	float scars = region.b;

	vec2 field = world + vec2(10.0, -28.0) * brush;
	vec3 pasture = texture(TEXTURE, field / 686.0, -0.76).rgb;
	mat2 turn = mat2(vec2(0.8, 0.6),vec2(-0.6, 0.8));
	vec3 grass = mix(pasture, texture(TEXTURE, turn * field / 513.0, -0.76).rgb, smoothstep(-0.17, 0.18, wash + 0.53 * brush));
	vec3 mud = texture(earth, field / 541.0, -0.74).rgb * vec3(0.88,0.94,0.995);
	float exposure = 1.0 + 0.31 * wash + 0.18 * brush + 0.11 * cut;
	grass *= mix(vec3(0.80,0.94,1.20), vec3(0.58,0.78,0.82), woods);
	grass *= mix(vec3(1.0), vec3(1.21,1.05,0.88), dry);
	mud *= mix(vec3(1.0), vec3(1.19,1.14,1.09), dry);
	mud *= mix(vec3(1.0), vec3(0.68,0.69,0.7), scars);
	float wear = 0.63 * wash + brush + 0.52 * cut + 0.44 * dry + 0.52 * scars - 0.23 * woods;
	float bare = smoothstep(0.045, 0.36, wear + 0.74 * (mud.g - grass.g));
	COLOR = vec4(mix(grass, mud, bare) * exposure, 1.0);
}
