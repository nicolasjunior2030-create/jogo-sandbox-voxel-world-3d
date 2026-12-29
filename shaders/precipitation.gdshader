shader_type spatial;
// Rain streaks and snowflakes drawn on one vertical quad per block column around
// the camera (see scripts/world/weather.gd), turned to face the camera so it is
// never seen edge-on. Each column starts at the first block that blocks the sky,
// so nothing falls under roofs or trees.
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled;

global uniform float daylight;
global uniform vec3 sky_light_color;

uniform float intensity = 0.0;   // 0..1, fades the whole effect in and out
uniform float snow = 0.0;        // 0 rain, 1 snow
uniform float radius = 12.0;     // columns fade out towards this distance

varying float world_y;
varying float column_seed;
varying float dist;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	vec2 to_cam = CAMERA_POSITION_WORLD.xz - origin.xz;
	float l = length(to_cam);
	vec2 dir = l > 0.001 ? to_cam / l : vec2(0.0, 1.0);
	VERTEX = vec3(-dir.y * VERTEX.x, VERTEX.y, dir.x * VERTEX.x);
	world_y = (MODEL_MATRIX * vec4(VERTEX, 1.0)).y;
	column_seed = INSTANCE_CUSTOM.x;
	dist = l;
}

void fragment() {
	float lanes = mix(4.0, 3.0, snow);
	float lane = floor(UV.x * lanes);
	float lx = fract(UV.x * lanes);
	float r = hash(vec2(lane + 1.0, column_seed * 91.0));
	float a = 0.0;
	if (snow < 0.5) {
		float period = 1.8 + r * 1.6;
		float y = (world_y + TIME * (12.0 + 5.0 * r) + r * 40.0) / period;
		float cell = floor(y);
		float f = fract(y);
		float present = step(0.35, hash(vec2(lane * 7.0 + cell, column_seed * 13.0)));
		float streak = smoothstep(0.0, 0.05, f) * (1.0 - smoothstep(0.2, 0.3, f));
		float x = abs(lx - 0.5 - (r - 0.5) * 0.6);
		a = streak * (1.0 - smoothstep(0.03, 0.08, x)) * present * 0.6;
	} else {
		float period = 1.0 + r * 0.8;
		float y = (world_y + TIME * (1.3 + 0.6 * r) + r * 30.0) / period;
		float cell = floor(y);
		float f = fract(y);
		float cx = 0.5 + 0.28 * sin(TIME * 1.3 + cell * 2.1 + lane * 1.7) + (hash(vec2(cell, lane + column_seed)) - 0.5) * 0.25;
		vec2 d = vec2((lx - cx) / lanes, (f - 0.5) * period);
		float present = step(0.3, hash(vec2(lane * 3.1 + cell, column_seed * 5.0)));
		a = (1.0 - smoothstep(0.022, 0.04, length(d))) * present * 0.9;
	}
	a *= intensity * (1.0 - smoothstep(radius * 0.55, radius, dist)) * smoothstep(0.45, 0.9, dist);
	vec3 base = mix(vec3(0.68, 0.76, 0.9), vec3(0.97), snow);
	ALBEDO = base * sky_light_color * max(daylight, 0.3);
	ALPHA = a;
}
