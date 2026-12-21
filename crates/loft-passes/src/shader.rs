use crate::{bsdf, program::{ExpressionOrigin, ShaderModule, ViewSpec}, provenance};
use loft_emit::naga_ir::{self, LoweredNaga};
use loft_ir::{Bundle, Code, Diag, GpuFeatures, ModuleBlob, ModuleId, PassDecl, PassId, PassRun, Res, ShaderTarget, Sources, Span, TableDecl, TableId, execution::{PassDeterminism, PassTrigger, TriggerSpec}};
use loft_parse::ast::ToleranceSpec;
use std::collections::BTreeMap;

// Match naga's WGSL Writer::reset: reflect by source name, link each pass to the exported symbol.
pub(crate) fn wgsl_entries(ir: &naga::Module) -> impl Iterator<Item = (&naga::EntryPoint, String)> {
    use naga::{keywords::wgsl, proc::{CaseInsensitiveKeywordSet, NameKey, Namer}};
    let mut names = naga::FastHashMap::default();
    Namer::default().reset(ir, &wgsl::RESERVED_SET, &wgsl::BUILTIN_IDENTIFIER_SET, CaseInsensitiveKeywordSet::empty(), &["__", "_naga"], &mut names);
    ir.entry_points.iter().enumerate().map(move |(i, ep)| (ep, names.remove(&NameKey::EntryPoint(i as _)).expect("Naga named each entry")))
}

/// Push a WGSL module blob, deduplicating identical shader bytes by BLAKE3 hash.
pub(crate) fn push_module(bundle: &mut Bundle, bytes: Box<[u8]>) -> usize {
    let hash = *blake3::hash(&bytes).as_bytes();
    if let Some(existing) = bundle.modules.iter().position(|m| m.target == ShaderTarget::Wgsl && m.hash == hash && m.bytes == bytes) { return existing; }
    let index = bundle.modules.len();
    bundle.modules.push(ModuleBlob { id: ModuleId(index as u32), hash, target: ShaderTarget::Wgsl, bytes });
    index
}

pub(crate) fn push_table(bundle: &mut Bundle, mut table: TableDecl) -> TableId {
    table.id = TableId(bundle.tables.len() as u32);
    let id = table.id;
    bundle.tables.push(table);
    id
}

pub(crate) fn naga_capabilities(features: GpuFeatures) -> naga::valid::Capabilities {
    use naga::valid::Capabilities as C;
    const MAP: &[(GpuFeatures, C)] = &[
        (GpuFeatures::F16, C::SHADER_FLOAT16),
        (GpuFeatures::SUBGROUPS, C::SUBGROUP.union(C::SUBGROUP_BARRIER)),
        (GpuFeatures::FLOAT32_ATOMICS, C::SHADER_FLOAT32_ATOMIC),
        (GpuFeatures::COOP_MATRIX, C::COOPERATIVE_MATRIX),
        (GpuFeatures::RAY_QUERY, C::RAY_QUERY),
        (GpuFeatures::BINDLESS_TEXTURES, C::TEXTURE_AND_SAMPLER_BINDING_ARRAY.union(C::TEXTURE_AND_SAMPLER_BINDING_ARRAY_NON_UNIFORM_INDEXING)),
    ];
    MAP.iter().fold(C::SHADER_FLOAT16_IN_FLOAT32, |acc, &(f, c)| if features.contains(f) { acc | c } else { acc })
}

pub(crate) fn parse_wgsl(source: &str, caps: naga::valid::Capabilities) -> Result<naga::Module, naga::front::wgsl::ParseError> {
    let mut opts = naga::front::wgsl::Options::new();
    opts.capabilities = caps;
    naga::front::wgsl::Frontend::new_with_options(opts).parse(source)
}

pub(crate) fn format_stride_mismatch(ir: &naga::Module, elem_ty: naga::Handle<naga::Type>, binding_name: &str, resource_name: &str, wgsl_stride_bytes: u32, loft_stride_bytes: u32) -> String {
    let (delta_bytes, ctx) = (i64::from(wgsl_stride_bytes) - i64::from(loft_stride_bytes), ir.to_ctx());
    let detail = if let naga::TypeInner::Struct { members, span } = &ir.types[elem_ty].inner {
        let name = ir.types[elem_ty].name.as_deref().unwrap_or("<anonymous>");
        let fields: Vec<_> = members.iter().enumerate().map(|(i, m)| format!("#{i} {}@{}(+{}B)", m.name.as_deref().unwrap_or("_"), m.offset, ir.types[m.ty].inner.size(ctx))).collect();
        format!("; wgsl_struct={name} (span={span}B): [{}]", fields.join(", "))
    } else {
        format!("; wgsl_elem_size={}B", ir.types[elem_ty].inner.size(ctx))
    };
    format!("E520_STRIDE_MISMATCH: WGSL binding `{binding_name}` for table `{resource_name}` has wgsl_stride_bytes={wgsl_stride_bytes}, loft_stride_bytes={loft_stride_bytes}, delta_bytes={delta_bytes:+}{detail}")
}

