//! Deterministic Naga IR linker, span provenance mapper, override evaluator, and `//@import` loader.

use crate::legacy_holes::skip_comment;
use crate::naga_reflect::{ReflectedWgsl, classify_global_access, feature_names, infer_required_features, reflect_module};
use crate::program::ExpressionOrigin;
use crate::shader::{naga_capabilities, parse_wgsl};
use loft_emit::naga_ir::{to_wgsl, validate_with_caps};
use loft_ir::{BindAccess, Code, Diag, GpuFeatures, Res, Sources, Span};
use naga::{ArraySize, Expression as E, Handle, Literal, ScalarKind, Statement as S, TypeInner as TI};
use std::{collections::{BTreeMap, BTreeSet}, num::NonZeroU32, path::{Path, PathBuf}};

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct SpanOrigin { pub span: Span, pub call_site: Option<u32> }

#[derive(Clone, Debug, Default)]
pub struct LinkedSpanTable { origins: Vec<SpanOrigin> }

impl LinkedSpanTable {
    pub fn new() -> Self { Self::default() }
    pub fn intern(&mut self, span: Span, call_site: Option<u32>) -> naga::Span {
        if span == Span::NONE { return naga::Span::UNDEFINED; }
        let id = u32::try_from(self.origins.len() + 1).expect("span origin overflow");
        self.origins.push(SpanOrigin { span, call_site });
        naga::Span::new(id, id + 1)
    }
    pub fn origin(&self, ir_span: naga::Span) -> Option<SpanOrigin> { self.origins.get(ir_span.to_range()?.start.checked_sub(1)?).copied() }
    pub fn chain(&self, ir_span: naga::Span) -> Vec<Span> {
        let Some(first) = self.origin(ir_span) else { return Vec::new(); };
        let (mut out, mut cur) = (vec![first.span], first.call_site);
        for _ in 0..64 {
            let Some(node) = cur.and_then(|id| (id as usize).checked_sub(1)).and_then(|i| self.origins.get(i)) else { break };
            out.push(node.span); cur = node.call_site;
        }
        out
    }
    pub fn len(&self) -> usize { self.origins.len() }
    pub fn is_empty(&self) -> bool { self.origins.is_empty() }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct WgslImport { pub path: String, pub alias: Option<String>, pub line: usize }
#[derive(Clone, Debug)]
pub struct LinkInput<'a> {
    pub prefix: &'a str, pub module: &'a naga::Module, pub file_id: Option<u16>,
    pub span_table: Option<&'a LinkedSpanTable>, pub call_site: Option<u32>, pub pinned_structs: Vec<String>,
}
#[derive(Clone, Debug)]
pub struct LinkOptions {
    pub substitutions: BTreeMap<String, PathBuf>, pub overrides: BTreeMap<String, f64>,
    pub retain_entries: Vec<String>, pub features: GpuFeatures, pub compact: bool, pub rebind_loft_groups: bool,
}
impl Default for LinkOptions {
    fn default() -> Self { Self { substitutions: BTreeMap::new(), overrides: BTreeMap::new(), retain_entries: Vec::new(), features: GpuFeatures::empty(), compact: true, rebind_loft_groups: false } }
}
#[derive(Debug)]
pub struct LinkedModule {
    pub module: naga::Module, pub info: naga::valid::ModuleInfo, pub spans: LinkedSpanTable,
    pub reflected: ReflectedWgsl, pub files: Vec<PathBuf>, pub wgsl: String,
}
#[derive(Clone, Debug, serde::Serialize)]
pub struct WgslCheckReport {
    pub path: String, pub ok: bool, pub imports: Vec<String>, pub entry_points: Vec<String>,
    pub required_features: Vec<String>, pub abi_hash: String, pub body_hash: String, pub error: Option<String>,
}

/// Parses all `//@import "rel/path.wgsl" [as alias]` directives in a WGSL source string.
pub fn parse_wgsl_imports(source: &str) -> Vec<WgslImport> {
    source.lines().enumerate().filter_map(|(idx, line)| {
        let after_open = line.trim_start().strip_prefix("//@import")?.trim_start().strip_prefix('"')?;
        let close = after_open.find('"')?;
        let alias = after_open[close + 1..].trim().strip_prefix("as").filter(|s| s.starts_with(char::is_whitespace)).and_then(|s| {
            let id: String = s.trim_start().chars().take_while(|c| c.is_ascii_alphanumeric() || *c == '_').collect();
            (!id.is_empty()).then_some(id)
        });
        Some(WgslImport { path: after_open[..close].to_owned(), alias, line: idx + 1 })
    }).collect()
}

/// Applies pipeline override values directly to `module.overrides` and resolves pending array lengths.
pub fn apply_overrides(module: &mut naga::Module, overrides: &BTreeMap<String, f64>) -> Result<(), String> {
    let mut resolved: BTreeMap<Handle<naga::Override>, NonZeroU32> = BTreeMap::new();
    for (key, &val) in overrides {
        if !val.is_finite() { return Err(format!("override `{key}` value must be finite")); }
        let oh = module.overrides.iter()
            .find_map(|(h, ov)| (ov.id.is_some_and(|id| id.to_string() == *key) || ov.name.as_deref() == Some(key.as_str())).then_some(h))
            .ok_or_else(|| format!("override `{key}` not found in shader module"))?;
        let TI::Scalar(s) = module.types[module.overrides[oh].ty].inner else { return Err(format!("unsupported override type for `{key}`")); };
        let lit = match (s.kind, s.width) {
            (ScalarKind::Float, 4) => { let f = val as f32; if !f.is_finite() { return Err(format!("override `{key}` value {val} overflows f32")); } Literal::F32(f) }
            (ScalarKind::Uint, 4) if (0.0..=f64::from(u32::MAX)).contains(&val) && val.fract() == 0.0 => Literal::U32(val as u32),
            (ScalarKind::Uint, 4) => return Err(format!("override `{key}` value {val} is not a valid u32")),
            (ScalarKind::Sint, 4) if (f64::from(i32::MIN)..=f64::from(i32::MAX)).contains(&val) && val.fract() == 0.0 => Literal::I32(val as i32),
            (ScalarKind::Sint, 4) => return Err(format!("override `{key}` value {val} is not a valid i32")),
            (ScalarKind::Bool, _) => Literal::Bool(val != 0.0),
            (ScalarKind::Sint | ScalarKind::Uint | ScalarKind::Float | ScalarKind::AbstractInt | ScalarKind::AbstractFloat, _) => return Err(format!("unsupported override scalar type for `{key}`")),
        };
        let new_h = module.global_expressions.append(E::Literal(lit), naga::Span::UNDEFINED);
        module.overrides[oh].init = Some(new_h);
        if let Literal::U32(n) = lit { if let Some(nz) = NonZeroU32::new(n) { resolved.insert(oh, nz); } }
        else if let Literal::I32(n) = lit && let Some(nz) = u32::try_from(n).ok().and_then(NonZeroU32::new) { resolved.insert(oh, nz); }
    }
    if !resolved.is_empty() { resolve_pending_arrays(module, &resolved); }
    Ok(())
}

