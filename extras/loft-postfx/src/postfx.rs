//! The AgX/bloom/FXAA/RCAS display chain and the offscreen preview blit, upstreamed from
//! loft_race_app's `preview_blit.rs`.
//!
//! [`AgxBloomPostFx`] takes raw radiance or Loft's ACES present in `Rgba16Float` and writes the
//! display image. Passes, in order (shader: `stdlib/post/agx_postfx.wgsl`):
//! 1. `fs_bloom_prefilter`: per-texel inverse `aces_fit` for ACES input, soft-knee bloom extraction,
//!    exact-texel `[1,3,3,1]²` tent to half resolution (shift-invariant under 1 px pans).
//! 2. `fs_bloom_down`: Jimenez 13-tap downsample to quarter resolution.
//! 3. `fs_bloom_blur`: 9-tap tent back at half resolution (wide halation).
//! 4. `fs_agx_composite`: dual-scale bloom, warm/cool balance, vignette, AgX Punchy into `Rgba8Unorm`
//!    display RGB with perceptual luma in alpha.
//! 5. `fs_fxaa`: edge-only FXAA 3.11 (`SUBPIX_QUALITY = 0.0`; TAA already resolved subpixels).
//! 6. `fs_rcas`: FidelityFX RCAS with exact anti-ringing clamps, into the caller's target.

/// `stdlib/post/agx_postfx.wgsl`.
pub const POSTFX_WGSL: &str = include_str!("../../../stdlib/post/agx_postfx.wgsl");
/// `stdlib/post/preview_blit.wgsl`.
pub const PREVIEW_BLIT_WGSL: &str = include_str!("../../../stdlib/post/preview_blit.wgsl");

const HDR_FMT: wgpu::TextureFormat = wgpu::TextureFormat::Rgba16Float;
// Store display RGB literally so bilinear FXAA taps interpolate in perceptual space.
const TONEMAPPED_FMT: wgpu::TextureFormat = wgpu::TextureFormat::Rgba8Unorm;
/// Smallest target side; tiny swapchains (minimised windows) would otherwise collapse the pyramid.
const MIN_SIDE: u32 = 64;

fn clamp_size(size: [u32; 2]) -> [u32; 2] { size.map(|side| side.max(MIN_SIDE)) }

/// Offscreen preview target plus a dimmed-backdrop sub-window composite and a 1:1 fullscreen blit.
pub struct PreviewBlit {
    format: wgpu::TextureFormat,
    size: [u32; 2],
    view: wgpu::TextureView,
    sampler: wgpu::Sampler,
    bgl: wgpu::BindGroupLayout,
    bg: wgpu::BindGroup,
    uniform_buf: wgpu::Buffer,
    dim_pipeline: wgpu::RenderPipeline,
    blit_pipeline: wgpu::RenderPipeline,
    blit_full_pipeline: wgpu::RenderPipeline,
}

impl PreviewBlit {
    /// Backdrop opacity behind the preview window.
    const DIM_ALPHA: f32 = 0.90;
    /// Clean dark backdrop (no unblurred HUD ghosts behind menu buttons).
    const BACKDROP: wgpu::Color = wgpu::Color { r: 0.010, g: 0.015, b: 0.024, a: 1.0 };

