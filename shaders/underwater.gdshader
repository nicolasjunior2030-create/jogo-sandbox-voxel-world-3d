shader_type canvas_item;
uniform vec4 tint : source_color = vec4(0.1, 0.25, 0.6, 0.45);
uniform float wobble = 0.0;
void fragment() {
	COLOR = tint;
	COLOR.a *= 0.9 + 0.1 * sin(UV.y * 40.0 + TIME * 2.0) * wobble;
}
