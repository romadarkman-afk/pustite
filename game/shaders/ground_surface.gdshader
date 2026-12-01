shader_type canvas_item;

uniform float forest_strength : hint_range(0.0, 0.012) = 0.0;
uniform float wind = 0.2;
uniform float edge_depth : hint_range(0.005, 0.08) = 0.033;
uniform float moonlight : hint_range(0.0, 1.0) = 0.0;
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	float canopy = smoothstep(0.035, 0.095, UV.y) * (1.0 - smoothstep(0.175, 0.275, UV.y));
	float gust = sin(TIME * (0.89 + abs(wind) * 0.52) + UV.x * 44.0)
		+ 0.42 * sin(TIME * 1.73 + UV.x * 69.0 + UV.y * 31.0);
	vec2 warped = UV + vec2(gust * forest_strength * canopy, 0.0);
	vec4 surface = texture(TEXTURE, clamp(warped, vec2(0.0), vec2(1.0))) * tint;
	float luminance = dot(surface.rgb, vec3(0.2126, 0.7152, 0.0722));
	vec3 moon = mix(surface.rgb * vec3(0.40, 0.54, 0.78),
		vec3(luminance) * vec3(0.44, 0.56, 0.72), 0.69);
	COLOR = vec4(mix(surface.rgb, moon, moonlight), surface.a);
	COLOR.a *= smoothstep(0.0, edge_depth, UV.y);
}
