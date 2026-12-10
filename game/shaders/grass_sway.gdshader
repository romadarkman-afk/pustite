shader_type canvas_item;
// Пучки травы из атласа. Один MultiMesh, одна отрисовка. Качает ветер: верх пучка гуляет,
// низ стоит. Снег ложится шапкой на пучок и совсем закрывает его при сильном покрове.

uniform sampler2D sheet : filter_linear_mipmap;
uniform vec2 frames = vec2(4.0, 2.0);
uniform float wind : hint_range(0.0, 1.0) = 0.2;
uniform float snow : hint_range(0.0, 1.0) = 0.0;
uniform float night : hint_range(0.0, 1.0) = 0.0;
uniform float sway = 0.15;          // размах верхушки в долях ширины пучка (VERTEX здесь в единицах квадрата)
uniform vec3 night_tint = vec3(0.5, 0.58, 0.85);
uniform float fog_strength : hint_range(0.0, 0.7) = 0.0;
uniform vec4 fog_tint : source_color = vec4(0.72, 0.77, 0.80, 1.0);

varying float v_frame;
varying float v_rand;

void vertex() {
	v_frame = INSTANCE_CUSTOM.x;
	v_rand = INSTANCE_CUSTOM.y;
	float h = 1.0 - UV.y;
	// Длинные порывы с разной фазой по пучкам. Даже в режиме низкой графики
	// остаётся лёгкое движение от сквозняка, а сильный ветер заметно гнёт траву.
	float breeze = max(abs(wind), 0.10);
	float gust = sin(TIME * (0.52 + breeze * 0.48) + v_rand * 6.283 + VERTEX.x * 0.03)
		+ 0.32 * sin(TIME * 1.37 + v_rand * 19.0);
	float lean = sign(wind) * breeze * 0.18;
	VERTEX.x += (gust * 0.52 + lean) * (0.55 + breeze * 1.08) * sway * pow(h, 1.7);
}

void fragment() {
	vec2 f = vec2(mod(v_frame, frames.x), floor(v_frame / frames.x));
	vec4 c = texture(sheet, (f + UV) / frames);
	float top = 1.0 - UV.y;
	float cap = smoothstep(0.15, 0.9, top + snow * 0.9) * snow;
	vec3 muted = mix(vec3(dot(c.rgb, vec3(0.299, 0.587, 0.114))), c.rgb, 0.53) * vec3(0.85, 0.80, 0.66);
	vec3 rgb = mix(muted, vec3(0.9, 0.94, 1.0), cap * 0.9);
	rgb *= mix(vec3(1.0), night_tint, night);
	rgb = mix(rgb, fog_tint.rgb, clamp(fog_strength, 0.0, 0.7));
	float a = c.a * 0.74 * (1.0 - smoothstep(0.82, 1.0, snow) * (1.0 - top * 0.6));
	COLOR = vec4(rgb, a);
}
