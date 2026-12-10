shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_disabled;

uniform vec4 dry_dirt : source_color = vec4(0.48, 0.34, 0.22, 1.0);
uniform vec4 packed_dirt : source_color = vec4(0.30, 0.21, 0.14, 1.0);
varying vec2 world_xz;

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

float grain_at(vec2 cell) {
	return fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 tread = UV * 2.0 - 1.0;
	float grain = grain_at(floor(world_xz * 130.0));
	float clumps = grain_at(floor(world_xz * 42.0));
	float edge = (1.0 - smoothstep(0.77, 1.0, abs(tread.x) + 0.15 * (clumps - 0.5)))
		* (1.0 - smoothstep(0.67, 1.0, abs(tread.y)));
	float chevron = 1.0 - smoothstep(0.18, 0.42, abs(tread.y + 0.34 * abs(tread.x) - 0.16));
	ALBEDO = mix(dry_dirt.rgb, packed_dirt.rgb, clamp(0.18 + 0.54 * chevron + 0.24 * grain, 0.0, 1.0));
	ALPHA = edge * (0.32 + 0.43 * chevron + 0.20 * grain);
	ROUGHNESS = 1.0;
}
