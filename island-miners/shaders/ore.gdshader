shader_type spatial;
// Rock with veins of gold. The blue channel of the ORM texture marks the gold.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap;
uniform sampler2D orm_tex : filter_linear_mipmap;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap;

void fragment() {
	// Dissolve what stands right in front of the camera.
	float dither = fract(52.9829 * fract(dot(FRAGCOORD.xy, vec2(0.06711, 0.00584))));
	if (!IN_SHADOW_PASS && length(VERTEX) < 6.0 + 4.0 * dither) {
		discard;
	}
	vec3 tex = texture(albedo_tex, UV).rgb;
	vec3 orm = texture(orm_tex, UV).rgb;
	ALBEDO = tex;
	AO = orm.r;
	ROUGHNESS = orm.g;
	// Fully metallic gold would only mirror the blue sky and look green.
	METALLIC = orm.b * 0.3;
	EMISSION = tex * orm.b * 0.22;
	NORMAL_MAP = texture(normal_tex, UV).rgb;
}
