shader_type canvas_item;
render_mode unshaded;

uniform float strength : hint_range(0.0, 1.0) = 0.32;

void fragment() {
	vec2 centered = UV * 2.0 - 1.0;
	float falloff = smoothstep(0.35, 1.8, dot(centered, centered));
	COLOR = vec4(0.0, 0.0, 0.0, falloff * strength);
}
