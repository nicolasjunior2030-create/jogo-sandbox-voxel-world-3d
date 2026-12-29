// Vertex-coloured box models (mobs, players, held items) with pixel-noise detail.
shader_type spatial;
render_mode unshaded, cull_back;
uniform float light_level = 1.0;
uniform vec4 flash : source_color = vec4(1.0, 0.0, 0.0, 0.0);
uniform float detail = 0.18;
varying vec3 local_pos;

float hash(vec3 p) {
	return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
}

void vertex() {
	local_pos = VERTEX - NORMAL * 0.01;
}

void fragment() {
	vec3 c = COLOR.rgb;
	float n = hash(floor(local_pos * 16.0 + 0.001));
	c *= (1.0 - detail * 0.5) + detail * n;
	ALBEDO = mix(c * light_level, flash.rgb, flash.a);
}
