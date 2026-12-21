//! Wave 3 hardware-safe DAG `|>` pointwise pass fuser over Naga IR.

use crate::naga_link::{LinkInput, LinkOptions, LinkedModule, LinkedSpanTable, format_validation_error, link_modules};
use crate::naga_reflect::{classify_global_access, infer_required_features, reflect_module};
use crate::shader::naga_capabilities;
use loft_emit::naga_ir::{to_wgsl, validate_with_caps};
use loft_ir::{Code, Diag, GpuFeatures, ImageFormat, Res, Sources, Span, execution::{BlendMode, PassTrigger}};
use loft_parse::ast::{Determinism, TargetExtent};
use naga::{AddressSpace, BinaryOperator as BO, Binding, Block, BuiltIn, Expression as E, Function, FunctionArgument, FunctionResult, GlobalVariable, Handle, ImageClass, ImageDimension, ImageQuery, Literal, MathFunction as MF, Module, RelationalFunction, ResourceBinding, Scalar, ScalarKind, ShaderStage, Span as IrSpan, Statement as S, StorageAccess, StorageFormat, SwizzleComponent as SC, Type, TypeInner as TI, VectorSize};
use serde::Serialize;
use std::cell::Cell;
use std::collections::{BTreeMap, BTreeSet};
use std::sync::atomic::{AtomicBool, Ordering};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Serialize)]
pub enum FusePolicy { #[default] Auto, Tile, Compute, NoFuse }

#[derive(Clone, Copy, Debug, PartialEq, Eq, Serialize)]
pub struct FuseCostBudget {
    pub max_alu_ops: u32, pub max_transcendentals: u32, pub max_live_f32_est: u32,
    pub max_sampled_reads: u32, pub max_storage_buffers: u32, pub max_storage_textures: u32, pub max_divergent_branches: u32,
}
impl Default for FuseCostBudget { fn default() -> Self { Self { max_alu_ops: 256, max_transcendentals: 32, max_live_f32_est: 96, max_sampled_reads: 8, max_storage_buffers: 6, max_storage_textures: 4, max_divergent_branches: 8 } } }

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub enum FuseBarrier {
    PolicyNoFuse, ImpureStage(String), DomainMismatch,
    FanOut { target: String, consumers: usize },
    BindingLimit { storage_buffers: u32, storage_textures: u32, sampled_textures: u32 },
    TriggerOrContextMismatch,
    CostCapExceeded { alu_ops: u32, transcendentals: u32, live_f32_est: u32, branches: u32 },
    SwapchainFragmentSink,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum FuseStageKind { Pointwise { fn_name: String }, CombineAdd, OpaquePass }

#[derive(Clone, Debug, PartialEq)]
pub struct FuseDomain {
    pub extent: TargetExtent, pub samples: u8, pub trigger: Option<PassTrigger>,
    pub determinism: Determinism, pub frame_template: u32, pub tier_group: Option<u32>, pub blend: BlendMode,
}
impl Default for FuseDomain { fn default() -> Self { Self { extent: TargetExtent::View(1.0), samples: 1, trigger: None, determinism: Determinism::Det, frame_template: 0, tier_group: None, blend: BlendMode::Opaque } } }

#[derive(Clone, Debug)]
pub struct FuseNode {
    pub id: String, pub inputs: Vec<String>, pub output: String, pub output_persistent: bool,
    pub output_format: ImageFormat, pub is_swapchain: bool, pub policy: FusePolicy,
    pub domain: FuseDomain, pub kind: FuseStageKind, pub module_index: usize, pub call_site: Span,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize)]
pub struct StagePurityReport {
    pub pure: bool, pub uses_derivatives: bool, pub expects_ctx: bool, pub pixel_arity: u8,
    pub alu_ops: u32, pub transcendentals: u32, pub live_f32_est: u32, pub sampled_reads: u32,
    pub branches: u32, pub storage_buffers: u32, pub storage_textures: u32,
    #[serde(skip)] pub features: GpuFeatures, pub reason: Option<String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub enum FusedDispatchKind { Compute { entry: String, workgroup_size: [u32; 3] }, Fragment { vertex_entry: String, fragment_entry: String } }

#[derive(Debug)]
pub struct FusedGroup {
    pub name: String, pub node_ids: Vec<String>, pub external_inputs: Vec<String>, pub output: String,
    pub dispatch: FusedDispatchKind, pub linked: LinkedModule, pub barriers_after: Vec<FuseBarrier>,
}

#[derive(Debug)]
pub struct FusePlan { pub groups: Vec<FusedGroup>, pub unfused_nodes: Vec<(String, Vec<FuseBarrier>)> }

fn reject(mut rep: StagePurityReport, reason: impl Into<String>) -> StagePurityReport { rep.pure = false; rep.reason = Some(reason.into()); rep }
fn is_ctx_ty(m: &Module, th: Handle<Type>) -> bool { matches!(&m.types[th].inner, TI::Struct { .. }) && m.types[th].name.as_deref().is_some_and(|n| n == "PixelCtx" || n.ends_with("__PixelCtx")) }
fn is_pixel_ty(m: &Module, th: Handle<Type>) -> bool { matches!(&m.types[th].inner, TI::Vector { size: VectorSize::Quad, scalar } if *scalar == Scalar::F32) || (matches!(&m.types[th].inner, TI::Struct { .. }) && !is_ctx_ty(m, th)) }
fn is_transcendental(fun: MF) -> bool { matches!(fun, MF::Sin | MF::Cos | MF::Tan | MF::Asin | MF::Acos | MF::Atan | MF::Atan2 | MF::Sinh | MF::Cosh | MF::Tanh | MF::Asinh | MF::Acosh | MF::Atanh | MF::Exp | MF::Exp2 | MF::Log | MF::Log2 | MF::Pow | MF::Sqrt | MF::InverseSqrt) }
fn scan_ty_f16(m: &Module, th: Handle<Type>, seen: &mut BTreeSet<Handle<Type>>) -> GpuFeatures {
    if !seen.insert(th) { return GpuFeatures::empty(); }
    let f16 = |s: &Scalar| if s.kind == ScalarKind::Float && s.width == 2 { GpuFeatures::F16 } else { GpuFeatures::empty() };
    match &m.types[th].inner {
        TI::Scalar(s) | TI::Vector { scalar: s, .. } | TI::Matrix { scalar: s, .. } | TI::ValuePointer { scalar: s, .. } => f16(s),
        TI::Pointer { base, .. } | TI::Array { base, .. } | TI::BindingArray { base, .. } => scan_ty_f16(m, *base, seen),
        TI::Struct { members, .. } => members.iter().fold(GpuFeatures::empty(), |a, mb| a | scan_ty_f16(m, mb.ty, seen)),
        TI::Atomic(_) | TI::CooperativeMatrix { .. } | TI::Image { .. } | TI::Sampler { .. } | TI::AccelerationStructure { .. } | TI::RayQuery { .. } => GpuFeatures::empty(),
    }
}
fn root_expr(f: &Function, mut h: Handle<E>) -> Handle<E> { for _ in 0..f.expressions.len() { if let E::Access { base, .. } | E::AccessIndex { base, .. } = f.expressions[h] { h = base; } else { break; } } h }

/// Mechanically verifies transitive purity and estimates cost for a by-value pointwise stage.
pub fn verify_pointwise_stage(module: &Module, fn_name: &str, allow_fragment_derivs: bool) -> StagePurityReport {
    let mut rep = StagePurityReport::default();
    let Some((entry_fh, entry_fn)) = module.functions.iter().find(|(_, f)| f.name.as_deref() == Some(fn_name)) else { return reject(rep, format!("stage function `{fn_name}` not found")); };
    for a in &entry_fn.arguments {
        match &module.types[a.ty].inner {
            TI::Pointer { .. } | TI::ValuePointer { .. } | TI::Image { .. } | TI::Sampler { .. } | TI::AccelerationStructure { .. } | TI::RayQuery { .. } | TI::BindingArray { .. } | TI::Atomic(_) =>
                return reject(rep, format!("parameter `{}` is not a by-value stage input", a.name.as_deref().unwrap_or("arg"))),
            TI::Scalar(_) | TI::Vector { .. } | TI::Matrix { .. } | TI::CooperativeMatrix { .. } | TI::Array { .. } | TI::Struct { .. } => {}
        }
        if is_ctx_ty(module, a.ty) {
            if rep.expects_ctx { return reject(rep, "duplicate PixelCtx parameter"); }
            rep.expects_ctx = true;
        } else if !rep.expects_ctx && is_pixel_ty(module, a.ty) && rep.pixel_arity < 2 { rep.pixel_arity += 1; }
        else { return reject(rep, format!("unsupported stage parameter `{}`", a.name.as_deref().unwrap_or("arg"))); }
    }
    if rep.pixel_arity == 0 || !entry_fn.result.as_ref().is_some_and(|r| is_pixel_ty(module, r.ty)) { return reject(rep, "stage must take 1-2 pixel inputs and return a vec4<f32> or AOV struct"); }
    fn walk_block(f: &Function, b: &Block, rep: &mut StagePurityReport, stack: &mut Vec<Handle<Function>>) -> Result<(), &'static str> {
        for s in b {
            match s {
                S::Emit(_) | S::Break | S::Continue | S::Return { .. } => {}
                S::Block(inner) => walk_block(f, inner, rep, stack)?,
                S::If { accept, reject, .. } => { rep.branches += 1; walk_block(f, accept, rep, stack)?; walk_block(f, reject, rep, stack)?; }
                S::Switch { cases, .. } => { rep.branches += 1; for c in cases { walk_block(f, &c.body, rep, stack)?; } }
                S::Loop { body, continuing, .. } => { walk_block(f, body, rep, stack)?; walk_block(f, continuing, rep, stack)?; }
                S::Call { function, .. } => stack.push(*function),
                S::Store { pointer, .. } => if !matches!(f.expressions[root_expr(f, *pointer)], E::LocalVariable(_)) { return Err("writes non-local pointer"); },
                S::Kill => return Err("uses discard/kill"), S::ControlBarrier(_) | S::MemoryBarrier(_) => return Err("uses barrier"), S::ImageStore { .. } => return Err("writes storage texture"),
                S::Atomic { .. } | S::ImageAtomic { .. } => return Err("uses atomic op"), S::WorkGroupUniformLoad { .. } => return Err("uses workgroup uniform load"),
                S::RayQuery { .. } | S::RayPipelineFunction(_) => return Err("uses ray_query"), S::CooperativeStore { .. } => return Err("uses cooperative store"),
                S::SubgroupBallot { .. } | S::SubgroupGather { .. } | S::SubgroupCollectiveOperation { .. } => return Err("uses subgroup op"),
            }
        }
        Ok(())
    }
    let (mut visited, mut stack, mut ty_seen) = (BTreeSet::new(), vec![entry_fh], BTreeSet::new());
    let (mut ssbo, mut stex, mut sampled, mut locals) = (BTreeSet::new(), BTreeSet::new(), BTreeSet::new(), 0u32);
    while let Some(fh) = stack.pop() {
        if !visited.insert(fh) { continue; }
        let f = &module.functions[fh];
        locals += f.local_variables.len() as u32;
        for a in &f.arguments { rep.features |= scan_ty_f16(module, a.ty, &mut ty_seen); }
        if let Some(r) = &f.result { rep.features |= scan_ty_f16(module, r.ty, &mut ty_seen); }
        for (_, lv) in f.local_variables.iter() { rep.features |= scan_ty_f16(module, lv.ty, &mut ty_seen); }
        for (_, e) in f.expressions.iter() {
            match e {
                E::Literal(Literal::F16(_)) | E::As { kind: ScalarKind::Float, convert: Some(2), .. } => rep.features |= GpuFeatures::F16,
                E::Literal(_) | E::Constant(_) | E::Override(_) | E::ZeroValue(_) | E::Compose { .. } | E::Access { .. } | E::AccessIndex { .. }
                | E::Splat { .. } | E::Swizzle { .. } | E::FunctionArgument(_) | E::LocalVariable(_) | E::Load { .. } | E::ImageQuery { .. }
                | E::Select { .. } | E::Relational { .. } | E::CallResult(_) | E::ArrayLength(_) | E::As { .. } => {}
                E::Unary { .. } | E::Binary { .. } => rep.alu_ops += 1,
                E::Math { fun, .. } => if is_transcendental(*fun) { rep.transcendentals += 1; } else { rep.alu_ops += 1; },
                E::GlobalVariable(gh) => {
                    let gv = &module.global_variables[*gh];
                    match gv.space {
                        AddressSpace::WorkGroup | AddressSpace::Private => return reject(rep, "uses workgroup/private state"),
                        AddressSpace::Storage { access } if access.intersects(StorageAccess::STORE | StorageAccess::ATOMIC) => return reject(rep, "writes storage buffer"),
                        AddressSpace::Storage { .. } => { ssbo.insert(*gh); }
                        AddressSpace::Handle => match &module.types[gv.ty].inner {
                            TI::Image { class: ImageClass::Storage { access, .. }, .. } if access.intersects(StorageAccess::STORE | StorageAccess::ATOMIC) => return reject(rep, "writes storage texture"),
                            TI::Image { class: ImageClass::Storage { .. }, .. } => { stex.insert(*gh); }
                            TI::Image { class: ImageClass::Sampled { .. } | ImageClass::Depth { .. } | ImageClass::External, .. } | TI::BindingArray { .. } => { sampled.insert(*gh); }
                            TI::AccelerationStructure { .. } => return reject(rep, "uses acceleration structure"),
                            TI::Sampler { .. } | TI::Scalar(_) | TI::Vector { .. } | TI::Matrix { .. } | TI::CooperativeMatrix { .. } | TI::Atomic(_) | TI::Pointer { .. } | TI::ValuePointer { .. } | TI::Array { .. } | TI::Struct { .. } | TI::RayQuery { .. } => {}
                        },
                        AddressSpace::Uniform | AddressSpace::Function | AddressSpace::Immediate | AddressSpace::TaskPayload | AddressSpace::RayPayload | AddressSpace::IncomingRayPayload => {}
                    }
                }
                E::ImageSample { .. } => return reject(rep, "ImageSample reads neighborhood taps"),
                E::ImageLoad { .. } => return reject(rep, "ImageLoad reads texture directly; pointwise stage must take pixel by value"),
                E::Derivative { .. } => { rep.uses_derivatives = true; if !allow_fragment_derivs { return reject(rep, "derivatives require @tile fragment sink"); } }
                E::RayQueryVertexPositions { .. } | E::RayQueryProceedResult | E::RayQueryGetIntersection { .. } => return reject(rep, "uses ray_query"),
                E::SubgroupBallotResult | E::SubgroupOperationResult { .. } => return reject(rep, "uses subgroup op"),
                E::AtomicResult { .. } | E::WorkGroupUniformLoadResult { .. } => return reject(rep, "uses atomics/workgroup"),
                E::CooperativeLoad { .. } | E::CooperativeMultiplyAdd { .. } => return reject(rep, "uses cooperative matrix"),
            }
        }
        if let Err(why) = walk_block(f, &f.body, &mut rep, &mut stack) { return reject(rep, why); }
    }
    rep.storage_buffers = ssbo.len() as u32; rep.storage_textures = stex.len() as u32; rep.sampled_reads = sampled.len() as u32;
    rep.live_f32_est = 4 * locals + 4 + (rep.alu_ops / 8) + 2 * rep.transcendentals; rep.pure = true; rep
}

fn resolve_policy(global: FusePolicy, local: FusePolicy) -> FusePolicy { if matches!(global, FusePolicy::NoFuse) || matches!(local, FusePolicy::NoFuse) { FusePolicy::NoFuse } else if !matches!(local, FusePolicy::Auto) { local } else { global } }
fn is_frag_sink(node: &FuseNode, rep: &StagePurityReport) -> bool { node.is_swapchain || !matches!(node.domain.blend, BlendMode::Opaque) || rep.uses_derivatives }
fn cluster_ext_inputs<'a>(nodes: &'a [FuseNode], idxs: &[usize]) -> Vec<&'a str> {
    let produced: BTreeSet<&str> = idxs.iter().map(|&k| nodes[k].output.as_str()).collect();
    let (mut seen, mut out) = (BTreeSet::new(), Vec::new());
    for &k in idxs { for inp in &nodes[k].inputs { if !produced.contains(inp.as_str()) && seen.insert(inp.as_str()) { out.push(inp.as_str()); } } }
    out
}

