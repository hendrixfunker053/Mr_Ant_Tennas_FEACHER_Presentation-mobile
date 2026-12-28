shader_type canvas_item;
uniform sampler2D screen_tex: hint_screen_texture, filter_linear;

uniform float abber_offset_x;
uniform float abber_offset_y;

void fragment() {
	vec2 shift = vec2(abber_offset_x, abber_offset_y) * SCREEN_PIXEL_SIZE;
	vec4 center = texture(screen_tex, SCREEN_UV);
	// abberation
	float r = texture(screen_tex, SCREEN_UV + shift).r;
	float g = center.g;
	float b = texture(screen_tex, SCREEN_UV - shift).b;
	vec4 abberation_color = vec4(r, g, b, center.a);
	
	// vignette
	float dist = distance(vec2(0.5, 0.5), UV);
	vec4 vignette_color = vec4(mix(abberation_color.rgb, vec3(0.0, 0.0, 0.0), dist * dist), 1.0);
	
	// cool crt thing

	COLOR = vignette_color;
}