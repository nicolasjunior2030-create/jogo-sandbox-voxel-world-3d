// First-person hand / held item: drawn on top of the world (no depth test)
// so it never clips into walls.
shader_type spatial;
render_mode unshaded, cull_back, depth_test_disabled, depth_draw_never;
uniform float light_level = 1.0;
uniform float detail = 0.15;
varying vec3 local_pos;
float hash(vec3 p) { return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453); }
void vertex() { local_pos = VERTEX - NORMAL * 0.01; }
void fragment() {
	vec3 c = COLOR.rgb;
	float n = hash(floor(local_pos * 16.0 + 0.001));
	c *= (1.0 - detail * 0.5) + detail * n;
	ALBEDO = c * light_level;
}