    pub fn new(device: &wgpu::Device, format: wgpu::TextureFormat, size: [u32; 2]) -> Self {
        let size = clamp_size(size);
        let module = crate::shader(device, "preview_blit_wgsl", PREVIEW_BLIT_WGSL);
        let bgl = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("preview_blit_bgl"),
            entries: &[crate::uniform_entry(0, wgpu::ShaderStages::VERTEX_FRAGMENT), crate::texture_entry(1), crate::sampler_entry(2)],
        });
        let layout = crate::pipeline_layout(device, "preview_blit_layout", &bgl);
        let full = crate::Fullscreen { device, layout: &layout, module: &module };
        let dim_pipeline = full.pipeline("preview_dim_pipeline", "vs_dim", "fs_dim", format, Some(wgpu::BlendState::ALPHA_BLENDING));
        let blit_pipeline = full.pipeline("preview_blit_pipeline", "vs_blit", "fs_blit", format, None);
        let blit_full_pipeline = full.pipeline("preview_blit_full_pipeline", "vs_blit_full", "fs_blit", format, None);
        let sampler = crate::linear_sampler(device, "preview_blit_sampler", wgpu::MipmapFilterMode::Linear);
        let uniform_buf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("preview_blit_uniforms"),
            size: 32,
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let view = crate::render_target(device, "live_config_preview_tex", size, 1, format).create_view(&Default::default());
        let bg = Self::create_bg(device, &bgl, &uniform_buf, &view, &sampler);
        Self { format, size, view, sampler, bgl, bg, uniform_buf, dim_pipeline, blit_pipeline, blit_full_pipeline }
    }

    fn create_bg(device: &wgpu::Device, bgl: &wgpu::BindGroupLayout, uniform_buf: &wgpu::Buffer, view: &wgpu::TextureView, sampler: &wgpu::Sampler) -> wgpu::BindGroup {
        device.create_bind_group(&wgpu::BindGroupDescriptor {
            label: Some("preview_blit_bg"),
            layout: bgl,
            entries: &[
                wgpu::BindGroupEntry { binding: 0, resource: uniform_buf.as_entire_binding() },
                wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(view) },
                wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::Sampler(sampler) },
            ],
        })
    }

    pub fn ensure_size(&mut self, device: &wgpu::Device, size: [u32; 2]) {
        let size = clamp_size(size);
        if size == self.size {
            return;
        }
        self.size = size;
        self.view = crate::render_target(device, "live_config_preview_tex", size, 1, self.format).create_view(&Default::default());
        self.bg = Self::create_bg(device, &self.bgl, &self.uniform_buf, &self.view, &self.sampler);
    }

    /// The offscreen target; it is `TEXTURE_BINDING`, so UI blur can read it.
    pub fn target_view(&self) -> &wgpu::TextureView { &self.view }

    /// Blit the captured offscreen 3D scene full-screen onto `dst_view` with no dim wash.
    ///
    /// Used on live swapchain frames so Loft renders into `self.target_view()` (which supports
    /// `TEXTURE_BINDING` for Kawase frosted-glass blur), then blits 1:1 onto the swapchain before
    /// frosted-glass UI composites on top.
    pub fn blit_fullscreen(&self, _queue: &wgpu::Queue, encoder: &mut wgpu::CommandEncoder, dst_view: &wgpu::TextureView) {
        crate::draw(encoder, "preview_blit_fullscreen_pass", dst_view, wgpu::LoadOp::Clear(wgpu::Color::BLACK), &[(&self.blit_full_pipeline, &self.bg, 6)]);
    }

    /// Composite a darkened full-screen backdrop and the crisp preview sub-window `rect_px`
    /// (`x0, y0, x1, y1` in pixels, top-left origin) into `dst_view`.
    pub fn composite_to(&self, queue: &wgpu::Queue, encoder: &mut wgpu::CommandEncoder, dst_view: &wgpu::TextureView, screen_size: [u32; 2], rect_px: [f32; 4]) {
        let w = screen_size[0].max(1) as f32;
        let h = screen_size[1].max(1) as f32;
        let ndc_x0 = (rect_px[0] / w) * 2.0 - 1.0;
        let ndc_x1 = (rect_px[2] / w) * 2.0 - 1.0;
        let ndc_y1 = 1.0 - (rect_px[1] / h) * 2.0; // top
        let ndc_y0 = 1.0 - (rect_px[3] / h) * 2.0; // bottom
        let uniforms = [ndc_x0, ndc_y0, ndc_x1, ndc_y1, Self::DIM_ALPHA, 0.0, 0.0, 0.0].map(f32::to_bits);
        queue.write_buffer(&self.uniform_buf, 0, &crate::le_bytes::<8, 32>(uniforms));
        // 1. Backdrop, 2. the preview sub-window over it.
        crate::draw(encoder, "preview_blit_pass", dst_view, wgpu::LoadOp::Clear(Self::BACKDROP), &[(&self.dim_pipeline, &self.bg, 6), (&self.blit_pipeline, &self.bg, 6)]);
    }
}

