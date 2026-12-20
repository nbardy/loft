//! `loft inspect` & Layer-1 (`l1_spatial`) CPU spatial, framing, and pairwise contact checks.
use crate::budget::Failure;
use loft_parse::ast::SymbolIdentity;
use loft_passes::{Prog, diagnostics::decode_symbol_identity, program::{Draw, Orbit, Program}};
use serde_json::{Value, json};
use std::path::Path;

const NEAR_M: f32 = 0.05;
const ASPECT: f32 = 16.0 / 9.0;

fn sub(a: [f32; 3], b: [f32; 3]) -> [f32; 3] { [a[0] - b[0], a[1] - b[1], a[2] - b[2]] }
fn dot(a: [f32; 3], b: [f32; 3]) -> f32 { a[0] * b[0] + a[1] * b[1] + a[2] * b[2] }
fn cross(a: [f32; 3], b: [f32; 3]) -> [f32; 3] { [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]] }
fn norm(a: [f32; 3]) -> [f32; 3] { let l = dot(a, a).sqrt().max(1e-6); [a[0] / l, a[1] / l, a[2] / l] }
fn r3(v: f32) -> f64 { (f64::from(v) * 1000.0).round() / 1000.0 }
fn v3(v: [f32; 3]) -> Value { json!([r3(v[0]), r3(v[1]), r3(v[2])]) }

fn aabb_clearance(a_lo: [f32; 3], a_hi: [f32; 3], b_lo: [f32; 3], b_hi: [f32; 3]) -> f32 {
    let (mut gap_sq, mut min_pen) = (0.0f32, f32::INFINITY);
    for i in 0..3 {
        let sep = (b_lo[i] - a_hi[i]).max(a_lo[i] - b_hi[i]);
        if sep > 0.0 { gap_sq += sep * sep; } else { min_pen = min_pen.min(-sep); }
    }
    if gap_sq > 0.0 { gap_sq.sqrt() } else { -min_pen }
}

fn point_aabb_sd(p: [f32; 3], lo: [f32; 3], hi: [f32; 3]) -> f32 {
    let (mut out_sq, mut inside) = (0.0f32, f32::NEG_INFINITY);
    for i in 0..3 {
        let d = (lo[i] - p[i]).max(p[i] - hi[i]);
        if d > 0.0 { out_sq += d * d; }
        inside = inside.max(d);
    }
    if out_sq > 0.0 { out_sq.sqrt() } else { inside }
}

struct Framing { u: [f32; 2], v: [f32; 2], behind: bool }

fn project_aabb(cam: Orbit, t: f32, lo: [f32; 3], hi: [f32; 3]) -> Framing {
    let eye = cam.eye(t);
    let f = norm(sub(cam.at, eye));
    let s = norm(cross(f, [0.0, 1.0, 0.0]));
    let u_ax = cross(s, f);
    let tan_y = (0.5 * cam.fov).tan().max(1e-4);
    let (tan_x, mut u, mut v, mut behind) = (tan_y * ASPECT, [f32::INFINITY, f32::NEG_INFINITY], [f32::INFINITY, f32::NEG_INFINITY], false);
    for mask in 0..8usize {
        let p = [0, 1, 2].map(|a| if (mask >> a) & 1 == 0 { lo[a] } else { hi[a] });
        let d = sub(p, eye);
        let z = dot(d, f);
        if z <= NEAR_M { behind = true; continue; }
        let (su, sv) = (0.5 + 0.5 * dot(d, s) / (z * tan_x), 0.5 - 0.5 * dot(d, u_ax) / (z * tan_y));
        (u[0], u[1], v[0], v[1]) = (u[0].min(su), u[1].max(su), v[0].min(sv), v[1].max(sv));
    }
    Framing { u, v, behind }
}

fn clipped(fr: &Framing) -> Vec<&'static str> {
    [(fr.behind, "behind_camera"), (fr.u[0] < 0.0, "left"), (fr.u[1] > 1.0, "right"), (fr.v[0] < 0.0, "top"), (fr.v[1] > 1.0, "bottom")]
        .into_iter().filter_map(|(on, tag)| on.then_some(tag)).collect()
}

fn area_vfill(fr: &Framing) -> (f32, f32) {
    if !fr.u[1].is_finite() || !fr.v[1].is_finite() { return (0.0, 0.0); }
    let (w, h) = ((fr.u[1].min(1.0) - fr.u[0].max(0.0)).max(0.0), (fr.v[1].min(1.0) - fr.v[0].max(0.0)).max(0.0));
    (w * h, h)
}

