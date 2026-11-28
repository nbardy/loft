use crate::{bsdf, program::ShaderModule, provenance};
use loft_ir::{Bundle, Code, Diag, ModuleBlob, ModuleId, Res, ShaderTarget, Sources, Span, TableDecl, TableId};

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
        let table = if text.contains("var<storage, read> world_luts:") { Some("world_luts") }
            else if text.contains("var<storage, read> luts:") { Some("luts") } else { None };
        prelude.push_str(&bsdf::energy_wgsl(table));
    }
    prelude.push_str(&text);
    let map = provenance::Map::new(prelude);
    let diag = |at: Option<Span>, msg: String| Diag::new(
        Code::E701, at.unwrap_or(Span::NONE), format!("WGSL validation in {name}: {msg}"),
        "correct the WGSL expression at this source location");
    let module = naga::front::wgsl::parse_str(&map.shader)
        .map_err(|e| diag(e.labels().find_map(|(s, _)| map.origin(s)), e.emit_to_string(&map.shader)))?;
    let mut caps = naga::valid::Capabilities::default();
    caps.set(naga::valid::Capabilities::SUBGROUP, features.contains(loft_ir::GpuFeatures::SUBGROUPS));
    caps.set(naga::valid::Capabilities::SHADER_FLOAT32_ATOMIC, features.contains(loft_ir::GpuFeatures::FLOAT32_ATOMICS));
    naga::valid::Validator::new(naga::valid::ValidationFlags::all(), caps).validate(&module)
        .map_err(|e| diag(e.spans().find_map(|(s, _)| map.origin(*s)), e.emit_to_string(&map.shader)))?;
    let origins = map.expressions(&module, src);
    Ok(ShaderModule { name: name.into(), wgsl: map.shader, naga: module, span: None, origins })
}
