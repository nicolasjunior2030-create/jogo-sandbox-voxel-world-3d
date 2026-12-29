// Held block (textured with the block atlas) drawn on top of the world.
shader_type spatial;
render_mode unshaded, cull_back, depth_test_disabled, depth_draw_never;
uniform sampler2DArray atlas : source_color, filter_nearest;
uniform float light_level = 1.0;
uniform vec3 tint_lush : source_color = vec3(0.36, 0.72, 0.24);
varying flat float v_layer;
varying flat int v_flags;
varying float v_shade;
void vertex() { v_layer = UV2.x; v_flags = int(UV2.y + 0.5); v_shade = COLOR.b; }
void fragment() {
	vec4 t = texture(atlas, vec3(UV, v_layer));
	if (t.a < 0.5) discard;
	vec3 c = t.rgb;
	if ((v_flags & 1) != 0) c *= tint_lush;
	ALBEDO = c * v_shade * light_level;
}
