//! Large-world camera precision, ported from loft_race_app's `loft_renderer.rs` tests.
use loft_postfx::camera::{CameraRayBasis, DepthSlab, FloatingOriginSector, Lens, Mat4, Rebase, SectorError, mat4_f64_to_f32, shadow_projection, view_projection};

type Vec3 = [f32; 3];
fn sub(a: Vec3, b: Vec3) -> Vec3 { [a[0] - b[0], a[1] - b[1], a[2] - b[2]] }
fn add(a: Vec3, b: Vec3) -> Vec3 { [a[0] + b[0], a[1] + b[1], a[2] + b[2]] }
fn scale(a: Vec3, s: f32) -> Vec3 { a.map(|v| v * s) }
fn dot(a: Vec3, b: Vec3) -> f32 { a[0] * b[0] + a[1] * b[1] + a[2] * b[2] }
fn unit(a: Vec3) -> Vec3 { scale(a, dot(a, a).sqrt().max(1e-12).recip()) }
fn wide(a: Vec3) -> [f64; 3] { a.map(f64::from) }

/// The race app's `view_projection(eye, fwd, fov, size, frame = 0, near)` with its 1800 m far plane.
fn vp_f32(eye: Vec3, fwd: Vec3, fov: f32, size: [u32; 2], near: f32) -> (Mat4, Mat4) {
    let lens = Lens { fov_y: f64::from(fov), near: f64::from(near), far: 1800.0 };
    let vp = view_projection(wide(eye), wide(fwd), lens, size, [0.0, 0.0]);
    (mat4_f64_to_f32(vp.view_proj), mat4_f64_to_f32(vp.inv_view_proj))
}

/// The race app's split-cascade sun projection: half-width tiles and a 3600 m slab.
fn csm_far(focus: Vec3, half: f32, side: u32, sun: Vec3) -> Mat4 {
    mat4_f64_to_f32(shadow_projection(wide(focus), f64::from(half), [side / 2, side], wide(sun), DepthSlab { span: 3600.0, near_offset: 1800.0 }))
}

/// Clip-space `x, y, z, w` of `p`.
fn clip(m: Mat4, p: Vec3) -> [f32; 4] { std::array::from_fn(|r| m[0][r] * p[0] + m[1][r] * p[1] + m[2][r] * p[2] + m[3][r]) }

/// `pbr_reflect_resolve.wgsl::world_at` evaluated against an analytic inverse, camera-relative.
fn world_at(eye: Vec3, vp: Mat4, inv: Mat4, ndc: [f32; 3]) -> Vec3 {
    let fwd_w = [vp[0][3], vp[1][3], vp[2][3]];
    let ray: Vec3 = std::array::from_fn(|k| inv[0][k] * ndc[0] + inv[1][k] * ndc[1] + fwd_w[k]);
    let hw = ndc[2] * inv[2][3] + inv[3][3];
    std::array::from_fn(|k| eye[k] + ray[k] / hw)
}

#[test]
fn camera_ray_basis_is_exact_and_jitter_free_at_vir_coordinates() {
    let eye = [-166.92_f32, 1.37, -933.75];
    let aim = [-160.20_f32, 0.72, -934.30];
    let fwd = unit(sub(aim, eye));
    let fov = 26.0_f32.to_radians();
    let size = [1920_u32, 1080];
    let (vp, _) = vp_f32(eye, fwd, fov, size, 0.45);
    let basis = CameraRayBasis::new(wide(eye), wide(fwd), f64::from(fov), size).to_mat4();

    // Project points 60 m down reconstructed rays across the viewport and verify < 0.01 px error.
    for nx in [-0.9_f32, -0.4, 0.0, 0.4, 0.9] {
        for ny in [-0.8_f32, 0.0, 0.8] {
            let raw: Vec3 = std::array::from_fn(|k| basis[0][k] * nx + basis[1][k] * ny + basis[3][k]);
            let p = add(eye, scale(unit(raw), 60.0));
            let [cx, cy, _, cw] = clip(vp, p);
            let err_px_x = ((cx / cw) - nx).abs() * 0.5 * size[0] as f32;
            let err_px_y = ((cy / cw) - ny).abs() * 0.5 * size[1] as f32;
            assert!(err_px_x < 0.01 && err_px_y < 0.01, "ray basis mismatch at ndc=({nx},{ny}): err=({err_px_x:.5}, {err_px_y:.5}) px");
        }
    }

    // Verify Depth32Float world-position reconstruction margin at 80 m (grandstand/guardrail
    // range) stays well below the split-CSM depth bias (`4e-6 * 3600 m = 14.4 mm`), matching
    // `pbr_reflect_resolve.wgsl::world_at` so whole surfaces never flip in/out of shadow.
    let (vp_ext, inv_ext) = vp_f32(eye, fwd, fov, size, 0.45);
    let p_far = add(eye, scale(fwd, 80.0));
    let [cx, cy, cz, cw] = clip(vp_ext, p_far);
    let p_rec = world_at(eye, vp_ext, inv_ext, [cx / cw, cy / cw, cz / cw]);
    let d_err = sub(p_rec, p_far);
    let err_mm = dot(d_err, d_err).sqrt() * 1000.0;
    assert!(err_mm < 5.0, "80 m Depth32Float world_at error {err_mm:.2} mm exceeds 5 mm margin (14.4 mm CSM bias)");

    // Verify camera-centered 128 m floating origin eliminates the ~13–30 mm f32 vertex-projection
    // cancellation at 126 m (VIR overpass bridge / bleachers), keeping shadow-depth error < 2 mm!
    let sector = FloatingOriginSector::new(wide(eye), 128.0, 96.0).expect("race-app sector");
    let origin = sector.origin();
    assert_eq!(origin, [-128.0, 0.0, -896.0]);
    let eye_loc = sector.to_local(wide(eye));
    let p_126_loc = add(eye_loc, scale(fwd, 126.0));
    let (vp_loc, inv_loc) = vp_f32(eye_loc, fwd, fov, size, 0.45);
    let sun = unit([-0.86, 0.24, -0.45]);
    let lvp = csm_far(sector.to_local(wide(aim)), 90.0, 4096, sun);
    let sh_z = clip(lvp, p_126_loc)[2];
    let [gx, gy, gz, gw] = clip(vp_loc, p_126_loc);
    let p_rec_loc = world_at(eye_loc, vp_loc, inv_loc, [gx / gw, gy / gw, gz / gw]);
    let rec_z = clip(lvp, p_rec_loc)[2];
    let shadow_err_mm = (rec_z - sh_z).abs() * 3600.0 * 1000.0;
    assert!(shadow_err_mm < 2.0, "126 m floating-origin shadow depth error {shadow_err_mm:.2} mm exceeds 2 mm ceiling (14.4 mm bias)");
}

