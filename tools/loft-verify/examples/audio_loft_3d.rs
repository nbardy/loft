//! Loft 3D Volumetric Acoustic Meta-Engine Runner (High-Res 96 kHz 3D FDTD + Aerodynamic Self-Oscillation).
//!
//! - `--mode verify-loft`: Compiles all 3 native multi-pass `.loft` 3D audio schedules
//!   (`gorilla_roar_3d.loft`, `human_singing_3d.loft`, `volcano_caldera_3d.loft`) through
//!   `loft-passes`, validates all WGSL shaders via `naga`, and verifies 3D FDTD CFL &
//!   discrete energy passivity mathematically.
//! - `--mode render --scene <gorilla_hoot|gorilla_titan|gorilla_screech|gorilla_growl|human_singing|volcano_caldera>
//!   [--duration S] [--out-wav PATH] [--out-slice PNG] [--out-signals JSON]`
//!
//! The CPU bake solves a staggered 3D pressure/volume-flow grid in three
//! anatomical poses. The source runs at the grid clock against the reflected
//! port pressure. Receiver pressure is convolved at the 48 kHz delivery rate.

use loft_audio::{Voice, primitives::space::linked_knee};
use loft_ir::{PassRun, Span};
use loft_passes::{
    Prog, bundle,
    eval::{Eval, Val},
    source::Graph,
};
use serde_json::json;
use std::{
    collections::VecDeque,
    env,
    error::Error,
    f64::consts::{PI, TAU},
    fs::{self, File},
    io::{BufWriter, Write},
    ops::{Add, Mul, Sub},
    path::{Path, PathBuf},
    time::Instant,
};

type Result<T> = std::result::Result<T, Box<dyn Error>>;
const C: f64 = 343.0;
const RHO: f64 = 1.204;
const OUT_RATE: usize = 48_000;
const PORT_TAPS: usize = 256;

#[derive(Clone, Copy, PartialEq, Eq)]
enum Scene {
    GorillaHoot,
    GorillaTitan,
    GorillaScreech,
    GorillaGrowl,
    GorillaNostrilGrunt,
    GorillaBelchGrunt,
    GorillaHuffBark,
    GorillaChestGrunt,
    GorillaHeavyBreath,
    ObsidianNostrilGrunt,
    ObsidianLavaGrowl,
    ObsidianCavernRoar,
    ObsidianHeavyThud,
    HumanSinging,
    OperaAria,
    VolcanoCaldera,
}

impl Scene {
    fn parse(s: &str) -> Result<Self> {
        match s {
            "gorilla_hoot" => Ok(Self::GorillaHoot),
            "gorilla_titan" => Ok(Self::GorillaTitan),
            "gorilla_screech" => Ok(Self::GorillaScreech),
            "gorilla_growl" => Ok(Self::GorillaGrowl),
            "gorilla_nostril_grunt" => Ok(Self::GorillaNostrilGrunt),
            "gorilla_belch_grunt" => Ok(Self::GorillaBelchGrunt),
            "gorilla_huff_bark" => Ok(Self::GorillaHuffBark),
            "gorilla_chest_grunt" => Ok(Self::GorillaChestGrunt),
            "gorilla_heavy_breath" => Ok(Self::GorillaHeavyBreath),
            "obsidian_nostril_grunt" => Ok(Self::ObsidianNostrilGrunt),
            "obsidian_lava_growl" => Ok(Self::ObsidianLavaGrowl),
            "obsidian_cavern_roar" => Ok(Self::ObsidianCavernRoar),
            "obsidian_heavy_thud" => Ok(Self::ObsidianHeavyThud),
            "human_singing" => Ok(Self::HumanSinging),
            "opera_aria" => Ok(Self::OperaAria),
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
            Self::GorillaNostrilGrunt => "gorilla_nostril_grunt",
            Self::GorillaBelchGrunt => "gorilla_belch_grunt",
            Self::GorillaHuffBark => "gorilla_huff_bark",
            Self::GorillaChestGrunt => "gorilla_chest_grunt",
            Self::GorillaHeavyBreath => "gorilla_heavy_breath",
            Self::ObsidianNostrilGrunt => "obsidian_nostril_grunt",
            Self::ObsidianLavaGrowl => "obsidian_lava_growl",
            Self::ObsidianCavernRoar => "obsidian_cavern_roar",
            Self::ObsidianHeavyThud => "obsidian_heavy_thud",
            Self::HumanSinging => "human_singing",
            Self::OperaAria => "opera_aria",
            Self::VolcanoCaldera => "volcano_caldera",
        }
    }

    fn default_duration(self) -> f64 {
        match self {
            Self::GorillaHoot => 3.5,
            Self::GorillaTitan => 2.8,
            Self::GorillaScreech => 2.1,
            Self::GorillaGrowl => 2.4,
            Self::GorillaNostrilGrunt => 3.2,
            Self::GorillaBelchGrunt => 3.0,
            Self::GorillaHuffBark => 2.6,
            Self::GorillaChestGrunt => 3.2,
            Self::GorillaHeavyBreath => 4.2,
            Self::ObsidianNostrilGrunt => 3.8,
            Self::ObsidianLavaGrowl => 4.0,
            Self::ObsidianCavernRoar => 3.8,
            Self::ObsidianHeavyThud => 3.8,
            Self::HumanSinging => 3.2,
            Self::OperaAria => 6.0,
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
            return Err(
                format!("CFL rejected dx={dx} m at {rate} Hz: S={s:.6} >= {limit:.6}").into(),
            );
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
    let q = [
        (p[0] - c[0]) / r[0],
        (p[1] - c[1]) / r[1],
        (p[2] - c[2]) / r[2],
    ];
    (len3(q) - 1.0) * r[0].min(r[1].min(r[2]))
}

/// Mirror of `stdlib/audio/bio/gorilla_anatomy_3d.wgsl` (6.4 mm skull + paired air sacs + flared 3D nostrils when jaw < 0).
fn gorilla_air(p: [f32; 3], jaw: f32, sac_litres: f32) -> (f32, bool) {
    let side = [p[0].abs(), p[1], p[2]];
    let flare = (-jaw).clamp(0.0, 1.0);
    let open_jaw = jaw.max(0.0);
    let skull = ellipsoid(p, [0.0, 0.043, -0.052], [0.129, 0.107, 0.142]);
    let muzzle = ellipsoid(
        p,
        [0.0, mix(0.002, -0.027, open_jaw), 0.086],
        [0.093, mix(0.048, 0.071, open_jaw), 0.100],
    );
    let neck = ellipsoid(p, [0.0, -0.084, -0.151], [0.087, 0.079, 0.089]);
    let sac_scale = (sac_litres / 3.0).powf(1.0 / 3.0);
    let sac_center = [0.107, -0.035, -0.083];
    let sacs = ellipsoid(
        side,
        sac_center,
        [sac_scale * 0.049, sac_scale * 0.113, sac_scale * 0.129],
    );
    let sac_shell = ellipsoid(
        side,
        sac_center,
        [
            sac_scale * 0.049 + 0.015,
            sac_scale * 0.113 + 0.015,
            sac_scale * 0.129 + 0.015,
        ],
    );
    let rounding = 1.0 - ((open_jaw - 0.12) / 0.36).clamp(0.0, 1.0);
    let lip_from = [0.0, mix(0.008, -0.035, open_jaw), 0.106];
    let lip = [0.0, mix(0.007, -0.042, open_jaw), 0.168 + 0.022 * rounding];
    let lip_r = mix(0.011, mix(0.016, 0.032, open_jaw), 1.0 - rounding);
    let lip_shell = duct(
        p,
        lip_from,
        [lip[0], lip[1], lip[2] - 0.018],
        0.037,
        lip_r + 0.008,
    )
    .max(p[2] - lip[2] + 0.006);
    let body = skull.min(muzzle).min(neck.min(sac_shell)).min(lip_shell);

    let trachea = duct(
        p,
        [0.0, -0.129, -0.190],
        [0.0, -0.062, -0.153],
        0.021,
        0.024,
    )
    .max(p[1] + 0.062);
    let tracheal_shell = duct(
        p,
        [0.0, -0.129, -0.190],
        [0.0, -0.062, -0.153],
        0.036,
        0.039,
    )
    .max(p[1] + 0.0485);
    let vestibule =
        duct(p, [0.0, -0.027, -0.145], [0.0, 0.027, -0.115], 0.030, 0.028).max(-p[1] - 0.048);
    let side_pocket = duct(
        side,
        [0.033, 0.016, -0.123],
        [0.075, 0.016, -0.123],
        0.021,
        0.021,
    );
    let pharynx = duct(p, [0.0, 0.029, -0.122], [0.0, 0.020, -0.025], 0.034, 0.034);
    let oral = ellipsoid(
        p,
        [0.0, mix(0.012, -0.022, open_jaw), 0.033],
        [0.056, mix(0.020, 0.042, open_jaw), 0.097],
    );
    let mouth_raw = duct(p, lip_from, lip, mix(0.016, 0.036, open_jaw), lip_r);
    let sealed = flare >= 0.05;
    let mouth = if sealed { mouth_raw.max(0.06) } else { mouth_raw };
    let sacs = sacs.max(0.068 - side[0]);
    let nr0 = mix(0.009, 0.016, flare);
    let nr1 = mix(0.012, 0.019, flare);
    let n_tip_r = mix(0.007, 0.015, flare);
    let n_tip_z = mix(0.175, 0.194, flare);
    let nasal = duct(
        side,
        [0.010, 0.030, -0.074],
        [0.022, 0.067, 0.060],
        nr0,
        nr1,
    );
    let nostril = duct(
        side,
        [0.022, 0.067, 0.060],
        [0.025, 0.045, n_tip_z],
        nr1,
        n_tip_r,
    );
    let nasal_gate = if sealed {
        -0.05
    } else {
        (rounding - 0.80) * 0.08
    };
    let nasal_air = nasal.min(nostril).max(nasal_gate);
    let upper = vestibule
        .min(side_pocket)
        .min(pharynx.min(oral))
        .min(mouth.min(nasal_air));
    // The lip plane opens the protruded tube even where the muzzle overlaps it.
    let exterior = (-body).min(lip[2] - p[2]);
    let d = trachea.min(exterior.min(sacs.min(upper)).max(-tracheal_shell));
    (d, skull < 0.0)
}

// Arcwise equivalent radii in metres, reduced from Story (2008), Table I.
// Poses 0..6: 0=/a/, 1=/i/, 2=/o/, 3=/e/, 4=/u/, 5=/m/ (lips sealed), 6=/n/ (alveolar seal).
// Keep in sync with stdlib/audio/bio/human_anatomy_3d.wgsl.
const HUMAN_RADII: [[f32; 9]; 7] = [
    [
        0.0065, 0.0075, 0.009, 0.008, 0.010, 0.018, 0.024, 0.024, 0.024,
    ],
    [
        0.0065, 0.0110, 0.019, 0.020, 0.017, 0.011, 0.0065, 0.007, 0.012,
    ],
    [
        0.0065, 0.0100, 0.014, 0.012, 0.009, 0.013, 0.019, 0.015, 0.010,
    ],
    [
        0.0065, 0.0105, 0.017, 0.018, 0.015, 0.010, 0.0085, 0.011, 0.016,
    ],
    [
        0.0065, 0.0110, 0.016, 0.012, 0.009, 0.012, 0.0185, 0.014, 0.0090,
    ],
    [
        0.0065, 0.0120, 0.017, 0.018, 0.017, 0.016, 0.0150, 0.009, 0.000,
    ],
    [
        0.0065, 0.0120, 0.017, 0.018, 0.016, 0.014, 0.0000, 0.010, 0.014,
    ],
];
const HUMAN_LIPS_Z: [f32; 7] = [0.078, 0.067, 0.096, 0.071, 0.104, 0.092, 0.076];
const HUMAN_TONGUE: [f32; 7] = [-0.008, 0.008, -0.002, 0.006, -0.004, 0.000, 0.006];

fn human_air(p: [f32; 3], vowel: f32, nasal_open: f32) -> (f32, bool) {
    let head = ellipsoid(p, [0.0, 0.030, -0.020], [0.088, 0.112, 0.108]);
    let neck = ellipsoid(p, [0.0, -0.075, -0.080], [0.062, 0.072, 0.064]);
    let trachea = duct(
        p,
        [0.0, -0.115, -0.095],
        [0.0, -0.055, -0.085],
        0.012,
        0.013,
    )
    .max(p[1] + 0.055);
    let tracheal_shell = duct(
        p,
        [0.0, -0.115, -0.095],
        [0.0, -0.055, -0.085],
        0.026,
        0.027,
    )
    .max(p[1] + 0.044);
    let vowel = vowel.clamp(0.0, 6.0);
    let low = (vowel as usize).min(5);
    let w = vowel - low as f32;
    let lip_z = mix(HUMAN_LIPS_Z[low], HUMAN_LIPS_Z[low + 1], w);
    let glottis_z = -0.090;
    let u = ((p[2] - glottis_z) / (lip_z - glottis_z)).clamp(0.0, 1.0);
    let section = (8.0 * u) as usize;
    let next = (section + 1).min(8);
    let frac = 8.0 * u - section as f32;
    let radius = mix(
        mix(HUMAN_RADII[low][section], HUMAN_RADII[low][next], frac),
        mix(
            HUMAN_RADII[low + 1][section],
            HUMAN_RADII[low + 1][next],
            frac,
        ),
        w,
    );
    let velum = (u / 0.43).clamp(0.0, 1.0);
    let tongue = mix(HUMAN_TONGUE[low], HUMAN_TONGUE[low + 1], w);
    let y = mix(-0.022, 0.018, velum) + tongue * (1.0 - (2.0 * u - 1.0).powi(2));
    let aspect = 1.0 + 0.23 * u;
    let lumen = (p[0] / aspect).hypot((p[1] - y) * aspect) - radius;
    let tract = lumen.max(glottis_z - p[2]).max(p[2] - lip_z);

    let side = [p[0].abs(), p[1], p[2]];
    let nr = mix(0.002, 0.010, nasal_open.clamp(0.0, 1.0));
    let nasal = duct(
        side,
        [0.008, 0.013, -0.028],
        [0.012, 0.051, 0.049],
        nr,
        nr * 1.1,
    );
    let nostril = duct(
        side,
        [0.012, 0.051, 0.049],
        [0.013, 0.036, 0.104],
        nr,
        0.007,
    );
    let nasal_air = nasal.min(nostril).max((0.05 - nasal_open) * 0.08);
    let lip_shell = duct(
        p,
        [0.0, 0.014, 0.046],
        [0.0, 0.018, lip_z],
        0.039,
        mix(HUMAN_RADII[low][8], HUMAN_RADII[low + 1][8], w) * 1.23 + 0.010,
    );
    let body = head.min(neck).min(lip_shell);
    let exterior = (-body).min(lip_z - p[2]);
    (
        trachea.min(exterior.min(tract.min(nasal_air)).max(-tracheal_shell)),
        head < 0.0,
    )
}

/// Mirror of `stdlib/audio/geo/volcano_caldera_3d.wgsl` scaled to a metre-scale vent and asymmetric basalt cliff.
fn volcano_air(p: [f32; 3], vent_scale: f32, rim_height: f32) -> (f32, bool) {
    let sc = 12.0_f32;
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
    let crater = duct(
        q,
        [0.0, 0.0, -0.05],
        [0.0, 0.0, 0.16],
        0.058 * vent_scale,
        0.155,
    );
    let cliff = -(q[0] - 0.155 - 0.025 * (q[1] * 18.0).sin());
    let open_air = (-cone_wall).max(-cliff);
    (open_air.min(conduit.min(crater)) * sc, true)
}

fn scene_sdf(scene: Scene, p: [f32; 3], jaw: f32, aux: f32) -> (f32, bool) {
    match scene {
        Scene::HumanSinging | Scene::OperaAria => human_air(p, jaw, aux),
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
                    (
                        y + 1 < ny,
                        i + nx,
                        y > 0,
                        i.wrapping_sub(nx),
                        [0.0, 0.5, 0.0],
                    ),
                    (
                        z + 1 < nz,
                        i + nx * ny,
                        z > 0,
                        i.wrapping_sub(nx * ny),
                        [0.0, 0.0, 0.5],
                    ),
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
                let ws = if is_hard[i] {
                    0.35 * wall_sigma
                } else {
                    wall_sigma
                };
                let sigma = sponge_sigma(xyz, grid.n, 96_000.0) + ws * wall_count;
                mat[i] = [0.5 * h * sigma, face[0], face[1], face[2]];
            }
        }
    }
}

