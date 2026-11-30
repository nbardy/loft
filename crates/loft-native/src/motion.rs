//! Run the same fixed-step entry for interactive and baked sampling.
use super::{Clock, Gpu, read_words, runner_error};
use loft_ir::{GpuFeatures, InstanceId, TableId};
use loft_passes::{motion as fusion, program::{Dispatch, MotionSample, Program}};
use loft_runner::Runner;

pub fn sample_motion(g: &Gpu, p: &Program, seconds: f32) -> Result<Vec<MotionSample>, String> { sample_motion_with_params(g, p, seconds, &[]) }
pub fn sample_motion_with_params(g: &Gpu, p: &Program, seconds: f32, params: &[(usize, f32)]) -> Result<Vec<MotionSample>, String> {
    sample(g, p, seconds, params, None).map(|(s, _)| s)
}
pub fn sample_motion_timed(g: &Gpu, p: &Program, seconds: f32, params: &[(usize, f32)]) -> Result<(Vec<MotionSample>, f64), String> {
    sample(g, p, seconds, params, (g.timestamps && !p.dispatches.is_empty()).then(|| Clock::new(g, 2)).as_ref())
}

fn sample(g: &Gpu, p: &Program, seconds: f32, params: &[(usize, f32)], clock: Option<&Clock>) -> Result<(Vec<MotionSample>, f64), String> {
    let mut ms = 0.0;
    if p.dispatches.is_empty() { return Ok((vec![], ms)); }
    if !seconds.is_finite() || seconds < 0. || f64::from(seconds) * 120. >= f64::from(u32::MAX) {
        return Err("motion time must be finite, nonnegative and representable in 120 Hz ticks".into());
    }
    let (ticks, mut runner, mut samples) = ((f64::from(seconds) * 120.).round() as u32, g.runner(GpuFeatures::empty()), vec![]);
    let mut run_bundle = |runner: &mut Runner, bundle: &loft_ir::Bundle, active: bool| -> Result<InstanceId, String> {
        let (id, timed) = (runner.load_bundle(bundle).map_err(runner_error)?, clock.filter(|_| active));
        for &(word, value) in params {
            let meta = bundle.params.iter().find(|m| m.offset_bytes as usize / 4 == word).ok_or("unknown motion parameter word")?;
            runner.set_param(id, meta.id, &[value]).map_err(runner_error)?;
        }
        g.try_submit(|enc| match timed { Some(c) => runner.advance_timed_into(id, enc, ticks, 0, &c.set), None => runner.advance_into(id, enc, ticks, 0) }.map_err(runner_error))?;
        if let Some(c) = timed { ms += c.read(g, 0)?.gpu_ms; }
        Ok(id)
    };
    for (index, step) in p.dispatches.iter().enumerate().filter(|(_, s)| !s.lockstep) {
        let n_rows = step.input.view(&p.kinds).ok_or("dispatch input table is missing")?.1;
        let id = run_bundle(&mut runner, &fusion::motion_bundle(p, step, 0), n_rows != 0)?;
        samples.push((index, collect(g, &runner, id, p, step, fusion::ROWS, Some(fusion::RESULTS))?));
    }
    let group: Vec<_> = p.dispatches.iter().enumerate().filter_map(|(i, s)| s.lockstep.then_some(i)).collect();
    if !group.is_empty() {
        let (bundle, tables) = fusion::motion_group(p, &group);
        let id = run_bundle(&mut runner, &bundle, true)?;
        for (&index, table) in group.iter().zip(tables) { samples.push((index, collect(g, &runner, id, p, &p.dispatches[index], table.rows, table.results)?)); }
    }
    samples.sort_by_key(|(index, _)| *index);
    Ok((samples.into_iter().map(|(_, sample)| sample).collect(), ms))
}

fn collect(g: &Gpu, runner: &Runner, id: InstanceId, p: &Program, step: &Dispatch, rows: TableId, results: Option<TableId>) -> Result<MotionSample, String> {
    let (name, n_rows, stride, _) = step.input.view(&p.kinds).ok_or("dispatch input table is missing")?;
    let state_buf = runner.export_buffer(id, rows).ok_or("missing state table")?;
    let state = read_words(g, &state_buf, f32::from_le_bytes)?;
    let rows = state.chunks_exact(stride as usize).take(n_rows as usize);
    let fields = step.read_writes(rows);
    let checks = match results.and_then(|t| runner.export_buffer(id, t)) {
        Some(result) => {
            let records = read_words(g, &result, u32::from_le_bytes)?;
            step.checks.iter().enumerate().map(|(i, n)| (n.clone(), records.chunks_exact(step.checks.len() * 8).take(n_rows as usize).map(|r| [r[i * 8 + 4] as f32, f32::from_bits(r[i * 8 + 6])]).collect())).collect()
        }
        None => vec![],
    };
    Ok(MotionSample { kind: name.into(), fields, checks })
}
