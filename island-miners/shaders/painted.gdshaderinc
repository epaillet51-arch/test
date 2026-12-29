// A model from tools/make_models.py. Alpha of the colour texture marks the paint that takes the
// competitor's colour.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D orm_tex : filter_linear_mipmap_anisotropic;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap_anisotropic;
uniform vec3 paint : source_color = vec3(1.0);

void fragment() {
#ifdef DISSOLVE
	// Dissolve what stands right in front of the camera.
	float dither = fract(52.9829 * fract(dot(FRAGCOORD.xy, vec2(0.06711, 0.00584))));
	if (!IN_SHADOW_PASS && length(VERTEX) < 8.0 + 5.0 * dither) {
		discard;
	}
#endif
	vec4 tex = texture(albedo_tex, UV);
	vec3 orm = texture(orm_tex, UV).rgb;
	ALBEDO = tex.rgb * mix(vec3(1.0), paint, tex.a) * mix(0.55, 1.0, orm.r);
	AO = orm.r;
	ROUGHNESS = orm.g;
	METALLIC = orm.b;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
}
