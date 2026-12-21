//! Naga-IR reflection: Tier-1 values, Tier-2 ports, Tier-3 profiles, hardware features, ABI/body BLAKE3 hashes.

use crate::shader::{entry_workgroup_bytes, naga_capabilities, naga_reads_frame_clock, parse_wgsl};
use loft_ir::{BindAccess, GpuFeatures};
use naga::{
    AddressSpace, ArraySize, Binding, BuiltIn, Expression as E, Function, GlobalVariable, Handle,
    ImageClass, ImageDimension, Literal, MathFunction as MF, Module, Scalar, ScalarKind,
    Statement as S, StorageAccess, SwizzleComponent, TypeInner as TI, VectorSize,
};
use serde::Serialize;

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize)]
pub enum WgslTier { Tier1Value, Tier2Port, Tier3Internal }
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize)]
pub enum StageClass { GpuOnly }
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize)]
pub enum WgslPurity { Pure, ReadsBindings, SideEffecting }
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize)]
pub enum AdClass { SmoothC1, PiecewiseC0, NonDiff }

#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, Serialize)]
pub struct WgslFnProfile {
    pub stage: StageClass, pub purity: WgslPurity, pub det: bool, pub ad: AdClass,
    #[serde(skip)] pub features: GpuFeatures, pub reads_frame_clock: bool,
}
#[derive(Clone, Debug, PartialEq, Eq, Hash, Serialize)]
pub enum ReflectedType { Bool, F32, U32, I32, Vec2F, Vec3F, Vec4F, Array { elem: Box<ReflectedType>, len: u32 }, Struct(String) }
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct ReflectedField { pub name: String, pub ty: ReflectedType, pub offset: u32, pub size: u32 }
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct ReflectedStruct {
    pub name: String, pub span_bytes: u32, pub host_shareable: bool, pub fields: Vec<ReflectedField>,
    #[serde(skip)] pub naga_handle: Option<Handle<naga::Type>>, #[serde(skip)] pub naga_type: Option<naga::Type>,
}
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub enum ReflectedPortKind {
    StorageArray { elem_name: Option<String>, stride_bytes: u32, read_write: bool },
    StorageOpaque { min_bytes: u32, read_write: bool },
    UniformBuffer { min_bytes: u32 },
    SampledImage { dim: String, arrayed: bool, multi: bool, kind: String },
    DepthImage { dim: String, arrayed: bool, multi: bool },
    StorageImage { dim: String, arrayed: bool, format: String, access: String },
    Sampler { comparison: bool }, AccelerationStructure { vertex_return: bool }, BindingArrayUnsupported,
}
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct ReflectedPort {
    pub name: String, pub group: u32, pub binding: u32, pub loft_group: u8,
    #[serde(skip)] pub access: Option<BindAccess>, pub kind: ReflectedPortKind,
}
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct ReflectedOverride { pub name: String, pub id: Option<u16>, pub ty: ReflectedType, pub has_default: bool }
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct ReflectedFn { pub name: String, pub params: Vec<(String, ReflectedType)>, pub ret: Option<ReflectedType>, pub profile: WgslFnProfile }
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct UnreflectableFn { pub name: String, pub reason: String }
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct ReflectedEntryPoint {
    pub name: String, pub stage: String, pub workgroup_size: [u32; 3],
    pub ports: Vec<ReflectedPort>, pub workgroup_bytes: u32, pub profile: WgslFnProfile,
}
#[derive(Clone, Debug, PartialEq, Eq, Serialize)]
pub struct ReflectedWgsl {
    pub abi_hash: [u8; 32], pub body_hash: [u8; 32], pub structs: Vec<ReflectedStruct>,
    pub functions: Vec<ReflectedFn>, pub skipped_functions: Vec<UnreflectableFn>,
    pub overrides: Vec<ReflectedOverride>, pub entry_points: Vec<ReflectedEntryPoint>,
    #[serde(skip)] pub required_features: GpuFeatures,
}