fn draw_label(d: Draw) -> String {
    match d {
        Draw::Analytic => "Analytic".into(),
        Draw::Traced => "Traced".into(),
        Draw::Surface { nu, nv } => format!("Surface({nu}x{nv})"),
        Draw::Mesh { vertices } => format!("Mesh({vertices}v)"),
    }
}

struct KindBox { id: SymbolIdentity, lo: [f32; 3], hi: [f32; 3], rows: usize, draw: Draw, l_max: f32 }

struct Spatial {
    boxes: Vec<KindBox>, scene_lo: [f32; 3], scene_hi: [f32; 3], radius: f32, shadow_mm: f32,
    kinds: Vec<Value>, pairs: Vec<Value>, camera: Value, warnings: Vec<Value>,
}

fn analyze(program: &Program, prog: Option<&Prog<'_>>, time: f32) -> Spatial {
    let (mut boxes, mut scene_lo, mut scene_hi) = (Vec::new(), [f32::INFINITY; 3], [f32::NEG_INFINITY; 3]);
    for (idx, k) in program.kinds.iter().enumerate() {
        let (mut lo, mut hi, mut rows) = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3], 0usize);
        for inst in program.instances.iter().filter(|i| i.kind == idx as u32) {
            rows += 1;
            for a in 0..3 {
                (lo[a], hi[a]) = (lo[a].min(inst.lo[a]), hi[a].max(inst.hi[a]));
                (scene_lo[a], scene_hi[a]) = (scene_lo[a].min(inst.lo[a]), scene_hi[a].max(inst.hi[a]));
            }
        }
        if rows > 0 {
            let l_max = k.lipschitz.iter().copied().fold(0.0f32, f32::max);
            let id = prog.map_or_else(|| decode_symbol_identity(&k.name), |p| p.symbol_identity(&k.name));
            boxes.push(KindBox { id, lo, hi, rows, draw: k.draw, l_max });
        }
    }
    let radius = if scene_lo[0].is_finite() { let d = sub(scene_hi, scene_lo); 0.5 * dot(d, d).sqrt() + 0.05 } else { 0.0 };
    let shadow_mm = if program.shadow_size > 0 { 2.0 * radius * 1000.0 / program.shadow_size as f32 } else { 0.0 };
    let (eye, mut min_eye, mut kinds, mut warnings) = (program.camera.eye(time), f32::INFINITY, Vec::with_capacity(boxes.len()), Vec::new());

    for kb in &boxes {
        let (size, center) = (sub(kb.hi, kb.lo), [0, 1, 2].map(|a| 0.5 * (kb.lo[a] + kb.hi[a])));
        let fr = project_aabb(program.camera, time, kb.lo, kb.hi);
        let (area, v_fill) = area_vfill(&fr);
        let eye_sd = point_aabb_sd(eye, kb.lo, kb.hi);
        min_eye = min_eye.min(eye_sd.max(0.0));
        for (point, sd) in [("camera_eye", eye_sd), ("origin", point_aabb_sd([0.0; 3], kb.lo, kb.hi))] {
            if sd < -0.001 {
                warnings.push(json!({ "kind": "occluded_origin", "point": point, "target": kb.id.name, "symbol": kb.id.symbol, "depth_m": r3(-sd) }));
            }
        }
        kinds.push(json!({
            "module": kb.id.module, "name": kb.id.name, "symbol": kb.id.symbol, "draw": draw_label(kb.draw),
            "rows": kb.rows, "l_max": r3(kb.l_max), "bbox": { "lo": v3(kb.lo), "hi": v3(kb.hi) },
            "lo": v3(kb.lo), "hi": v3(kb.hi), "center": v3(center), "size": v3(size),
            "bbox_screen_frac": r3(area), "screen_v_fill": r3(v_fill), "clipped_edges": clipped(&fr),
        }));
    }

    let mut pairs = Vec::new();
    for i in 0..boxes.len() {
        let ca = [0, 1, 2].map(|a| 0.5 * (boxes[i].lo[a] + boxes[i].hi[a]));
        for j in (i + 1)..boxes.len() {
            let cb = [0, 1, 2].map(|a| 0.5 * (boxes[j].lo[a] + boxes[j].hi[a]));
            let c = aabb_clearance(boxes[i].lo, boxes[i].hi, boxes[j].lo, boxes[j].hi);
            let (na, nb) = (&boxes[i].id.name, &boxes[j].id.name);
            pairs.push(json!({ "a": na, "b": nb, "clearance_m": r3(c), "status": if c < 0.0 { "overlap" } else { "separated" } }));
            if (0.0005..=0.005).contains(&c) { warnings.push(json!({ "kind": "almost_touch", "a": na, "b": nb, "clearance_m": r3(c) })); }
            else if c < -0.001 { warnings.push(json!({ "kind": "interpenetrating", "a": na, "b": nb, "overlap_m": r3(-c) })); }
            if let Some((axis, off)) = (0..3).filter_map(|ax| {
                let (p, al) = ((ca[(ax + 1) % 3] - cb[(ax + 1) % 3]).hypot(ca[(ax + 2) % 3] - cb[(ax + 2) % 3]), (ca[ax] - cb[ax]).abs());
                ((0.001..=0.010).contains(&p) && al > p * 2.0).then_some((ax, p))
            }).min_by(|a, b| a.1.total_cmp(&b.1)) {
                let axis_name = ["x", "y", "z"][axis];
                warnings.push(json!({ "kind": "almost_coaxial", "a": na, "b": nb, "axis": axis_name, "offset_m": r3(off) }));
            }
        }
    }

    let (scene_frac, scene_clip, min_eye_val, near_risk) = if scene_lo[0].is_finite() {
        let fr = project_aabb(program.camera, time, scene_lo, scene_hi);
        let d = if min_eye.is_finite() { min_eye } else { 0.0 };
        (r3(area_vfill(&fr).0), clipped(&fr), json!(r3(d)), d < NEAR_M * 1.5)
    } else { (0.0, Vec::new(), Value::Null, false) };

    let camera = json!({
        "t": r3(time), "eye": v3(eye), "at": v3(program.camera.at), "fov_deg": r3(program.camera.fov.to_degrees()),
        "near_m": r3(NEAR_M), "min_eye_dist_m": min_eye_val, "near_clip_risk": near_risk,
        "bbox_screen_frac": scene_frac, "clipped_edges": scene_clip,
    });
    Spatial { boxes, scene_lo, scene_hi, radius, shadow_mm, kinds, pairs, camera, warnings }
}

