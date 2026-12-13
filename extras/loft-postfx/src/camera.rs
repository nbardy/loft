//! Large-world camera math: everything is evaluated in `f64` and narrowed to `f32` last.
//!
//! At `|world| ~ 1 km` an `f32` view-projection has `cond(vp) ~ 3.8e7`. Inverting it on the GPU to
//! rebuild per-pixel rays shook raymarched overlays (`iq_forest`, `sky_clouds`) by about ±2.9 px a
//! frame, and `f32` vertex projection 126 m from the camera lost 13–30 mm of `Depth32Float` shadow
//! depth. Three tools remove both:
//!
//! * [`CameraRayBasis`]: the camera-relative ray frame built analytically, so shaders never invert
//!   `view_proj` to get a ray.
//! * [`FloatingOriginSector`]: a horizontal sector origin with hysteresis, so the eye stays within
//!   ~96 m of the coordinates the GPU sees (126 m shadow error 13.1 mm -> 0.43 mm).
//! * [`view_projection`] and [`shadow_projection`]: the full products and analytic inverse in `f64`.
//!
//! Matrices are column-major (`m[column][row]`), right-handed, view looks down `-Z`, depth `0..1`.

/// Column-major `f32` matrix as uploaded to the GPU.
pub type Mat4 = [[f32; 4]; 4];
/// Column-major `f64` matrix.
pub type DMat4 = [[f64; 4]; 4];
type D3 = [f64; 3];

fn dot(a: D3, b: D3) -> f64 { a[0] * b[0] + a[1] * b[1] + a[2] * b[2] }
fn cross(a: D3, b: D3) -> D3 { [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]] }
fn unit(v: D3) -> D3 {
    let l = dot(v, v).sqrt().max(1e-12);
    [v[0] / l, v[1] / l, v[2] / l]
}

/// `lhs * rhs` for column-major matrices.
fn mul(lhs: DMat4, rhs: DMat4) -> DMat4 {
    std::array::from_fn(|c| std::array::from_fn(|r| (0..4).map(|k| lhs[k][r] * rhs[c][k]).sum()))
}

/// Narrow a matrix after all products have been taken in `f64`.
pub fn mat4_f64_to_f32(m: DMat4) -> Mat4 { m.map(|column| column.map(|v| v as f32)) }

/// Unit forward, right and up. World `+Y` is up unless the camera looks almost straight along it.
fn frame(forward: D3) -> (D3, D3, D3) {
    let f = unit(forward);
    let vertical = if f[1].abs() < 0.999 { [0.0, 1.0, 0.0] } else { [0.0, 0.0, 1.0] };
    let right = unit(cross(f, vertical));
    (f, right, cross(right, f))
}

/// The camera-relative primary-ray frame of a symmetric perspective camera.
///
/// For screen NDC `(nx, ny)` in `[-1, 1]²` the unnormalised ray is
/// `forward + nx * tan_half_fov * aspect * right + ny * tan_half_fov * up`. All entries are `O(1)`
/// and carry no world offset, so the shader-side ray has full `f32` precision anywhere in the world.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct CameraRayBasis {
    /// Ray origin (the eye) in world space; it stays out of [`Self::to_mat4`].
    pub origin: [f64; 3],
    pub forward: [f64; 3],
    pub right: [f64; 3],
    pub up: [f64; 3],
    /// `tan(fov_y / 2)`.
    pub tan_half_fov: f64,
    /// Width over height.
    pub aspect: f64,
}

impl CameraRayBasis {
    pub fn new(origin: [f64; 3], forward: [f64; 3], fov_y: f64, [w, h]: [u32; 2]) -> Self {
        let (forward, right, up) = frame(forward);
        Self { origin, forward, right, up, tan_half_fov: (0.5 * fov_y).tan(), aspect: f64::from(w.max(1)) / f64::from(h.max(1)) }
    }

    /// Align verticals to a banked horizon. The hint can have a component along
    /// the sightline. Parallel directions cannot specify roll.
    pub fn with_up(mut self, hint: [f64; 3]) -> Option<Self> {
        let axis = cross(self.forward, unit(hint));
        let norm2 = dot(axis, axis);
        if !norm2.is_finite() || norm2 < 1e-24 {
            return None;
        }
        self.right = unit(axis);
        self.up = cross(self.right, self.forward);
        Some(self)
    }

