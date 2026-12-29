shader_type spatial;
render_mode cull_disabled, shadows_disabled;
// Gulls that circle around their instance's position. The custom data holds
// the circle's radius, speed, phase, and height of the bobbing.

void vertex() {
	float turn = TIME * INSTANCE_CUSTOM.g + INSTANCE_CUSTOM.b;
	// Flapping alternates with gliding.
	float effort = smoothstep(-0.1, 0.6, sin(TIME * 0.45 + INSTANCE_CUSTOM.b * 3.0));
	float beat = sin(TIME * 8.5 + INSTANCE_CUSTOM.b * 9.0) * effort * 0.55 + 0.16;
	vec3 v = VERTEX;
	float wing = abs(v.x);
	// The outer half of the wing lags behind and hangs.
	v.y += wing * beat - max(wing - 0.55, 0.0) * (0.35 + beat * 0.5);
	// Lean into the turn.
	float lean = sign(INSTANCE_CUSTOM.g) * 0.35;
	v.xy = mat2(vec2(cos(lean), sin(lean)), vec2(-sin(lean), cos(lean))) * v.xy;
	float yaw = -turn + (INSTANCE_CUSTOM.g > 0.0 ? 3.14159 : 0.0);
	v.xz = vec2(v.x * cos(yaw) + v.z * sin(yaw), -v.x * sin(yaw) + v.z * cos(yaw));
	v += vec3(cos(turn), 0.0, sin(turn)) * INSTANCE_CUSTOM.r;
	v.y += sin(TIME * 0.37 + INSTANCE_CUSTOM.b * 5.0) * INSTANCE_CUSTOM.a;
	VERTEX = v;
	NORMAL = vec3(0.0, 1.0, 0.0);
}

void fragment() {
	ALBEDO = COLOR.rgb;
	// Light shines through the feathers, so both sides are bright.
	NORMAL = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
	EMISSION = COLOR.rgb * 0.18;
	ROUGHNESS = 0.9;
}
