//! Layer 2 NaN/Inf detection and wave-bisection attribution (`--blame-nan`).
//! Scans GPU float storage tables (skipping integer/bit-packed fields using AST row layouts)
//! and bisects waves via `Loaded::try_frame_omitting` to pinpoint the exact first culprit pass.

use crate::dag::CompiledEntry;
use loft_ir::ElemFormat;
use loft_native::{Gpu, Loaded};
use loft_passes::{
    Prog,
    check::Ck,
    parse::ast::{ExprKind, PassDecl, RowField, Ty},
};
use serde_json::{Value, json};
use std::collections::BTreeMap;

/// Human-readable classification for a non-finite `f32` value.
pub fn format_non_finite(v: f32) -> &'static str {
    if v.is_nan() {
        "NaN"
    } else if v.is_infinite() {
        if v.is_sign_negative() { "-Inf" } else { "+Inf" }
    } else {
        "finite"
    }
}

/// Float-word layout for one GPU storage table.
#[derive(Clone, Debug)]
pub struct TableScanSpec {
    pub name: String,
    pub stride_words: usize,
    /// Word offsets within each row that store IEEE-754 `f32` values (excluding `u32`/`i32` fields).
    pub float_word_offsets: Vec<usize>,
}

/// First non-finite float observed inside a scanned table.
#[derive(Clone, Debug)]
pub struct NonFiniteHit {
    pub table: String,
    pub first_idx: usize,
    pub row: usize,
    pub word_in_row: usize,
    pub value: f32,
    pub count: usize,
}

impl NonFiniteHit {
    pub fn to_json(&self) -> Value {
        json!({
            "table": self.table,
            "first_idx": self.first_idx,
            "row": self.row,
            "word_in_row": self.word_in_row,
            "value": format_non_finite(self.value),
            "bits": format!("0x{:08x}", self.value.to_bits()),
            "non_finite_count": self.count,
        })
    }
}

/// Exact attribution report produced by `--blame-nan` wave bisection.
#[derive(Clone, Debug)]
pub struct NanBlameReport {
    pub pass_label: String,
    pub wave: Option<u16>,
    pub tick: u32,
    pub table: String,
    pub first_idx: usize,
    pub row: usize,
    pub word_in_row: usize,
    pub value: String,
    pub bits: String,
    pub non_finite_count: usize,
}

impl NanBlameReport {
    pub fn to_json(&self) -> Value {
        json!({
            "detected": true,
            "pass_label": self.pass_label,
            "wave": self.wave,
            "tick": self.tick,
            "table": self.table,
            "first_idx": self.first_idx,
            "row": self.row,
            "word_in_row": self.word_in_row,
            "value": self.value,
            "bits": self.bits,
            "non_finite_count": self.non_finite_count,
        })
    }

    pub fn summary(&self) -> String {
        let wave_str = self
            .wave
            .map_or_else(|| "initial".to_owned(), |w| w.to_string());
        format!(
            "pass=`{}` wave={} tick={} table=`{}` first_idx={} (row {}, word {}) value={} (bits={})",
            self.pass_label,
            wave_str,
            self.tick,
            self.table,
            self.first_idx,
            self.row,
            self.word_in_row,
            self.value,
            self.bits,
        )
    }
}

fn collect_table_rows(passes: &[PassDecl], out: &mut BTreeMap<String, String>) {
    for pass in passes {
        if let Some(rep) = &pass.repeat {
            collect_table_rows(&rep.passes, out);
        }
        if pass.verb.name != "table" {
            continue;
        }
        let Some(first) = pass.args.first().filter(|a| a.name.is_none()) else {
            continue;
        };
        let ExprKind::Name(table_name) = &first.value.kind else {
            continue;
        };
        let row_name = pass
            .args
            .iter()
            .skip(1)
            .find(|a| a.name.as_ref().is_some_and(|n| n.name == "row"))
            .and_then(|a| {
                if let ExprKind::Name(r) = &a.value.kind {
                    Some(r.clone())
                } else {
                    None
                }
            })
            .unwrap_or_else(|| table_name.clone());
        out.insert(table_name.clone(), row_name);
    }
}

fn align_up(v: usize, align: usize) -> usize {
    if align <= 1 {
        return v;
    }
    let rem = v % align;
    if rem == 0 { v } else { v + (align - rem) }
}