/// Classify a module global variable into Loft's pass binding access model (Groups 1-3).
pub fn classify_global_access(module: &Module, gv: &GlobalVariable) -> Result<Option<BindAccess>, String> {
    let Some(rb) = &gv.binding else { return Ok(None); };
    if rb.group == 0 { return Ok(None); }
    match gv.space {
        AddressSpace::Storage { access } => Ok(Some(if access == StorageAccess::LOAD { BindAccess::ReadStorage } else { BindAccess::ReadWriteStorage })),
        AddressSpace::Handle => match &module.types[gv.ty].inner {
            TI::Sampler { .. } => Ok(Some(BindAccess::Sampler)),
            TI::Image { class: ImageClass::Storage { .. }, .. } => Ok(Some(BindAccess::StorageTex)),
            TI::Image { class: ImageClass::Sampled { .. } | ImageClass::Depth { .. }, .. } => Ok(Some(BindAccess::SampledTex)),
            TI::Image { class: ImageClass::External, .. } => Err("external video textures are unsupported".into()),
            TI::AccelerationStructure { .. } => Ok(Some(BindAccess::AccelerationStructure)),
            TI::BindingArray { .. } => Ok(Some(BindAccess::BindlessTexArray)),
            TI::Scalar(_) | TI::Vector { .. } | TI::Matrix { .. } | TI::CooperativeMatrix { .. } | TI::Atomic(_)
            | TI::Pointer { .. } | TI::ValuePointer { .. } | TI::Array { .. } | TI::Struct { .. } | TI::RayQuery { .. } =>
                Err(format!("unsupported handle resource type for `{}`", gv.name.as_deref().unwrap_or("<unnamed>"))),
        },
        AddressSpace::Uniform | AddressSpace::Function | AddressSpace::Private | AddressSpace::WorkGroup
        | AddressSpace::Immediate | AddressSpace::TaskPayload | AddressSpace::RayPayload | AddressSpace::IncomingRayPayload => Ok(None),
    }
}

fn reflect_value_type(module: &Module, th: Handle<naga::Type>) -> Result<(ReflectedType, bool), String> {
    let ty = &module.types[th];
    match &ty.inner {
        TI::Scalar(s) => match s.kind {
            ScalarKind::Bool => Ok((ReflectedType::Bool, false)),
            ScalarKind::Float if s.width == 4 => Ok((ReflectedType::F32, true)),
            ScalarKind::Uint if s.width == 4 => Ok((ReflectedType::U32, true)),
            ScalarKind::Sint if s.width == 4 => Ok((ReflectedType::I32, true)),
            ScalarKind::Float | ScalarKind::Uint | ScalarKind::Sint => Err(format!("unsupported scalar {:?}({}B)", s.kind, s.width)),
            ScalarKind::AbstractInt | ScalarKind::AbstractFloat => Err(format!("unsupported abstract scalar {:?}", s.kind)),
        },
        TI::Vector { size, scalar } if *scalar == Scalar::F32 => Ok((match size { VectorSize::Bi => ReflectedType::Vec2F, VectorSize::Tri => ReflectedType::Vec3F, VectorSize::Quad => ReflectedType::Vec4F }, true)),
        TI::Vector { size, scalar } => Err(format!("unsupported vector vec{}<{:?}({})>", *size as u8, scalar.kind, scalar.width)),
        TI::Array { base, size: ArraySize::Constant(n), .. } => { let (e, s) = reflect_value_type(module, *base)?; Ok((ReflectedType::Array { elem: Box::new(e), len: n.get() }, s)) }
        TI::Array { size: ArraySize::Pending(_) | ArraySize::Dynamic, .. } => Err("runtime-sized or override-sized array is not a Tier-1 value type".into()),
        TI::Struct { members, .. } => {
            let name = ty.name.as_deref().ok_or_else(|| "anonymous struct is not a Tier-1 value type".to_owned())?;
            let mut share = true;
            for m in members { share &= reflect_value_type(module, m.ty)?.1; }
            Ok((ReflectedType::Struct(name.to_owned()), share))
        }
        TI::Matrix { .. } | TI::CooperativeMatrix { .. } | TI::Atomic(_) | TI::Pointer { .. } | TI::ValuePointer { .. }
        | TI::Image { .. } | TI::Sampler { .. } | TI::AccelerationStructure { .. } | TI::RayQuery { .. } | TI::BindingArray { .. } =>
            Err("non-value type is not a Tier-1 value type".into()),
    }
}

fn scan_type_features(module: &Module, th: Handle<naga::Type>, visited: &mut [bool]) -> GpuFeatures {
    if visited.get(th.index()).copied().unwrap_or(true) { return GpuFeatures::empty(); }
    visited[th.index()] = true;
    let f16 = |s: &Scalar| if s.kind == ScalarKind::Float && s.width == 2 { GpuFeatures::F16 } else { GpuFeatures::empty() };
    match &module.types[th].inner {
        TI::Scalar(s) | TI::Vector { scalar: s, .. } | TI::Matrix { scalar: s, .. } | TI::ValuePointer { scalar: s, .. } => f16(s),
        TI::CooperativeMatrix { scalar, .. } => GpuFeatures::COOP_MATRIX | f16(scalar),
        TI::Atomic(s) => if s.kind == ScalarKind::Float && s.width == 4 { GpuFeatures::FLOAT32_ATOMICS } else { GpuFeatures::empty() },
        TI::Pointer { base, .. } | TI::Array { base, .. } => scan_type_features(module, *base, visited),
        TI::Struct { members, .. } => members.iter().fold(GpuFeatures::empty(), |a, m| a | scan_type_features(module, m.ty, visited)),
        TI::RayQuery { .. } | TI::AccelerationStructure { .. } => GpuFeatures::RAY_QUERY,
        TI::BindingArray { base, .. } => GpuFeatures::BINDLESS_TEXTURES | scan_type_features(module, *base, visited),
        TI::Image { .. } | TI::Sampler { .. } => GpuFeatures::empty(),
    }
}

