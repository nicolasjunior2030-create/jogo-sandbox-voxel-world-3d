// Shared voxel block shading. Vertex data layout (see scripts/world/mesher.gd):
//   COLOR.r = sky light (0..1)   COLOR.g = block light (0..1)
//   COLOR.b = face shade * ambient occlusion   COLOR.a = biome tint factor
//   UV2.x   = texture array layer             UV2.y   = flags bitmask
// flags: 1 = biome tint, 2 = animated scroll, 4 = water waves, 8 = emissive
uniform sampler2DArray atlas : source_color, filter_nearest_mipmap, repeat_enable;
global uniform float daylight;
global uniform vec3 sky_light_color;
global uniform float brightness;
global uniform vec3 ambient_floor;
uniform vec3 tint_dry : source_color = vec3(0.80, 0.74, 0.36);
uniform vec3 tint_lush : source_color = vec3(0.36, 0.72, 0.24);

varying vec4 v_light;
varying flat float v_layer;
varying flat int v_flags;

float light_curve(float x) {
	return pow(0.8, (1.0 - clamp(x, 0.0, 1.0)) * 15.0);
}

void vertex() {
	v_light = COLOR;
	v_layer = UV2.x;
	v_flags = int(UV2.y + 0.5);
	if ((v_flags & 4) != 0) {
		vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
		VERTEX.y += sin(TIME * 1.6 + wp.x * 0.9 + wp.z * 0.7) * 0.035 - 0.04;
	}
}

void fragment() {
	vec2 uv = UV;
	if ((v_flags & 2) != 0) {
		uv += vec2(TIME * 0.025, TIME * 0.05);
	}
	vec4 tex = texture(atlas, vec3(uv, v_layer));
#ifdef CUTOUT
	if (tex.a < 0.5) {
		discard;
	}
#endif
	vec3 col = tex.rgb;
	if ((v_flags & 1) != 0) {
		col *= mix(tint_dry, tint_lush, v_light.a);
	}
	float sky = light_curve(v_light.r * daylight) ;
	float blk = light_curve(v_light.g);
	vec3 light = max(max(sky_light_color * sky, vec3(1.0, 0.82, 0.62) * blk), ambient_floor);
	light = light + (vec3(1.0) - light) * brightness * 0.18;
	if ((v_flags & 8) != 0) {
		light = vec3(1.0);
	}
	ALBEDO = col * light * v_light.b;
#ifdef TRANSLUCENT
	ALPHA = ((v_flags & 4) != 0) ? 0.72 : tex.a;
#endif
}