fn build_port_weights(scene: Scene, grid: Grid, mat: &[[f32; 4]]) -> Result<Vec<(usize, f64)>> {
    let (center, radius) = match scene {
        Scene::HumanSinging | Scene::OperaAria => ([0.0_f32, -0.021, -0.0875], 0.006_f32),
        Scene::VolcanoCaldera => ([0.0_f32, 0.0, -1.68], 0.22_f32),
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
        return Err(format!("{} has no air cells at the source port", scene.name()).into());
    }
    let sum: f64 = cells.iter().map(|(_, w)| *w).sum();
    for (_, w) in &mut cells {
        *w /= sum;
    }
    Ok(cells)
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
    coordinate: f64,
    receivers: [Vec<f64>; 3],
    arrival: [usize; 3],
    z_port: [f64; PORT_TAPS],
    slice_p: Vec<f32>,
    slice_mat: Vec<[f32; 4]>,
    port_cells: usize,
}

fn connected_air(grid: Grid, mat: &[[f32; 4]], start: usize) -> Vec<bool> {
    let [nx, ny, nz] = grid.n;
    let nxy = nx * ny;
    let mut seen = vec![false; mat.len()];
    let mut queue = VecDeque::from([start]);
    seen[start] = true;
    while let Some(i) = queue.pop_front() {
        let x = i % nx;
        let y = i / nx % ny;
        let z = i / nxy;
        for (inside, j) in [
            (x > 0, i.wrapping_sub(1)),
            (x + 1 < nx, i + 1),
            (y > 0, i.wrapping_sub(nx)),
            (y + 1 < ny, i + nx),
            (z > 0, i.wrapping_sub(nxy)),
            (z + 1 < nz, i + nxy),
        ] {
            if inside && !seen[j] && mat[j][0] >= 0.0 {
                seen[j] = true;
                queue.push_back(j);
            }
        }
    }
    seen
}

#[derive(Clone, Copy)]
struct RateConverter {
    from: usize,
    to: usize,
}

impl RateConverter {
    fn apply(self, src: &[f64]) -> Vec<f64> {
        if self.from == self.to {
            return src.to_vec();
        }
        // A centered windowed sinc also handles the singer's 2:5 and the
        // caldera's 3:1 ratios. Normalize each phase for unity steady-state gain.
        let ratio = self.from as f64 / self.to as f64;
        let cutoff = 0.45 / ratio.max(1.0);
        let phases = (0..self.to / gcd(self.from, self.to))
            .map(|phase| {
                let frac = ((phase * self.from) % self.to) as f64 / self.to as f64;
                let mut taps = std::array::from_fn::<_, 63, _>(|k| {
                    let t = k as f64 - 31.0 - frac;
                    let x = TAU * cutoff * t;
                    let window =
                        0.42 + 0.50 * (PI * t / 32.0).cos() + 0.08 * (TAU * t / 32.0).cos();
                    2.0 * cutoff * window * if x.abs() < 1e-12 { 1.0 } else { x.sin() / x }
                });
                let sum = taps.iter().sum::<f64>();
                taps.iter_mut().for_each(|v| *v /= sum);
                taps
            })
            .collect::<Vec<_>>();
        (0..(src.len() * self.to).div_ceil(self.from))
            .map(|i| {
                let pos = i * self.from / self.to;
                phases[i % phases.len()]
                    .iter()
                    .enumerate()
                    .map(|(k, w)| {
                        let j = (pos + k).wrapping_sub(31);
                        w * src.get(j).copied().unwrap_or(0.0)
                    })
                    .sum()
            })
            .collect()
    }
}

fn gcd(mut a: usize, mut b: usize) -> usize {
    while b != 0 {
        (a, b) = (b, a % b);
    }
    a
}

fn taper_end(samples: &mut [f64], count: usize) {
    let start = samples.len() - count;
    for (i, v) in samples[start..].iter_mut().enumerate() {
        *v *= 0.5 * (1.0 + (PI * (i + 1) as f64 / count as f64).cos());
    }
}

fn solve_pose_3d_fdtd(
    scene: Scene,
    grid: Grid,
    coordinate: f32,
    aux: f32,
    wall_sigma: f32,
    ir_steps: usize,
    capture_slice: bool,
) -> Result<PoseGreens3D> {
    let [nx, ny, _] = grid.n;
    let nxy = nx * ny;
    let cells = grid.cells();
    let h_over_l = (grid.dx * grid.h() / RHO) as f32;
    let h_over_c = (grid.h() * RHO * C * C / grid.dx.powi(3)) as f32;

    let mut p = vec![0.0_f32; cells + nxy];
    let mut u = std::array::from_fn::<_, 3, _>(|_| vec![0.0_f32; cells + nxy]);
    let mut mat = vec![[-1.0_f32; 4]; cells];
    voxelize_scene(scene, grid, coordinate, aux, wall_sigma, &mut mat);
    let port_weights = build_port_weights(scene, grid, &mat)?;

    let mic_pos = match scene {
        Scene::HumanSinging | Scene::OperaAria => [
            [-0.042, 0.019, 0.159],
            [0.043, 0.019, 0.159],
            [0.0, 0.0, 0.0],
        ],
        Scene::VolcanoCaldera => [[-0.29, -0.01, 2.72], [0.29, -0.01, 2.72], [0.0, 0.0, 0.0]],
        _ => [
            [-0.052, -0.026, 0.215],
            [0.052, -0.026, 0.215],
            [0.107, -0.035, -0.083],
        ],
    };
    let mic = mic_pos.map(|pos| find_air(grid, pos, &mat));
    let has_sac = !matches!(
        scene,
        Scene::HumanSinging | Scene::OperaAria | Scene::VolcanoCaldera
    );
    let seen = connected_air(grid, &mat, port_weights[0].0);
    if !port_weights.iter().all(|&(i, _)| seen[i])
        || !mic[..if has_sac { 3 } else { 2 }].iter().all(|&i| seen[i])
    {
        return Err(format!(
            "{}: disconnected source or receiver at pose {coordinate}",
            scene.name()
        )
        .into());
    }

    let mut receivers = std::array::from_fn::<_, 3, _>(|_| vec![0.0_f64; ir_steps]);
    let mut z_port = [0.0_f64; PORT_TAPS];
    let mut slice_p = Vec::new();
    let mut slice_mat = Vec::new();
    let slice_step = if scene == Scene::VolcanoCaldera {
        230
    } else {
        170
    };

    // Bake the trapezoidal loss coefficients. Disabled faces are zero and
    // padded planes avoid boundary branches in the bulk stencil.
    let coeff = |slot: usize, scale: f32| -> (Vec<f32>, Vec<f32>) {
        mat.iter()
            .map(|m| {
                let a = m[slot];
                if a < 0.0 {
                    (0.0, 0.0)
                } else {
                    ((1.0 - a) / (1.0 + a), scale / (1.0 + a))
                }
            })
            .unzip()
    };
    let flow_coeff = [coeff(1, h_over_l), coeff(2, h_over_l), coeff(3, h_over_l)];
    let (retain_p, drive_p) = coeff(0, h_over_c);
    let port_sample = |p: &[f32]| {
        port_weights
            .iter()
            .map(|&(i, w)| w * f64::from(p[i]))
            .sum::<f64>()
    };
    for step in 0..ir_steps {
        let old_port = if step < PORT_TAPS {
            port_sample(&p)
        } else {
            0.0
        };
        for (axis, stride) in [1, nx, nxy].into_iter().enumerate() {
            let (retain, drive) = &flow_coeff[axis];
            let here = &p[..cells];
            let next = &p[stride..stride + cells];
            for (i, ui) in u[axis][nxy..].iter_mut().enumerate() {
                *ui = retain[i] * *ui - drive[i] * (next[i] - here[i]);
            }
        }
        let [ux, uy, uz] = &u;
        let (px, py, pz) = (&ux[nxy - 1..], &uy[nxy - nx..], &uz[..]);
        let (cx, cy, cz) = (&ux[nxy..], &uy[nxy..], &uz[nxy..]);
        for (i, pi) in p[..cells].iter_mut().enumerate() {
            let div = (px[i] - cx[i]) + (py[i] - cy[i]) + (pz[i] - cz[i]);
            *pi = retain_p[i] * *pi + drive_p[i] * div;
        }
        // Discrete unit volume-flow impulse [m³/s] at the pressure update.
        if step == 0 {
            for &(i, weight) in &port_weights {
                p[i] += drive_p[i] * weight as f32;
            }
        }
        for ch in 0..if has_sac { 3 } else { 2 } {
            receivers[ch][step] = f64::from(p[mic[ch]]);
        }
        if step < PORT_TAPS {
            z_port[step] = 0.5 * (old_port + port_sample(&p));
        }
        if capture_slice && step == slice_step {
            slice_p = p[..cells].to_vec();
            slice_mat = mat.clone();
        }
    }

    taper_end(&mut z_port, 48);
    let rate = RateConverter {
        from: grid.rate,
        to: OUT_RATE,
    };
    let receivers = receivers.map(|mut src| {
        taper_end(&mut src, ir_steps / 8);
        // Convert the impulse response to the delivery clock, preserving
        // its discrete DC gain when the source is resampled separately.
        let gain = grid.rate as f64 / OUT_RATE as f64;
        rate.apply(&src)
            .into_iter()
            .map(|v| v * gain)
            .collect::<Vec<_>>()
    });
    let arrival = std::array::from_fn(|ch| {
        let ir = &receivers[ch];
        let threshold = 0.01 * ir.iter().map(|v| v.abs()).fold(0.0_f64, f64::max);
        ir.iter().position(|v| v.abs() > threshold).unwrap_or(0)
    });

    Ok(PoseGreens3D {
        coordinate: f64::from(coordinate),
        receivers,
        arrival,
        z_port,
        slice_p,
        slice_mat,
        port_cells: port_weights.len(),
    })
}

// Pose coordinates are physical baked controls, not uniformly spaced indices.
fn pose_pair(poses: &[PoseGreens3D], coordinate: f64) -> (usize, usize, f64) {
    let hi = poses.partition_point(|p| p.coordinate < coordinate);
    if hi == 0 || hi == poses.len() {
        let edge = hi.min(poses.len() - 1);
        return (edge, edge, 0.0);
    }
    let lo = hi - 1;
    let w = smooth01(
        (coordinate - poses[lo].coordinate) / (poses[hi].coordinate - poses[lo].coordinate),
    );
    (lo, hi, w)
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
    turb_a: [f64; 3],
    turb_b: [f64; 3],
    vibrato_phase: f64,
    // Duplicate the ring so the most recent 255 taps are contiguous.
    q_hist: [f64; PORT_TAPS * 2],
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
            turb_a: [0.0; 3],
            turb_b: [0.0; 3],
            vibrato_phase: 0.0,
            q_hist: [0.0; PORT_TAPS * 2],
            q_pos: 0,
        }
    }
}

struct VoiceFrame {
    jaw: f64,
    lung: f64,       // Subglottal pressure (Pa)
    f0: f64,         // Target vocal fold tension frequency (Hz)
    vf_engage: f64,  // 0..1 false (ventricular) fold constriction & chaotic engagement
    turb_gain: f64,  // Aerodynamic vortex turbulence intensity (Re-gated)
    adduct: f64,     // 0 = breathy/open, 1 = pressed
    saliva_mod: f64, // Wet mucosal flutter intensity
}

fn contour(points: &[(f64, f64)], p: f64) -> f64 {
    points
        .windows(2)
        .find_map(|pair| {
            let [(a, x), (b, y)] = [pair[0], pair[1]];
            (p >= a && p <= b).then(|| x + (y - x) * smooth01((p - a) / (b - a)))
        })
        .unwrap_or(0.0)
}

