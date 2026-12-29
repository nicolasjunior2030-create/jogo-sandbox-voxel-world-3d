// Block selection outline + crack overlay while mining.
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
uniform sampler2DArray atlas : source_color, filter_nearest;
uniform float crack_layer = -1.0;
uniform float line_alpha = 0.55;
void fragment() {
	vec2 e = min(UV, 1.0 - UV);
	float edge = step(min(e.x, e.y), 0.03);
	vec4 c = vec4(0.05, 0.05, 0.05, edge * line_alpha);
	if (crack_layer >= 0.0) {
		vec4 cr = texture(atlas, vec3(UV, crack_layer));
		c = mix(c, vec4(0.0, 0.0, 0.0, 0.75), cr.a);
	}
	ALBEDO = c.rgb;
	ALPHA = c.a;
}