fn type_features(module: &Module, th: Handle<naga::Type>) -> GpuFeatures { scan_type_features(module, th, &mut vec![false; module.types.len()]) }

fn binding_features(b: &Option<Binding>) -> GpuFeatures {
    if matches!(b, Some(Binding::BuiltIn(BuiltIn::NumSubgroups | BuiltIn::SubgroupId | BuiltIn::SubgroupSize | BuiltIn::SubgroupInvocationId))) { GpuFeatures::SUBGROUPS } else { GpuFeatures::empty() }
}

fn root_ptr(func: &Function, mut ptr: Handle<E>) -> Handle<E> {
    for _ in 0..func.expressions.len() {
        if let E::Access { base, .. } | E::AccessIndex { base, .. } = func.expressions[ptr] { ptr = base; } else { break; }
    }
    ptr
}

fn func_reads_frame_clock_local(module: &Module, func: &Function) -> bool {
    let (mut tag, mut ty_of) = (vec![0u8; func.expressions.len()], vec![None; func.expressions.len()]);
    for (h, expr) in func.expressions.iter() {
        let i = h.index();
        if let E::GlobalVariable(g) = expr {
            let gv = &module.global_variables[*g];
            if matches!(gv.name.as_deref(), Some("loft_tick_time" | "frame_idx")) { return true; }
            if gv.binding.as_ref().is_some_and(|b| b.group == 0 && b.binding == 0) { tag[i] = 1; ty_of[i] = Some(gv.ty); }
        } else if let E::Load { pointer } = expr { (tag[i], ty_of[i]) = (tag[pointer.index()], ty_of[pointer.index()]); }
        else if let E::AccessIndex { base, index } = expr {
            if tag[base.index()] == 1 && let Some(th) = ty_of[base.index()] {
                let st = if let TI::Pointer { base: inner, .. } = &module.types[th].inner { *inner } else { th };
                if let TI::Struct { members, .. } = &module.types[st].inner && let Some(m) = members.get(*index as usize) {
                    if matches!(m.name.as_deref(), Some("time" | "frame_idx")) { return true; }
                    if (m.offset == 128 && matches!(module.types[m.ty].inner, TI::Vector { size: VectorSize::Quad, .. })) || m.name.as_deref() == Some("eye") { tag[i] = 2; }
                }
            } else if tag[base.index()] == 2 && *index == 3 { return true; }
        } else if let E::Access { base, .. } = expr { if tag[base.index()] == 2 { return true; } }
        else if let E::Swizzle { vector, pattern, size } = expr {
            let len = match size { VectorSize::Bi => 2, VectorSize::Tri => 3, VectorSize::Quad => 4 };
            if tag[vector.index()] == 2 && pattern[..len].contains(&SwizzleComponent::W) { return true; }
        }
    }
    false
}

#[derive(Clone, Copy)]
struct FnFacts { purity: WgslPurity, ad: AdClass, features: GpuFeatures, uses_deriv: bool, uses_f32_sg: bool, stores_f_atomic: bool, reads_clock: bool }
impl FnFacts {
    fn merge(&mut self, o: Self) {
        self.purity = max_purity(self.purity, o.purity); self.ad = max_ad(self.ad, o.ad); self.features |= o.features;
        self.uses_deriv |= o.uses_deriv; self.uses_f32_sg |= o.uses_f32_sg; self.stores_f_atomic |= o.stores_f_atomic; self.reads_clock |= o.reads_clock;
    }
    fn into_profile(self) -> WgslFnProfile {
        let ad = if self.purity == WgslPurity::SideEffecting || self.features.contains(GpuFeatures::F16) { AdClass::NonDiff } else { self.ad };
        let det = !self.features.requires_nondet() && !self.uses_deriv && !self.reads_clock && !self.uses_f32_sg && !self.stores_f_atomic;
        WgslFnProfile { stage: StageClass::GpuOnly, purity: self.purity, det, ad, features: self.features, reads_frame_clock: self.reads_clock }
    }
}