fn voice_frame(scene: Scene, p: f64) -> VoiceFrame {
    match scene {
        Scene::GorillaHoot => {
            let h1 = pulse(p, 0.036, 0.097, 0.165);
            let h2 = pulse(p, 0.181, 0.237, 0.303);
            let h3 = pulse(p, 0.320, 0.370, 0.447);
            let inhale = pulse(p, 0.157, 0.174, 0.193)
                + pulse(p, 0.291, 0.310, 0.334)
                + pulse(p, 0.420, 0.455, 0.492);
            let roar = pulse(p, 0.477, 0.605, 0.906);
            let open = smooth01((p - 0.46) / 0.11) * smooth01((0.92 - p) / 0.13);
            let pitch =
                255.0 + 15.0 * smooth01((p - 0.15) / 0.060) + 20.0 * smooth01((p - 0.28) / 0.075)
                    - 62.0 * smooth01((p - 0.47) / 0.13)
                    - 46.0 * smooth01((p - 0.70) / 0.20);
            VoiceFrame {
                jaw: 0.12 + 0.84 * open,
                lung: 980.0 * h1 + 1160.0 * h2 + 1380.0 * h3 + 185.0 * inhale + 3950.0 * roar,
                f0: pitch,
                vf_engage: 0.92 * open,
                turb_gain: 0.055 + 1.10 * open + 0.35 * inhale,
                adduct: 0.45 + 0.46 * open,
                saliva_mod: 0.70 * open,
            }
        }
        Scene::GorillaTitan => {
            // Immediate towering silverback threat roar (zero pre-pulse, exact chest/core balance!)
            let gate = contour(
                &[
                    (0.04, 0.0),
                    (0.18, 0.58),
                    (0.35, 1.0),
                    (0.52, 0.72),
                    (0.72, 0.28),
                    (0.90, 0.0),
                ],
                p,
            );
            let open = smooth01((p - 0.05) * 12.0) * smooth01((0.91 - p) * 8.0);
            let fall = smooth01((p - 0.48) * 3.8);
            VoiceFrame {
                jaw: (0.50 + 0.48 * open).clamp(0.1, 1.0),
                lung: 3500.0 * gate,
                f0: 158.0 * (1.08 + 0.05 * pulse(p, 0.14, 0.26, 0.42) - 0.28 * fall),
                vf_engage: (0.58 + 0.38 * open).clamp(0.0, 1.0),
                turb_gain: 0.78,
                adduct: 0.84,
                saliva_mod: 0.85 * open,
            }
        }
        Scene::GorillaScreech => {
            // Faithful to LEYTXYRxYZc 0:32: sharp staccato high-tension yelp -> hoarse explosive bark-shriek!
            let yelp = 0.94 * pulse(p, 0.05, 0.09, 0.23);
            let bark = 1.00 * pulse(p, 0.27, 0.31, 0.64);
            let tail = 0.40 * pulse(p, 0.69, 0.73, 0.87);
            let gate = (yelp + bark + tail).min(1.0);
            let in_bark = smooth01((p - 0.26) * 28.0) * smooth01((0.66 - p) * 20.0);
            let pitch_mul = if p < 0.25 {
                (450.0 + 70.0 * smooth01((p - 0.05) / 0.10)) / 380.0
            } else if p < 0.67 {
                0.98 + 0.08 * pulse(p, 0.33, 0.43, 0.56) - 0.22 * smooth01((p - 0.51) * 12.0)
            } else {
                1.04 - 0.22 * smooth01((p - 0.75) * 16.0)
            };
            VoiceFrame {
                jaw: (0.76 + 0.22 * in_bark).clamp(0.4, 1.0),
                lung: 3900.0 * gate,
                f0: 380.0 * pitch_mul,
                vf_engage: 0.15 + 0.46 * in_bark,
                turb_gain: 0.40 + 0.47 * in_bark,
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
                f0: 152.0
                    * (0.94 + 0.14 * pulse(p, 0.20, 0.48, 0.76)
                        - 0.12 * smooth01((p - 0.68) * 6.0)),
                vf_engage: 0.85 * plat,
                turb_gain: 1.05 * plat,
                adduct: 0.42,
                saliva_mod: 0.85 * plat,
            }
        }
        Scene::GorillaNostrilGrunt => {
            // 100% SEALED-MOUTH flared-nostril silverback grunts & warning snort!
            // 1: gentle double contact nasal grunt ("mm-hm") -> 2: flared-nostril snort blast -> 3: deep closed-lip grunt!
            let g1a = 0.72 * pulse(p, 0.05, 0.11, 0.20);
            let g1b = 0.85 * pulse(p, 0.21, 0.27, 0.37);
            let snort = 0.95 * pulse(p, 0.42, 0.48, 0.58);
            let g2 = 1.00 * pulse(p, 0.64, 0.74, 0.91);
            let gate = (g1a + g1b + 0.35 * snort + g2).min(1.0);
            let flare_pose = -0.35 - 0.65 * (snort + 0.8 * g2).min(1.0);
            VoiceFrame {
                jaw: flare_pose.clamp(-1.0, -0.2),
                lung: 1950.0 * gate,
                f0: 138.0 - 18.0 * smooth01((p - 0.62) / 0.25),
                vf_engage: 0.75 * (g1a + g1b + g2).min(1.0),
                turb_gain: 0.65 * (g1a + g1b + g2).min(1.0) + 2.4 * snort,
                adduct: 0.48,
                saliva_mod: snort, // drives flared-nostril turbulent air-jet snort!
            }
        }
        Scene::GorillaBelchGrunt => {
            // Close-contact mountain gorilla reassuring double-grunt ("uh-huh ... uh-huh", Dian Fossey "belch vocalization")
            let b1a = 0.78 * pulse(p, 0.06, 0.13, 0.22);
            let b1b = 0.96 * pulse(p, 0.24, 0.31, 0.44);
            let b2a = 0.82 * pulse(p, 0.54, 0.61, 0.71);
            let b2b = 1.00 * pulse(p, 0.73, 0.80, 0.92);
            let gate = (b1a + b1b + b2a + b2b).min(1.0);
            let open = (b1b + b2b).min(1.0);
            VoiceFrame {
                jaw: (-0.42 + 0.72 * open).clamp(-0.5, 0.34),
                lung: 1850.0 * gate,
                f0: 126.0 + 18.0 * (b1a + b2a) - 16.0 * open,
                vf_engage: 0.70 * gate,
                turb_gain: 0.75 * gate,
                adduct: 0.44,
                saliva_mod: 0.25 * (b1a + b2a),
            }
        }
        Scene::GorillaHuffBark => {
            // Two sealed-lip flared-nostril warning huffs ("hff-hff!") -> explosive jaw-snap wide-open threat barks!
            let h1 = pulse(p, 0.04, 0.10, 0.17);
            let h2 = pulse(p, 0.20, 0.26, 0.33);
            let b1 = pulse(p, 0.42, 0.47, 0.65);
            let b2 = pulse(p, 0.70, 0.75, 0.92);
            let huff = (h1 + h2).min(1.0);
            let bark = (b1 + b2).min(1.0);
            let jaw_snap = smooth01((p - 0.37) / 0.06);
            VoiceFrame {
                jaw: (-1.0 + 1.96 * jaw_snap).clamp(-1.0, 0.96),
                lung: 920.0 * huff + 3650.0 * bark,
                f0: 145.0 + 95.0 * jaw_snap - 35.0 * smooth01((p - 0.78) / 0.14),
                vf_engage: 0.25 * huff + 0.88 * bark,
                turb_gain: 1.8 * huff + 0.95 * bark,
                adduct: 0.45 + 0.40 * jaw_snap,
                saliva_mod: 1.25 * huff + 0.40 * bark,
            }
        }
        Scene::GorillaChestGrunt => {
            // Inflated 3.6 L laryngeal air-sac thoracic chest rumble + closed-mouth flared-nostril exhale puffs!
            let r1 = 0.88 * pulse(p, 0.05, 0.18, 0.34);
            let r2 = 1.00 * pulse(p, 0.37, 0.50, 0.66);
            let r3 = 0.92 * pulse(p, 0.69, 0.79, 0.93);
            let puff = pulse(p, 0.30, 0.34, 0.39) + pulse(p, 0.62, 0.66, 0.71);
            let gate = (r1 + r2 + r3).min(1.0);
            VoiceFrame {
                jaw: (-0.90 + 0.55 * (r2 * 0.5)).clamp(-1.0, -0.35),
                lung: 2250.0 * gate,
                f0: 132.0 - 16.0 * smooth01((p - 0.45) / 0.45),
                vf_engage: 0.82 * gate,
                turb_gain: 0.90 * gate + 1.4 * puff,
                adduct: 0.40,
                saliva_mod: 0.85 * puff,
            }
        }
        Scene::GorillaHeavyBreath => {
            // Deep, heavy silverback breathing: 2 slow rhythmic nostril inhales + parted-jaw warm exhales with subtle chest-sac heave!
            let in1 = pulse(p, 0.04, 0.14, 0.25);
            let ex1 = pulse(p, 0.27, 0.36, 0.49);
            let in2 = pulse(p, 0.52, 0.62, 0.73);
            let ex2 = pulse(p, 0.75, 0.84, 0.96);
            let inh = (in1 + in2).min(1.0);
            let exh = (ex1 + ex2).min(1.0);
            let breath = (0.75 * inh + 1.0 * exh).min(1.0);
            VoiceFrame {
                // Nostrils flare on inhale (jaw=-1.0), relax/slightly part on heavy warm exhale (jaw=0.18)
                jaw: (-0.95 + 1.15 * exh).clamp(-1.0, 0.22),
                // Gentle low-level chest/vocal-cord whisper rumble on heavy exhale (zero roaring!)
                lung: 420.0 * exh + 180.0 * inh,
                f0: 118.0 - 14.0 * exh,
                vf_engage: 0.20 * exh,
                turb_gain: 1.8 * breath,
                adduct: 0.18,
                saliva_mod: 0.90 * inh + 1.15 * exh,
            }
        }
        Scene::ObsidianHeavyThud => {
            // Heavy seismic obsidian footsteps + two-fisted stone chest thuds (THUD, zero glass clack!) + heavy volcanic breathing!
            let in1 = pulse(p, 0.04, 0.14, 0.24);
            let ex1 = pulse(p, 0.28, 0.38, 0.52);
            let ex2 = pulse(p, 0.62, 0.74, 0.90);
            let exh = (ex1 + ex2).min(1.0);
            VoiceFrame {
                jaw: (-0.95 + 0.55 * exh).clamp(-1.0, -0.35),
                lung: 680.0 * exh + 220.0 * in1,
                f0: 102.0 - 12.0 * exh,
                vf_engage: 0.35 * exh,
                turb_gain: 1.4 * (in1 + exh).min(1.0),
                adduct: 0.24,
                saliva_mod: 0.85 * in1 + 1.05 * exh,
            }
        }
        Scene::ObsidianNostrilGrunt => {
            // 1.25x colossal obsidian-skulled beast: sealed basalt lips + superheated steam-vent nostril snort!
            let g1a = 0.78 * pulse(p, 0.04, 0.10, 0.19);
            let g1b = 0.90 * pulse(p, 0.20, 0.26, 0.35);
            let steam = 1.00 * pulse(p, 0.38, 0.45, 0.56);
            let g2 = 1.00 * pulse(p, 0.60, 0.69, 0.84);
            let gate = (g1a + g1b + 0.32 * steam + g2).min(1.0);
            let flare_pose = -0.35 - 0.65 * (steam + 0.85 * g2).min(1.0);
            VoiceFrame {
                jaw: flare_pose.clamp(-1.0, -0.2),
                lung: 2050.0 * gate,
                f0: 112.0 - 16.0 * smooth01((p - 0.58) / 0.25),
                vf_engage: 0.82 * (g1a + g1b + g2).min(1.0),
                turb_gain: 0.75 * (g1a + g1b + g2).min(1.0) + 2.6 * steam,
                adduct: 0.45,
                saliva_mod: steam,
            }
        }
        Scene::ObsidianLavaGrowl => {
            // Slow, seismic molten-throat obsidian growl with boiling viscous magma bubbles inside the 3D skull!
            let g1 = 0.92 * pulse(p, 0.05, 0.18, 0.44);
            let g2 = 1.00 * pulse(p, 0.46, 0.60, 0.85);
            let gate = (g1 + g2).min(1.0);
            let open = smooth01((p - 0.42) / 0.14) * smooth01((0.84 - p) / 0.12);
            VoiceFrame {
                jaw: (-0.50 + 0.85 * open).clamp(-0.5, 0.38),
                lung: 2250.0 * gate,
                f0: 108.0 - 18.0 * smooth01((p - 0.50) / 0.32),
                vf_engage: 0.88 * gate,
                turb_gain: 0.95 * gate,
                adduct: 0.42,
                saliva_mod: 0.80 * gate,
            }
        }
        Scene::ObsidianCavernRoar => {
            // Two pressurized obsidian nostril steam-huffs -> basalt jaw-crack -> colossal stone-ringing cavern roar!
            let h1 = pulse(p, 0.04, 0.09, 0.16);
            let h2 = pulse(p, 0.18, 0.23, 0.30);
            let roar = pulse(p, 0.36, 0.48, 0.78);
            let huff = (h1 + h2).min(1.0);
            let jaw_snap = smooth01((p - 0.33) / 0.055);
            VoiceFrame {
                jaw: (-1.0 + 1.96 * jaw_snap).clamp(-1.0, 0.96),
                lung: 1050.0 * huff + 3600.0 * roar,
                f0: 118.0 + 36.0 * jaw_snap - 34.0 * smooth01((p - 0.56) / 0.22),
                vf_engage: 0.30 * huff + 0.92 * roar,
                turb_gain: 2.0 * huff + 1.05 * roar,
                adduct: 0.44 + 0.40 * jaw_snap,
                saliva_mod: 1.35 * huff + 0.55 * roar,
            }
        }
        Scene::HumanSinging => {
            // Clean, warm modal baritone/tenor singing /a/ -> /i/ -> /o/ through 6.4 mm 3D human skull!
            let gate = smooth01(p * 14.0) * smooth01((0.92 - p) * 9.0);
            let ai = smooth01((p - 0.28) / 0.12);
            let io = smooth01((p - 0.60) / 0.13);
            let pitch = 196.0
                * (1.0 + 0.122 * smooth01((p - 0.23) * 14.0) + 0.212 * smooth01((p - 0.45) * 14.0)
                    - 0.334 * smooth01((p - 0.71) * 10.0));
            VoiceFrame {
                jaw: ai + io,
                lung: 640.0 * gate,
                f0: pitch,
                vf_engage: 0.0,
                turb_gain: 0.008,
                adduct: 0.72,
                saliva_mod: 0.0,
            }
        }
        Scene::OperaAria => {
            let cue = opera_cue(p * Scene::OperaAria.default_duration());
            VoiceFrame {
                jaw: cue.pose_lo as f64 + cue.blend,
                lung: cue.lung_pa,
                f0: cue.f0,
                vf_engage: cue.vib_depth,
                turb_gain: cue.aspiration,
                adduct: cue.adduct,
                saliva_mod: cue.sibilance,
            }
        }
        Scene::VolcanoCaldera => unreachable!("volcano uses its split eruption source"),
    }
}

/// Crystal-clear Operatic Baritone/Tenor lyric: "Stay... by... me... to-night!" (6.0 s, D major).
/// Sung in rich middle register (D3=147 Hz -> B3=247 Hz) so dense harmonics paint every formant!
/// Baked 3D FDTD pose indices: 0=/a/, 1=/e/, 2=/i/, 3=/u/, 4=/m/ (lips sealed), 5=/n/ (alveolar seal).
struct OperaCue {
    pose_lo: usize,
    pose_hi: usize,
    blend: f64,
    f0: f64,
    lung_pa: f64,
    vib_depth: f64,
    adduct: f64,
    sibilance: f64,  // Alveolar [s] fricative (4.8-8.2 kHz)
    t_burst: f64,    // Alveolar [t] plosive release burst (3.0-7.5 kHz)
    b_burst: f64,    // Bilabial [b] plosive release pop (0.4-1.8 kHz)
    aspiration: f64, // Glottal aspiration VOT / breath through the 3D FDTD vocal tract!
    ring_gain: f64,
}

