//! `loft inspect SCENE [--t SECONDS] [--json] [--set K=V]`: fast CPU spatial & framing X-ray for LLM agents.
//! Also provides Layer-1 (`l1_spatial`) spatial, framing, and pairwise contact checks for `loft check --json`.
use crate::budget::Failure;
use loft_parse::ast::SymbolIdentity;
use loft_passes::{
    Prog,
    diagnostics::decode_symbol_identity,
    program::{Draw, Orbit, Program},
};
use serde_json::{Value, json};
use std::path::Path;

const NEAR_M: f32 = 0.05;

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

/// Signed Euclidean distance from point `p` to AABB `[lo, hi]` (negative when strictly inside).
fn point_aabb_signed_dist(p: [f32; 3], lo: [f32; 3], hi: [f32; 3]) -> f32 {
    let mut out_sq = 0.0f32;
    let mut inside_max = f32::NEG_INFINITY;
    for i in 0..3 {
        let d = (lo[i] - p[i]).max(p[i] - hi[i]);
        if d > 0.0 {
            out_sq += d * d;
        }
        inside_max = inside_max.max(d);
    }
    if out_sq > 0.0 { out_sq.sqrt() } else { inside_max }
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
                if z <= NEAR_M { behind = true; continue; }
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

fn screen_area_frac(fr: &Framing) -> f32 {
    if !fr.u_max.is_finite() || !fr.v_max.is_finite() {
        return 0.0;
    }
    let w = (fr.u_max.min(1.0) - fr.u_min.max(0.0)).max(0.0);
    let h = (fr.v_max.min(1.0) - fr.v_min.max(0.0)).max(0.0);
    w * h
}

fn draw_label(d: Draw) -> String {
    match d {
        Draw::Analytic => "Analytic".into(),
        Draw::Traced => "Traced".into(),
        Draw::Surface { nu, nv } => format!("Surface({nu}x{nv})"),
        Draw::Mesh { vertices } => format!("Mesh({vertices}v)"),
    }
}

struct KindBox {
    id: SymbolIdentity,
    lo: [f32; 3],
    hi: [f32; 3],
    rows: usize,
    draw: Draw,
    l_max: f32,
}

struct SpatialData {
    kind_boxes: Vec<KindBox>,
    scene_lo: [f32; 3],
    scene_hi: [f32; 3],
    scene_radius: f32,
    shadow_mm: f32,
    kinds_json: Vec<Value>,
    pairs_json: Vec<Value>,
    camera_json: Value,
    warnings_json: Vec<Value>,
}

fn collect_spatial(program: &Program, prog: Option<&Prog<'_>>, time: f32) -> SpatialData {
    let mut kind_boxes: Vec<KindBox> = Vec::new();
    let (mut scene_lo, mut scene_hi) = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3]);
    for (id_idx, k) in program.kinds.iter().enumerate() {
        let (mut lo, mut hi) = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3]);
        let mut count = 0usize;
        for inst in program.instances.iter().filter(|i| i.kind == id_idx as u32) {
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
            let identity = prog.map_or_else(
                || decode_symbol_identity(&k.name),
                |p| p.kind_identity(&k.name),
            );
            kind_boxes.push(KindBox { id: identity, lo, hi, rows: count, draw: k.draw, l_max });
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
    let eye = program.camera.eye(time);
    let mut min_eye_dist = f32::INFINITY;
    let mut kinds_json = Vec::with_capacity(kind_boxes.len());
    let mut warnings_json = Vec::new();

    for kb in &kind_boxes {
        let size = sub(kb.hi, kb.lo);
        let center = [0.5 * (kb.lo[0] + kb.hi[0]), 0.5 * (kb.lo[1] + kb.hi[1]), 0.5 * (kb.lo[2] + kb.hi[2])];
        let fr = project_aabb(program.camera, time, aspect, kb.lo, kb.hi);
        let clip = clipped_edges(&fr);
        let v_fill = if fr.v_max.is_finite() { (fr.v_max.min(1.0) - fr.v_min.max(0.0)).max(0.0) } else { 0.0 };
        let screen_frac = screen_area_frac(&fr);
        let eye_sd = point_aabb_signed_dist(eye, kb.lo, kb.hi);
        min_eye_dist = min_eye_dist.min(eye_sd.max(0.0));
        if eye_sd < -0.001 {
            warnings_json.push(json!({
                "kind": "occluded_origin",
                "point": "camera_eye",
                "target": kb.id.name,
                "symbol": kb.id.symbol,
                "depth_m": round3(-eye_sd),
            }));
        }
        let origin_sd = point_aabb_signed_dist([0.0, 0.0, 0.0], kb.lo, kb.hi);
        if origin_sd < -0.001 {
            warnings_json.push(json!({
                "kind": "occluded_origin",
                "point": "origin",
                "target": kb.id.name,
                "symbol": kb.id.symbol,
                "depth_m": round3(-origin_sd),
            }));
        }
        kinds_json.push(json!({
            "module": kb.id.module,
            "name": kb.id.name,
            "symbol": kb.id.symbol,
            "draw": draw_label(kb.draw),
            "rows": kb.rows,
            "l_max": round3(kb.l_max),
            "bbox": { "lo": vec3_json(kb.lo), "hi": vec3_json(kb.hi) },
            "lo": vec3_json(kb.lo),
            "hi": vec3_json(kb.hi),
            "center": vec3_json(center),
            "size": vec3_json(size),
            "bbox_screen_frac": round3(screen_frac),
            "screen_v_fill": round3(v_fill),
            "clipped_edges": clip,
        }));
    }

    let mut pairs_json = Vec::new();
    for i in 0..kind_boxes.len() {
        let ca = [0, 1, 2].map(|a| 0.5 * (kind_boxes[i].lo[a] + kind_boxes[i].hi[a]));
        for j in (i + 1)..kind_boxes.len() {
            let cb = [0, 1, 2].map(|a| 0.5 * (kind_boxes[j].lo[a] + kind_boxes[j].hi[a]));
            let c = aabb_clearance(kind_boxes[i].lo, kind_boxes[i].hi, kind_boxes[j].lo, kind_boxes[j].hi);
            pairs_json.push(json!({
                "a": kind_boxes[i].id.name,
                "b": kind_boxes[j].id.name,
                "clearance_m": round3(c),
                "status": if c < 0.0 { "overlap" } else { "separated" },
            }));
            if (0.0005..=0.005).contains(&c) {
                warnings_json.push(json!({
                    "kind": "almost_touch",
                    "a": kind_boxes[i].id.name,
                    "b": kind_boxes[j].id.name,
                    "clearance_m": round3(c),
                }));
            } else if c < -0.001 {
                warnings_json.push(json!({
                    "kind": "interpenetrating",
                    "a": kind_boxes[i].id.name,
                    "b": kind_boxes[j].id.name,
                    "overlap_m": round3(-c),
                }));
            }
            // Detect near-coaxial center alignment (1..10 mm perpendicular offset along any principal axis).
            let mut best_coaxial: Option<(usize, f32)> = None;
            for axis in 0..3 {
                let u = (axis + 1) % 3;
                let v = (axis + 2) % 3;
                let perp = (ca[u] - cb[u]).hypot(ca[v] - cb[v]);
                let axial = (ca[axis] - cb[axis]).abs();
                if (0.001..=0.010).contains(&perp) && axial > perp * 2.0
                    && best_coaxial.is_none_or(|(_, best)| perp < best)
                {
                    best_coaxial = Some((axis, perp));
                }
            }
            if let Some((axis, offset)) = best_coaxial {
                let axis_name = ["x", "y", "z"][axis];
                warnings_json.push(json!({
                    "kind": "almost_coaxial",
                    "a": kind_boxes[i].id.name,
                    "b": kind_boxes[j].id.name,
                    "axis": axis_name,
                    "offset_m": round3(offset),
                }));
            }
        }
    }

    let (scene_screen_frac, scene_clip, min_eye_val, near_clip_risk) = if scene_lo[0].is_finite() {
        let fr = project_aabb(program.camera, time, aspect, scene_lo, scene_hi);
        let d = if min_eye_dist.is_finite() { min_eye_dist } else { 0.0 };
        (round3(screen_area_frac(&fr)), clipped_edges(&fr), json!(round3(d)), d < NEAR_M * 1.5)
    } else {
        (0.0, Vec::new(), Value::Null, false)
    };

    let camera_json = json!({
        "t": round3(time),
        "eye": vec3_json(eye),
        "at": vec3_json(program.camera.at),
        "fov_deg": round3(program.camera.fov.to_degrees()),
        "near_m": round3(NEAR_M),
        "min_eye_dist_m": min_eye_val,
        "near_clip_risk": near_clip_risk,
        "bbox_screen_frac": scene_screen_frac,
        "clipped_edges": scene_clip,
    });

    SpatialData {
        kind_boxes, scene_lo, scene_hi, scene_radius, shadow_mm,
        kinds_json, pairs_json, camera_json, warnings_json,
    }
}