pub(crate) fn entry_workgroup_bytes(ir: &naga::Module, info: &naga::valid::ModuleInfo, entry_index: usize) -> u32 {
    let (usage, ctx) = (info.get_entry_point(entry_index), ir.to_ctx());
    ir.global_variables.iter().filter(|(h, v)| v.space == naga::AddressSpace::WorkGroup && !usage[*h].is_empty()).map(|(_, v)| ir.types[v.ty].inner.size(ctx)).sum()
}

/// Inspect Naga IR reachable from `entry_indices` (or all entries if empty) for reads of the frame clock (`@group(0) @binding(0)` `eye.w` / `time` / `frame_idx`, or globals `loft_tick_time` / `frame_idx`).
pub(crate) fn naga_reads_frame_clock(ir: &naga::Module, entry_indices: &[usize]) -> bool {
    use naga::{Expression as E, Statement as S, SwizzleComponent, TypeInner, VectorSize};
    let is_frame = |g: &naga::GlobalVariable| g.binding.as_ref().is_some_and(|b| b.group == 0 && b.binding == 0);
    let is_clock = |g: &naga::GlobalVariable| matches!(g.name.as_deref(), Some("loft_tick_time" | "frame_idx"));
    fn collect_calls(block: &naga::Block, visited: &mut [bool], queue: &mut Vec<naga::Handle<naga::Function>>) {
        for stmt in block {
            match stmt {
                S::Block(b) => collect_calls(b, visited, queue),
                S::If { accept, reject, .. } => { collect_calls(accept, visited, queue); collect_calls(reject, visited, queue); }
                S::Switch { cases, .. } => for c in cases { collect_calls(&c.body, visited, queue); },
                S::Loop { body, continuing, .. } => { collect_calls(body, visited, queue); collect_calls(continuing, visited, queue); }
                S::Call { function, .. } => if !std::mem::replace(&mut visited[function.index()], true) { queue.push(*function); }
                S::Emit(_) | S::Break | S::Continue | S::Return { .. } | S::Kill | S::Store { .. }
                | S::ControlBarrier(_) | S::MemoryBarrier(_) | S::ImageStore { .. } | S::Atomic { .. }
                | S::ImageAtomic { .. } | S::WorkGroupUniformLoad { .. } | S::RayQuery { .. }
                | S::RayPipelineFunction(_) | S::SubgroupBallot { .. } | S::SubgroupGather { .. }
                | S::SubgroupCollectiveOperation { .. } | S::CooperativeStore { .. } => {}
            }
        }
    }
    let check_fn = |func: &naga::Function| -> bool {
        let (mut tag, mut ty_of) = (vec![0u8; func.expressions.len()], vec![None; func.expressions.len()]);
        for (h, expr) in func.expressions.iter() {
            let idx = h.index();
            if let E::GlobalVariable(g) = expr {
                let gv = &ir.global_variables[*g];
                if is_clock(gv) { return true; }
                if is_frame(gv) { tag[idx] = 1; ty_of[idx] = Some(gv.ty); }
            } else if let E::Load { pointer } = expr {
                tag[idx] = tag[pointer.index()];
                ty_of[idx] = ty_of[pointer.index()];
            } else if let E::AccessIndex { base, index } = expr {
                let bt = tag[base.index()];
                if bt == 1 && let Some(th) = ty_of[base.index()] {
                    let st = if let TypeInner::Pointer { base: inner, .. } = &ir.types[th].inner { *inner } else { th };
                    if let TypeInner::Struct { members, .. } = &ir.types[st].inner && let Some(m) = members.get(*index as usize) {
                        if matches!(m.name.as_deref(), Some("time" | "frame_idx")) { return true; }
                        if (m.offset == 128 && matches!(ir.types[m.ty].inner, TypeInner::Vector { size: VectorSize::Quad, .. })) || m.name.as_deref() == Some("eye") {
                            tag[idx] = 2;
                        }
                    }
                } else if bt == 2 && *index == 3 {
                    return true;
                }
            } else if let E::Access { base, .. } = expr {
                if tag[base.index()] == 2 { return true; }
            } else if let E::Swizzle { vector, pattern, size } = expr {
                let len = match size { VectorSize::Bi => 2, VectorSize::Tri => 3, VectorSize::Quad => 4 };
                if tag[vector.index()] == 2 && pattern[..len].contains(&SwizzleComponent::W) { return true; }
            }
        }
        false
    };
    let (mut visited, mut queue) = (vec![false; ir.functions.len()], Vec::new());
    let entries: Vec<usize> = if entry_indices.is_empty() { (0..ir.entry_points.len()).collect() } else { entry_indices.to_vec() };
    for &ei in &entries {
        if let Some(ep) = ir.entry_points.get(ei) {
            if check_fn(&ep.function) { return true; }
            collect_calls(&ep.function.body, &mut visited, &mut queue);
        }
    }
    while let Some(fh) = queue.pop() {
        let f = &ir.functions[fh];
        if check_fn(f) { return true; }
        collect_calls(&f.body, &mut visited, &mut queue);
    }
    false
}

