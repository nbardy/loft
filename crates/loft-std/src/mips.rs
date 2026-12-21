#[derive(Debug)]
pub enum Clock { Load { done: bool }, Dirty { words: Vec<usize>, last: Option<Vec<u32>> } }
impl Clock {
    /// A dirty bake has no content until the first frame. Compare watched bits so reverted edits are free.
    pub fn due(&self, loading: bool, params: &[f32]) -> bool {
        match self {
            Self::Load { done } => loading && !done,
            Self::Dirty { words, last } => !loading && last.as_ref().is_none_or(|bits| words.iter().zip(bits).any(|(&w, &old)| params[w].to_bits() != old)),
        }
    }
    pub fn complete(&mut self, params: &[f32]) {
        match self { Self::Load { done } => *done = true, Self::Dirty { words, last } => *last = Some(words.iter().map(|&i| params[i].to_bits()).collect()) }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash)]
pub enum Dimension { D2, D3, Cube }
impl Dimension {
    pub fn extent(self, original: [u32; 3], level: u32) -> [u32; 3] { let [w, h, d] = original.map(|x| (x >> level).max(1)); [w, h, match self { Self::D2 => 1, Self::D3 => d, Self::Cube => 6 }] }
    pub fn group(self, max_z: u32, max_invocations: u32) -> [u32; 3] {
        match self { Self::D2 => [8, 8, 1], Self::D3 => [4, 4, 4], Self::Cube => [8, 8, if max_z.min(max_invocations / 64) >= 6 { 6 } else { 1 }] }
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Packing { Unorm8, HalfNearest, HalfTowardZero }
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct PackSpec { pub dim: Dimension, pub extent: [u32; 3], pub pitch: u32, pub packing: Packing }

pub fn source(dim: Dimension, format: &str, scalar: bool, wg: [u32; 3]) -> String {
    let kind = match dim { Dimension::D2 => "2d", Dimension::D3 => "3d", Dimension::Cube => "2d_array" };
    let sink = format!("@group(0) @binding(1) var dst: texture_storage_{kind}<{format}, write>;");
    build_source(dim, scalar, wg, &sink, "textureDimensions(dst)", "textureStore(dst, ")
}

pub fn source_packed(spec: PackSpec, wg: [u32; 3]) -> String {
    let (args, layer, dims) = match spec.dim {
        Dimension::D2 => ("p: vec2i", "0u", format!("vec2u({}u, {}u)", spec.extent[0], spec.extent[1])),
        Dimension::Cube => ("p: vec2i, face: i32", "u32(face)", format!("vec2u({}u, {}u)", spec.extent[0], spec.extent[1])),
        Dimension::D3 => ("p: vec3i", "u32(p.z)", format!("vec3u({}u, {}u, {}u)", spec.extent[0], spec.extent[1], spec.extent[2])),
    };
    let (per_word, value) = match spec.packing {
        Packing::Unorm8 => (4, "let bits = pack4x8unorm(vec4f(v.x, 0.0, 0.0, 0.0));"),
        Packing::HalfNearest => (2, "let bits = pack2x16float(vec2f(v.x, 0.0)) & 65535u;"),
        // Metal's R16Float texture store truncates magnitude; nudge back one half step if rounded away.
        Packing::HalfTowardZero => (2, "\n  let nearest = pack2x16float(vec2f(v.x, 0.0)) & 65535u;\n  let rounded = unpack2x16float(nearest).x;\n  let bits = nearest - select(0u, 1u, abs(rounded) > abs(v.x));"),
    };
    let (row, h, bits) = (spec.pitch / 4, spec.extent[1], 32 / per_word);
    let sink = format!("@group(0) @binding(1) var<storage, read_write> loft_packed: array<atomic<u32>>;\nfn loft_pack({args}, v: vec4f) {{\n  let x = u32(p.x);\n  let i = ({layer} * {h}u + u32(p.y)) * {row}u + x / {per_word}u;\n  {value}\n  atomicOr(&loft_packed[i], bits << ((x % {per_word}u) * {bits}u));\n}}");
    build_source(spec.dim, true, wg, &sink, &dims, "loft_pack(")
}

fn build_source(dim: Dimension, scalar: bool, [wx, wy, wz]: [u32; 3], sink: &str, dst_dims: &str, store_prefix: &str) -> String {
    use std::fmt::Write;
    let (kind, projection, vector, load, store, count) = match dim {
        Dimension::D2 => ("2d", "id.xy", "vec2", "p, 0", "at", 4),
        Dimension::D3 => ("3d", "id", "vec3", "p, 0", "at", 8),
        Dimension::Cube => ("2d_array", "id.xy", "vec2", "p, i32(id.z), 0", "at, i32(id.z)", 4),
    };
    let (zero, channel) = if scalar { ("0.0", ".x") } else { ("vec4<f32>(0.0)", "") };
    let average = if scalar { format!("vec4(sum / {count}.0, 0.0, 0.0, 1.0)") } else { format!("sum / {count}.0") };
    let mut taps = String::new();
    for i in 0..count {
        let off = if dim == Dimension::D3 { format!("vec3({}, {}, {})", i & 1, (i >> 1) & 1, i >> 2) } else { format!("vec2({}, {})", i & 1, (i >> 1) & 1) };
        let _ = writeln!(taps, "  {{ let p = min(2*at + {off}, last); sum += textureLoad(src, {load}){channel}; }}");
    }
    format!("\n@group(0) @binding(0) var src: texture_{kind}<f32>;\n{sink}\n@compute @workgroup_size({wx}, {wy}, {wz}) fn downsample(@builtin(global_invocation_id) id: vec3<u32>) {{\n  let at = {vector}<i32>({projection});\n  if any({projection} >= {dst_dims}) {{ return; }}\n  let last = {vector}<i32>(textureDimensions(src)) - 1;\n  var sum = {zero};\n{taps}  {store_prefix}{store}, {average});\n}}\n")
}

struct PackCtx { target_gv: naga::Handle<naga::GlobalVariable>, spec: PackSpec, vec2f_ty: naga::Handle<naga::Type>, vec4f_ty: naga::Handle<naga::Type> }

/// Rewrite a write-only storage texture global and its `ImageStore`/`ImageQuery::Size` uses in Naga IR into `array<atomic<u32>>`.
pub fn rewrite_packed_storage(ir: &mut naga::Module, target_gv: naga::Handle<naga::GlobalVariable>, spec: PackSpec, group: u32, slot: u32) -> crate::error::Result<()> {
    use crate::error::RunnerError as Error;
    use naga::{AddressSpace, ArraySize, Constant, Expression as E, ImageQuery, Literal as L, MemoryDecorations, ResourceBinding, Scalar, Span, StorageAccess, Type, TypeInner as TI, VectorSize};
    let ty = |types: &mut naga::UniqueArena<Type>, inner: TI| types.insert(Type { name: None, inner }, Span::UNDEFINED);
    let vec2f_ty = ty(&mut ir.types, TI::Vector { size: VectorSize::Bi, scalar: Scalar::F32 });
    let vec4f_ty = ty(&mut ir.types, TI::Vector { size: VectorSize::Quad, scalar: Scalar::F32 });
    let atomic_u32_ty = ty(&mut ir.types, TI::Atomic(Scalar::U32));
    let packed_arr_ty = ty(&mut ir.types, TI::Array { base: atomic_u32_ty, size: ArraySize::Dynamic, stride: 4 });
    let dims_ty = ty(&mut ir.types, TI::Vector { size: if spec.dim == Dimension::D3 { VectorSize::Tri } else { VectorSize::Bi }, scalar: Scalar::U32 });
    let mut needs_dims = false;
    for func in ir.functions.iter().map(|(_, f)| f).chain(ir.entry_points.iter().map(|ep| &ep.function)) {
        for (_, expr) in func.expressions.iter() {
            if let E::ImageQuery { image, query } = expr {
                if matches!(func.expressions[*image], E::GlobalVariable(g) if g == target_gv) {
                    if !matches!(query, ImageQuery::Size { level: None }) { return Err(Error::AbiMismatch); }
                    needs_dims = true;
                }
            } else if let E::ImageLoad { image, .. } | E::ImageSample { image, .. } = expr && matches!(func.expressions[*image], E::GlobalVariable(g) if g == target_gv) { return Err(Error::AbiMismatch); }
        }
    }
    let dims_const = needs_dims.then(|| {
        let mut comps = vec![ir.global_expressions.append(E::Literal(L::U32(spec.extent[0])), Span::UNDEFINED), ir.global_expressions.append(E::Literal(L::U32(spec.extent[1])), Span::UNDEFINED)];
        if spec.dim == Dimension::D3 { comps.push(ir.global_expressions.append(E::Literal(L::U32(spec.extent[2])), Span::UNDEFINED)); }
        let init = ir.global_expressions.append(E::Compose { ty: dims_ty, components: comps }, Span::UNDEFINED);
        ir.constants.append(Constant { name: None, ty: dims_ty, init }, Span::UNDEFINED)
    });
    let gv = &mut ir.global_variables[target_gv];
    (gv.name, gv.space, gv.binding) = (Some("loft_packed".into()), AddressSpace::Storage { access: StorageAccess::LOAD | StorageAccess::STORE }, Some(ResourceBinding { group, binding: slot }));
    (gv.ty, gv.init, gv.memory_decorations) = (packed_arr_ty, None, MemoryDecorations::empty());
    let (ctx, mut stores) = (PackCtx { target_gv, spec, vec2f_ty, vec4f_ty }, 0usize);
    for func in ir.functions.iter_mut().map(|(_, f)| f).chain(ir.entry_points.iter_mut().map(|ep| &mut ep.function)) {
        let mut replaced = Vec::new();
        if let Some(c) = dims_const {
            for (h, expr) in func.expressions.iter() { if let E::ImageQuery { image, .. } = expr && matches!(func.expressions[*image], E::GlobalVariable(g) if g == target_gv) { replaced.push(h); } }
            for &h in &replaced { *func.expressions.get_mut(h) = E::Constant(c); func.named_expressions.shift_remove(&h); }
        }
        let old = std::mem::take(&mut func.body);
        func.body = rewrite_block(&ctx, func, old, &replaced, &mut stores)?;
    }
    if stores == 0 { return Err(Error::AbiMismatch); }
    Ok(())
}

fn rewrite_block(ctx: &PackCtx, func: &mut naga::Function, block: naga::Block, replaced: &[naga::Handle<naga::Expression>], stores: &mut usize) -> crate::error::Result<naga::Block> {
    use crate::error::RunnerError as Error;
    use naga::{Block, Expression as E, Range, Statement as S};
    let mut out = Block::with_capacity(block.len());
    for (stmt, span) in block.span_into_iter() {
        match stmt {
            S::Emit(range) if !replaced.is_empty() => {
                let (mut start, mut prev) = (None, None);
                for h in range {
                    if replaced.contains(&h) { if let (Some(a), Some(b)) = (start.take(), prev.take()) { out.push(S::Emit(Range::new_from_bounds(a, b)), span); } }
                    else { start.get_or_insert(h); prev = Some(h); }
                }
                if let (Some(a), Some(b)) = (start, prev) { out.push(S::Emit(Range::new_from_bounds(a, b)), span); }
            }
            S::Emit(range) => out.push(S::Emit(range), span),
            S::Block(b) => out.push(S::Block(rewrite_block(ctx, func, b, replaced, stores)?), span),
            S::If { condition, accept, reject } => out.push(S::If { condition, accept: rewrite_block(ctx, func, accept, replaced, stores)?, reject: rewrite_block(ctx, func, reject, replaced, stores)? }, span),
            S::Switch { selector, mut cases } => { for c in &mut cases { let b = std::mem::take(&mut c.body); c.body = rewrite_block(ctx, func, b, replaced, stores)?; } out.push(S::Switch { selector, cases }, span); }
            S::Loop { body, continuing, break_if } => out.push(S::Loop { body: rewrite_block(ctx, func, body, replaced, stores)?, continuing: rewrite_block(ctx, func, continuing, replaced, stores)?, break_if }, span),
            S::ImageStore { image, coordinate, array_index, value } if matches!(func.expressions[image], E::GlobalVariable(g) if g == ctx.target_gv) => {
                if array_index.is_some() != (ctx.spec.dim == Dimension::Cube) { return Err(Error::AbiMismatch); }
                *stores += 1; emit_pack_store(ctx, func, (image, coordinate, array_index, value), span, &mut out);
            }
            S::ImageAtomic { image, .. } if matches!(func.expressions[image], E::GlobalVariable(g) if g == ctx.target_gv) => return Err(Error::AbiMismatch),
            other @ (S::Break | S::Continue | S::Return { .. } | S::Kill | S::ControlBarrier(_) | S::MemoryBarrier(_) | S::Store { .. } | S::ImageStore { .. } | S::Atomic { .. } | S::ImageAtomic { .. } | S::WorkGroupUniformLoad { .. } | S::Call { .. } | S::RayQuery { .. } | S::RayPipelineFunction(_) | S::SubgroupBallot { .. } | S::SubgroupGather { .. } | S::SubgroupCollectiveOperation { .. } | S::CooperativeStore { .. }) => out.push(other, span),
        }
    }
    Ok(out)
}

fn emit_pack_store(ctx: &PackCtx, func: &mut naga::Function, (image, coordinate, array_index, value): (naga::Handle<naga::Expression>, naga::Handle<naga::Expression>, Option<naga::Handle<naga::Expression>>, naga::Handle<naga::Expression>), span: naga::Span, out: &mut naga::Block) {
    use naga::{AtomicFunction, BinaryOperator as B, Expression as E, Literal as L, MathFunction as M, ScalarKind, Statement as S};
    let (per_word, bits_per_elem) = match ctx.spec.packing { Packing::Unorm8 => (4u32, 8u32), Packing::HalfNearest | Packing::HalfTowardZero => (2u32, 16u32) };
    let mut lit = |l: L| func.expressions.append(E::Literal(l), span);
    let (l_row, l_per, l_bits, l_zero_f) = (lit(L::U32(ctx.spec.pitch / 4)), lit(L::U32(per_word)), lit(L::U32(bits_per_elem)), lit(L::F32(0.0)));
    let l_h = (ctx.spec.dim != Dimension::D2).then(|| lit(L::U32(ctx.spec.extent[1])));
    let l_mask = (!matches!(ctx.spec.packing, Packing::Unorm8)).then(|| lit(L::U32(65535)));
    let l_half_adj = matches!(ctx.spec.packing, Packing::HalfTowardZero).then(|| (lit(L::U32(0)), lit(L::U32(1))));
    let emit_start = func.expressions.len();
    let mut push = |expr: E| func.expressions.append(expr, span);
    let p_u = push(E::As { expr: coordinate, kind: ScalarKind::Uint, convert: Some(4) });
    let (x, y) = (push(E::AccessIndex { base: p_u, index: 0 }), push(E::AccessIndex { base: p_u, index: 1 }));
    let layer = match ctx.spec.dim {
        Dimension::D2 => None,
        Dimension::Cube => Some(push(E::As { expr: array_index.expect("checked cube face"), kind: ScalarKind::Uint, convert: Some(4) })),
        Dimension::D3 => Some(push(E::AccessIndex { base: p_u, index: 2 })),
    };
    let row_idx = match layer { None => y, Some(l) => { let rows = push(E::Binary { op: B::Multiply, left: l, right: l_h.expect("layer height") }); push(E::Binary { op: B::Add, left: rows, right: y }) } };
    let idx = { let rb = push(E::Binary { op: B::Multiply, left: row_idx, right: l_row }); let wo = push(E::Binary { op: B::Divide, left: x, right: l_per }); push(E::Binary { op: B::Add, left: rb, right: wo }) };
    let vx = push(E::AccessIndex { base: value, index: 0 });
    let bits = match ctx.spec.packing {
        Packing::Unorm8 => { let v4 = push(E::Compose { ty: ctx.vec4f_ty, components: vec![vx, l_zero_f, l_zero_f, l_zero_f] }); push(E::Math { fun: M::Pack4x8unorm, arg: v4, arg1: None, arg2: None, arg3: None }) }
        Packing::HalfNearest | Packing::HalfTowardZero => {
            let v2 = push(E::Compose { ty: ctx.vec2f_ty, components: vec![vx, l_zero_f] });
            let packed = push(E::Math { fun: M::Pack2x16float, arg: v2, arg1: None, arg2: None, arg3: None });
            let nearest = push(E::Binary { op: B::And, left: packed, right: l_mask.expect("half mask") });
            if let Some((l_zero_u, l_one_u)) = l_half_adj {
                let rounded = { let u = push(E::Math { fun: M::Unpack2x16float, arg: nearest, arg1: None, arg2: None, arg3: None }); push(E::AccessIndex { base: u, index: 0 }) };
                let (abs_r, abs_v) = (push(E::Math { fun: M::Abs, arg: rounded, arg1: None, arg2: None, arg3: None }), push(E::Math { fun: M::Abs, arg: vx, arg1: None, arg2: None, arg3: None }));
                let adj = { let gt = push(E::Binary { op: B::Greater, left: abs_r, right: abs_v }); push(E::Select { condition: gt, accept: l_one_u, reject: l_zero_u }) };
                push(E::Binary { op: B::Subtract, left: nearest, right: adj })
            } else { nearest }
        }
    };
    let shifted = { let lane = push(E::Binary { op: B::Modulo, left: x, right: l_per }); let sh = push(E::Binary { op: B::Multiply, left: lane, right: l_bits }); push(E::Binary { op: B::ShiftLeft, left: bits, right: sh }) };
    let ptr = push(E::Access { base: image, index: idx });
    out.push(S::Emit(func.expressions.range_from(emit_start)), span);
    out.push(S::Atomic { pointer: ptr, fun: AtomicFunction::InclusiveOr, value: shifted, result: None }, span);
}
