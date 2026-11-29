//! `loft inspect SCENE [--t SECONDS] [--json] [--set K=V]`: fast CPU spatial & framing X-ray for LLM agents.
use crate::budget::Failure;
use loft_passes::program::{Draw, Orbit, Program};
use serde_json::{Value, json};
use std::path::Path;

fn sub(a: [f32; 3], b: [f32; 3]) -> [f32; 3] { [a[0] - b[0], a[1] - b[1], a[2] - b[2]] }
fn dot(a: [f32; 3], b: [f32; 3]) -> f32 { a[0] * b[0] + a[1] * b[1] + a[2] * b[2] }
fn cross(a: [f32; 3], b: [f32; 3]) -> [f32; 3] {
    [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
}
fn norm(a: [f32; 3]) -> [f32; 3] {
    let l = dot(a, a).sqrt().max(1e-6);
    [a[0] / l, a[1] / l, a[2] / l]
}
fn round3(v: f32) -> f64 { (f64::from(v) * 1000.0).round() / 1000.0 }
fn vec3_json(v: [f32; 3]) -> Value { json!([round3(v[0]), round3(v[1]), round3(v[2])]) }

/// Signed AABB separation: positive = Euclidean gap between boxes, negative = minimum axis overlap depth.
fn aabb_clearance(a_lo: [f32; 3], a_hi: [f32; 3], b_lo: [f32; 3], b_hi: [f32; 3]) -> f32 {
    let mut gap_sq = 0.0f32;
    let mut min_pen = f32::INFINITY;
    for i in 0..3 {
        let sep = (b_lo[i] - a_hi[i]).max(a_lo[i] - b_hi[i]);
        if sep > 0.0 {
            gap_sq += sep * sep;
        } else {
            min_pen = min_pen.min(-sep);
        }
    }
    if gap_sq > 0.0 { gap_sq.sqrt() } else { -min_pen }
}

struct Framing { u_min: f32, u_max: f32, v_min: f32, v_max: f32, behind: bool }

fn project_aabb(cam: Orbit, t: f32, aspect: f32, lo: [f32; 3], hi: [f32; 3]) -> Framing {
    let eye = cam.eye(t);
    let f = norm(sub(cam.at, eye));
    let s = norm(cross(f, [0.0, 1.0, 0.0]));
    let u = cross(s, f);
    let tan_y = (0.5 * cam.fov).tan().max(1e-4);
    let tan_x = tan_y * aspect;
    let (mut u_min, mut u_max) = (f32::INFINITY, f32::NEG_INFINITY);
    let (mut v_min, mut v_max) = (f32::INFINITY, f32::NEG_INFINITY);
    let mut behind = false;
    for ix in 0..2 {
        for iy in 0..2 {
            for iz in 0..2 {
                let p = [
                    if ix == 0 { lo[0] } else { hi[0] },
                    if iy == 0 { lo[1] } else { hi[1] },
                    if iz == 0 { lo[2] } else { hi[2] },
                ];
                let d = sub(p, eye);
                let z = dot(d, f);
                if z <= 0.05 { behind = true; continue; }
                let ndc_x = dot(d, s) / (z * tan_x);
                let ndc_y = dot(d, u) / (z * tan_y);
                u_min = u_min.min(0.5 + 0.5 * ndc_x);
                u_max = u_max.max(0.5 + 0.5 * ndc_x);
                v_min = v_min.min(0.5 - 0.5 * ndc_y);
                v_max = v_max.max(0.5 - 0.5 * ndc_y);
            }
        }
    }
    Framing { u_min, u_max, v_min, v_max, behind }
}

fn clipped_edges(fr: &Framing) -> Vec<&'static str> {
    let mut out = Vec::new();
    if fr.behind { out.push("behind_camera"); }
    if fr.u_min < 0.0 { out.push("left"); }
    if fr.u_max > 1.0 { out.push("right"); }
    if fr.v_min < 0.0 { out.push("top"); }
    if fr.v_max > 1.0 { out.push("bottom"); }
    out
}

fn draw_label(d: Draw) -> String {
    match d {
        Draw::Analytic => "Analytic".into(),
        Draw::Traced => "Traced".into(),
        Draw::Surface { nu, nv } => format!("Surface({nu}x{nv})"),
        Draw::Mesh { vertices } => format!("Mesh({vertices}v)"),
    }
}

type KindBox = (String, [f32; 3], [f32; 3], usize, Draw, f32);