#[test]
fn ray_basis_carries_fov_and_aspect_and_no_world_offset() {
    let fov = 60.0_f64.to_radians();
    let basis = CameraRayBasis::new([1.0e6, 30.0, -2.0e6], [0.0, 0.0, -1.0], fov, [1600, 900]);
    assert!((basis.tan_half_fov - (fov / 2.0).tan()).abs() < 1e-15);
    assert!((basis.aspect - 16.0 / 9.0).abs() < 1e-15);
    let m = basis.to_mat4();
    // Right is +X, up is +Y, forward is -Z, and the eye never reaches the matrix.
    assert!((f64::from(m[0][0]) - basis.tan_half_fov * basis.aspect).abs() < 1e-6);
    assert!((f64::from(m[1][1]) - basis.tan_half_fov).abs() < 1e-6);
    assert_eq!(m[3], [0.0, 0.0, -1.0, 1.0]);
    assert!(m.iter().flatten().all(|v| v.abs() <= 2.0), "entries stay O(1): {m:?}");
    // Looking straight down switches the reference axis instead of producing NaN.
    let down = CameraRayBasis::new([0.0; 3], [0.0, -1.0, 0.0], fov, [64, 64]).to_mat4();
    assert!(down.iter().flatten().all(|v| v.is_finite()), "{down:?}");
}

#[test]
fn floating_origin_holds_inside_hysteresis_and_rebases_beyond_it() {
    let mut sector = FloatingOriginSector::new([10.0, 5.0, -20.0], 128.0, 96.0).unwrap();
    assert_eq!(sector.origin(), [0.0, 0.0, 0.0]);
    // Crossing the 64 m sector boundary is not enough: the origin waits for 96 m.
    for x in [63.0, 65.0, 80.0, 95.9] {
        assert_eq!(sector.update([x, 5.0, 0.0]), Rebase::Kept, "x = {x}");
    }
    // Diagonal distance counts, not per-axis distance: (70, 70) is 99 m away.
    assert_eq!(sector.update([70.0, 0.0, 70.0]), Rebase::Moved { from: [0.0; 3], to: [128.0, 0.0, 128.0] });
    // Height never moves the origin.
    assert_eq!(sector.update([128.0, 5000.0, 128.0]), Rebase::Kept);
    // Far jumps land on the sector nearest the eye.
    assert_eq!(sector.update([1000.0, 0.0, -1000.0]), Rebase::Moved { from: [128.0, 0.0, 128.0], to: [1024.0, 0.0, -1024.0] });
    let local = sector.to_local([1000.25, 1.5, -1000.125]);
    assert_eq!(local, [-23.75, 1.5, 23.875]);
}