fn ty_size_align(prog: &Prog<'_>, ck: &Ck<'_, '_>, ty: &Ty, depth: usize) -> (usize, usize) {
    if depth > 8 {
        return (4, 4);
    }
    match ty {
        Ty::F32 | Ty::U32 | Ty::I32 | Ty::Bool | Ty::Id(_) | Ty::AbstractInt => (4, 4),
        Ty::VecN(2) => (8, 8),
        Ty::VecN(3) | Ty::Geo(..) => (12, 16),
        Ty::VecN(4) => (16, 16),
        Ty::VecN(n) => (usize::from(*n) * 4, 4),
        Ty::Xform(..) | Ty::Frame(_) => (64, 16),
        Ty::Array(elem, count) => {
            let (es, ea) = ty_size_align(prog, ck, elem, depth + 1);
            let stride = align_up(es, ea);
            (stride * (*count as usize), ea)
        }
        Ty::Struct(name) => {
            let Some((_, fields)) = prog.structs.get(name.as_str()) else {
                return (4, 4);
            };
            let (mut off, mut max_align) = (0usize, 4usize);
            for field in *fields {
                if let Ok(fty) = ck.resolve(&field.ty, true) {
                    let (fs, fa) = ty_size_align(prog, ck, &fty, depth + 1);
                    off = align_up(off, fa) + fs;
                    max_align = max_align.max(fa);
                }
            }
            (align_up(off, max_align), max_align)
        }
        Ty::Void | Ty::Map(..) | Ty::Row(_) | Ty::Bsdf | Ty::Table(_) | Ty::Verdict => (0, 4),
    }
}

fn push_float_words_for_ty(
    prog: &Prog<'_>,
    ck: &Ck<'_, '_>,
    ty: &Ty,
    byte_offset: usize,
    stride_words: usize,
    out: &mut Vec<usize>,
    depth: usize,
) {
    if depth > 8 || !byte_offset.is_multiple_of(4) {
        return;
    }
    let base_word = byte_offset / 4;
    let mut push = |w: usize| {
        if w < stride_words {
            out.push(w);
        }
    };
    match ty {
        Ty::F32 => push(base_word),
        Ty::VecN(n) => {
            for k in 0..usize::from(*n) {
                push(base_word + k);
            }
        }
        Ty::Geo(..) => {
            for k in 0..3 {
                push(base_word + k);
            }
        }
        Ty::Xform(..) | Ty::Frame(_) => {
            // 4 vec3<f32> columns aligned to 16 bytes each in WGSL storage layout.
            for col in 0..4 {
                for k in 0..3 {
                    push(base_word + col * 4 + k);
                }
            }
        }
        Ty::Array(elem, count) => {
            let (es, ea) = ty_size_align(prog, ck, elem, depth + 1);
            let elem_stride = align_up(es, ea);
            if elem_stride > 0 {
                for i in 0..(*count as usize) {
                    push_float_words_for_ty(
                        prog,
                        ck,
                        elem,
                        byte_offset + i * elem_stride,
                        stride_words,
                        out,
                        depth + 1,
                    );
                }
            }
        }
        Ty::Struct(name) => {
            let Some((_, fields)) = prog.structs.get(name.as_str()) else {
                return;
            };
            let mut off = byte_offset;
            for field in *fields {
                if let Ok(fty) = ck.resolve(&field.ty, true) {
                    let (fs, fa) = ty_size_align(prog, ck, &fty, depth + 1);
                    off = align_up(off, fa);
                    push_float_words_for_ty(prog, ck, &fty, off, stride_words, out, depth + 1);
                    off += fs;
                }
            }
        }
        Ty::Void
        | Ty::Bool
        | Ty::U32
        | Ty::I32
        | Ty::AbstractInt
        | Ty::Map(..)
        | Ty::Row(_)
        | Ty::Bsdf
        | Ty::Table(_)
        | Ty::Verdict
        | Ty::Id(_) => {}
    }
}

fn resolve_row_fields<'a>(prog: &Prog<'a>, row_name: &str) -> Option<&'a [RowField]> {
    prog.structs
        .get(row_name)
        .map(|(_, fields)| *fields)
        .or_else(|| prog.kinds.get(row_name).map(|k| k.row.as_slice()))
}