/// Grade of [`AgxBloomPostFx`]. `Default` is the race app's motorsport golden-hour look.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct PostFxParams {
    /// Exposure applied after HDR recovery, before AgX.
    pub post_exposure: f32,
    /// Weight of the composited bloom.
    pub bloom_intensity: f32,
    /// Bloom energy threshold in linear HDR.
    pub bloom_threshold: f32,
    /// Half-width of the C¹ quadratic knee around the threshold.
    pub bloom_knee: f32,
    pub vignette_strength: f32,
    /// AgX Punchy contrast exponent.
    pub agx_punch: f32,
    /// RCAS sharpness in `[0, 1]`.
    pub rcas_sharpness: f32,
}

impl Default for PostFxParams {
    fn default() -> Self {
        Self {
            post_exposure: 1.34,     // AgX luminous golden-hour photographic exposure
            bloom_intensity: 0.068,  // Crisp optical bloom weight (taillights, hot rotors, headlights only)
            bloom_threshold: 1.85,   // High HDR bloom threshold so sunlit midtone paint & sky never bloom
            bloom_knee: 0.30,        // Tight soft-knee transition width (activates at energy > 1.55)
            vignette_strength: 0.16, // Subtle photographic optical vignette
            agx_punch: 1.18,         // AgX Motorsport Punchy contrast exponent
            rcas_sharpness: 0.82,    // AMD FidelityFX RCAS perceptual sharpness (stops ~0.28, zero halos)
        }
    }
}

/// Set this bit in `PbrFrame.limits.w` when rendering to an HDR attachment
/// for [`AgxBloomPostFx::encode_linear`]. Other PBR hosts keep the stock transfer.
pub const LINEAR_HDR: u32 = 0x10000;

enum SceneInput {
    Present(f32),
    Linear,
}

impl PostFxParams {
    /// `PostFxUniforms` (48 bytes) in WGSL member order.
    fn uniform_bytes(&self, input: SceneInput, is_srgb_surface: bool) -> [u8; 48] {
        let (pre_exposure, linear) = match input {
            SceneInput::Present(exposure) => (exposure, 0.0),
            SceneInput::Linear => (1.0, 1.0),
        };
        let encode_srgb = if is_srgb_surface { 0.0 } else { 1.0 };
        let words = [
            pre_exposure, self.post_exposure, self.bloom_intensity, self.bloom_threshold, self.bloom_knee,
            self.vignette_strength, self.agx_punch, encode_srgb, self.rcas_sharpness, linear, 0.0, 0.0,
        ];
        crate::le_bytes::<12, 48>(words.map(f32::to_bits))
    }
}

/// Targets and bind groups that depend on the frame size.
struct Targets {
    scene: wgpu::TextureView,
    bloom_a: wgpu::TextureView,
    bloom_b: wgpu::TextureView,
    bloom_c: wgpu::TextureView,
    tonemapped: wgpu::TextureView,
    aa: wgpu::TextureView,
    bg_prefilter: wgpu::BindGroup,
    bg_down: wgpu::BindGroup,
    bg_up: wgpu::BindGroup,
    bg_composite: wgpu::BindGroup,
    bg_fxaa: wgpu::BindGroup,
    bg_rcas: wgpu::BindGroup,
}

