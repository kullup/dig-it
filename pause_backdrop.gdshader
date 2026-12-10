shader_type canvas_item;
render_mode unshaded, blend_disabled;

uniform sampler2D game_view : hint_screen_texture, repeat_disable, filter_linear_mipmap;

void fragment() {
	// Keep the blur proportional to the screen height on different displays.
	float blur_lod = max(2.0, log2(1.0 / (SCREEN_PIXEL_SIZE.y * 48.0)));
	vec3 blurred = textureLod(game_view, SCREEN_UV, blur_lod).rgb;
	COLOR = vec4(blurred * 0.30, 1.0);
}