#[derive(Default)]
struct OpenCluster { idxs: Vec<usize>, policy: FusePolicy, uses_frag: bool, alu: u32, trans: u32, live: u32, branches: u32, ssbo: u32, stex: u32, sampled: u32 }
impl OpenCluster {
    fn from_node(i: usize, policy: FusePolicy, rep: &StagePurityReport, frag: bool) -> Self {
        Self { idxs: vec![i], policy, uses_frag: frag, alu: rep.alu_ops, trans: rep.transcendentals, live: rep.live_f32_est, branches: rep.branches, ssbo: rep.storage_buffers, stex: rep.storage_textures, sampled: rep.sampled_reads }
    }
    fn can_merge(&self, nodes: &[FuseNode], i: usize, policy: FusePolicy, rep: &StagePurityReport, frag: bool, budget: &FuseCostBudget) -> Option<FuseBarrier> {
        let (head, cur, tail) = (&nodes[self.idxs[0]], &nodes[i], &nodes[*self.idxs.last().expect("non-empty")]);
        if cur.domain.extent != head.domain.extent || cur.domain.samples != head.domain.samples { return Some(FuseBarrier::DomainMismatch); }
        if cur.domain.trigger != head.domain.trigger || cur.domain.determinism != head.domain.determinism || cur.domain.frame_template != head.domain.frame_template || cur.domain.tier_group != head.domain.tier_group { return Some(FuseBarrier::TriggerOrContextMismatch); }
        if tail.output_persistent { return Some(FuseBarrier::FanOut { target: tail.output.clone(), consumers: 1 }); }
        if (frag && matches!(self.policy, FusePolicy::Compute)) || (matches!(policy, FusePolicy::Compute) && (self.uses_frag || frag)) { return Some(FuseBarrier::SwapchainFragmentSink); }
        let mut next_idxs = self.idxs.clone(); next_idxs.push(i);
        let (ssbo, stex, sampled) = (self.ssbo + rep.storage_buffers, self.stex + rep.storage_textures + u32::from(!(self.uses_frag || frag || matches!(self.policy, FusePolicy::Tile))), self.sampled + rep.sampled_reads + cluster_ext_inputs(nodes, &next_idxs).len() as u32);
        if ssbo > budget.max_storage_buffers.min(8) || stex > budget.max_storage_textures.min(4) || sampled > budget.max_sampled_reads { return Some(FuseBarrier::BindingLimit { storage_buffers: ssbo, storage_textures: stex, sampled_textures: sampled }); }
        let (alu, trans, live, branches) = (self.alu + rep.alu_ops, self.trans + rep.transcendentals, self.live + rep.live_f32_est, self.branches + rep.branches);
        if alu > budget.max_alu_ops || trans > budget.max_transcendentals || live > budget.max_live_f32_est || branches > budget.max_divergent_branches { return Some(FuseBarrier::CostCapExceeded { alu_ops: alu, transcendentals: trans, live_f32_est: live, branches }); }
        None
    }
}

