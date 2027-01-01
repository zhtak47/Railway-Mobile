shader_type canvas_item;
render_mode unshaded, blend_disabled;

// One read before the HUD. Never sample TIME, so pause and checkpoint restores
// select exactly the same grade. Intermediate values are in display RGB.
uniform sampler2D scene : hint_screen_texture, repeat_disable, filter_nearest;
uniform vec3 shade_rgb;
uniform vec3 sky_rgb;
uniform vec3 warm_rgb;
uniform float night;
uniform float sun;
uniform float lit;
uniform float coast;

void fragment() {
	vec3 src = textureLod(scene, SCREEN_UV, 0.0).rgb;
	float luma = dot(src,vec3(.2126,.7152,.0722));
	float sheen = smoothstep(.18,.88,luma);
	// Copper in direct light, violet in shade. Avoid painting over black steel.
	vec3 warm = src * mix(vec3(.78,.69,.79), vec3(1.18,.96,.81),sheen);
	warm += warm_rgb * (.05 + .14 * sheen) + vec3(.024,.007,.032) * (1.-sheen);
	vec3 base = mix(src,warm,sun);
	vec3 cool = mix(src,vec3(luma),.32) * mix(vec3(.32,.49,.70),vec3(.35,.55,.72),coast);
	cool += shade_rgb * (.08 + .055 * (1.-sheen)) + sky_rgb * sheen * sheen * .125;
	vec3 graded = mix(base,cool,night);
	// Keep signal cores, illuminated windows and tracer highlights readable.
	float brass = smoothstep(.74,.98,src.r)*smoothstep(.21,.46,src.r-src.b);
	float signal_core = smoothstep(.55,.89,src.g)*smoothstep(.12,.34,src.g-src.r);
	float white = smoothstep(.82,1.,luma);
	float lights = max(max(brass, signal_core),white);
	graded = mix(graded,src,lights * max(lit,sun*.68));
	COLOR = vec4(graded,1.);
}

