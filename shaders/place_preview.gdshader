// Translucent preview of the block about to be placed (scripts/player/place_preview.gd):
// the block's own textures, tinted red when the spot is not allowed.
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, blend_mix, shadows_disabled;

global uniform float daylight;

uniform sampler2DArray atlas : source_color, filter_nearest;
uniform vec4 tint : source_color = vec4(1.0, 1.0, 1.0, 0.5);
uniform float tint_amount = 0.15;
uniform vec3 tint_lush : source_color = vec3(0.36, 0.72, 0.24);

varying flat float v_layer;
varying flat int v_flags;
varying float v_shade;

void vertex() {
	v_layer = UV2.x;
	v_flags = int(UV2.y + 0.5);
	v_shade = COLOR.b;
}

void fragment() {
	vec4 t = texture(atlas, vec3(UV, v_layer));
	if (t.a < 0.5) discard;
	vec3 c = t.rgb;
	if ((v_flags & 1) != 0) c *= tint_lush;
	c *= v_shade * mix(0.55, 1.0, daylight);
	ALBEDO = mix(c, tint.rgb, tint_amount);
	ALPHA = tint.a * (0.82 + 0.18 * sin(TIME * 5.0));
}