fn resolve_pending_arrays(module: &mut naga::Module, resolved: &BTreeMap<Handle<naga::Override>, NonZeroU32>) {
    if !module.types.iter().any(|(_, t)| matches!(t.inner, TI::Array { size: ArraySize::Pending(oh), .. } | TI::BindingArray { size: ArraySize::Pending(oh), .. } if resolved.contains_key(&oh))) { return; }
    let (old_types, mut remap) = (module.types.take(), BTreeMap::new());
    let map_ty = |h: &mut Handle<naga::Type>, rm: &BTreeMap<Handle<naga::Type>, Handle<naga::Type>>| { if let Some(&n) = rm.get(h) { *h = n; } };
    for (old_h, old_ty) in old_types.iter() {
        let mut nt = old_ty.clone();
        match &mut nt.inner {
            TI::Pointer { base, .. } => map_ty(base, &remap),
            TI::Array { base, size, .. } | TI::BindingArray { base, size } => {
                map_ty(base, &remap);
                if let ArraySize::Pending(oh) = *size && let Some(&nz) = resolved.get(&oh) { *size = ArraySize::Constant(nz); }
            }
            TI::Struct { members, .. } => for m in members { map_ty(&mut m.ty, &remap); },
            TI::Scalar(_) | TI::Vector { .. } | TI::Matrix { .. } | TI::CooperativeMatrix { .. } | TI::Atomic(_)
            | TI::ValuePointer { .. } | TI::Image { .. } | TI::Sampler { .. } | TI::AccelerationStructure { .. } | TI::RayQuery { .. } => {}
        }
        remap.insert(old_h, module.types.insert(nt, old_types.get_span(old_h)));
    }
    if remap.iter().all(|(a, b)| a == b) { return; }
    let map_expr = |e: &mut E| { if let E::ZeroValue(t) | E::Compose { ty: t, .. } | E::AtomicResult { ty: t, .. } | E::WorkGroupUniformLoadResult { ty: t } | E::SubgroupOperationResult { ty: t } = e { map_ty(t, &remap); } };
    let map_fn = |f: &mut naga::Function| {
        for a in &mut f.arguments { map_ty(&mut a.ty, &remap); }
        if let Some(r) = &mut f.result { map_ty(&mut r.ty, &remap); }
        for (_, lv) in f.local_variables.iter_mut() { map_ty(&mut lv.ty, &remap); }
        for (_, e) in f.expressions.iter_mut() { map_expr(e); }
    };
    for opt in [&mut module.special_types.ray_desc, &mut module.special_types.ray_intersection, &mut module.special_types.ray_vertex_return, &mut module.special_types.external_texture_params, &mut module.special_types.external_texture_transfer_function] { if let Some(h) = opt { map_ty(h, &remap); } }
    for t in module.special_types.predeclared_types.values_mut() { map_ty(t, &remap); }
    for (_, c) in module.constants.iter_mut() { map_ty(&mut c.ty, &remap); }
    for (_, ov) in module.overrides.iter_mut() { map_ty(&mut ov.ty, &remap); }
    for (_, gv) in module.global_variables.iter_mut() { map_ty(&mut gv.ty, &remap); }
    for (_, e) in module.global_expressions.iter_mut() { map_expr(e); }
    for (_, f) in module.functions.iter_mut() { map_fn(f); }
    for ep in &mut module.entry_points {
        map_fn(&mut ep.function);
        if let Some(mi) = &mut ep.mesh_info { map_ty(&mut mi.vertex_output_type, &remap); map_ty(&mut mi.primitive_output_type, &remap); }
    }
}

/// Formats a Naga validation failure into a source-mapped `loft_ir::Diag` with call-site notes.
pub fn format_validation_error(err: &naga::WithSpan<naga::valid::ValidationError>, spans: &LinkedSpanTable, sources: &Sources, module_name: &str) -> Diag {
    let (mut primary, mut notes) = (Span::NONE, Vec::new());
    for (idx, (ir_span, label)) in err.spans().enumerate() {
        if let Some((&leaf, ancestors)) = spans.chain(*ir_span).split_first() {
            if primary == Span::NONE {
                primary = leaf;
                if !label.is_empty() && usize::from(leaf.file) < sources.files.len() { notes.push((leaf, label.clone())); }
            } else if idx > 0 { notes.push((leaf, if label.is_empty() { "related shader location".into() } else { label.clone() })); }
            for &c in ancestors { if c != Span::NONE && usize::from(c.file) < sources.files.len() { notes.push((c, "expanded from call site".into())); } }
        }
    }
    let mut msg = format!("shader validation in {module_name}: {}", err.as_inner());
    let mut cur = std::error::Error::source(err.as_inner());
    while let Some(s) = cur { msg.push_str(": "); msg.push_str(&s.to_string()); cur = s.source(); }
    notes.into_iter().fold(Diag::new(Code::E701, primary, msg, "fix the shader expression at this source location"), |d, (s, n)| d.note(s, n))
}

/// Collects source origins for every expression across both helper functions and entry points.
pub fn collect_origins(module: &naga::Module, spans: &LinkedSpanTable, src: &Sources) -> Vec<ExpressionOrigin> {
    let mut out = Vec::new();
    let mut push = |function: usize, func: &naga::Function| {
        for (eh, _) in func.expressions.iter() {
            let Some(o) = spans.origin(func.expressions.get_span(eh)) else { continue };
            if usize::from(o.span.file) >= src.files.len() { continue; }
            let (file, line, col, _, _) = src.locate(o.span);
            out.push(ExpressionOrigin { function, expression: eh.index(), span: (file, line, col) });
        }
    };
    for (id, f) in module.functions.iter() { push(id.index(), f); }
    let base = module.functions.len();
    for (i, ep) in module.entry_points.iter().enumerate() { push(base + i, &ep.function); }
    out
}

