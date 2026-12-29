shader_type spatial;
render_mode blend_mix, depth_draw_never, shadows_disabled;
// Tyre marks. Per instance: custom = time made, strength, seconds it lasts.

uniform sampler2D tracks_tex : filter_linear_mipmap, repeat_enable;
uniform float now;

varying float strength;

void vertex() {
	float age = now - INSTANCE_CUSTOM.r;
	strength = INSTANCE_CUSTOM.g * (1.0 - smoothstep(0.6, 1.0, age / INSTANCE_CUSTOM.b));
	// A little closer to the camera than the ground, so it never sinks in.
	vec3 pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	pos += normalize(CAMERA_POSITION_WORLD - pos) * 0.3;
	VERTEX = (inverse(MODEL_MATRIX) * vec4(pos, 1.0)).xyz;
}

void fragment() {
	ALBEDO = vec3(0.045, 0.032, 0.018);
	ALPHA = texture(tracks_tex, UV).r * strength;
	ROUGHNESS = 1.0;
	SPECULAR = 0.1;
}