fn opera_cue(t: f64) -> OperaCue {
    // Word 1: "Stay" = [s] (0.14-0.29) + [t] silent stop (0.29-0.36) + [t] burst/VOT (0.36-0.40) + /e->i/ (0.39-1.08)
    let env_s = pulse(t, 0.14, 0.21, 0.295);
    let t1_burst = pulse(t, 0.358, 0.366, 0.382);
    let t1_vot = pulse(t, 0.368, 0.384, 0.415);
    let env_stay = smooth01((t - 0.392) / 0.025) * smooth01((1.09 - t) / 0.055);

    // Word 2: "by" = [b] voice-bar (1.13-1.185) + [b] pop (1.185-1.202) + /a->e->i/ diphthong (1.19-2.06)
    let env_b_bar = pulse(t, 1.125, 1.158, 1.192);
    let b_burst = pulse(t, 1.184, 1.191, 1.204);
    let env_by = smooth01((t - 1.190) / 0.022) * smooth01((2.08 - t) / 0.045);

    // Word 3: "me" = 3D closed-lip nostril [m] (2.06-2.21) + bright /i/ (2.20-2.96)
    let env_m = smooth01((t - 2.05) / 0.030) * smooth01((2.23 - t) / 0.025);
    let env_me = smooth01((t - 2.205) / 0.025) * smooth01((2.96 - t) / 0.045);

    // Word 4: "to-night!" = [t] stop (2.96-3.035) + [t] burst/VOT + /u/ (3.07-3.36) + 3D nostril [n] (3.34-3.48)
    //                       + soaring /a->e->i/ climax (3.47-4.86) + [t] stop (4.86-4.935) + final crisp [t] release!
    let t2_burst = pulse(t, 3.035, 3.043, 3.060);
    let t2_vot = pulse(t, 3.045, 3.065, 3.095);
    let env_to = smooth01((t - 3.072) / 0.024) * smooth01((3.37 - t) / 0.030);
    let env_n = smooth01((t - 3.34) / 0.025) * smooth01((3.495 - t) / 0.025);
    let env_night = smooth01((t - 3.472) / 0.028) * smooth01((4.87 - t) / 0.040);
    let t3_burst = pulse(t, 4.935, 4.945, 4.972);
    let t3_vot = pulse(t, 4.945, 4.962, 4.998);

    // Subglottal pressure (Pa): balanced per vowel radiation efficiency so /a/ never clips and /m/ sits cleanly!
    let lung_pa = (1220.0 * env_stay
        + 260.0 * env_b_bar
        + 860.0 * env_by * (1.0 + 0.48 * smooth01((t - 1.62) / 0.25))
        + 680.0 * env_m
        + 1560.0 * env_me
        + 1260.0 * env_to
        + 360.0 * env_n
        + 960.0 * env_night * (1.0 + 0.45 * smooth01((t - 4.32) / 0.28)))
        .min(1620.0);

    // Rich Operatic Baritone / Lyric Tenor melody in D major (D3=146.83 .. B3=246.94 Hz):
    // Dense harmonics (150-245 Hz) paint F1/F2/F3 with razor clarity on every single vowel!
    // "Stay" (F#3=185.0) -> "by" (G3=196.0) -> "me" (A3=220.0) -> "to-" (G3=196.0) -> "night!" (B3=246.9 -> A3=220.0)
    let f0 = if t < 1.11 {
        185.00 + 4.0 * smooth01((t - 0.72) / 0.28)
    } else if t < 2.06 {
        196.00 + 8.0 * smooth01((t - 1.55) / 0.38)
    } else if t < 2.97 {
        220.00
    } else if t < 3.42 {
        196.00
    } else if t < 4.35 {
        // Heroic baritone climax soaring up to B3 (246.94 Hz) on "naaa-"!
        220.00 + 26.94 * smooth01((t - 3.47) / 0.22)
    } else {
        // Expressive operatic resolution B3 -> A3 on "-ight!"
        246.94 - 26.94 * smooth01((t - 4.35) / 0.24)
    };

    // Operatic vibrato blooms ONLY on sustained vowel cores (kept steady during consonants & fast glides!)
    let vib_depth = 0.018 * smooth01((t - 0.56) / 0.16) * smooth01((0.92 - t) / 0.08)
        + 0.020 * smooth01((t - 1.36) / 0.16) * smooth01((1.72 - t) / 0.08)
        + 0.024 * smooth01((t - 2.38) / 0.16) * smooth01((2.92 - t) / 0.06)
        + 0.028 * smooth01((t - 3.72) / 0.20) * smooth01((4.78 - t) / 0.10);

    // Direct 3D FDTD pose routing (0=/a/, 1=/e/, 2=/i/, 3=/u/, 4=/m/, 5=/n/)
    // Includes physical CV coarticulation transitions ([b]: /m/->/u/->/a/, [t]+/u/: /e/->/u/, [n]+/a/: /n/->/e/->/a/)!
    let (pose_lo, pose_hi, blend) = if t < 0.76 {
        (1, 1, 0.0) // "St-e..." -> /e/
    } else if t < 1.04 {
        (1, 2, smooth01((t - 0.76) / 0.28)) // "...ay" -> /e/ -> /i/ diphthong!
    } else if t < 1.11 {
        (2, 2, 0.0) // hold /i/ until "Stay" finishes cleanly before silent gap!
    } else if t < 1.19 {
        (4, 4, 0.0) // [b] bilabial closure (lips sealed!)
    } else if t < 1.245 {
        (4, 0, smooth01((t - 1.19) / 0.055)) // [b] bilabial release /m/ -> /a/ (continuous, zero jump!)
    } else if t < 1.60 {
        (0, 0, 0.0) // "b-a..." -> open /a/
    } else if t < 1.80 {
        (0, 1, smooth01((t - 1.60) / 0.20)) // "...a->e" diphthong stage 1
    } else if t < 1.98 {
        (1, 2, smooth01((t - 1.80) / 0.18)) // "...e->i" diphthong stage 2 ("by"!)
    } else if t < 2.07 {
        (2, 4, smooth01((t - 1.98) / 0.09)) // /i/ -> 3D closed-lip /m/
    } else if t < 2.195 {
        (4, 4, 0.0) // sustained 3D closed-lip nostril /m/
    } else if t < 2.25 {
        (4, 2, smooth01((t - 2.195) / 0.055)) // crisp /m/ -> /i/ bilabial release into "me"!
    } else if t < 2.98 {
        (2, 2, 0.0) // "me" -> sustained bright /i/
    } else if t < 3.07 {
        (1, 1, 0.0) // [t] alveolar locus (/e/ tongue-tip height during VOT!)
    } else if t < 3.13 {
        (1, 3, smooth01((t - 3.07) / 0.06)) // [t] -> /u/ falling F2 alveolar transition!
    } else if t < 3.33 {
        (3, 3, 0.0) // "to-" -> deep rounded /u/
    } else if t < 3.37 {
        (3, 5, smooth01((t - 3.33) / 0.04)) // /u/ -> 3D alveolar-seal nostril /n/
    } else if t < 3.465 {
        (5, 5, 0.0) // sustained 3D alveolar-seal nostril /n/
    } else if t < 3.525 {
        (5, 0, smooth01((t - 3.465) / 0.06)) // continuous 3D alveolar /n/ -> open /a/ release!
    } else if t < 4.30 {
        (0, 0, 0.0) // soaring climax "n-aaa..." -> wide open /a/!
    } else if t < 4.54 {
        (0, 1, smooth01((t - 4.30) / 0.24)) // "...a->e" diphthong stage 1
    } else if t < 4.78 {
        (1, 2, smooth01((t - 4.54) / 0.24)) // "...e->i" diphthong stage 2 ("night"!)
    } else {
        (2, 2, 0.0) // final /i/ into [t] stop!
    };

    let adduct = 0.78 + 0.12 * smooth01((t - 3.48) / 0.22) * smooth01((4.86 - t) / 0.12);
    let ring_gain = (1.0 - 0.90 * env_m)
        * (1.0 - 0.90 * env_n)
        * (1.0 - env_s)
        * (1.0 - 0.55 * env_me);

    OperaCue {
        pose_lo,
        pose_hi,
        blend,
        f0,
        lung_pa,
        vib_depth,
        adduct,
        sibilance: env_s,
        t_burst: (t1_burst + t2_burst + 0.88 * t3_burst).min(1.0),
        b_burst,
        aspiration: (t1_vot + t2_vot + 0.85 * t3_vot).min(1.0),
        ring_gain,
    }
}

impl AeroLarynx {
    fn step(
        &mut self,
        scene: Scene,
        step: usize,
        h: f64,
        vf: &VoiceFrame,
        z_lo: &[f64; PORT_TAPS],
        z_hi: &[f64; PORT_TAPS],
        w: f64,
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
        let a1 = 1.0 - (-TAU * 750.0 * h).exp();
        self.turb_a[0] += a1 * (r3 - self.turb_a[0]);
        self.turb_a[1] += a1 * (self.turb_a[0] - self.turb_a[1]);
        self.turb_a[2] += (h / (h + 0.0016)) * (self.turb_a[1] - self.turb_a[2]); // ~100 Hz HP
        let turb_core = ((self.turb_a[1] - self.turb_a[2]) * 16.0).clamp(-2.4, 2.4);

        let a2 = h / (h + 0.00011); // ~1450 Hz 2-pole LP
        self.turb_b[0] += a2 * (r4 - self.turb_b[0]);
        self.turb_b[1] += a2 * (self.turb_b[0] - self.turb_b[1]);
        self.turb_b[2] += (h / (h + 0.00040)) * (self.turb_b[1] - self.turb_b[2]); // ~400 Hz HP
        let turb_bite = ((self.turb_b[1] - self.turb_b[2]) * 9.5).clamp(-2.4, 2.4);

        let mut load = [0.0; 2];
        let recent = &self.q_hist[self.q_pos + 1..self.q_pos + PORT_TAPS];
        for ((&q, &lo), &hi) in recent.iter().rev().zip(&z_lo[1..]).zip(&z_hi[1..]) {
            load[0] += lo * q;
            load[1] += hi * q;
        }
        let p_port = (load[0] + w * (load[1] - load[0])).clamp(-2500.0, 2500.0);
        let immediate = z_lo[0] + w * (z_hi[0] - z_lo[0]);

        let q_out = match scene {
            Scene::VolcanoCaldera => unreachable!("volcano uses its split eruption source"),
            Scene::GorillaGrowl
            | Scene::GorillaNostrilGrunt
            | Scene::GorillaBelchGrunt
            | Scene::GorillaChestGrunt
            | Scene::GorillaHeavyBreath
            | Scene::ObsidianNostrilGrunt
            | Scene::ObsidianLavaGrowl
            | Scene::ObsidianHeavyThud => {
                // Biological pulse-register vocal fry + warm throat/nasal turbulence ringing 3D skull + flared nostrils + sacs!
                let phon = smooth01((vf.lung - 140.0) / 320.0);
                let fry_hz = ((vf.f0 / 5.1) / self.fry_period_mul).clamp(18.0, 42.0);
                self.fry_phase += TAU * fry_hz * h;
                if self.fry_phase >= TAU {
                    self.fry_phase -= TAU;
                    let tp = (1.0 + 0.26 * r1 + 0.14 * self.trem_slow).clamp(0.64, 1.50);
                    self.fry_period_mul = 0.20 * self.fry_period_mul + 0.80 * tp;
                    self.fry_amp_mul = (1.0 + 0.32 * r2).clamp(0.55, 1.45);
                    self.fry_oq = 0.21 + 0.03 * r3;
                }
                let pn = self.fry_phase / TAU;
                let pulse_s = if pn < self.fry_oq {
                    let u = pn / self.fry_oq;
                    let rise = 0.5 - 0.5 * (PI * u).cos();
                    let skew = (PI * u.powf(1.50)).sin().max(0.0);
                    rise * skew
                } else {
                    0.0
                };
                let target_gap = 0.0014 * phon * self.fry_amp_mul * pulse_s;
                self.fry_gap += (h / (h + 0.00009)) * (target_gap - self.fry_gap);
                let area = (0.030 * (self.fry_gap + 0.00016 * phon)).max(1e-9);
                let dp = (vf.lung - 0.18 * p_port).max(0.0);
                let q_m = orifice(
                    dp,
                    12.0 / area + 0.18 * immediate,
                    0.72 * RHO / (area * area),
                );
                let turb =
                    q_m.abs() * (0.72 * turb_core + 0.12 * turb_bite) * (0.40 + 0.90 * pulse_s);
                // Aerodynamic nasal snort/huff jet directly through the 3D flared-nostril tract!
                let snort_jet = if scene != Scene::GorillaGrowl && vf.saliva_mod > 0.01 {
                    0.0042 * vf.saliva_mod * (0.85 * turb_core + 0.45 * turb_bite)
                } else {
                    0.0
                };
                q_m + turb + snort_jet
            }
            Scene::HumanSinging | Scene::OperaAria => {
                // Clean, silky Liljencrants-Fant modal human glottis coupled to exact 3D FDTD p_port!
                let t = step as f64 * h;
                let opera = scene == Scene::OperaAria;
                let phon = smooth01((vf.lung - 90.0) / 260.0);
                let rate = if opera {
                    5.75 + 0.22 * (TAU * 0.61 * t).sin() + 0.11 * (TAU * 1.17 * t).sin()
                } else {
                    5.3 + 0.25 * (TAU * 0.73 * t).sin() + 0.13 * (TAU * 1.31 * t).sin()
                };
                self.vibrato_phase += TAU * rate * h;
                let vib = if opera {
                    vf.vf_engage * self.vibrato_phase.sin()
                } else {
                    0.013 * self.vibrato_phase.sin() * smooth01((t - 0.25) / 0.24)
                };
                let pitch = vf.f0 * (1.0 + vib + 0.0025 * self.trem_slow);
                self.modal_phase += TAU * pitch * h;
                if self.modal_phase >= TAU {
                    self.modal_phase -= TAU;
                }
                let pn = self.modal_phase / TAU;
                // Rosenberg-LF smooth asymmetric glottal area pulse:
                // OperaAria uses crisp LF closing phase (t_p=0.41, OQ=0.53 -> rich -12 dB/oct upper harmonics
                // that illuminate F1, F2, and F3 with laser clarity!) + glottal aspiration VOT through 3D tract!
                let g_pulse = if opera {
                    let oq = 0.54;
                    let tp = 0.42;
                    if pn < tp {
                        0.5 - 0.5 * (PI * pn / tp).cos()
                    } else if pn < oq {
                        0.5 + 0.5 * (PI * (pn - tp) / (oq - tp)).cos()
                    } else {
                        0.0
                    }
                } else {
                    let oq = 0.58;
                    if pn < oq {
                        let u = pn / oq;
                        let rise = 0.5 - 0.5 * (PI * u).cos();
                        let skew = (PI * u.powf(1.38)).sin().max(0.0);
                        rise * skew
                    } else {
                        0.0
                    }
                };
                let vib_amp = if opera {
                    1.0 + 0.06 * self.vibrato_phase.sin() * (vf.vf_engage / 0.028).clamp(0.0, 1.0)
                } else {
                    1.0
                };
                let area = (0.016 * (0.00007 + 0.00115 * phon * vib_amp * g_pulse)).max(1e-9);
                let dp = (vf.lung - 0.16 * p_port).max(0.0);
                let q_m = orifice(
                    dp,
                    12.0 / area + 0.16 * immediate,
                    0.72 * RHO / (area * area),
                );
                // Glottal aspiration VOT ([t] breath release!) flows directly through the 3D FDTD vocal tract!
                let vot_flow = if opera && vf.turb_gain > 0.001 {
                    0.00022 * vf.turb_gain * (0.45 * turb_core + 0.85 * turb_bite)
                } else {
                    0.0
                };
                q_m + q_m.abs() * 0.011 * turb_core + vot_flow
            }
            Scene::GorillaHoot
            | Scene::GorillaTitan
            | Scene::GorillaScreech
            | Scene::GorillaHuffBark
            | Scene::ObsidianCavernRoar => {
                let p_sub = vf.lung;
                let phon = smooth01((p_sub - 95.0) / 360.0);
                let jitter =
                    0.045 * self.trem_slow + (0.035 + 0.14 * vf.vf_engage) * self.trem_fast;
                let pitch = (vf.f0 * (1.0 + jitter)).clamp(65.0, 680.0);
                let len = 0.028;
                let d1 = 0.0045;
                let d2 = 0.0016;
                let m1 = 0.00038;
                let m2 = 0.24 * m1;
                let w = TAU * pitch;
                let k1 = m1 * w * w;
                let k2 = m2 * (1.18 * w).powi(2);
                let kc = 0.28 * k1;
                let zeta1 = 0.105;
                let zeta2 = zeta1 * 1.1;
                let r1_d = 2.0 * zeta1 * (m1 * k1).sqrt();
                let r2_d = 2.0 * zeta2 * (m2 * k2).sqrt();

                // Rest glottal half-width (adducted enough for clean modal self-oscillation on soft hoots & singing!)
                let x01 = 0.00028 * (1.02 - 0.50 * vf.adduct);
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
                let modal = if scene == Scene::GorillaHoot {
                    1.0 - smooth01(vf.vf_engage / 0.50)
                } else {
                    0.0
                };
                self.modal_phase = (self.modal_phase + TAU * pitch * h) % TAU;
                let opening = self.modal_phase / (TAU * 0.72);
                let modal_area =
                    2.0 * len * (0.000028 + 0.00057 * phon * (PI * opening.min(1.0)).sin().powi(2));
                // Opening hoots and the rough register share one loaded orifice.
                let area = a_min + modal * (modal_area - a_min);
                let a_eff =
                    1.0 / (1.0 / (area * area) + 0.65 * vf.vf_engage / (a_vf * a_vf)).sqrt();
                let p_drive = p_sub - 0.14 * p_port;
                let q_g = orifice(
                    p_drive,
                    10.0 / a_eff + 0.14 * immediate,
                    0.68 * RHO / (a_eff * a_eff),
                );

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
                let col_k = 2.8 - 1.9 * modal;
                let col1 = if x01 + self.x1 < 0.0 {
                    col_k * k1 * (x01 + self.x1)
                } else {
                    0.0
                };
                let col2 = if x02 + self.x2 < 0.0 {
                    col_k * k2 * (x02 + self.x2)
                } else {
                    0.0
                };
                let c_damp1 = if x01 + self.x1 < 0.0 {
                    2.2 * r1_d
                } else {
                    r1_d
                };
                let c_damp2 = if x02 + self.x2 < 0.0 {
                    2.2 * r2_d
                } else {
                    r2_d
                };

                let kick = 0.00014 * p_sub * r1 * phon;
                let f1 = p_1 * len * d1
                    - k1 * self.x1
                    - col1
                    - c_damp1 * self.v1
                    - kc * (self.x1 - self.x2)
                    + kick;
                let f2 = p_2 * len * d2
                    - k2 * self.x2
                    - col2
                    - c_damp2 * self.v2
                    - kc * (self.x2 - self.x1);

                // Symplectic Euler (ultra-stable at 96 kHz, h = 10.4 us!)
                self.v1 = (self.v1 + h * f1 / m1).clamp(-2.5, 2.5);
                self.x1 = (self.x1 + h * self.v1).clamp(-0.003, 0.006);
                self.v2 = (self.v2 + h * f2 / m2).clamp(-2.5, 2.5);
                self.x2 = (self.x2 + h * self.v2).clamp(-0.003, 0.006);

                // False (ventricular) fold chaotic nonlinear oscillator (driven by glottal jet pressure!)
                if vf.vf_engage > 0.02 {
                    let mf = 0.00145;
                    // Irrational subharmonic ratio (~0.41 * f0) -> authentic primate period-doubling & deterministic chaos!
                    let wf = TAU * (0.41 * pitch * (1.0 + 0.14 * self.trem_slow));
                    let kf = mf * wf * wf;
                    let rf = 2.0 * (0.14 - 0.05 * vf.vf_engage) * (mf * kf).sqrt();
                    let p_jet_vf = 0.5 * RHO * (q_g / a_vf).powi(2);
                    let f_aero_vf = (0.38 * p_sub - 1.15 * p_jet_vf) * len * 0.0065 * vf.vf_engage;
                    let col_f = if xf_rest + self.xf < 0.0 {
                        4.0 * kf * (xf_rest + self.xf)
                    } else {
                        0.0
                    };
                    let ff = f_aero_vf - kf * self.xf - col_f - rf * self.vf
                        + 0.0004 * p_sub * self.trem_fast;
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
                let bite = if scene == Scene::GorillaTitan {
                    0.09
                } else {
                    0.20
                };
                let turb_sig = (1.0 - bite) * turb_core + bite * turb_bite;
                let q_turb =
                    q_g.abs() * vf.turb_gain * (0.22 + 0.88 * re_gate) * wet_mod * turb_sig;
                let breath_pressure = if scene == Scene::GorillaHoot {
                    smooth01(p_sub / 100.0) * (1.0 - smooth01((p_sub - 100.0) / 160.0))
                } else {
                    0.0
                };
                let q_asp = (0.00009 * phon * (1.0 - modal) * (1.0 - 0.5 * vf.vf_engage)
                    + 0.000014 * breath_pressure)
                    * turb_core;
                q_g + q_turb + q_asp
            }
        };

        self.q_hist[self.q_pos] = q_out;
        self.q_hist[self.q_pos + PORT_TAPS] = q_out;
        self.q_pos = (self.q_pos + 1) % PORT_TAPS;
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
                let tgt = if v >= 0.0 {
                    [255.0, 128.0, 46.0]
                } else {
                    [48.0, 188.0, 248.0]
                };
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
        (
            "stdlib/audio/bio/gorilla_roar_3d.loft",
            "bio::gorilla_roar_3d",
            "gorilla_roar_3d",
        ),
        (
            "stdlib/audio/bio/human_singing_3d.loft",
            "bio::human_singing_3d",
            "human_singing_3d",
        ),
        (
            "stdlib/audio/geo/volcano_caldera_3d.loft",
            "geo::volcano_caldera_3d",
            "volcano_caldera_3d",
        ),
    ];
    let mut compiled_schedules = Vec::new();
    for (rel, mod_path, sched_name) in loft_schedules {
        let entry = root.join(format!("out/_verify_{sched_name}.loft"));
        let text = format!(
            "use stdlib::audio::{mod_path}::{{{sched_name}}}\nschedule Main {{ {sched_name}() }}\n"
        );
        let src = Graph::text(&root, &entry, &text);
        let (program, _, compiled) = loft_passes::compile(&src, &[]).map_err(|d| d.render(&src))?;
        let b = bundle::lower(&program, &compiled, (1, 1), |_, _| vec![0; 256])?;
        let loop_info = b.passes.iter().find_map(|p| match &p.run {
            PassRun::PassLoop {
                max_iters, body, ..
            } => Some((*max_iters, body.len())),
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
    let linked_anatomies = [
        ("fdtd3d+gorilla+voxelizer", &g_anat),
        ("fdtd3d+human+voxelizer", &h_anat),
        ("fdtd3d+volcano+voxelizer", &v_anat),
    ];
    let mut validated = Vec::new();
    for (name, anatomy) in linked_anatomies {
        validate_wgsl(
            name,
            &[fdtd.as_str(), anatomy.as_str(), vox.as_str()].join("\n"),
        )?;
        validated.push(name);
    }
    validate_wgsl("primate_source_3d", &src_wgsl)?;
    validated.push("primate_source_3d");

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
            "wgsl_naga_validated": validated
        }))?
    );
    if !pass {
        return Err("verify-loft gate failed".into());
    }
    Ok(())
}