/// Partitions a topologically ordered DAG into fusible clusters and unfused nodes under all 6 hard barriers.
pub fn partition_dag(nodes: &[FuseNode], modules: &[LinkInput<'_>], global_policy: FusePolicy, budget: &FuseCostBudget) -> (Vec<(Vec<usize>, Vec<FuseBarrier>)>, Vec<(usize, Vec<FuseBarrier>)>) {
    let mut consumers: BTreeMap<&str, Vec<usize>> = BTreeMap::new();
    for (i, n) in nodes.iter().enumerate() { for inp in &n.inputs { consumers.entry(inp.as_str()).or_default().push(i); } }
    let (mut clusters, mut unfused, mut open): (Vec<(Vec<usize>, Vec<FuseBarrier>)>, Vec<(usize, Vec<FuseBarrier>)>, Option<OpenCluster>) = (Vec::new(), Vec::new(), None);
    let flush = |open: &mut Option<OpenCluster>, mut barriers: Vec<FuseBarrier>, out: &mut Vec<(Vec<usize>, Vec<FuseBarrier>)>| {
        let Some(c) = open.take() else { return; };
        let mut rem = c.idxs;
        while !rem.is_empty() {
            let (set, last) = (rem.iter().copied().collect::<BTreeSet<_>>(), *rem.last().expect("non-empty"));
            if let Some(pos) = rem.iter().position(|&k| k != last && consumers.get(nodes[k].output.as_str()).is_some_and(|cs| cs.iter().any(|x| !set.contains(x)))) {
                let esc = nodes[rem[pos]].output.as_str();
                let count = consumers.get(esc).map_or(0, Vec::len);
                let right = rem.split_off(pos + 1);
                out.push((rem, vec![FuseBarrier::FanOut { target: esc.to_owned(), consumers: count }]));
                rem = right; continue;
            }
            let tail_out = nodes[last].output.as_str();
            if consumers.get(tail_out).is_some_and(|cs| cs.iter().any(|x| !set.contains(x))) && !barriers.iter().any(|b| matches!(b, FuseBarrier::FanOut { .. })) {
                barriers.push(FuseBarrier::FanOut { target: tail_out.to_owned(), consumers: consumers[tail_out].len() });
            }
            out.push((rem, barriers)); break;
        }
    };
    for (i, node) in nodes.iter().enumerate() {
        let policy = resolve_policy(global_policy, node.policy);
        if matches!(policy, FusePolicy::NoFuse) { flush(&mut open, vec![FuseBarrier::PolicyNoFuse], &mut clusters); unfused.push((i, vec![FuseBarrier::PolicyNoFuse])); continue; }
        let rep = match &node.kind {
            FuseStageKind::OpaquePass => { let b = vec![FuseBarrier::ImpureStage("opaque pass".into())]; flush(&mut open, b.clone(), &mut clusters); unfused.push((i, b)); continue; }
            FuseStageKind::CombineAdd => StagePurityReport { pure: true, pixel_arity: 2, alu_ops: 1, live_f32_est: 4, ..Default::default() },
            FuseStageKind::Pointwise { fn_name } => match modules.get(node.module_index) {
                Some(inp) => verify_pointwise_stage(inp.module, fn_name, !matches!(policy, FusePolicy::Compute)),
                None => reject(StagePurityReport::default(), format!("invalid module_index {}", node.module_index)),
            },
        };
        if !rep.pure { let b = vec![FuseBarrier::ImpureStage(rep.reason.unwrap_or_else(|| "impure stage".into()))]; flush(&mut open, b.clone(), &mut clusters); unfused.push((i, b)); continue; }
        let frag = is_frag_sink(node, &rep);
        if frag && matches!(policy, FusePolicy::Compute) { flush(&mut open, vec![FuseBarrier::SwapchainFragmentSink], &mut clusters); unfused.push((i, vec![FuseBarrier::SwapchainFragmentSink])); continue; }
        if let Some(c) = open.as_ref() {
            let produced: BTreeSet<&str> = c.idxs.iter().map(|&k| nodes[k].output.as_str()).collect();
            if !node.inputs.iter().any(|inp| produced.contains(inp.as_str())) { flush(&mut open, Vec::new(), &mut clusters); }
            else if let Some(mut barrier) = c.can_merge(nodes, i, policy, &rep, frag, budget) {
                if let FuseBarrier::FanOut { target, consumers: cnt } = &mut barrier { *target = nodes[*c.idxs.last().expect("non-empty")].output.clone(); *cnt = consumers.get(target.as_str()).map_or(1, Vec::len); }
                flush(&mut open, vec![barrier], &mut clusters);
            }
        }
        match open.as_mut() {
            Some(c) => { c.idxs.push(i); c.uses_frag |= frag; c.alu += rep.alu_ops; c.trans += rep.transcendentals; c.live += rep.live_f32_est; c.branches += rep.branches; c.ssbo += rep.storage_buffers; c.stex += rep.storage_textures; c.sampled += rep.sampled_reads; }
            None => open = Some(OpenCluster::from_node(i, policy, &rep, frag)),
        }
        if node.is_swapchain { flush(&mut open, vec![FuseBarrier::SwapchainFragmentSink], &mut clusters); }
    }
    flush(&mut open, Vec::new(), &mut clusters); (clusters, unfused)
}

struct IrEmit { f: Function, sp: IrSpan, emit_from: Option<usize> }
impl IrEmit {
    fn new(name: &str) -> Self { Self { f: Function { name: Some(name.into()), ..Function::default() }, sp: IrSpan::UNDEFINED, emit_from: None } }
    fn flush(&mut self) { if let Some(s) = self.emit_from.take() { self.f.body.push(S::Emit(self.f.expressions.range_from(s)), IrSpan::UNDEFINED); } }
    fn e(&mut self, ex: E) -> Handle<E> { if ex.needs_pre_emit() { self.flush(); return self.f.expressions.append(ex, self.sp); } let h = self.f.expressions.append(ex, self.sp); self.emit_from.get_or_insert(h.index()); h }
    fn arg(&mut self, name: &str, ty: Handle<Type>, binding: Option<Binding>) -> Handle<E> { let i = self.f.arguments.len() as u32; self.f.arguments.push(FunctionArgument { name: Some(name.into()), ty, binding }); self.e(E::FunctionArgument(i)) }
    fn stmt(&mut self, s: S) { self.flush(); self.f.body.push(s, self.sp); }
    fn call(&mut self, function: Handle<Function>, arguments: Vec<Handle<E>>) -> Handle<E> { self.flush(); let res = self.f.expressions.append(E::CallResult(function), self.sp); self.f.body.push(S::Call { function, arguments, result: Some(res) }, self.sp); res }
}
fn storage_format(fmt: ImageFormat) -> StorageFormat { match fmt { ImageFormat::Rgba16Float => StorageFormat::Rgba16Float, ImageFormat::Rgba32Float => StorageFormat::Rgba32Float, ImageFormat::Rg32Uint => StorageFormat::Rg32Uint, ImageFormat::Depth32Float => StorageFormat::R32Float } }
fn add_ty(m: &mut Module, inner: TI) -> Handle<Type> { m.types.insert(Type { name: None, inner }, IrSpan::UNDEFINED) }
fn add_gv(m: &mut Module, name: String, binding: u32, ty: Handle<Type>) -> Handle<GlobalVariable> { m.global_variables.append(GlobalVariable { name: Some(name), space: AddressSpace::Handle, binding: Some(ResourceBinding { group: 3, binding }), ty, init: None, memory_decorations: Default::default() }, IrSpan::UNDEFINED) }
fn resolve_fn_handle(dst: &Module, prefix: &str, fn_name: &str, multi: bool) -> Option<Handle<Function>> {
    (multi && !prefix.is_empty()).then(|| format!("{prefix}__{fn_name}")).as_deref().and_then(|n| dst.functions.iter().find_map(|(h, f)| (f.name.as_deref() == Some(n)).then_some(h))).or_else(|| dst.functions.iter().find_map(|(h, f)| (f.name.as_deref() == Some(fn_name)).then_some(h)))
}
fn build_ctx(em: &mut IrEmit, dst: &Module, ctx_ty: Handle<Type>, coord: Handle<E>, uv: Handle<E>, dims: Handle<E>) -> Handle<E> {
    let zero_f = em.e(E::Literal(Literal::F32(0.0)));
    let TI::Struct { members, .. } = &dst.types[ctx_ty].inner else { return em.e(E::ZeroValue(ctx_ty)); };
    let comps = members.iter().map(|mb| match mb.name.as_deref() { Some("coord") => coord, Some("uv") => uv, Some("dims") => dims, Some("time") => zero_f, Some(_) | None => em.e(E::ZeroValue(mb.ty)) }).collect();
    em.e(E::Compose { ty: ctx_ty, components: comps })
}
#[allow(clippy::too_many_arguments)]
fn emit_dag_body(
    em: &mut IrEmit, dst: &Module, spans: &mut LinkedSpanTable, nodes: &[FuseNode], idxs: &[usize],
    fn_map: &BTreeMap<usize, (Handle<Function>, Option<Handle<Type>>)>, ext_inputs: &[&str], in_gvs: &[Handle<GlobalVariable>], icoord: Handle<E>, coord: Handle<E>, uv: Handle<E>, dims: Handle<E>,
) -> Res<Handle<E>> {
    let (zero_i, mut env, mut last) = (em.e(E::Literal(Literal::I32(0))), BTreeMap::new(), None);
    for (&name, &gv) in ext_inputs.iter().zip(in_gvs) { let img = em.e(E::GlobalVariable(gv)); env.insert(name, em.e(E::ImageLoad { image: img, coordinate: icoord, array_index: None, sample: None, level: Some(zero_i) })); }
    for &idx in idxs {
        let node = &nodes[idx]; em.sp = spans.intern(node.call_site, None);
        let out = match &node.kind {
            FuseStageKind::CombineAdd => { let (a, b) = (env[node.inputs[0].as_str()], env[node.inputs[1].as_str()]); em.e(E::Binary { op: BO::Add, left: a, right: b }) }
            FuseStageKind::Pointwise { .. } => {
                let (fh, ctx_ty) = fn_map[&idx];
                let mut args: Vec<Handle<E>> = node.inputs.iter().map(|s| env[s.as_str()]).collect();
                if let Some(ct) = ctx_ty { args.push(build_ctx(em, dst, ct, coord, uv, dims)); }
                em.call(fh, args)
            }
            FuseStageKind::OpaquePass => return Err(Diag::new(Code::E701, node.call_site, "opaque pass reached fused emitter", "exclude opaque passes in partition_dag")),
        };
        env.insert(node.output.as_str(), out); last = Some(out);
    }
    last.ok_or_else(|| Diag::new(Code::E701, Span::NONE, "empty fused cluster", "ensure clusters contain at least one stage"))
}
fn rebind_non_group0(dst: &mut Module) -> Res<()> {
    let mut plan = Vec::new();
    for (gh, gv) in dst.global_variables.iter() {
        let Some(rb) = &gv.binding else { continue };
        if rb.group == 0 { continue; }
        if let Some(a) = classify_global_access(dst, gv).map_err(|m| Diag::new(Code::E520, Span::NONE, m, "use supported Loft resource bindings"))? { plan.push((gh, a.group())); }
    }
    let mut next_slot = [0u32; 4];
    for (gh, g) in plan { let s = next_slot[usize::from(g)]; next_slot[usize::from(g)] += 1; dst.global_variables.get_mut(gh).binding = Some(ResourceBinding { group: u32::from(g), binding: s }); }
    Ok(())
}
fn push_ep(dst: &mut Module, name: &str, stage: ShaderStage, workgroup_size: [u32; 3], function: Function) { dst.entry_points.push(naga::EntryPoint { name: name.into(), stage, early_depth_test: None, workgroup_size, workgroup_size_overrides: None, function, mesh_info: None, task_payload: None, incoming_ray_payload: None }); }

/// Plans and synthesizes fused `@compute` or `@vertex + @fragment` Naga modules for a DAG of `|>` stages.
pub fn fuse_dag(nodes: &[FuseNode], modules: &[LinkInput<'_>], sources: &Sources, global_policy: FusePolicy, budget: &FuseCostBudget) -> Res<FusePlan> {
    let (clusters, unfused_raw) = partition_dag(nodes, modules, global_policy, budget);
    let unfused_nodes = unfused_raw.into_iter().map(|(i, b)| (nodes[i].id.clone(), b)).collect();
    let mut groups = Vec::with_capacity(clusters.len());
    for (gidx, (idxs, barriers_after)) in clusters.into_iter().enumerate() {
        let sink = &nodes[*idxs.last().expect("non-empty")];
        let name = format!("loft_fused_{gidx}_{}", sink.output);
        let mod_order: Vec<usize> = idxs.iter().filter_map(|&k| matches!(nodes[k].kind, FuseStageKind::Pointwise { .. }).then_some(nodes[k].module_index)).collect::<BTreeSet<_>>().into_iter().collect();
        let stripped: Vec<Module> = mod_order.iter().map(|&mi| { let mut m = modules[mi].module.clone(); m.entry_points.clear(); m }).collect();
        let selected: Vec<LinkInput<'_>> = mod_order.iter().zip(&stripped).map(|(&mi, m)| LinkInput { module: m, ..modules[mi].clone() }).collect();
        let (mut dst, mut spans, files) = if selected.is_empty() { (Module::default(), LinkedSpanTable::new(), Vec::new()) }
            else { let l = link_modules(&selected, sources, &LinkOptions { compact: false, ..Default::default() })?; (l.module, l.spans, l.files) };
        let (multi, mod_slot) = (selected.len() > 1, mod_order.iter().enumerate().map(|(s, &mi)| (mi, s)).collect::<BTreeMap<_, _>>());
        let (mut fn_map, mut any_deriv) = (BTreeMap::new(), false);
        for &idx in &idxs {
            if let FuseStageKind::Pointwise { fn_name } = &nodes[idx].kind {
                let fh = resolve_fn_handle(&dst, selected[mod_slot[&nodes[idx].module_index]].prefix, fn_name, multi)
                    .ok_or_else(|| Diag::new(Code::E701, nodes[idx].call_site, format!("linked stage `{fn_name}` missing"), "verify stage module export name"))?;
                let ctx_ty = dst.functions[fh].arguments.iter().find(|a| is_ctx_ty(&dst, a.ty)).map(|a| a.ty);
                any_deriv |= verify_pointwise_stage(modules[nodes[idx].module_index].module, fn_name, true).uses_derivatives;
                fn_map.insert(idx, (fh, ctx_ty));
            }
        }
        let cluster_policy = idxs.iter().map(|&k| resolve_policy(global_policy, nodes[k].policy)).find(|&p| !matches!(p, FusePolicy::Auto)).unwrap_or(global_policy);
        let use_fragment = sink.is_swapchain || !matches!(sink.domain.blend, BlendMode::Opaque) || any_deriv || matches!(cluster_policy, FusePolicy::Tile);
        let ext_inputs = cluster_ext_inputs(nodes, &idxs);
        let (u32_ty, vec3u_ty, vec4f_ty) = (add_ty(&mut dst, TI::Scalar(Scalar::U32)), add_ty(&mut dst, TI::Vector { size: VectorSize::Tri, scalar: Scalar::U32 }), add_ty(&mut dst, TI::Vector { size: VectorSize::Quad, scalar: Scalar::F32 }));
        let tex_in_ty = add_ty(&mut dst, TI::Image { dim: ImageDimension::D2, arrayed: false, class: ImageClass::Sampled { kind: ScalarKind::Float, multi: false } });
        let in_gvs: Vec<Handle<GlobalVariable>> = (0..ext_inputs.len()).map(|k| add_gv(&mut dst, format!("loft_fuse_in_{k}"), k as u32, tex_in_ty)).collect();
        let uv_of = |em: &mut IrEmit, raw_xy: Handle<E>, dims: Handle<E>, add_half: bool| -> Handle<E> {
            let (df, one_f) = (em.e(E::As { expr: dims, kind: ScalarKind::Float, convert: Some(4) }), em.e(E::Literal(Literal::F32(1.0))));
            let one2 = em.e(E::Splat { size: VectorSize::Bi, value: one_f });
            let num = if add_half { let h = em.e(E::Literal(Literal::F32(0.5))); let h2 = em.e(E::Splat { size: VectorSize::Bi, value: h }); em.e(E::Binary { op: BO::Add, left: raw_xy, right: h2 }) } else { raw_xy };
            let denom = em.e(E::Math { fun: MF::Max, arg: df, arg1: Some(one2), arg2: None, arg3: None });
            em.e(E::Binary { op: BO::Divide, left: num, right: denom })
        };
        let dispatch = if use_fragment {
            let mut vs = IrEmit::new("loft_fused_vs");
            let vi = vs.arg("vi", u32_ty, Some(Binding::BuiltIn(BuiltIn::VertexIndex)));
            let (one_u, two_u, zero_f, one_f) = (vs.e(E::Literal(Literal::U32(1))), vs.e(E::Literal(Literal::U32(2))), vs.e(E::Literal(Literal::F32(0.0))), vs.e(E::Literal(Literal::F32(1.0))));
            let (bx, by) = (vs.e(E::Binary { op: BO::And, left: vi, right: one_u }), vs.e(E::Binary { op: BO::And, left: vi, right: two_u }));
            let (sx, sy) = (vs.e(E::Binary { op: BO::ShiftLeft, left: bx, right: two_u }), vs.e(E::Binary { op: BO::ShiftLeft, left: by, right: one_u }));
            let (fx, fy) = (vs.e(E::As { expr: sx, kind: ScalarKind::Float, convert: Some(4) }), vs.e(E::As { expr: sy, kind: ScalarKind::Float, convert: Some(4) }));
            let (x, y) = (vs.e(E::Binary { op: BO::Subtract, left: fx, right: one_f }), vs.e(E::Binary { op: BO::Subtract, left: fy, right: one_f }));
            let pos = vs.e(E::Compose { ty: vec4f_ty, components: vec![x, y, zero_f, one_f] });
            vs.stmt(S::Return { value: Some(pos) }); vs.f.result = Some(FunctionResult { ty: vec4f_ty, binding: Some(Binding::BuiltIn(BuiltIn::Position { invariant: false })) });
            let mut fs = IrEmit::new("loft_fused_fs");
            let fpos = fs.arg("pos", vec4f_ty, Some(Binding::BuiltIn(BuiltIn::Position { invariant: false })));
            let xy = fs.e(E::Swizzle { size: VectorSize::Bi, vector: fpos, pattern: [SC::X, SC::Y, SC::X, SC::X] });
            let (icoord, coord) = (fs.e(E::As { expr: xy, kind: ScalarKind::Sint, convert: Some(4) }), fs.e(E::As { expr: xy, kind: ScalarKind::Uint, convert: Some(4) }));
            let dims = if let Some(&gv0) = in_gvs.first() { let i0 = fs.e(E::GlobalVariable(gv0)); fs.e(E::ImageQuery { image: i0, query: ImageQuery::Size { level: None } }) }
                else { let one = fs.e(E::Literal(Literal::U32(1))); fs.e(E::Splat { size: VectorSize::Bi, value: one }) };
            let uv = uv_of(&mut fs, xy, dims, false);
            let out = emit_dag_body(&mut fs, &dst, &mut spans, nodes, &idxs, &fn_map, &ext_inputs, &in_gvs, icoord, coord, uv, dims)?;
            fs.sp = IrSpan::UNDEFINED; fs.stmt(S::Return { value: Some(out) });
            fs.f.result = Some(FunctionResult { ty: vec4f_ty, binding: Some(Binding::Location { location: 0, interpolation: None, sampling: None, blend_src: None, per_primitive: false }) });
            push_ep(&mut dst, "loft_fused_vs", ShaderStage::Vertex, [0; 3], vs.f); push_ep(&mut dst, "loft_fused_fs", ShaderStage::Fragment, [0; 3], fs.f);
            FusedDispatchKind::Fragment { vertex_entry: "loft_fused_vs".into(), fragment_entry: "loft_fused_fs".into() }
        } else {
            let tex_out_ty = add_ty(&mut dst, TI::Image { dim: ImageDimension::D2, arrayed: false, class: ImageClass::Storage { format: storage_format(sink.output_format), access: StorageAccess::STORE } });
            let out_gv = add_gv(&mut dst, "loft_fuse_out".into(), ext_inputs.len() as u32, tex_out_ty);
            let mut cs = IrEmit::new("loft_fused_cs");
            let gid = cs.arg("gid", vec3u_ty, Some(Binding::BuiltIn(BuiltIn::GlobalInvocationId)));
            let out_img = cs.e(E::GlobalVariable(out_gv));
            let dims = cs.e(E::ImageQuery { image: out_img, query: ImageQuery::Size { level: None } });
            let coord = cs.e(E::Swizzle { size: VectorSize::Bi, vector: gid, pattern: [SC::X, SC::Y, SC::X, SC::X] });
            let oob = cs.e(E::Binary { op: BO::GreaterEqual, left: coord, right: dims });
            let any_oob = cs.e(E::Relational { fun: RelationalFunction::Any, argument: oob });
            let mut ret_b = Block::new(); ret_b.push(S::Return { value: None }, IrSpan::UNDEFINED);
            cs.stmt(S::If { condition: any_oob, accept: ret_b, reject: Block::new() });
            let (icoord, cf) = (cs.e(E::As { expr: coord, kind: ScalarKind::Sint, convert: Some(4) }), cs.e(E::As { expr: coord, kind: ScalarKind::Float, convert: Some(4) }));
            let uv = uv_of(&mut cs, cf, dims, true);
            let mut out = emit_dag_body(&mut cs, &dst, &mut spans, nodes, &idxs, &fn_map, &ext_inputs, &in_gvs, icoord, coord, uv, dims)?;
            if matches!(sink.output_format, ImageFormat::Rg32Uint) { out = cs.e(E::As { expr: out, kind: ScalarKind::Uint, convert: None }); }
            cs.sp = IrSpan::UNDEFINED; cs.stmt(S::ImageStore { image: out_img, coordinate: icoord, array_index: None, value: out }); cs.stmt(S::Return { value: None });
            push_ep(&mut dst, "loft_fused_cs", ShaderStage::Compute, [8, 8, 1], cs.f);
            FusedDispatchKind::Compute { entry: "loft_fused_cs".into(), workgroup_size: [8, 8, 1] }
        };
        rebind_non_group0(&mut dst)?;
        let caps = naga_capabilities(infer_required_features(&dst));
        validate_with_caps(&dst, caps).map_err(|e| format_validation_error(&e, &spans, sources, &name))?;
        naga::compact::compact(&mut dst, naga::compact::KeepUnused::No);
        let info = validate_with_caps(&dst, caps).map_err(|e| format_validation_error(&e, &spans, sources, &name))?;
        let reflected = reflect_module(&dst, &info);
        let wgsl = to_wgsl(&dst, &info).map_err(|e| Diag::new(Code::E701, Span::NONE, format!("WGSL emit error: {e}"), "check fused shader IR"))?;
        groups.push(FusedGroup { name, node_ids: idxs.iter().map(|&k| nodes[k].id.clone()).collect(), external_inputs: ext_inputs.into_iter().map(str::to_owned).collect(), output: sink.output.clone(), dispatch, linked: LinkedModule { module: dst, info, spans, reflected, files, wgsl }, barriers_after });
    }
    Ok(FusePlan { groups, unfused_nodes })
}

static GLOBAL_NO_FUSE: AtomicBool = AtomicBool::new(false);
thread_local! {
    static TLS_NO_FUSE: Cell<Option<bool>> = const { Cell::new(None) };
}

/// Enable or disable process-wide fusion bypass (used by CLI `--no-fuse`).
pub fn set_no_fuse(disabled: bool) { GLOBAL_NO_FUSE.store(disabled, Ordering::Relaxed); }

/// Thread-scoped fusion toggle safe for parallel Rust integration tests.
pub fn with_no_fuse<T>(disabled: bool, f: impl FnOnce() -> T) -> T {
    struct Reset(Option<bool>);
    impl Drop for Reset { fn drop(&mut self) { TLS_NO_FUSE.with(|c| c.set(self.0)); } }
    let prev = TLS_NO_FUSE.with(|c| c.replace(Some(disabled)));
    let _guard = Reset(prev);
    f()
}

/// Resolves effective global fusion policy: TLS override > CLI `--no-fuse` > `LOFT_NO_FUSE` env > `requested`.
pub fn effective_global_policy(requested: FusePolicy) -> FusePolicy {
    if let Some(disabled) = TLS_NO_FUSE.with(Cell::get) { return if disabled { FusePolicy::NoFuse } else { requested }; }
    let env_off = std::env::var_os("LOFT_NO_FUSE").is_some_and(|v| !v.is_empty() && v != "0" && v != "false");
    if GLOBAL_NO_FUSE.load(Ordering::Relaxed) || env_off { FusePolicy::NoFuse } else { requested }
}

/// Synthesizes a standalone 1-stage `FusedGroup` for a pure `Pointwise` or `CombineAdd`
/// node when fusion is disabled (`FusePolicy::NoFuse`) for bit-equivalent A/B benchmarking.
pub fn synthesize_single_stage(node: &FuseNode, modules: &[LinkInput<'_>], sources: &Sources) -> Res<FusedGroup> {
    let mut single = node.clone();
    single.policy = match node.policy { FusePolicy::Auto | FusePolicy::NoFuse => FusePolicy::Auto, FusePolicy::Tile => FusePolicy::Tile, FusePolicy::Compute => FusePolicy::Compute };
    let uncapped = FuseCostBudget { max_alu_ops: u32::MAX, max_transcendentals: u32::MAX, max_live_f32_est: u32::MAX, max_sampled_reads: u32::MAX, max_storage_buffers: u32::MAX, max_storage_textures: u32::MAX, max_divergent_branches: u32::MAX };
    let plan = fuse_dag(&[single], modules, sources, FusePolicy::Auto, &uncapped)?;
    plan.groups.into_iter().next().ok_or_else(|| {
        let why = plan.unfused_nodes.first().map(|(_, b)| format!("{b:?}")).unwrap_or_default();
        Diag::new(Code::E520, node.call_site, format!("cannot synthesize standalone pass for fuse stage `{}` ({why})", node.id), "ensure the stage is pure pointwise or use `@auto`/`@tile` for Swapchain sinks")
    })
}
