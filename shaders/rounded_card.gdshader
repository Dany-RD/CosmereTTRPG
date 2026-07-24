shader_type canvas_item;

uniform sampler2D img : source_color;
uniform vec2 rect_size = vec2(120.0, 165.0);
uniform vec2 img_size = vec2(1.0, 1.0);
uniform float radius : hint_range(0.0, 80.0) = 16.0;

void fragment() {
	// scale UVs so the image fills the rect and crops the overflow.
	float rect_aspect = rect_size.x / rect_size.y;
	float img_aspect = img_size.x / img_size.y;
	vec2 uv = UV;
	if (img_aspect > rect_aspect) {
		uv.x = (uv.x - 0.5) * (rect_aspect / img_aspect) + 0.5;
	} else {
		uv.y = (uv.y - 0.5) * (img_aspect / rect_aspect) + 0.5;
	}

	vec4 col = texture(img, uv);

	vec2 p = UV * rect_size;
	vec2 half_size = rect_size * 0.5;
	vec2 q = abs(p - half_size) - (half_size - vec2(radius));
	float dist = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
	float aa = fwidth(dist);
	col.a *= 1.0 - smoothstep(-aa, aa, dist);

	COLOR = col;
}
