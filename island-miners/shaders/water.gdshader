shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

// Ground height baked by World: 0 = 8 m deep, 1 = 2 m above the sea.
uniform sampler2D ground_map : filter_linear, repeat_disable, hint_default_black;
uniform float map_size = 512.0;
uniform vec3 deep_color : source_color = vec3(0.03, 0.27, 0.42);
uniform vec3 shallow_color : source_color = vec3(0.16, 0.68, 0.70);

varying highp vec2 world_xz;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

vec2 ripple(vec2 p, vec2 dir, float freq, float speed) {
	return dir * cos(dot(p, dir) * freq + TIME * speed);
}

void fragment() {
	float ground = texture(ground_map, world_xz / map_size + 0.5).r * 10.0 - 8.0;
	float depth = max(-ground, 0.0);

	// Bend the coordinates a little so the ripples do not look like a grid.
	vec2 p = world_xz + 2.0 * vec2(sin(world_xz.y * 0.11), sin(world_xz.x * 0.13));
	vec2 slope = ripple(p, vec2(0.80, 0.60), 0.55, 1.1)
			+ ripple(p, vec2(-0.45, 0.89), 0.83, 1.4)
			+ ripple(p, vec2(0.97, -0.24), 1.37, 1.9) * 0.7
			+ ripple(p, vec2(-0.71, -0.70), 2.10, 2.3) * 0.5;
	// Fade ripples with distance to avoid shimmer.
	float near = 1.0 / (1.0 + length(VERTEX) * 0.012);
	vec3 n = normalize(vec3(-slope.x * 0.07 * near, 1.0, -slope.y * 0.07 * near));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	float wash = 0.45 + 0.3 * sin(TIME * 0.9 + (world_xz.x + world_xz.y) * 0.08);
	// Broken up by the ripples, so the surf is a ragged line and not a band.
	wash = max(wash * 0.45 + (slope.x + slope.y) * 0.05, 0.05);
	float foam = 1.0 - smoothstep(wash * 0.3, wash, depth);

	vec3 col = mix(shallow_color, deep_color, smoothstep(0.3, 6.5, depth));
	col += slope.x * 0.012 * near;
	ALBEDO = mix(col, vec3(0.95), foam * 0.8);
	ALPHA = mix(0.55, 0.96, smoothstep(0.0, 4.0, depth));
	ALPHA = max(ALPHA, foam * 0.85);
	ROUGHNESS = mix(0.32, 0.9, foam);
	SPECULAR = 0.35;
}
