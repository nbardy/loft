//! Linear-light Dual-Kawase pyramid for rough screen-space transmission (frosted or rough glass).
//!
//! # Chain
//! The output texture has `n` mips. Mip 0 is a sharp linear copy of the source (the Dual-Kawase
//! `down` pass with offset 0 is an exact copy; it also decodes sRGB-valued sources). Then `n`
//! down passes take the copy to pyramid levels `1/2 .. 1/2^n` (a private texture), and for every
//! `l >= 1` one tent `up` pass writes level `l + 1` back into output mip `l`. Every output mip is
//! therefore a smooth Dual-Kawase blur at its own resolution, and a glass shader picks the blur by
//! LOD (`stdlib/render/pbr_transmission.wgsl`). Total: `2n` passes, the deepest at 1/4^n pixels.
//!
//! # Strength (the model [`TransmissionPyramid::level_sigma_px`] evaluates)
//! From keel-ui's `kit_wgpu` blur, per axis in full-resolution px², with `d` the tap offset in source
//! texels: a down pass from level `L` adds `4^L (d²/2 + 1/4)`, an up pass from level `L + 1` adds
//! `4^(L+1) (4d²/3 + 1/6)` and bilinear magnification of level `l` adds `4^l / 6`. With `d = 1`:
//! sigma = 5.3, 10.7, 21.3, … px for mips 1, 2, 3: each mip doubles the blur.

use wgpu::util::DeviceExt;

/// `stdlib/post/dual_kawase.wgsl`.
pub const DUAL_KAWASE_WGSL: &str = include_str!("../../../stdlib/post/dual_kawase.wgsl");
/// `stdlib/render/pbr_transmission.wgsl`: the glass-side sampling helpers.
pub const TRANSMISSION_WGSL: &str = include_str!("../../../stdlib/render/pbr_transmission.wgsl");
/// Pyramid texel format: linear light without banding on smooth gradients.
pub const FORMAT: wgpu::TextureFormat = wgpu::TextureFormat::Rgba16Float;
/// Size of the WGSL `Pass` uniform (`texel: vec2f, offset: f32, flags: u32`).
pub const PASS_BYTES: u64 = 16;
/// Deepest pyramid; at 1080p mip 5 already blurs with sigma ≈ 85 px.
pub const MAX_LEVELS: u32 = 6;
/// Kawase taps further apart than 1.5 source texels visibly ring; 1.0 stays well inside.
const TAP_OFFSET: f64 = 1.0;
const DECODE_INPUT: u32 = 1;

/// How the source texture stores color.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum SourceEncoding {
    /// Linear values, including `*Srgb` views (they decode on read).
    Linear,
    /// sRGB-encoded values in a non-sRGB view: decode before blurring.
    SrgbValues,
}

/// Output mip count for `size`: the deepest pyramid whose shorter side is still at least 2 px.
pub fn mip_levels(size: [u32; 2]) -> u32 {
    let short = size[0].min(size[1]);
    (1..=MAX_LEVELS).take_while(|&n| short >> n >= 2).last().unwrap_or(1)
}

/// Bytes between consecutive `Pass` uniforms in one buffer.
pub fn uniform_stride(min_uniform_buffer_offset_alignment: u32) -> u64 {
    PASS_BYTES.next_multiple_of(u64::from(min_uniform_buffer_offset_alignment.max(1)))
}

fn level_size(size: [u32; 2], level: u32) -> [u32; 2] { size.map(|side| (side >> level).max(1)) }

fn pass_bytes(src_size: [u32; 2], offset: f64, flags: u32) -> [u8; 16] {
    let texel = src_size.map(|side| (1.0 / f64::from(side.max(1))) as f32);
    crate::le_bytes::<4, 16>([texel[0].to_bits(), texel[1].to_bits(), (offset as f32).to_bits(), flags])
}

/// One prebuilt pass between two pyramid images.
struct Pass {
    pipeline: wgpu::RenderPipeline,
    bind: wgpu::BindGroup,
    dst: wgpu::TextureView,
}

/// Everything that depends on the source size.
struct Chain {
    size: [u32; 2],
    levels: u32,
    output: wgpu::TextureView,
    copy_dst: wgpu::TextureView,
    passes: Vec<Pass>,
    uniforms: wgpu::Buffer,
    stride: u64,
}

/// Rough-transmission pyramid over an opaque color target. See the module docs for the chain.
pub struct TransmissionPyramid {
    layout: wgpu::BindGroupLayout,
    down: wgpu::RenderPipeline,
    up: wgpu::RenderPipeline,
    taps: wgpu::Sampler,
    trilinear: wgpu::Sampler,
    chain: Chain,
}

