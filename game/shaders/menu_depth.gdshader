shader_type canvas_item;

uniform vec2 light_center = vec2(0.87, 0.49);
uniform float wind = 0.65;
varying vec4 modulation;

void vertex() {
	modulation = COLOR;
}

void fragment() {
	float limbs = (1.0 - smoothstep(0.19, 0.58, UV.y)) * smoothstep(0.03, 0.16, UV.y);
	float safe_edges = smoothstep(0.001, 0.075, UV.x) * (1.0 - smoothstep(0.925, 0.999, UV.x));
	float sway = sin(TIME * 0.90 + UV.y * 8.0 + UV.x * 11.0) * 0.0023 * limbs * safe_edges * wind;
	vec4 surface = texture(TEXTURE, UV + vec2(sway, 0.0));
	vec2 lamp = (UV - light_center) * vec2(1.0, 1.65);
	float ember = exp(-112.0 * dot(lamp, lamp));
	float flicker = 0.077 + 0.030 * sin(TIME * 4.4) + 0.021 * sin(TIME * 8.3);
	surface.rgb += vec3(1.0, 0.53, 0.24) * surface.rgb * ember * flicker;
	COLOR = surface * modulation;
}