#[derive(Clone, Copy)]
enum SpanSource<'a> { Table(&'a LinkedSpanTable), File(u16), Slices(&'a [(usize, usize, u16)]), None }

#[derive(Default)]
struct Remap {
    types: BTreeMap<Handle<naga::Type>, Handle<naga::Type>>, constants: BTreeMap<Handle<naga::Constant>, Handle<naga::Constant>>,
    overrides: BTreeMap<Handle<naga::Override>, Handle<naga::Override>>, globals: BTreeMap<Handle<naga::GlobalVariable>, Handle<naga::GlobalVariable>>,
    global_exprs: BTreeMap<Handle<E>, Handle<E>>, functions: BTreeMap<Handle<naga::Function>, Handle<naga::Function>>,
    diag_filters: BTreeMap<Handle<naga::diagnostic_filter::DiagnosticFilterNode>, Handle<naga::diagnostic_filter::DiagnosticFilterNode>>,
}

#[derive(Default)]
struct ModuleMerger {
    dst: naga::Module, spans: LinkedSpanTable, used_override_ids: BTreeMap<u16, String>,
    group0_globals: BTreeMap<(u32, u32), Handle<naga::GlobalVariable>>,
    used_constants: BTreeSet<String>, used_overrides: BTreeSet<String>, used_globals: BTreeSet<String>,
    used_fns: BTreeSet<String>, used_entries: BTreeSet<(naga::ShaderStage, String)>,
}

impl ModuleMerger {
    fn merge_input(&mut self, prefix: &str, src: &naga::Module, span_source: SpanSource<'_>, call_site: Option<u32>, pinned: &[String], multi: bool) -> Res<()> {
        let mut special: BTreeSet<_> = [src.special_types.ray_desc, src.special_types.ray_intersection, src.special_types.ray_vertex_return, src.special_types.external_texture_params, src.special_types.external_texture_transfer_function].into_iter().flatten().collect();
        special.extend(src.special_types.predeclared_types.values().copied());
        Importer { m: self, prefix, src, span_source, call_site, pinned, multi, special, remap: Remap::default(), span_cache: BTreeMap::new() }.run()
    }
}

struct Importer<'a, 'm> {
    m: &'m mut ModuleMerger, prefix: &'a str, src: &'a naga::Module, span_source: SpanSource<'a>,
    call_site: Option<u32>, pinned: &'a [String], multi: bool, special: BTreeSet<Handle<naga::Type>>,
    remap: Remap, span_cache: BTreeMap<(usize, usize), naga::Span>,
}

impl Importer<'_, '_> {
    fn run(&mut self) -> Res<()> {
        let src = self.src;
        for (fh, node) in src.diagnostic_filters.iter() {
            let parent = node.parent.and_then(|p| self.remap.diag_filters.get(&p).copied());
            let sp = self.remap_span(src.diagnostic_filters.get_span(fh));
            let dh = self.m.dst.diagnostic_filters.append(naga::diagnostic_filter::DiagnosticFilterNode { inner: node.inner.clone(), parent }, sp);
            self.remap.diag_filters.insert(fh, dh);
        }
        if self.m.dst.diagnostic_filter_leaf.is_none() && let Some(leaf) = src.diagnostic_filter_leaf { self.m.dst.diagnostic_filter_leaf = self.remap.diag_filters.get(&leaf).copied(); }
        self.import_special_types()?;
        for (th, _) in src.types.iter() { self.import_type(th)?; }
        for (ch, _) in src.constants.iter() { self.import_constant(ch)?; }
        for (oh, _) in src.overrides.iter() { self.import_override(oh)?; }
        for (eh, _) in src.global_expressions.iter() { self.import_global_expr(eh)?; }
        self.import_globals()?;
        for (fh, func) in src.functions.iter() {
            let (f, sp) = (self.import_function(func, false)?, self.remap_span(src.functions.get_span(fh)));
            let dh = self.m.dst.functions.append(f, sp);
            self.remap.functions.insert(fh, dh);
        }
        self.import_entry_points()
    }

    fn remap_span(&mut self, raw: naga::Span) -> naga::Span {
        let Some(range) = raw.to_range() else { return naga::Span::UNDEFINED; };
        let key = (range.start, range.end);
        if let Some(&c) = self.span_cache.get(&key) { return c; }
        let mapped = match self.span_source {
            SpanSource::Table(tbl) => {
                let (mut parent, mut last) = (self.call_site, naga::Span::UNDEFINED);
                for s in tbl.chain(raw).into_iter().rev().filter(|&s| s != Span::NONE) {
                    last = self.m.spans.intern(s, parent);
                    parent = last.to_range().map(|r| r.start as u32);
                }
                last
            }
            SpanSource::File(file) => self.m.spans.intern(Span { file, lo: u32::try_from(range.start).unwrap_or(u32::MAX), hi: u32::try_from(range.end).unwrap_or(u32::MAX) }, self.call_site),
            SpanSource::Slices(sl) => map_slice_range(sl, range.start, range.end).map_or(naga::Span::UNDEFINED, |s| self.m.spans.intern(s, self.call_site)),
            SpanSource::None => naga::Span::UNDEFINED,
        };
        self.span_cache.insert(key, mapped);
        mapped
    }

    fn import_special_types(&mut self) -> Res<()> {
        let src = self.src;
        macro_rules! special { ($f:ident) => { if let Some(sh) = src.special_types.$f {
            let dh = match self.m.dst.special_types.$f { Some(d) => d, None => { let d = self.import_type(sh)?; self.m.dst.special_types.$f = Some(d); d } };
            self.remap.types.insert(sh, dh);
        }};}
        special!(ray_desc); special!(ray_intersection); special!(ray_vertex_return);
        special!(external_texture_transfer_function); special!(external_texture_params);
        for (k, &sh) in &src.special_types.predeclared_types {
            if let Some(&dh) = self.m.dst.special_types.predeclared_types.get(k) { self.remap.types.insert(sh, dh); }
            else { let dh = self.import_type(sh)?; self.m.dst.special_types.predeclared_types.insert(k.clone(), dh); }
        }
        Ok(())
    }

    fn alloc_name(used: &mut BTreeSet<String>, prefix: &str, multi: bool, raw: &str) -> String {
        let name = if !multi || prefix.is_empty() || !used.contains(raw) { raw.to_owned() } else { format!("{prefix}__{raw}") };
        used.insert(name.clone()); name
    }

    fn import_array_size(&mut self, size: ArraySize) -> Res<ArraySize> {
        Ok(match size { ArraySize::Constant(n) => ArraySize::Constant(n), ArraySize::Pending(ov) => ArraySize::Pending(self.import_override(ov)?), ArraySize::Dynamic => ArraySize::Dynamic })
    }

    fn import_type(&mut self, sh: Handle<naga::Type>) -> Res<Handle<naga::Type>> {
        if let Some(&dh) = self.remap.types.get(&sh) { return Ok(dh); }
        let src = self.src;
        let ty = &src.types[sh];
        let inner = match &ty.inner {
            TI::Pointer { base, space } => TI::Pointer { base: self.import_type(*base)?, space: *space },
            TI::Array { base, size, stride } => TI::Array { base: self.import_type(*base)?, size: self.import_array_size(*size)?, stride: *stride },
            TI::BindingArray { base, size } => TI::BindingArray { base: self.import_type(*base)?, size: self.import_array_size(*size)? },
            TI::Struct { members, span } => TI::Struct {
                members: members.iter().map(|m| Ok(naga::StructMember { name: m.name.clone(), ty: self.import_type(m.ty)?, binding: m.binding.clone(), offset: m.offset })).collect::<Res<_>>()?,
                span: *span,
            },
            TI::Scalar(_) | TI::Vector { .. } | TI::Matrix { .. } | TI::CooperativeMatrix { .. } | TI::Atomic(_)
            | TI::ValuePointer { .. } | TI::Image { .. } | TI::Sampler { .. } | TI::AccelerationStructure { .. } | TI::RayQuery { .. } => ty.inner.clone(),
        };
        let name = if matches!(ty.inner, TI::Struct { .. }) && let Some(n) = ty.name.as_deref() {
            let keep = self.special.contains(&sh) || self.pinned.iter().any(|p| p == n) || self.prefix.is_empty() || !self.multi || n == "FrameUniform" || n.starts_with("Loft") || n.starts_with("loft_");
            Some(if keep { n.to_owned() } else { format!("{}__{n}", self.prefix) })
        } else { ty.name.clone() };
        let sp = self.remap_span(src.types.get_span(sh));
        let dh = self.m.dst.types.insert(naga::Type { name, inner }, sp);
        self.remap.types.insert(sh, dh);
        Ok(dh)
    }

    fn import_constant(&mut self, ch: Handle<naga::Constant>) -> Res<Handle<naga::Constant>> {
        if let Some(&dh) = self.remap.constants.get(&ch) { return Ok(dh); }
        let src = self.src;
        let c = &src.constants[ch];
        let (ty, init, sp) = (self.import_type(c.ty)?, self.import_global_expr(c.init)?, self.remap_span(src.constants.get_span(ch)));
        let name = c.name.as_deref().map(|n| Self::alloc_name(&mut self.m.used_constants, self.prefix, self.multi, n));
        let dh = self.m.dst.constants.append(naga::Constant { name, ty, init }, sp);
        self.remap.constants.insert(ch, dh);
        Ok(dh)
    }

    fn import_override(&mut self, oh: Handle<naga::Override>) -> Res<Handle<naga::Override>> {
        if let Some(&dh) = self.remap.overrides.get(&oh) { return Ok(dh); }
        let src = self.src;
        let ov = &src.overrides[oh];
        if let Some(id) = ov.id {
            if let Some(prev) = self.m.used_override_ids.get(&id) {
                return Err(Diag::new(Code::E520, Span::NONE, format!("duplicate WGSL override @id({id}) across linked modules (already defined by `{prev}`)"), "assign distinct @id(N) numbers to overrides"));
            }
            self.m.used_override_ids.insert(id, self.prefix.to_owned());
        }
        let (ty, init, sp) = (self.import_type(ov.ty)?, ov.init.map(|e| self.import_global_expr(e)).transpose()?, self.remap_span(src.overrides.get_span(oh)));
        let name = ov.name.as_deref().map(|n| Self::alloc_name(&mut self.m.used_overrides, self.prefix, self.multi, n));
        let dh = self.m.dst.overrides.append(naga::Override { name, id: ov.id, ty, init }, sp);
        self.remap.overrides.insert(oh, dh);
        Ok(dh)
    }

    fn import_global_expr(&mut self, eh: Handle<E>) -> Res<Handle<E>> {
        if let Some(&dh) = self.remap.global_exprs.get(&eh) { return Ok(dh); }
        let src = self.src;
        let (mapped, sp) = (self.remap_expr(&src.global_expressions[eh], true)?, self.remap_span(src.global_expressions.get_span(eh)));
        let dh = self.m.dst.global_expressions.append(mapped, sp);
        self.remap.global_exprs.insert(eh, dh);
        Ok(dh)
    }

    fn import_globals(&mut self) -> Res<()> {
        let src = self.src;
        for (gh, gv) in src.global_variables.iter() {
            let (ty, init, sp) = (self.import_type(gv.ty)?, gv.init.map(|e| self.import_global_expr(e)).transpose()?, self.remap_span(src.global_variables.get_span(gh)));
            if let Some(rb) = &gv.binding && rb.group == 0 && let Some(&ex) = self.m.group0_globals.get(&(0, rb.binding)) {
                if self.m.dst.global_variables[ex].space != gv.space {
                    return Err(Diag::new(Code::E520, Span::NONE, format!("conflicting address space for @group(0) @binding({}) across linked modules", rb.binding), "match the @group(0) binding declaration across modules"));
                }
                self.remap.globals.insert(gh, ex); continue;
            }
            let name = gv.name.as_deref().map(|n| {
                if matches!(gv.space, naga::AddressSpace::Private | naga::AddressSpace::WorkGroup) && self.multi && !self.prefix.is_empty() {
                    let mangled = format!("{}__{n}", self.prefix); self.m.used_globals.insert(mangled.clone()); mangled
                } else { Self::alloc_name(&mut self.m.used_globals, self.prefix, self.multi, n) }
            });
            let dh = self.m.dst.global_variables.append(naga::GlobalVariable { name, space: gv.space, binding: gv.binding, ty, init, memory_decorations: gv.memory_decorations }, sp);
            if let Some(rb) = &gv.binding && rb.group == 0 { self.m.group0_globals.insert((0, rb.binding), dh); }
            self.remap.globals.insert(gh, dh);
        }
        Ok(())
    }

    fn import_function(&mut self, func: &naga::Function, is_entry: bool) -> Res<naga::Function> {
        let name = if is_entry { func.name.clone() } else { func.name.as_deref().map(|n| Self::alloc_name(&mut self.m.used_fns, self.prefix, self.multi, n)) };
        let arguments = func.arguments.iter().map(|a| Ok(naga::FunctionArgument { name: a.name.clone(), ty: self.import_type(a.ty)?, binding: a.binding.clone() })).collect::<Res<_>>()?;
        let result = func.result.as_ref().map(|r| Ok(naga::FunctionResult { ty: self.import_type(r.ty)?, binding: r.binding.clone() })).transpose()?;
        let (mut local_variables, mut expressions) = (naga::Arena::new(), naga::Arena::new());
        for (lh, lv) in func.local_variables.iter() { local_variables.append(naga::LocalVariable { name: lv.name.clone(), ty: self.import_type(lv.ty)?, init: lv.init }, self.remap_span(func.local_variables.get_span(lh))); }
        for (eh, e) in func.expressions.iter() { let m = self.remap_expr(e, false)?; expressions.append(m, self.remap_span(func.expressions.get_span(eh))); }
        Ok(naga::Function { name, arguments, result, local_variables, expressions, named_expressions: func.named_expressions.clone(), body: self.remap_block(&func.body)?, diagnostic_filter_leaf: func.diagnostic_filter_leaf.and_then(|h| self.remap.diag_filters.get(&h).copied()) })
    }

    fn import_entry_points(&mut self) -> Res<()> {
        let src = self.src;
        for ep in &src.entry_points {
            if !self.m.used_entries.insert((ep.stage, ep.name.clone())) {
                return Err(Diag::new(Code::E520, Span::NONE, format!("duplicate shader entry point `{}` for stage {:?}", ep.name, ep.stage), "filter entry points with `retain_entries` or rename colliding entry points"));
            }
            let workgroup_size_overrides = match ep.workgroup_size_overrides {
                Some([a, b, c]) => Some([a.map(|h| self.import_global_expr(h)).transpose()?, b.map(|h| self.import_global_expr(h)).transpose()?, c.map(|h| self.import_global_expr(h)).transpose()?]),
                None => None,
            };
            let function = self.import_function(&ep.function, true)?;
            let mesh_info = ep.mesh_info.as_ref().map(|mi| Ok(naga::MeshStageInfo {
                topology: mi.topology, max_vertices: mi.max_vertices, max_primitives: mi.max_primitives,
                max_vertices_override: mi.max_vertices_override.map(|h| self.import_global_expr(h)).transpose()?,
                max_primitives_override: mi.max_primitives_override.map(|h| self.import_global_expr(h)).transpose()?,
                vertex_output_type: self.import_type(mi.vertex_output_type)?, primitive_output_type: self.import_type(mi.primitive_output_type)?,
                output_variable: self.remap_global(mi.output_variable)?,
            })).transpose()?;
            let task_payload = ep.task_payload.map(|g| self.remap_global(g)).transpose()?;
            let incoming_ray_payload = ep.incoming_ray_payload.map(|g| self.remap_global(g)).transpose()?;
            self.m.dst.entry_points.push(naga::EntryPoint { name: ep.name.clone(), stage: ep.stage, early_depth_test: ep.early_depth_test, workgroup_size: ep.workgroup_size, workgroup_size_overrides, function, mesh_info, task_payload, incoming_ray_payload });
        }
        Ok(())
    }

    fn remap_global(&self, gh: Handle<naga::GlobalVariable>) -> Res<Handle<naga::GlobalVariable>> { self.remap.globals.get(&gh).copied().ok_or_else(|| Diag::new(Code::E701, Span::NONE, "dangling global handle during Naga linking", "validate source modules before linking")) }
    fn remap_fn(&self, fh: Handle<naga::Function>) -> Res<Handle<naga::Function>> { self.remap.functions.get(&fh).copied().ok_or_else(|| Diag::new(Code::E701, Span::NONE, "dangling function handle during Naga linking", "ensure callees precede callers")) }
    fn sub(&mut self, eh: Handle<E>, g: bool) -> Res<Handle<E>> { if g { self.import_global_expr(eh) } else { Ok(eh) } }
    fn opt(&mut self, eh: Option<Handle<E>>, g: bool) -> Res<Option<Handle<E>>> { eh.map(|h| self.sub(h, g)).transpose() }

    fn remap_expr(&mut self, expr: &E, g: bool) -> Res<E> {
        Ok(match expr {
            E::Literal(_) | E::FunctionArgument(_) | E::LocalVariable(_) | E::RayQueryProceedResult | E::SubgroupBallotResult => expr.clone(),
            E::Constant(c) => E::Constant(self.import_constant(*c)?),
            E::Override(ov) => E::Override(self.import_override(*ov)?),
            E::ZeroValue(ty) => E::ZeroValue(self.import_type(*ty)?),
            E::Compose { ty, components } => E::Compose { ty: self.import_type(*ty)?, components: components.iter().map(|&c| self.sub(c, g)).collect::<Res<_>>()? },
            E::Access { base, index } => E::Access { base: self.sub(*base, g)?, index: self.sub(*index, g)? },
            E::AccessIndex { base, index } => E::AccessIndex { base: self.sub(*base, g)?, index: *index },
            E::Splat { size, value } => E::Splat { size: *size, value: self.sub(*value, g)? },
            E::Swizzle { size, vector, pattern } => E::Swizzle { size: *size, vector: self.sub(*vector, g)?, pattern: *pattern },
            E::GlobalVariable(gv) => E::GlobalVariable(self.remap_global(*gv)?),
            E::Load { pointer } => E::Load { pointer: self.sub(*pointer, g)? },
            E::ImageSample { image, sampler, gather, coordinate, array_index, offset, level, depth_ref, clamp_to_edge } => E::ImageSample {
                image: self.sub(*image, g)?, sampler: self.sub(*sampler, g)?, gather: *gather, coordinate: self.sub(*coordinate, g)?,
                array_index: self.opt(*array_index, g)?, offset: self.opt(*offset, g)?, depth_ref: self.opt(*depth_ref, g)?, clamp_to_edge: *clamp_to_edge,
                level: match *level {
                    naga::SampleLevel::Auto => naga::SampleLevel::Auto, naga::SampleLevel::Zero => naga::SampleLevel::Zero,
                    naga::SampleLevel::Exact(e) => naga::SampleLevel::Exact(self.sub(e, g)?),
                    naga::SampleLevel::Bias(e) => naga::SampleLevel::Bias(self.sub(e, g)?),
                    naga::SampleLevel::Gradient { x, y } => naga::SampleLevel::Gradient { x: self.sub(x, g)?, y: self.sub(y, g)? },
                },
            },
            E::ImageLoad { image, coordinate, array_index, sample, level } => E::ImageLoad { image: self.sub(*image, g)?, coordinate: self.sub(*coordinate, g)?, array_index: self.opt(*array_index, g)?, sample: self.opt(*sample, g)?, level: self.opt(*level, g)? },
            E::ImageQuery { image, query } => E::ImageQuery {
                image: self.sub(*image, g)?,
                query: match *query { naga::ImageQuery::Size { level } => naga::ImageQuery::Size { level: self.opt(level, g)? }, naga::ImageQuery::NumLevels => naga::ImageQuery::NumLevels, naga::ImageQuery::NumLayers => naga::ImageQuery::NumLayers, naga::ImageQuery::NumSamples => naga::ImageQuery::NumSamples },
            },
            E::Unary { op, expr } => E::Unary { op: *op, expr: self.sub(*expr, g)? },
            E::Binary { op, left, right } => E::Binary { op: *op, left: self.sub(*left, g)?, right: self.sub(*right, g)? },
            E::Select { condition, accept, reject } => E::Select { condition: self.sub(*condition, g)?, accept: self.sub(*accept, g)?, reject: self.sub(*reject, g)? },
            E::Derivative { axis, ctrl, expr } => E::Derivative { axis: *axis, ctrl: *ctrl, expr: self.sub(*expr, g)? },
            E::Relational { fun, argument } => E::Relational { fun: *fun, argument: self.sub(*argument, g)? },
            E::Math { fun, arg, arg1, arg2, arg3 } => E::Math { fun: *fun, arg: self.sub(*arg, g)?, arg1: self.opt(*arg1, g)?, arg2: self.opt(*arg2, g)?, arg3: self.opt(*arg3, g)? },
            E::As { expr, kind, convert } => E::As { expr: self.sub(*expr, g)?, kind: *kind, convert: *convert },
            E::CallResult(f) => E::CallResult(self.remap_fn(*f)?),
            E::AtomicResult { ty, comparison } => E::AtomicResult { ty: self.import_type(*ty)?, comparison: *comparison },
            E::WorkGroupUniformLoadResult { ty } => E::WorkGroupUniformLoadResult { ty: self.import_type(*ty)? },
            E::ArrayLength(e) => E::ArrayLength(self.sub(*e, g)?),
            E::RayQueryVertexPositions { query, committed } => E::RayQueryVertexPositions { query: self.sub(*query, g)?, committed: *committed },
            E::RayQueryGetIntersection { query, committed } => E::RayQueryGetIntersection { query: self.sub(*query, g)?, committed: *committed },
            E::SubgroupOperationResult { ty } => E::SubgroupOperationResult { ty: self.import_type(*ty)? },
            E::CooperativeLoad { columns, rows, role, data } => E::CooperativeLoad { columns: *columns, rows: *rows, role: *role, data: naga::CooperativeData { pointer: self.sub(data.pointer, g)?, stride: self.sub(data.stride, g)?, row_major: data.row_major } },
            E::CooperativeMultiplyAdd { a, b, c } => E::CooperativeMultiplyAdd { a: self.sub(*a, g)?, b: self.sub(*b, g)?, c: self.sub(*c, g)? },
        })
    }

    fn remap_block(&mut self, block: &naga::Block) -> Res<naga::Block> {
        let mut out = naga::Block::with_capacity(block.len());
        for (stmt, sp) in block.span_iter() {
            let mapped = match stmt {
                S::Block(b) => S::Block(self.remap_block(b)?),
                S::If { condition, accept, reject } => S::If { condition: *condition, accept: self.remap_block(accept)?, reject: self.remap_block(reject)? },
                S::Switch { selector, cases } => S::Switch { selector: *selector, cases: cases.iter().map(|c| Ok(naga::SwitchCase { value: c.value, body: self.remap_block(&c.body)?, fall_through: c.fall_through })).collect::<Res<_>>()? },
                S::Loop { body, continuing, break_if } => S::Loop { body: self.remap_block(body)?, continuing: self.remap_block(continuing)?, break_if: *break_if },
                S::Call { function, arguments, result } => S::Call { function: self.remap_fn(*function)?, arguments: arguments.clone(), result: *result },
                S::Emit(_) | S::Break | S::Continue | S::Return { .. } | S::Kill | S::ControlBarrier(_) | S::MemoryBarrier(_)
                | S::Store { .. } | S::ImageStore { .. } | S::Atomic { .. } | S::ImageAtomic { .. } | S::WorkGroupUniformLoad { .. }
                | S::RayQuery { .. } | S::RayPipelineFunction(_) | S::SubgroupBallot { .. } | S::SubgroupGather { .. }
                | S::SubgroupCollectiveOperation { .. } | S::CooperativeStore { .. } => stmt.clone(),
            };
            out.push(mapped, self.remap_span(*sp));
        }
        Ok(out)
    }
}

/// Links one or more Naga modules into a validated, optionally compacted and rebound `LinkedModule`.
pub fn link_modules(inputs: &[LinkInput<'_>], sources: &Sources, opts: &LinkOptions) -> Res<LinkedModule> {
    let (mut merger, multi) = (ModuleMerger::default(), inputs.len() > 1);
    for inp in inputs {
        let span_src = if let Some(t) = inp.span_table { SpanSource::Table(t) } else if let Some(f) = inp.file_id { SpanSource::File(f) } else { SpanSource::None };
        merger.merge_input(inp.prefix, inp.module, span_src, inp.call_site, &inp.pinned_structs, multi)?;
    }
    finalize_linked(merger.dst, merger.spans, Vec::new(), sources, opts)
}

fn finalize_linked(mut dst: naga::Module, spans: LinkedSpanTable, files: Vec<PathBuf>, sources: &Sources, opts: &LinkOptions) -> Res<LinkedModule> {
    if !opts.retain_entries.is_empty() {
        for wanted in &opts.retain_entries {
            if !dst.entry_points.iter().any(|ep| &ep.name == wanted) {
                let known: Vec<&str> = dst.entry_points.iter().map(|ep| ep.name.as_str()).collect();
                return Err(Diag::new(Code::E520, Span::NONE,
                    format!("WGSL module has no entry point `{wanted}` (available: {})", known.join(", ")),
                    "name an entry point declared in the imported WGSL file"));
            }
        }
        dst.entry_points.retain(|ep| opts.retain_entries.iter().any(|n| n == &ep.name));
    }
    if !opts.overrides.is_empty() { apply_overrides(&mut dst, &opts.overrides).map_err(|m| Diag::new(Code::E520, Span::NONE, m, "check pipeline override names and values"))?; }
    if opts.rebind_loft_groups { rebind_loft_groups(&mut dst)?; }
    let caps = naga_capabilities(opts.features | infer_required_features(&dst));
    let mut info = validate_with_caps(&dst, caps).map_err(|e| format_validation_error(&e, &spans, sources, "linked"))?;
    if opts.compact {
        let keep = if dst.entry_points.is_empty() { naga::compact::KeepUnused::Yes } else { naga::compact::KeepUnused::No };
        naga::compact::compact(&mut dst, keep);
        info = validate_with_caps(&dst, caps).map_err(|e| format_validation_error(&e, &spans, sources, "linked"))?;
    }
    let reflected = reflect_module(&dst, &info);
    let wgsl = to_wgsl(&dst, &info).map_err(|e| Diag::new(Code::E701, Span::NONE, format!("WGSL emit error: {e}"), "check linked shader IR"))?;
    Ok(LinkedModule { module: dst, info, spans, reflected, files, wgsl })
}

fn rebind_loft_groups(module: &mut naga::Module) -> Res<()> {
    let (mut has_uniform, mut plan) = (false, Vec::new());
    for (gh, gv) in module.global_variables.iter() {
        let Some(rb) = &gv.binding else { continue };
        if rb.group == 0 { continue; }
        if gv.space == naga::AddressSpace::Uniform { has_uniform = true; plan.push((gh, true, Some(BindAccess::ReadStorage))); }
        else { plan.push((gh, false, classify_global_access(module, gv).map_err(|m| Diag::new(Code::E520, Span::NONE, m, "use supported Loft resource binding types"))?)); }
    }
    if has_uniform && module.functions.iter().any(|(_, f)| f.arguments.iter().any(|a|
        matches!(module.types[a.ty].inner, TI::Pointer { space: naga::AddressSpace::Uniform, .. } | TI::ValuePointer { space: naga::AddressSpace::Uniform, .. })))
    { return Err(Diag::new(Code::E520, Span::NONE, "non-group-0 var<uniform> cannot be promoted while ptr<uniform, T> helpers exist", "pass values instead of ptr<uniform, T> or bind in @group(0)")); }
    let mut next_slot = [0u32; 4];
    for (gh, promote, acc) in plan {
        let gv = module.global_variables.get_mut(gh);
        if promote { gv.space = naga::AddressSpace::Storage { access: naga::StorageAccess::LOAD }; }
        if let Some(a) = acc { let g = a.group(); let slot = next_slot[usize::from(g)]; next_slot[usize::from(g)] += 1; gv.binding = Some(naga::ResourceBinding { group: u32::from(g), binding: slot }); }
    }
    Ok(())
}

struct LoadedWgsl { path: PathBuf, file_id: u16, source: String, imports: Vec<WgslImport> }

/// Loads a WGSL file and its transitive `//@import` graph with diamond deduplication.
pub fn link_wgsl_file(entry_path: &Path, sources: &mut Sources, opts: &LinkOptions) -> Res<LinkedModule> {
    link_wgsl_with_reader(entry_path, sources, opts, &|p| std::fs::read_to_string(p))
}

/// Links a WGSL file using `Graph::read_asset` (supports both disk files and in-memory test providers).
pub fn link_wgsl_from_graph(entry_path: &Path, src: &crate::source::Graph, opts: &LinkOptions) -> Res<LinkedModule> {
    let mut sources = Sources::default();
    link_wgsl_with_reader(entry_path, &mut sources, opts, &|p| src.read_asset(p))
}

fn link_wgsl_with_reader(entry_path: &Path, sources: &mut Sources, opts: &LinkOptions, read: &dyn Fn(&Path) -> std::io::Result<String>) -> Res<LinkedModule> {
    let entry_canon = resolve_with_reader(entry_path, read).map_err(|e| Diag::new(Code::E011, Span::NONE, format!("cannot read WGSL file `{}`: {e}", entry_path.display()), "check that the WGSL file path exists"))?;
    let (mut visiting, mut visited, mut order) = (BTreeSet::new(), BTreeSet::new(), Vec::new());
    visit_wgsl_dfs_with_reader(&entry_canon, Span::NONE, sources, &opts.substitutions, read, &mut visiting, &mut visited, &mut order)?;
    let files: Vec<PathBuf> = order.iter().map(|u| u.path.clone()).collect();
    let mut merger = ModuleMerger::default();
    if order.len() == 1 && order[0].imports.is_empty() {
        let u = &order[0];
        let parsed = parse_wgsl(&u.source, naga_capabilities(opts.features | detect_wgsl_features(&u.source))).map_err(|e| format_parse_error(&e, &u.path, SpanSource::File(u.file_id)))?;
        merger.merge_input("", &parsed, SpanSource::File(u.file_id), None, &[], false)?;
    } else {
        let (mut enables, mut seen_enables, mut detected, mut bodies) = (Vec::new(), BTreeSet::new(), GpuFeatures::empty(), Vec::with_capacity(order.len()));
        for u in &order {
            detected |= detect_wgsl_features(&u.source);
            let aliases: BTreeSet<String> = u.imports.iter().filter_map(|i| i.alias.clone()).collect();
            bodies.push(preprocess_unit(&u.source, &aliases, &mut seen_enables, &mut enables));
        }
        let mut assembled: String = enables.iter().map(|e| format!("enable {e};\n")).collect();
        let mut slices = Vec::with_capacity(order.len());
        for (u, body) in order.iter().zip(&bodies) {
            let start = assembled.len(); assembled.push_str(body); slices.push((start, assembled.len(), u.file_id)); assembled.push('\n');
        }
        let parsed = parse_wgsl(&assembled, naga_capabilities(opts.features | detected)).map_err(|e| format_parse_error(&e, &entry_canon, SpanSource::Slices(&slices)))?;
        merger.merge_input("", &parsed, SpanSource::Slices(&slices), None, &[], false)?;
    }
    finalize_linked(merger.dst, merger.spans, files, sources, opts)
}

fn canonical_clean(path: &Path) -> std::io::Result<PathBuf> {
    let p = std::fs::canonicalize(path)?;
    #[cfg(windows)]
    if let Some(s) = p.to_string_lossy().strip_prefix(r"\\?\") { return Ok(PathBuf::from(s)); }
    Ok(p)
}

fn normalize_virtual(path: &Path) -> PathBuf {
    let mut out = PathBuf::new();
    for comp in path.components() {
        match comp {
            std::path::Component::CurDir => {}
            std::path::Component::ParentDir => { out.pop(); }
            std::path::Component::Prefix(p) => out.push(p.as_os_str()),
            std::path::Component::RootDir => out.push(comp.as_os_str()),
            std::path::Component::Normal(s) => out.push(s),
        }
    }
    out
}

fn resolve_with_reader(path: &Path, read: &dyn Fn(&Path) -> std::io::Result<String>) -> std::io::Result<PathBuf> {
    match canonical_clean(path) {
        Ok(c) => Ok(c),
        Err(e) => {
            let norm = normalize_virtual(path);
            if read(&norm).is_ok() { Ok(norm) } else if read(path).is_ok() { Ok(path.to_path_buf()) } else { Err(e) }
        }
    }
}

fn line_span(source: &str, file: u16, line_1based: usize) -> Span {
    let mut off = 0usize;
    for (idx, line) in source.split_inclusive('\n').enumerate() {
        if idx + 1 == line_1based { let len = line.trim_end_matches(['\r', '\n']).len(); return Span { file, lo: u32::try_from(off).unwrap_or(u32::MAX), hi: u32::try_from(off + len).unwrap_or(u32::MAX) }; }
        off += line.len();
    }
    Span::NONE
}

#[allow(clippy::too_many_arguments)]
fn visit_wgsl_dfs_with_reader(canon: &Path, site: Span, sources: &mut Sources, subs: &BTreeMap<String, PathBuf>, read: &dyn Fn(&Path) -> std::io::Result<String>, visiting: &mut BTreeSet<PathBuf>, visited: &mut BTreeSet<PathBuf>, order: &mut Vec<LoadedWgsl>) -> Res<()> {
    if visited.contains(canon) { return Ok(()); }
    if !visiting.insert(canon.to_path_buf()) { return Err(Diag::new(Code::E011, site, format!("cyclic WGSL //@import involving `{}`", canon.display()), "break the circular //@import dependency")); }
    let source = read(canon).map_err(|e| Diag::new(Code::E011, site, format!("cannot read WGSL file `{}`: {e}", canon.display()), "check the //@import path"))?;
    let (file_id, imports, dir) = (sources.add(canon.display().to_string(), source.clone()), parse_wgsl_imports(&source), canon.parent().unwrap_or_else(|| Path::new(".")));
    for imp in &imports {
        let target = if let Some(alias) = &imp.alias && let Some(sub) = subs.get(alias) {
            if sub.is_relative() {
                let joined = dir.join(sub);
                if read(&joined).is_ok() || read(&normalize_virtual(&joined)).is_ok() || joined.exists() { joined } else { sub.clone() }
            } else { sub.clone() }
        } else { dir.join(&imp.path) };
        let imp_site = line_span(&source, file_id, imp.line);
        let child = resolve_with_reader(&target, read).map_err(|e| Diag::new(Code::E011, imp_site, format!("cannot resolve WGSL import `{}`: {e}", target.display()), "check the relative path in //@import"))?;
        visit_wgsl_dfs_with_reader(&child, imp_site, sources, subs, read, visiting, visited, order)?;
    }
    visiting.remove(canon); visited.insert(canon.to_path_buf());
    order.push(LoadedWgsl { path: canon.to_path_buf(), file_id, source, imports });
    Ok(())
}

fn map_slice_range(slices: &[(usize, usize, u16)], start: usize, end: usize) -> Option<Span> {
    let &(s, e, file) = slices.iter().find(|&&(s, e, _)| start >= s && start < e)?;
    Some(Span { file, lo: u32::try_from(start - s).unwrap_or(u32::MAX), hi: u32::try_from(end.min(e).max(start) - s).unwrap_or(u32::MAX) })
}

fn format_parse_error(err: &naga::front::wgsl::ParseError, entry_path: &Path, span_src: SpanSource<'_>) -> Diag {
    let (mut primary, mut notes) = (Span::NONE, Vec::new());
    for (sp, label) in err.labels() {
        let mapped = sp.to_range().and_then(|r| match span_src {
            SpanSource::File(file) => Some(Span { file, lo: u32::try_from(r.start).unwrap_or(u32::MAX), hi: u32::try_from(r.end).unwrap_or(u32::MAX) }),
            SpanSource::Slices(sl) => map_slice_range(sl, r.start, r.end),
            SpanSource::Table(_) | SpanSource::None => None,
        });
        if let Some(m) = mapped { if primary == Span::NONE { primary = m; } if !label.is_empty() { notes.push((m, label.to_owned())); } }
    }
    notes.into_iter().fold(Diag::new(Code::E701, primary, format!("WGSL parse error in `{}`: {}", entry_path.display(), err.message()), "fix the WGSL syntax or type error at this location"), |d, (s, n)| d.note(s, n))
}

fn is_ident(b: u8) -> bool { b.is_ascii_alphanumeric() || b == b'_' }
fn blank_keep_newlines(buf: &mut [u8], start: usize, end: usize) { for b in &mut buf[start..end] { if *b != b'\n' && *b != b'\r' { *b = b' '; } } }

fn detect_wgsl_features(source: &str) -> GpuFeatures {
    let mut f = GpuFeatures::empty();
    if source.contains("ray_query") || source.contains("acceleration_structure") { f |= GpuFeatures::RAY_QUERY; }
    if source.contains("atomic<f32>") { f |= GpuFeatures::FLOAT32_ATOMICS; }
    if source.contains("subgroupAdd") || source.contains("subgroupBallot") || source.contains("subgroupBroadcast")
        || source.contains("subgroupElect") || source.contains("subgroup_invocation_id")
    {
        f |= GpuFeatures::SUBGROUPS;
    }
    let (b, mut i, mut depth) = (source.as_bytes(), 0usize, 0usize);
    while i < b.len() {
        if skip_comment(b, &mut i, &mut depth) { continue; }
        if b[i..].starts_with(b"enable") && (i == 0 || !is_ident(b[i - 1])) && b.get(i + 6).is_some_and(u8::is_ascii_whitespace) && let Some(semi) = source[i..].find(';') {
            for ext in source[i + 6..i + semi].split(',').map(str::trim) {
                match ext {
                    "f16" => f |= GpuFeatures::F16, "subgroups" => f |= GpuFeatures::SUBGROUPS,
                    "wgpu_ray_query" | "wgpu_ray_query_vertex_return" => f |= GpuFeatures::RAY_QUERY,
                    "wgpu_cooperative_matrix" => f |= GpuFeatures::COOP_MATRIX, "wgpu_binding_array" => f |= GpuFeatures::BINDLESS_TEXTURES, _ => {}
                }
            }
            i += semi + 1; continue;
        }
        i += 1;
    }
    f
}

/// Strips `//@import`, hoists `enable ...;`, and strips `alias::` with equal-byte space padding.
fn preprocess_unit(source: &str, aliases: &BTreeSet<String>, seen_enables: &mut BTreeSet<String>, enable_order: &mut Vec<String>) -> String {
    let mut out = source.as_bytes().to_vec();
    let (len, mut i, mut depth, mut line_start) = (out.len(), 0usize, 0usize, true);
    while i < len {
        if depth > 0 { skip_comment(&out, &mut i, &mut depth); line_start = false; continue; }
        if line_start {
            let mut j = i; while j < len && matches!(out[j], b' ' | b'\t') { j += 1; }
            if out[j..].starts_with(b"//@import") {
                let mut end = j; while end < len && !matches!(out[end], b'\n' | b'\r') { end += 1; }
                blank_keep_newlines(&mut out, j, end); i = end; line_start = false; continue;
            }
        }
        if out[i] == b'\n' { line_start = true; i += 1; continue; }
        if !matches!(out[i], b' ' | b'\t' | b'\r') { line_start = false; }
        if skip_comment(&out, &mut i, &mut depth) { continue; }
        if out[i] == b'"' {
            i += 1;
            while i < len { if out[i] == b'\\' && i + 1 < len { i += 2; } else if out[i] == b'"' { i += 1; break; } else { i += 1; } }
            continue;
        }
        if out[i..].starts_with(b"enable") && (i == 0 || !is_ident(out[i - 1])) && out.get(i + 6).is_some_and(u8::is_ascii_whitespace) && let Some(semi) = source[i..].find(';') {
            for ext in source[i + 6..i + semi].split(',').map(str::trim).filter(|e| !e.is_empty()) { if seen_enables.insert(ext.to_owned()) { enable_order.push(ext.to_owned()); } }
            blank_keep_newlines(&mut out, i, i + semi + 1); i += semi + 1; continue;
        }
        if !aliases.is_empty() && is_ident(out[i]) && (i == 0 || !is_ident(out[i - 1])) {
            let mut end = i; while end < len && is_ident(out[end]) { end += 1; }
            if out[end..].starts_with(b"::") && out.get(end + 2).is_some_and(|&b| is_ident(b)) && std::str::from_utf8(&out[i..end]).is_ok_and(|id| aliases.contains(id)) {
                blank_keep_newlines(&mut out, i, end + 2); i = end + 2; continue;
            }
            i = end; continue;
        }
        i += 1;
    }
    String::from_utf8(out).expect("equal-byte ASCII blanking preserves valid UTF-8")
}

fn map_reflected_ty(t: &crate::naga_reflect::ReflectedType) -> loft_ir::wgsl_abi::WgslScalarTy {
    use crate::naga_reflect::ReflectedType as R;
    use loft_ir::wgsl_abi::WgslScalarTy as W;
    match t {
        R::Bool => W::Bool, R::F32 => W::F32, R::U32 => W::U32, R::I32 => W::I32,
        R::Vec2F => W::Vec2F, R::Vec3F => W::Vec3F, R::Vec4F => W::Vec4F,
        R::Array { elem, len } => W::Array(Box::new(map_reflected_ty(elem)), *len),
        R::Struct(n) => W::Struct(n.clone()),
    }
}

pub fn to_wgsl_module_abi(r: &ReflectedWgsl) -> loft_ir::wgsl_abi::WgslModuleAbi {
    use crate::naga_reflect::{AdClass, WgslPurity as RP};
    use loft_ir::wgsl_abi::{WgslAdClass, WgslFnSig, WgslFnSummaryProfile, WgslModuleAbi, WgslPurity};
    WgslModuleAbi {
        functions: r.functions.iter().map(|f| WgslFnSig {
            name: f.name.clone(),
            params: f.params.iter().map(|(n, t)| (n.clone(), map_reflected_ty(t))).collect(),
            ret: f.ret.as_ref().map(map_reflected_ty),
            profile: WgslFnSummaryProfile {
                purity: match f.profile.purity { RP::Pure => WgslPurity::Pure, RP::ReadsBindings => WgslPurity::ReadsBindings, RP::SideEffecting => WgslPurity::SideEffecting },
                det: f.profile.det,
                ad: match f.profile.ad { AdClass::SmoothC1 => WgslAdClass::SmoothC1, AdClass::PiecewiseC0 => WgslAdClass::PiecewiseC0, AdClass::NonDiff => WgslAdClass::NonDiff },
                reads_frame_clock: f.profile.reads_frame_clock,
                features: f.profile.features,
            },
        }).collect(),
        skipped_functions: r.skipped_functions.iter().map(|s| (s.name.clone(), s.reason.clone())).collect(),
        entry_points: r.entry_points.iter().map(|e| e.name.clone()).collect(),
        overrides: r.overrides.iter().map(|o| o.name.clone()).collect(),
    }
}

pub(crate) fn eval_override_f64(p: &crate::Prog<'_>, types: &mut Vec<loft_parse::ast::Ty>, cli_overrides: &[(String, f64)], expr: &loft_parse::ast::Expr) -> Res<f64> {
    use loft_eval::eval::RowVal;
    let v = match loft_eval::stage0(p, types, expr, cli_overrides)? {
        RowVal::F(x) => f64::from(x), RowVal::U(x) => f64::from(x), RowVal::I(x) => f64::from(x), RowVal::B(b) => if b { 1.0 } else { 0.0 },
        RowVal::V(_) | RowVal::X(_) => return Err(Diag::new(Code::E602, expr.span, "WGSL override must be a scalar value", "use a finite f, u, i or bool expression")),
    };
    if !v.is_finite() { return Err(Diag::new(Code::E602, expr.span, "WGSL override value must be finite", "use a finite scalar")); }
    Ok(v)
}

/// Validates a standalone or `//@import`-composed WGSL file and returns a structured report.
pub fn check_wgsl_file(path: &Path, features: GpuFeatures, forbid_holes: bool) -> WgslCheckReport {
    let path_str = path.display().to_string();
    let fail = |imports: Vec<String>, error: String| WgslCheckReport {
        path: path_str.clone(), ok: false, imports, entry_points: Vec::new(), required_features: Vec::new(),
        abi_hash: String::new(), body_hash: String::new(), error: Some(error),
    };
    let raw = match std::fs::read_to_string(path) { Ok(s) => s, Err(e) => return fail(Vec::new(), format!("cannot read `{}`: {e}", path.display())) };
    let imports: Vec<String> = parse_wgsl_imports(&raw).into_iter().map(|i| i.path).collect();
    if forbid_holes && let Err(d) = crate::legacy_holes::check_forbid_holes(&raw, &path_str, Span::NONE) { return fail(imports, d.msg); }
    let (mut sources, opts) = (Sources::default(), LinkOptions { features, compact: false, rebind_loft_groups: false, ..Default::default() });
    match link_wgsl_file(path, &mut sources, &opts) {
        Ok(linked) => WgslCheckReport {
            path: path_str.clone(), ok: true, imports,
            entry_points: linked.reflected.entry_points.iter().map(|ep| ep.name.clone()).collect(),
            required_features: feature_names(linked.reflected.required_features),
            abi_hash: blake3::Hash::from(linked.reflected.abi_hash).to_hex().to_string(),
            body_hash: blake3::Hash::from(linked.reflected.body_hash).to_hex().to_string(),
            error: None,
        },
        Err(diag) => fail(imports, diag.render(&sources)),
    }
}