pub(crate) fn l1_spatial(program: &Program, prog: Option<&Prog<'_>>, time: f32) -> Value {
    let d = analyze(program, prog, time);
    json!({ "kinds": d.kinds, "camera": d.camera, "warnings": d.warnings })
}

pub(crate) fn run(path: &Path, program: &Program, prog: Option<&Prog<'_>>, time: f32, as_json: bool) -> Result<(), Failure> {
    let d = analyze(program, prog, time);
    if as_json {
        let report = json!({
            "scene": path.display().to_string(), "t": r3(time), "camera_eye": v3(program.camera.eye(time)),
            "camera_at": v3(program.camera.at), "camera": d.camera, "scene_lo": v3(d.scene_lo), "scene_hi": v3(d.scene_hi),
            "scene_radius_m": r3(d.radius), "shadow_size": program.shadow_size, "shadow_mm_per_texel": r3(d.shadow_mm),
            "kinds": d.kinds, "pairwise": d.pairs, "warnings": d.warnings,
        });
        println!("{}", serde_json::to_string_pretty(&report).map_err(|e| Failure::Usage(e.to_string()))?);
    } else {
        println!("inspect {} (t={time:.2}s, radius={:.2}m, shadow={}px ~ {:.1} mm/texel)",
            path.display(), d.radius, program.shadow_size, d.shadow_mm);
        for kb in &d.boxes {
            let fr = project_aabb(program.camera, time, kb.lo, kb.hi);
            println!("  {:<14} {:<15} rows {:>2}  L={:.2}  y=[{:+.2},{:+.2}]  x=[{:+.2},{:+.2}]  z=[{:+.2},{:+.2}]  fill={:>4.0}%  clip={:?}",
                kb.id.name, draw_label(kb.draw), kb.rows, kb.l_max, kb.lo[1], kb.hi[1], kb.lo[0], kb.hi[0], kb.lo[2], kb.hi[2],
                area_vfill(&fr).1 * 100.0, clipped(&fr));
        }
    }
    Ok(())
}
