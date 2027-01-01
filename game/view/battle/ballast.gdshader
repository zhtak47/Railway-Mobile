shader_type canvas_item;
render_mode unshaded;
uniform bool coast;
void fragment() {
	// Tile by arc length. One course spans 672 world units independently of zoom.
	vec4 ballast = texture(TEXTURE,vec2(UV.x*(110./672.),UV.y));
	float s = abs(UV.y-.5)*2.;
	vec3 dust = coast ? vec3(1.30,1.15,.979) : vec3(1.06,1.08,1.06);
	float skirt = 1.-smoothstep(.65,.96,s);
	// Preserve the highlights of angular chips on the shoulder.
	vec3 stone = max((ballast.rgb - .29)*1.25 + .29, vec3(.07));
	COLOR = vec4(stone*dust,ballast.a*skirt*(coast?.88:.97));
}