// ---------- Mode 2: Render the baked receiver paths ----------

#[derive(Clone, Copy, Default)]
struct Complex(f64, f64);

impl Add for Complex {
    type Output = Self;
    fn add(self, rhs: Self) -> Self {
        Self(self.0 + rhs.0, self.1 + rhs.1)
    }
}

impl Sub for Complex {
    type Output = Self;
    fn sub(self, rhs: Self) -> Self {
        Self(self.0 - rhs.0, self.1 - rhs.1)
    }
}

impl Mul for Complex {
    type Output = Self;
    fn mul(self, rhs: Self) -> Self {
        Self(
            self.0 * rhs.0 - self.1 * rhs.1,
            self.0 * rhs.1 + self.1 * rhs.0,
        )
    }
}

struct Fft {
    roots: Vec<Complex>,
    reverse: Vec<usize>,
}

impl Fft {
    fn new(n: usize) -> Self {
        Self {
            roots: (0..n / 2)
                .map(|k| {
                    let (sin, cos) = (-TAU * k as f64 / n as f64).sin_cos();
                    Complex(cos, sin)
                })
                .collect(),
            reverse: (0..n)
                .map(|i| i.reverse_bits() >> (usize::BITS - n.ilog2()))
                .collect(),
        }
    }

    fn apply(&self, data: &mut [Complex], inverse: bool) {
        let n = data.len();
        for (i, &j) in self.reverse.iter().enumerate() {
            if j > i {
                data.swap(i, j);
            }
        }
        for order in 1..=n.ilog2() {
            let width = 1 << order;
            let half = width / 2;
            for block in data.chunks_exact_mut(width) {
                let (low, high) = block.split_at_mut(half);
                for (i, (a, b)) in low.iter_mut().zip(high).enumerate() {
                    let Complex(re, im) = self.roots[i * (n / width)];
                    let t = *b * Complex(re, if inverse { -im } else { im });
                    (*a, *b) = (*a + t, *a - t);
                }
            }
        }
    }
}

fn convolve_poses(q: &[f64], poses: &[PoseGreens3D], channels: usize) -> Vec<Vec<f64>> {
    let ir_len = poses[0].receivers[0].len();
    let nfft = (ir_len * 2).next_power_of_two();
    let block = nfft / 2;
    let fft = Fft::new(nfft);
    let mut kernels = Vec::new();
    for pose in poses {
        for ir in &pose.receivers[..channels] {
            let mut spectrum = vec![Complex::default(); nfft];
            for (bin, &tap) in spectrum.iter_mut().zip(ir) {
                bin.0 = tap;
            }
            fft.apply(&mut spectrum, false);
            kernels.push(spectrum);
        }
    }

    let mut result = vec![vec![0.0; q.len() + ir_len - 1]; kernels.len()];
    let mut signal = vec![Complex::default(); nfft];
    let mut buffer = signal.clone();
    for (index, chunk) in q.chunks(block).enumerate() {
        signal.fill(Complex::default());
        for (bin, &sample) in signal.iter_mut().zip(chunk) {
            bin.0 = sample;
        }
        fft.apply(&mut signal, false);
        let start = index * block;
        for (out, kernel) in result.iter_mut().zip(&kernels) {
            for ((dst, &x), &h) in buffer.iter_mut().zip(&signal).zip(kernel) {
                *dst = x * h;
            }
            fft.apply(&mut buffer, true);
            let count = chunk.len() + ir_len - 1;
            for (dst, x) in out[start..start + count].iter_mut().zip(&buffer) {
                *dst += x.0 / nfft as f64;
            }
        }
    }
    result
}

fn fractional_sample(x: &[f64], i: usize, offset: f64) -> f64 {
    let pos = i as f64 + offset;
    if pos < 0.0 {
        return 0.0;
    }
    let j = pos as usize;
    let a = x.get(j).copied().unwrap_or(0.0);
    let b = x.get(j + 1).copied().unwrap_or(0.0);
    a + (b - a) * (pos - j as f64)
}

#[derive(Clone, Copy)]
struct Butterworth {
    b: [f64; 3],
    a: [f64; 2],
    state: [f64; 2],
}

impl Butterworth {
    fn new(hz: f64, high_pass: bool) -> Self {
        let k = (PI * hz / OUT_RATE as f64).tan();
        let norm = 1.0 / (1.0 + 2.0_f64.sqrt() * k + k * k);
        let b = if high_pass {
            [1.0, -2.0, 1.0]
        } else {
            [k * k, 2.0 * k * k, k * k]
        };
        Self {
            b: b.map(|b| b * norm),
            a: [
                2.0 * (k * k - 1.0) * norm,
                (1.0 - 2.0_f64.sqrt() * k + k * k) * norm,
            ],
            state: [0.0; 2],
        }
    }

    fn step(&mut self, x: f64) -> f64 {
        let y = self.b[0] * x + self.state[0];
        self.state = [
            self.b[1] * x + self.state[1] - self.a[0] * y,
            self.b[2] * x - self.a[1] * y,
        ];
        y
    }
}

fn rms(samples: impl Iterator<Item = f64>, count: usize) -> f64 {
    (samples.map(|v| v * v).sum::<f64>() / count.max(1) as f64).sqrt()
}

/// RBJ peaking biquad for epilaryngeal Singer's Formant ring (~2.85 kHz, Sundberg).
#[derive(Clone, Copy)]
struct PeakingBq {
    b: [f64; 3],
    a: [f64; 2],
    state: [f64; 2],
}

impl PeakingBq {
    fn new(hz: f64, q: f64, gain_db: f64) -> Self {
        let a_lin = 10.0_f64.powf(gain_db / 40.0);
        let w0 = TAU * hz / OUT_RATE as f64;
        let alpha = w0.sin() / (2.0 * q);
        let cos_w0 = w0.cos();
        let a0 = 1.0 + alpha / a_lin;
        Self {
            b: [
                (1.0 + alpha * a_lin) / a0,
                (-2.0 * cos_w0) / a0,
                (1.0 - alpha * a_lin) / a0,
            ],
            a: [(-2.0 * cos_w0) / a0, (1.0 - alpha / a_lin) / a0],
            state: [0.0; 2],
        }
    }

    fn step(&mut self, x: f64) -> f64 {
        let y = self.b[0] * x + self.state[0];
        self.state = [
            self.b[1] * x + self.state[1] - self.a[0] * y,
            self.b[2] * x - self.a[1] * y,
        ];
        y
    }
}

/// Lush 4-line Hadamard stereo FDN simulating an Italian opera house (~1.75 s warm hall decay).
struct OperaHall {
    bufs: [Vec<f64>; 4],
    pos: [usize; 4],
    lp: [f64; 4],
    er_buf: Vec<f64>,
    er_pos: usize,
    damp_a: f64,
    fb: f64,
}

impl OperaHall {
    fn new() -> Self {
        let lens = [1777, 2543, 3407, 4273];
        let damp_a = (-TAU * 4200.0 / OUT_RATE as f64).exp();
        Self {
            bufs: lens.map(|n| vec![0.0; n]),
            pos: [0; 4],
            lp: [0.0; 4],
            er_buf: vec![0.0; 2400],
            er_pos: 0,
            damp_a,
            fb: 0.815,
        }
    }

    fn step(&mut self, mono: f64) -> [f64; 2] {
        // Early balcony reflections (21 ms L, 29 ms R)
        let n_er = self.er_buf.len();
        let er_l = self.er_buf[(self.er_pos + n_er - 1008) % n_er];
        let er_r = self.er_buf[(self.er_pos + n_er - 1392) % n_er];
        self.er_buf[self.er_pos] = mono;
        self.er_pos = (self.er_pos + 1) % n_er;

        let mut r = [0.0; 4];
        for i in 0..4 {
            let raw = self.bufs[i][self.pos[i]];
            self.lp[i] = (1.0 - self.damp_a) * raw + self.damp_a * self.lp[i];
            r[i] = self.lp[i];
        }
        // Orthogonal Hadamard matrix H4 / 2 (unitary -> strictly passive for |fb| < 1)
        let h0 = 0.5 * (r[0] + r[1] + r[2] + r[3]);
        let h1 = 0.5 * (r[0] - r[1] + r[2] - r[3]);
        let h2 = 0.5 * (r[0] + r[1] - r[2] - r[3]);
        let h3 = 0.5 * (r[0] - r[1] - r[2] + r[3]);
        let mixed = [h0, h1, h2, h3];
        let inject = [0.55, -0.50, 0.45, -0.42];
        for i in 0..4 {
            self.bufs[i][self.pos[i]] = inject[i] * mono + self.fb * mixed[i];
            self.pos[i] = (self.pos[i] + 1) % self.bufs[i].len();
        }
        let tail_l = 0.42 * (r[0] + 0.72 * r[2]) + 0.24 * er_l;
        let tail_r = 0.42 * (r[1] + 0.72 * r[3]) + 0.24 * er_r;
        // Blend 25% common hall sum so stereo image is lush while keeping mono-fold comb notch < 1.5 dB!
        let common = 0.5 * (tail_l + tail_r);
        [0.75 * tail_l + 0.25 * common, 0.75 * tail_r + 0.25 * common]
    }
}

/// Hard-walled basalt/obsidian stone cavern FDN (~1.35 s resonant stone chamber + crisp basalt early slaps).
struct ObsidianCavern {
    bufs: [Vec<f64>; 4],
    pos: [usize; 4],
    lp: [f64; 4],
    er_buf: Vec<f64>,
    er_pos: usize,
    damp_a: f64,
    fb: f64,
}

impl ObsidianCavern {
    fn new() -> Self {
        let lens = [1093, 1627, 2281, 3011];
        let damp_a = (-TAU * 3100.0 / OUT_RATE as f64).exp();
        Self {
            bufs: lens.map(|n| vec![0.0; n]),
            pos: [0; 4],
            lp: [0.0; 4],
            er_buf: vec![0.0; 2400],
            er_pos: 0,
            damp_a,
            fb: 0.77,
        }
    }

    fn step(&mut self, mono: f64) -> [f64; 2] {
        // Hard vitreous basalt wall slaps at 13 ms, 23 ms, 37 ms
        let n_er = self.er_buf.len();
        let er1 = self.er_buf[(self.er_pos + n_er - 624) % n_er];
        let er2 = self.er_buf[(self.er_pos + n_er - 1104) % n_er];
        let er3 = self.er_buf[(self.er_pos + n_er - 1776) % n_er];
        self.er_buf[self.er_pos] = mono;
        self.er_pos = (self.er_pos + 1) % n_er;

        let mut r = [0.0; 4];
        for i in 0..4 {
            let raw = self.bufs[i][self.pos[i]];
            self.lp[i] = (1.0 - self.damp_a) * raw + self.damp_a * self.lp[i];
            r[i] = self.lp[i];
        }
        let h0 = 0.5 * (r[0] + r[1] + r[2] + r[3]);
        let h1 = 0.5 * (r[0] - r[1] + r[2] - r[3]);
        let h2 = 0.5 * (r[0] + r[1] - r[2] - r[3]);
        let h3 = 0.5 * (r[0] - r[1] - r[2] + r[3]);
        let mixed = [h0, h1, h2, h3];
        let inject = [0.54, -0.48, 0.46, -0.44];
        for i in 0..4 {
            self.bufs[i][self.pos[i]] = inject[i] * mono + self.fb * mixed[i];
            self.pos[i] = (self.pos[i] + 1) % self.bufs[i].len();
        }
        let tail_l = 0.40 * (r[0] + 0.75 * r[2]) + 0.30 * er1 + 0.16 * er3;
        let tail_r = 0.40 * (r[1] + 0.75 * r[3]) + 0.30 * er2 - 0.14 * er3;
        let common = 0.5 * (tail_l + tail_r);
        [0.72 * tail_l + 0.28 * common, 0.72 * tail_r + 0.28 * common]
    }
}

/// Physical molten magma bubble pops + vitreous obsidian plate thermal crackles (100% bounded slew!).
struct MagmaThroat {
    // 4 overlapping viscous magma bubble resonators (upward-chirping damped modes, 70-210 Hz!)
    bub_y: [f64; 4],
    bub_v: [f64; 4],
    bub_w: [f64; 4],
    bub_d: [f64; 4],
    bub_slot: usize,
    // 2 obsidian glass crackle resonators (1.2-3.4 kHz crystalline stone fracture ticks)
    crk_y: [f64; 2],
    crk_v: [f64; 2],
    crk_w: [f64; 2],
    crk_d: [f64; 2],
    crk_slot: usize,
}

