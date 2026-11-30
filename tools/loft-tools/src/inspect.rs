//! CPU spatial X-ray (`inspect`): exact bounds, shadow density, framing, and optional gate thresholds.
use crate::dag::{Session, StepOutcome, StepSpec, Warnings, max_bound, parse_overrides};
use loft_passes::{emit::Aov, program::{AuthoredRun, Draw, Orbit, Pass}};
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
fn r3(v: f32) -> f64 { (f64::from(v) * 1000.0).round() / 1000.0 }
fn v3j(v: [f32; 3]) -> Value { json!([r3(v[0]), r3(v[1]), r3(v[2])]) }

fn aabb_clearance(a_lo: [f32; 3], a_hi: [f32; 3], b_lo: [f32; 3], b_hi: [f32; 3]) -> f32 {
    let (mut gap_sq, mut min_pen) = (0.0f32, f32::INFINITY);
    for i in 0..3 {
        let sep = (b_lo[i] - a_hi[i]).max(a_lo[i] - b_hi[i]);
        if sep > 0.0 { gap_sq += sep * sep; } else { min_pen = min_pen.min(-sep); }
    }
    if gap_sq > 0.0 { gap_sq.sqrt() } else { -min_pen }
}

fn project_aabb(cam: Orbit, t: f32, aspect: f32, lo: [f32; 3], hi: [f32; 3]) -> (f32, Vec<&'static str>) {
    let eye = cam.eye(t);
    let f = norm(sub(cam.at, eye));
    let s = norm(cross(f, [0.0, 1.0, 0.0]));
    let u = cross(s, f);
    let tan_y = (0.5 * cam.fov).tan().max(1e-4);
    let tan_x = tan_y * aspect;
    let (mut u_min, mut u_max, mut v_min, mut v_max, mut behind) = (f32::INFINITY, f32::NEG_INFINITY, f32::INFINITY, f32::NEG_INFINITY, false);
    for ix in 0..2 {
        for iy in 0..2 {
            for iz in 0..2 {
                let p = [if ix == 0 { lo[0] } else { hi[0] }, if iy == 0 { lo[1] } else { hi[1] }, if iz == 0 { lo[2] } else { hi[2] }];
                let d = sub(p, eye);
                let z = dot(d, f);
                if z <= 0.05 { behind = true; continue; }
                u_min = u_min.min(0.5 + 0.5 * (dot(d, s) / (z * tan_x)));
                u_max = u_max.max(0.5 + 0.5 * (dot(d, s) / (z * tan_x)));
                v_min = v_min.min(0.5 - 0.5 * (dot(d, u) / (z * tan_y)));
                v_max = v_max.max(0.5 - 0.5 * (dot(d, u) / (z * tan_y)));
            }
        }
    }
    let mut clip = Vec::new();
    if behind { clip.push("behind_camera"); }
    if u_min < 0.0 { clip.push("left"); }
    if u_max > 1.0 { clip.push("right"); }
    if v_min < 0.0 { clip.push("top"); }
    if v_max > 1.0 { clip.push("bottom"); }
    let v_fill = if v_max.is_finite() { (v_max.min(1.0) - v_min.max(0.0)).max(0.0) } else { 0.0 };
    (v_fill, clip)
}

fn draw_label(d: Draw) -> String {
    match d {
        Draw::Analytic => "Analytic".into(),
        Draw::Traced => "Traced".into(),
        Draw::Surface { nu, nv } => format!("Surface({nu}x{nv})"),
        Draw::Mesh { vertices } => format!("Mesh({vertices}v)"),
    }
}

