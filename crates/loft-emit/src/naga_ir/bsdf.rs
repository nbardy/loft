use super::{LoweredNaga, builder::FnBuilder, error, lower::ModuleLowerer};
use loft_check::Prog;
use loft_ir::Res;
use loft_parse::ast::{BinOp, FnDecl, Ty};
use naga::{FunctionResult, Literal, Statement, VectorSize};

/// A checked lobe declaration: leading arguments become material fields, trailing 3 are `(n, v, l)`.
pub enum MaterialLobe<'a> { Scattering(&'a FnDecl), Emission(&'a FnDecl) }

/// Lower a fixed stack of lobes, bottom first, and its `eval_bsdf` function.
pub fn lower_bsdf_module(p: &Prog<'_>, types: &[Ty], lobes: &[MaterialLobe<'_>]) -> Res<LoweredNaga> {
    let Some(first) = lobes.first() else { return Err(error(loft_ir::Span::NONE, "expected at least one material lobe")); };
    fn decl<'a>(l: &MaterialLobe<'a>) -> (&'a FnDecl, bool) { match *l { MaterialLobe::Scattering(f) => (f, false), MaterialLobe::Emission(f) => (f, true) } }
    let at = decl(first).0.name.span;
    let roots: Vec<_> = lobes.iter().map(|l| decl(l).0).collect();
    let mut lower = ModuleLowerer::new(p, types, &roots)?;
    let (v3, v4) = (lower.ir_type(&Ty::VecN(3), at)?, lower.ir_type(&Ty::VecN(4), at)?);
    let (mut fields, mut calls) = (Vec::new(), Vec::new());
    for (index, lobe) in lobes.iter().enumerate() {
        let (f, emission) = decl(lobe);
        let handle = lower.function(f)?;
        let func = &lower.out.module.functions[handle];
        let [bound @ .., n, v, l] = func.arguments.as_slice() else { return Err(error(f.name.span, "a material lobe needs three lighting arguments")); };
        if [n.ty, v.ty, l.ty] != [v3; 3] || func.result.as_ref().map(|r| r.ty) != Some(v4) {
            return Err(error(f.name.span, "a material lobe takes three vec3 lighting arguments and returns vec4"));
        }
        let start = fields.len() as u32;
        fields.extend(bound.iter().enumerate().map(|(i, arg)| (format!("l{index}_{i}"), arg.ty)));
        calls.push((handle, start..fields.len() as u32, emission));
    }
    if fields.is_empty() { fields.push(("loft_padding".into(), lower.ir_type(&Ty::U32, at)?)); }
    let bsdf = lower.cache.record(&mut lower.out.module, "Bsdf", fields.iter().map(|(n, ty)| (n.as_str(), *ty)), at)?;
    let span = lower.out.spans.record(at);
    let mut b = FnBuilder::new("eval_bsdf".into(), span);
    let (material, light) = (b.argument("b", bsdf, None), ["n", "v", "l"].map(|name| b.argument(name, v3, None)));
    b.function.result = Some(FunctionResult { ty: v3, binding: None });
    let mut scattering = b.splat_lit(VectorSize::Tri, Literal::F32(0.0));
    let mut emission = scattering;
    for (handle, fields, emits) in calls {
        let args = fields.map(|i| b.field(material, i)).chain(light).collect();
        let lobe = b.call(handle, args, true).expect("checked lobe result");
        let rgb = b.swizzle_xyz(lobe);
        if emits { emission = b.bin(BinOp::Add, emission, rgb); } else {
            let t = b.field(lobe, 3);
            let under = b.bin(BinOp::Mul, scattering, t);
            scattering = b.bin(BinOp::Add, under, rgb);
        }
    }
    let value = b.bin(BinOp::Add, scattering, emission);
    b.push_stmt(Statement::Return { value: Some(value) });
    lower.out.module.functions.append(b.finish(), span);
    Ok(lower.out)
}
