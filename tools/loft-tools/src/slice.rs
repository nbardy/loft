//! Fast CPU 2D colored cross-section blueprints (`slice`): geometry-only `trace` / `surface` evaluation (zero per-pixel material/table-clone overhead) + 5 cm metric grid.
use crate::dag::{Session, StepOutcome, StepSpec, parse_overrides};
use loft_passes::{
    emit::Aov,
    eval::{Eval, Rigid, RowVal, Val},
    parse::ast::QueryKind,
    pose_field,
    program::Draw,
    rot,
};
use serde_json::{Value, json};
use std::path::Path;

const PALETTE: [[u8; 3]; 8] = [
    [255, 110, 90],  // coral
    [90, 220, 255],  // cyan
    [255, 210, 70],  // gold
    [130, 245, 130], // mint
    [220, 120, 255], // violet
    [255, 155, 65],  // amber
    [110, 165, 255], // sky
    [245, 120, 185], // rose
];

fn parse_plane(spec: &str) -> Result<(usize, f32), String> {
    let (ax, val) = spec.split_once('=').ok_or_else(|| format!("plane `{spec}` must be x=V, y=V, or z=V"))?;
    let axis = match ax.trim() {
        "x" | "X" => 0,
        "y" | "Y" => 1,
        "z" | "Z" => 2,
        _ => return Err(format!("unknown slice axis `{ax}`")),
    };
    let v = val.trim().parse::<f32>().map_err(|_| format!("invalid plane coordinate `{val}`"))?;
    Ok((axis, v))
}

fn put_px(buf: &mut [u8], w: usize, h: usize, x: i32, y: i32, rgb: [u8; 3]) {
    if x < 0 || y < 0 || x as usize >= w || y as usize >= h { return; }
    let o = (y as usize * w + x as usize) * 4;
    buf[o] = rgb[0];
    buf[o + 1] = rgb[1];
    buf[o + 2] = rgb[2];
    buf[o + 3] = 255;
}

fn draw_seg(buf: &mut [u8], w: usize, h: usize, p0: [f32; 2], p1: [f32; 2], rgb: [u8; 3], thick: i32) {
    let steps = ((p1[0] - p0[0]).abs().max((p1[1] - p0[1]).abs()).ceil() as i32).max(1);
    for s in 0..=steps {
        let t = s as f32 / steps as f32;
        let cx = (p0[0] + (p1[0] - p0[0]) * t).round() as i32;
        let cy = (p0[1] + (p1[1] - p0[1]) * t).round() as i32;
        for dy in -thick..=thick {
            for dx in -thick..=thick {
                put_px(buf, w, h, cx + dx, cy + dy, rgb);
            }
        }
    }
}

fn transform_pt(r: &Rigid, p: [f32; 3]) -> [f32; 3] {
    let q = rot(r, p);
    [q[0] + r.t[0], q[1] + r.t[1], q[2] + r.t[2]]
}

fn v3_val(p: [f32; 3]) -> Val<f32> { Val::V(vec![p[0], p[1], p[2]], 0.0) }

