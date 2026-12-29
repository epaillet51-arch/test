// Ground of the islands and the volcano. Sand, grass, soil and rock blend by
// height and slope. HIGH adds the texture reads that weaker phones can't afford.
// Vertex colour: r = hollow (0) to crest (1), g = barren, b = lava.

#include "res://shaders/meadow.gdshaderinc"
#include "res://shaders/surf.gdshaderinc"

uniform sampler2D sand_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D grass_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D variation_tex : filter_linear_mipmap, repeat_enable;
#ifdef HIGH
uniform sampler2D dirt_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D rock_normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
#endif
uniform bool volcanic = false;
// Traces of the players, see wear.gd.
uniform bool worn = false;
uniform sampler2D wear_tex : filter_linear, repeat_disable;
uniform vec2 wear_origin;
uniform float wear_span = 1.0;

varying highp vec3 world_pos;
varying vec3 world_normal;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_normal = NORMAL;
}

void fragment() {
	vec3 n = normalize(world_normal);
	highp vec2 p = world_pos.xz;
	vec3 vary = texture(variation_tex, p / 190.0).rgb;
	float fine = texture(variation_tex, p / 23.0).g;
	float h = world_pos.y;

	// Rock. Steep faces need a sideways projection or the texture smears out.
#ifdef HIGH
	vec3 w = pow(abs(n), vec3(4.0));
	w /= w.x + w.y + w.z;
	vec3 rock = texture(rock_tex, p / 14.0).rgb * w.y
			+ texture(rock_tex, vec2(world_pos.z, -h) / 14.0).rgb * w.x
			+ texture(rock_tex, vec2(world_pos.x, -h) / 14.0).rgb * w.z;
	vec2 side = (texture(rock_normal_tex, vec2(world_pos.x + world_pos.z, -h) / 14.0).rg * 2.0 - 1.0) * (1.0 - w.y);
	vec2 top = (texture(rock_normal_tex, p / 14.0).rg * 2.0 - 1.0) * w.y;
	vec3 bump = vec3(top.x + side.x * n.z, side.y, -top.y - side.x * n.x);
#else
	vec2 along = abs(n.x) > abs(n.z) ? vec2(world_pos.z, -h) : vec2(world_pos.x, -h);
	vec3 rock = texture(rock_tex, (n.y > 0.75 ? p : along) / 14.0).rgb;
#endif

	vec3 col;
	float rocky;
	float rough = 0.95;
	if (volcanic) {
		// Dark basalt with patches of ash, and lava streams that glow.
		col = rock * mix(vec3(0.34, 0.31, 0.30), vec3(0.20, 0.18, 0.18), clamp(h / 60.0, 0.0, 1.0));
		col = mix(col, vec3(0.13, 0.12, 0.115), smoothstep(0.45, 0.75, vary.r) * 0.6);
		rocky = 1.0;
		float lava = smoothstep(0.35, 0.75, COLOR.b + (fine - 0.5) * 0.7);
		vec3 hot = mix(vec3(0.55, 0.03, 0.0), vec3(1.0, 0.17, 0.01), fine);
		col = mix(col, hot * 0.25, lava);
		EMISSION = hot * lava * 0.9;
	} else {
		vec3 sand = texture(sand_tex, p / 6.0).rgb;
		vec3 grass = texture(grass_tex, p / 5.0).rgb;
#ifdef HIGH
		// A second, much larger copy hides the repetition.
		sand = mix(sand, texture(sand_tex, p.yx / 29.0).rgb, 0.45);
		grass = mix(grass, texture(grass_tex, p.yx / 27.0).rgb, 0.45);
		vec3 dirt = texture(dirt_tex, p / 7.0).rgb;
#else
		vec3 dirt = rock * vec3(0.72, 0.52, 0.36);
#endif
		grass *= meadow_tint(vary, COLOR.r, COLOR.g);
		sand *= mix(0.9, 1.06, vary.g);

		float line = grass_line(vary, fine, COLOR.g);
		float green = smoothstep(line, line + 0.5, h);
		float slope = 1.0 - n.y;
		float bare = bareness(vary, fine, slope);
		rocky = smoothstep(0.15, 0.21, slope + (fine - 0.5) * 0.06);

		col = mix(sand, mix(grass, dirt, bare), green);
		col = mix(col, rock * mix(vec3(0.95), vec3(0.82, 0.86, 0.72), vary.g), rocky);
		if (worn) {
			vec2 at = (p - wear_origin) / wear_span;
			vec3 mark = texture(wear_tex, at).rgb;
			// Ragged edges, because the picture is much coarser than the ground.
			float ragged = (fine - 0.5) * 0.5 + (texture(variation_tex, p / 7.0).b - 0.5) * 0.5;
			float trodden = smoothstep(0.25, 0.55, mark.r + ragged) * (1.0 - rocky * 0.7);
			col = mix(col, mix(dirt, sand * 0.72, 0.55), trodden * 0.92);
			// Fresh earth on the rim of a crater.
			col = mix(col, dirt * 1.35, smoothstep(0.56, 0.72, mark.b));
			float soot = smoothstep(0.1, 0.8, mark.g + ragged * 0.7);
			col = mix(col, dirt * 0.12 + 0.004, soot * 0.95);
#ifdef HIGH
			vec2 off = vec2(0.8 / wear_span, 0.0);
			vec2 dent = vec2(texture(wear_tex, at + off.xy).b - texture(wear_tex, at - off.xy).b,
					texture(wear_tex, at + off.yx).b - texture(wear_tex, at - off.yx).b);
			n = normalize(n - vec3(dent.x, 0.0, dent.y) * 3.5);
#endif
		}
		// The tide leaves the shore dark and a little shiny.
		float wet = 1.0 - smoothstep(0.3, 0.75, h + (fine - 0.5) * 0.4);
		col *= mix(vec3(1.0), vec3(0.62, 0.58, 0.53), wet);
		rough = mix(0.95, 0.45, wet);
	}
	if (h < 0.6) {
		// Waves run up the beach as a thin film with a rim of foam.
		float run = swash_height(p, TIME) + (fine - 0.5) * 0.12;
		float film = 1.0 - smoothstep(run - 0.02, run, h);
		float rim = film * smoothstep(run - 0.07, run - 0.02, h) * smoothstep(0.3, 0.6, vary.b + 0.2);
		col = mix(col, col * vec3(0.80, 0.95, 0.96), film);
		col = mix(col, vec3(0.90, 0.93, 0.93), rim * 0.75);
		rough = mix(rough, 0.18, film * (1.0 - rim));
#ifdef HIGH
		// Ripples focus the sunlight into a moving net on the bottom.
		float net = min(texture(variation_tex, p / 13.0 + TIME * vec2(0.010, 0.006)).g,
				texture(variation_tex, p.yx / 15.0 - TIME * vec2(0.008, 0.011)).g);
		net = 1.0 - smoothstep(0.0, 0.10, abs(net - 0.40));
		col *= 1.0 + net * 0.55 * smoothstep(0.1, -0.5, h) * smoothstep(-5.0, -1.5, h);
#endif
	}
	// The deeper, the more the bottom takes on the colour of the sea.
	col = mix(vec3(0.02, 0.17, 0.27), col, min(exp(h * 0.42), 1.0));
	// Hollows get less light from the sky.
	col *= mix(0.72, 1.08, COLOR.r);

#ifdef HIGH
	n = normalize(n + bump * rocky * 0.7);
#endif
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);
	ALBEDO = col;
	ROUGHNESS = rough;
	SPECULAR = 0.25;
}
