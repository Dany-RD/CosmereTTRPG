#[compute]
#version 450


layout(local_size_x = 8, local_size_y = 8, local_size_z = 1) in;

layout(set = 0, binding = 0, rgba16f) uniform image2D color_image;
layout(set = 0, binding = 1) uniform sampler2D depth_sampler;

layout(push_constant, std430) uniform Params {
	vec2 size;          // render size in pixels
	float thickness;    // edge sample offset in pixels
	float sensitivity;  // depth-difference threshold
	vec4 outline_color; // rgb + strength in a
} params;

void main() {
	ivec2 coord = ivec2(gl_GlobalInvocationID.xy);
	if (coord.x >= int(params.size.x) || coord.y >= int(params.size.y)) {
		return;
	}
	vec2 texel = 1.0 / params.size;
	vec2 uv = (vec2(coord) + 0.5) * texel;
	float t = params.thickness;

	float dc = texture(depth_sampler, uv).r;
	float dl = texture(depth_sampler, uv - vec2(texel.x * t, 0.0)).r;
	float dr = texture(depth_sampler, uv + vec2(texel.x * t, 0.0)).r;
	float du = texture(depth_sampler, uv - vec2(0.0, texel.y * t)).r;
	float dd = texture(depth_sampler, uv + vec2(0.0, texel.y * t)).r;

	// Diffs are tiny, so amplify to keep `sensitivity` in a normal range
	float diff = (abs(dc - dl) + abs(dc - dr) + abs(dc - du) + abs(dc - dd)) * 1000.0;
	float edge = step(params.sensitivity, diff);

	vec4 col = imageLoad(color_image, coord);
	col.rgb = mix(col.rgb, params.outline_color.rgb, edge * params.outline_color.a);
	imageStore(color_image, coord, col);
}
