// Слой осадков и земля используют одну систему координат на краях кадра.
vec2 terrain_uv(vec2 uv) {
	vec2 p = vec2(1.0 - abs(1.0 - abs(uv.x)), uv.y);
	if (uv.y > 1.0) {
		float depth = uv.y - 1.0;
		float bend = smoothstep(0.0, 0.32, depth);
		p.x += bend * 0.15 * (0.5 - p.x);
		p.y = 1.0 - 0.20 * depth / (depth + 0.20);
	}
	return clamp(p, vec2(0.0), vec2(1.0));
}
