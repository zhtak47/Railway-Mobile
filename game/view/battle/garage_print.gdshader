shader_type canvas_item;

// Keep rivets and wheel spokes sharp when the same sheet serves shelf and bay.
varying vec4 ink;
uniform bool inspection;

void vertex() {
	ink = COLOR;
}

void fragment() {
	vec4 texel = texture(TEXTURE, UV, -0.72);
	// Only recover fine contrast when magnifying the full-size inspection art.
	vec2 footprint = fwidth(UV) / TEXTURE_PIXEL_SIZE;
	if (inspection && TEXTURE_PIXEL_SIZE.x < 0.002 && max(footprint.x, footprint.y) < 1.0) {
		vec2 dx = vec2(TEXTURE_PIXEL_SIZE.x, 0.0);
		vec2 dy = vec2(0.0, TEXTURE_PIXEL_SIZE.y);
		vec3 sum = textureLod(TEXTURE, UV - dx, 0.0).rgb + textureLod(TEXTURE, UV + dx, 0.0).rgb
			+ textureLod(TEXTURE, UV - dy, 0.0).rgb + textureLod(TEXTURE, UV + dy, 0.0).rgb;
		texel.rgb += clamp((texel.rgb - sum * 0.25) * 0.9, vec3(-0.08), vec3(0.08));
	}
	COLOR = ink * texel;
}
