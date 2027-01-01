shader_type canvas_item;
render_mode unshaded;
uniform sampler2D grain : repeat_enable, filter_linear;
uniform sampler2D earth : source_color, repeat_enable, filter_linear_mipmap;
uniform float wetness;
varying vec2 world;
void vertex(){
	world = (MODEL_MATRIX * vec4(VERTEX,0.,1.)).xy;
}
void fragment(){
	float wash = texture(grain,world/352.).r-.5;
	float worn = texture(grain,world/106.).r-.5;
	vec3 dirt = texture(earth,world/411.,-.8).rgb;
	float fleck = dot(dirt,vec3(.36,.48,.16))-.31;
	vec2 distance_uv = min(UV,1.-UV);
	vec2 scaled = distance_uv / max(fwidth(UV),vec2(.0001)) / max(length(dFdx(world)),.001);
	float edge = min(scaled.x,scaled.y) + 85.*wash + 33.*worn + 56.*fleck;
	vec2 slab = (world+1.7*worn)/vec2(112.,75.);
	vec2 joint = abs(fract(slab)-.5);
	float seam = smoothstep(.481,.50,max(joint.x,joint.y)) * smoothstep(-.2,.06,fleck+wash);
	float oil = 1.-smoothstep(-.33,-.10,1.1*wash+fleck+.27*worn);
	vec3 stone = vec3(.386,.372,.328)+.12*wash+.11*worn+.73*fleck-.089*seam-.077*oil;
	float exposed = 1.-smoothstep(.54,1.,length((world-vec2(5500.,20200.))/vec2(12400.,7200.)));
	stone = mix(stone,stone*vec3(.70,.78,.84)+.07*smoothstep(.09,.33,worn+wash),wetness*exposed);
	COLOR = vec4(mix(dirt*1.22,stone,smoothstep(12.,94.,edge)),smoothstep(2.,78.,edge));
}