fn max_purity(a: WgslPurity, b: WgslPurity) -> WgslPurity {
    let r = |p| match p { WgslPurity::Pure => 0u8, WgslPurity::ReadsBindings => 1, WgslPurity::SideEffecting => 2 };
    if r(a) >= r(b) { a } else { b }
}
fn max_ad(a: AdClass, b: AdClass) -> AdClass {
    let r = |c| match c { AdClass::SmoothC1 => 0u8, AdClass::PiecewiseC0 => 1, AdClass::NonDiff => 2 };
    if r(a) >= r(b) { a } else { b }
}
fn is_smooth_math(fun: MF) -> bool {
    matches!(fun, MF::Sin | MF::Cos | MF::Tan | MF::Asin | MF::Acos | MF::Atan | MF::Atan2 | MF::Sinh | MF::Cosh | MF::Tanh
        | MF::Asinh | MF::Acosh | MF::Atanh | MF::Exp | MF::Exp2 | MF::Log | MF::Log2 | MF::Pow | MF::Sqrt | MF::InverseSqrt
        | MF::Fma | MF::Mix | MF::SmoothStep | MF::Dot | MF::Cross | MF::Distance | MF::Length | MF::Normalize
        | MF::FaceForward | MF::Reflect | MF::Refract | MF::Transpose | MF::Determinant | MF::Degrees | MF::Radians | MF::Outer)
}

fn ptr_is_float_atomic(module: &Module, func: &Function, info: Option<&naga::valid::FunctionInfo>, ptr: Handle<E>) -> bool {
    if let Some(fi) = info.filter(|fi| ptr.index() < fi.expression_count())
        && let TI::Pointer { base, .. } = fi[ptr].ty.inner_with(&module.types)
    { return type_features(module, *base).contains(GpuFeatures::FLOAT32_ATOMICS); }
    if let E::GlobalVariable(g) = func.expressions[root_ptr(func, ptr)] {
        type_features(module, module.global_variables[g].ty).contains(GpuFeatures::FLOAT32_ATOMICS)
    } else if let E::FunctionArgument(i) = func.expressions[root_ptr(func, ptr)] {
        func.arguments.get(i as usize).is_some_and(|a| type_features(module, a.ty).contains(GpuFeatures::FLOAT32_ATOMICS))
    } else { false }
}

fn scan_block(module: &Module, func: &Function, info: Option<&naga::valid::FunctionInfo>, block: &naga::Block, facts: &mut FnFacts, callees: &mut Vec<Handle<Function>>) {
    for stmt in block {
        match stmt {
            S::Emit(_) | S::Break | S::Continue | S::Return { .. } => {}
            S::Block(b) => scan_block(module, func, info, b, facts, callees),
            S::If { accept, reject, .. } => { facts.ad = max_ad(facts.ad, AdClass::PiecewiseC0); scan_block(module, func, info, accept, facts, callees); scan_block(module, func, info, reject, facts, callees); }
            S::Switch { cases, .. } => { facts.ad = max_ad(facts.ad, AdClass::PiecewiseC0); for c in cases { scan_block(module, func, info, &c.body, facts, callees); } }
            S::Loop { body, continuing, .. } => { scan_block(module, func, info, body, facts, callees); scan_block(module, func, info, continuing, facts, callees); }
            S::Kill | S::ControlBarrier(_) | S::MemoryBarrier(_) | S::ImageStore { .. } | S::WorkGroupUniformLoad { .. } => facts.purity = WgslPurity::SideEffecting,
            S::Store { pointer, .. } => {
                let root = root_ptr(func, *pointer);
                if let E::GlobalVariable(g) = func.expressions[root] {
                    facts.purity = WgslPurity::SideEffecting;
                    let gv = &module.global_variables[g];
                    if matches!(gv.space, AddressSpace::Private | AddressSpace::WorkGroup | AddressSpace::Storage { .. })
                        && type_features(module, gv.ty).contains(GpuFeatures::FLOAT32_ATOMICS) { facts.stores_f_atomic = true; }
                } else if let E::FunctionArgument(i) = func.expressions[root]
                    && func.arguments.get(i as usize).is_some_and(|a| matches!(&module.types[a.ty].inner, TI::Pointer { space, .. } | TI::ValuePointer { space, .. } if *space != AddressSpace::Function))
                { facts.purity = WgslPurity::SideEffecting; }
            }
            S::Atomic { pointer, .. } => {
                facts.purity = WgslPurity::SideEffecting; facts.ad = AdClass::NonDiff;
                if ptr_is_float_atomic(module, func, info, *pointer) { facts.features |= GpuFeatures::FLOAT32_ATOMICS; facts.stores_f_atomic = true; }
            }
            S::ImageAtomic { .. } => { facts.purity = WgslPurity::SideEffecting; facts.ad = AdClass::NonDiff; }
            S::Call { function, .. } => callees.push(*function),
            S::RayQuery { .. } | S::RayPipelineFunction(_) => { facts.purity = WgslPurity::SideEffecting; facts.features |= GpuFeatures::RAY_QUERY; facts.ad = AdClass::NonDiff; }
            S::SubgroupBallot { .. } => { facts.purity = WgslPurity::SideEffecting; facts.features |= GpuFeatures::SUBGROUPS; facts.ad = AdClass::NonDiff; }
            S::SubgroupGather { argument, .. } | S::SubgroupCollectiveOperation { argument, .. } => {
                facts.purity = WgslPurity::SideEffecting; facts.features |= GpuFeatures::SUBGROUPS; facts.ad = AdClass::NonDiff;
                if info.filter(|fi| argument.index() < fi.expression_count()).is_some_and(|fi| matches!(fi[*argument].ty.inner_with(&module.types), TI::Scalar(s) | TI::Vector { scalar: s, .. } if s.kind == ScalarKind::Float)) {
                    facts.uses_f32_sg = true;
                }
            }
            S::CooperativeStore { .. } => { facts.purity = WgslPurity::SideEffecting; facts.features |= GpuFeatures::COOP_MATRIX; facts.ad = AdClass::NonDiff; }
        }
    }
}

