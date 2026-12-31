shader_type canvas_item;

uniform float top_scale : hint_range(0.3, 1.0) = 0.72;
uniform float bottom_scale : hint_range(0.7, 1.4) = 1.12;
uniform float vertical_curve : hint_range(0.5, 2.0) = 1.0;

void fragment() {
	// Slight optional foreshortening (1.0 = linear rows)
	float v = pow(clamp(UV.y, 0.0, 1.0), vertical_curve);
	float width_scale = mix(top_scale, bottom_scale, v);
	float centered_x = (UV.x - 0.5) / width_scale + 0.5;

	if (centered_x < 0.0 || centered_x > 1.0) {
		discard;
	}
	COLOR = texture(TEXTURE, vec2(centered_x, v));
}