fn bind_textures(device: &wgpu::Device, bgl: &wgpu::BindGroupLayout, uniform_buf: &wgpu::Buffer,
                 sampler: &wgpu::Sampler, [t1, t2, t3]: [&wgpu::TextureView; 3]) -> wgpu::BindGroup {
    device.create_bind_group(&wgpu::BindGroupDescriptor {
        label: Some("agx_postfx_bg"),
        layout: bgl,
        entries: &[
            wgpu::BindGroupEntry { binding: 0, resource: uniform_buf.as_entire_binding() },
            wgpu::BindGroupEntry { binding: 1, resource: wgpu::BindingResource::TextureView(t1) },
            wgpu::BindGroupEntry { binding: 2, resource: wgpu::BindingResource::TextureView(t2) },
            wgpu::BindGroupEntry { binding: 3, resource: wgpu::BindingResource::TextureView(t3) },
            wgpu::BindGroupEntry { binding: 4, resource: wgpu::BindingResource::Sampler(sampler) },
        ],
    })
}

struct Exposure {
    sum: wgpu::TextureView,
    bind_sum: wgpu::BindGroup,
    accumulate: wgpu::RenderPipeline,
    resolve: wgpu::RenderPipeline,
}

impl Targets {
    fn new(device: &wgpu::Device, bgl: &wgpu::BindGroupLayout, uniform_buf: &wgpu::Buffer, sampler: &wgpu::Sampler, size: [u32; 2]) -> Self {
        let target = |label, size, format| crate::render_target(device, label, size, 1, format).create_view(&Default::default());
        let half = size.map(|side| (side / 2).max(1));
        let quarter = size.map(|side| (side / 4).max(1));
        let scene = target("agx_scene_hdr", size, HDR_FMT);
        let bloom_a = target("agx_bloom_a", half, HDR_FMT);
        let bloom_b = target("agx_bloom_b", quarter, HDR_FMT);
        let bloom_c = target("agx_bloom_c", half, HDR_FMT);
        let tonemapped = target("agx_tonemapped", size, TONEMAPPED_FMT);
        let aa = target("agx_edge_aa", size, TONEMAPPED_FMT);
        let bind = |a, b, c| bind_textures(device, bgl, uniform_buf, sampler, [a, b, c]);
        Self {
            bg_prefilter: bind(&scene, &scene, &scene),
            bg_down: bind(&bloom_a, &bloom_a, &bloom_a),
            bg_up: bind(&bloom_b, &bloom_b, &bloom_b),
            bg_composite: bind(&scene, &bloom_a, &bloom_c),
            bg_fxaa: bind(&tonemapped, &tonemapped, &tonemapped),
            bg_rcas: bind(&aa, &aa, &aa),
            scene,
            bloom_a,
            bloom_b,
            bloom_c,
            tonemapped,
            aa,
        }
    }
}

/// Raw radiance or Loft present -> AgX display image with bloom, FXAA and RCAS.
pub struct AgxBloomPostFx {
    /// The grade used by the next [`Self::encode`].
    pub params: PostFxParams,
    size: [u32; 2],
    sampler: wgpu::Sampler,
    bgl: wgpu::BindGroupLayout,
    uniform_buf: wgpu::Buffer,
    targets: Targets,
    exposure: Option<Exposure>,
    groups: Option<Exposure>,
    prefilter_pipeline: wgpu::RenderPipeline,
    down_pipeline: wgpu::RenderPipeline,
    blur_pipeline: wgpu::RenderPipeline,
    composite_pipeline: wgpu::RenderPipeline,
    fxaa_pipeline: wgpu::RenderPipeline,
    rcas_pipeline: wgpu::RenderPipeline,
}

