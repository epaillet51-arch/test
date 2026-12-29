shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;
// A dome around the camera with drifting clouds.

uniform sampler2D clouds_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 to_sun;

varying vec3 dir;

void vertex() {
	dir = VERTEX;
}

float density(vec2 uv) {
	float big = texture(clouds_tex, uv + TIME * vec2(0.0011, 0.0005)).r;
	float small = texture(clouds_tex, uv * 3.7 + TIME * vec2(0.0022, 0.0003)).g;
	return big + (small - 0.6) * 0.13;
}

void fragment() {
	vec3 d = normalize(dir);
	// A flat layer, bent down so that it doesn't get squashed at the horizon.
	vec2 uv = d.xz / (max(d.y, 0.0) + 0.22) * 0.20;
	float here = density(uv);
	float towards = density(uv + to_sun.xz * 0.022);
	float cover = smoothstep(0.53, 0.74, here);
	// The side that faces away from the sun is greyer.
	float light = clamp(0.72 + (here - towards) * 3.4 - cover * 0.16, 0.45, 1.0);
	float glow = pow(max(dot(d, to_sun), 0.0), 6.0);
	ALBEDO = mix(vec3(0.50, 0.58, 0.68), vec3(1.0, 0.975, 0.93), light) + vec3(0.12, 0.08, 0.02) * glow;
	// Thins out into the haze.
	ALPHA = cover * smoothstep(0.02, 0.16, d.y) * 0.92;
}