pub(crate) fn pass_determinism(pass: PassId, det: bool, tol: Option<ToleranceSpec>) -> PassDeterminism {
    if det { PassDeterminism::exact(pass) }
    else if let Some(t) = tol { PassDeterminism::nondet(pass, t.max_abs, t.max_rel, t.psnr_min) }
    else { PassDeterminism::nondet(pass, f32::INFINITY, f32::INFINITY, 0.0) }
}

pub(crate) fn record_views(pass: &PassDecl, views: &[ViewSpec], mut lookup: impl FnMut(&str) -> Option<TableId>, out: &mut BTreeMap<(PassId, TableId, bool), (u64, u64)>) {
    fn walk<F: FnMut(&str) -> Option<TableId>>(pass: &PassDecl, views: &[ViewSpec], lookup: &mut F, out: &mut BTreeMap<(PassId, TableId, bool), (u64, u64)>) {
        match &pass.run {
            PassRun::PassLoop { body, .. } => for child in body { walk(child, views, lookup, out); },
            PassRun::Compute { .. } | PassRun::ComputeFusedTicks { .. } | PassRun::ComputeNonDetTicks { .. } | PassRun::RenderBundle { .. } | PassRun::GenerateMips { .. } => {
                for v in views { if let Some(tid) = lookup(&v.table) { out.insert((pass.id, tid, v.write), (v.offset, v.size)); } }
            }
        }
    }
    if !views.is_empty() { walk(pass, views, &mut lookup, out); }
}

pub(crate) fn attach_dirty_tables(triggers: &mut [TriggerSpec], base: usize, names: &[(usize, String)], lookup: &BTreeMap<String, TableId>) {
    for (idx, name) in names {
        if let Some(&tid) = lookup.get(name) && let Some(spec) = triggers.get_mut(base + *idx) && let PassTrigger::Dirty { tables, .. } = &mut spec.trigger && !tables.contains(&tid) {
            tables.push(tid);
        }
    }
}

pub(crate) fn naga_module(name: &str, text: String, src: &Sources, features: GpuFeatures) -> Res<ShaderModule> {
    let mut prelude = loft_emit::quant::wgsl_prelude(&text, features);
    if text.contains("loft_ggx_energy(") {
        let table = text.contains("var<storage, read> world_luts:").then_some("world_luts").or_else(|| text.contains("var<storage, read> luts:").then_some("luts"));
        prelude.push_str(&bsdf::energy_wgsl(table));
    }
    prelude.push_str(&text);
    let map = provenance::Map::new(prelude);
    let diag = |at: Option<Span>, msg: String| Diag::new(Code::E701, at.unwrap_or(Span::NONE), format!("WGSL validation in {name}: {msg}"), "correct the WGSL expression at this source location");
    let mut caps = naga_capabilities(features);
    if map.shader.contains("wgpu_ray_query") { caps |= naga::valid::Capabilities::RAY_QUERY; }
    let module = parse_wgsl(&map.shader, caps).map_err(|e| diag(e.labels().find_map(|(s, _)| map.origin(s)), e.emit_to_string(&map.shader)))?;
    naga::valid::Validator::new(naga::valid::ValidationFlags::all(), caps).validate(&module).map_err(|e| diag(e.spans().find_map(|(s, _)| map.origin(*s)), e.emit_to_string(&map.shader)))?;
    let origins = map.expressions(&module, src);
    Ok(ShaderModule { name: name.into(), wgsl: map.shader, naga: module, span: None, origins })
}

pub(crate) fn naga_module_from_ir(name: &str, lowered: LoweredNaga, at: Span, src: Option<&Sources>) -> Res<(ShaderModule, naga::valid::ModuleInfo)> {
    let LoweredNaga { module, spans } = lowered;
    let diag = |at, msg| Diag::new(Code::E701, at, format!("shader validation in {name}: {msg}"), "correct the shader expression at this source location");
    let info = naga_ir::validate(&module).map_err(|e| diag(e.spans().find_map(|(s, _)| spans.origin(*s)).unwrap_or(at), format!("{e:?}")))?;
    let wgsl = naga_ir::to_wgsl(&module, &info).map_err(|e| diag(at, e.to_string()))?;
    let spans = &spans;
    let origins = src.map_or_else(Vec::new, |src| module.functions.iter().flat_map(|(id, f)| f.expressions.iter().filter_map(move |(e, _)| {
        let (file, line, col, _, _) = src.locate(spans.origin(f.expressions.get_span(e))?);
        Some(ExpressionOrigin { function: id.index(), expression: e.index(), span: (file, line, col) })
    })).collect());
    Ok((ShaderModule { name: name.into(), wgsl, naga: module, span: None, origins }, info))
}