/// Layer-1 CPU-only spatial report embedded in `loft check --json`.
pub(crate) fn l1_spatial(program: &Program, prog: Option<&Prog<'_>>, time: f32) -> Value {
    let data = collect_spatial(program, prog, time);
    json!({
        "kinds": data.kinds_json,
        "camera": data.camera_json,
        "warnings": data.warnings_json,
    })
}

pub(crate) fn run(path: &Path, program: &Program, prog: Option<&Prog<'_>>, time: f32, as_json: bool) -> Result<(), Failure> {
    let data = collect_spatial(program, prog, time);
    let report = json!({
        "scene": path.display().to_string(),
        "t": round3(time),
        "camera_eye": vec3_json(program.camera.eye(time)),
        "camera_at": vec3_json(program.camera.at),
        "camera": data.camera_json,
        "scene_lo": vec3_json(data.scene_lo),
        "scene_hi": vec3_json(data.scene_hi),
        "scene_radius_m": round3(data.scene_radius),
        "shadow_size": program.shadow_size,
        "shadow_mm_per_texel": round3(data.shadow_mm),
        "kinds": data.kinds_json,
        "pairwise": data.pairs_json,
        "warnings": data.warnings_json,
    });

    if as_json {
        println!("{}", serde_json::to_string_pretty(&report).map_err(|e| Failure::Usage(e.to_string()))?);
    } else {
        println!("inspect {} (t={time:.2}s, radius={:.2}m, shadow={}px ~ {:.1} mm/texel)",
            path.display(), data.scene_radius, program.shadow_size, data.shadow_mm);
        let aspect = 16.0 / 9.0;
        for kb in &data.kind_boxes {
            let fr = project_aabb(program.camera, time, aspect, kb.lo, kb.hi);
            let clip = clipped_edges(&fr);
            let v_fill = if fr.v_max.is_finite() { (fr.v_max.min(1.0) - fr.v_min.max(0.0)).max(0.0) * 100.0 } else { 0.0 };
            println!("  {:<14} {:<15} rows {:>2}  L={:.2}  y=[{:+.2},{:+.2}]  x=[{:+.2},{:+.2}]  z=[{:+.2},{:+.2}]  fill={:>4.0}%  clip={:?}",
                kb.id.name, draw_label(kb.draw), kb.rows, kb.l_max, kb.lo[1], kb.hi[1], kb.lo[0], kb.hi[0], kb.lo[2], kb.hi[2], v_fill, clip);
        }
    }
    Ok(())
}