pub fn run(session: &mut Session, scene: &Path, step: &StepSpec) -> Result<StepOutcome, String> {
    let plane_str = step.args.get("plane").and_then(Value::as_str).unwrap_or("x=0");
    let (axis, plane_val) = parse_plane(plane_str)?;
    let res = step.args.get("res").and_then(Value::as_u64).unwrap_or(256) as usize;
    let overrides = step.args.get("set").map(parse_overrides).unwrap_or_default();
    let out_rel = step.args.get("out").and_then(Value::as_str).map(str::to_owned)
        .unwrap_or_else(|| format!("{}.webp", step.id));
    let out_path = session.resolve_out(&out_rel);

    let (u_ax, v_ax) = match axis {
        0 => (2usize, 1usize),
        1 => (0usize, 2usize),
        _ => (0usize, 1usize),
    };

    let entry = session.compile(scene, &overrides, Aov::Beauty)?;
    let p = &entry.program;

    let (u_min, u_max, v_min, v_max) = if let Some(arr) = step.args.get("bounds").and_then(Value::as_array)
        && arr.len() == 4
    {
        (
            arr[0].as_f64().unwrap_or(-1.0) as f32,
            arr[1].as_f64().unwrap_or(1.0) as f32,
            arr[2].as_f64().unwrap_or(0.0) as f32,
            arr[3].as_f64().unwrap_or(2.5) as f32,
        )
    } else {
        let (mut ulo, mut uhi, mut vlo, mut vhi) = (f32::INFINITY, f32::NEG_INFINITY, f32::INFINITY, f32::NEG_INFINITY);
        for inst in &p.instances {
            let span = (inst.hi[u_ax] - inst.lo[u_ax]).max(inst.hi[v_ax] - inst.lo[v_ax]);
            if span > 10.0 { continue; }
            if inst.lo[axis] <= plane_val + 0.05 && inst.hi[axis] >= plane_val - 0.05 {
                ulo = ulo.min(inst.lo[u_ax]);
                uhi = uhi.max(inst.hi[u_ax]);
                vlo = vlo.min(inst.lo[v_ax]);
                vhi = vhi.max(inst.hi[v_ax]);
            }
        }
        if !ulo.is_finite() { (-1.0, 1.0, 0.0, 2.5) } else {
            let pad = 0.08 * (uhi - ulo).max(vhi - vlo).max(0.2);
            let side = (uhi - ulo + 2.0 * pad).max(vhi - vlo + 2.0 * pad);
            let cu = 0.5 * (ulo + uhi);
            let cv = 0.5 * (vlo + vhi);
            (cu - 0.5 * side, cu + 0.5 * side, cv - 0.5 * side, cv + 0.5 * side)
        }
    };

    let mut rgba = vec![0u8; res * res * 4];
    let du = (u_max - u_min) / res as f32;
    let dv = (v_max - v_min) / res as f32;
    let px_m = du.max(dv);

    // 1. Dark blueprint background + 5 cm minor / 25 cm major metric grid.
    for py in 0..res {
        let v_world = v_max - (py as f32 + 0.5) * dv;
        for px in 0..res {
            let u_world = u_min + (px as f32 + 0.5) * du;
            let major = (u_world / 0.25 - (u_world / 0.25).round()).abs() * 0.25 < px_m * 0.75
                || (v_world / 0.25 - (v_world / 0.25).round()).abs() * 0.25 < px_m * 0.75;
            let minor = (u_world / 0.05 - (u_world / 0.05).round()).abs() * 0.05 < px_m * 0.55
                || (v_world / 0.05 - (v_world / 0.05).round()).abs() * 0.05 < px_m * 0.55;
            let bg = if major { [36, 44, 62] } else if minor { [22, 27, 38] } else { [12, 15, 22] };
            put_px(&mut rgba, res, res, px as i32, py as i32, bg);
        }
    }

    // Build ONE geometry-only CPU evaluator for the entire slice (zero per-pixel material/table-clone cost!).
    let prog = entry.compiled.prog();
    let mut ev = Eval::<f32>::new(&prog, &entry.compiled.types, entry.compiled.tables.clone(), &[]);
    ev.luts = &entry.compiled.luts;

    let mut legend = Vec::new();
    let filter_kinds: Option<Vec<String>> = step.args.get("kinds").and_then(Value::as_array)
        .map(|a| a.iter().filter_map(|x| x.as_str().map(str::to_owned)).collect());

    for (kid, kind) in p.kinds.iter().enumerate() {
        if let Some(ref flt) = filter_kinds && !flt.iter().any(|n| n == &kind.name) { continue; }
        let (table, kname) = &entry.compiled.drawn[kid];
        let kdecl = prog.kinds[kname.as_str()];
        let sp = kdecl.name.span;
        let col = PALETTE[kid % PALETTE.len()];
        let fill = [col[0] / 3 + 12, col[1] / 3 + 12, col[2] / 3 + 12];

        match kind.draw {
            Draw::Traced | Draw::Analytic => {
                let Some(trace_fn) = kdecl.query(QueryKind::Trace) else { continue; };
                let rows: Vec<_> = p.instances.iter().filter(|i| i.kind == kid as u32
                    && i.lo[axis] <= plane_val + px_m && i.hi[axis] >= plane_val - px_m).collect();
                if rows.is_empty() { continue; }

                // Pre-extract per-row inverse poses once.
                let row_data: Vec<_> = rows.iter().map(|inst| {
                    let row = inst.row as usize;
                    let pose = pose_field(kdecl).map_or_else(|| Rigid::yaw([0.0; 3], 0.0), |fi| {
                        let RowVal::X(xf) = entry.compiled.tables[*table][row][fi] else { unreachable!("pose") };
                        xf
                    });
                    (*inst, Val::Row(*table, row), pose.inv())
                }).collect();

                // Coarse-to-fine 4x4 block skip using exact Lipschitz L!
                let block = 4usize;
                let block_r = px_m * (block as f32) * 0.75;
                let l_max = kind.lipschitz.iter().copied().fold(1.0f32, f32::max).max(1.0);
                let mut hits = 0usize;

                for by in (0..res).step_by(block) {
                    let y_end = (by + block).min(res);
                    let vc = v_max - (0.5 * (by + y_end) as f32) * dv;
                    for bx in (0..res).step_by(block) {
                        let x_end = (bx + block).min(res);
                        let uc = u_min + (0.5 * (bx + x_end) as f32) * du;
                        let mut pc = [0.0f32; 3];
                        pc[axis] = plane_val;
                        pc[u_ax] = uc;
                        pc[v_ax] = vc;

                        // Check active rows at block center first.
                        let mut active = Vec::new();
                        let mut block_d = f32::INFINITY;
                        for (ri, (inst, me, to_local)) in row_data.iter().enumerate() {
                            if uc + block_r < inst.lo[u_ax] || uc - block_r > inst.hi[u_ax]
                                || vc + block_r < inst.lo[v_ax] || vc - block_r > inst.hi[v_ax]
                            {
                                continue;
                            }
                            let pl = transform_pt(to_local, pc);
                            if let Ok(Val::S(d)) = ev.call_fn(trace_fn, vec![me.clone(), v3_val(pl)], sp) {
                                block_d = block_d.min(d);
                                if d <= block_r * l_max + px_m * 2.0 {
                                    active.push(ri);
                                }
                            }
                        }
                        if active.is_empty() { continue; }
                        // Deep inside solid: fill whole 4x4 block in 1 eval!
                        if block_d < -(block_r * l_max + px_m * 2.0) {
                            for py in by..y_end {
                                for px in bx..x_end {
                                    put_px(&mut rgba, res, res, px as i32, py as i32, fill);
                                    hits += 1;
                                }
                            }
                            continue;
                        }
                        // Near boundary: evaluate exact pixels inside 4x4 block.
                        for py in by..y_end {
                            let vw = v_max - (py as f32 + 0.5) * dv;
                            for px in bx..x_end {
                                let uw = u_min + (px as f32 + 0.5) * du;
                                let mut pt = [0.0f32; 3];
                                pt[axis] = plane_val;
                                pt[u_ax] = uw;
                                pt[v_ax] = vw;
                                let mut d_min = f32::INFINITY;
                                for &ri in &active {
                                    let (_, ref me, ref to_local) = row_data[ri];
                                    let pl = transform_pt(to_local, pt);
                                    if let Ok(Val::S(d)) = ev.call_fn(trace_fn, vec![me.clone(), v3_val(pl)], sp) {
                                        d_min = d_min.min(d);
                                    }
                                }
                                if d_min <= px_m * 1.15 {
                                    hits += 1;
                                    let rgb = if d_min >= -px_m * 1.15 { col } else { fill };
                                    put_px(&mut rgba, res, res, px as i32, py as i32, rgb);
                                }
                            }
                        }
                    }
                }
                legend.push(json!({ "kind": kind.name, "type": "sdf", "rgb": col, "slice_pixels": hits }));
            }
            Draw::Surface { nu, nv } => {
                let Some(surf_fn) = kdecl.query(QueryKind::Surface) else { continue; };
                let su = (nu as usize).clamp(24, 72);
                let sv = (nv as usize).clamp(20, 48);
                let mut segs = 0usize;
                for row in 0..kind.n_rows as usize {
                    let me = Val::Row(*table, row);
                    let pose = pose_field(kdecl).map_or_else(|| Rigid::yaw([0.0; 3], 0.0), |fi| {
                        let RowVal::X(xf) = entry.compiled.tables[*table][row][fi] else { unreachable!("pose") };
                        xf
                    });
                    let mut grid = vec![[0.0f32; 3]; (su + 1) * (sv + 1)];
                    for iv in 0..=sv {
                        let vf = iv as f32 / sv as f32;
                        for iu in 0..=su {
                            let uf = iu as f32 / su as f32;
                            if let Ok(Val::V(c, _)) = ev.call_fn(surf_fn, vec![me.clone(), Val::S(uf), Val::S(vf)], sp)
                                && c.len() >= 3
                            {
                                grid[iv * (su + 1) + iu] = transform_pt(&pose, [c[0], c[1], c[2]]);
                            }
                        }
                    }
                    let to_px = |p3: [f32; 3]| -> [f32; 2] {
                        [(p3[u_ax] - u_min) / du, (v_max - p3[v_ax]) / dv]
                    };
                    let mut cut_tri = |a: [f32; 3], b: [f32; 3], c: [f32; 3]| {
                        let pts = [a, b, c];
                        let ds = [a[axis] - plane_val, b[axis] - plane_val, c[axis] - plane_val];
                        let mut crossings = Vec::new();
                        for (i0, i1) in [(0, 1), (1, 2), (2, 0)] {
                            if (ds[i0] <= 0.0 && ds[i1] > 0.0) || (ds[i1] <= 0.0 && ds[i0] > 0.0) {
                                let t = ds[i0] / (ds[i0] - ds[i1]);
                                crossings.push([0, 1, 2].map(|k| pts[i0][k] + (pts[i1][k] - pts[i0][k]) * t));
                            }
                        }
                        if crossings.len() == 2 {
                            draw_seg(&mut rgba, res, res, to_px(crossings[0]), to_px(crossings[1]), col, 1);
                            segs += 1;
                        }
                    };
                    for iv in 0..sv {
                        for iu in 0..su {
                            let p00 = grid[iv * (su + 1) + iu];
                            let p10 = grid[iv * (su + 1) + iu + 1];
                            let p01 = grid[(iv + 1) * (su + 1) + iu];
                            let p11 = grid[(iv + 1) * (su + 1) + iu + 1];
                            cut_tri(p00, p10, p11);
                            cut_tri(p00, p11, p01);
                        }
                    }
                }
                legend.push(json!({ "kind": kind.name, "type": "surface", "rgb": col, "cross_segments": segs }));
            }
            Draw::Mesh { .. } => {
                legend.push(json!({ "kind": kind.name, "type": "mesh", "rgb": col }));
            }
        }
    }

    crate::render::write_still(&out_path, (res as u32, res as u32), &rgba)?;
    Ok(StepOutcome {
        id: step.id.clone(),
        tool: step.tool.clone(),
        status: "ok".into(),
        elapsed_ms: 0.0,
        artifacts: vec![out_path.display().to_string()],
        metrics: json!({
            "plane": plane_str, "res": res,
            "u_bounds": [u_min, u_max], "v_bounds": [v_min, v_max],
            "legend": legend,
        }),
        message: None,
    })
}
