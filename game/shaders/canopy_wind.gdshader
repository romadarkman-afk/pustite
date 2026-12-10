shader_type canvas_item;
render_mode unshaded;

uniform float phase = 0.0;
uniform float wind : hint_range(-1.0, 1.0) = 0.18;
uniform float flexibility = 0.65;
uniform float snow : hint_range(0.0, 1.0) = 0.0;
uniform float fog_strength : hint_range(0.0, 0.7) = 0.0;
uniform vec4 fog_tint : source_color = vec4(0.72, 0.77, 0.80, 1.0);

varying vec4 plant_tint;

void vertex() {
	// Transparent margin for the moving tips. The root stays at the sprite's anchor.
	VERTEX.x *= 1.16;
	plant_tint = COLOR;
}

void fragment() {
	float height = 1.0 - UV.y;
	float crown = smoothstep(0.14, 0.97, height);
	float air_speed = 0.95 + abs(wind) * 0.80;
	float gust = sin(TIME * air_speed + phase + height * 1.28);
	gust += sin(TIME * 1.65 + phase * 1.8 + height * 4.4) * 0.26;
	float branch = sin(TIME * 2.55 + phase + UV.x * 10.0 + height * 6.5);
	float sway = (gust * (0.022 + abs(wind) * 0.085) + wind * 0.028) * crown;
	sway += branch * crown * crown * (0.008 + abs(wind) * 0.015);
	vec2 uv = vec2((UV.x - 0.5) * 1.16 + 0.5 - sway * flexibility, UV.y);
	vec4 leaf = texture(TEXTURE, clamp(uv, vec2(0.0), vec2(1.0)));
	leaf.a *= step(0.0, uv.x) * step(uv.x, 1.0);
	float dusting = snow * smoothstep(0.35, 0.96, height) * 0.46;
	leaf.rgb = mix(leaf.rgb, vec3(0.67, 0.72, 0.75), dusting);
	leaf *= plant_tint;
	leaf.rgb = mix(leaf.rgb, fog_tint.rgb, clamp(fog_strength, 0.0, 0.7));
	COLOR = leaf;
}