fn analyze_fn(module: &Module, func: &Function, info: Option<&naga::valid::FunctionInfo>) -> (FnFacts, Vec<Handle<Function>>) {
    let mut facts = FnFacts { purity: WgslPurity::Pure, ad: AdClass::SmoothC1, features: GpuFeatures::empty(), uses_deriv: false, uses_f32_sg: false, stores_f_atomic: false, reads_clock: func_reads_frame_clock_local(module, func) };
    for a in &func.arguments { facts.features |= type_features(module, a.ty) | binding_features(&a.binding); }
    if let Some(r) = &func.result { facts.features |= type_features(module, r.ty) | binding_features(&r.binding); }
    for (_, lv) in func.local_variables.iter() { facts.features |= type_features(module, lv.ty); }
    for (_, expr) in func.expressions.iter() {
        match expr {
            E::Literal(lit) => if matches!(lit, Literal::F16(_)) { facts.features |= GpuFeatures::F16; },
            E::Constant(c) => facts.features |= type_features(module, module.constants[*c].ty),
            E::Override(o) => facts.features |= type_features(module, module.overrides[*o].ty),
            E::ZeroValue(ty) | E::Compose { ty, .. } | E::WorkGroupUniformLoadResult { ty } => facts.features |= type_features(module, *ty),
            E::GlobalVariable(g) => { facts.purity = max_purity(facts.purity, WgslPurity::ReadsBindings); facts.features |= type_features(module, module.global_variables[*g].ty); }
            E::ImageSample { .. } => facts.ad = AdClass::NonDiff,
            E::ImageLoad { .. } | E::Select { .. } => facts.ad = max_ad(facts.ad, AdClass::PiecewiseC0),
            E::Derivative { .. } => facts.uses_deriv = true,
            E::Math { fun, .. } => if !is_smooth_math(*fun) { facts.ad = max_ad(facts.ad, AdClass::PiecewiseC0); },
            E::As { kind, convert, .. } => if convert.is_none() { facts.ad = AdClass::NonDiff; } else if *kind == ScalarKind::Float && *convert == Some(2) { facts.features |= GpuFeatures::F16; },
            E::AtomicResult { ty, .. } => {
                facts.ad = AdClass::NonDiff; facts.features |= type_features(module, *ty);
                if matches!(&module.types[*ty].inner, TI::Scalar(s) if s.kind == ScalarKind::Float && s.width == 4) { facts.features |= GpuFeatures::FLOAT32_ATOMICS; }
            }
            E::RayQueryVertexPositions { .. } | E::RayQueryProceedResult | E::RayQueryGetIntersection { .. } => { facts.features |= GpuFeatures::RAY_QUERY; facts.ad = AdClass::NonDiff; }
            E::SubgroupBallotResult => { facts.features |= GpuFeatures::SUBGROUPS; facts.ad = AdClass::NonDiff; }
            E::SubgroupOperationResult { ty } => { facts.features |= GpuFeatures::SUBGROUPS | type_features(module, *ty); facts.ad = AdClass::NonDiff; }
            E::CooperativeLoad { .. } | E::CooperativeMultiplyAdd { .. } => { facts.features |= GpuFeatures::COOP_MATRIX; facts.ad = AdClass::NonDiff; }
            E::Access { .. } | E::AccessIndex { .. } | E::Splat { .. } | E::Swizzle { .. } | E::FunctionArgument(_)
            | E::LocalVariable(_) | E::Load { .. } | E::ImageQuery { .. } | E::Unary { .. } | E::Binary { .. } | E::Relational { .. } | E::CallResult(_) | E::ArrayLength(_) => {}
        }
    }
    let mut callees = Vec::new();
    scan_block(module, func, info, &func.body, &mut facts, &mut callees);
    (facts, callees)
}

