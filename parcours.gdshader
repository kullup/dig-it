shader_type spatial;

varying vec3 world_position;

float hash_cell(vec2 cell) {
	vec3 value = fract(vec3(cell.xyx) * 0.1031);
	value += dot(value, value.yzx + 33.33);
	return fract((value.x + value.y) * value.z);
}

float ground_noise(vec2 position) {
	vec2 cell = floor(position);
	vec2 weight = smoothstep(vec2(0.0), vec2(1.0), fract(position));
	return mix(mix(hash_cell(cell), hash_cell(cell + vec2(1.0, 0.0)), weight.x),
		mix(hash_cell(cell + vec2(0.0, 1.0)), hash_cell(cell + 1.0), weight.x), weight.y);
}

void vertex() {
	world_position = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 ground = world_position.xz;
	float mottling = ground_noise(ground * 3.8);
	float gravel = ground_noise(ground * 39.0);
	float grit = ground_noise(ground * 119.0);
	ALBEDO = COLOR.rgb * (0.73 + 0.26 * mottling + 0.23 * gravel + 0.07 * grit);
	ROUGHNESS = 0.94;
	SPECULAR = 0.18;
}
