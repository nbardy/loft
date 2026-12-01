// Offscreen preview texture blit (extras/loft-postfx `PreviewBlit`): a dimmed backdrop plus a
// textured sub-window quad, or a 1:1 fullscreen copy onto the swapchain.
struct Uniforms {
    rect_ndc: vec4<f32>, // (x0, y0, x1, y1) in NDC [-1, 1]
    dim_alpha: f32,
    _pad0: f32,
    _pad1: f32,
    _pad2: f32,
};

@group(0) @binding(0) var<uniform> u: Uniforms;
@group(0) @binding(1) var preview_tex: texture_2d<f32>;
@group(0) @binding(2) var preview_sampler: sampler;

struct VsOut {
    @builtin(position) pos: vec4<f32>,
    @location(0) uv: vec2<f32>,
};

@vertex
fn vs_dim(@builtin(vertex_index) vid: u32) -> VsOut {
    var pts = array<vec2<f32>, 6>(
        vec2<f32>(-1.0, -1.0), vec2<f32>(1.0, -1.0), vec2<f32>(1.0, 1.0),
        vec2<f32>(-1.0, -1.0), vec2<f32>(1.0, 1.0),  vec2<f32>(-1.0, 1.0),
    );
    var out: VsOut;
    out.pos = vec4<f32>(pts[vid], 0.0, 1.0);
    out.uv = vec2<f32>(0.0, 0.0);
    return out;
}

@fragment
fn fs_dim() -> @location(0) vec4<f32> {
    return vec4<f32>(0.008, 0.012, 0.020, u.dim_alpha);
}

@vertex
fn vs_blit(@builtin(vertex_index) vid: u32) -> VsOut {
    let x0 = u.rect_ndc.x;
    let y0 = u.rect_ndc.y; // bottom NDC
    let x1 = u.rect_ndc.z;
    let y1 = u.rect_ndc.w; // top NDC
    var pos_arr = array<vec2<f32>, 6>(
        vec2<f32>(x0, y1), vec2<f32>(x1, y1), vec2<f32>(x1, y0),
        vec2<f32>(x0, y1), vec2<f32>(x1, y0), vec2<f32>(x0, y0),
    );
    var uv_arr = array<vec2<f32>, 6>(
        vec2<f32>(0.0, 0.0), vec2<f32>(1.0, 0.0), vec2<f32>(1.0, 1.0),
        vec2<f32>(0.0, 0.0), vec2<f32>(1.0, 1.0), vec2<f32>(0.0, 1.0),
    );
    var out: VsOut;
    out.pos = vec4<f32>(pos_arr[vid], 0.0, 1.0);
    out.uv = uv_arr[vid];
    return out;
}

@vertex
fn vs_blit_full(@builtin(vertex_index) vid: u32) -> VsOut {
    var pos_arr = array<vec2<f32>, 6>(
        vec2<f32>(-1.0,  1.0), vec2<f32>( 1.0,  1.0), vec2<f32>( 1.0, -1.0),
        vec2<f32>(-1.0,  1.0), vec2<f32>( 1.0, -1.0), vec2<f32>(-1.0, -1.0),
    );
    var uv_arr = array<vec2<f32>, 6>(
        vec2<f32>(0.0, 0.0), vec2<f32>(1.0, 0.0), vec2<f32>(1.0, 1.0),
        vec2<f32>(0.0, 0.0), vec2<f32>(1.0, 1.0), vec2<f32>(0.0, 1.0),
    );
    var out: VsOut;
    out.pos = vec4<f32>(pos_arr[vid], 0.0, 1.0);
    out.uv = uv_arr[vid];
    return out;
}

@fragment
fn fs_blit(in: VsOut) -> @location(0) vec4<f32> {
    return vec4<f32>(textureSample(preview_tex, preview_sampler, in.uv).rgb, 1.0);
}
