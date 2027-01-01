shader_type canvas_item;
render_mode unshaded;

// Service tracks use both layers in one pass. Main lines share a ballast bed at switches.
uniform int layer = 0;
uniform bool coast = false;
uniform sampler2D ballast_tex : source_color, repeat_enable, filter_linear_mipmap;
varying vec2 ground;

void vertex() {
	ground = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	float u = UV.x * 48.0;
	float y = UV.y * 48.0 - 24.0;
	float aa = clamp(fwidth(y) * 0.52, 0.37, 1.12);
	float rail = abs(y) - 9.0;
	float foot = 1.0 - smoothstep(2.25-aa, 2.25+aa, abs(rail));
	vec3 col;
	float alpha;
	if (layer != 2) {
		float phase = u / 14.0;
		float seed = fract(sin(mod(floor(phase), 331.0)*19.322)*527.8);
		float t = (fract(phase)-0.5)*14.0 + (seed-0.5)*0.8;
		float grit = texture(TEXTURE, ground / 640.0).r;
		float stone = texture(TEXTURE, ground / 235.0).g;
		float margin = abs(y) + (grit-0.45)*6.0;
		alpha = 1.0 - smoothstep(17.7, 23.6, margin);
		col = vec3(0.28,0.26,0.225)*(0.27 + 0.87*grit + stone*0.87);
		if (layer == 1) {
			vec3 crushed = texture(ballast_tex, ground / 535.0).rgb;
			float chips = dot(crushed, vec3(.35,.48,.17));
			vec3 stone_base = coast ? vec3(.385,.334,.271) : vec3(.302,.291,.278);
			col = mix(col, stone_base * (.58+1.53*chips), .79);
			col *= 1.0-.23*(1.-smoothstep(.9,6.5,abs(rail)));
			alpha = 1.-smoothstep(14.4,23.8,margin);
		}
		col *= 0.84 + 0.16*smoothstep(13.0,20.0,abs(y));
		float shadow = (1.0-smoothstep(3.2,5.2,abs(t-1.1)))*(1.0-smoothstep(16.4,19.6,abs(y-1.1)));
		col *= 1.0-0.55*shadow;
		float tie = (1.0-smoothstep(3.0-aa,3.0+aa,abs(t)))*(1.0-smoothstep(16.2,17.4,abs(y)+seed*0.5));
		float wood = texture(TEXTURE,vec2(u*0.009,y*0.0017)).r;
		vec3 plank = vec3(0.34,0.252,0.176)*(0.48+wood*0.87+seed*0.39);
		plank += 0.18*(1.0-smoothstep(0.0,1.1,abs(t+2.1)));
		plank *= .86+.17*seed;
		plank *= 1.-.24*smoothstep(12.5,17.,abs(y));
		plank += vec3(.065,.059,.048)*smoothstep(.48,.66,wood);
		col = mix(col,plank,tie);
		alpha = max(alpha,tie);
		float chair = (1.0-smoothstep(4.1,4.9,abs(rail)))*(1.0-smoothstep(2.0,2.9,abs(t)));
		col = mix(col,vec3(0.108,0.101,0.093),chair);
		col += chair*0.46*(1.0-smoothstep(0.35,1.21,length(vec2(t,abs(rail)-3.35))));
		col *= 0.95 + 0.05*sin(u*0.05);
	} else {
		col = vec3(0.0);
		alpha = 0.0;
	}
	if (layer != 1) {
		float web = abs(abs(y+0.32)-9.0);
		float crown = 1.0-smoothstep(1.08-aa,1.08+aa,web);
		vec3 metal = mix(vec3(0.16,0.126,0.099),vec3(0.69,0.67,0.625),crown);
		metal += 0.28*(1.0-smoothstep(0.0,0.91+aa,abs(abs(y+0.94)-9.0)));
		float joint = abs(fract((u+sign(y)*18.)/168.)-.5)*168.;
		metal *= (.84 + .09*sin(u*.017) + .07*sin(u*.13)) * (.48+.52*smoothstep(.1,1.4+aa,joint));
		col = layer == 2 ? metal : mix(col,metal,foot);
		alpha = max(alpha,foot);
	}
	COLOR = vec4(col,alpha);
}