    /// Unjittered ray matrix: `(m * vec4(nx, ny, 0, 1)).xyz` is the ray direction for NDC `(nx, ny)`.
    pub fn to_mat4(&self) -> Mat4 {
        let sx = self.tan_half_fov * self.aspect;
        let sy = self.tan_half_fov;
        let f = self.forward;
        mat4_f64_to_f32([
            [self.right[0] * sx, self.right[1] * sx, self.right[2] * sx, 0.0],
            [self.up[0] * sy, self.up[1] * sy, self.up[2] * sy, 0.0],
            [0.0; 4],
            [f[0], f[1], f[2], 1.0],
        ])
    }

    /// Project this exact ray frame, including roll. The optical axis lands at
    /// `[jx, jy]` in NDC. Use zero for a centred projection, or include film
    /// jitter and lens shift here. The unshifted primary rays remain available.
    pub fn projection(&self, near: f64, far: f64, [jx, jy]: [f64; 2]) -> ViewProjection {
        let Self { origin: eye, forward: f, right, up, .. } = *self;
        let back = [-f[0], -f[1], -f[2]];
        let view = [
            [right[0], up[0], back[0], 0.0],
            [right[1], up[1], back[1], 0.0],
            [right[2], up[2], back[2], 0.0],
            [-dot(right, eye), -dot(up, eye), -dot(back, eye), 1.0],
        ];
        let world = [
            [right[0], right[1], right[2], 0.0],
            [up[0], up[1], up[2], 0.0],
            [back[0], back[1], back[2], 0.0],
            [eye[0], eye[1], eye[2], 1.0],
        ];
        let sy = self.tan_half_fov.recip();
        let sx = sy / self.aspect;
        let (a, b) = (far / (near - far), near * far / (near - far));
        let proj = [[sx, 0.0, 0.0, 0.0], [0.0, sy, 0.0, 0.0], [-jx, -jy, a, -1.0], [0.0, 0.0, b, 0.0]];
        let inverse = [
            [sx.recip(), 0.0, 0.0, 0.0],
            [0.0, sy.recip(), 0.0, 0.0],
            [0.0, 0.0, 0.0, b.recip()],
            [-jx / sx, -jy / sy, -1.0, a / b],
        ];
        ViewProjection { view_proj: mul(proj, view), inv_view_proj: mul(world, inverse) }
    }
}

/// Perspective lens. `near` and `far` are in world units.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Lens {
    pub fov_y: f64,
    pub near: f64,
    pub far: f64,
}

/// A view-projection and its analytic inverse, both in `f64`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ViewProjection {
    pub view_proj: DMat4,
    pub inv_view_proj: DMat4,
}

/// The 8-sample sub-pixel TAA sequence, in pixels, that loft_race_app shipped with.
pub const TAA_JITTER_8: [[f64; 2]; 8] = [
    [0.0, 0.0], [-0.25, 1.0 / 6.0], [0.25, -7.0 / 18.0], [-0.375, -1.0 / 18.0],
    [0.125, 5.0 / 18.0], [-0.125, -5.0 / 18.0], [0.375, 1.0 / 18.0], [-0.4375, 7.0 / 18.0],
];

/// View, projection and analytic inverse in `f64`; `jitter_px` shifts the image by sub-pixels.
///
/// Evaluate with the eye in sector-local coordinates ([`FloatingOriginSector::to_local`]). Even
/// then, keep `near >= 0.45 m` on exterior cameras: `cond(vp)` drops ~5.6× from `near = 0.08` and
/// `Depth32Float` reconstruction stays under 3 mm out to 80 m, well below a 14.4 mm shadow bias.
pub fn view_projection(eye: [f64; 3], forward: [f64; 3], lens: Lens, [w, h]: [u32; 2], jitter_px: [f64; 2]) -> ViewProjection {
    let camera = CameraRayBasis::new(eye, forward, lens.fov_y, [w, h]);
    let shift = [2.0 * jitter_px[0] / f64::from(w.max(1)), 2.0 * jitter_px[1] / f64::from(h.max(1))];
    camera.projection(lens.near, lens.far, shift)
}

/// Light-space depth slab of an orthographic shadow: `z_ndc = (near_offset - z_light) / span`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct DepthSlab {
    pub span: f64,
    pub near_offset: f64,
}