#[test]
fn floating_origin_never_ping_pongs_on_a_sector_boundary() {
    // Right after a rebase the eye is at most sector/√2 ≈ 90.5 m from the new origin, so the next
    // rebase needs at least 96 - 90.5 = 5.5 m of travel. A jittery walk that keeps crossing the
    // (64, 64) sector corner must honour that spacing and stay inside the 96 m disc.
    let mut sector = FloatingOriginSector::new([64.0, 0.0, 64.0], 128.0, 96.0).unwrap();
    let min_travel = 96.0 - 128.0 * std::f64::consts::FRAC_1_SQRT_2;
    let (mut eye, mut seed, mut travel, mut moves) = ([64.0_f64, 0.0, 64.0], 0x2545_f491_u32, f64::INFINITY, 0);
    for step in 0..20_000 {
        // Deterministic LCG walk with 0.5 m steps, pulled back toward the corner.
        let mut next = || {
            seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
            f64::from(seed >> 8) / f64::from(1u32 << 24) - 0.5
        };
        let (dx, dz) = (next() - 0.002 * (eye[0] - 64.0), next() - 0.002 * (eye[2] - 64.0));
        eye = [eye[0] + dx, 0.0, eye[2] + dz];
        travel += dx.hypot(dz);
        match sector.update(eye) {
            Rebase::Kept => {}
            Rebase::Moved { .. } => {
                assert!(travel >= min_travel, "rebased again after {travel:.2} m at step {step}");
                travel = 0.0;
                moves += 1;
            }
        }
        let o = sector.origin();
        assert!((eye[0] - o[0]).hypot(eye[2] - o[2]) <= 96.0, "eye left the hysteresis disc at step {step}");
    }
    assert!(moves > 0, "the walk should cross the hysteresis at least once");
}

#[test]
fn floating_origin_rejects_thrashing_configurations() {
    assert_eq!(FloatingOriginSector::new([0.0; 3], 0.0, 96.0), Err(SectorError::Sector(0.0)));
    assert!(matches!(FloatingOriginSector::new([0.0; 3], f64::NAN, 96.0), Err(SectorError::Sector(_))));
    // 128 / √2 ≈ 90.5 m: a corner eye right after a rebase would already exceed 64 m.
    assert!(matches!(FloatingOriginSector::new([0.0; 3], 128.0, 64.0), Err(SectorError::Hysteresis { .. })));
    assert!(FloatingOriginSector::new([0.0; 3], 128.0, 90.0).is_err());
    assert!(FloatingOriginSector::new([0.0; 3], 128.0, 91.0).is_ok());
}

#[test]
fn shadow_projection_snaps_focus_to_whole_texels() {
    let sun = [-0.86, 0.24, -0.45];
    let slab = DepthSlab { span: 3600.0, near_offset: 1800.0 };
    let texels = [2048, 4096];
    let a = shadow_projection([10.0, 0.0, 10.0], 90.0, texels, sun, slab);
    // A focus shift well under one texel (90 * 2 / 2048 ≈ 8.8 cm) keeps the x/y translation.
    let b = shadow_projection([10.01, 0.0, 10.01], 90.0, texels, sun, slab);
    assert_eq!([a[3][0], a[3][1]], [b[3][0], b[3][1]]);
    // A full texel moves it by exactly one texel in NDC (2 / tile).
    let x_ndc = |m: [[f64; 4]; 4]| m[3][0];
    let ndc_texel = 2.0 / 2048.0;
    let steps: Vec<f64> = (0..40).map(|i| x_ndc(shadow_projection([10.0 + 0.05 * f64::from(i), 0.0, 10.0], 90.0, texels, sun, slab))).collect();
    for pair in steps.windows(2) {
        let jump = ((pair[1] - pair[0]) / ndc_texel).abs();
        assert!(jump < 1e-9 || (jump - 1.0).abs() < 1e-6, "translation moved by {jump} texels");
    }
}

#[test]
fn rolled_shifted_frustum_round_trips_its_own_primary_rays() {
    let eye = [-166.92, 1.37, -933.75];
    let base = CameraRayBasis::new(eye, [0.0, 0.0, -1.0], 0.87, [1920, 1080]);
    assert!(base.with_up([0.0, 0.0, 1.0]).is_none());
    // A quarter roll with a non-perpendicular up hint. Ignoring it would
    // rotate the background relative to the geometry.
    let cam = base.with_up([1.0, 0.0, 0.2]).unwrap();
    assert_eq!(cam.up, [1.0, 0.0, 0.0]);
    let shift = [0.13, -0.041];
    let vp = cam.projection(0.15, 1800.0, shift);
    for [x, y] in [[0.0, 0.0], [-0.8, 0.5], [0.73, -0.81]] {
        let p: [f64; 3] = std::array::from_fn(|i| {
            let dir = cam.forward[i] + cam.tan_half_fov * (x * cam.aspect * cam.right[i] + y * cam.up[i]);
            eye[i] + 8.0 * dir
        });
        let clip: [f64; 4] = std::array::from_fn(|r| vp.view_proj[3][r]
            + (0..3).map(|k| vp.view_proj[k][r] * p[k]).sum::<f64>());
        assert!((clip[0] / clip[3] - x - shift[0]).abs() < 1e-12);
        assert!((clip[1] / clip[3] - y - shift[1]).abs() < 1e-12);
        let q: [f64; 4] = std::array::from_fn(|r|
            (0..4).map(|k| vp.inv_view_proj[k][r] * clip[k]).sum());
        for i in 0..3 {
            assert!((q[i] / q[3] - p[i]).abs() < 2e-10);
        }
    }
}
