shader_type spatial;
render_mode cull_disabled;

uniform vec4 loop_profile; // Rear Z, front Z, center Y, radius.
uniform vec2 belt_travel;
uniform vec4 rubber_color : source_color;
uniform float rubber_roughness = 0.72;

// Coordinates in the YZ cross-section are written as (Z, Y).
float top_camber(float z, float rear, float front) {
	return 0.017 * sin(PI * clamp((z - rear) / (front - rear), 0.0, 1.0));
}

void vertex() {
	float rear = loop_profile.x;
	float front = loop_profile.y;
	float radius = loop_profile.w;
	float straight = front - rear;
	float end_arc = PI * radius;
	float loop_length = 2.0 * (straight + end_arc);
	vec2 point = VERTEX.zy - vec2(0.0, loop_profile.z);
	vec2 old_outward;
	float distance;
	float offset;

	if (point.x > front) {
		vec2 radial = point - vec2(front, 0.0);
		old_outward = normalize(radial);
		distance = straight + radius * atan(radial.x, radial.y);
		offset = length(radial) - radius;
	} else if (point.x < rear) {
		vec2 radial = point - vec2(rear, 0.0);
		old_outward = normalize(radial);
		distance = 2.0 * straight + end_arc + radius * atan(-radial.x, -radial.y);
		offset = length(radial) - radius;
	} else if (point.y > 0.0) {
		old_outward = vec2(0.0, 1.0);
		distance = point.x - rear;
		offset = point.y - radius - top_camber(point.x, rear, front);
	} else {
		old_outward = vec2(0.0, -1.0);
		distance = straight + end_arc + front - point.x;
		offset = -point.y - radius;
	}

	float travel = VERTEX.x < 0.0 ? belt_travel.x : belt_travel.y;
	distance = mod(distance + travel, loop_length);
	vec2 center;
	vec2 outward;
	if (distance < straight) {
		center = vec2(rear + distance, 0.0);
		outward = vec2(0.0, 1.0);
		center.y = top_camber(center.x, rear, front);
	} else if (distance < straight + end_arc) {
		float angle = (distance - straight) / radius;
		center = vec2(front, 0.0);
		outward = vec2(sin(angle), cos(angle));
	} else if (distance < 2.0 * straight + end_arc) {
		center = vec2(front - (distance - straight - end_arc), 0.0);
		outward = vec2(0.0, -1.0);
	} else {
		float angle = (distance - 2.0 * straight - end_arc) / radius;
		center = vec2(rear, 0.0);
		outward = -vec2(sin(angle), cos(angle));
	}
	VERTEX.zy = center + outward * (radius + offset) + vec2(0.0, loop_profile.z);
	float cosine = dot(old_outward, outward);
	float sine = old_outward.x * outward.y - old_outward.y * outward.x;
	NORMAL.zy = mat2(vec2(cosine, sine), vec2(-sine, cosine)) * NORMAL.zy;
}

void fragment() {
	ALBEDO = rubber_color.rgb;
	ROUGHNESS = rubber_roughness;
}
