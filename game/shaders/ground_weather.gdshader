shader_type canvas_item;
// Вода, сырость и снег на земле. Булыжник на протоптанной площади остаётся виден.

uniform sampler2D snow_tex : repeat_enable, filter_linear_mipmap;
uniform sampler2D mask_tex : repeat_enable, filter_linear;
uniform sampler2D ground_tex : filter_linear;
uniform sampler2D water_mask : hint_default_black, filter_linear, repeat_disable;
uniform float river_strength = 0.0;
uniform float rain = 0.0;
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

float hash21(vec2 p) {
	p = fract(p * vec2(123.34, 456.21));
	p += dot(p, p + 45.32);
	return fract(p.x * p.y);
}

void fragment() {
	vec2 pos = UV * area_size;

	vec3 g = texture(ground_tex, UV).rgb;
	float lum = dot(g, vec3(0.3, 0.59, 0.11));
	float water_masked = texture(water_mask, UV).r;
	float ground_only = 1.0 - smoothstep(0.34, 0.62, water_masked);
	float field = texture(mask_tex, pos / 270.0).r * 0.55
		+ texture(mask_tex, pos / 79.0 + vec2(0.37, 0.52)).r * 0.31
		+ texture(mask_tex, pos / 28.0).r * 0.14;
	float edge_of_square = length((pos - square_area.xy) / max(square_area.zw, vec2(1.0)));
	float drift = smoothstep(0.36 - cover * 0.04, 0.73 - cover * 0.09, field);
	float open_ground = smoothstep(0.14, 0.39, UV.y);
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
			vec2 drift = pos + vec2(6.0, -14.0) * TIME;
			float swell = texture(mask_tex, drift / vec2(124.0, 21.0)).r;
			float threads = texture(mask_tex, (pos + vec2(3.0, -23.0) * TIME) / vec2(40.0, 9.0)).r;
			float wave = smoothstep(0.43, 0.80, swell * 0.67 + threads * 0.33);
			float foam = smoothstep(0.54, 0.75, threads) * (1.0 - smoothstep(0.68, 0.97, mask));
			float flash = rain * smoothstep(0.59, 0.83, threads * swell + 0.34);
			float gleam = clamp(0.19 + wave * 0.72 + foam * 0.42 + flash * 0.16, 0.0, 1.0);
			float light = gleam * water * river_strength * (1.0 - 0.28 * night);
			vec3 reflected = mix(vec3(0.48, 0.63, 0.66), vec3(0.20, 0.32, 0.48), night);
			reflected *= mix(0.62, 1.15, wave);
			col = mix(col, reflected, light / max(out_a + light, 0.001));
			out_a = min(1.0, out_a + light);
		}
	}
	COLOR = vec4(col, out_a);
}
