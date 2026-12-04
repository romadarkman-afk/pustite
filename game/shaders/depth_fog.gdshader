shader_type canvas_item;

uniform float fog_strength : hint_range(0.0, 0.7) = 0.0;
uniform vec4 fog_tint : source_color = vec4(0.72, 0.77, 0.80, 1.0);

void fragment() {
	vec4 source = COLOR;
	source.rgb = mix(source.rgb, fog_tint.rgb, clamp(fog_strength, 0.0, 0.7));
	COLOR = source;
}
