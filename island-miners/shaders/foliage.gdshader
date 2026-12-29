shader_type spatial;
render_mode cull_disabled;
// Trees and bushes. Vertex colour: r = shade inside the crown, a = how much the
// wind moves it.

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;

varying vec3 tint;
varying float eye_distance;

void vertex() {
	highp vec3 root = MODEL_MATRIX[3].xyz;
	vec3 pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// Gusts travel over the island; leaves flutter on top of that.
	float gust = sin(TIME * 0.9 + root.x * 0.05 + root.z * 0.03) * 0.5 + 0.7;
	float flutter = sin(TIME * 3.1 + pos.x * 1.7 + pos.y * 2.3 + root.z);
	pos.xz += COLOR.a * (vec2(0.22, 0.13) * gust * sin(TIME * 1.4 + root.x + root.z) + 0.05 * flutter);
	pos.y += COLOR.a * 0.05 * flutter;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(pos, 1.0)).xyz;
	float lot = fract(sin(dot(floor(root.xz), vec2(12.9898, 4.1414))) * 437.58);
	tint = COLOR.r * mix(vec3(0.82, 0.95, 0.80), vec3(1.28, 1.12, 0.86), lot);
	eye_distance = distance(pos, CAMERA_POSITION_WORLD);
}

void fragment() {
	vec4 tex = texture(atlas, UV);
	// Leaves get thinner in the smaller mip levels; make up for that.
	if (tex.a * (1.0 + min(eye_distance, 200.0) * 0.012) < 0.5) {
		discard;
	}
	// Dissolve what stands right in front of the camera.
	float dither = fract(52.9829 * fract(dot(FRAGCOORD.xy, vec2(0.06711, 0.00584))));
	if (!IN_SHADOW_PASS && eye_distance < 8.0 + 5.0 * dither) {
		discard;
	}
	ALBEDO = tex.rgb * tint;
	// Both sides of a leaf are lit like the crown it belongs to.
	NORMAL = normalize(FRONT_FACING ? NORMAL : -NORMAL);
	ROUGHNESS = 0.85;
	SPECULAR = 0.2;
}