impl TransmissionPyramid {
    /// `size` is the size of the sources later passed to [`Self::record`].
    pub fn new(device: &wgpu::Device, size: [u32; 2]) -> Self {
        let module = crate::shader(device, "dual_kawase_wgsl", DUAL_KAWASE_WGSL);
        let layout = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("dual_kawase_bgl"),
            entries: &[crate::uniform_entry(0, wgpu::ShaderStages::FRAGMENT), crate::texture_entry(1), crate::sampler_entry(2)],
        });
        let pipeline_layout = crate::pipeline_layout(device, "dual_kawase_layout", &layout);
        let full = crate::Fullscreen { device, layout: &pipeline_layout, module: &module };
        let down = full.pipeline("dual_kawase_down", "vs", "down", FORMAT, None);
        let up = full.pipeline("dual_kawase_up", "vs", "up", FORMAT, None);
        let taps = crate::linear_sampler(device, "dual_kawase_taps", wgpu::MipmapFilterMode::Nearest);
        let trilinear = crate::linear_sampler(device, "transmission_trilinear", wgpu::MipmapFilterMode::Linear);
        let chain = Self::chain(device, &layout, &down, &up, &taps, size);
        Self { layout, down, up, taps, trilinear, chain }
    }

    fn bind(device: &wgpu::Device, layout: &wgpu::BindGroupLayout, uniforms: &wgpu::Buffer, slot: u64, stride: u64, src: &wgpu::TextureView, taps: &wgpu::Sampler) -> wgpu::BindGroup {
        device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("dual_kawase_bg"),
            layout,
            entries: &[
                wgpu::BindGroupEntry {
                    binding: 0,
                    resource: wgpu::BindingResource::Buffer(wgpu::BufferBinding { buffer: uniforms, offset: slot * stride, size: wgpu::BufferSize::new(PASS_BYTES) }),
                },
                wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(src) },
                wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::Sampler(taps) },
            ],
        })
    }

    fn chain(device: &wgpu::Device, layout: &wgpu::BindGroupLayout, down: &wgpu::RenderPipeline, up: &wgpu::RenderPipeline, taps: &wgpu::Sampler, size: [u32; 2]) -> Chain {
        let size = size.map(|side| side.max(1));
        let n = mip_levels(size);
        let output = crate::render_target(device, "transmission_pyramid", size, n, FORMAT);
        // Pyramid mip i is level i + 1.
        let pyramid = crate::render_target(device, "transmission_kawase_levels", level_size(size, 1), n, FORMAT);
        let out_mips: Vec<_> = (0..n).map(|l| crate::mip_view(&output, l)).collect();
        let levels: Vec<_> = (0..n).map(|i| crate::mip_view(&pyramid, i)).collect();
        // Slots 0 and 1: the copy, without and with sRGB decode. Then n downs, then n - 1 ups.
        let mut bytes = vec![pass_bytes(size, 0.0, 0), pass_bytes(size, 0.0, DECODE_INPUT)];
        bytes.extend((0..n).map(|i| pass_bytes(level_size(size, i), TAP_OFFSET, 0)));
        bytes.extend((1..n).map(|l| pass_bytes(level_size(size, l + 1), TAP_OFFSET, 0)));
        let stride = uniform_stride(device.limits().min_uniform_buffer_offset_alignment);
        let mut contents = vec![0u8; stride as usize * bytes.len()];
        for (chunk, pass) in contents.chunks_exact_mut(stride as usize).zip(&bytes) {
            chunk[..pass.len()].copy_from_slice(pass);
        }
        let uniforms = device.create_buffer_init(&wgpu::util::BufferInitDescriptor { label: Some("dual_kawase_passes"), contents: &contents, usage: wgpu::BufferUsages::UNIFORM });
        let bind = |slot: u32, src: &wgpu::TextureView| Self::bind(device, layout, &uniforms, u64::from(slot), stride, src, taps);
        let mut passes = Vec::with_capacity(2 * n as usize);
        for i in 0..n {
            let src = if i == 0 { &out_mips[0] } else { &levels[i as usize - 1] };
            passes.push(Pass { pipeline: down.clone(), bind: bind(2 + i, src), dst: levels[i as usize].clone() });
        }
        for l in 1..n {
            passes.push(Pass { pipeline: up.clone(), bind: bind(1 + n + l, &levels[l as usize]), dst: out_mips[l as usize].clone() });
        }
        Chain { size, levels: n, output: output.create_view(&Default::default()), copy_dst: out_mips[0].clone(), passes, uniforms, stride }
    }

    /// Rebuild for a new source size. Returns whether anything changed; [`Self::view`] is new then.
    pub fn ensure_size(&mut self, device: &wgpu::Device, size: [u32; 2]) -> bool {
        if size.map(|side| side.max(1)) == self.chain.size {
            return false;
        }
        self.chain = Self::chain(device, &self.layout, &self.down, &self.up, &self.taps, size);
        true
    }

    /// Record the `2n` passes reading `source` (the opaque color, same size as the pyramid).
    pub fn record(&self, device: &wgpu::Device, encoder: &mut wgpu::CommandEncoder, source: &wgpu::TextureView, encoding: SourceEncoding) {
        let c = &self.chain;
        let slot = match encoding {
            SourceEncoding::Linear => 0,
            SourceEncoding::SrgbValues => 1,
        };
        let copy = Self::bind(device, &self.layout, &c.uniforms, slot, c.stride, source, &self.taps);
        let black = wgpu::LoadOp::Clear(wgpu::Color::BLACK);
        crate::draw(encoder, "transmission_copy", &c.copy_dst, black, &[(&self.down, &copy, 3)]);
        for pass in &c.passes {
            crate::draw(encoder, "transmission_kawase", &pass.dst, black, &[(&pass.pipeline, &pass.bind, 3)]);
        }
    }

    /// All mips, for `textureSampleLevel` in the glass shader.
    pub fn view(&self) -> &wgpu::TextureView { &self.chain.output }

    /// Clamp-to-edge trilinear sampler for [`Self::view`].
    pub fn sampler(&self) -> &wgpu::Sampler { &self.trilinear }

    /// Mip count of [`Self::view`].
    pub fn levels(&self) -> u32 { self.chain.levels }

    /// Modelled Gaussian sigma (full-resolution px) of output mip `level`; mip 0 is sharp.
    pub fn level_sigma_px(level: u32) -> f64 {
        if level == 0 {
            return 0.0;
        }
        let d2 = TAP_OFFSET * TAP_OFFSET;
        let scale = |l: u32| 4f64.powi(l as i32);
        let down: f64 = (0..=level).map(|l| scale(l) * (d2 / 2.0 + 0.25)).sum();
        let up = scale(level + 1) * (4.0 * d2 / 3.0 + 1.0 / 6.0);
        (down + up + scale(level) / 6.0).sqrt()
    }
}