impl Default for MagmaThroat {
    fn default() -> Self {
        Self {
            bub_y: [0.0; 4],
            bub_v: [0.0; 4],
            bub_w: [TAU * 110.0; 4],
            bub_d: [18.0; 4],
            bub_slot: 0,
            crk_y: [0.0; 2],
            crk_v: [0.0; 2],
            crk_w: [TAU * 1850.0; 2],
            crk_d: [220.0; 2],
            crk_slot: 0,
        }
    }
}

impl MagmaThroat {
    fn step(&mut self, n: usize, bub_rate: f64, crk_rate: f64) -> (f64, f64) {
        let dt = 1.0 / OUT_RATE as f64;
        let u1 = 0.5 + 0.5 * hash_f64((n as u32).wrapping_mul(19).wrapping_add(73));
        let u2 = 0.5 + 0.5 * hash_f64((n as u32).wrapping_mul(29).wrapping_add(199));
        let u3 = 0.5 + 0.5 * hash_f64((n as u32).wrapping_mul(37).wrapping_add(401));
        if u1 < bub_rate * dt {
            let s = self.bub_slot;
            self.bub_slot = (self.bub_slot + 1) % 4;
            let hz = 74.0 + 135.0 * u2 * u2;
            self.bub_w[s] = TAU * hz;
            self.bub_d[s] = 28.0 + 42.0 * u3;
            self.bub_v[s] += (0.55 + 0.65 * u3) * self.bub_w[s];
        }
        if u2 < crk_rate * dt && u1 > 0.2 {
            let s = self.crk_slot;
            self.crk_slot = (self.crk_slot + 1) % 2;
            // Heavy dull basalt stone shift/grind (260-640 Hz) — THUD & weight, ZERO brittle glass clack!
            let hz = 260.0 + 380.0 * u3;
            self.crk_w[s] = TAU * hz;
            self.crk_d[s] = 95.0 + 140.0 * u1;
            self.crk_v[s] += (0.22 + 0.28 * u1) * self.crk_w[s];
        }
        let mut bub = 0.0;
        for i in 0..4 {
            // Slight upward pitch chirp as viscous magma bubble rises and bursts (Minnaert physics!)
            self.bub_w[i] *= 1.0 + 0.35 * dt;
            let a = -self.bub_w[i] * self.bub_w[i] * self.bub_y[i] - self.bub_d[i] * self.bub_v[i];
            self.bub_v[i] += a * dt;
            self.bub_y[i] += self.bub_v[i] * dt;
            bub += self.bub_y[i];
        }
        let mut crk = 0.0;
        for i in 0..2 {
            let a = -self.crk_w[i] * self.crk_w[i] * self.crk_y[i] - self.crk_d[i] * self.crk_v[i];
            self.crk_v[i] += a * dt;
            self.crk_y[i] += self.crk_v[i] * dt;
            crk += self.crk_y[i];
        }
        (bub, crk)
    }
}

