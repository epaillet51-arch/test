// Where grass grows and what colour it has. Shared by the ground and the grass
// on it, so that they match.

// Height above which grass takes over from sand.
float grass_line(vec3 vary, float fine, float barren) {
	return 1.1 + (vary.g - 0.35) * 1.5 + (fine - 0.5) * 0.9 + barren * 1.3;
}

// How much soil shows through, for slope = 1 - normal.y.
float bareness(vec3 vary, float fine, float slope) {
	float bare = smoothstep(0.075, 0.135, slope + (fine - 0.5) * 0.07);
	return max(bare, smoothstep(0.62, 0.72, vary.b * 0.5 + fine * 0.5) * 0.6);
}

// Dry, yellowish meadows on crests, deep green in the hollows.
vec3 meadow_tint(vec3 vary, float crest, float barren) {
	float dry = clamp(vary.r * 0.9 + (crest - 0.5) * 1.2 + barren * 0.4 - 0.1, 0.0, 1.0);
	return mix(vec3(0.72, 0.92, 0.66), vec3(1.45, 1.22, 0.92), dry);
}