/// Build the list of GPU storage tables and their IEEE-754 `f32` word offsets for a compiled scene.
pub fn float_table_specs(entry: &CompiledEntry) -> Vec<TableScanSpec> {
    let prog = entry.compiled.prog();
    let mut table_rows = BTreeMap::new();
    if let Some(sched) = prog.schedule {
        collect_table_rows(&sched.passes, &mut table_rows);
    }
    let mut dummy_types = Vec::new();
    let ck = Ck::new(&prog, &mut dummy_types);
    let mut specs = Vec::new();

    for (name, &tid) in &entry.program.compute.tables {
        let Some(decl) = entry
            .program
            .compute
            .bundle
            .tables
            .iter()
            .find(|t| t.id == tid)
        else {
            continue;
        };
        if decl.capacity == 0 || decl.stride_bytes == 0 || !decl.stride_bytes.is_multiple_of(4) {
            continue;
        }
        let stride_words = (decl.stride_bytes / 4) as usize;
        let float_word_offsets = match decl.format {
            ElemFormat::F32 => (0..stride_words).collect(),
            ElemFormat::Struct(layout_idx) => {
                let mut words = Vec::new();
                if let Some(row_name) = table_rows.get(name)
                    && let Some(fields) = resolve_row_fields(&prog, row_name)
                    && let Some(layout) = entry
                        .program
                        .compute
                        .bundle
                        .struct_layouts
                        .get(layout_idx as usize)
                {
                    for (field, &byte_off) in fields.iter().zip(layout.offsets.iter()) {
                        if let Ok(fty) = ck.resolve(&field.ty, true) {
                            push_float_words_for_ty(
                                &prog,
                                &ck,
                                &fty,
                                byte_off as usize,
                                stride_words,
                                &mut words,
                                0,
                            );
                        }
                    }
                    words.sort_unstable();
                    words.dedup();
                }
                words
            }
            ElemFormat::F16
            | ElemFormat::Bf16
            | ElemFormat::F64
            | ElemFormat::U32
            | ElemFormat::I32
            | ElemFormat::U16
            | ElemFormat::I16
            | ElemFormat::U8
            | ElemFormat::I8
            | ElemFormat::PackedU4
            | ElemFormat::PackedI4
            | ElemFormat::PackedU2
            | ElemFormat::Fp8E4M3
            | ElemFormat::Fp8E5M2 => Vec::new(),
        };
        if !float_word_offsets.is_empty() {
            specs.push(TableScanSpec {
                name: name.clone(),
                stride_words,
                float_word_offsets,
            });
        }
    }
    specs
}

/// Scan raw storage bytes of one table according to its float-word layout.
pub fn scan_bytes_for_non_finite(spec: &TableScanSpec, bytes: &[u8]) -> Option<NonFiniteHit> {
    if spec.stride_words == 0 || spec.float_word_offsets.is_empty() {
        return None;
    }
    let row_bytes = spec.stride_words * 4;
    if bytes.len() < row_bytes {
        return None;
    }
    let mut first: Option<(usize, usize, usize, f32)> = None;
    let mut count = 0usize;
    for (row_idx, row_slice) in bytes.chunks_exact(row_bytes).enumerate() {
        for &word_in_row in &spec.float_word_offsets {
            let byte_off = word_in_row * 4;
            let chunk: [u8; 4] = row_slice[byte_off..byte_off + 4]
                .try_into()
                .expect("four float bytes");
            let v = f32::from_le_bytes(chunk);
            if !v.is_finite() {
                count += 1;
                if first.is_none() {
                    let first_idx = row_idx * spec.stride_words + word_in_row;
                    first = Some((first_idx, row_idx, word_in_row, v));
                }
            }
        }
    }
    first.map(|(first_idx, row, word_in_row, value)| NonFiniteHit {
        table: spec.name.clone(),
        first_idx,
        row,
        word_in_row,
        value,
        count,
    })
}

/// Scan all `f32` words in a raw byte slice (used for explicit float tables or depth planes).
pub fn scan_all_f32_bytes(table: &str, bytes: &[u8]) -> Option<NonFiniteHit> {
    let mut first: Option<(usize, f32)> = None;
    let mut count = 0usize;
    for (idx, chunk) in bytes.as_chunks::<4>().0.iter().enumerate() {
        let v = f32::from_le_bytes(*chunk);
        if !v.is_finite() {
            count += 1;
            if first.is_none() {
                first = Some((idx, v));
            }
        }
    }
    first.map(|(first_idx, value)| NonFiniteHit {
        table: table.to_owned(),
        first_idx,
        row: first_idx,
        word_in_row: 0,
        value,
        count,
    })
}