/// Infer the hardware `GpuFeatures` required by a Naga module.
pub fn infer_required_features(module: &Module) -> GpuFeatures {
    let (mut f, mut visited) = (GpuFeatures::empty(), vec![false; module.types.len()]);
    for (th, _) in module.types.iter() { f |= scan_type_features(module, th, &mut visited); }
    for (_, gv) in module.global_variables.iter() { f |= scan_type_features(module, gv.ty, &mut visited); }
    for (_, c) in module.constants.iter() { f |= scan_type_features(module, c.ty, &mut visited); }
    for (_, ov) in module.overrides.iter() { f |= scan_type_features(module, ov.ty, &mut visited); }
    for (_, e) in module.global_expressions.iter() { if matches!(e, E::Literal(Literal::F16(_)) | E::As { kind: ScalarKind::Float, convert: Some(2), .. }) { f |= GpuFeatures::F16; } }
    for (_, func) in module.functions.iter() { f |= analyze_fn(module, func, None).0.features; }
    for ep in &module.entry_points { f |= analyze_fn(module, &ep.function, None).0.features; }
    f
}

fn reflect_entry_ports(module: &Module, info: &naga::valid::ModuleInfo, ep_idx: usize) -> Vec<ReflectedPort> {
    let (usage, ctx, mut ports) = (info.get_entry_point(ep_idx), module.to_ctx(), Vec::new());
    for (gh, gv) in module.global_variables.iter() {
        let Some(rb) = &gv.binding else { continue };
        if rb.group == 0 || usage[gh].is_empty() { continue; }
        let access = classify_global_access(module, gv).ok().flatten();
        let kind = match gv.space {
            AddressSpace::Storage { access: sa } => {
                let read_write = sa.intersects(StorageAccess::STORE | StorageAccess::ATOMIC);
                if let TI::Array { base, size: ArraySize::Dynamic, stride } = &module.types[gv.ty].inner {
                    ReflectedPortKind::StorageArray { elem_name: module.types[*base].name.clone(), stride_bytes: *stride, read_write }
                } else { ReflectedPortKind::StorageOpaque { min_bytes: module.types[gv.ty].inner.size(ctx), read_write } }
            }
            AddressSpace::Uniform => ReflectedPortKind::UniformBuffer { min_bytes: module.types[gv.ty].inner.size(ctx) },
            AddressSpace::Handle => match &module.types[gv.ty].inner {
                TI::Image { dim, arrayed, class } => {
                    let dim = match dim { ImageDimension::D1 => "1d", ImageDimension::D2 => "2d", ImageDimension::D3 => "3d", ImageDimension::Cube => "cube" }.into();
                    match class {
                        ImageClass::Sampled { kind, multi } => ReflectedPortKind::SampledImage { dim, arrayed: *arrayed, multi: *multi, kind: match kind { ScalarKind::Sint => "sint", ScalarKind::Uint => "uint", ScalarKind::Float => "float", ScalarKind::Bool => "bool", ScalarKind::AbstractInt => "abstract_int", ScalarKind::AbstractFloat => "abstract_float" }.into() },
                        ImageClass::Depth { multi } => ReflectedPortKind::DepthImage { dim, arrayed: *arrayed, multi: *multi },
                        ImageClass::Storage { format, access: ia } => ReflectedPortKind::StorageImage { dim, arrayed: *arrayed, format: format!("{format:?}"), access: if ia.contains(StorageAccess::ATOMIC) { "atomic" } else if ia.contains(StorageAccess::LOAD | StorageAccess::STORE) { "read_write" } else if ia.contains(StorageAccess::STORE) { "write" } else { "read" }.into() },
                        ImageClass::External => continue,
                    }
                }
                TI::Sampler { comparison } => ReflectedPortKind::Sampler { comparison: *comparison },
                TI::AccelerationStructure { vertex_return } => ReflectedPortKind::AccelerationStructure { vertex_return: *vertex_return },
                TI::BindingArray { .. } => ReflectedPortKind::BindingArrayUnsupported,
                TI::Scalar(_) | TI::Vector { .. } | TI::Matrix { .. } | TI::CooperativeMatrix { .. } | TI::Atomic(_) | TI::Pointer { .. } | TI::ValuePointer { .. } | TI::Array { .. } | TI::Struct { .. } | TI::RayQuery { .. } => continue,
            },
            AddressSpace::Function | AddressSpace::Private | AddressSpace::WorkGroup | AddressSpace::Immediate | AddressSpace::TaskPayload | AddressSpace::RayPayload | AddressSpace::IncomingRayPayload => continue,
        };
        ports.push(ReflectedPort { name: gv.name.clone().unwrap_or_else(|| format!("binding_{}_{}", rb.group, rb.binding)), group: rb.group, binding: rb.binding, loft_group: access.map_or(0, BindAccess::group), access, kind });
    }
    ports.sort_by(|a, b| (a.loft_group, a.group, a.binding, &a.name).cmp(&(b.loft_group, b.group, b.binding, &b.name)));
    ports
}

