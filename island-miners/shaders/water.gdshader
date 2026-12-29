shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back;

#include "res://shaders/surf.gdshaderinc"

// Ground height in metres, one texel per corner of the terrain grid.
uniform sampler2D ground_map : filter_linear, repeat_disable, hint_default_black;
uniform sampler2D waves_tex : filter_linear_mipmap, repeat_enable;
uniform sampler2D variation_tex : filter_linear_mipmap, repeat_enable;
uniform float map_texels = 512.0;
uniform float cell = 3.5;
uniform vec3 deep_color : source_color = vec3(0.02, 0.20, 0.34);
uniform vec3 shallow_color : source_color = vec3(0.10, 0.62, 0.63);

varying highp vec2 world_xz;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	highp vec2 p = world_xz;
	float ground = texture(ground_map, (p / cell + 0.5) / map_texels + 0.5).r;
	float depth = max(-ground, 0.0);

	// Three layers of ripples that drift in different directions.
	vec2 slope = texture(waves_tex, p / 17.0 + TIME * vec2(0.021, 0.013)).rg
			+ texture(waves_tex, p.yx / 41.0 + TIME * vec2(-0.011, 0.012)).rg
			+ texture(waves_tex, p / 133.0 + TIME * vec2(0.004, -0.005)).rg - 1.5;
	float eye = length(VERTEX);
	float near = 1.0 / (1.0 + eye * 0.006);
	vec3 n = normalize(vec3(slope.x * 0.75 * near, 1.0, slope.y * 0.75 * near));

	// Breakers: lines of equal depth that travel to the shore. They swell up
	// in the shallows, break, and leave streaks of foam.
	float lace = texture(variation_tex, p / 9.0 + slope * 0.06).b;
	float patchy = texture(variation_tex, p / 71.0 + TIME * 0.006).g;
	float roll = fract(depth * 0.55 + TIME * 0.13 + patchy * 0.7);
	float zone = smoothstep(0.12, 0.35, depth) * (1.0 - smoothstep(1.3, 2.6, depth + patchy));
	float crest = smoothstep(0.80, 0.93, roll) * (1.0 - smoothstep(0.96, 1.0, roll));
	float trail = smoothstep(0.0, 0.06, roll) * (1.0 - smoothstep(0.06, 0.5, roll));
	float foam = zone * max(crest * smoothstep(0.25, 0.5, lace + crest * 0.3), trail * smoothstep(0.52, 0.72, lace) * 0.6);
	// The edge of the water.
	float edge = 0.10 + 0.22 * swash(p, TIME);
	foam = max(foam, (1.0 - smoothstep(edge * 0.4, edge, depth)) * smoothstep(0.2, 0.6, lace + 0.2));
	foam *= 1.0 - smoothstep(250.0, 600.0, eye) * 0.6;

	// Clear in the shallows; the bottom fades out as it gets deeper.
	float murk = 1.0 - exp(-depth * 0.5);
	vec3 col = mix(shallow_color, deep_color, smoothstep(0.6, 6.5, depth));
	col *= 0.92 + patchy * 0.16;
	// Light shines through the swell just before it breaks.
	col += vec3(0.05, 0.16, 0.13) * zone * smoothstep(0.55, 0.85, roll) * (1.0 - crest);

	// Seen at a low angle, water mirrors the sky more than it shows its colour.
	vec3 up = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	float glance = pow(1.0 - clamp(dot(up, VIEW), 0.0, 1.0), 4.0);
	NORMAL = up;
	ALBEDO = mix(col, vec3(0.93, 0.96, 0.96), foam * 0.9);
	ALPHA = max(max(mix(0.16, 1.0, max(murk, smoothstep(3.0, 6.0, depth))), glance * 0.8), foam * 0.9);
	// Thins out to nothing at the waterline.
	ALPHA *= smoothstep(0.0, 0.16, depth);
	ROUGHNESS = mix(0.14, 0.9, foam);
	SPECULAR = 0.5;
}
