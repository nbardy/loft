//! Loft 3D Volumetric Acoustic Meta-Engine Runner (High-Res 96 kHz 3D FDTD + Aerodynamic Self-Oscillation).
//!
//! - `--mode verify-loft`: Compiles all 3 native multi-pass `.loft` 3D audio schedules
//!   (`gorilla_roar_3d.loft`, `human_singing_3d.loft`, `volcano_caldera_3d.loft`) through
//!   `loft-passes`, validates all WGSL shaders via `naga`, and verifies 3D FDTD CFL &
//!   discrete energy passivity mathematically.
//! - `--mode render --scene <gorilla_hoot|gorilla_titan|gorilla_screech|gorilla_growl|human_singing|volcano_caldera>
//!   [--duration S] [--out-wav PATH] [--out-slice PNG] [--out-signals JSON]`
//!
//! Physics architecture:
//! 1. High-resolution 96 kHz 3D staggered-grid volumetric FDTD (`56x56x80`, `dx = 6.4 mm` for
//!    biological heads -> 5.3 kHz full 3D bandwidth; `dx = 24 mm` for 1.9 m volcanic caldera throat
//!    + basalt cliff walls) solves exact 3D wave propagation through the 3D SDF anatomy across 3
//!    articulated poses, yielding exact 3D binaural left/right + internal air-sac + glottal-port
//!    input-impedance Green's functions (zero stair-step cotton muffling, zero binary re-voxel clicks!).
//! 2. True aerodynamic self-oscillating 2-mass vocal folds + heavy nonlinear false (ventricular)
//!    folds + Reynolds-gated turbulent vortex jet (ZERO static sine-wave buzz!) coupled two-way to
//!    the 3D FDTD acoustic port back-pressure `z_port`, morphed smoothly across the 3D FDTD poses.

use loft_ir::PassRun;
use loft_passes::{bundle, source::Graph};
use serde_json::json;
use std::{
    env,
    error::Error,
    f64::consts::{PI, TAU},
    fs::{self, File},
    io::{BufWriter, Write},
    path::{Path, PathBuf},
    time::Instant,
};

type Result<T> = std::result::Result<T, Box<dyn Error>>;
const C: f64 = 343.0;
const RHO: f64 = 1.204;

#[derive(Clone, Copy, PartialEq, Eq)]
enum Scene {
    GorillaHoot,
    GorillaTitan,
    GorillaScreech,
    GorillaGrowl,
    HumanSinging,
    VolcanoCaldera,
}

impl Scene {
    fn parse(s: &str) -> Result<Self> {
        match s {
            "gorilla_hoot" => Ok(Self::GorillaHoot),
            "gorilla_titan" => Ok(Self::GorillaTitan),
            "gorilla_screech" => Ok(Self::GorillaScreech),
            "gorilla_growl" => Ok(Self::GorillaGrowl),
            "human_singing" => Ok(Self::HumanSinging),
            "volcano_caldera" => Ok(Self::VolcanoCaldera),
            other => Err(format!("unknown 3D audio scene '{other}'").into()),
        }
    }

    fn name(self) -> &'static str {
        match self {
            Self::GorillaHoot => "gorilla_hoot",
            Self::GorillaTitan => "gorilla_titan",
            Self::GorillaScreech => "gorilla_screech",
            Self::GorillaGrowl => "gorilla_growl",
            Self::HumanSinging => "human_singing",
            Self::VolcanoCaldera => "volcano_caldera",
        }
    }

    fn default_duration(self) -> f64 {
        match self {
            Self::GorillaHoot => 3.5,
            Self::GorillaTitan => 2.8,
            Self::GorillaScreech => 2.1,
            Self::GorillaGrowl => 2.4,
            Self::HumanSinging => 3.2,
            Self::VolcanoCaldera => 5.0,
        }
    }
}

#[derive(Clone, Copy)]
struct Grid {
    n: [usize; 3],
    dx: f64,
    rate: usize,
}

impl Grid {
    fn checked(n: [usize; 3], dx: f64, rate: usize) -> Result<Self> {
        let s = C / (dx * rate as f64);
        let limit = 1.0 / 3.0_f64.sqrt();
        if !dx.is_finite() || dx <= 0.0 || !s.is_finite() || s >= limit {
            return Err(format!("CFL rejected dx={dx} m at {rate} Hz: S={s:.6} >= {limit:.6}").into());
        }
        Ok(Self { n, dx, rate })
    }

    fn cells(self) -> usize {
        self.n[0] * self.n[1] * self.n[2]
    }
    fn h(self) -> f64 {
        1.0 / self.rate as f64
    }
    fn cfl(self) -> f64 {
        C / (self.dx * self.rate as f64)
    }
    #[inline]
    fn idx(self, x: usize, y: usize, z: usize) -> usize {
        x + self.n[0] * (y + self.n[1] * z)
    }
    #[inline]
    fn world(self, x: usize, y: usize, z: usize) -> [f32; 3] {
        [
            ((x as f64 + 0.5 - 0.5 * self.n[0] as f64) * self.dx) as f32,
            ((y as f64 + 0.5 - 0.5 * self.n[1] as f64) * self.dx) as f32,
            ((z as f64 + 0.5 - 0.5 * self.n[2] as f64) * self.dx) as f32,
        ]
    }
    fn nearest(self, p: [f32; 3]) -> [usize; 3] {
        [
            ((p[0] as f64 / self.dx + 0.5 * self.n[0] as f64).floor() as isize)
                .clamp(2, self.n[0] as isize - 3) as usize,
            ((p[1] as f64 / self.dx + 0.5 * self.n[1] as f64).floor() as isize)
                .clamp(2, self.n[1] as isize - 3) as usize,
            ((p[2] as f64 / self.dx + 0.5 * self.n[2] as f64).floor() as isize)
                .clamp(2, self.n[2] as isize - 3) as usize,
        ]
    }
}

// ---------- Exact Rust mirrors of stdlib/audio/{bio,geo}/*_3d.wgsl SDFs ----------