impl AgxBloomPostFx {
    /// `output_format` is the format of the views later passed to [`Self::encode`].
    pub fn new(device: &wgpu::Device, output_format: wgpu::TextureFormat, size: [u32; 2]) -> Self {
        let size = clamp_size(size);
        let module = crate::shader(device, "agx_bloom_postfx_wgsl", POSTFX_WGSL);
        let bgl = device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor {
            label: Some("agx_postfx_bgl"),
            entries: &[
                crate::uniform_entry(0, wgpu::ShaderStages::FRAGMENT),
                crate::texture_entry(1),
                crate::texture_entry(2),
                crate::texture_entry(3),
                crate::sampler_entry(4),
            ],
        });
        let layout = crate::pipeline_layout(device, "agx_postfx_layout", &bgl);
        let full = crate::Fullscreen { device, layout: &layout, module: &module };
        let pipe = |label, fs, format| full.pipeline(label, "vs_full", fs, format, None);
        let sampler = crate::linear_sampler(device, "agx_postfx_sampler", wgpu::MipmapFilterMode::Linear);
        let uniform_buf = device.create_buffer(&wgpu::BufferDescriptor {
            label: Some("agx_postfx_uniforms"),
            size: 48,
            usage: wgpu::BufferUsages::UNIFORM | wgpu::BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let targets = Targets::new(device, &bgl, &uniform_buf, &sampler, size);
        Self {
            params: PostFxParams::default(),
            exposure: None,
            groups: None,
            size,
            prefilter_pipeline: pipe("agx_bloom_prefilter", "fs_bloom_prefilter", HDR_FMT),
            down_pipeline: pipe("agx_bloom_down", "fs_bloom_down", HDR_FMT),
            blur_pipeline: pipe("agx_bloom_blur", "fs_bloom_blur", HDR_FMT),
            composite_pipeline: pipe("agx_composite", "fs_agx_composite", TONEMAPPED_FMT),
            fxaa_pipeline: pipe("agx_fxaa", "fs_fxaa", TONEMAPPED_FMT),
            rcas_pipeline: pipe("agx_rcas", "fs_rcas", output_format),
            sampler,
            bgl,
            uniform_buf,
            targets,
        }
    }

    /// Rebuild the targets for a new size. Returns whether anything changed; the scene view is new then.
    pub fn ensure_size(&mut self, device: &wgpu::Device, size: [u32; 2]) -> bool {
        let size = clamp_size(size);
        if size == self.size {
            return false;
        }
        self.size = size;
        self.exposure = None;
        self.groups = None;
        self.targets = Targets::new(device, &self.bgl, &self.uniform_buf, &self.sampler, size);
        true
    }

    /// The `Rgba16Float` target Loft presents into.
    pub fn scene_view(&self) -> &wgpu::TextureView { &self.targets.scene }

    /// Two levels of 16 terms keep binary16 sums finite at full radiance.
    pub const MAX_SAMPLES: u32 = 256;

    /// Integrate 1 to 256 equal-weight samples before grading. Render raw
    /// radiance with [`LINEAR_HDR`] into `scene_view()` for each sample in
    /// `0..count`. Call `encode_linear()` only when this returns true. Sample zero
    /// discards the previous sum, including any partially completed frame.
    ///
    /// One sample bypasses accumulation. Samples 2–16 share one RGBA16F target.
    /// Only longer exposures need a second target, one pass per group of 16.
    #[must_use]
    pub fn accumulate(&mut self, device: &wgpu::Device, encoder: &mut wgpu::CommandEncoder, sample: u32, count: u32) -> bool {
        assert!(sample < count && count <= Self::MAX_SAMPLES);
        if count == 1 { return true; }
        let make = |entry: &str| {
            let module = crate::shader(device, "agx_exposure", POSTFX_WGSL);
            let layout = crate::pipeline_layout(device, "agx_exposure", &self.bgl);
            let full = crate::Fullscreen { device, layout: &layout, module: &module };
            let sum = crate::render_target(device, "agx_exposure_sum", self.size, 1, HDR_FMT).create_view(&Default::default());
            let add = wgpu::BlendComponent {
                src_factor: wgpu::BlendFactor::One,
                dst_factor: wgpu::BlendFactor::One,
                operation: wgpu::BlendOperation::Add,
            };
            Exposure {
                bind_sum: bind_textures(device, &self.bgl, &self.uniform_buf, &self.sampler, [&sum; 3]),
                sum,
                accumulate: full.pipeline("agx_integrate", "vs_full", entry, HDR_FMT,
                    Some(wgpu::BlendState { color: add, alpha: add })),
                resolve: full.pipeline("agx_resolve", "vs_full", "fs_resolve_exposure", HDR_FMT, None),
            }
        };
        let clear = wgpu::LoadOp::Clear(wgpu::Color::TRANSPARENT);
        let t = &self.targets;
        let part = self.exposure.get_or_insert_with(|| make("fs_integrate"));
        let load = if sample.is_multiple_of(16) { clear } else { wgpu::LoadOp::Load };
        crate::draw(encoder, "agx_integrate", &part.sum, load, &[(&part.accumulate, &t.bg_prefilter, 3)]);
        let complete = sample + 1 == count;
        if !complete && sample % 16 != 15 { return false; }
        let e = if count > 16 {
            // Flush a short final group with its actual weight. Clear on
            // the first flush, even if the last exposure was interrupted.
            let groups = self.groups.get_or_insert_with(|| make("fs_integrate_group"));
            let load = if sample < 16 { clear } else { wgpu::LoadOp::Load };
            crate::draw(encoder, "agx_group", &groups.sum, load, &[(&groups.accumulate, &part.bind_sum, 3)]);
            if !complete { return false; }
            groups
        } else { part };
        crate::draw(encoder, "agx_resolve", &t.scene, clear, &[(&e.resolve, &e.bind_sum, 3)]);
        true
    }

    /// Record all six passes. `pre_exposure` is the exposure Loft's tonemap applied before `aces_fit`;
    /// `is_srgb_surface` says whether `dst_view` encodes sRGB on write.
    pub fn encode(&self, queue: &wgpu::Queue, encoder: &mut wgpu::CommandEncoder, dst_view: &wgpu::TextureView, pre_exposure: f32, is_srgb_surface: bool) {
        self.display(queue, encoder, dst_view, SceneInput::Present(pre_exposure), is_srgb_surface);
    }

    /// Grade linear scene radiance directly. Use [`LINEAR_HDR`] for the PBR
    /// frame. Blend any after-geometry overlays in the same linear space.
    pub fn encode_linear(&self, queue: &wgpu::Queue, encoder: &mut wgpu::CommandEncoder, dst_view: &wgpu::TextureView, is_srgb_surface: bool) {
        self.display(queue, encoder, dst_view, SceneInput::Linear, is_srgb_surface);
    }

    fn display(&self, queue: &wgpu::Queue, encoder: &mut wgpu::CommandEncoder, dst_view: &wgpu::TextureView, input: SceneInput, is_srgb_surface: bool) {
        queue.write_buffer(&self.uniform_buf, 0, &self.params.uniform_bytes(input, is_srgb_surface));
        let t = &self.targets;
        let black = wgpu::LoadOp::Clear(wgpu::Color::BLACK);
        crate::draw(encoder, "agx_bloom_prefilter", &t.bloom_a, black, &[(&self.prefilter_pipeline, &t.bg_prefilter, 3)]);
        crate::draw(encoder, "agx_bloom_down", &t.bloom_b, black, &[(&self.down_pipeline, &t.bg_down, 3)]);
        crate::draw(encoder, "agx_bloom_up", &t.bloom_c, black, &[(&self.blur_pipeline, &t.bg_up, 3)]);
        crate::draw(encoder, "agx_composite", &t.tonemapped, black, &[(&self.composite_pipeline, &t.bg_composite, 3)]);
        crate::draw(encoder, "agx_fxaa", &t.aa, black, &[(&self.fxaa_pipeline, &t.bg_fxaa, 3)]);
        crate::draw(encoder, "agx_rcas", dst_view, black, &[(&self.rcas_pipeline, &t.bg_rcas, 3)]);
    }
}
