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
    let mut caps = C::default();
    caps.set(C::SHADER_FLOAT16, features.contains(GpuFeatures::F16));
    caps.set(C::SUBGROUP | C::SUBGROUP_BARRIER, features.contains(GpuFeatures::SUBGROUPS));
    caps.set(C::SHADER_FLOAT32_ATOMIC, features.contains(GpuFeatures::FLOAT32_ATOMICS));
    caps.set(C::COOPERATIVE_MATRIX, features.contains(GpuFeatures::COOP_MATRIX));
    caps.set(C::RAY_QUERY, features.contains(GpuFeatures::RAY_QUERY));
    caps.set(C::TEXTURE_AND_SAMPLER_BINDING_ARRAY | C::TEXTURE_AND_SAMPLER_BINDING_ARRAY_NON_UNIFORM_INDEXING, features.contains(GpuFeatures::BINDLESS_TEXTURES));
    caps
}

pub(crate) fn format_stride_mismatch(ir: &naga::Module, elem_ty: naga::Handle<naga::Type>, binding_name: &str, resource_name: &str, wgsl_stride_bytes: u32, loft_stride_bytes: u32) -> String {
    let (delta_bytes, ctx) = (i64::from(wgsl_stride_bytes) - i64::from(loft_stride_bytes), ir.to_ctx());
    let detail = match &ir.types[elem_ty].inner {
        naga::TypeInner::Struct { members, span } => {
            let name = ir.types[elem_ty].name.as_deref().unwrap_or("<anonymous>");
            let fields: Vec<_> = members.iter().enumerate().map(|(i, m)| format!("#{i} {}@{}(+{}B)", m.name.as_deref().unwrap_or("_"), m.offset, ir.types[m.ty].inner.size(ctx))).collect();
            format!("; wgsl_struct={name} (span={span}B): [{}]", fields.join(", "))
        }
        other => format!("; wgsl_elem_size={}B", other.size(ctx)),
    };
    format!("E520_STRIDE_MISMATCH: WGSL binding `{binding_name}` for table `{resource_name}` has wgsl_stride_bytes={wgsl_stride_bytes}, loft_stride_bytes={loft_stride_bytes}, delta_bytes={delta_bytes:+}{detail}")
}

pub(crate) fn entry_workgroup_bytes(ir: &naga::Module, info: &naga::valid::ModuleInfo, entry_index: usize) -> u32 {
    let (usage, ctx) = (info.get_entry_point(entry_index), ir.to_ctx());
    ir.global_variables.iter().filter(|(h, v)| v.space == naga::AddressSpace::WorkGroup && !usage[*h].is_empty()).map(|(_, v)| ir.types[v.ty].inner.size(ctx)).sum()
}

pub(crate) fn wgsl_reads_frame_clock(wgsl: &str) -> bool {
    let is_id = |b: u8| b.is_ascii_alphanumeric() || b == b'_';
    let has = |line: &str, needle: &str, dot: bool| {
        let (bytes, mut at) = (line.as_bytes(), 0);
        while let Some(rel) = line[at..].find(needle) {
            let (p, e) = (at + rel, at + rel + needle.len());
            if (if dot { p > 0 && bytes[p - 1] == b'.' } else { p == 0 || !is_id(bytes[p - 1]) }) && (e == bytes.len() || !is_id(bytes[e])) { return true; }
            at = p + 1;
        }
        false
    };
    wgsl.lines().map(|l| l.split("//").next().unwrap_or("")).any(|l| has(l, "time", true) || has(l, "frame_idx", true) || has(l, "frame_idx", false) || has(l, "loft_tick_time", false))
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
    let module = naga::front::wgsl::parse_str(&map.shader).map_err(|e| diag(e.labels().find_map(|(s, _)| map.origin(s)), e.emit_to_string(&map.shader)))?;
    let mut caps = naga_capabilities(features);
    if map.shader.contains("wgpu_ray_query") { caps |= naga::valid::Capabilities::RAY_QUERY; }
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
