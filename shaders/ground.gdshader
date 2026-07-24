shader_type spatial;
// Writing depth on an opaque material gets rejected by the Forward+ depth
// prepass. Routing through the transparent pipeline uses a normal depth
// test instead, and depth_draw_always keeps it writing depth so it still
// occludes other objects at the offset depth.
render_mode depth_draw_always;

// PBR ground shader with tiling-break + parallax occlusion mapping.

uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D normal_tex : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D roughness_tex : hint_roughness_r, filter_linear_mipmap, repeat_enable;
uniform sampler2D ao_tex : hint_default_white, filter_linear_mipmap, repeat_enable;
uniform sampler2D height_tex : hint_default_white, filter_linear_mipmap, repeat_enable;

uniform vec2 uv_scale = vec2(0.4, 0.4);
uniform float roughness_factor : hint_range(0.0, 2.0) = 1.0;
uniform float normal_strength : hint_range(0.0, 2.0) = 1.0;
uniform float ao_strength : hint_range(0.0, 1.0) = 1.0;

uniform float height_scale : hint_range(0.0, 0.2) = 0.03; // depth of the effect
uniform int parallax_min_steps = 8;                       // steps when viewed head-on
uniform int parallax_max_steps = 32;                      // steps at grazing angles

// Tiling-break controls.
uniform bool break_tiling = true;
uniform float macro_variation : hint_range(0.0, 1.0) = 0.15;
uniform float macro_scale = 3.0;

const int PARALLAX_STEP_CEILING = 64; // hard loop bound

// --- hashes / noise -------------------------------------------------------
float hash1(vec2 p) {
    return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}
vec2 hash2(vec2 p) {
    return fract(sin(vec2(dot(p, vec2(127.1, 311.7)),
                          dot(p, vec2(269.5, 183.3)))) * 43758.5453);
}
float vnoise(vec2 p) {
    vec2 i = floor(p);
    vec2 f = fract(p);
    f = f * f * (3.0 - 2.0 * f);
    float a = hash1(i);
    float b = hash1(i + vec2(1.0, 0.0));
    float c = hash1(i + vec2(0.0, 1.0));
    float d = hash1(i + vec2(1.0, 1.0));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

// --- anti-tiling sampler --------------------------------------------------
vec4 no_tile(sampler2D tex, vec2 uv, vec2 ddx, vec2 ddy) {
    vec2 iuv = floor(uv);
    vec2 fuv = fract(uv);
    vec2 ofa = hash2(iuv + vec2(0.0, 0.0));
    vec2 ofb = hash2(iuv + vec2(1.0, 0.0));
    vec2 ofc = hash2(iuv + vec2(0.0, 1.0));
    vec2 ofd = hash2(iuv + vec2(1.0, 1.0));
    vec4 cola = textureGrad(tex, uv + ofa, ddx, ddy);
    vec4 colb = textureGrad(tex, uv + ofb, ddx, ddy);
    vec4 colc = textureGrad(tex, uv + ofc, ddx, ddy);
    vec4 cold = textureGrad(tex, uv + ofd, ddx, ddy);
    vec2 b = smoothstep(0.25, 0.75, fuv);
    return mix(mix(cola, colb, b.x), mix(colc, cold, b.x), b.y);
}

// --- parallax occlusion mapping ------------------------------------------
// Marches along the tangent-space view ray through the height field and
// returns the displaced UV. Height convention: white = high, black = low.
vec2 parallax_uv(vec2 uv, vec3 view_ts, out float hit_depth) {
    float n = mix(float(parallax_max_steps), float(parallax_min_steps),
                  clamp(abs(view_ts.z), 0.0, 1.0));
    float layer_depth = 1.0 / n;
    // avoid divide-by-zero exactly at 90 degrees.
    float z = max(abs(view_ts.z), 0.001);
    vec2 delta = (view_ts.xy / z) * height_scale / n;

    vec2 cur_uv = uv;
    float cur_layer = 0.0;
    float map_depth = 1.0 - texture(height_tex, cur_uv).r;

    for (int i = 0; i < PARALLAX_STEP_CEILING; i++) {
        if (float(i) >= n || cur_layer >= map_depth) {
            break;
        }
        cur_uv -= delta;
        map_depth = 1.0 - texture(height_tex, cur_uv).r;
        cur_layer += layer_depth;
    }

    // interpolate between the last two steps
    vec2 prev_uv = cur_uv + delta;
    float after = map_depth - cur_layer;
    float before = (1.0 - texture(height_tex, prev_uv).r) - cur_layer + layer_depth;
    float w = after / (after - before);
    vec2 final_uv = mix(cur_uv, prev_uv, clamp(w, 0.0, 1.0));
    // 0 at the top surface, 1 at the deepest point.
    hit_depth = 1.0 - texture(height_tex, final_uv).r;
    return final_uv;
}

void fragment() {
    vec3 world_pos = (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
    vec2 base_uv = world_pos.xz * uv_scale;
    vec2 uv = base_uv;

    // Parallax frame matches the UV projection U=world X, V=world Z,
    // normal=world Y, in view space.
    vec3 T = normalize((VIEW_MATRIX * vec4(1.0, 0.0, 0.0, 0.0)).xyz);
    vec3 B = normalize((VIEW_MATRIX * vec4(0.0, 0.0, 1.0, 0.0)).xyz);
    vec3 N = normalize((VIEW_MATRIX * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
    mat3 tbn = mat3(T, B, N);

    // Tangent-space view direction.
    vec3 view_ts = normalize(VIEW * tbn);

    float hit_depth = 0.0;
    uv = parallax_uv(uv, view_ts, hit_depth);

    // pixel depth offset, writes the depth buffer so other objects are occluded
    float world_per_uv = length(dFdx(VERTEX)) / max(length(dFdx(base_uv)), 1e-5);
    float depth_world = hit_depth * height_scale * world_per_uv;
    vec4 clip_base = PROJECTION_MATRIX * vec4(VERTEX, 1.0);
    vec4 clip_off  = PROJECTION_MATRIX * vec4(VERTEX - NORMAL * depth_world, 1.0);
    DEPTH = FRAGCOORD.z + (clip_off.z / clip_off.w - clip_base.z / clip_base.w);

    vec2 ddx = dFdx(uv);
    vec2 ddy = dFdy(uv);

    vec3 albedo;
    vec3 nrm;
    float rough;
    float ao;

    if (break_tiling) {
        albedo = no_tile(albedo_tex, uv, ddx, ddy).rgb;
        nrm    = no_tile(normal_tex, uv, ddx, ddy).rgb;
        rough  = no_tile(roughness_tex, uv, ddx, ddy).r;
        ao     = no_tile(ao_tex, uv, ddx, ddy).r;
    } else {
        albedo = texture(albedo_tex, uv).rgb;
        nrm    = texture(normal_tex, uv).rgb;
        rough  = texture(roughness_tex, uv).r;
        ao     = texture(ao_tex, uv).r;
    }

    float m = vnoise(UV * macro_scale) * 2.0 - 1.0;
    albedo *= 1.0 + m * macro_variation;

    ALBEDO = albedo;
    NORMAL_MAP = nrm;
    NORMAL_MAP_DEPTH = normal_strength;
    ROUGHNESS = rough * roughness_factor;
    AO = mix(1.0, ao, ao_strength);
    AO_LIGHT_AFFECT = 1.0;
    METALLIC = 0.0;

    // writing alpha routes this through the transparent pipeline
    ALPHA = 1.0;
}
