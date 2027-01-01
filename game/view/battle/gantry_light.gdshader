shader_type canvas_item;
render_mode blend_add, unshaded;
uniform sampler2D gantry : filter_linear, repeat_disable;
uniform vec2 corner;
uniform vec2 extent;

void fragment() {
	// The light passes *under* the two trusses. Only painted steel
	// occludes it; light still reaches the track beyond the openings.
	vec2 q = 512.*(FRAGCOORD.xy-corner)/extent;
	if (q.y>=106. && q.y<=406. &&
			((q.x>=119. && q.x<=180.) || (q.x>=332. && q.x<=393.))) {
		COLOR.a *= 1.-.94*texture(gantry,q/512.).a;
	}
}
