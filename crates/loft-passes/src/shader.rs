use crate::{bsdf, program::{ExpressionOrigin, ShaderModule}, provenance};
use loft_emit::naga_ir::{self, LoweredNaga};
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
    caps.set(naga::valid::Capabilities::RAY_QUERY, map.shader.contains("wgpu_ray_query"));
    naga::valid::Validator::new(naga::valid::ValidationFlags::all(), caps).validate(&module)
        .map_err(|e| diag(e.spans().find_map(|(s, _)| map.origin(*s)), e.emit_to_string(&map.shader)))?;
    let origins = map.expressions(&module, src);
    Ok(ShaderModule { name: name.into(), wgsl: map.shader, naga: module, span: None, origins })
}

pub(crate) fn naga_module_from_ir(
    name: &str, lowered: LoweredNaga, at: Span, src: Option<&Sources>,
) -> Res<(ShaderModule, naga::valid::ModuleInfo)> {
    let LoweredNaga { module, spans } = lowered;
    let diag = |at, message| Diag::new(Code::E701, at, format!("shader validation in {name}: {message}"),
        "correct the shader expression at this source location");
    let info = naga_ir::validate(&module).map_err(|e| {
        diag(e.spans().find_map(|(s, _)| spans.origin(*s)).unwrap_or(at), format!("{e:?}"))
    })?;
    let wgsl = naga_ir::to_wgsl(&module, &info).map_err(|e| diag(at, e.to_string()))?;
    let mut origins = Vec::new();
    if let Some(src) = src {
        for (id, function) in module.functions.iter() {
            for (expression, _) in function.expressions.iter() {
                if let Some(span) = spans.origin(function.expressions.get_span(expression)) {
                    let (file, line, col, _, _) = src.locate(span);
                    origins.push(ExpressionOrigin { function: id.index(), expression: expression.index(), span: (file, line, col) });
                }
            }
        }
    }
    Ok((ShaderModule { name: name.into(), wgsl, naga: module, span: None, origins }, info))
}