fn render_3d_scene(
    scene: Scene,
    duration: f64,
    wav_path: &Path,
    slice_path: &Path,
    signals_path: Option<&Path>,
) -> Result<()> {
    if !duration.is_finite() || duration < 1.0 / OUT_RATE as f64 {
        return Err("the render needs a finite duration of at least one output sample".into());
    }
    let started = Instant::now();
    let volcano = scene == Scene::VolcanoCaldera;
    let opera = scene == Scene::OperaAria;
    let obsidian = matches!(
        scene,
        Scene::ObsidianNostrilGrunt
            | Scene::ObsidianLavaGrowl
            | Scene::ObsidianCavernRoar
            | Scene::ObsidianHeavyThud
    );
    let human = matches!(scene, Scene::HumanSinging | Scene::OperaAria);
    let (grid, wall_sigma, ir_steps) = match scene {
        Scene::VolcanoCaldera => (Grid::checked([60, 56, 84], 0.12, 16_000)?, 65.0, 1920),
        Scene::HumanSinging | Scene::OperaAria => {
            (Grid::checked([64, 56, 84], 0.005, 120_000)?, 190.0, 3840)
        }
        // Obsidian Gorilla: 1.25x physically larger colossal skull (dx=8 mm @ 76.8 kHz) + hard basalt walls (sigma=68)!
        Scene::ObsidianNostrilGrunt
        | Scene::ObsidianLavaGrowl
        | Scene::ObsidianCavernRoar
        | Scene::ObsidianHeavyThud => (Grid::checked([60, 56, 84], 0.0080, 76_800)?, 68.0, 3072),
        _ => (Grid::checked([60, 56, 84], 0.0064, 96_000)?, 320.0, 3072),
    };

    let pose_defs: &[(f32, f32)] = match scene {
        Scene::HumanSinging => &[(0.0, 0.0), (1.0, 0.0), (2.0, 0.0)],
        // OperaAria: 0=/a/, 1=/e/, 2=/i/, 3=/u/, 4=/m/ (lips sealed), 5=/n/ (alveolar seal)
        Scene::OperaAria => &[
            (0.0, 0.0),
            (3.0, 0.0),
            (1.0, 0.0),
            (4.0, 0.0),
            (5.0, 1.0),
            (6.0, 1.0),
        ],
        Scene::VolcanoCaldera => &[(1.0, 0.85)],
        Scene::GorillaGrowl => &[(0.15, 2.6), (0.42, 2.6), (0.72, 2.6)],
        Scene::GorillaNostrilGrunt => &[(-1.0, 2.8), (-0.6, 2.8), (-0.2, 2.8)],
        Scene::GorillaBelchGrunt => &[(-0.5, 3.0), (0.14, 3.0), (0.34, 3.0)],
        Scene::GorillaHuffBark => &[(-1.0, 2.4), (0.28, 2.4), (0.96, 2.4)],
        Scene::GorillaChestGrunt => &[(-1.0, 3.6), (-0.6, 3.6), (-0.3, 3.6)],
        Scene::GorillaHeavyBreath => &[(-1.0, 3.0), (-0.2, 3.0), (0.22, 3.0)],
        Scene::ObsidianNostrilGrunt => &[(-1.0, 3.8), (-0.6, 3.8), (-0.2, 3.8)],
        Scene::ObsidianLavaGrowl => &[(-0.5, 4.0), (0.12, 4.0), (0.38, 4.0)],
        Scene::ObsidianCavernRoar => &[(-1.0, 3.4), (0.30, 3.4), (0.96, 3.4)],
        Scene::ObsidianHeavyThud => &[(-1.0, 4.2), (-0.6, 4.2), (-0.3, 4.2)],
        Scene::GorillaScreech => &[(0.55, 0.9), (0.78, 0.9), (0.98, 0.9)],
        Scene::GorillaTitan => &[(0.40, 2.6), (0.72, 2.6), (0.98, 2.6)],
        Scene::GorillaHoot => &[(0.12, 2.6), (0.48, 2.6), (0.96, 2.6)],
    };
    let slice_idx = if opera { 0 } else { pose_defs.len() - 1 };
    let bake_pose = |i: usize| {
        let (coordinate, aux) = pose_defs[i];
        solve_pose_3d_fdtd(
            scene,
            grid,
            coordinate,
            aux,
            wall_sigma,
            ir_steps,
            i == slice_idx,
        )
        .map_err(|error| error.to_string())
    };
    let poses = if pose_defs.len() == 1 {
        vec![bake_pose(0)?]
    } else if pose_defs.len() == 6 {
        // Bake 6 operatic 3D phoneme poses across 3 workers (preserves pose index order 0..6).
        std::thread::scope(|scope| -> Result<Vec<PoseGreens3D>> {
            let h01 = scope.spawn(|| -> std::result::Result<Vec<PoseGreens3D>, String> {
                Ok(vec![bake_pose(0)?, bake_pose(1)?])
            });
            let h23 = scope.spawn(|| -> std::result::Result<Vec<PoseGreens3D>, String> {
                Ok(vec![bake_pose(2)?, bake_pose(3)?])
            });
            let p4 = bake_pose(4)?;
            let p5 = bake_pose(5)?;
            let mut out = h01.join().map_err(|_| "FDTD pose worker panicked")??;
            out.extend(h23.join().map_err(|_| "FDTD pose worker panicked")??);
            out.push(p4);
            out.push(p5);
            Ok(out)
        })?
    } else {
        // Independent pose fields fit on two CPU workers. Preserve knot order
        // and propagate connectivity failures before any source is rendered.
        std::thread::scope(|scope| -> Result<Vec<PoseGreens3D>> {
            let first = scope.spawn(|| bake_pose(0));
            let middle = bake_pose(1)?;
            let last = bake_pose(2)?;
            let first = first.join().map_err(|_| "FDTD pose worker panicked")??;
            Ok(vec![first, middle, last])
        })?
    };
    let fdtd_wall_s = started.elapsed().as_secs_f64();

    let n_out = (duration * OUT_RATE as f64).round() as usize;
    let mut surface = Vec::new();
    let mut conduit_hi = Vec::new();
    let mut event_controls = Vec::new();
    let q_48 = if volcano {
        let mut source =
            loft_audio::voices::volcano::Volcano::new(OUT_RATE as f64, 340_000.0, 0.0010)?;
        let mut integral = 0.0;
        let leak = (-TAU * 17.0 / OUT_RATE as f64).exp();
        // Complementary crossover at 550 Hz: <= 550 Hz runs through the 12 cm / 16 kHz 3D FDTD
        // basalt caldera (exact 3D low-freq rim diffraction, zero dispersion!), while > 550 Hz
        // Euler shock cracks & supersonic plume + atmospheric 2.2 kHz crust pops travel at the
        // matched 3D crater arrival delay through the caldera canyon Space!
        let mut xover_lp = Butterworth::new(550.0, false);
        let mut plume_atm = Butterworth::new(2600.0, false);
        let mut crust_atm = Butterworth::new(2200.0, false);
        let mut q = Vec::with_capacity(n_out);
        for i in 0..n_out {
            let (conduit, crust, signal, _) =
                source.step_split(i as f64 / OUT_RATE as f64, i as f64 / n_out as f64);
            let lo = xover_lp.step(conduit);
            let hi = plume_atm.step(conduit - lo);
            integral = leak * integral + lo / OUT_RATE as f64;
            q.push(integral);
            conduit_hi.push(hi);
            surface.push(crust_atm.step(crust));
            event_controls.push(signal);
        }
        q
    } else {
        let mut larynx = AeroLarynx::default();
        let n_micro = (n_out * grid.rate).div_ceil(OUT_RATE);
        let q = (0..n_micro)
            .map(|step| {
                let progress = step as f64 / n_micro as f64;
                let frame = voice_frame(scene, progress);
                let (lo, hi, w) = if opera {
                    let cue = opera_cue(progress * duration);
                    (cue.pose_lo, cue.pose_hi, cue.blend)
                } else {
                    pose_pair(&poses, frame.jaw)
                };
                larynx.step(
                    scene,
                    step,
                    grid.h(),
                    &frame,
                    &poses[lo].z_port,
                    &poses[hi].z_port,
                    w,
                )
            })
            .collect::<Vec<_>>();
        RateConverter {
            from: grid.rate,
            to: OUT_RATE,
        }
        .apply(&q)
    };
    let channels = if volcano || human { 2 } else { 3 };
    let convolved = convolve_poses(&q_48, &poses, channels);
    let skin_gain = match scene {
        Scene::GorillaGrowl => 0.28,
        Scene::GorillaNostrilGrunt => 0.34,
        Scene::GorillaBelchGrunt => 0.32,
        Scene::GorillaHuffBark => 0.26,
        Scene::GorillaChestGrunt => 0.62,
        Scene::GorillaHeavyBreath => 0.40,
        Scene::ObsidianNostrilGrunt => 0.36,
        Scene::ObsidianLavaGrowl => 0.42,
        Scene::ObsidianCavernRoar => 0.34,
        Scene::ObsidianHeavyThud => 0.48,
        Scene::GorillaTitan => 0.40,
        Scene::GorillaScreech => 0.025,
        Scene::GorillaHoot => 0.16,
        _ => 0.0,
    };
    let mut chest_hp = Butterworth::new(if obsidian { 45.0 } else { 135.0 }, true);
    let mut chest_lp = Butterworth::new(380.0, false);
    let hp_hz = match scene {
        Scene::GorillaGrowl => 95.0,
        Scene::GorillaNostrilGrunt
        | Scene::GorillaBelchGrunt
        | Scene::GorillaChestGrunt
        | Scene::GorillaHeavyBreath => 65.0,
        Scene::ObsidianNostrilGrunt
        | Scene::ObsidianLavaGrowl
        | Scene::ObsidianCavernRoar
        | Scene::ObsidianHeavyThud => 32.0,
        Scene::VolcanoCaldera => 43.0,
        _ => 18.0,
    };
    let mut ac = [Butterworth::new(hp_hz, true); 2];
    let mut radiation = [Butterworth::new(
        match scene {
            Scene::GorillaHoot => 1900.0,
            Scene::GorillaTitan => 1175.0,
            Scene::GorillaScreech => 1850.0,
            Scene::GorillaGrowl => 365.0,
            Scene::GorillaNostrilGrunt => 1350.0,
            Scene::GorillaBelchGrunt => 680.0,
            Scene::GorillaHuffBark => 1650.0,
            Scene::GorillaChestGrunt => 540.0,
            Scene::GorillaHeavyBreath => 1150.0,
            Scene::ObsidianNostrilGrunt => 1650.0,
            Scene::ObsidianLavaGrowl => 1450.0,
            Scene::ObsidianCavernRoar => 1850.0,
            Scene::ObsidianHeavyThud => 950.0,
            Scene::HumanSinging => 4050.0,
            Scene::OperaAria => 5400.0,
            Scene::VolcanoCaldera => 2600.0,
        },
        false,
    ); 2];
    let mut human_air_loss = [Butterworth::new(4050.0, false); 2];
    let mut singers_ring = [PeakingBq::new(2800.0, 3.0, 2.5); 2];
    // Warm dense basalt body ring (290 Hz & 620 Hz -> heavy stone mass, ZERO thin tinny clack!)
    let mut stone_ring_a = [PeakingBq::new(290.0, 3.2, 3.4); 2];
    let mut stone_ring_b = [PeakingBq::new(620.0, 4.0, 2.2); 2];
    let mut magma = MagmaThroat::default();
    let mut sib_hp = Butterworth::new(4800.0, true);
    let mut sib_lp = Butterworth::new(7600.0, false);
    let mut tburst_hp = Butterworth::new(2800.0, true);
    let mut tburst_lp = Butterworth::new(5600.0, false);
    let mut bburst_hp = Butterworth::new(420.0, true);
    let mut bburst_lp = Butterworth::new(1650.0, false);
    let mut snort_hp = Butterworth::new(380.0, true);
    let mut snort_lp = Butterworth::new(1950.0, false);
    let mut breath_air_hp = Butterworth::new(190.0, true);
    let mut breath_air_lp = Butterworth::new(1050.0, false);
    let mut steam_hp = Butterworth::new(420.0, true);
    let mut steam_lp = Butterworth::new(1950.0, false);
    let mut thud_lp = Butterworth::new(185.0, false);
    let mut rounded_lips = [Butterworth::new(1030.0, false); 2];
    let mut growl_wall = [Butterworth::new(119.0, true); 2];
    let mut chest_frames = Vec::with_capacity(n_out);
    let mut oral_frames = Vec::with_capacity(n_out);
    let mut raw_stereo = Vec::with_capacity(n_out);

    for n in 0..n_out {
        let progress = n as f64 / n_out as f64;
        let t_s = n as f64 / OUT_RATE as f64;
        let (lo, hi, w) = if volcano {
            (0, 0, 0.0)
        } else if opera {
            let cue = opera_cue(t_s);
            (cue.pose_lo, cue.pose_hi, cue.blend)
        } else {
            pose_pair(&poses, voice_frame(scene, progress).jaw)
        };
        let sample = |ch: usize| {
            let a = &convolved[channels * lo + ch];
            if lo == hi {
                return a[n];
            }
            let b = &convolved[channels * hi + ch];
            let delta = poses[hi].arrival[ch] as f64 - poses[lo].arrival[ch] as f64;
            let low = fractional_sample(a, n, -delta * w);
            let high = fractional_sample(b, n, delta * (1.0 - w));
            low + (high - low) * w
        };
        let chest = if channels == 3 {
            let weight = if scene == Scene::GorillaHoot {
                0.18 + 0.82 * smooth01((progress - 0.46) / 0.11)
            } else {
                1.0
            };
            weight * skin_gain * chest_lp.step(chest_hp.step(sample(2)))
        } else {
            0.0
        };
        let oral: [f64; 2] = std::array::from_fn(|ch| {
            let mouth = sample(ch);
            if scene == Scene::GorillaHoot {
                let rounded = rounded_lips[ch].step(mouth);
                let narrow = 1.0 - smooth01((progress - 0.46) / 0.10);
                mouth + narrow * (rounded - mouth)
            } else {
                mouth
            }
        });
        oral_frames.push(0.5 * (oral[0] + oral[1]));
        chest_frames.push(chest);
        let (opera_cons, opera_ring) = if opera {
            let cue = opera_cue(t_s);
            let n1 = hash_f64((n as u32).wrapping_mul(7).wrapping_add(131));
            let n2 = hash_f64((n as u32).wrapping_mul(11).wrapping_add(271));
            let n3 = hash_f64((n as u32).wrapping_mul(17).wrapping_add(419));
            let sib = 3.2 * cue.sibilance * sib_lp.step(sib_hp.step(n1));
            let tb = 0.85 * cue.t_burst * tburst_lp.step(tburst_hp.step(n2));
            let bb = 2.2 * cue.b_burst * bburst_lp.step(bburst_hp.step(n3));
            (sib + tb + bb, cue.ring_gain)
        } else if matches!(
            scene,
            Scene::GorillaNostrilGrunt | Scene::GorillaHuffBark | Scene::GorillaChestGrunt
        ) {
            let vf = voice_frame(scene, progress);
            let n1 = hash_f64((n as u32).wrapping_mul(13).wrapping_add(311));
            // Alar nostril air-blast hiss/chuff when nostrils flare (only during snort/huff!)
            let snort_puff = if vf.jaw < -0.1 && vf.saliva_mod > 0.02 {
                1.45 * vf.saliva_mod * snort_lp.step(snort_hp.step(n1))
            } else {
                0.0
            };
            (snort_puff, 0.0)
        } else if scene == Scene::GorillaHeavyBreath {
            let vf = voice_frame(scene, progress);
            let n1 = hash_f64((n as u32).wrapping_mul(13).wrapping_add(311));
            // Warm heavy pharyngeal + flared-nostril airflow (190-1050 Hz, zero thin high hiss!)
            let air = 2.4 * vf.saliva_mod * breath_air_lp.step(breath_air_hp.step(n1));
            (air, 0.0)
        } else if obsidian {
            let vf = voice_frame(scene, progress);
            let n1 = hash_f64((n as u32).wrapping_mul(13).wrapping_add(311));
            let n2 = hash_f64((n as u32).wrapping_mul(23).wrapping_add(577));
            let active = (vf.lung / 2000.0).clamp(0.0, 1.0);
            let (bub_rate, crk_rate, bub_gain, crk_gain) = match scene {
                Scene::ObsidianLavaGrowl => (14.0 * active + 2.5 * smooth01((0.90 - progress) / 0.12), 8.0 * active + 1.5, 3.6, 1.0),
                Scene::ObsidianNostrilGrunt => (5.5 * active, 5.0 * active + 10.0 * vf.saliva_mod, 1.9, 1.0),
                Scene::ObsidianCavernRoar => {
                    let jaw_shift = pulse(progress, 0.32, 0.35, 0.39);
                    (6.5 * active, 4.0 * active + 35.0 * jaw_shift, 2.0, 1.3)
                }
                Scene::ObsidianHeavyThud => (4.5 * active, 5.0 * active, 1.5, 0.9),
                _ => (0.0, 0.0, 0.0, 0.0),
            };
            let (bub, crk) = magma.step(n, bub_rate, crk_rate);
            let steam_jet = if vf.jaw < -0.1 && vf.saliva_mod > 0.02 {
                1.7 * vf.saliva_mod * steam_lp.step(steam_hp.step(n1))
            } else {
                0.0
            };
            // Colossal seismic basalt THUDs (42-88 Hz ground/chest-slam thump, <1.5% >1.5 kHz -> pure weight, ZERO clack!)
            let thud = if scene == Scene::ObsidianHeavyThud {
                let mut sum = 0.0;
                // 3 heavy footsteps (0.35, 1.15, 1.95 s) + 2 chest slams (2.45, 2.85 s)
                for &(t0, f_base, amp) in &[
                    (0.35, 48.0, 18.0),
                    (1.15, 45.0, 19.5),
                    (1.95, 50.0, 21.0),
                    (2.45, 64.0, 23.0),
                    (2.85, 58.0, 24.5),
                ] {
                    let dt = t_s - t0;
                    if dt > 0.0 && dt < 0.42 {
                        let env = smooth01(dt / 0.008) * (-dt * 11.5).exp();
                        // Pitch-dropping seismic basalt impact (downward sweep -> feels like 10 tons hitting earth!)
                        let ph = TAU * (f_base * dt + 0.5 * f_base * 0.65 * (1.0 - (-dt * 14.0).exp()) / 14.0);
                        let sub = ph.sin() + 0.42 * (1.62 * ph).sin() * (-dt * 18.0).exp();
                        let dust = 0.25 * (-dt * 24.0).exp() * n2;
                        sum += amp * env * (sub + dust);
                    }
                }
                thud_lp.step(sum)
            } else {
                0.0
            };
            (bub_gain * bub + crk_gain * crk + steam_jet + thud, 0.0)
        } else {
            (0.0, 0.0)
        };
        let frame = std::array::from_fn(|ch| {
            // For the chest register the added radiation slope and bandwidth
            // apply to both radiators, preserving their interference.
            if scene == Scene::GorillaGrowl {
                let pressure = ac[ch].step(oral[ch] + chest);
                return radiation[ch].step(growl_wall[ch].step(pressure));
            }
            let landed = radiation[ch].step(oral[ch]);
            let landed = if opera {
                let ringed = singers_ring[ch].step(landed);
                landed + opera_ring * (ringed - landed) + opera_cons
            } else if obsidian {
                let stone = stone_ring_b[ch].step(stone_ring_a[ch].step(landed));
                stone + opera_cons
            } else if human {
                human_air_loss[ch].step(landed)
            } else {
                landed + opera_cons
            };
            ac[ch].step(landed + chest)
        });
        raw_stereo.push(frame);
    }

    let mid_rms = rms(raw_stereo.iter().map(|x| (x[0] + x[1]) * 0.5), n_out);
    let voice = match scene {
        Scene::HumanSinging | Scene::OperaAria => Voice::HumanSinging,
        Scene::VolcanoCaldera => Voice::VolcanoBlast,
        Scene::GorillaTitan => Voice::GorillaRoar,
        _ => Voice::PrimateCall,
    };
    let mut space = loft_audio::room(voice, OUT_RATE as f64);
    if volcano {
        // Time-align >550 Hz conduit shock-cracks/plume + atmospheric crust pops to the exact
        // 3D FDTD crater first-arrival delay (poses[0].arrival[0]), then route both low-band
        // 3D FDTD crater waves and high-band arrivals through the caldera canyon Space!
        let arrival = poses[0].arrival[0];
        let hi_rms = rms(conduit_hi.iter().copied(), n_out).max(1e-12);
        let surf_rms = rms(surface.iter().copied(), n_out).max(1e-12);
        let hi_gain = 0.36 * mid_rms / hi_rms;
        let surf_gain = 0.24 * mid_rms / surf_rms;
        for n in 0..n_out {
            let src_i = n.saturating_sub(arrival);
            let hi = if n >= arrival { hi_gain * conduit_hi[src_i] } else { 0.0 };
            let cr = if n >= arrival {
                let s = surf_gain * surface[src_i];
                linked_knee([s, s], 0.45 * mid_rms, 0.55 * mid_rms)[0]
            } else {
                0.0
            };
            let conduit_mid = 0.5 * (raw_stereo[n][0] + raw_stereo[n][1]);
            let (direct, reflection) = space.step(conduit_mid + hi + cr, 0.22);
            for ch in 0..2 {
                raw_stereo[n][ch] = 0.62 * raw_stereo[n][ch] + 0.55 * direct[ch] + 0.72 * reflection[ch];
            }
        }
    } else if obsidian {
        let mut cavern = ObsidianCavern::new();
        let room = raw_stereo
            .iter()
            .map(|x| cavern.step(0.5 * (x[0] + x[1])))
            .collect::<Vec<_>>();
        let wet_rms = rms(room.iter().flat_map(|x| *x), 2 * n_out);
        let wet_power: f64 = 0.28;
        let wet_gain = (wet_power / (1.0 - wet_power)).sqrt() * mid_rms / wet_rms.max(1e-12);
        for (frame, wet) in raw_stereo.iter_mut().zip(room) {
            for ch in 0..2 {
                frame[ch] += wet_gain * wet[ch];
            }
        }
    } else if opera {
        let mut hall = OperaHall::new();
        let room = raw_stereo
            .iter()
            .map(|x| hall.step(0.5 * (x[0] + x[1])))
            .collect::<Vec<_>>();
        let wet_rms = rms(room.iter().flat_map(|x| *x), 2 * n_out);
        // 14% wet hall keeps plosive stops & consonants razor-clear while giving natural stage bloom!
        let wet_power: f64 = 0.14;
        let wet_gain = (wet_power / (1.0 - wet_power)).sqrt() * mid_rms / wet_rms.max(1e-12);
        for (frame, wet) in raw_stereo.iter_mut().zip(room) {
            for ch in 0..2 {
                frame[ch] += wet_gain * wet[ch];
            }
        }
    } else {
        let wet_power: f64 = if human { 0.20 } else { 0.18 };
        let room = raw_stereo
            .iter()
            .map(|x| {
                let (_, wet) = space.step(0.5 * (x[0] + x[1]), 0.0);
                wet
            })
            .collect::<Vec<_>>();
        let wet_rms = rms(room.iter().flat_map(|x| *x), 2 * n_out);
        let wet_gain = (wet_power / (1.0 - wet_power)).sqrt() * mid_rms / wet_rms.max(1e-12);
        for (frame, wet) in raw_stereo.iter_mut().zip(room) {
            for ch in 0..2 {
                frame[ch] += wet_gain * wet[ch];
            }
        }
    }

    let raw_peak = raw_stereo
        .iter()
        .flatten()
        .map(|x| x.abs())
        .fold(0.0_f64, f64::max);
    let raw_rms = rms(raw_stereo.iter().map(|x| (x[0] + x[1]) * 0.5), n_out);
    let gain = match scene {
        Scene::GorillaHoot => 0.030,
        Scene::GorillaTitan => 0.024,
        Scene::GorillaScreech => 0.088,
        Scene::GorillaGrowl => 0.185,
        Scene::GorillaNostrilGrunt => 0.044,
        Scene::GorillaBelchGrunt => 0.145,
        Scene::GorillaHuffBark => 0.042,
        Scene::GorillaChestGrunt => 0.036,
        Scene::GorillaHeavyBreath => 0.075,
        Scene::ObsidianNostrilGrunt => 0.036,
        Scene::ObsidianLavaGrowl => 0.034,
        Scene::ObsidianCavernRoar => 0.028,
        Scene::ObsidianHeavyThud => 0.032,
        Scene::HumanSinging => 0.109,
        Scene::OperaAria => 0.056,
        Scene::VolcanoCaldera => 65.0,
    };
    for frame in &mut raw_stereo {
        *frame = if volcano {
            linked_knee(frame.map(|sample| gain * sample), 0.42, 0.40)
        } else {
            linked_knee(frame.map(|sample| gain * sample), 0.48, 0.35)
        };
    }
    if volcano {
        // Remove any tiny post-knee asymmetric blast DC bias so |DC| < 0.0005 FS!
        loft_audio::primitives::space::ac_couple(&mut raw_stereo, OUT_RATE as f64);
    }
    if !raw_stereo.iter().flatten().all(|sample| sample.is_finite()) {
        return Err(format!("{} produced nonfinite pressure", scene.name()).into());
    }
    write_wav_stereo(wav_path, OUT_RATE as u32, &raw_stereo)?;
    let slice_pose = &poses[slice_idx];
    write_slice_png(slice_path, grid, &slice_pose.slice_p, &slice_pose.slice_mat)?;

    let bake = json!({
        "scene": scene.name(),
        "backend": "cpu_3d_fdtd_greens",
        "grid": grid.n, "dx_m": grid.dx, "fdtd_rate_hz": grid.rate, "cfl": grid.cfl(),
        "ir_steps": ir_steps, "ir_delivery_taps": poses[0].receivers[0].len(),
        "port_taps": PORT_TAPS, "poses": poses.len(), "pose_controls": pose_defs,
        "port_cells": poses.iter().map(|p| p.port_cells).collect::<Vec<_>>(),
        "receiver_arrival_samples_48k": poses.iter().map(|p| p.arrival).collect::<Vec<_>>(),
        "raw_peak_pa": raw_peak, "raw_rms_pa": raw_rms, "scene_gain": gain,
        "oral_rms_pa": rms(oral_frames.iter().copied(), n_out),
        "skin_rms_pa": rms(chest_frames.iter().copied(), n_out),
    });

    if let Some(sp) = signals_path {
        let mut rows = Vec::new();
        let mut controls = Vec::new();
        for (f, audio) in raw_stereo.chunks(OUT_RATE / 24).enumerate() {
            let i0 = f * OUT_RATE / 24;
            let frame_rms = rms(audio.iter().map(|s| (s[0] + s[1]) * 0.5), audio.len());
            let roar = (frame_rms * 3.5).clamp(0.0, 1.0);
            rows.push([roar * 0.85, roar, 0.0, 0.0]);
            let i = i0 + audio.len() / 2;
            if volcano {
                controls.push(json!({"t_s": i as f64 / OUT_RATE as f64, "source_rumble": event_controls[i].rumble_signal, "source_impact": event_controls[i].impact_shock, "conduit_flow_m3_s": q_48[i]}));
            } else {
                let frame = voice_frame(scene, i as f64 / n_out as f64);
                controls.push(json!({"t_s": i as f64 / OUT_RATE as f64, "pose": frame.jaw,
                    "lung_pa": frame.lung, "flow_m3_s": q_48[i], "oral_pa": oral_frames[i], "skin_pa": chest_frames[i]}));
            }
        }
        if let Some(parent) = sp.parent() {
            fs::create_dir_all(parent)?;
        }
        let mut sidecar = bake.clone();
        sidecar["rates"] = json!({ "24": { "table": "AudioSignals", "rows": rows } });
        sidecar["controls_24hz"] = json!(controls);
        fs::write(sp, serde_json::to_string_pretty(&sidecar)?)?;
    }

    let mut summary = bake;
    summary["fdtd_wall_s"] = json!(fdtd_wall_s);
    summary["total_wall_s"] = json!(started.elapsed().as_secs_f64());
    summary["wav"] = json!(wav_path);
    summary["slice"] = json!(slice_path);
    println!("{}", serde_json::to_string_pretty(&summary)?);
    Ok(())
}

// ---------- Mode 3: Render ANY .loft Audio Scene Directly (--mode render-loft --file <path.loft> --cpu) ----------

