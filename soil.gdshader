shader_type spatial;
render_mode specular_disabled;

uniform vec3 dark_earth : source_color = vec3(0.255, 0.165, 0.104);
uniform vec3 dry_earth : source_color = vec3(0.48, 0.356, 0.239);
uniform vec3 grit_color : source_color = vec3(0.57, 0.499, 0.393);
varying vec3 soil_position;

void vertex() {
	soil_position = VERTEX;
}

float hash_cell(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float soil_noise(vec2 p) {
	vec2 cell = floor(p);
	vec2 t = fract(p);
	t = t * t * (3.0 - 2.0 * t);
	return mix(
		mix(hash_cell(cell), hash_cell(cell + vec2(1.0, 0.0)), t.x),
		mix(hash_cell(cell + vec2(0.0, 1.0)), hash_cell(cell + vec2(1.0)), t.x),
		t.y
	);
}

void fragment() {
	// Oblique projection keeps the grain visible on both cut banks and the bucket load.
	vec2 p = soil_position.xz + soil_position.y * vec2(0.57, 0.79);
	float patches = soil_noise(p * 4.3);
	float aggregates = soil_noise(p * 33.0 + vec2(2.1, 7.3));
	float grains = soil_noise(p * 152.0);
	float grit = smoothstep(0.70, 0.93, aggregates) * smoothstep(0.36, 0.74, grains);
	float shade = clamp(0.14 + 0.34 * patches + 0.36 * aggregates + 0.21 * grains, 0.0, 1.0);
	vec3 earth = mix(dark_earth, dry_earth, shade);
	earth *= mix(vec3(0.91, 0.90, 0.86), vec3(1.10, 1.045, 0.96), soil_noise(p * 8.0));
	ALBEDO = mix(earth, grit_color, grit * 0.60);
	ROUGHNESS = 0.96;

	float relief = 0.007 * aggregates + 0.0016 * grains;
	vec3 tangent_x = dFdx(VERTEX);
	vec3 tangent_y = dFdy(VERTEX);
	vec3 cross_x = cross(tangent_y, NORMAL);
	vec3 cross_y = cross(NORMAL, tangent_x);
	float det = dot(tangent_x, cross_x);
	vec3 gradient = sign(det) * (dFdx(relief) * cross_x + dFdy(relief) * cross_y);
	NORMAL = normalize(max(abs(det), 1e-10) * NORMAL - gradient);
}
