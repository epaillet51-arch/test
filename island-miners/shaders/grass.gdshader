shader_type spatial;
render_mode cull_disabled;
// Grass around the truck. Per instance: custom = crest, barren, slope.

#include "res://shaders/meadow.gdshaderinc"

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;
uniform sampler2D variation_tex : filter_linear_mipmap, repeat_enable;
// The average of grass.png. Reading that texture in vertex() gives a different
// colour in the OpenGL renderer.
const vec3 MEADOW = vec3(0.098, 0.160, 0.024);
uniform vec3 middle;
uniform float reach = 30.0;

varying vec3 tint;
varying float eye_distance;

void vertex() {
	highp vec3 root = MODEL_MATRIX[3].xyz;
	vec3 vary = textureLod(variation_tex, root.xz / 190.0, 0.0).rgb;
	float fine = textureLod(variation_tex, root.xz / 23.0, 0.0).g;
	float line = grass_line(vary, fine, INSTANCE_CUSTOM.g);
	float lush = smoothstep(line + 0.15, line + 0.7, root.y) * (1.0 - smoothstep(0.25, 0.7, bareness(vary, fine, INSTANCE_CUSTOM.b)));
	// Shrinks to nothing at the edge, so it never pops up.
	lush *= 1.0 - smoothstep(0.6, 0.95, distance(root.xz, middle.xz) / reach);
	vec3 pos = root + ((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - root) * lush;
	float gust = sin(TIME * 1.7 + root.x * 0.22 + root.z * 0.13) + 0.4 * sin(TIME * 4.3 + root.x * 1.9);
	pos.xz += vec2(0.13, 0.08) * gust * (1.0 - UV2.y) * lush;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(pos, 1.0)).xyz;
	tint = MEADOW * meadow_tint(vary, INSTANCE_CUSTOM.r, INSTANCE_CUSTOM.g) * mix(0.72, 1.08, INSTANCE_CUSTOM.r);
	eye_distance = distance(pos, CAMERA_POSITION_WORLD);
}

void fragment() {
	vec4 tex = texture(atlas, UV);
	if (tex.a * (1.0 + eye_distance * 0.02) < 0.45 || eye_distance < 4.0) {
		discard;
	}
	ALBEDO = tint * (0.6 + tex.r * 2.2);
	// Lit like the ground, whichever way the blade faces.
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	ROUGHNESS = 0.95;
	SPECULAR = 0.1;
}
