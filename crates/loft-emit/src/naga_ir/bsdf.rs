use super::{LoweredNaga, builder::FnBuilder, error, lower::ModuleLowerer};
use loft_check::Prog;
use loft_ir::Res;
use loft_parse::ast::{BinOp, FnDecl, Ty};
use naga::{Expression, FunctionResult, Literal, Statement, VectorSize};

/// A checked lobe declaration. Its last three arguments are the normal, view
/// and light directions. Its leading arguments become fields of the material.
pub enum MaterialLobe<'a> {
    /// The result contains RGB scattering and transmittance through this layer.
    Scattering(&'a FnDecl),
    /// The result's RGB is emitted radiance, accumulated independently of scattering.
    Emission(&'a FnDecl),
}

/// Lower a fixed stack of lobes, bottom first, and its `eval_bsdf` function.
pub fn lower_bsdf_module(p: &Prog<'_>, types: &[Ty], lobes: &[MaterialLobe<'_>]) -> Res<LoweredNaga> {
    let Some(first) = lobes.first() else { return Err(error(loft_ir::Span::NONE, "expected at least one material lobe")); };
    let (first, _) = first.declaration();
    let at = first.name.span;
    let mut lower = ModuleLowerer::new(p, types);
    let v3 = lower.ir_type(&Ty::VecN(3), at)?;
    let v4 = lower.ir_type(&Ty::VecN(4), at)?;
    let mut fields = Vec::new();
    let mut calls = Vec::new();
    for (index, lobe) in lobes.iter().enumerate() {
        let (f, emission) = lobe.declaration();
        let handle = lower.function(f)?;
        let function = &lower.out.module.functions[handle];
        let [bound @ .., n, v, l] = function.arguments.as_slice() else {
            return Err(error(f.name.span, "a material lobe needs three lighting arguments"));
        };
        if [n.ty, v.ty, l.ty] != [v3; 3] || function.result.as_ref().map(|r| r.ty) != Some(v4) {
            return Err(error(f.name.span, "a material lobe takes three vec3 lighting arguments and returns vec4"));
        }
        let first = fields.len() as u32;
        fields.extend(bound.iter().enumerate().map(|(i, arg)| (format!("l{index}_{i}"), arg.ty)));
        calls.push((handle, first..fields.len() as u32, emission));
    }
    // Naga requires every struct to have a member, including a parameterless material.
    if fields.is_empty() { fields.push(("loft_padding".into(), lower.ir_type(&Ty::U32, at)?)); }
    let layout = fields.iter().map(|(name, ty)| (name.as_str(), *ty));
    let bsdf = lower.cache.record(&mut lower.out.module, "Bsdf", layout, at)?;
    let span = lower.out.spans.record(at);
    let mut b = FnBuilder::new("eval_bsdf".into(), span);
    let material = b.argument("b", bsdf, None);
    let light = ["n", "v", "l"].map(|name| b.argument(name, v3, None));
    b.function.result = Some(FunctionResult { ty: v3, binding: None });
    let zero = b.literal(Literal::F32(0.0));
    let mut scattering = b.push_expr(Expression::Splat { size: VectorSize::Tri, value: zero });
    let mut emission = scattering;
    for (handle, fields, emits) in calls {
        let args = fields.map(|i| b.field(material, i)).chain(light).collect();
        let lobe = b.call(handle, args, true).expect("checked lobe result");
        use naga::SwizzleComponent::{X, Y, Z};
        let rgb = b.push_expr(Expression::Swizzle { size: VectorSize::Tri, vector: lobe, pattern: [X, Y, Z, X] });
        if emits {
            emission = b.bin(BinOp::Add, emission, rgb);
        } else {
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

impl<'a> MaterialLobe<'a> {
    fn declaration(&self) -> (&'a FnDecl, bool) {
        match *self {
            Self::Scattering(function) => (function, false),
            Self::Emission(function) => (function, true),
        }
    }
}
