// SPDX-License-Identifier: Apache-2.0
//@import "../../stdlib/core/frame_uniform.wgsl"
//@import "../../stdlib/botany/rooted_sprays.wgsl"
//@import "../../stdlib/botany/gorge_flora.wgsl"
//@import "../../stdlib/lighting/canopy_grid.wgsl"
//@import "../../stdlib/materials/habitat_pages.wgsl"
//@import "../../stdlib/render/shore_resolve.wgsl"

@group(0) @binding(2) var<storage, read> loft_params: array<vec4f>;
struct PlantInst { pos_scale:vec4f, fwd_wind:vec4f, up_offset:vec4f }
@group(1) @binding(1) var<storage, read> InstRead: array<PlantInst>;
@group(2) @binding(1) var<storage, read_write> InstWrite: array<PlantInst>;
@group(1) @binding(0) var<storage, read> FloraRead: array<FloraVertex>;
@group(2) @binding(0) var<storage, read_write> FloraWrite: array<FloraVertex>;
@group(3) @binding(0) var RestOut: texture_storage_2d<rgba32float, write>;
@group(3) @binding(1) var Rest: texture_2d<f32>;
@group(3) @binding(2) var VoxOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(4) var Air: texture_2d<f32>;
@group(3) @binding(5) var WaveOut: texture_storage_2d<rgba16float, write>;
@group(3) @binding(6) var Wave: texture_2d<f32>;
@group(3) @binding(7) var SunShadow: texture_depth_2d;
@group(3) @binding(8) var Pigment: texture_2d<f32>;
@group(3) @binding(9) var Relief: texture_2d<f32>;
@group(3) @binding(10) var Bounce: texture_2d<f32>;
@group(3) @binding(11) var Opening: texture_2d<f32>;
@group(3) @binding(12) var Linear: sampler;
@group(3) @binding(13) var Opaque: texture_2d<f32>;
@group(3) @binding(14) var WaterLayer: texture_2d<f32>;
@group(3) @binding(15) var FlowZ: texture_depth_2d;

//@import "ravine_common.wgsl"
//@import "ravine_gorge.wgsl"
//@import "ravine_botany.wgsl"
//@import "understory.wgsl"
//@import "ravine_water_and_post.wgsl"