pub fn run(session: &mut Session, scene: &Path, step: &StepSpec) -> Result<StepOutcome, String> {
    let t = step.args.get("t").and_then(Value::as_f64).unwrap_or(0.0) as f32;
    let overrides = step.args.get("set").map(parse_overrides).unwrap_or_default();
    let max_shadow_mm = step.args.get("max_shadow_mm").and_then(Value::as_f64);
    let max_l_cap = step.args.get("max_l").and_then(Value::as_f64);
    let max_derive_s = step.args.get("max_derive_s").and_then(Value::as_f64);

    let entry = session.compile(scene, &overrides, Aov::Beauty)?;
    let p = &entry.program;
    let total_derive_s: f64 = (entry.report.kinds.iter().map(|k| k.derive_s).sum::<f64>() * 1000.0).round() / 1000.0;

    let mut boxes = Vec::new();
    let (mut slo, mut shi) = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3]);
    let global_l_max = entry.global_l_max;
    let mut warnings = Warnings::default();
    warnings.check_bound(global_l_max);
    for (id, k) in p.kinds.iter().enumerate() {
        let (mut lo, mut hi, mut n) = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3], 0usize);
        for inst in p.instances.iter().filter(|i| i.kind == id as u32) {
            n += 1;
            for a in 0..3 {
                lo[a] = lo[a].min(inst.lo[a]);
                hi[a] = hi[a].max(inst.hi[a]);
                slo[a] = slo[a].min(inst.lo[a]);
                shi[a] = shi[a].max(inst.hi[a]);
            }
        }
        if n > 0 {
            let l_max = max_bound(k.lipschitz.iter().copied());
            boxes.push((k.name.clone(), lo, hi, n, k.draw, l_max));
        }
    }
    let radius = if slo[0].is_finite() { let d = sub(shi, slo); 0.5 * dot(d, d).sqrt() + 0.05 } else { 0.0 };
    // Compute TRUE shadow frustum radius strictly from `Pass::Shadow(ids)` casters (matching `bundle.rs`)!
    let shadow_radius = p.passes.iter().find_map(|pass| {
        let Pass::Shadow(ids) = pass else { return None };
        let (mut lo, mut hi) = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3]);
        for inst in p.instances.iter().filter(|i| ids.contains(&i.kind)) {
            for a in 0..3 { lo[a] = lo[a].min(inst.lo[a]); hi[a] = hi[a].max(inst.hi[a]); }
        }
        lo[0].is_finite().then(|| { let d = sub(hi, lo); 0.5 * dot(d, d).sqrt() + 0.05 })
    }).unwrap_or(radius);
    let shadow_mm = if p.shadow_size > 0 { 2.0 * shadow_radius * 1000.0 / p.shadow_size as f32 } else { 0.0 };

    // Audit authored GPU physics/render passes & storage table memory budgets!
    let mut gpu_tables = Vec::new();
    let mut gpu_table_kib = 0.0f64;
    for (name, tid) in &p.compute.tables {
        if let Some(t) = p.compute.bundle.tables.iter().find(|t| t.id == *tid) {
            let kib = (f64::from(t.capacity) * f64::from(t.stride_bytes) / 1024.0 * 10.0).round() / 10.0;
            gpu_table_kib += kib;
            gpu_tables.push(json!({ "name": name, "capacity": t.capacity, "stride_bytes": t.stride_bytes, "kib": kib }));
        }
    }
    let authored_passes: Vec<Value> = p.passes.iter().filter_map(|pass| {
        let Pass::Authored(a) = pass else { return None };
        let info = match &a.run {
            AuthoredRun::Compute { entry, .. } => json!({ "label": a.label, "kind": "compute", "entry": entry }),
            AuthoredRun::FullScreen { vertex, fragment, targets } => json!({
                "label": a.label, "kind": "draw", "vertex": vertex, "fragment": fragment,
                "vertices": targets.as_ref().and_then(|t| t.vertices).unwrap_or(3),
                "colors": targets.as_ref().map(|t| &t.colors),
                "depth": targets.as_ref().and_then(|t| t.depth.as_deref()),
            }),
        };
        Some(info)
    }).collect();

    let mut kinds = Vec::new();
    for (name, lo, hi, rows, draw, l_max) in &boxes {
        let (fill, clip) = project_aabb(p.camera, t, 16.0 / 9.0, *lo, *hi);
        let rep = entry.report.kinds.iter().find(|k| k.name == *name);
        let derive_s = rep.map_or(0.0, |r| (r.derive_s * 1000.0).round() / 1000.0);
        let bound_evals = rep.map_or(0, |r| r.evals);
        kinds.push(json!({
            "name": name, "draw": draw_label(*draw), "rows": rows, "l_max": r3(*l_max),
            "derive_s": derive_s, "bound_evals": bound_evals,
            "lo": v3j(*lo), "hi": v3j(*hi), "screen_v_fill": r3(fill), "clipped_edges": clip,
        }));
    }
    let mut pairs = Vec::new();
    for i in 0..boxes.len() {
        for j in (i + 1)..boxes.len() {
            let c = aabb_clearance(boxes[i].1, boxes[i].2, boxes[j].1, boxes[j].2);
            pairs.push(json!({ "a": boxes[i].0, "b": boxes[j].0, "clearance_m": r3(c) }));
        }
    }

    let mut fails = Vec::new();
    if let Some(lim) = max_shadow_mm && f64::from(shadow_mm) > lim {
        fails.push(format!("shadow_mm_per_texel {shadow_mm:.2} > max_shadow_mm {lim:.2}"));
    }
    if let Some(lim) = max_l_cap && (!global_l_max.is_finite() || f64::from(global_l_max) > lim) {
        fails.push(format!("global_l_max {global_l_max:.3} > max_l {lim:.3}"));
    }
    if let Some(lim) = max_derive_s && total_derive_s > lim {
        fails.push(format!("total_derive_s {total_derive_s:.3} > max_derive_s {lim:.3}"));
    }

    let status = if fails.is_empty() { "ok" } else { "fail" }.to_owned();
    Ok(StepOutcome {
        id: step.id.clone(),
        tool: step.tool.clone(),
        status,
        elapsed_ms: 0.0,
        artifacts: vec![],
        metrics: json!({
            "t": r3(t), "scene_radius_m": r3(radius), "shadow_radius_m": r3(shadow_radius),
            "shadow_size": p.shadow_size, "shadow_mm_per_texel": r3(shadow_mm),
            "warnings": warnings, "global_l_max": r3(global_l_max), "total_derive_s": total_derive_s,
            "gpu_table_kib": (gpu_table_kib * 10.0).round() / 10.0,
            "gpu_tables": gpu_tables, "authored_passes": authored_passes,
            "kinds": kinds, "pairwise": pairs,
        }),
        message: if fails.is_empty() { None } else { Some(fails.join("; ")) },
    })
}
