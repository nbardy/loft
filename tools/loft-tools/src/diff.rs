//! Visual regression & iteration diff tool (`diff`): computes MAE, RMSE, PSNR, `% changed`,
//! and outputs a 3-panel `[Before | 4x Amplified Heat-Map | After]` comparison PNG.
use crate::dag::{Session, StepOutcome, StepSpec};
use serde_json::{Value, json};
use std::path::Path;

fn heat_rgb(v: f32) -> [u8; 3] {
    let t = v.clamp(0.0, 1.0);
    // Dark slate -> cyan -> gold -> hot crimson
    if t < 0.25 {
        let u = t / 0.25;
        [(16.0 * (1.0 - u)) as u8, (20.0 + 180.0 * u) as u8, (30.0 + 210.0 * u) as u8]
    } else if t < 0.6 {
        let u = (t - 0.25) / 0.35;
        [(250.0 * u) as u8, (200.0 + 35.0 * u) as u8, (240.0 * (1.0 - u)) as u8]
    } else {
        let u = (t - 0.6) / 0.4;
        [255, (235.0 * (1.0 - u * 0.85)) as u8, (40.0 * u) as u8]
    }
}

pub fn run(session: &mut Session, _scene: &Path, step: &StepSpec) -> Result<StepOutcome, String> {
    let a_str = step.args.get("a").and_then(Value::as_str).ok_or("diff requires args.a")?;
    let b_str = step.args.get("b").and_then(Value::as_str).ok_or("diff requires args.b")?;
    let out_rel = step.args.get("out").and_then(Value::as_str).map(str::to_owned)
        .unwrap_or_else(|| format!("{}.webp", step.id));
    let gain = step.args.get("gain").and_then(Value::as_f64).unwrap_or(4.0) as f32;
    let max_mae = step.args.get("max_mae").and_then(Value::as_f64);

    let a_path = session.resolve_out(a_str);
    let b_path = session.resolve_out(b_str);
    let out_path = session.resolve_out(&out_rel);

    let ((wa, ha), pa) = loft_cli::read_png(&a_path)?;
    let ((wb, hb), pb) = loft_cli::read_png(&b_path)?;
    if (wa, ha) != (wb, hb) {
        return Err(format!("diff size mismatch: {} is {wa}x{ha}, {} is {wb}x{hb}", a_path.display(), b_path.display()));
    }

    let n = (wa as usize) * (ha as usize);
    let (mut sum_abs, mut sum_sq, mut changed, mut max_delta) = (0.0f64, 0.0f64, 0usize, 0u8);
    let cw = wa * 3;
    let mut canvas = vec![0u8; (cw as usize) * (ha as usize) * 4];

    for y in 0..ha as usize {
        for x in 0..wa as usize {
            let si = (y * wa as usize + x) * 4;
            let a = &pa[si..si + 4];
            let b = &pb[si..si + 4];
            let dr = a[0].abs_diff(b[0]);
            let dg = a[1].abs_diff(b[1]);
            let db = a[2].abs_diff(b[2]);
            let d_max = dr.max(dg).max(db);
            max_delta = max_delta.max(d_max);
            if d_max > 5 { changed += 1; }
            let mean_d = (f64::from(dr) + f64::from(dg) + f64::from(db)) / (3.0 * 255.0);
            sum_abs += mean_d;
            sum_sq += (f64::from(dr).powi(2) + f64::from(dg).powi(2) + f64::from(db).powi(2)) / (3.0 * 255.0 * 255.0);

            let heat = heat_rgb((f32::from(d_max) / 255.0) * gain);
            let d0 = (y * cw as usize + x) * 4;
            let d1 = (y * cw as usize + wa as usize + x) * 4;
            let d2 = (y * cw as usize + 2 * wa as usize + x) * 4;
            canvas[d0..d0 + 4].copy_from_slice(a);
            canvas[d1..d1 + 4].copy_from_slice(&[heat[0], heat[1], heat[2], 255]);
            canvas[d2..d2 + 4].copy_from_slice(b);
        }
    }

    let mae = (sum_abs / n.max(1) as f64 * 10000.0).round() / 10000.0;
    let rmse = ((sum_sq / n.max(1) as f64).sqrt() * 10000.0).round() / 10000.0;
    let psnr_db = if sum_sq <= 1e-12 {
        99.9
    } else {
        (-10.0 * (sum_sq / n.max(1) as f64).log10() * 100.0).round() / 100.0
    };
    let changed_pct = (changed as f64 * 100.0 / n.max(1) as f64 * 100.0).round() / 100.0;

    crate::render::write_still(&out_path, (cw, ha), &canvas)?;
    let fail = max_mae.is_some_and(|cap| mae > cap);
    Ok(StepOutcome {
        id: step.id.clone(),
        tool: step.tool.clone(),
        status: if fail { "fail" } else { "ok" }.into(),
        elapsed_ms: 0.0,
        artifacts: vec![out_path.display().to_string()],
        metrics: json!({
            "size": [wa, ha], "mae": mae, "rmse": rmse, "psnr_db": psnr_db,
            "changed_pct": changed_pct, "max_channel_delta": max_delta, "gain": gain,
        }),
        message: fail.then(|| format!("mae {mae:.4} > max_mae {max_mae:?}")),
    })
}