struct LoftAudioScene {
    name: String,
    dx: f64,
    rate: usize,
    wall_sigma: f32,
    duration: f64,
    gain: f64,
    skin_gain: f64,
    hp_hz: f64,
    rad_hz: f64,
    anatomy_id: usize,
    source_id: usize,
    room_id: usize,
    room_wet: f64,
    pose_defs: [(f32, f32); 3],
    // Pre-sampled 1001-point gesture curves evaluated directly from the .loft file via loft-eval!
    frames: Vec<(VoiceFrame, f64, f64)>, // (VoiceFrame, air_puff, magma_drive)
    thuds: Vec<(f64, f64, f64)>,         // (t0_s, f_base_hz, amp)
    loft_parse_ms: f64,
}

fn eval_vec<'a, 'p>(
    ev: &mut Eval<'a, 'p, f32>,
    prog: &'p Prog<'a>,
    name: &str,
    args: Vec<Val<f32>>,
) -> Result<Vec<f64>> {
    let f = *prog
        .fns
        .get(name)
        .ok_or_else(|| format!("missing required .loft function `{name}`"))?;
    match ev.call_fn(f, args, Span::default()).map_err(|d| format!("{name}: {d:?}"))? {
        Val::V(v, _) => Ok(v.into_iter().map(f64::from).collect()),
        Val::S(x) => Ok(vec![f64::from(x)]),
        other => Err(format!("`{name}` returned unexpected value {other:?}").into()),
    }
}

fn load_loft_audio_scene(path: &Path) -> Result<LoftAudioScene> {
    let t0 = Instant::now();
    let src = Graph::file(path, "").map_err(|e| format!("read {}: {e}", path.display()))?;
    let (modules, types) = loft_passes::front(&src).map_err(|d| d.render(&src))?;
    let prog = Prog::index(&modules).map_err(|d| d.render(&src))?;
    let mut ev = Eval::<f32>::new(&prog, &types, vec![], &[]);

    let grid = eval_vec(&mut ev, &prog, "audio_grid", vec![])?;
    let mix = eval_vec(&mut ev, &prog, "audio_mix", vec![])?;
    let mode = eval_vec(&mut ev, &prog, "audio_mode", vec![])?;
    if grid.len() < 4 || mix.len() < 4 || mode.len() < 4 {
        return Err("audio_grid, audio_mix, and audio_mode must return v4".into());
    }
    let mut pose_defs = [(0.0_f32, 0.0_f32); 3];
    for i in 0..3 {
        let knot = eval_vec(&mut ev, &prog, "pose_knot", vec![Val::S(i as f32)])?;
        if knot.len() < 2 {
            return Err("pose_knot must return v2".into());
        }
        pose_defs[i] = (knot[0] as f32, knot[1] as f32);
    }
    let steps = 1000usize;
    let mut frames = Vec::with_capacity(steps + 1);
    for k in 0..=steps {
        let p = k as f32 / steps as f32;
        let a = eval_vec(&mut ev, &prog, "voice_a", vec![Val::S(p)])?;
        let b = eval_vec(&mut ev, &prog, "voice_b", vec![Val::S(p)])?;
        frames.push((
            VoiceFrame {
                jaw: a[0],
                lung: a[1],
                f0: a[2],
                vf_engage: a[3],
                turb_gain: b[0],
                adduct: b[1],
                saliva_mod: b[2],
            },
            b[2],
            b[3],
        ));
    }
    let mut thuds = Vec::new();
    if prog.fns.contains_key("thud_hit") {
        for i in 0..16 {
            let hit = eval_vec(&mut ev, &prog, "thud_hit", vec![Val::S(i as f32)])?;
            if hit.len() >= 4 && hit[3] > 0.5 {
                thuds.push((hit[0], hit[1], hit[2]));
            }
        }
    }
    let name = path
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or("loft_audio")
        .to_string();
    Ok(LoftAudioScene {
        name,
        dx: grid[0],
        rate: grid[1].round() as usize,
        wall_sigma: grid[2] as f32,
        duration: grid[3],
        gain: mix[0],
        skin_gain: mix[1],
        hp_hz: mix[2],
        rad_hz: mix[3],
        anatomy_id: mode[0].round().max(0.0) as usize,
        source_id: mode[1].round().max(0.0) as usize,
        room_id: mode[2].round().max(0.0) as usize,
        room_wet: mode[3].clamp(0.0, 0.75),
        pose_defs,
        frames,
        thuds,
        loft_parse_ms: t0.elapsed().as_secs_f64() * 1000.0,
    })
}

impl LoftAudioScene {
    fn sample_frame(&self, progress: f64) -> (VoiceFrame, f64, f64) {
        let last = self.frames.len() - 1;
        let x = progress.clamp(0.0, 1.0) * last as f64;
        let i0 = (x as usize).min(last);
        let i1 = (i0 + 1).min(last);
        let t = x - i0 as f64;
        let (a, pa, ma) = &self.frames[i0];
        let (b, pb, mb) = &self.frames[i1];
        let lerp = |u: f64, v: f64| u + (v - u) * t;
        (
            VoiceFrame {
                jaw: lerp(a.jaw, b.jaw),
                lung: lerp(a.lung, b.lung),
                f0: lerp(a.f0, b.f0),
                vf_engage: lerp(a.vf_engage, b.vf_engage),
                turb_gain: lerp(a.turb_gain, b.turb_gain),
                adduct: lerp(a.adduct, b.adduct),
                saliva_mod: lerp(a.saliva_mod, b.saliva_mod),
            },
            lerp(*pa, *pb),
            lerp(*ma, *mb),
        )
    }
}

fn render_loft_scene_cpu(
    loft_path: &Path,
    duration_override: Option<f64>,
    wav_path: &Path,
    slice_path: &Path,
    signals_path: Option<&Path>,
) -> Result<()> {
    let started = Instant::now();
    let cfg = load_loft_audio_scene(loft_path)?;
    let duration = duration_override.unwrap_or(cfg.duration);
    let proxy_scene = match (cfg.anatomy_id, cfg.source_id) {
        (1, _) => Scene::HumanSinging,
        (2, _) => Scene::VolcanoCaldera,
        (_, 1) => Scene::ObsidianCavernRoar,
        _ => Scene::ObsidianNostrilGrunt,
    };
    let grid_n = if cfg.anatomy_id == 1 {
        [64, 56, 84]
    } else {
        [60, 56, 84]
    };
    let grid = Grid::checked(grid_n, cfg.dx, cfg.rate)?;
    let ir_steps = if cfg.anatomy_id == 1 { 3840 } else { 3072 };

    let bake_pose = |i: usize| {
        let (coordinate, aux) = cfg.pose_defs[i];
        solve_pose_3d_fdtd(
            proxy_scene,
            grid,
            coordinate,
            aux,
            cfg.wall_sigma,
            ir_steps,
            i == 0,
        )
        .map_err(|error| error.to_string())
    };
    let poses = std::thread::scope(|scope| -> Result<Vec<PoseGreens3D>> {
        let p0 = scope.spawn(|| bake_pose(0));
        let p1 = bake_pose(1)?;
        let p2 = bake_pose(2)?;
        let p0 = p0.join().map_err(|_| "FDTD pose worker panicked")??;
        Ok(vec![p0, p1, p2])
    })?;
    let fdtd_wall_s = started.elapsed().as_secs_f64();

    let n_out = (duration * OUT_RATE as f64).round() as usize;
    let mut larynx = AeroLarynx::default();
    let n_micro = (n_out * grid.rate).div_ceil(OUT_RATE);
    let q_micro = (0..n_micro)
        .map(|step| {
            let (frame, _, _) = cfg.sample_frame(step as f64 / n_micro as f64);
            let (lo, hi, w) = pose_pair(&poses, frame.jaw);
            larynx.step(
                proxy_scene,
                step,
                grid.h(),
                &frame,
                &poses[lo].z_port,
                &poses[hi].z_port,
                w,
            )
        })
        .collect::<Vec<_>>();
    let q_48 = RateConverter {
        from: grid.rate,
        to: OUT_RATE,
    }
    .apply(&q_micro);

    let channels = if cfg.anatomy_id == 0 { 3 } else { 2 };
    let convolved = convolve_poses(&q_48, &poses, channels);
    let obsidian_mode = cfg.room_id == 1;
    let mut chest_hp = Butterworth::new(if obsidian_mode { 45.0 } else { 110.0 }, true);
    let mut chest_lp = Butterworth::new(380.0, false);
    let mut ac = [Butterworth::new(cfg.hp_hz, true); 2];
    let mut radiation = [Butterworth::new(cfg.rad_hz, false); 2];
    let mut stone_a = [PeakingBq::new(290.0, 3.2, 3.4); 2];
    let mut stone_b = [PeakingBq::new(620.0, 4.0, 2.2); 2];
    let mut magma = MagmaThroat::default();
    let mut air_hp = Butterworth::new(if obsidian_mode { 360.0 } else { 210.0 }, true);
    let mut air_lp = Butterworth::new(if obsidian_mode { 1850.0 } else { 1150.0 }, false);
    let mut thud_lp = Butterworth::new(185.0, false);
    let mut raw_stereo = Vec::with_capacity(n_out);
    let mut oral_frames = Vec::with_capacity(n_out);
    let mut chest_frames = Vec::with_capacity(n_out);

    for n in 0..n_out {
        let progress = n as f64 / n_out as f64;
        let t_s = n as f64 / OUT_RATE as f64;
        let (vf, air_puff, magma_drive) = cfg.sample_frame(progress);
        let (lo, hi, w) = pose_pair(&poses, vf.jaw);
        let sample = |ch: usize| {
            let a = &convolved[channels * lo + ch];
            if lo == hi {
                return a[n];
            }
            let b = &convolved[channels * hi + ch];
            let delta = poses[hi].arrival[ch] as f64 - poses[lo].arrival[ch] as f64;
            let low = fractional_sample(a, n, -delta * w);
            let high = fractional_sample(b, n, delta * (1.0 - w));
            low + (high - low) * w
        };
        let chest = if channels == 3 {
            cfg.skin_gain * chest_lp.step(chest_hp.step(sample(2)))
        } else {
            0.0
        };
        let oral = [sample(0), sample(1)];
        oral_frames.push(0.5 * (oral[0] + oral[1]));
        chest_frames.push(chest);

        let n1 = hash_f64((n as u32).wrapping_mul(13).wrapping_add(311));
        let n2 = hash_f64((n as u32).wrapping_mul(23).wrapping_add(577));
        let puff = if air_puff > 0.01 {
            air_puff * air_lp.step(air_hp.step(n1))
        } else {
            0.0
        };
        let active = (vf.lung / 2000.0).clamp(0.0, 1.0);
        let (bub, crk) = if magma_drive > 0.01 {
            magma.step(
                n,
                magma_drive * (13.0 * active + 2.0),
                magma_drive * (7.0 * active + 1.0),
            )
        } else {
            (0.0, 0.0)
        };
        let mut thud_raw = 0.0;
        for &(t0, f_base, amp) in &cfg.thuds {
            let dt = t_s - t0;
            if dt > 0.0 && dt < 0.42 {
                let env = smooth01(dt / 0.008) * (-dt * 11.5).exp();
                let ph = TAU
                    * (f_base * dt + 0.5 * f_base * 0.65 * (1.0 - (-dt * 14.0).exp()) / 14.0);
                let sub = ph.sin() + 0.42 * (1.62 * ph).sin() * (-dt * 18.0).exp();
                let dust = 0.22 * (-dt * 24.0).exp() * n2;
                thud_raw += amp * env * (sub + dust);
            }
        }
        let extra = puff + magma_drive * (3.2 * bub + 1.0 * crk) + thud_lp.step(thud_raw);
        let frame = std::array::from_fn(|ch| {
            let landed = radiation[ch].step(oral[ch]);
            let shaped = if obsidian_mode {
                stone_b[ch].step(stone_a[ch].step(landed))
            } else {
                landed
            };
            ac[ch].step(shaped + extra + chest)
        });
        raw_stereo.push(frame);
    }

    let mid_rms = rms(raw_stereo.iter().map(|x| (x[0] + x[1]) * 0.5), n_out);
    let room = match cfg.room_id {
        1 => {
            let mut cavern = ObsidianCavern::new();
            raw_stereo
                .iter()
                .map(|x| cavern.step(0.5 * (x[0] + x[1])))
                .collect::<Vec<_>>()
        }
        2 => {
            let mut hall = OperaHall::new();
            raw_stereo
                .iter()
                .map(|x| hall.step(0.5 * (x[0] + x[1])))
                .collect::<Vec<_>>()
        }
        _ => {
            let mut space = loft_audio::room(Voice::PrimateCall, OUT_RATE as f64);
            raw_stereo
                .iter()
                .map(|x| space.step(0.5 * (x[0] + x[1]), 0.0).1)
                .collect::<Vec<_>>()
        }
    };
    let wet_rms = rms(room.iter().flat_map(|x| *x), 2 * n_out);
    let wet_gain =
        (cfg.room_wet / (1.0 - cfg.room_wet).max(0.05)).sqrt() * mid_rms / wet_rms.max(1e-12);
    for (frame, wet) in raw_stereo.iter_mut().zip(room) {
        for ch in 0..2 {
            frame[ch] += wet_gain * wet[ch];
        }
    }
    let raw_peak = raw_stereo
        .iter()
        .flatten()
        .map(|x| x.abs())
        .fold(0.0_f64, f64::max);
    let raw_rms = rms(raw_stereo.iter().map(|x| (x[0] + x[1]) * 0.5), n_out);
    for frame in &mut raw_stereo {
        *frame = linked_knee(frame.map(|s| cfg.gain * s), 0.48, 0.35);
    }
    write_wav_stereo(wav_path, OUT_RATE as u32, &raw_stereo)?;
    write_slice_png(slice_path, grid, &poses[0].slice_p, &poses[0].slice_mat)?;

    let summary = json!({
        "scene": cfg.name,
        "loft_file": loft_path,
        "backend": "loft_native_cpu_3d_fdtd",
        "loft_parse_ms": cfg.loft_parse_ms,
        "grid": grid.n, "dx_m": grid.dx, "fdtd_rate_hz": grid.rate, "cfl": grid.cfl(),
        "wall_sigma": cfg.wall_sigma, "pose_controls": cfg.pose_defs,
        "port_cells": poses.iter().map(|p| p.port_cells).collect::<Vec<_>>(),
        "receiver_arrival_samples_48k": poses.iter().map(|p| p.arrival).collect::<Vec<_>>(),
        "raw_peak_pa": raw_peak, "raw_rms_pa": raw_rms, "scene_gain": cfg.gain,
        "oral_rms_pa": rms(oral_frames.iter().copied(), n_out),
        "skin_rms_pa": rms(chest_frames.iter().copied(), n_out),
        "thud_hits": cfg.thuds.len(),
        "fdtd_wall_s": fdtd_wall_s,
        "total_wall_s": started.elapsed().as_secs_f64(),
        "wav": wav_path, "slice": slice_path,
    });
    if let Some(sp) = signals_path {
        let mut rows = Vec::new();
        for audio in raw_stereo.chunks(OUT_RATE / 24) {
            let fr = rms(audio.iter().map(|s| (s[0] + s[1]) * 0.5), audio.len());
            let roar = (fr * 3.5).clamp(0.0, 1.0);
            rows.push([roar * 0.85, roar, 0.0, 0.0]);
        }
        let mut sidecar = summary.clone();
        sidecar["rates"] = json!({ "24": { "table": "AudioSignals", "rows": rows } });
        if let Some(parent) = sp.parent() {
            fs::create_dir_all(parent)?;
        }
        fs::write(sp, serde_json::to_string_pretty(&sidecar)?)?;
    }
    println!("{}", serde_json::to_string_pretty(&summary)?);
    Ok(())
}

fn main() -> Result<()> {
    let mut mode = "verify-loft".to_string();
    let mut scene = Scene::GorillaHoot;
    let mut loft_file: Option<PathBuf> = None;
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
            "--file" => loft_file = Some(PathBuf::from(val()?)),
            "--cpu" => {}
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
        "render-loft" => {
            let path = loft_file.ok_or("--mode render-loft requires --file <scene.loft>")?;
            render_loft_scene_cpu(&path, duration, &out_wav, &out_slice, out_signals.as_deref())
        }
        other => Err(format!("unknown mode {other}").into()),
    }
}
