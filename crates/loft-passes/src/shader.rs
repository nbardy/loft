use crate::{bsdf, program::{ExpressionOrigin, ShaderModule}, provenance};
use loft_emit::naga_ir::{self, LoweredNaga};
use loft_ir::{Bundle, Code, Diag, ModuleBlob, ModuleId, Res, ShaderTarget, Sources, Span, TableDecl, TableId};

// Match naga's WGSL Writer::reset. Names are assigned in module scope,
// so even a valid source name like `step` can be exported as `step_`.
// Reflect by source name but link each pass to the exported symbol.
pub(crate) fn wgsl_entries(ir: &naga::Module) -> impl Iterator<Item = (&naga::EntryPoint, String)> {
    use naga::{keywords::wgsl, proc::{CaseInsensitiveKeywordSet, NameKey, Namer}};
    let mut names = naga::FastHashMap::default();
    Namer::default().reset(ir, &wgsl::RESERVED_SET, &wgsl::BUILTIN_IDENTIFIER_SET,
        CaseInsensitiveKeywordSet::empty(), &["__", "_naga"], &mut names);
    ir.entry_points.iter().enumerate().map(move |(i, ep)|
        (ep, names.remove(&NameKey::EntryPoint(i as _)).expect("Naga named each entry")))
}

pub(crate) fn push_module(bundle: &mut Bundle, bytes: Box<[u8]>) -> usize {
    let index = bundle.modules.len();
    bundle.modules.push(ModuleBlob { id: ModuleId(index as u32), hash: *blake3::hash(&bytes).as_bytes(), target: ShaderTarget::Wgsl, bytes });
    index
}

pub(crate) fn push_table(bundle: &mut Bundle, mut table: TableDecl) -> TableId {
    table.id = TableId(bundle.tables.len() as u32);
    let id = table.id;
    bundle.tables.push(table);
    id
}

pub(crate) fn naga_module(name: &str, text: String, src: &Sources, features: loft_ir::GpuFeatures) -> Res<ShaderModule> {
    let mut prelude = loft_emit::quant::wgsl_prelude(&text, features);
    if text.contains("loft_ggx_energy(") {
        let table = text.contains("var<storage, read> world_luts:").then_some("world_luts")
            .or_else(|| text.contains("var<storage, read> luts:").then_some("luts"));
        prelude.push_str(&bsdf::energy_wgsl(table));
    }
    prelude.push_str(&text);
    let map = provenance::Map::new(prelude);
    let diag = |at: Option<Span>, msg: String| Diag::new(Code::E701, at.unwrap_or(Span::NONE),
        format!("WGSL validation in {name}: {msg}"), "correct the WGSL expression at this source location");
    let module = naga::front::wgsl::parse_str(&map.shader)
        .map_err(|e| diag(e.labels().find_map(|(s, _)| map.origin(s)), e.emit_to_string(&map.shader)))?;
    let mut caps = naga::valid::Capabilities::default();
    caps.set(naga::valid::Capabilities::SUBGROUP, features.contains(loft_ir::GpuFeatures::SUBGROUPS));
    caps.set(naga::valid::Capabilities::SHADER_FLOAT32_ATOMIC, features.contains(loft_ir::GpuFeatures::FLOAT32_ATOMICS));
    caps.set(naga::valid::Capabilities::RAY_QUERY, map.shader.contains("wgpu_ray_query"));
    naga::valid::Validator::new(naga::valid::ValidationFlags::all(), caps).validate(&module)
        .map_err(|e| diag(e.spans().find_map(|(s, _)| map.origin(*s)), e.emit_to_string(&map.shader)))?;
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
