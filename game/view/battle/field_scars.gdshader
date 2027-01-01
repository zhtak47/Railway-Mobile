shader_type canvas_item;
render_mode unshaded;

// Moist earth, exposed strata and loose shale use the same pigments as the map.
uniform sampler2D grain : repeat_enable, filter_linear;
uniform sampler2D earth : source_color, repeat_enable, filter_linear_mipmap;
varying vec2 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 0., 1.)).xy;
}

void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float field = texture(grain, world / 411.0).r - 0.5;
	float stone = texture(grain, world / 93.0).r - 0.5;
	vec3 soil = texture(earth, world / 305.0, -0.62).rgb;
	float grit = dot(soil, vec3(0.38,0.52,0.10)) - 0.31;
	float r = length(p);
	vec2 n = p / max(r, 0.002);
	float streak = texture(grain, n * 0.61 + world / 677.).r - 0.5;
	float d = r + 0.21 * field + 0.115 * stone + 0.073 * streak + 0.12 * grit;
	float shade = dot(n,vec2(0.49,0.73));
	float bowl = 1.0 - smoothstep(0.18, 0.45, d);
	float lip = smoothstep(0.33,0.48,d) * (1.0 - smoothstep(0.48,0.62,d));
	float crust = 1.0 - smoothstep(0.56, 0.87, d + streak * 0.31 + field * 0.18);
	float light = smoothstep(0.24, 0.4, d) * (1.0 - smoothstep(0.42, 0.48, d));
	// Opposite sides of the inner slope and the raised rim catch the sun.
	vec3 col = soil * vec3(0.77,0.73,0.68) + vec3(0.013,0.020,0.022);
	col *= 1.0 - 0.68 * bowl + 0.27 * stone + 0.34 * field + grit;
	col += (0.084 + 0.135 * shade) * light + (0.026 - 0.104 * shade + 0.28 * stone) * lip;
	col += 0.13 * smoothstep(0.33,0.53,grit + stone * 0.61) * crust;
	float alpha = (1.0-smoothstep(0.74,0.99,r)) * mix(0.0, 0.98, crust);
	COLOR = vec4(col, alpha * COLOR.a);
}

