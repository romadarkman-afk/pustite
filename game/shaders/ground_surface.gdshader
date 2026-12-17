shader_type canvas_item;
#include "res://shaders/terrain_uv.gdshaderinc"

uniform float forest_strength : hint_range(0.0, 0.012) = 0.0;
uniform float wind = 0.2;
uniform float edge_depth : hint_range(0.005, 0.08) = 0.033;
uniform bool full_forest_backdrop = false;
uniform float moonlight : hint_range(0.0, 1.0) = 0.0;
uniform float fog_amount : hint_range(0.0, 1.0) = 0.0;
uniform vec4 fog_tint : source_color = vec4(0.72, 0.77, 0.80, 1.0);
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	float canopy = smoothstep(0.035, 0.095, UV.y) * (1.0 - smoothstep(0.175, 0.275, UV.y));
	float gust = sin(TIME * (0.89 + abs(wind) * 0.52) + UV.x * 44.0)
		+ 0.42 * sin(TIME * 1.73 + UV.x * 69.0 + UV.y * 31.0);
	vec2 warped = UV + vec2(gust * forest_strength * canopy, 0.0);
	vec4 surface = texture(TEXTURE, terrain_uv(warped)) * tint;
	float luminance = dot(surface.rgb, vec3(0.2126, 0.7152, 0.0722));
	vec3 moon = mix(surface.rgb * vec3(0.40, 0.54, 0.78),
		vec3(luminance) * vec3(0.44, 0.56, 0.72), 0.69);
	vec3 lit = mix(surface.rgb, moon, moonlight);
	float far_depth = 1.0 - smoothstep(0.24, 0.96, UV.y);
	float atmospheric_fog = fog_amount * (0.06 + 0.48 * pow(far_depth, 1.25));
	COLOR = vec4(mix(lit, fog_tint.rgb, atmospheric_fog), surface.a);
	if (full_forest_backdrop) {
		vec3 forest_shade = mix(vec3(0.087, 0.115, 0.129), vec3(0.032, 0.052, 0.075), moonlight);
		COLOR.rgb = mix(forest_shade, COLOR.rgb, smoothstep(0.0, 0.15, UV.y));
	} else {
		COLOR.a *= smoothstep(0.0, edge_depth, UV.y);
	}
}
