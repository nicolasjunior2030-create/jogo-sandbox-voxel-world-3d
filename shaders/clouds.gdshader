// Blocky cloud layer drawn on a large plane that follows the player.
shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix, depth_draw_never;
uniform vec3 cloud_color : source_color = vec3(1.0);
uniform float coverage = 0.55;
uniform float opacity = 0.8;
uniform vec2 offset = vec2(0.0);
varying vec3 wpos;
float hash2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise2(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p);
	float a = hash2(i), b = hash2(i + vec2(1, 0)), c = hash2(i + vec2(0, 1)), d = hash2(i + vec2(1, 1));
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
}
void vertex() { wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz; }
void fragment() {
	vec2 p = floor((wpos.xz + offset) / 12.0);
	float n = noise2(p * 0.12) * 0.65 + noise2(p * 0.31) * 0.35;
	if (n < 1.0 - coverage) discard;
	float d = length(wpos.xz - CAMERA_POSITION_WORLD.xz);
	ALBEDO = cloud_color;
	ALPHA = opacity * (1.0 - smoothstep(180.0, 320.0, d));
}
