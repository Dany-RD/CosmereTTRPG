shader_type canvas_item;

// Screen-space vignette.


uniform vec4 vignette_color : source_color = vec4(0.0, 0.0, 0.0, 1.0);
uniform float intensity : hint_range(0.0, 1.0) = 0.5;
uniform float radius : hint_range(0.0, 0.71) = 0.35;   // 0=center
uniform float softness : hint_range(0.01, 1.0) = 0.35;
uniform float aspect : hint_range(0.0, 2.0) = 0.0;     // 0 = round-ish; 1 = correct for 16:9-ish

void fragment() {
    vec2 d = UV - vec2(0.5);
    d.x *= mix(1.0, 16.0 / 9.0, aspect);
    float dist = length(d);

    // 0 in the safe center, ramps to 1 past `radius`.
    float v = smoothstep(radius, radius + softness, dist);

    COLOR = vec4(vignette_color.rgb, v * intensity * vignette_color.a);
}