pub(crate) fn run(path: &Path, program: &Program, time: f32, as_json: bool) -> Result<(), Failure> {
    let mut kind_boxes: Vec<KindBox> = Vec::new();
    let (mut scene_lo, mut scene_hi) = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3]);
    for (id, k) in program.kinds.iter().enumerate() {
        let (mut lo, mut hi) = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3]);
        let mut count = 0usize;
        for inst in program.instances.iter().filter(|i| i.kind == id as u32) {
            count += 1;
            for a in 0..3 {
                lo[a] = lo[a].min(inst.lo[a]);
                hi[a] = hi[a].max(inst.hi[a]);
                scene_lo[a] = scene_lo[a].min(inst.lo[a]);
                scene_hi[a] = scene_hi[a].max(inst.hi[a]);
            }
        }
        if count > 0 {
            let l_max = k.lipschitz.iter().copied().fold(0.0f32, f32::max);
            kind_boxes.push((k.name.clone(), lo, hi, count, k.draw, l_max));
        }
    }

    let scene_radius = if scene_lo[0].is_finite() {
        let diag = sub(scene_hi, scene_lo);
        0.5 * dot(diag, diag).sqrt() + 0.05
    } else { 0.0 };
    let shadow_mm = if program.shadow_size > 0 {
        2.0 * scene_radius * 1000.0 / program.shadow_size as f32
    } else { 0.0 };

    let aspect = 16.0 / 9.0;
    let mut kinds_json = Vec::new();
    for (name, lo, hi, rows, draw, l_max) in &kind_boxes {
        let size = sub(*hi, *lo);
        let center = [0.5 * (lo[0] + hi[0]), 0.5 * (lo[1] + hi[1]), 0.5 * (lo[2] + hi[2])];
        let fr = project_aabb(program.camera, time, aspect, *lo, *hi);
        let clip = clipped_edges(&fr);
        let v_fill = if fr.v_max.is_finite() { (fr.v_max.min(1.0) - fr.v_min.max(0.0)).max(0.0) } else { 0.0 };
        kinds_json.push(json!({
            "name": name, "draw": draw_label(*draw), "rows": rows, "l_max": round3(*l_max),
            "lo": vec3_json(*lo), "hi": vec3_json(*hi), "center": vec3_json(center), "size": vec3_json(size),
            "screen_v_fill": round3(v_fill), "clipped_edges": clip,
        }));
    }

    let mut pairs_json = Vec::new();
    for i in 0..kind_boxes.len() {
        for j in (i + 1)..kind_boxes.len() {
            let c = aabb_clearance(kind_boxes[i].1, kind_boxes[i].2, kind_boxes[j].1, kind_boxes[j].2);
            pairs_json.push(json!({
                "a": kind_boxes[i].0, "b": kind_boxes[j].0,
                "clearance_m": round3(c), "status": if c < 0.0 { "overlap" } else { "separated" },
            }));
        }
    }

    let report = json!({
        "scene": path.display().to_string(), "t": round3(time),
        "camera_eye": vec3_json(program.camera.eye(time)), "camera_at": vec3_json(program.camera.at),
        "scene_lo": vec3_json(scene_lo), "scene_hi": vec3_json(scene_hi),
        "scene_radius_m": round3(scene_radius),
        "shadow_size": program.shadow_size, "shadow_mm_per_texel": round3(shadow_mm),
        "kinds": kinds_json, "pairwise": pairs_json,
    });

    if as_json {
        println!("{}", serde_json::to_string_pretty(&report).map_err(|e| Failure::Usage(e.to_string()))?);
    } else {
        println!("inspect {} (t={time:.2}s, radius={scene_radius:.2}m, shadow={}px ~ {:.1} mm/texel)",
            path.display(), program.shadow_size, shadow_mm);
        for (name, lo, hi, rows, draw, l_max) in &kind_boxes {
            let fr = project_aabb(program.camera, time, aspect, *lo, *hi);
            let clip = clipped_edges(&fr);
            let v_fill = if fr.v_max.is_finite() { (fr.v_max.min(1.0) - fr.v_min.max(0.0)).max(0.0) * 100.0 } else { 0.0 };
            println!("  {:<14} {:<15} rows {:>2}  L={:.2}  y=[{:+.2},{:+.2}]  x=[{:+.2},{:+.2}]  z=[{:+.2},{:+.2}]  fill={:>4.0}%  clip={:?}",
                name, draw_label(*draw), rows, l_max, lo[1], hi[1], lo[0], hi[0], lo[2], hi[2], v_fill, clip);
        }
    }
    Ok(())
}
