shader_type canvas_item;
render_mode unshaded;

// River mist is below the girders. Use progressively softer noise on the
// larger banks so a pan never reveals rows of repeated fine texture.
uniform sampler2D cloud : repeat_enable, filter_linear_mipmap;
uniform sampler2D river_x : repeat_disable, filter_linear;
uniform vec4 river_scale;
uniform float clock;
uniform float amount;
uniform float warmth;
uniform bool reduced;
varying vec2 world;

void vertex() {
	world = (MODEL_MATRIX * vec4(VERTEX, 0., 1.)).xy;
}

void fragment() {
	vec4 track = texture(river_x, vec2(.5,(world.y/river_scale.y*256.+.5)/257.));
	vec2 centre = river_scale.x * (track.rb + track.ga / 255.);
	vec2 distance_to_bank = abs(centre - world.x) - river_scale.zw;
	float shore = min(distance_to_bank.x,distance_to_bank.y);
	// Broad low pools move downstream. Smaller eddies shear along the shore.
	vec2 flow = world - vec2(4.6,9.8) * clock;
	float basin = textureLod(cloud, flow / vec2(2940.,3390.), 2.2).r;
	float fold = textureLod(cloud, vec2(flow.x*.80+flow.y*.60,flow.y*.80-flow.x*.60) / 1680.
		+ vec2(.0021,-.0007)*clock, 1.85).r;
	float detail = .5;
	if (!reduced) {
		vec2 uv = world + (vec2(basin,fold)-.5)*135. - vec2(7.5,13.)*clock;
		detail = textureLod(cloud, uv / vec2(925.,1025.), 1.6).r;
	}
	float drift = shore + (fold-.5)*360. + (detail-.5)*110.;
	float mask = (1.-smoothstep(28.,480.,drift)) * (.54+.46*smoothstep(-460.,-50.,drift));
	float density = smoothstep(.27,.74,.49*basin+.36*fold+.15*detail);
	vec3 haze = mix(vec3(.704,.789,.84),vec3(.878,.825,.756),warmth*.62);
	COLOR = vec4(haze,amount * mask * (.065+.31*density));
}
