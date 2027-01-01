shader_type canvas_item;
render_mode unshaded;

// Only cached canopy shadows use the magenta tag. Alpha carries crown
// diameter, independent of renderer colour conversion. Bodies never move.
uniform vec3 solar = vec3(0.,0.,-1.);
void vertex() {
	if (COLOR.r > .99 && COLOR.g < .01 && COLOR.b > .99) {
		float width = COLOR.a * 255.;
		if (solar.z < 0.) {
			VERTEX += vec2(.115,.155)*width;
			COLOR = vec4(.063,.094,.063,.549);
		} else {
			VERTEX += solar.xy * min(19.,.195*width);
			COLOR = vec4(.062,.081,.094,.50*solar.z);
		}
	}
}
