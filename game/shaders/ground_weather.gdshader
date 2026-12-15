shader_type canvas_item;
#include "res://shaders/terrain_uv.gdshaderinc"
// Вода, сырость и снег на земле. Булыжник на протоптанной площади остаётся виден.

uniform sampler2D snow_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D mask_tex : repeat_enable, filter_linear;
uniform sampler2D ground_tex : filter_linear;
uniform sampler2D water_mask : hint_default_black, filter_linear, repeat_disable;
uniform float river_strength = 0.0;
uniform float rain = 0.0;
uniform float wind = 0.0;
uniform vec2 flow_direction = vec2(0.12, 1.0);
uniform vec2 draw_size = vec2(880.0, 1218.0);
uniform vec2 area_size = vec2(816.0, 609.0);
uniform vec4 square_area = vec4(420.0, 350.0, 235.0, 92.0);
uniform float tile_px = 420.0;
uniform float cover : hint_range(0.0, 1.0) = 0.0;
uniform float wet : hint_range(0.0, 1.0) = 0.0;
uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform vec3 puddles[8];
uniform int puddle_count = 0;
uniform vec3 snow_night = vec3(0.38, 0.48, 0.66);
uniform vec3 sky_day = vec3(0.42, 0.47, 0.52);
uniform vec3 sky_night = vec3(0.1, 0.15, 0.27);
uniform vec3 wet_tone = vec3(0.07, 0.09, 0.12);
uniform float fog_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec4 fog_tint : source_color = vec4(0.72, 0.77, 0.80, 1.0);

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 pos = UV * draw_size - vec2(32.0, 0.0);
	vec2 local_uv = pos / area_size;
	vec2 ground_uv = terrain_uv(local_uv);

	vec3 g = texture(ground_tex, ground_uv).rgb;
	float lum = dot(g, vec3(0.3, 0.59, 0.11));
	float water_masked = texture(water_mask, ground_uv).r;
	float ground_only = 1.0 - smoothstep(0.34, 0.62, water_masked);
	float field = texture(mask_tex, pos / 270.0).r * 0.55
		+ texture(mask_tex, pos / 79.0 + vec2(0.37, 0.52)).r * 0.31
		+ texture(mask_tex, pos / 28.0).r * 0.14;
	float edge_of_square = length((pos - square_area.xy) / max(square_area.zw, vec2(1.0)));
	float drift = smoothstep(0.36 - cover * 0.04, 0.73 - cover * 0.09, field);
	float open_ground = smoothstep(0.14, 0.39, local_uv.y);
	float clear_square = mix(0.40, 1.0, smoothstep(0.50, 1.50, edge_of_square));
	float accumulation = 0.18 + 0.68 * drift;
	float a_snow = clamp(cover * accumulation * clear_square * open_ground * ground_only, 0.0, 0.79);
	vec3 snow = texture(snow_tex, pos / tile_px).rgb;
	snow *= 0.64 + 0.32 * smoothstep(0.06, 0.67, lum);
	float rim = a_snow * (1.0 - a_snow) * 4.0;
	snow *= 1.0 - 0.16 * rim;
	// блеск ледяной крупы: редкие точки мерцают, ночью заметнее
	float cell = hash21(floor(pos / 3.0));
	float glint = step(0.995, cell) * (0.5 + 0.5 * sin(TIME * 2.0 + cell * 80.0));
	snow += vec3(0.16, 0.20, 0.24) * glint * (0.4 + 0.6 * night) * a_snow;
	snow *= mix(vec3(1.0), snow_night, night);

	// Сырость: тёмный налёт пятнами.
	float patchy = texture(mask_tex, pos / 150.0 + 0.61).r;
	float wet_a = wet * (0.05 + 0.12 * patchy);
	vec3 wet_col = wet_tone * mix(1.0, 0.45, night);

	// Лужи: эллипс с рваным краем, внутри отражение неба. Круги от капель рисуют частицы.
	vec3 sky = mix(sky_day, sky_night, night);
	float pa = 0.0;
	float puddle_k = smoothstep(0.12, 0.55, wet);
	for (int i = 0; i < 8; i++) {
		if (i >= puddle_count) {
			break;
		}
		vec3 p = puddles[i];
		vec2 q = (pos - p.xy) / vec2(p.z, p.z * 0.36);
		float wob = (texture(mask_tex, pos / 55.0 + float(i) * 0.17).r - 0.5) * 0.45;
		float r = length(q) + wob;
		pa = max(pa, smoothstep(1.0, 0.62, r));
	}
	pa *= puddle_k;
	// рябь поверхности: медленно ползущий шум, свет отражения чуть гуляет
	float shim = texture(mask_tex, pos / 23.0 + vec2(TIME * 0.02, -TIME * 0.015)).r - 0.5;

	// лужа: тёмная копия земли под ней и лёгкий блик неба, булыжник просвечивает
	vec3 puddle_col = mix(g * 0.55, sky * (1.0 + shim * 0.5), 0.28);
	vec3 base = mix(wet_col, puddle_col, pa);
	float base_a = max(wet_a, pa * 0.5);
	base_a *= 1.0 - a_snow;

	float out_a = a_snow + base_a * (1.0 - a_snow);
	vec3 col = (snow * a_snow + base * base_a * (1.0 - a_snow)) / max(out_a, 0.001);
	if (river_strength > 0.0) {
		float mask = water_masked;
		float water = smoothstep(0.51, 0.91, mask);
		if (water > 0.0) {
			vec2 axis = normalize(flow_direction);
			vec2 across = vec2(-axis.y, axis.x);
			vec2 river_pos = vec2(dot(pos, axis), dot(pos, across));
			float bend = texture(mask_tex, pos / vec2(173.0, 94.0)
				+ vec2(TIME * 0.006, -TIME * 0.004)).r - 0.5;
			float shear = texture(mask_tex, pos / vec2(58.0, 111.0)
				- vec2(TIME * 0.012, TIME * 0.005)).r - 0.5;
			vec2 warped = river_pos + vec2(bend * 16.0, shear * 6.0);
			float wind_energy = clamp(abs(wind), 0.0, 1.0);
			vec2 slow_drift = vec2(TIME * (0.030 + wind_energy * 0.014), TIME * wind * 0.009);
			float swell = texture(mask_tex, warped / vec2(128.0, 22.0) - slow_drift).r;
			float threads = texture(mask_tex, warped / vec2(46.0, 8.0)
				- vec2(TIME * (0.080 + wind_energy * 0.035), TIME * wind * 0.016)).r;
			float wave = smoothstep(0.43, 0.80, swell * 0.67 + threads * 0.33);
			float shore = smoothstep(0.50, 0.62, mask) * (1.0 - smoothstep(0.62, 0.92, mask));
			float foam = smoothstep(0.53, 0.75, threads) * shore;
			float flash = rain * smoothstep(0.59, 0.83, threads * swell + 0.34);
			float gleam = clamp(0.16 + wave * 0.66 + foam * 0.52 + flash * 0.19 + wind_energy * wave * 0.08, 0.0, 1.0);
			float depth = smoothstep(0.58, 0.98, mask);
			vec3 shallow = mix(vec3(0.24, 0.35, 0.38), vec3(0.15, 0.23, 0.35), night);
			vec3 deep = mix(vec3(0.09, 0.20, 0.27), vec3(0.055, 0.11, 0.22), night);
			vec3 water_color = mix(shallow, deep, depth);
			col = mix(col, water_color, water * river_strength * 0.40);
			float light = gleam * water * river_strength * (1.0 - 0.24 * night) * (0.88 + wind_energy * 0.22);
			vec3 reflected = mix(vec3(0.40, 0.53, 0.58), vec3(0.17, 0.28, 0.45), night);
			reflected *= mix(0.62, 1.15, wave);
			reflected = mix(reflected, vec3(0.72, 0.79, 0.82), foam * 0.22);
			col = mix(col, reflected, light);
			out_a = max(out_a, water * river_strength * 0.12);
			out_a = min(1.0, out_a + light);
		}
	}
	float far_depth = 1.0 - smoothstep(0.22, 0.96, local_uv.y);
	float atmospheric_fog = fog_amount * (0.06 + 0.48 * pow(far_depth, 1.25));
	col = mix(col, fog_tint.rgb, atmospheric_fog);
	COLOR = vec4(col, out_a);
}