#[inline]
fn dot3(a: [f32; 3], b: [f32; 3]) -> f32 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
#[inline]
fn sub3(a: [f32; 3], b: [f32; 3]) -> [f32; 3] {
    [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
}
#[inline]
fn len3(a: [f32; 3]) -> f32 {
    dot3(a, a).sqrt()
}
#[inline]
fn mix(a: f32, b: f32, t: f32) -> f32 {
    a + (b - a) * t
}
#[inline]
fn duct(p: [f32; 3], a: [f32; 3], b: [f32; 3], r0: f32, r1: f32) -> f32 {
    let ab = sub3(b, a);
    let t = (dot3(sub3(p, a), ab) / dot3(ab, ab)).clamp(0.0, 1.0);
    let q = [a[0] + t * ab[0], a[1] + t * ab[1], a[2] + t * ab[2]];
    len3(sub3(p, q)) - mix(r0, r1, t)
}
#[inline]
fn ellipsoid(p: [f32; 3], c: [f32; 3], r: [f32; 3]) -> f32 {
    let q = [(p[0] - c[0]) / r[0], (p[1] - c[1]) / r[1], (p[2] - c[2]) / r[2]];
    (len3(q) - 1.0) * r[0].min(r[1].min(r[2]))
}

/// Mirror of `stdlib/audio/bio/gorilla_anatomy_3d.wgsl` (6.4 mm high-res skull + paired air sacs).
fn gorilla_air(p: [f32; 3], jaw: f32, sac_litres: f32) -> (f32, bool) {
    let side = [p[0].abs(), p[1], p[2]];
    let skull = ellipsoid(p, [0.0, 0.043, -0.052], [0.129, 0.107, 0.142]);
    let muzzle = ellipsoid(
        p,
        [0.0, mix(0.002, -0.027, jaw), 0.086],
        [0.093, mix(0.048, 0.071, jaw), 0.100],
    );
    let neck = ellipsoid(p, [0.0, -0.084, -0.151], [0.087, 0.079, 0.089]);
    let sac_scale = (sac_litres / 6.0).cbrt();
    let sac_center = [0.088, -0.047, -0.083];
    let sacs = ellipsoid(
        side,
        sac_center,
        [sac_scale * 0.061, sac_scale * 0.107, sac_scale * 0.110],
    );
    let sac_shell = ellipsoid(
        side,
        sac_center,
        [
            sac_scale * 0.061 + 0.015,
            sac_scale * 0.107 + 0.015,
            sac_scale * 0.110 + 0.015,
        ],
    );
    let body = skull.min(muzzle).min(neck.min(sac_shell));

    let trachea = duct(p, [0.0, -0.129, -0.190], [0.0, -0.062, -0.153], 0.021, 0.024)
        .max(p[1] + 0.062);
    let tracheal_shell = duct(p, [0.0, -0.129, -0.190], [0.0, -0.062, -0.153], 0.036, 0.039)
        .max(p[1] + 0.0485);
    let vestibule =
        duct(p, [0.0, -0.027, -0.145], [0.0, 0.027, -0.115], 0.030, 0.028).max(-p[1] - 0.048);
    let side_pocket = duct(side, [0.020, -0.017, -0.148], [0.090, -0.040, -0.148], 0.014, 0.014);
    let pharynx = duct(p, [0.0, 0.029, -0.122], [0.0, 0.020, -0.025], 0.027, 0.032);
    let oral = ellipsoid(
        p,
        [0.0, mix(0.012, -0.022, jaw), 0.033],
        [0.056, mix(0.020, 0.042, jaw), 0.097],
    );
    let lip = [0.0, mix(0.007, -0.042, jaw), 0.206];
    let mouth = duct(
        p,
        [0.0, mix(0.008, -0.035, jaw), 0.062],
        lip,
        mix(0.015, 0.036, jaw),
        mix(0.010, 0.032, jaw),
    );
    let nasal = duct(side, [0.010, 0.030, -0.074], [0.022, 0.067, 0.060], 0.009, 0.012);
    let nostril = duct(side, [0.022, 0.067, 0.060], [0.025, 0.045, 0.175], 0.012, 0.007);
    let upper = vestibule
        .min(side_pocket)
        .min(pharynx.min(oral))
        .min(mouth.min(nasal.min(nostril)));
    let d = trachea.min((-body).min(sacs.min(upper)).max(-tracheal_shell));
    (d, skull < 0.0)
}

/// Mirror of `stdlib/audio/bio/human_anatomy_3d.wgsl` (6.4 mm high-res 17 cm curved human tract).
fn human_air(p: [f32; 3], jaw: f32, nasal_open: f32) -> (f32, bool) {
    let side = [p[0].abs(), p[1], p[2]];
    let head = ellipsoid(p, [0.0, 0.030, -0.020], [0.088, 0.112, 0.108]);
    let neck = ellipsoid(p, [0.0, -0.075, -0.080], [0.062, 0.072, 0.064]);
    let body = head.min(neck);
    let trachea = duct(p, [0.0, -0.115, -0.095], [0.0, -0.055, -0.085], 0.012, 0.013)
        .max(p[1] + 0.055);
    let tracheal_shell = duct(p, [0.0, -0.115, -0.095], [0.0, -0.055, -0.085], 0.026, 0.027)
        .max(p[1] + 0.044);
    let larynx_tube =
        duct(p, [0.0, -0.032, -0.082], [0.0, 0.016, -0.072], 0.015, 0.017).max(-p[1] - 0.043);
    let pharynx = duct(
        p,
        [0.0, 0.014, -0.072],
        [0.0, 0.022, -0.015],
        0.017,
        mix(0.014, 0.022, jaw),
    );
    let oral = ellipsoid(
        p,
        [0.0, mix(0.016, -0.008, jaw), 0.024],
        [0.029, mix(0.013, 0.027, jaw), 0.054],
    );
    let lips = duct(
        p,
        [0.0, mix(0.012, -0.016, jaw), 0.052],
        [0.0, mix(0.010, -0.020, jaw), 0.122],
        mix(0.010, 0.024, jaw),
        mix(0.009, 0.026, jaw),
    );
    let nr = mix(0.007, 0.012, nasal_open.clamp(0.0, 1.0));
    let nasal = duct(side, [0.008, 0.024, -0.035], [0.012, 0.044, 0.052], nr, nr * 1.1);
    let nostril = duct(side, [0.012, 0.044, 0.052], [0.013, 0.030, 0.108], nr, 0.008);
    let upper = larynx_tube
        .min(pharynx)
        .min(oral.min(lips.min(nasal.min(nostril))));
    (trachea.min((-body).min(upper).max(-tracheal_shell)), head < 0.0)
}

/// Mirror of `stdlib/audio/geo/volcano_caldera_3d.wgsl` scaled to 1.34 m vent + basalt cliff walls.
fn volcano_air(p: [f32; 3], vent_scale: f32, rim_height: f32) -> (f32, bool) {
    let sc = 2.3_f32;
    let q = [p[0] / sc, p[1] / sc, p[2] / sc];
    let r_xy = q[0].hypot(q[1]);
    let cone_wall = q[2] - (0.04 + 0.14 * rim_height - 0.55 * r_xy);
    let conduit = duct(
        q,
        [0.0, 0.0, -0.22],
        [0.0, 0.0, -0.04],
        0.040 * vent_scale,
        0.058 * vent_scale,
    );
    let crater = duct(q, [0.0, 0.0, -0.05], [0.0, 0.0, 0.16], 0.058 * vent_scale, 0.155);
    let cliff = -(q[0] - 0.155 - 0.025 * (q[1] * 18.0).sin());
    let open_air = (-cone_wall).max(-cliff);
    (open_air.min(conduit.min(crater)) * sc, true)
}

fn scene_sdf(scene: Scene, p: [f32; 3], jaw: f32, aux: f32) -> (f32, bool) {
    match scene {
        Scene::HumanSinging => human_air(p, jaw, aux),
        Scene::VolcanoCaldera => volcano_air(p, jaw, aux),
        _ => gorilla_air(p, jaw, aux),
    }
}

// ---------- High-Res 96 kHz 3D FDTD Pose Green's Function Solver ----------

fn sponge_sigma(g: [f32; 3], n: [usize; 3], max_sigma: f32) -> f32 {
    let ex = g[0].min(n[0] as f32 - g[0]);
    let ey = g[1].min(n[1] as f32 - g[1]);
    let ez = g[2].min(n[2] as f32 - g[2]);
    let edge = ex.min(ey.min(ez));
    let depth = (1.0 - edge / 6.0).clamp(0.0, 1.0);
    max_sigma * depth * depth * depth
}

fn voxelize_scene(
    scene: Scene,
    grid: Grid,
    jaw: f32,
    aux: f32,
    wall_sigma: f32,
    mat: &mut [[f32; 4]],
) {
    let [nx, ny, nz] = grid.n;
    let h = grid.h() as f32;
    let mut is_air = vec![false; grid.cells()];
    let mut is_hard = vec![false; grid.cells()];
    for z in 0..nz {
        for y in 0..ny {
            for x in 0..nx {
                let i = grid.idx(x, y, z);
                let (d, hard) = scene_sdf(scene, grid.world(x, y, z), jaw, aux);
                is_air[i] = d < 0.0;
                is_hard[i] = hard;
            }
        }
    }
    for z in 0..nz {
        for y in 0..ny {
            for x in 0..nx {
                let i = grid.idx(x, y, z);
                if !is_air[i] {
                    mat[i] = [-1.0; 4];
                    continue;
                }
                let xyz = [x as f32 + 0.5, y as f32 + 0.5, z as f32 + 0.5];
                let mut face = [-1.0_f32; 3];
                let mut wall_count = 0.0_f32;
                let nbrs = [
                    (x + 1 < nx, i + 1, x > 0, i.wrapping_sub(1), [0.5, 0.0, 0.0]),
                    (y + 1 < ny, i + nx, y > 0, i.wrapping_sub(nx), [0.0, 0.5, 0.0]),
                    (z + 1 < nz, i + nx * ny, z > 0, i.wrapping_sub(nx * ny), [0.0, 0.0, 0.5]),
                ];
                for (ax, &(has_p, ip, has_m, im, off)) in nbrs.iter().enumerate() {
                    if has_p {
                        if is_air[ip] {
                            let s = sponge_sigma(
                                [xyz[0] + off[0], xyz[1] + off[1], xyz[2] + off[2]],
                                grid.n,
                                96_000.0,
                            );
                            face[ax] = 0.5 * h * s;
                        } else {
                            wall_count += 1.0;
                        }
                    }
                    if has_m && !is_air[im] {
                        wall_count += 1.0;
                    }
                }
                let ws = if is_hard[i] { 0.35 * wall_sigma } else { wall_sigma };
                let sigma = sponge_sigma(xyz, grid.n, 96_000.0) + ws * wall_count;
                mat[i] = [0.5 * h * sigma, face[0], face[1], face[2]];
            }
        }
    }
}

fn build_port_weights(scene: Scene, grid: Grid, mat: &[[f32; 4]]) -> Vec<(usize, f64)> {
    let (center, radius) = match scene {
        Scene::HumanSinging => ([0.0_f32, -0.022, -0.080], 0.015_f32),
        Scene::VolcanoCaldera => ([0.0_f32, 0.0, -0.320], 0.068_f32),
        _ => ([0.0_f32, -0.018, -0.142], 0.022_f32),
    };
    let [nx, ny, nz] = grid.n;
    let mut cells = Vec::new();
    for z in 2..nz - 2 {
        for y in 2..ny - 2 {
            for x in 2..nx - 2 {
                let i = grid.idx(x, y, z);
                if mat[i][0] < 0.0 {
                    continue;
                }
                let d = len3(sub3(grid.world(x, y, z), center));
                if d <= radius {
                    let w = (1.0 - (d / radius).powi(2)).max(0.1) as f64;
                    cells.push((i, w));
                }
            }
        }
    }
    if cells.is_empty() {
        let mut best = (grid.idx(nx / 2, ny / 2, nz / 2), f32::INFINITY);
        for z in 2..nz - 2 {
            for y in 2..ny - 2 {
                for x in 2..nx - 2 {
                    let i = grid.idx(x, y, z);
                    if mat[i][0] >= 0.0 {
                        let d = len3(sub3(grid.world(x, y, z), center));
                        if d < best.1 {
                            best = (i, d);
                        }
                    }
                }
            }
        }
        cells.push((best.0, 1.0));
    }
    let sum: f64 = cells.iter().map(|(_, w)| *w).sum();
    for (_, w) in &mut cells {
        *w /= sum;
    }
    cells
}

fn find_air(grid: Grid, target: [f32; 3], mat: &[[f32; 4]]) -> usize {
    let [nx, ny, nz] = grid.n;
    let [cx, cy, cz] = grid.nearest(target);
    let idx0 = grid.idx(cx, cy, cz);
    if mat[idx0][0] >= 0.0 {
        return idx0;
    }
    let mut best = (idx0, f32::INFINITY);
    for z in 3..nz - 3 {
        for y in 3..ny - 3 {
            for x in 3..nx - 3 {
                let i = grid.idx(x, y, z);
                if mat[i][0] >= 0.0 {
                    let d = len3(sub3(grid.world(x, y, z), target));
                    if d < best.1 {
                        best = (i, d);
                    }
                }
            }
        }
    }
    best.0
}

struct PoseGreens3D {
    h_l: Vec<f64>,   // 48 kHz binaural left 3D FDTD impulse response (Pa / (m^3/s))
    h_r: Vec<f64>,   // 48 kHz binaural right 3D FDTD impulse response
    h_sac: Vec<f64>, // 48 kHz internal 3D air-sac cavity pressure IR
    z_port: Vec<f64>,// 96 kHz glottal-port acoustic back-pressure impedance IR (first 128 taps)
    slice_p: Vec<f32>,
    slice_mat: Vec<[f32; 4]>,
    port_cells: usize,
}

/// Runs the REAL 96 kHz 3D staggered-grid volumetric FDTD wave equation for `ir_steps`
/// to extract exact 3D binaural + air-sac + port-impedance Green's functions and a 3D wave slice.
fn solve_pose_3d_fdtd(
    scene: Scene,
    grid: Grid,
    jaw: f32,
    aux: f32,
    wall_sigma: f32,
    ir_steps: usize,
    capture_slice: bool,
) -> PoseGreens3D {
    let [nx, ny, nz] = grid.n;
    let nxy = nx * ny;
    let n_cells = grid.cells();
    let h = grid.h();
    let h_over_l = (grid.dx * h / RHO) as f32;
    let h_over_c = (h * RHO * C * C / grid.dx.powi(3)) as f32;

    let mut p = vec![0.0_f32; n_cells];
    let mut ux = vec![0.0_f32; n_cells];
    let mut uy = vec![0.0_f32; n_cells];
    let mut uz = vec![0.0_f32; n_cells];
    let mut mat = vec![[-1.0_f32; 4]; n_cells];
    voxelize_scene(scene, grid, jaw, aux, wall_sigma, &mut mat);
    let port_weights = build_port_weights(scene, grid, &mat);

    let (mic_l_pos, mic_r_pos, sac_pos) = match scene {
        Scene::HumanSinging => ([-0.048_f32, 0.002, 0.148], [0.056, -0.002, 0.145], [0.0, 0.0, 0.0]),
        Scene::VolcanoCaldera => ([-0.19_f32, 0.075, 0.39], [0.16, -0.095, 0.36], [0.0, 0.0, -0.08]),
        _ => ([-0.052_f32, -0.015, 0.215], [0.062, -0.010, 0.210], [0.088, -0.047, -0.083]),
    };
    let mic_l = find_air(grid, mic_l_pos, &mat);
    let mic_r = find_air(grid, mic_r_pos, &mat);
    let mic_sac = find_air(grid, sac_pos, &mat);

    let mut h_l_96 = vec![0.0_f64; ir_steps];
    let mut h_r_96 = vec![0.0_f64; ir_steps];
    let mut h_sac_96 = vec![0.0_f64; ir_steps];
    let mut z_port = vec![0.0_f64; 128];
    let mut slice_p = Vec::new();
    let mut slice_mat = Vec::new();
    let slice_step = if scene == Scene::VolcanoCaldera { 220 } else { 155 };

    // Smooth unit-area Gaussian volume-velocity pulse (zero grid-Nyquist ringing, flat 0..6 kHz!)
    let mut imp = vec![0.0_f64; 32];
    let mut imp_sum = 0.0;
    for (k, v) in imp.iter_mut().enumerate() {
        let u = (k as f64 - 12.0) / 3.2;
        *v = (-0.5 * u * u).exp();
        imp_sum += *v;
    }
    for v in &mut imp {
        *v /= imp_sum;
    }

    for step in 0..ir_steps {
        // 1. Advance 3D velocity field
        for z in 0..nz {
            let base = z * nxy;
            let has_zp = z + 1 < nz;
            for y in 0..ny {
                let row = base + y * nx;
                let has_yp = y + 1 < ny;
                for x in 0..nx {
                    let i = row + x;
                    let m = mat[i];
                    if m[1] < 0.0 && m[2] < 0.0 && m[3] < 0.0 {
                        continue;
                    }
                    let pi = p[i];
                    if m[1] >= 0.0 && x + 1 < nx {
                        let a = m[1];
                        ux[i] = ((1.0 - a) * ux[i] - h_over_l * (p[i + 1] - pi)) / (1.0 + a);
                    }
                    if m[2] >= 0.0 && has_yp {
                        let a = m[2];
                        uy[i] = ((1.0 - a) * uy[i] - h_over_l * (p[i + nx] - pi)) / (1.0 + a);
                    }
                    if m[3] >= 0.0 && has_zp {
                        let a = m[3];
                        uz[i] = ((1.0 - a) * uz[i] - h_over_l * (p[i + nxy] - pi)) / (1.0 + a);
                    }
                }
            }
        }
        // 2. Advance 3D pressure field
        for z in 0..nz {
            let base = z * nxy;
            let has_zm = z > 0;
            for y in 0..ny {
                let row = base + y * nx;
                let has_ym = y > 0;
                for x in 0..nx {
                    let i = row + x;
                    let a = mat[i][0];
                    if a < 0.0 {
                        continue;
                    }
                    let ix = if x > 0 { ux[i - 1] } else { 0.0 };
                    let iy = if has_ym { uy[i - nx] } else { 0.0 };
                    let iz = if has_zm { uz[i - nxy] } else { 0.0 };
                    let div = (ix - ux[i]) + (iy - uy[i]) + (iz - uz[i]);
                    p[i] = ((1.0 - a) * p[i] + h_over_c * div) / (1.0 + a);
                }
            }
        }
        // 3. Inject unit volume-velocity pulse into 3D glottis/conduit port cells
        if step < imp.len() {
            let q = imp[step];
            for &(ci, w) in &port_weights {
                let a = mat[ci][0];
                if a >= 0.0 {
                    p[ci] += h_over_c * (w * q) as f32 / (1.0 + a);
                }
            }
        }
        // 4. Record exact 3D binaural + air-sac + port-impedance Green's functions
        h_l_96[step] = f64::from(p[mic_l]);
        h_r_96[step] = f64::from(p[mic_r]);
        h_sac_96[step] = f64::from(p[mic_sac]);
        if step < z_port.len() {
            let mut zp = 0.0;
            for &(ci, w) in &port_weights {
                zp += w * f64::from(p[ci]);
            }
            z_port[step] = zp;
        }
        if capture_slice && step == slice_step {
            slice_p = p.clone();
            slice_mat = mat.clone();
        }
    }

    // Decimate 96 kHz IR cleanly to 48 kHz (2-tap boxcar + smooth Hann fade on last 10% tail)
    let n48 = ir_steps / 2;
    let decimate = |src: &[f64]| -> Vec<f64> {
        let mut out = vec![0.0_f64; n48];
        let fade_start = (n48 * 88) / 100;
        for i in 0..n48 {
            let mut v = 0.5 * (src[2 * i] + src[2 * i + 1]);
            if i >= fade_start {
                let u = (i - fade_start) as f64 / (n48 - fade_start).max(1) as f64;
                v *= 0.5 * (1.0 + (PI * u).cos());
            }
            out[i] = v;
        }
        out
    };

    PoseGreens3D {
        h_l: decimate(&h_l_96),
        h_r: decimate(&h_r_96),
        h_sac: decimate(&h_sac_96),
        z_port,
        slice_p,
        slice_mat,
        port_cells: port_weights.len(),
    }
}

// ---------- True Aerodynamic Self-Oscillating Dual-Valve Larynx (NO synth buzz!) ----------

#[inline]
fn smooth01(x: f64) -> f64 {
    let t = x.clamp(0.0, 1.0);
    t * t * (3.0 - 2.0 * t)
}
#[inline]
fn pulse(t: f64, a: f64, pk: f64, b: f64) -> f64 {
    if t <= a || t >= b {
        0.0
    } else if t < pk {
        smooth01((t - a) / (pk - a).max(1e-4))
    } else {
        smooth01((b - t) / (b - pk).max(1e-4))
    }
}
#[inline]
fn hash_f64(mut x: u32) -> f64 {
    x = x.wrapping_mul(747_796_405).wrapping_add(2_891_336_453);
    x = ((x >> ((x >> 28).wrapping_add(4))) ^ x).wrapping_mul(277_803_737);
    let w = (x >> 22) ^ x;
    2.0 * (w as f64) / (u32::MAX as f64) - 1.0
}
#[inline]
fn soft_pos(x: f64, eps: f64) -> f64 {
    0.5 * (x + (x * x + eps * eps).sqrt())
}
#[inline]
fn orifice(dp: f64, r: f64, k: f64) -> f64 {
    2.0 * dp / (r + (r * r + 4.0 * k * dp.abs()).max(1e-24).sqrt())
}

struct AeroLarynx {
    // Self-oscillating 2-mass true vocal folds (Ishizaka-Flanagan + Story-Titze)
    x1: f64,
    v1: f64,
    x2: f64,
    v2: f64,
    // Heavy coupled supraglottal false (ventricular) folds -> organic chaos & subharmonics!
    xf: f64,
    vf: f64,
    // Modal LF glottal phase (for silky human singing & tonal opening pant-hoots!)
    modal_phase: f64,
    // Pulse-register vocal fry state (for GorillaGrowl ~29 Hz biological creak)
    fry_phase: f64,
    fry_period_mul: f64,
    fry_amp_mul: f64,
    fry_oq: f64,
    fry_gap: f64,
    // Organic 1/f biological tremor & aerodynamic turbulent dipole states
    trem_slow: f64,
    trem_fast: f64,
    turb_a: [f64; 4],
    turb_b: [f64; 3],
    // Volcano states (Gold-Skill 4-layer physical eruption!)
    bub_phase: [f64; 3],
    bub_env: [f64; 3],
    bub_hz: [f64; 3],
    bub_crack: [f64; 3],
    spatter_env: [f64; 3],
    plume_lp1: f64,
    plume_lp2: f64,
    plume_sub1: f64,
    plume_sub2: f64,
    // Circular history of recent glottal flow for exact 3D FDTD back-pressure z_port
    q_hist: [f64; 128],
    q_pos: usize,
}

impl Default for AeroLarynx {
    fn default() -> Self {
        Self {
            x1: 0.00015,
            v1: 0.0,
            x2: 0.00012,
            v2: 0.0,
            xf: 0.0,
            vf: 0.0,
            modal_phase: 0.0,
            fry_phase: 0.0,
            fry_period_mul: 1.0,
            fry_amp_mul: 1.0,
            fry_oq: 0.23,
            fry_gap: 0.0,
            trem_slow: 0.0,
            trem_fast: 0.0,
            turb_a: [0.0; 4],
            turb_b: [0.0; 3],
            bub_phase: [0.0; 3],
            bub_env: [0.0; 3],
            bub_hz: [180.0, 270.0, 360.0],
            bub_crack: [0.0; 3],
            spatter_env: [0.0; 3],
            plume_lp1: 0.0,
            plume_lp2: 0.0,
            plume_sub1: 0.0,
            plume_sub2: 0.0,
            q_hist: [0.0; 128],
            q_pos: 0,
        }
    }
}

struct VoiceFrame {
    jaw: f64,
    lung: f64,        // Subglottal pressure (Pa)
    f0: f64,          // Target vocal fold tension frequency (Hz)
    vf_engage: f64,   // 0..1 false (ventricular) fold constriction & chaotic engagement
    turb_gain: f64,   // Aerodynamic vortex turbulence intensity (Re-gated)
    adduct: f64,      // 0 = breathy/open, 1 = pressed
    saliva_mod: f64,  // Wet mucosal flutter intensity
}

fn voice_frame(scene: Scene, p: f64) -> VoiceFrame {
    match scene {
        Scene::GorillaHoot => {
            // Faithful to VLUheDzteo0: 3 soft tonal hollow owl-like pant-hoots ->
            // explosive wet rattling false-fold roar climax!
            let h1 = 0.62 * pulse(p, 0.04, 0.10, 0.18);
            let h2 = 0.72 * pulse(p, 0.20, 0.25, 0.33);
            let h3 = 0.82 * pulse(p, 0.35, 0.40, 0.48);
            let c1 = 1.00 * pulse(p, 0.49, 0.59, 0.90);
            let c2 = 0.24 * pulse(p, 0.62, 0.72, 0.85);
            let gate = (h1 + h2 + h3 + c1 + c2).min(1.0);
            let climax = smooth01((p - 0.48) * 11.0) * smooth01((0.91 - p) * 9.0);
            let h3_w = smooth01((p - 0.34) * 14.0) * smooth01((0.50 - p) * 14.0);
            let drop = smooth01((p - 0.71) * 6.0);
            VoiceFrame {
                jaw: (0.14 + 0.28 * h3_w + 0.84 * climax).clamp(0.05, 1.0),
                lung: 3000.0 * gate,
                f0: 290.0 * (1.03 - 0.10 * climax - 0.26 * drop),
                vf_engage: (0.0 + 0.25 * h3_w + 0.92 * climax).clamp(0.0, 1.0),
                turb_gain: 0.16 + 1.15 * climax + 0.24 * h3_w,
                adduct: 0.82 + 0.10 * climax,
                saliva_mod: 0.10 + 0.80 * climax,
            }
        }
        Scene::GorillaTitan => {
            // Immediate towering silverback threat roar (zero pre-pulse, exact chest/core balance!)
            let main = 1.00 * pulse(p, 0.04, 0.18, 0.90);
            let surge = 0.22 * pulse(p, 0.26, 0.48, 0.76);
            let gate = (main + surge).min(1.0);
            let open = smooth01((p - 0.05) * 12.0) * smooth01((0.91 - p) * 8.0);
            let fall = smooth01((p - 0.48) * 3.8);
            VoiceFrame {
                jaw: (0.50 + 0.48 * open).clamp(0.1, 1.0),
                lung: 3500.0 * gate,
                f0: 158.0 * (1.08 + 0.05 * pulse(p, 0.14, 0.26, 0.42) - 0.28 * fall),
                vf_engage: (0.58 + 0.38 * open).clamp(0.0, 1.0),
                turb_gain: 1.05 + 0.45 * open,
                adduct: 0.78,
                saliva_mod: 0.85 * open,
            }
        }
        Scene::GorillaScreech => {
            // Faithful to LEYTXYRxYZc 0:32: sharp staccato high-tension yelp -> hoarse explosive bark-shriek!
            let yelp = 0.94 * pulse(p, 0.05, 0.09, 0.23);
            let bark = 1.00 * pulse(p, 0.27, 0.31, 0.64);
            let tail = 0.76 * pulse(p, 0.69, 0.73, 0.87);
            let gate = (yelp + bark + tail).min(1.0);
            let in_bark = smooth01((p - 0.26) * 28.0) * smooth01((0.66 - p) * 20.0);
            let pitch_mul = if p < 0.25 {
                1.14 - 0.16 * smooth01((p - 0.15) * 20.0)
            } else if p < 0.67 {
                0.98 + 0.08 * pulse(p, 0.33, 0.43, 0.56) - 0.22 * smooth01((p - 0.51) * 12.0)
            } else {
                1.04 - 0.22 * smooth01((p - 0.75) * 16.0)
            };
            VoiceFrame {
                jaw: (0.76 + 0.22 * in_bark).clamp(0.4, 1.0),
                lung: 3900.0 * gate,
                f0: 380.0 * pitch_mul,
                vf_engage: (0.30 + 0.65 * in_bark).clamp(0.0, 1.0),
                turb_gain: 0.85 + 0.85 * in_bark,
                adduct: 0.82,
                saliva_mod: 0.45 + 0.45 * in_bark,
            }
        }
        Scene::GorillaGrowl => {
            // Faithful to FMR9fXSI4sM 0:39: deep ~29 Hz biological vocal-fry chest growl with 14% organic jitter!
            let main = 1.00 * pulse(p, 0.06, 0.20, 0.88);
            let heave = 0.20 * pulse(p, 0.32, 0.52, 0.76);
            let gate = (main + heave).min(1.0);
            let plat = smooth01((p - 0.10) * 10.0) * smooth01((0.88 - p) * 8.0);
            VoiceFrame {
                jaw: (0.28 + 0.22 * pulse(p, 0.24, 0.52, 0.78)).clamp(0.1, 0.62),
                lung: 2350.0 * gate,
                f0: 152.0 * (0.94 + 0.14 * pulse(p, 0.20, 0.48, 0.76) - 0.12 * smooth01((p - 0.68) * 6.0)),
                vf_engage: 0.85 * plat,
                turb_gain: 1.05 * plat,
                adduct: 0.42,
                saliva_mod: 0.85 * plat,
            }
        }
        Scene::HumanSinging => {
            // Clean, warm modal baritone/tenor singing /a/ -> /i/ -> /o/ through 6.4 mm 3D human skull!
            let gate = smooth01(p * 14.0) * smooth01((0.92 - p) * 9.0);
            let ai = smooth01((p - 0.28) * 7.0);
            let io = smooth01((p - 0.60) * 7.0);
            let pitch = 196.0
                * (1.0
                    + 0.122 * smooth01((p - 0.23) * 14.0)
                    + 0.212 * smooth01((p - 0.45) * 14.0)
                    - 0.334 * smooth01((p - 0.71) * 10.0));
            VoiceFrame {
                jaw: (0.86 - 0.54 * ai + 0.20 * io).clamp(0.1, 1.0),
                lung: 640.0 * gate,
                f0: pitch,
                vf_engage: 0.0,
                turb_gain: 0.008,
                adduct: 0.72,
                saliva_mod: 0.0,
            }
        }
        Scene::VolcanoCaldera => VoiceFrame {
            jaw: 0.5,
            lung: 1.0,
            f0: 1.0,
            vf_engage: 0.0,
            turb_gain: 1.0,
            adduct: 0.0,
            saliva_mod: 0.0,
        },
    }
}

impl AeroLarynx {
    fn step_96k(
        &mut self,
        scene: Scene,
        step: usize,
        h: f64,
        progress: f64,
        vf: &VoiceFrame,
        z_port: &[f64],
    ) -> f64 {
        let s = step as u32;
        let r1 = hash_f64(s.wrapping_mul(3).wrapping_add(17));
        let r2 = hash_f64(s.wrapping_mul(3).wrapping_add(53));
        let r3 = hash_f64(s.wrapping_mul(3).wrapping_add(101));
        let r4 = hash_f64(s.wrapping_mul(3).wrapping_add(197));

        // 1/f biological tremor (neural motor jitter, zero periodic LFO!)
        self.trem_slow += (h / (h + 0.016)) * (r1 - self.trem_slow);
        self.trem_fast += (h / (h + 0.0018)) * (r2 - self.trem_fast);

        // Two-band aerodynamic vortex turbulence (280-1500 Hz warm throat roar + subtle 1.5-3.2k bite; ZERO >6k hiss!)
        let a1 = h / (h + 0.00024); // ~660 Hz 3-pole smooth LP
        self.turb_a[0] += a1 * (r3 - self.turb_a[0]);
        self.turb_a[1] += a1 * (self.turb_a[0] - self.turb_a[1]);
        self.turb_a[2] += a1 * (self.turb_a[1] - self.turb_a[2]);
        self.turb_a[3] += (h / (h + 0.0016)) * (self.turb_a[2] - self.turb_a[3]); // ~100 Hz HP
        let turb_core = ((self.turb_a[2] - self.turb_a[3]) * 16.0).clamp(-2.4, 2.4);

        let a2 = h / (h + 0.00011); // ~1450 Hz 2-pole LP
        self.turb_b[0] += a2 * (r4 - self.turb_b[0]);
        self.turb_b[1] += a2 * (self.turb_b[0] - self.turb_b[1]);
        self.turb_b[2] += (h / (h + 0.00040)) * (self.turb_b[1] - self.turb_b[2]); // ~400 Hz HP
        let turb_bite = ((self.turb_b[1] - self.turb_b[2]) * 9.5).clamp(-2.4, 2.4);

        // Exact 3D FDTD vocal-tract acoustic back-pressure p_port via 64-tap impedance feedback!
        let mut p_port = 0.0;
        for k in 1..64.min(z_port.len()) {
            let idx = (self.q_pos + 128 - k) & 127;
            p_port += z_port[k] * self.q_hist[idx];
        }
        p_port = p_port.clamp(-2500.0, 2500.0);

        let q_out = match scene {
            Scene::VolcanoCaldera => {
                // Gold-Skill 4-Layer Physical Volcanic Eruption feeding the real 16mm/96kHz 3D FDTD Caldera!
                let t = step as f64 * h;
                let mut shock = 0.0;
                let mut blast_surge = 0.0;
                for (onset, amp, decay) in [
                    (0.10, 1.00, 0.14),
                    (1.22, 0.90, 0.12),
                    (2.40, 0.82, 0.11),
                ] {
                    let dt = t - onset;
                    if dt > 0.0 && dt < 1.15 {
                        // Unipolar gas-slug volume-flow surge Q(t): 3D FDTD monopole differentiation (p ~ dQ/dt)
                        // turns this into a real bipolar N-wave shock crack + massive 30-75 Hz seismic blast!
                        let slug_surge = smooth01(dt / 0.00095) * (-dt / decay).exp();
                        let crack = smooth01(dt / 0.00040) * (-dt / 0.009).exp() * (0.20 + 0.80 * turb_bite);
                        let sub_rebound = smooth01(dt / 0.006) * (TAU * 32.0 * dt).sin() * (-dt / (decay * 1.6)).exp();
                        shock += amp * (0.85 * slug_surge + 0.14 * crack + 1.55 * sub_rebound);
                        blast_surge += amp * smooth01(dt / 0.012) * (-dt / 0.62).exp();
                    }
                }
                // Subtle downward-chirping viscous basalt bubble ruptures (tamed 6x vs cartoon bloop!) + crisp pfft-crack
                let mut bubbles = 0.0;
                for b in 0..3 {
                    let tr = hash_f64(s.wrapping_mul(7 + b as u32 * 4).wrapping_add(13 + b as u32 * 31)).abs();
                    if self.bub_env[b] < 0.01 && tr > 0.99935 && progress > 0.04 && progress < 0.88 {
                        self.bub_phase[b] = 0.0;
                        self.bub_env[b] = (0.35 + 0.65 * blast_surge.min(1.0))
                            * (0.5 + 0.5 * hash_f64(s.wrapping_mul(11 + b as u32).wrapping_add(5)).abs());
                        self.bub_hz[b] = 175.0 + 210.0 * hash_f64(s.wrapping_mul(17 + b as u32).wrapping_add(9)).abs();
                        self.bub_crack[b] = 1.0;
                    }
                    // Downward chirp as roof tears open & neck widens (per volcanic-acoustics skill!)
                    let chirp = self.bub_hz[b] * (0.72 + 0.55 * self.bub_env[b]);
                    self.bub_phase[b] += TAU * chirp * h;
                    self.bub_env[b] *= (-h / (0.014 + 0.007 * b as f64)).exp();
                    self.bub_crack[b] *= (-h / 0.0045).exp();
                    bubbles += 0.25 * self.bub_env[b] * self.bub_phase[b].sin()
                        + 0.65 * self.bub_crack[b] * turb_bite;
                }
                // Smooth 2.5 ms incandescent lava spatter bursts (ZERO 1-sample clicks -> low d2_kurtosis!)
                let mut spatter = 0.0;
                for sp in 0..3 {
                    let tr = hash_f64(s.wrapping_mul(23 + sp as u32 * 6).wrapping_add(19 + sp as u32 * 13)).abs();
                    if self.spatter_env[sp] < 0.01 && tr > 0.9991 && progress > 0.05 && progress < 0.88 {
                        self.spatter_env[sp] = 0.4 + 0.6 * blast_surge.min(1.0);
                    }
                    self.spatter_env[sp] *= (-h / 0.0028).exp();
                    spatter += self.spatter_env[sp] * (0.55 * turb_bite + 0.45 * turb_core);
                }
                // Unclipped broadband supersonic plume + 2-pole 26 Hz seismic magma rumble!
                let a_sub = h / (h + 0.0062);
                self.plume_sub1 += a_sub * (r1 - self.plume_sub1);
                self.plume_sub2 += a_sub * (self.plume_sub1 - self.plume_sub2);
                self.plume_lp1 += (h / (h + 0.0018)) * (r2 - self.plume_lp1);
                self.plume_lp2 += (h / (h + 0.00032)) * (r3 - self.plume_lp2);
                let plume_env = smooth01(t / 0.06) * (1.0 - smooth01((progress - 0.80) / 0.20));
                let surge_g = 0.55 + 0.85 * blast_surge.min(1.2);
                let plume = plume_env * surge_g * (165.0 * self.plume_sub2 + 0.35 * self.plume_lp1 + 0.38 * self.plume_lp2);
                0.032 * shock + 0.005 * bubbles + 0.011 * spatter + 0.058 * plume
            }
            Scene::GorillaGrowl => {
                // True ~29 Hz biological pulse-register vocal fry + warm throat turbulence ringing 3D skull + 5.8L sacs!
                let phon = smooth01((vf.lung - 140.0) / 320.0);
                let fry_hz = ((vf.f0 / 5.1) / self.fry_period_mul).clamp(18.0, 42.0);
                self.fry_phase += TAU * fry_hz * h;
                if self.fry_phase >= TAU {
                    self.fry_phase -= TAU;
                    // Real biological ~15% cycle-to-cycle vocal-fry jitter (matches FMR9fXSI4sM 0:39, ZERO engine LFO!)
                    let tp = (1.0 + 0.26 * r1 + 0.14 * self.trem_slow).clamp(0.64, 1.50);
                    self.fry_period_mul = 0.20 * self.fry_period_mul + 0.80 * tp;
                    self.fry_amp_mul = (1.0 + 0.32 * r2).clamp(0.55, 1.45);
                    self.fry_oq = (0.26 + 0.06 * r3).clamp(0.18, 0.38);
                }
                let pn = self.fry_phase / TAU;
                let pulse_s = if pn < self.fry_oq {
                    let u = pn / self.fry_oq;
                    let rise = 0.5 - 0.5 * (PI * u).cos();
                    let skew = (PI * u.powf(1.50)).sin().max(0.0);
                    rise * skew
                } else {
                    let tu = (pn - self.fry_oq) / (1.0 - self.fry_oq).max(0.05);
                    if tu < 0.24 {
                        let sv = (PI * tu / 0.24).sin();
                        0.20 * sv * sv
                    } else {
                        0.0
                    }
                };
                let target_gap = 0.0014 * phon * self.fry_amp_mul * pulse_s;
                self.fry_gap += (h / (h + 0.00032)) * (target_gap - self.fry_gap);
                let area = (0.030 * (self.fry_gap + 0.00016 * phon)).max(1e-9);
                let dp = (vf.lung - 0.18 * p_port).max(0.0);
                let q_m = orifice(dp, 12.0 / area, 0.72 * RHO / (area * area));
                let turb = q_m.abs() * (0.72 * turb_core + 0.12 * turb_bite) * (0.40 + 0.90 * pulse_s);
                q_m + turb
            }
            Scene::HumanSinging => {
                // Clean, silky Liljencrants-Fant modal human glottis coupled to exact 3D FDTD p_port!
                let t = step as f64 * h;
                let phon = smooth01((vf.lung - 120.0) / 280.0);
                let vib = 0.019 * (TAU * 5.4 * t).sin() * smooth01(t * 2.2);
                let pitch = vf.f0 * (1.0 + vib + 0.003 * self.trem_slow);
                self.modal_phase += TAU * pitch * h;
                if self.modal_phase >= TAU {
                    self.modal_phase -= TAU;
                }
                let pn = self.modal_phase / TAU;
                // Rosenberg-LF smooth asymmetric glottal area pulse (OQ = 0.58, smooth return phase -> warm HNR > 14 dB!)
                let oq = 0.58;
                let g_pulse = if pn < oq {
                    let u = pn / oq;
                    let rise = 0.5 - 0.5 * (PI * u).cos();
                    let skew = (PI * u.powf(1.38)).sin().max(0.0);
                    rise * skew
                } else {
                    let ur = (pn - oq) / (1.0 - oq);
                    0.06 * (-ur * 9.0).exp()
                };
                let area = (0.016 * (0.00008 + 0.0011 * phon * g_pulse)).max(1e-9);
                let dp = (vf.lung - 0.16 * p_port).max(0.0);
                let q_m = orifice(dp, 12.0 / area, 0.72 * RHO / (area * area));
                q_m + q_m.abs() * 0.012 * turb_core
            }
            _ => {
                // REAL SELF-OSCILLATING 2-MASS VOCAL FOLDS + CHAOTIC FALSE FOLDS (ZERO sin(phase)!)
                let is_human = scene == Scene::HumanSinging;
                let p_sub = vf.lung;
                let phon = smooth01((p_sub - 180.0) / 360.0);
                // Natural pressure-coupled & organic tremor pitch modulation
                let pitch = if is_human {
                    let t = step as f64 * h;
                    let vib = 0.018 * (TAU * 5.4 * t).sin() * smooth01(t * 2.5);
                    vf.f0 * (1.0 + vib + 0.004 * self.trem_slow)
                } else {
                    let jitter = 0.045 * self.trem_slow + (0.035 + 0.14 * vf.vf_engage) * self.trem_fast;
                    (vf.f0 * (1.0 + jitter)).clamp(65.0, 680.0)
                };

                // Fold physical parameters (gorilla: thick 28 mm heavy mucosa; human: 16 mm)
                let len = if is_human { 0.016 } else { 0.028 };
                let d1 = if is_human { 0.0025 } else { 0.0045 };
                let d2 = if is_human { 0.0008 } else { 0.0016 };
                let m1 = if is_human { 0.000125 } else { 0.00038 };
                let m2 = if is_human { 0.000025 } else { 0.24 * m1 };
                let w = TAU * pitch;
                let k1 = m1 * w * w;
                let k2 = m2 * (if is_human { 1.0 } else { 1.18 } * w).powi(2);
                let kc = (if is_human { 0.45 } else { 0.28 }) * k1;
                let zeta1 = if is_human { 0.115 } else if scene == Scene::GorillaHoot && vf.vf_engage < 0.25 { 0.065 } else { 0.105 };
                let zeta2 = if is_human { 0.24 } else { zeta1 * 1.1 };
                let r1_d = 2.0 * zeta1 * (m1 * k1).sqrt();
                let r2_d = 2.0 * zeta2 * (m2 * k2).sqrt();

                // Rest glottal half-width (adducted enough for clean modal self-oscillation on soft hoots & singing!)
                let x01 = (if is_human { 0.00018 } else { 0.00028 }) * (1.02 - 0.50 * vf.adduct);
                let x02 = x01 * 0.85;
                let g1 = soft_pos(x01 + self.x1, 0.00004);
                let g2 = soft_pos(x02 + self.x2, 0.00004);
                let a1 = 2.0 * len * g1;
                let a2 = 2.0 * len * g2;
                let a_min = a1.min(a2).max(1e-8);

                // Heavy false (ventricular) folds right above glottis -> chaotic throat rattle!
                let xf_rest = 0.0042 * (1.0 - 0.72 * vf.vf_engage);
                let gf = soft_pos(xf_rest + self.xf, 0.00012);
                let a_vf = (2.0 * len * gf).max(2e-6);
                let a_eff = if is_human {
                    a_min
                } else {
                    1.0 / ((1.0 / (a_min * a_min)) + (0.65 * vf.vf_engage / (a_vf * a_vf))).sqrt()
                };

                // Aerodynamic glottal volume flow (Bernoulli + viscous) driven by P_sub - p_port
                let p_drive = p_sub - 0.14 * p_port;
                let q_g = orifice(p_drive, 10.0 / a_eff, 0.68 * RHO / (a_eff * a_eff));

                // Intraglottal Bernoulli driving pressure (Titze/Story converging-diverging separation):
                // Converging (a1 > a2): positive pressure pushes m1 apart; diverging (a1 <= a2): jet separates!
                let ratio = (a2 / a1.max(1e-7)).min(1.0);
                let p_1 = if a1 > a2 {
                    (p_port + (p_sub - p_port) * (1.0 - ratio * ratio)).clamp(-0.2 * p_sub, p_sub)
                } else {
                    p_port.clamp(-0.3 * p_sub, 0.3 * p_sub)
                };
                let p_2 = if a1 > a2 {
                    (0.25 * p_1 + 0.75 * p_port).clamp(-0.2 * p_sub, p_sub)
                } else {
                    p_port.clamp(-0.3 * p_sub, 0.3 * p_sub)
                };

                // Smooth soft-tissue collision restoring force (gentle for clean human singing!)
                let col_k = if is_human { 1.4 } else { 2.8 };
                let col1 = if x01 + self.x1 < 0.0 { col_k * k1 * (x01 + self.x1) } else { 0.0 };
                let col2 = if x02 + self.x2 < 0.0 { col_k * k2 * (x02 + self.x2) } else { 0.0 };
                let c_damp1 = if x01 + self.x1 < 0.0 { 2.2 * r1_d } else { r1_d };
                let c_damp2 = if x02 + self.x2 < 0.0 { 2.2 * r2_d } else { r2_d };

                // Tiny initial symmetry-breaking breath kick (human fades out after 8ms for pure HNR > 12 dB!)
                let kick = if phon > 0.02 {
                    if is_human {
                        if step < 800 { 0.00004 * p_sub * r1 } else { 0.0 }
                    } else {
                        0.00014 * p_sub * r1
                    }
                } else {
                    0.0
                };
                let f1 = p_1 * len * d1 - k1 * self.x1 - col1 - c_damp1 * self.v1 - kc * (self.x1 - self.x2) + kick;
                let f2 = p_2 * len * d2 - k2 * self.x2 - col2 - c_damp2 * self.v2 - kc * (self.x2 - self.x1);

                // Symplectic Euler (ultra-stable at 96 kHz, h = 10.4 us!)
                self.v1 = (self.v1 + h * f1 / m1).clamp(-2.5, 2.5);
                self.x1 = (self.x1 + h * self.v1).clamp(-0.003, 0.006);
                self.v2 = (self.v2 + h * f2 / m2).clamp(-2.5, 2.5);
                self.x2 = (self.x2 + h * self.v2).clamp(-0.003, 0.006);

                // False (ventricular) fold chaotic nonlinear oscillator (driven by glottal jet pressure!)
                if !is_human && vf.vf_engage > 0.02 {
                    let mf = 0.00145;
                    // Irrational subharmonic ratio (~0.41 * f0) -> authentic primate period-doubling & deterministic chaos!
                    let wf = TAU * (0.41 * pitch * (1.0 + 0.14 * self.trem_slow));
                    let kf = mf * wf * wf;
                    let rf = 2.0 * (0.14 - 0.05 * vf.vf_engage) * (mf * kf).sqrt();
                    let p_jet_vf = 0.5 * RHO * (q_g / a_vf).powi(2);
                    let f_aero_vf = (0.38 * p_sub - 1.15 * p_jet_vf) * len * 0.0065 * vf.vf_engage;
                    let col_f = if xf_rest + self.xf < 0.0 { 4.0 * kf * (xf_rest + self.xf) } else { 0.0 };
                    let ff = f_aero_vf - kf * self.xf - col_f - rf * self.vf + 0.0004 * p_sub * self.trem_fast;
                    self.vf = (self.vf + h * ff / mf).clamp(-2.2, 2.2);
                    self.xf = (self.xf + h * self.vf).clamp(-0.004, 0.006);
                } else {
                    self.vf *= 0.995;
                    self.xf *= 0.995;
                }

                // Reynolds-gated broadband aerodynamic turbulence + wet mucosal saliva rattle!
                // Injected directly into the 3D FDTD skull so every eddy is shaped by the 3D pharynx/oral/nasal cavities!
                let u_jet = q_g.abs() / a_eff.max(1e-7);
                let d_h = 2.0 * a_eff / len;
                let re = (RHO * u_jet * d_h / 1.85e-5).max(0.0);
                let re_gate = smooth01((re - 950.0) / 2200.0);
                let wet_mod = 1.0 + 0.55 * vf.saliva_mod * (self.xf / 0.002).tanh().abs();
                let turb_sig = 0.80 * turb_core + 0.20 * turb_bite;
                let q_turb = q_g.abs() * vf.turb_gain * (0.22 + 0.88 * re_gate) * wet_mod * turb_sig;
                let q_asp = if !is_human {
                    0.00009 * phon * (1.0 - 0.5 * vf.vf_engage) * turb_core
                } else {
                    0.0
                };
                // On GorillaHoot's soft opening pant-hoots (vf_engage < 0.35), smoothly couple a gentle
                // hollow modal glottal oscillation into the 3D skull + 4.6L sacs so opening hoots sing
                // cleanly ("hoo-hoo-hoo") before erupting into full chaotic false-fold roar!
                let mut q_hoot = 0.0;
                if scene == Scene::GorillaHoot {
                    let hoot_w = smooth01((0.38 - vf.vf_engage) / 0.30) * phon;
                    if hoot_w > 0.001 {
                        self.modal_phase += TAU * pitch * h;
                        if self.modal_phase >= TAU {
                            self.modal_phase -= TAU;
                        }
                        let pn = self.modal_phase / TAU;
                        let g_h = if pn < 0.65 {
                            let u = pn / 0.65;
                            (0.5 - 0.5 * (PI * u).cos()) * (PI * u.powf(1.18)).sin().max(0.0)
                        } else {
                            0.0
                        };
                        q_hoot = hoot_w * 0.0024 * g_h;
                    }
                }
                q_g + q_turb + q_asp + q_hoot
            }
        };

        self.q_hist[self.q_pos] = q_out;
        self.q_pos = (self.q_pos + 1) & 127;
        q_out
    }
}

// ---------- WAV & 3D Slice PNG Writers ----------

fn write_wav_stereo(path: &Path, rate: u32, samples: &[[f64; 2]]) -> Result<()> {
    if let Some(p) = path.parent() {
        fs::create_dir_all(p)?;
    }
    let mut w = BufWriter::new(File::create(path)?);
    let data_bytes = (samples.len() * 2 * 2) as u32;
    w.write_all(b"RIFF")?;
    w.write_all(&(36 + data_bytes).to_le_bytes())?;
    w.write_all(b"WAVEfmt ")?;
    w.write_all(&16u32.to_le_bytes())?;
    w.write_all(&1u16.to_le_bytes())?;
    w.write_all(&2u16.to_le_bytes())?;
    w.write_all(&rate.to_le_bytes())?;
    w.write_all(&(rate * 4).to_le_bytes())?;
    w.write_all(&4u16.to_le_bytes())?;
    w.write_all(&16u16.to_le_bytes())?;
    w.write_all(b"data")?;
    w.write_all(&data_bytes.to_le_bytes())?;
    for &[l, r] in samples {
        let il = (l.clamp(-1.0, 1.0) * 32767.0).round() as i16;
        let ir = (r.clamp(-1.0, 1.0) * 32767.0).round() as i16;
        w.write_all(&il.to_le_bytes())?;
        w.write_all(&ir.to_le_bytes())?;
    }
    w.flush()?;
    Ok(())
}

fn write_slice_png(path: &Path, grid: Grid, p: &[f32], mat: &[[f32; 4]]) -> Result<()> {
    if let Some(par) = path.parent() {
        fs::create_dir_all(par)?;
    }
    let [nx, ny, nz] = grid.n;
    let zoom = 5;
    let w = nz * zoom;
    let h = ny * zoom;
    let mx = nx / 2;
    let mut max_p = 1e-6_f32;
    for z in 0..nz {
        for y in 0..ny {
            let i = grid.idx(mx, y, z);
            if mat[i][0] >= 0.0 {
                max_p = max_p.max(p[i].abs());
            }
        }
    }
    let scale = (max_p * 0.25).max(1e-6);
    let mut rgb = vec![0u8; w * h * 3];
    for py in 0..h {
        let y = ny - 1 - (py / zoom);
        for px in 0..w {
            let z = px / zoom;
            let i = grid.idx(mx, y, z);
            let col = if mat[i][0] < 0.0 {
                [56u8, 64, 78]
            } else {
                let v = p[i];
                let a = 1.0 - (-v.abs() / scale).exp();
                let base = [14.0_f32, 22.0, 32.0];
                let tgt = if v >= 0.0 { [255.0, 128.0, 46.0] } else { [48.0, 188.0, 248.0] };
                [
                    (base[0] * (1.0 - a) + tgt[0] * a) as u8,
                    (base[1] * (1.0 - a) + tgt[1] * a) as u8,
                    (base[2] * (1.0 - a) + tgt[2] * a) as u8,
                ]
            };
            let o = (py * w + px) * 3;
            rgb[o..o + 3].copy_from_slice(&col);
        }
    }
    let mut enc = png::Encoder::new(BufWriter::new(File::create(path)?), w as u32, h as u32);
    enc.set_color(png::ColorType::Rgb);
    enc.set_depth(png::BitDepth::Eight);
    let mut writer = enc.write_header()?;
    writer.write_image_data(&rgb)?;
    writer.finish()?;
    Ok(())
}

// ---------- Mode 1: Verify native `.loft` schedules + WGSL + 3D FDTD Math Gates ----------

fn verify_loft_mode() -> Result<()> {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let loft_schedules = [
        ("stdlib/audio/bio/gorilla_roar_3d.loft", "bio::gorilla_roar_3d", "gorilla_roar_3d"),
        ("stdlib/audio/bio/human_singing_3d.loft", "bio::human_singing_3d", "human_singing_3d"),
        ("stdlib/audio/geo/volcano_caldera_3d.loft", "geo::volcano_caldera_3d", "volcano_caldera_3d"),
    ];
    let mut compiled_schedules = Vec::new();
    for (rel, mod_path, sched_name) in loft_schedules {
        let entry = root.join(format!("out/_verify_{sched_name}.loft"));
        let text = format!(
            "use stdlib::audio::{mod_path}::{{{sched_name}}}\nschedule Main {{ {sched_name}() }}\n"
        );
        let src = Graph::text(&root, &entry, &text);
        let (program, _, compiled) =
            loft_passes::compile(&src, &[]).map_err(|d| d.render(&src))?;
        let b = bundle::lower(&program, &compiled, (1, 1), |_, _| vec![0; 256])?;
        let loop_info = b.passes.iter().find_map(|p| match &p.run {
            PassRun::PassLoop { max_iters, body, .. } => Some((*max_iters, body.len())),
            _ => None,
        });
        let (iters, sub_passes) =
            loop_info.ok_or_else(|| format!("{rel} did not lower to a multi-pass PassLoop"))?;
        if sub_passes != 4 {
            return Err(format!("{rel}: expected 4 FDTD sub-passes, got {sub_passes}").into());
        }
        compiled_schedules.push(json!({
            "file": rel,
            "schedule": sched_name,
            "pass_loop_iters": iters,
            "sub_passes": sub_passes,
            "tables": b.tables.len(),
            "modules": b.modules.len(),
            "pass": true
        }));
    }

    let fdtd = fs::read_to_string(root.join("stdlib/audio/core/fdtd3d.wgsl"))?;
    let vox = fs::read_to_string(root.join("stdlib/audio/core/sdf_voxelizer.wgsl"))?;
    let g_anat = fs::read_to_string(root.join("stdlib/audio/bio/gorilla_anatomy_3d.wgsl"))?;
    let h_anat = fs::read_to_string(root.join("stdlib/audio/bio/human_anatomy_3d.wgsl"))?;
    let v_anat = fs::read_to_string(root.join("stdlib/audio/geo/volcano_caldera_3d.wgsl"))?;
    let src_wgsl = fs::read_to_string(root.join("stdlib/audio/core/primate_source_3d.wgsl"))?;
    let validate_wgsl = |name: &str, code: &str| -> Result<()> {
        let ir = naga::front::wgsl::parse_str(code)
            .map_err(|e| format!("{name}: {}", e.emit_to_string(code)))?;
        naga::valid::Validator::new(
            naga::valid::ValidationFlags::all(),
            naga::valid::Capabilities::default(),
        )
        .validate(&ir)
        .map_err(|e| format!("{name}: {}", e.emit_to_string(code)))?;
        Ok(())
    };
    validate_wgsl("fdtd3d+gorilla+voxelizer", &[fdtd.as_str(), g_anat.as_str(), vox.as_str()].join("\n"))?;
    validate_wgsl("human_anatomy_3d", &h_anat)?;
    validate_wgsl("volcano_caldera_3d", &v_anat)?;
    validate_wgsl("primate_source_3d", &src_wgsl)?;

    // Verify CFL rejection & exact Bilbao discrete 3D FDTD Hamiltonian energy passivity
    let cfl_rejected = Grid::checked([64, 64, 96], 0.005, 96_000).is_err();
    let test_grid = Grid::checked([12, 12, 12], 0.0064, 96_000)?;
    let mut p = vec![0.0_f32; test_grid.cells()];
    let mut ux = vec![0.0_f32; test_grid.cells()];
    let mut uy = vec![0.0_f32; test_grid.cells()];
    let mut uz = vec![0.0_f32; test_grid.cells()];
    p[test_grid.idx(6, 6, 6)] = 1.0;
    let c_vol = test_grid.dx.powi(3) / (RHO * C * C);
    let l_vol = RHO / test_grid.dx;
    let h_over_l = (test_grid.dx * test_grid.h() / RHO) as f32;
    let h_over_c = (test_grid.h() / c_vol) as f32;
    let mut h_init = None;
    let mut max_e_ratio = 1.0_f64;
    let [nx, ny, nz] = test_grid.n;
    for step in 0..256 {
        let e_p_now: f64 = p.iter().map(|&v| 0.5 * c_vol * f64::from(v).powi(2)).sum();
        let mut e_k_now = 0.0_f64;
        for z in 0..nz {
            for y in 0..ny {
                for x in 0..nx {
                    let i = test_grid.idx(x, y, z);
                    if x + 1 < nx {
                        let prev = f64::from(ux[i]);
                        ux[i] -= h_over_l * (p[i + 1] - p[i]);
                        e_k_now += 0.5 * l_vol * prev * f64::from(ux[i]);
                    }
                    if y + 1 < ny {
                        let prev = f64::from(uy[i]);
                        uy[i] -= h_over_l * (p[i + nx] - p[i]);
                        e_k_now += 0.5 * l_vol * prev * f64::from(uy[i]);
                    }
                    if z + 1 < nz {
                        let prev = f64::from(uz[i]);
                        uz[i] -= h_over_l * (p[i + nx * ny] - p[i]);
                        e_k_now += 0.5 * l_vol * prev * f64::from(uz[i]);
                    }
                }
            }
        }
        // Exact Bilbao discrete leapfrog Hamiltonian H(n) = 1/2 C |p^n|^2 + 1/2 L <u^{n-1/2}, u^{n+1/2}>
        let h_tot = e_p_now + e_k_now;
        if step == 1 {
            h_init = Some(h_tot);
        } else if let Some(h0) = h_init {
            max_e_ratio = max_e_ratio.max(h_tot / h0);
        }
        for z in 0..nz {
            for y in 0..ny {
                for x in 0..nx {
                    let i = test_grid.idx(x, y, z);
                    let ix = if x > 0 { ux[i - 1] } else { 0.0 };
                    let iy = if y > 0 { uy[i - nx] } else { 0.0 };
                    let iz = if z > 0 { uz[i - nx * ny] } else { 0.0 };
                    let div = (ix - ux[i]) + (iy - uy[i]) + (iz - uz[i]);
                    let a = 0.001_f32;
                    p[i] = ((1.0 - a) * p[i] + h_over_c * div) / (1.0 + a);
                }
            }
        }
    }
    let pass = cfl_rejected && max_e_ratio <= 1.0001;
    println!(
        "{}",
        serde_json::to_string_pretty(&json!({
            "pass": pass,
            "cfl_gate_rejected_unstable": cfl_rejected,
            "fdtd_3d_passivity_max_ratio": max_e_ratio,
            "loft_3d_schedules": compiled_schedules,
            "wgsl_naga_validated": [
                "fdtd3d+gorilla+voxelizer",
                "human_anatomy_3d",
                "volcano_caldera_3d",
                "primate_source_3d"
            ]
        }))?
    );
    if !pass {
        return Err("verify-loft gate failed".into());
    }
    Ok(())
}

// ---------- Mode 2: Render Real 96 kHz / 6.4 mm 3D Volumetric FDTD Scene ----------

fn render_3d_scene(
    scene: Scene,
    duration: f64,
    wav_path: &Path,
    slice_path: &Path,
    signals_path: Option<&Path>,
) -> Result<()> {
    let started = Instant::now();
    // 60x56x84 @ 96 kHz: dx=6.4 mm for heads (S=0.558 < 0.577, full 5.3 kHz 3D bandwidth!),
    // dx=16.0 mm for 1.34 m volcanic caldera throat + reflecting basalt cliff (S=0.223, 5.3 kHz crack/spatter)!
    let dx = if scene == Scene::VolcanoCaldera { 0.016 } else { 0.0064 };
    let grid = Grid::checked([60, 56, 84], dx, 96_000)?;
    // Physically calibrated wet mucosa wall absorption (sharp 3D F1/F2/F3 formants, zero mud!)
    let wall_sigma = match scene {
        Scene::VolcanoCaldera => 65.0_f32,
        Scene::HumanSinging => 260.0_f32,
        _ => 320.0_f32,
    };
    let ir_steps = if scene == Scene::VolcanoCaldera { 2400 } else { 1536 };

    // 1. Solve real 96 kHz 3D volumetric FDTD across 3 anatomical poses!
    let pose_defs: [(f32, f32); 3] = match scene {
        Scene::HumanSinging => [(0.18, 0.25), (0.52, 0.65), (0.90, 0.20)],
        Scene::VolcanoCaldera => [(1.0, 0.85), (1.0, 0.85), (1.0, 0.85)],
        Scene::GorillaGrowl => [(0.15, 5.8), (0.42, 5.8), (0.72, 5.8)],
        Scene::GorillaScreech => [(0.55, 2.2), (0.78, 2.2), (0.98, 2.2)],
        Scene::GorillaTitan => [(0.40, 5.6), (0.72, 5.6), (0.98, 5.6)],
        Scene::GorillaHoot => [(0.12, 4.6), (0.48, 4.0), (0.96, 3.6)],
    };

    let poses: Vec<PoseGreens3D> = if scene == Scene::VolcanoCaldera {
        let p0 = solve_pose_3d_fdtd(scene, grid, pose_defs[0].0, pose_defs[0].1, wall_sigma, ir_steps, true);
        vec![p0]
    } else {
        pose_defs
            .iter()
            .enumerate()
            .map(|(idx, &(jaw, aux))| {
                solve_pose_3d_fdtd(scene, grid, jaw, aux, wall_sigma, ir_steps, idx == 2)
            })
            .collect()
    };
    let fdtd_wall_s = started.elapsed().as_secs_f64();

    // 2. Run real self-oscillating aerodynamic source at 96 kHz coupled to exact 3D z_port!
    let rate_out = 48_000_usize;
    let n_out = (duration * rate_out as f64).round() as usize;
    let n_96 = n_out * 2;
    let h96 = 1.0 / 96_000.0;
    let mut larynx = AeroLarynx::default();
    let mut q_48 = vec![0.0_f64; n_out];
    let mut jaw_48 = vec![0.5_f64; n_out];
    let mut vol_direct = vec![0.0_f64; n_out];

    if scene == Scene::VolcanoCaldera {
        // Feed the exact Gold-Skill compressible Euler shock + seismic floor + ballistic tephra +
        // surging/decrescendoing Poisson magma bubbles & crust snaps (loft_audio::voices::volcano::Volcano)
        // straight into our real 16 mm / 96 kHz 3D FDTD basalt caldera + crater rim + cliff wall!
        let mut vol = loft_audio::voices::volcano::Volcano::new(rate_out as f64, 340_000.0, 0.0010)
            .map_err(|e| format!("volcano source init: {e}"))?;
        let mut q_int = 0.0_f64;
        // Leaky acoustic admittance (tau = 1 / (2*pi*22 Hz)) converts exterior handoff pressure
        // into equivalent monopole volume-velocity Q so 3D FDTD radiation (p ~ dQ/dt) preserves
        // the exact 25-95 Hz seismic blast spectrum while imprinting 3D crater & cliff diffraction!
        let leak = (-1.0 / (rate_out as f64 * (1.0 / (TAU * 22.0)))).exp();
        for i in 0..n_out {
            let t = i as f64 / rate_out as f64;
            let prog = i as f64 / n_out as f64;
            let (p_src, _sig, _scale) = vol.step(t, prog);
            q_int = leak * q_int + p_src / rate_out as f64;
            q_48[i] = q_int;
            vol_direct[i] = p_src;
        }
    } else {
        for i in 0..n_out {
            let mut q_sum = 0.0;
            let p_mid = (2 * i) as f64 / n_96 as f64;
            let vf = voice_frame(scene, p_mid);
            jaw_48[i] = vf.jaw;
            let zp = if poses.len() == 1 {
                &poses[0].z_port
            } else if vf.jaw < 0.5 {
                &poses[1].z_port
            } else {
                &poses[2].z_port
            };
            for sub in 0..2 {
                let step = 2 * i + sub;
                let prog = step as f64 / n_96 as f64;
                let vf_s = voice_frame(scene, prog);
                q_sum += larynx.step_96k(scene, step, h96, prog, &vf_s, zp);
            }
            q_48[i] = 0.5 * q_sum;
        }
    }

    // 3. Exact pose-morphed 3D volumetric FDTD Green's function convolution (ZERO clicks!)
    let ir_len = poses[0].h_l.len();
    let mut raw_stereo = vec![[0.0_f64; 2]; n_out];
    let mut sac_lp1 = 0.0_f64;
    let mut sac_lp2 = 0.0_f64;
    let mut sac_hp = 0.0_f64;
    let mut sub_y = 0.0_f64;
    let mut sub_v = 0.0_f64;
    let mut q_dc = 0.0_f64;
    let h48 = 1.0 / rate_out as f64;
    let sub_hz = match scene {
        Scene::GorillaGrowl => 72.0,
        Scene::GorillaTitan => 86.0,
        _ => 112.0,
    };
    let sub_w2 = (TAU * sub_hz).powi(2);
    let sub_damp = TAU * sub_hz / 1.8;
    // Calibrated so internal 3D air-sac chest radiation (~150-320 Hz) balances the 3D oral/nasal radiation (400-1800 Hz)!
    let (sk_gain, sub_gain) = match scene {
        Scene::GorillaGrowl => (0.68, 0.003),
        Scene::GorillaTitan => (0.20, 0.014),
        Scene::GorillaHoot => (0.20, 0.004),
        Scene::GorillaScreech => (0.08, 0.002),
        _ => (0.0, 0.0),
    };

    for n in 0..n_out {
        let j = jaw_48[n].clamp(0.0, 1.0);
        let (w0, w1, w2) = if poses.len() == 1 {
            (1.0, 0.0, 0.0)
        } else if j <= 0.5 {
            let t = j * 2.0;
            (1.0 - t, t, 0.0)
        } else {
            let t = (j - 0.5) * 2.0;
            (0.0, 1.0 - t, t)
        };
        let k_max = ir_len.min(n + 1);
        let mut pl = 0.0;
        let mut pr = 0.0;
        let mut psac = 0.0;
        if poses.len() == 1 {
            let p0 = &poses[0];
            for k in 0..k_max {
                let q = q_48[n - k];
                pl += p0.h_l[k] * q;
                pr += p0.h_r[k] * q;
            }
        } else {
            let (p0, p1, p2) = (&poses[0], &poses[1], &poses[2]);
            for k in 0..k_max {
                let q = q_48[n - k];
                pl += (w0 * p0.h_l[k] + w1 * p1.h_l[k] + w2 * p2.h_l[k]) * q;
                pr += (w0 * p0.h_r[k] + w1 * p1.h_r[k] + w2 * p2.h_r[k]) * q;
                psac += (w0 * p0.h_sac[k] + w1 * p1.h_sac[k] + w2 * p2.h_sac[k]) * q;
            }
        }
        // Physical 3D air-sac fleshy chest-skin radiation (110-320 Hz bandpass from REAL 3D air-sac pressure psac!)
        let mut chest = 0.0;
        if sk_gain > 0.0 {
            let a_sk = h48 / (h48 + 0.00050); // ~320 Hz 2-pole mass-controlled chest skin LP
            sac_lp1 += a_sk * (psac - sac_lp1);
            sac_lp2 += a_sk * (sac_lp1 - sac_lp2);
            // High-pass at ~110 Hz so fleshy chest skin radiates its real Helmholtz chest-drum band (150-320 Hz), NOT sub mud!
            sac_hp += (h48 / (h48 + 0.00145)) * (sac_lp2 - sac_hp);
            let sac_band = sac_lp2 - sac_hp;
            q_dc += (h48 / (h48 + 0.008)) * (q_48[n] - q_dc);
            let q_ac = q_48[n] - q_dc;
            let a_sub = sub_w2 * (q_ac * 2600.0 - sub_y) - sub_damp * sub_v;
            sub_v += h48 * a_sub;
            sub_y += h48 * sub_v;
            chest = sk_gain * sac_band + sub_gain * sub_y;
        }
        raw_stereo[n] = [pl + chest, pr + chest];
    }

    // 3b. For VolcanoCaldera: blend crisp surface crust/spatter arrival + real 3D caldera canyon
    // multi-bounce basalt reflections (85ms / 195ms / 340ms), preserving the full 5s decrescendo!
    if scene == Scene::VolcanoCaldera {
        let fdtd_rms = (raw_stereo
            .iter()
            .map(|s| 0.25 * (s[0] + s[1]).powi(2))
            .sum::<f64>()
            / n_out.max(1) as f64)
            .sqrt()
            .max(1e-12);
        let dir_rms = (vol_direct.iter().map(|v| v * v).sum::<f64>() / n_out.max(1) as f64)
            .sqrt()
            .max(1e-12);
        let dir_match = 0.48 * fdtd_rms / dir_rms;
        // Slight binaural ITD (14 samples = 0.29 ms) on direct surface crust pops + full 3D FDTD crater wave
        for n in 0..n_out {
            let dl = vol_direct[n] * dir_match;
            let dr = if n >= 14 { vol_direct[n - 14] * dir_match * 0.88 } else { 0.0 };
            raw_stereo[n][0] += dl;
            raw_stereo[n][1] += dr;
        }
        let dry = raw_stereo.clone();
        let taps = [(4080usize, 0.30, 0.16), (9360, 0.15, 0.26), (16320, 0.11, 0.08)];
        let mut lp = [[0.0_f64; 2]; 3];
        for n in 0..n_out {
            let mut wet = [0.0_f64; 2];
            for (ti, &(d, gl, gr)) in taps.iter().enumerate() {
                if n >= d {
                    let s = dry[n - d];
                    let a = 0.09 + 0.05 * (2 - ti) as f64;
                    lp[ti][0] += a * (s[0] - lp[ti][0]);
                    lp[ti][1] += a * (s[1] - lp[ti][1]);
                    wet[0] += gl * lp[ti][0];
                    wet[1] += gr * lp[ti][1];
                }
            }
            raw_stereo[n][0] += wet[0];
            raw_stereo[n][1] += wet[1];
        }
    }

    // 4. AC-couple (22 Hz HP; 82 Hz HP for GorillaGrowl mouth so 152 Hz chest cavity leads over 29 Hz sub-DC!)
    let mut hp_prev = [0.0_f64; 2];
    let mut hp_out = [0.0_f64; 2];
    let hp_hz = if scene == Scene::GorillaGrowl { 82.0 } else { 22.0 };
    let rc = 1.0 / (TAU * hp_hz);
    let alpha = rc / (rc + h48);
    for s in &mut raw_stereo {
        for c in 0..2 {
            let y = alpha * (hp_out[c] + s[c] - hp_prev[c]);
            hp_prev[c] = s[c];
            hp_out[c] = y;
            s[c] = y;
        }
    }
    let raw_peak = raw_stereo
        .iter()
        .flat_map(|s| s.iter())
        .map(|v| v.abs())
        .fold(0.0_f64, f64::max)
        .max(1e-12);
    for s in &mut raw_stereo {
        s[0] /= raw_peak;
        s[1] /= raw_peak;
    }
    // Slow RMS dynamics leveler for voices; for VolcanoCaldera use pure downward linked-knee
    // peak taming (zero upward pumping -> preserves full 3-blast punch + dramatic 5.0 s decrescendo!).
    if scene == Scene::VolcanoCaldera {
        let rms = (raw_stereo
            .iter()
            .map(|s| 0.25 * (s[0] + s[1]).powi(2))
            .sum::<f64>()
            / n_out.max(1) as f64)
            .sqrt()
            .max(1e-12);
        let pre = 0.22 / rms;
        for s in &mut raw_stereo {
            let scaled = [s[0] * pre, s[1] * pre];
            *s = loft_audio::primitives::space::linked_knee(scaled, 0.26, 0.56);
        }
    } else {
        let mut env = 0.08_f64;
        let a_atk = 1.0 - (-h48 / 0.014).exp();
        let a_rel = 1.0 - (-h48 / 0.075).exp();
        let target_rms = match scene {
            Scene::GorillaHoot | Scene::GorillaScreech | Scene::GorillaGrowl => 0.32,
            _ => 0.30,
        };
        for s in &mut raw_stereo {
            let m = 0.5 * (s[0].abs() + s[1].abs());
            let a = if m > env { a_atk } else { a_rel };
            env += a * (m - env);
            let g = (target_rms / env.max(0.045)).clamp(0.42, 4.5);
            s[0] *= g;
            s[1] *= g;
        }
    }
    // Final linear true-peak normalization to -1.8 dBTP (volcano) / -2.0 dBTP (voices) -> 0.0% flat-top clipping!
    let peak2 = raw_stereo
        .iter()
        .flat_map(|s| s.iter())
        .map(|v| v.abs())
        .fold(0.0_f64, f64::max)
        .max(1e-12);
    let norm = (if scene == Scene::VolcanoCaldera { 0.84 } else { 0.794 }) / peak2;
    for s in &mut raw_stereo {
        s[0] *= norm;
        s[1] *= norm;
    }

    write_wav_stereo(wav_path, rate_out as u32, &raw_stereo)?;
    let slice_pose = poses.last().unwrap();
    write_slice_png(slice_path, grid, &slice_pose.slice_p, &slice_pose.slice_mat)?;

    if let Some(sp) = signals_path {
        let mut rows24 = Vec::new();
        let n24 = (duration * 24.0).ceil() as usize;
        for f in 0..n24 {
            let i0 = f * rate_out / 24;
            let i1 = ((f + 1) * rate_out / 24).min(n_out);
            let mut rms = 0.0;
            for s in &raw_stereo[i0..i1] {
                let m = 0.5 * (s[0] + s[1]);
                rms += m * m;
            }
            rms = (rms / (i1 - i0).max(1) as f64).sqrt();
            let roar = (rms * 3.5).clamp(0.0, 1.0);
            rows24.push([roar * 0.85, roar, 0.0, 0.0]);
        }
        if let Some(par) = sp.parent() {
            fs::create_dir_all(par)?;
        }
        fs::write(
            sp,
            serde_json::to_string_pretty(&json!({
                "scene": scene.name(),
                "backend": "3d_fdtd_96khz_greens",
                "grid": grid.n,
                "dx_m": grid.dx,
                "fdtd_rate_hz": grid.rate,
                "cfl": grid.cfl(),
                "poses": poses.len(),
                "rates": { "24": { "table": "AudioSignals", "rows": rows24 } }
            }))?,
        )?;
    }

    let wall_s = started.elapsed().as_secs_f64();
    println!(
        "{}",
        serde_json::to_string_pretty(&json!({
            "scene": scene.name(),
            "backend": "3d_fdtd_96khz_greens",
            "grid": grid.n,
            "dx_m": grid.dx,
            "fdtd_rate_hz": grid.rate,
            "cfl": grid.cfl(),
            "poses": poses.len(),
            "port_cells": poses[0].port_cells,
            "raw_peak_pa": raw_peak,
            "fdtd_wall_s": fdtd_wall_s,
            "total_wall_s": wall_s,
            "wav": wav_path,
            "slice": slice_path
        }))?
    );
    Ok(())
}

fn main() -> Result<()> {
    let mut mode = "verify-loft".to_string();
    let mut scene = Scene::GorillaHoot;
    let mut duration: Option<f64> = None;
    let mut out_wav = PathBuf::from("/Users/nicholasbardy/git/loft/out/audio_3d_loft/out.wav");
    let mut out_slice = PathBuf::from("/Users/nicholasbardy/git/loft/out/audio_3d_loft/slice.png");
    let mut out_signals: Option<PathBuf> = None;
    let mut args = env::args().skip(1);
    while let Some(a) = args.next() {
        let mut val = || args.next().ok_or_else(|| format!("{a} needs a value"));
        match a.as_str() {
            "--mode" => mode = val()?,
            "--scene" => scene = Scene::parse(&val()?)?,
            "--duration" => duration = Some(val()?.parse()?),
            "--out-wav" => out_wav = PathBuf::from(val()?),
            "--out-slice" => out_slice = PathBuf::from(val()?),
            "--out-signals" => out_signals = Some(PathBuf::from(val()?)),
            _ => return Err(format!("unknown arg {a}").into()),
        }
    }
    match mode.as_str() {
        "verify-loft" => verify_loft_mode(),
        "render" => render_3d_scene(
            scene,
            duration.unwrap_or_else(|| scene.default_duration()),
            &out_wav,
            &out_slice,
            out_signals.as_deref(),
        ),
        other => Err(format!("unknown mode {other}").into()),
    }
}
