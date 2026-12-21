//! Stage-0 evaluation, CPU queries, and geometry analysis.
pub mod ad;
pub mod bvh;
pub mod eval;
pub mod guard;
mod import_table;
mod kernel;
pub mod lip;
pub mod quant;
pub mod refine;

use eval::{Eval, RowVal};
use loft_check::{FINITE_DIFF_STEP, Prog, check, finite_diff_parameter};
use loft_ir::{Code, Diag, Res, Span};
use loft_parse::ast::{Expr, Ty};
pub use kernel::kernel_argument;

/// Stage-0 value of a schedule argument.
pub fn stage0(p: &Prog, types: &mut Vec<Ty>, e: &Expr, overrides: &[(String, f64)]) -> Res<RowVal> {
    check::check_stage0_expr(p, types, e)?;
    let mut ev: Eval<f32> = Eval::new(p, types, vec![], overrides);
    eval::concrete(&ev.expr(e)?, e.span)
}

pub fn as_f32(v: RowVal, span: Span) -> Res<f32> {
    match v {
        RowVal::F(x) => Ok(x),
        RowVal::U(u) => Ok(u as f32),
        RowVal::I(i) => Ok(i as f32),
        other @ RowVal::V(_) | other @ RowVal::B(_) | other @ RowVal::X(_) => Err(Diag::new(Code::E003, span, format!("expected a number, found {other:?}"), "pass an f32")),
    }
}
/// Words of one row in the GPU table: the author's fields in order (Xform: rotation column-major, then t).
pub fn pack(row: &[RowVal], out: &mut Vec<f32>) {
    for v in row {
        match v {
            RowVal::F(x) => out.push(*x),
            RowVal::V(c) => out.extend(c),
            RowVal::U(u) => out.push(f32::from_bits(*u)),
            RowVal::I(i) => out.push(f32::from_bits(*i as u32)),
            RowVal::B(b) => out.push(if *b { 1.0 } else { 0.0 }),
            RowVal::X(x) => {
                for j in 0..3 {
                    for i in 0..3 {
                        out.push(x.r[i][j]);
                    }
                }
                out.extend(x.t);
            }
        }
    }
}

/// Decode one packed row field from raw 32-bit GPU words, preserving exact integer bit patterns.
pub fn unpack_field_words(ty: &Ty, words: &[u32]) -> Option<RowVal> {
    if ty.words()? as usize != words.len() { return None; }
    let floats = || -> Option<Vec<f32>> {
        let fs: Vec<f32> = words.iter().copied().map(f32::from_bits).collect();
        fs.iter().all(|x| x.is_finite()).then_some(fs)
    };
    Some(match ty {
        Ty::U32 | Ty::Id(_) => RowVal::U(words[0]),
        Ty::I32 => RowVal::I(words[0] as i32),
        Ty::Bool => {
            if words[0] == 0.0f32.to_bits() || words[0] == (-0.0f32).to_bits() {
                RowVal::B(false)
            } else if words[0] == 1.0f32.to_bits() {
                RowVal::B(true)
            } else {
                return None;
            }
        }
        Ty::F32 => {
            let v = f32::from_bits(words[0]);
            if v.is_finite() { RowVal::F(v) } else { return None; }
        }
        Ty::VecN(_) | Ty::Geo(..) | Ty::Frame(_) => RowVal::V(floats()?),
        Ty::Xform(..) => {
            let fs = floats()?;
            RowVal::X(eval::Rigid {
                r: std::array::from_fn(|i| std::array::from_fn(|j| fs[3 * j + i])),
                t: [fs[9], fs[10], fs[11]],
            })
        }
        Ty::Void | Ty::AbstractInt | Ty::Map(..) | Ty::Row(_) | Ty::Table(_) | Ty::Verdict
        | Ty::Struct(_) | Ty::Array(..) | Ty::Bsdf => return None,
    })
}

/// Decode one packed row field, checking finiteness only for floating-point lanes.
pub fn unpack_field(ty: &Ty, words: &[f32]) -> Option<RowVal> {
    let raw: Vec<u32> = words.iter().copied().map(f32::to_bits).collect();
    unpack_field_words(ty, &raw)
}