/// Texel-snapped orthographic sun projection centred on `focus`, in `f64`.
///
/// `texels` is the tile the projection fills (for a two-cascade atlas split side by side, half the
/// atlas width by its height). Snapping the focus to whole texels keeps shadow edges from crawling
/// as the focus moves. With the race app's split cascades, a 3600 m slab (`near_offset = 1800`)
/// and a 4e-6 NDC bias give 14.4 mm of bias: over 30× the 0.43 mm sector-local error at 126 m.
pub fn shadow_projection(focus: [f64; 3], half_extent: f64, texels: [u32; 2], sun_dir: [f64; 3], slab: DepthSlab) -> DMat4 {
    let back = unit(sun_dir);
    let up_ref = if back[1].abs() < 0.99 { [0.0, 1.0, 0.0] } else { [0.0, 0.0, 1.0] };
    let right = unit(cross(up_ref, back));
    let up = cross(back, right);
    let texel_x = 2.0 * half_extent / f64::from(texels[0].max(1));
    let texel_y = 2.0 * half_extent / f64::from(texels[1].max(1));
    let x = (dot(right, focus) / texel_x).round() * texel_x;
    let y = (dot(up, focus) / texel_y).round() * texel_y;
    let z = dot(back, focus);
    let view = [
        [right[0], up[0], back[0], 0.0],
        [right[1], up[1], back[1], 0.0],
        [right[2], up[2], back[2], 0.0],
        [-x, -y, -z, 1.0],
    ];
    let ortho = [
        [half_extent.recip(), 0.0, 0.0, 0.0],
        [0.0, half_extent.recip(), 0.0, 0.0],
        [0.0, 0.0, -1.0 / slab.span, 0.0],
        [0.0, 0.0, slab.near_offset / slab.span, 1.0],
    ];
    mul(ortho, view)
}

/// Why a sector configuration was refused.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum SectorError {
    /// The sector size must be finite and positive.
    Sector(f64),
    /// Right after a rebase the eye can sit `sector / √2` from the new origin (a sector corner).
    /// A smaller hysteresis would rebase again on the next frame.
    Hysteresis { hysteresis: f64, min: f64 },
}

/// What [`FloatingOriginSector::update`] did.
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Rebase {
    /// The origin stayed put.
    Kept,
    /// The origin moved: re-upload every static transform made local to `from`, and drop
    /// temporal history (TAA, motion vectors), whose positions are relative to `from`.
    Moved { from: [f64; 3], to: [f64; 3] },
}

/// A camera-following origin snapped to a horizontal grid of `sector` metres.
///
/// The origin moves only when the eye is more than `hysteresis` from it horizontally, and then to
/// the sector nearest the eye, so a camera loitering on a sector boundary never ping-pongs. The
/// race app used `sector = 128 m`, `hysteresis = 96 m`. Height stays absolute (`origin.y = 0`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct FloatingOriginSector {
    sector: f64,
    hysteresis: f64,
    origin: [f64; 3],
}

impl FloatingOriginSector {
    /// Start with the origin at the sector nearest `eye`.
    pub fn new(eye: [f64; 3], sector: f64, hysteresis: f64) -> Result<Self, SectorError> {
        if !(sector.is_finite() && sector > 0.0) {
            return Err(SectorError::Sector(sector));
        }
        let min = sector * std::f64::consts::FRAC_1_SQRT_2;
        if !(hysteresis.is_finite() && hysteresis > min) {
            return Err(SectorError::Hysteresis { hysteresis, min });
        }
        Ok(Self { sector, hysteresis, origin: snap(eye, sector) })
    }

    pub fn origin(&self) -> [f64; 3] { self.origin }

    pub fn update(&mut self, eye: [f64; 3]) -> Rebase {
        let (dx, dz) = (eye[0] - self.origin[0], eye[2] - self.origin[2]);
        if dx * dx + dz * dz <= self.hysteresis * self.hysteresis {
            return Rebase::Kept;
        }
        let from = self.origin;
        self.origin = snap(eye, self.sector);
        Rebase::Moved { from, to: self.origin }
    }

    /// World point relative to the origin: subtract in `f64`, then narrow to `f32`.
    pub fn to_local(&self, world: [f64; 3]) -> [f32; 3] {
        std::array::from_fn(|k| (world[k] - self.origin[k]) as f32)
    }
}

fn snap(eye: [f64; 3], sector: f64) -> [f64; 3] {
    [(eye[0] / sector).round() * sector, 0.0, (eye[2] / sector).round() * sector]
}