/// Scan every configured float storage table (plus optional focus table and depth plane) on `loaded`.
pub fn scan_loaded_tables(
    gpu: &Gpu,
    loaded: &Loaded,
    specs: &[TableScanSpec],
    focus_table: Option<&str>,
) -> Vec<NonFiniteHit> {
    let mut hits = Vec::new();
    let mut checked_focus = false;
    if let Some(target) = focus_table {
        if let Some(spec) = specs.iter().find(|s| s.name == target) {
            if let Ok(bytes) = loaded.read_table_bytes(gpu, &spec.name)
                && let Some(hit) = scan_bytes_for_non_finite(spec, &bytes)
            {
                hits.push(hit);
            }
            checked_focus = true;
        } else if let Ok(bytes) = loaded.read_table_bytes(gpu, target) {
            if let Some(hit) = scan_all_f32_bytes(target, &bytes) {
                hits.push(hit);
            }
            checked_focus = true;
        }
    }
    for spec in specs {
        if checked_focus && focus_table == Some(spec.name.as_str()) {
            continue;
        }
        if let Ok(bytes) = loaded.read_table_bytes(gpu, &spec.name)
            && let Some(hit) = scan_bytes_for_non_finite(spec, &bytes)
        {
            hits.push(hit);
        }
    }
    if let Ok((_, depth_bytes)) = loaded.picture_planes(gpu)
        && let Some(hit) = scan_all_f32_bytes("DepthBuf", &depth_bytes)
    {
        hits.push(hit);
    }
    hits
}

fn merge_omit_waves(base: &[u16], extra: &[u16]) -> Vec<u16> {
    let mut merged = Vec::with_capacity(base.len() + extra.len());
    merged.extend_from_slice(base);
    merged.extend_from_slice(extra);
    merged.sort_unstable();
    merged.dedup();
    merged
}

fn wave_label(pass_waves: &[(String, u16, bool)], wave: u16) -> String {
    let names: Vec<&str> = pass_waves
        .iter()
        .filter(|(_, w, _)| *w == wave)
        .map(|(n, _, _)| n.as_str())
        .collect();
    if names.is_empty() {
        format!("wave_{wave}")
    } else {
        names.join(", ")
    }
}

