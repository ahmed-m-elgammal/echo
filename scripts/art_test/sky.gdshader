shader_type canvas_item;
// A flat sky card behind the corner: cool above, warm haze at the horizon.
uniform vec4 top_color : source_color = vec4(0.42, 0.50, 0.60, 1.0);
uniform vec4 low_color : source_color = vec4(0.98, 0.87, 0.70, 1.0);

void fragment() {
	COLOR = vec4(mix(top_color.rgb, low_color.rgb, pow(clamp(UV.y, 0.0, 1.0), 1.35)), 1.0);
}