/// Reflect a validated Naga module into Tier-1 structs, Tier-2 ports, Tier-3 profiles, and hashes.
pub fn reflect_module(module: &Module, info: &naga::valid::ModuleInfo) -> ReflectedWgsl {
    let ctx = module.to_ctx();
    let mut structs: Vec<_> = module.types.iter().filter_map(|(handle, ty)| {
        let (TI::Struct { members, span }, Some(name)) = (&ty.inner, ty.name.as_deref()) else { return None };
        let (mut fields, mut share) = (Vec::with_capacity(members.len()), true);
        for (i, m) in members.iter().enumerate() {
            let (ft, s) = reflect_value_type(module, m.ty).ok()?;
            share &= s;
            fields.push(ReflectedField { name: m.name.clone().unwrap_or_else(|| format!("field_{i}")), ty: ft, offset: m.offset, size: module.types[m.ty].inner.size(ctx) });
        }
        Some(ReflectedStruct { name: name.to_owned(), span_bytes: *span, host_shareable: share, fields, naga_handle: Some(handle), naga_type: Some(ty.clone()) })
    }).collect();
    structs.sort_by(|a, b| a.name.cmp(&b.name));
    let mut overrides: Vec<_> = module.overrides.iter().enumerate().filter_map(|(i, (_, ov))| {
        let (ty, _) = reflect_value_type(module, ov.ty).ok()?;
        let name = ov.name.clone().unwrap_or_else(|| ov.id.map_or_else(|| format!("override_{i}"), |id| id.to_string()));
        Some(ReflectedOverride { name, id: ov.id, ty, has_default: ov.init.is_some() })
    }).collect();
    overrides.sort_by(|a, b| (&a.name, a.id).cmp(&(&b.name, b.id)));

    let (mut fn_facts, mut functions, mut skipped_functions) = (Vec::with_capacity(module.functions.len()), Vec::new(), Vec::new());
    for (fh, func) in module.functions.iter() {
        let (mut facts, callees) = analyze_fn(module, func, Some(&info[fh]));
        for c in callees { if let Some(&cf) = fn_facts.get(c.index()) { facts.merge(cf); } }
        fn_facts.push(facts);
        let name = func.name.clone().unwrap_or_else(|| format!("fn_{}", fh.index()));
        let sig = (|| -> Result<_, String> {
            let params = func.arguments.iter().enumerate().map(|(i, a)| reflect_value_type(module, a.ty)
                .map(|(ty, _)| (a.name.clone().unwrap_or_else(|| format!("arg_{i}")), ty))
                .map_err(|r| format!("param `{}`: {r}", a.name.as_deref().unwrap_or("arg")))).collect::<Result<Vec<_>, _>>()?;
            let ret = func.result.as_ref().map(|r| reflect_value_type(module, r.ty).map(|(t, _)| t).map_err(|e| format!("return type: {e}"))).transpose()?;
            Ok((params, ret))
        })();
        match sig { Ok((params, ret)) => functions.push(ReflectedFn { name, params, ret, profile: facts.into_profile() }), Err(reason) => skipped_functions.push(UnreflectableFn { name, reason }) }
    }
    functions.sort_by(|a, b| a.name.cmp(&b.name));
    skipped_functions.sort_by(|a, b| a.name.cmp(&b.name));

    let mut entry_points: Vec<_> = module.entry_points.iter().enumerate().map(|(i, ep)| {
        let (mut facts, callees) = analyze_fn(module, &ep.function, Some(info.get_entry_point(i)));
        for c in callees { if let Some(&cf) = fn_facts.get(c.index()) { facts.merge(cf); } }
        facts.reads_clock |= naga_reads_frame_clock(module, &[i]);
        ReflectedEntryPoint { name: ep.name.clone(), stage: format!("{:?}", ep.stage).to_ascii_lowercase(), workgroup_size: ep.workgroup_size, ports: reflect_entry_ports(module, info, i), workgroup_bytes: entry_workgroup_bytes(module, info, i), profile: facts.into_profile() }
    }).collect();
    entry_points.sort_by(|a, b| (&a.stage, &a.name).cmp(&(&b.stage, &b.name)));

    let required_features = functions.iter().map(|f| f.profile.features).chain(entry_points.iter().map(|e| e.profile.features)).fold(infer_required_features(module), |a, b| a | b);
    let (mut abi, mut body) = (blake3::Hasher::new(), blake3::Hasher::new());
    abi.update(b"loft-wgsl-abi-v1\0");
    abi.update(&serde_json::to_vec(&(&structs, &functions, &overrides, &entry_points, required_features.bits())).unwrap_or_default());
    let abi_hash = *abi.finalize().as_bytes();
    body.update(b"loft-wgsl-body-v1\0"); body.update(&abi_hash);
    if let Ok(wgsl) = naga::back::wgsl::write_string(module, info, naga::back::wgsl::WriterFlags::empty()) { body.update(wgsl.as_bytes()); }
    else { body.update(&serde_json::to_vec(&(module.functions.len(), module.entry_points.len(), module.global_variables.len(), module.constants.len())).unwrap_or_default()); }
    ReflectedWgsl { abi_hash, body_hash: *body.finalize().as_bytes(), structs, functions, skipped_functions, overrides, entry_points, required_features }
}