/// Generic wave-bisection driver pinpointing the exact first `(pass_label, wave, tick, table, first_idx, value)`.
///
/// `probe_fn(tick_limit, omit_waves_on_last_tick)` runs ticks `0..tick_limit` normally (with `base_omit_waves`)
/// on a fresh clean instance, then executes `tick_limit` omitting `omit_waves_on_last_tick`, and returns the
/// first observed `NonFiniteHit` (if any).
pub fn bisect_wave_for_nan<F>(
    pass_waves: &[(String, u16, bool)],
    base_omit_waves: &[u16],
    fail_tick: u32,
    mut probe_fn: F,
) -> Result<Option<NanBlameReport>, String>
where
    F: FnMut(u32, &[u16]) -> Result<Option<NonFiniteHit>, String>,
{
    let mut active_waves: Vec<u16> = pass_waves
        .iter()
        .map(|(_, w, _)| *w)
        .filter(|w| !base_omit_waves.contains(w))
        .collect();
    active_waves.sort_unstable();
    active_waves.dedup();

    let report_of = |pass_label: String, wave: Option<u16>, tick: u32, hit: NonFiniteHit| {
        NanBlameReport {
            pass_label,
            wave,
            tick,
            table: hit.table,
            first_idx: hit.first_idx,
            row: hit.row,
            word_in_row: hit.word_in_row,
            value: format_non_finite(hit.value).to_owned(),
            bits: format!("0x{:08x}", hit.value.to_bits()),
            non_finite_count: hit.count,
        }
    };

    let omit_all = merge_omit_waves(base_omit_waves, &active_waves);
    let mut target_tick = fail_tick;

    if let Some(pre_hit) = probe_fn(target_tick, &omit_all)? {
        if target_tick == 0 {
            return Ok(Some(report_of("<initial_data>".into(), None, 0, pre_hit)));
        }
        // An earlier tick already produced a non-finite value; bisect ticks 0..=fail_tick first.
        let (mut t_lo, mut t_hi) = (0u32, target_tick);
        let mut t0_clean = true;
        if probe_fn(0, base_omit_waves)?.is_some() {
            target_tick = 0;
            t0_clean = false;
        }
        if t0_clean {
            while t_lo + 1 < t_hi {
                let t_mid = t_lo + (t_hi - t_lo) / 2;
                if probe_fn(t_mid, base_omit_waves)?.is_some() {
                    t_hi = t_mid;
                } else {
                    t_lo = t_mid;
                }
            }
            target_tick = t_hi;
        }
        if let Some(init_hit) = probe_fn(target_tick, &omit_all)? {
            return Ok(Some(report_of(
                "<initial_data>".into(),
                None,
                target_tick,
                init_hit,
            )));
        }
    }

    if active_waves.is_empty() {
        return Ok(None);
    }

    let Some(mut culprit_hit) = probe_fn(target_tick, base_omit_waves)? else {
        return Ok(None);
    };

    let (mut lo, mut hi) = (0usize, active_waves.len());
    while lo + 1 < hi {
        let mid = lo + (hi - lo) / 2;
        let omit = merge_omit_waves(base_omit_waves, &active_waves[mid..]);
        if let Some(hit) = probe_fn(target_tick, &omit)? {
            hi = mid;
            culprit_hit = hit;
        } else {
            lo = mid;
        }
    }

    let culprit_wave = active_waves[hi - 1];
    let label = wave_label(pass_waves, culprit_wave);
    Ok(Some(report_of(
        label,
        Some(culprit_wave),
        target_tick,
        culprit_hit,
    )))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn scan_bytes_skips_integer_fields_and_pinpoints_first_float_nan() {
        // Row stride = 4 words: [x: f32, y: f32, flags: u32, z: f32]
        let spec = TableScanSpec {
            name: "Particles".into(),
            stride_words: 4,
            float_word_offsets: vec![0, 1, 3],
        };
        let mut bytes = Vec::new();
        // Row 0: finite floats, flags = 0xFFFF_FFFF (would look like NaN if misinterpreted as f32!)
        bytes.extend_from_slice(&1.0f32.to_le_bytes());
        bytes.extend_from_slice(&2.0f32.to_le_bytes());
        bytes.extend_from_slice(&u32::MAX.to_le_bytes());
        bytes.extend_from_slice(&3.0f32.to_le_bytes());
        // Row 1: word 1 is -Inf, word 3 is NaN
        bytes.extend_from_slice(&4.0f32.to_le_bytes());
        bytes.extend_from_slice(&f32::NEG_INFINITY.to_le_bytes());
        bytes.extend_from_slice(&u32::MAX.to_le_bytes());
        bytes.extend_from_slice(&f32::NAN.to_le_bytes());

        let hit = scan_bytes_for_non_finite(&spec, &bytes).expect("detect row 1 -Inf");
        assert_eq!(hit.table, "Particles");
        assert_eq!(hit.row, 1);
        assert_eq!(hit.word_in_row, 1);
        assert_eq!(hit.first_idx, 5);
        assert_eq!(format_non_finite(hit.value), "-Inf");
        assert_eq!(hit.count, 2);
    }

    #[test]
    fn wave_bisection_pinpoints_exact_culprit_wave_and_tick() {
        let passes = vec![
            ("init_state".into(), 0, false),
            ("step_pressure".into(), 1, false),
            ("step_velocity".into(), 2, false),
            ("couple_source".into(), 3, false),
            ("spatialize".into(), 4, false),
            ("present".into(), 5, true),
        ];

        // Case 1: Single tick, wave 3 introduces NaN.
        let report = bisect_wave_for_nan(&passes, &[5], 0, |_tick, omit| {
            if !omit.contains(&3) {
                Ok(Some(NonFiniteHit {
                    table: "AudioOutBlock".into(),
                    first_idx: 42,
                    row: 21,
                    word_in_row: 0,
                    value: f32::NAN,
                    count: 3,
                }))
            } else {
                Ok(None)
            }
        })
        .unwrap()
        .expect("culprit report");
        assert_eq!(report.pass_label, "couple_source");
        assert_eq!(report.wave, Some(3));
        assert_eq!(report.tick, 0);
        assert_eq!(report.first_idx, 42);
        assert_eq!(report.value, "NaN");

        // Case 2: Multi-tick where tick 7 wave 1 first wrote +Inf to hidden table, noticed on tick 9.
        let report2 = bisect_wave_for_nan(&passes, &[5], 9, |tick, omit| {
            let blown = tick > 7 || (tick == 7 && !omit.contains(&1));
            if blown {
                Ok(Some(NonFiniteHit {
                    table: "Pressure".into(),
                    first_idx: 128,
                    row: 128,
                    word_in_row: 0,
                    value: f32::INFINITY,
                    count: 1,
                }))
            } else {
                Ok(None)
            }
        })
        .unwrap()
        .expect("multi-tick culprit");
        assert_eq!(report2.pass_label, "step_pressure");
        assert_eq!(report2.wave, Some(1));
        assert_eq!(report2.tick, 7);
        assert_eq!(report2.table, "Pressure");
        assert_eq!(report2.value, "+Inf");

        // Case 3: Initial data already corrupted on tick 0.
        let report3 = bisect_wave_for_nan(&passes, &[], 0, |_tick, _omit| {
            Ok(Some(NonFiniteHit {
                table: "Weights".into(),
                first_idx: 0,
                row: 0,
                word_in_row: 0,
                value: f32::NAN,
                count: 1,
            }))
        })
        .unwrap()
        .expect("initial data blame");
        assert_eq!(report3.pass_label, "<initial_data>");
        assert_eq!(report3.wave, None);
    }
}
