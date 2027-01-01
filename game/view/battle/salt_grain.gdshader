shader_type canvas_item;
render_mode unshaded;

// Reuse the valley's ground materials. The three survey channels carry
// vegetation, bare rock and shore height continuously across sheet seams.
uniform sampler2D earth : repeat_enable, source_color, filter_linear_mipmap;
uniform sampler2D meadow : repeat_enable, source_color, filter_linear_mipmap;
uniform sampler2D grain : repeat_enable, filter_linear;
uniform sampler2D biomes : repeat_disable, filter_linear;
uniform sampler2D pans : repeat_disable, filter_nearest;
uniform sampler2D exposure : repeat_disable, filter_linear;
uniform sampler2D pad_edges : repeat_disable, filter_linear;
uniform float wetness;
uniform vec2 drift;
uniform bool reduced;
uniform bool day_enabled = false;
uniform float day_sun = 0.0;
uniform float day_night = 0.0;
uniform float day_hour = 12.0;
uniform vec2 day_axis = vec2(0.,1.);
uniform float day_cloud = 0.0;
varying vec2 ground;

void vertex() {
	ground = (MODEL_MATRIX * vec4(VERTEX,0.,1.)).xy;
}

void fragment() {
	vec3 c = texture(TEXTURE,UV).rgb;
	vec3 b = texture(biomes,ground/vec2(63000.,30240.)).rgb;
	vec2 d = mat2(vec2(.8,.6),vec2(-.6,.8))*ground;
	float cloud = texture(grain,d/3280.).r-.5;
	float scrub = texture(grain,ground/720.).r-.5;
	float grit = texture(grain,d/148.).r-.5;
	vec2 field = ground + vec2(21.,-13.)*scrub;
	vec3 fine = texture(earth,field/525.,-.73).rgb;
	vec3 coarse = texture(earth,d/1100.,-.58).rgb;
	vec3 grass = texture(meadow,field/614.,-.68).rgb;
	vec2 uv = ground/vec2(63000.,30240.);
	vec4 zone = texture(exposure,uv);
	float pan = round(texture(pans,uv).r*255.);
	// Break up the baked contour at the tidal line in world space. No
	// camera or clock dependence, including at tile boundaries.
	float tide = b.b + .035*scrub + .016*grit;
	float sea = (pan<.5) ? smoothstep(.462,.55,tide) : 0.;
	bool brine = pan==4.;
	bool crystal = pan==3.;
	float water = brine ? 1. : sea;
	float wear = .68*cloud+scrub+.42*grit;
	float herbs = smoothstep(.21,.72,b.r + .87*wear)*(1.-smoothstep(.2,.52,b.g));
	// Leave concrete and baked roads their own pigment, with fine gravel on top.
	float soil = smoothstep(.023,.097,c.r-c.b);
	vec3 land = mix(c,c*vec3(1.07,.98,.9),b.g);
	land += (fine-coarse)*vec3(.89,.84,.78) + vec3(grit*.073+scrub*.039);
	land = mix(land,grass*vec3(.88,.95,.81),herbs*soil*.77);
	land *= 1. + (.25*cloud+.14*scrub+.12*grit)*soil;
	// Bleached patches and evaporite seams outside the eastern ponds.
	float salt = zone.b;
	float crust = smoothstep(.14,.37,wear+.7*(fine.r-coarse.r)) * (1.-b.g);
	land = mix(land,vec3(.91,.855,.714)+.6*(fine-coarse),salt*crust*soil*.59);
	if (crystal) {
		// Crystallizers have a fixed chalky skin rather than ocean waves.
		land = mix(c,vec3(.95,.90,.79),.11+.46*smoothstep(.11,.37,wear+.55*grit));
	} else if (pan==2.) {
		land = c*(1.+.16*grit+.09*scrub);
	}
	float rim = texture(pad_edges,uv).r;
	float grade = smoothstep(.13,.70,rim+rim*(.62*scrub+.51*grit));
	vec3 ballast = vec3(.535,.458,.369)+.83*(fine-coarse)+.18*scrub+.10*grit+.13*cloud;
	land = mix(land,ballast,grade*.87*(1.-step(1.5,pan)));
	float damp = zone.r*wetness;
	land *= mix(vec3(1.),vec3(.78,.84,.89),damp);
	land += vec3(.06,.07,.08)*smoothstep(.18,.32,wear)*damp;
	float fringe = (1.-smoothstep(.012,.085,abs(tide-.505)))*float(pan<.5);
	// Damp sand at the waterline instead of a hard white fringe.
	vec3 wet = mix(c,vec3(.245,.52,.55)+.35*scrub+.21*grit,.44*fringe);
	land = mix(land,vec3(.66,.59,.46)+.38*(fine-coarse)+.17*scrub,.34*fringe);
	float swell = 0.0;
	if (water>.0 && !reduced) {
		swell = texture(grain,(ground-drift*.31)/vec2(540.,207.)).r;
		float wake = texture(earth,(ground-drift*.71)/vec2(2030.,211.)).r-coarse.r;
		vec3 glint = vec3(.54,.87,.94)*(.35*wake+.12*(swell-.5));
		wet += glint*(brine ? .24 : 1.);
		float lip = .57*(1.-smoothstep(.008,.057,abs(tide-.515)));
		wet += vec3(.17,.18,.16)*sea*lip*smoothstep(.31,.72,swell);
	}
	// Day colours are additive only: daylight off or noon skips this block
	// and leaves the old full weather, wetness and glint path byte-for-byte intact.
	if (water>.0 && !reduced && day_enabled && day_sun + day_night > 0.001) {
		float sun = clamp(day_sun,0.,1.);
		float moon = clamp(day_night,0.,1.);
		float cloud_gate = 1.-.38*clamp(day_cloud,0.,1.);
		vec2 axis = normalize(day_axis);
		float across = dot(ground,vec2(-axis.y,axis.x));
		float along = dot(ground,axis);
		float streak_noise = texture(grain,vec2(across/730.,along/2600.)-drift*.00017).r;
		float streak_broad = texture(grain,(ground-drift*.24)/vec2(2900.,1150.)).r;
		float streak = smoothstep(.57,.77,streak_noise*.68+streak_broad*.32);
		float wave_calm = mix(.55,1.,smoothstep(.18,.72,swell));
		float sun_glint = streak*sun*cloud_gate*wave_calm;
		vec3 day_glint = vec3(1.,.70,.38)*sun_glint*(brine ? .105 : .075);
		float moon_glint = moon*cloud_gate*(.035+.040*smoothstep(.18,.76,swell));
		day_glint += vec3(.32,.56,.82)*moon_glint;
		wet = min(wet+day_glint*water,vec3(.96));
	}
	COLOR = vec4(mix(land,wet,water),1.);
}
