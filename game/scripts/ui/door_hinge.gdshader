shader_type canvas_item;
render_mode unshaded;

uniform sampler2D shut_art : source_color, filter_linear;
uniform sampler2D room_art : source_color, filter_linear;
uniform sampler2D walker_art : source_color, filter_linear;
uniform vec4 opening = vec4(0.23, 0.132, 0.58, 0.735);
uniform vec4 room_region = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec4 walker_region = vec4(0.0, 0.0, 1.0, 1.0);
uniform float turn_amount = 0.0;
uniform float walk_amount = -1.0;
uniform float walker_aspect = 0.62;
uniform bool from_outside = false;
uniform bool left_hinge = false;
varying vec4 tint;

void vertex() {
	tint = COLOR;
}

void fragment() {
	vec2 p = (UV - opening.xy) / opening.zw;
	vec4 base = texture(shut_art, UV);
	bool in_frame = p.x >= 0.0 && p.x <= 1.0 && p.y >= 0.0 && p.y <= 1.0;
	if (in_frame) {
		vec2 bg = room_region.xy + room_region.zw * p;
		base = texture(room_art, bg);
		base.rgb *= from_outside ? vec3(0.95, 0.90, 0.82) : vec3(0.62, 0.72, 0.87);
		float jamb = smoothstep(0.0, 0.065, min(min(p.x, 1.0 - p.x), min(p.y, 1.0 - p.y)));
		base.rgb *= mix(0.58, 1.0, jamb);
		if (walk_amount >= 0.0) {
			float progress = clamp(walk_amount, 0.0, 1.0);
			float h = from_outside ? mix(0.77, 0.55, progress) : mix(0.53, 0.97, progress);
			float w = h * walker_aspect * opening.w * TEXTURE_PIXEL_SIZE.x / (opening.z * TEXTURE_PIXEL_SIZE.y);
			float foot = from_outside ? mix(1.09, 0.78, progress) : mix(0.84, 1.16, progress);
			vec2 local = (p - vec2(mix(0.29, 0.55, progress) - w * 0.5, foot - h)) / vec2(w, h);
			if (all(greaterThanEqual(local, vec2(0.0))) && all(lessThanEqual(local, vec2(1.0)))) {
				vec4 person = texture(walker_art, walker_region.xy + local * walker_region.zw);
				base.rgb = mix(base.rgb, person.rgb * vec3(0.78, 0.72, 0.61), person.a);
			}
		}
	}
	float theta = turn_amount * 1.53;
	// The right edge is the hinge. Rays to the free edge approach the viewer inside.
	float width = max(0.025, cos(theta));
	float depth = sin(theta) * (from_outside ? -0.22 : 0.18);
	float hinge_distance = left_hinge ? p.x : 1.0 - p.x;
	float u = hinge_distance / max(0.025, width + depth * hinge_distance);
	float v = (p.y - 0.5) * (1.0 - depth * u) + 0.5;
	if (u >= 0.0 && u <= 1.0 && v >= 0.0 && v <= 1.0 && (!from_outside || in_frame)) {
		vec2 leaf = opening.xy + vec2(left_hinge ? u : 1.0 - u, v) * opening.zw;
		base = texture(shut_art, leaf);
		base.rgb *= 1.0 - 0.30 * turn_amount;
	}
	COLOR = base * tint;
}
