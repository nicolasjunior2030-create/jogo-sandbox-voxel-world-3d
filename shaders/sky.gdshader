// Dynamic sky: day/night gradient, sun, moon, stars and soft clouds.
shader_type sky;
render_mode use_quarter_res_pass;
uniform vec3 zenith_color : source_color = vec3(0.25, 0.5, 0.95);
uniform vec3 horizon_color : source_color = vec3(0.65, 0.8, 1.0);
uniform vec3 sun_color : source_color = vec3(1.0, 0.95, 0.8);
uniform vec3 sunset_color : source_color = vec3(1.0, 0.5, 0.2);
uniform vec3 sun_dir = vec3(0.0, 1.0, 0.0);
uniform float star_amount = 0.0;
uniform float sunset_amount = 0.0;
uniform float cloud_amount = 0.5;
uniform vec3 cloud_color : source_color = vec3(1.0);
uniform float dimension_mode = 0.0; // 0 overworld, 1 volcanic, 2 mystic

float hash2(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
float noise2(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	float a = hash2(i), b = hash2(i + vec2(1, 0)), c = hash2(i + vec2(0, 1)), d = hash2(i + vec2(1, 1));
	return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

void sky() {
	vec3 dir = normalize(EYEDIR);
	float h = clamp(dir.y, -1.0, 1.0);
	float t = pow(1.0 - max(h, 0.0), 2.5);
	vec3 col = mix(zenith_color, horizon_color, t);
	if (h < 0.0) {
		col = horizon_color;
	}
	// sunset glow around the sun direction near the horizon
	float sd = max(dot(dir, normalize(sun_dir)), 0.0);
	col = mix(col, sunset_color, sunset_amount * pow(sd, 6.0) * (1.0 - abs(h)));
	if (dimension_mode < 0.5) {
		// square sun & moon (blocky style)
		vec3 sdir = normalize(sun_dir);
		vec3 up = abs(sdir.y) < 0.99 ? vec3(0, 1, 0) : vec3(1, 0, 0);
		vec3 sx = normalize(cross(up, sdir));
		vec3 sy = cross(sdir, sx);
		float ds = dot(dir, sdir);
		if (ds > 0.0) {
			vec2 p = vec2(dot(dir, sx), dot(dir, sy)) / ds;
			if (abs(p.x) < 0.06 && abs(p.y) < 0.06) col = mix(col, sun_color * 1.6, 0.95);
			else col += sun_color * 0.25 * pow(sd, 40.0);
		}
		float dm = dot(dir, -sdir);
		if (dm > 0.0) {
			vec2 p = vec2(dot(dir, sx), dot(dir, sy)) / dm;
			if (abs(p.x) < 0.04 && abs(p.y) < 0.04) {
				float crater = step(0.6, noise2(p * 80.0));
				col = mix(col, vec3(0.85, 0.88, 0.95) * (0.85 + 0.15 * crater), 0.9);
			}
		}
		// stars
		if (star_amount > 0.01 && h > 0.0) {
			vec2 sp = dir.xz / (dir.y + 0.2) * 60.0;
			float s = hash2(floor(sp));
			float tw = 0.7 + 0.3 * sin(TIME * 2.0 + s * 40.0);
			if (s > 0.985) col += vec3(1.0) * star_amount * tw * smoothstep(0.0, 0.3, h);
		}
		// soft clouds layer
		if (h > 0.02) {
			vec2 cp = dir.xz / dir.y * 2.0 + vec2(TIME * 0.01, 0.0);
			float n = noise2(cp) * 0.6 + noise2(cp * 2.3) * 0.3 + noise2(cp * 5.1) * 0.1;
			float c = smoothstep(0.55, 0.75, n) * cloud_amount * smoothstep(0.02, 0.25, h);
			col = mix(col, cloud_color, c * 0.8);
		}
	} else if (dimension_mode < 1.5) {
		// volcanic: ash particles glow
		vec2 sp = dir.xz / (abs(dir.y) + 0.3) * 30.0 + vec2(0.0, TIME * 0.5);
		float s = hash2(floor(sp));
		if (s > 0.992) col += vec3(1.0, 0.5, 0.1) * 0.6;
	} else {
		// mystic: aurora bands and dense stars
		vec2 sp = dir.xz / (abs(dir.y) + 0.2) * 70.0;
		float s = hash2(floor(sp));
		if (s > 0.97) col += vec3(0.9, 0.8, 1.0) * 0.8;
		float band = sin(dir.x * 6.0 + TIME * 0.2 + noise2(dir.xz * 3.0) * 4.0);
		col += vec3(0.3, 0.9, 0.7) * smoothstep(0.85, 1.0, band) * smoothstep(0.1, 0.6, h) * 0.5;
	}
	COLOR = col;
}