/// Parse, validate, and reflect a WGSL source string under the requested `GpuFeatures`.
pub fn reflect_wgsl_str(source: &str, features: GpuFeatures) -> Result<(Module, naga::valid::ModuleInfo, ReflectedWgsl), String> {
    let mut caps = naga_capabilities(features);
    if source.contains("ray_query") || source.contains("acceleration_structure") { caps |= naga::valid::Capabilities::RAY_QUERY; }
    let module = parse_wgsl(source, caps).map_err(|e| e.emit_to_string(source))?;
    let info = loft_emit::naga_ir::validate_with_caps(&module, caps).map_err(|e| e.emit_to_string(source))?;
    let reflected = reflect_module(&module, &info);
    Ok((module, info, reflected))
}

/// Parse, validate, and summarize a WGSL source string without returning the Naga IR.
pub fn reflect_wgsl_summary(source: &str, features: GpuFeatures) -> Result<ReflectedWgsl, String> { reflect_wgsl_str(source, features).map(|(_, _, r)| r) }

/// Return sorted lowercase hardware feature names for every flag set in `features`.
pub fn feature_names(features: GpuFeatures) -> Vec<String> {
    const T: &[(GpuFeatures, &str)] = &[
        (GpuFeatures::BINDLESS_TEXTURES, "bindless_textures"), (GpuFeatures::COOP_MATRIX, "coop_matrix"), (GpuFeatures::F16, "f16"),
        (GpuFeatures::FLOAT32_ATOMICS, "float32_atomics"), (GpuFeatures::INT_ATOMICS, "int_atomics"), (GpuFeatures::MULTI_DRAW_INDIRECT, "multi_draw_indirect"),
        (GpuFeatures::PACKED_INT8_DOT, "packed_int8_dot"), (GpuFeatures::PIPELINE_CACHE, "pipeline_cache"), (GpuFeatures::RAY_QUERY, "ray_query"),
        (GpuFeatures::SUBGROUPS, "subgroups"), (GpuFeatures::TIMESTAMPS, "timestamps"),
    ];
    T.iter().filter_map(|&(flag, name)| features.contains(flag).then(|| (*name).to_owned())).collect()
}

fn fmt_ty(ty: &ReflectedType) -> String {
    match ty {
        ReflectedType::Bool => "bool".into(), ReflectedType::F32 => "f32".into(), ReflectedType::U32 => "u32".into(), ReflectedType::I32 => "i32".into(),
        ReflectedType::Vec2F => "vec2f".into(), ReflectedType::Vec3F => "vec3f".into(), ReflectedType::Vec4F => "vec4f".into(),
        ReflectedType::Array { elem, len } => format!("array<{}, {len}>", fmt_ty(elem)), ReflectedType::Struct(n) => n.clone(),
    }
}

/// Format compact, human-readable signature summary lines for `loft context`.
pub fn format_summary_lines(r: &ReflectedWgsl) -> Vec<String> {
    let mut out = Vec::new();
    for s in &r.structs { out.push(format!("struct {} {{ {} }} // {} B", s.name, s.fields.iter().map(|f| format!("{}: {}", f.name, fmt_ty(&f.ty))).collect::<Vec<_>>().join(", "), s.span_bytes)); }
    for o in &r.overrides { out.push(format!("override {}: {}", o.name, fmt_ty(&o.ty))); }
    for f in &r.functions {
        let ps = f.params.iter().map(|(n, t)| format!("{n}: {}", fmt_ty(t))).collect::<Vec<_>>().join(", ");
        let ret = f.ret.as_ref().map_or_else(String::new, |t| format!(" -> {}", fmt_ty(t)));
        let ad = match f.profile.ad { AdClass::SmoothC1 => "C1", AdClass::PiecewiseC0 => "C0", AdClass::NonDiff => "nondiff" };
        out.push(format!("fn {}({ps}){ret} // [{}, {ad}]", f.name, if f.profile.det { "det" } else { "nondet" }));
    }
    for ep in &r.entry_points {
        let ps = ep.ports.iter().map(|p| format!("{}:@group({})@binding({})", p.name, p.group, p.binding)).collect::<Vec<_>>().join(", ");
        out.push(format!("@{} entry {}(ports: {ps}) // workgroup [{},{},{}]", ep.stage, ep.name, ep.workgroup_size[0], ep.workgroup_size[1], ep.workgroup_size[2]));
    }
    out
}
