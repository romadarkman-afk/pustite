shader_type canvas_item;

uniform float fog_strength : hint_range(0.0, 0.7) = 0.0;
uniform vec4 fog_tint : source_color = vec4(0.72, 0.77, 0.80, 1.0);

uniform sampler2D snow_tex : repeat_enable, filter_linear_mipmap;
varying float snow_layer;
varying vec4 snow_tint;

void vertex() {
	// Второй проход по фактическому силуэту крыши или верхней кромке ограды.
	snow_layer = floor(UV.x * 0.5);
	UV.x -= 2.0 * snow_layer;
	snow_tint = COLOR;
}

void fragment() {
	vec4 source = COLOR;
	if (snow_layer > 0.5) {
		vec4 wood = texture(TEXTURE, UV);
		float light = dot(wood.rgb, vec3(0.30, 0.59, 0.11));
		vec3 grain = texture(snow_tex, UV * 1.7).rgb;
		float coat = smoothstep(0.07, 0.43, light + (grain.r - 0.6) * 0.26);
		if (snow_layer > 1.5) {
			float above = texture(TEXTURE, UV - vec2(0.0, 0.046)).a;
			coat = 1.0 - above;
		}
		source = vec4(grain * (0.76 + 0.52 * light), wood.a * coat) * snow_tint;
	}
	source.rgb = mix(source.rgb, fog_tint.rgb, clamp(fog_strength, 0.0, 0.7));
	COLOR = source;
}
