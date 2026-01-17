// MSDF Text Rendering Shader for SDL3 GPU
// Renders terminal text using Multi-channel Signed Distance Field technique

#include <metal_stdlib>
using namespace metal;

// Vertex input matching TextVertex struct in renderer.zig
struct VertexIn {
    float2 position [[attribute(0)]];
    float2 uv [[attribute(1)]];
    float4 fg_color [[attribute(2)]];
    float4 bg_color [[attribute(3)]];
};

// Data passed from vertex to fragment shader
struct VertexOut {
    float4 position [[position]];
    float2 uv;
    float4 fg_color;
    float4 bg_color;
};

// Uniform buffer for vertex shader
struct VertexUniforms {
    float2 screen_size;
};

// Uniform buffer for fragment shader
struct FragmentUniforms {
    float distance_range;  // MSDF distance field range (typically 4.0)
};

// Vertex shader: transform pixel coordinates to NDC
vertex VertexOut text_vertex(
    VertexIn in [[stage_in]],
    constant VertexUniforms& uniforms [[buffer(0)]]
) {
    VertexOut out;

    // Convert pixel coordinates to Normalized Device Coordinates
    // SDL GPU NDC: x [-1, 1], y [-1, 1] with (0, 0) at center
    // Top-left is (-1, 1), bottom-right is (1, -1)
    float2 ndc;
    ndc.x = (in.position.x / uniforms.screen_size.x) * 2.0 - 1.0;
    ndc.y = 1.0 - (in.position.y / uniforms.screen_size.y) * 2.0;  // Flip Y for top-left origin

    out.position = float4(ndc, 0.0, 1.0);
    out.uv = in.uv;
    out.fg_color = in.fg_color;
    out.bg_color = in.bg_color;

    return out;
}

// Calculate median of three values (core MSDF operation)
inline float median(float r, float g, float b) {
    return max(min(r, g), min(max(r, g), b));
}

// Fragment shader: MSDF text rendering
fragment float4 text_fragment(
    VertexOut in [[stage_in]],
    texture2d<float> atlas [[texture(0)]],
    sampler atlas_sampler [[sampler(0)]],
    constant FragmentUniforms& uniforms [[buffer(0)]]
) {
    // Sample the MSDF texture
    float4 msdf_sample = atlas.sample(atlas_sampler, in.uv);

    // Calculate signed distance from median of RGB channels
    float sd = median(msdf_sample.r, msdf_sample.g, msdf_sample.b);

    // Map from [0, 1] to signed distance: 0.5 is the edge
    // zig-msdf convention: values < 0.5 are inside, > 0.5 are outside
    float signed_distance = 0.5 - sd;

    // Calculate screen-space distance for anti-aliasing
    // fwidth gives us the rate of change of the UV coordinate
    float2 dxdy = fwidth(in.uv);
    float screen_px_range = uniforms.distance_range / length(dxdy * 512.0);  // 512 = atlas size

    // Calculate alpha with smooth anti-aliasing
    float alpha = saturate(signed_distance * screen_px_range + 0.5);

    // Blend foreground over background based on alpha
    // Note: fg/bg swapped to match vertex data convention
    float4 color = mix(in.fg_color, in.bg_color, alpha);

    return color;
}

// Alternative fragment shader for simple alpha output (no background blending)
fragment float4 text_fragment_simple(
    VertexOut in [[stage_in]],
    texture2d<float> atlas [[texture(0)]],
    sampler atlas_sampler [[sampler(0)]],
    constant FragmentUniforms& uniforms [[buffer(0)]]
) {
    // Sample the MSDF texture
    float4 msdf_sample = atlas.sample(atlas_sampler, in.uv);

    // Calculate signed distance from median
    float sd = median(msdf_sample.r, msdf_sample.g, msdf_sample.b);
    float signed_distance = 0.5 - sd;

    // Anti-aliased alpha
    float2 dxdy = fwidth(in.uv);
    float screen_px_range = uniforms.distance_range / length(dxdy * 512.0);
    float alpha = saturate(signed_distance * screen_px_range + 0.5);

    // Output foreground color with calculated alpha
    return float4(in.fg_color.rgb, in.fg_color.a * alpha);
}
