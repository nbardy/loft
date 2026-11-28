//! Frame passes a schedule writes: a WGSL template whose holes the schedule fills, bound to the frame's stores by name.
use crate::{
    AuthoredCompute, Prog, authored_compute::compute_extent, emit,
    program::{AuthoredPass, AuthoredRun, DrawTargets, Extent, FrameView, ShaderModule, ViewStore, abi},
    source::Graph,
};
use emit::{Aov, shade_tiles::Visibility};
use loft_check::check::Target;
use loft_ir::{Code, Diag, ImageFormat, Res, execution::{BlendMode, CullMode}};
use loft_parse::ast::*;
use std::{collections::BTreeMap, path::{Path, PathBuf}};

/// Logical resources supplied by existing frame recipes.
pub(crate) fn stock_store(name: &str) -> bool {
    matches!(name, "FrameUniform" | "CameraSlot" | "IndirectBuf" | "Vis64" | "DepthBuf" | "ShadowMap" | "TileLists"
        | "ColorHdr" | "Swapchain" | "RowTables" | "LutTables" | "PoseBuf" | "VerdictBuf")
}
const EDGES: [&str; 3] = ["none", "taps", "coverage"];
const AOVS: [&str; 8] = ["beauty", "albedo", "normal", "depth", "id", "sdf_steps", "lipschitz_ratio", "overdraw"];
const MAX_NESTING: u32 = 8;

pub(crate) struct FramePass<'a> {
    pub(crate) decl: &'a PassDecl,
    template: PathBuf,
    form: Form,
    holes: Vec<(String, &'a Expr)>,
    pub(crate) reads: Vec<&'a str>,
    pub(crate) writes: Vec<&'a str>,
    named: BTreeMap<String, (&'a str, Resource)>,
    pub(crate) kinds: Vec<&'a str>,
    pub(crate) reads_kinds: bool,
}

#[derive(Clone, Copy)]
enum Resource { Target(Target), Table(u32), Bake }
enum Form {
    Compute { entry: String, extent: ExtentSpec },
    FullScreen { vertex: String, fragment: String, targets: Option<DrawTargets> },
}
enum ExtentSpec { Groups([u32; 3]), Instances, Pixels, Target(String) }

pub(crate) struct Facts<'p> { pub(crate) drawn: u32, pub(crate) edges: Visibility, pub(crate) aov: Aov, pub(crate) paper: Option<&'p str> }
enum Fact<'p> { Drawn(u32), Edges(&'static str), Aov(&'static str), Paper(Option<&'p str>) }
enum Fragment<'p> { Text(String), Function(&'p str) }

fn literal(e: &Expr) -> Res<String> {
    let ExprKind::String(text) = &e.kind else {
        return Err(Diag::new(Code::E003, e.span, "expected a quoted string", "quote the file or entry name"));
    };
    serde_json::from_str(text).map_err(|err| Diag::new(Code::E003, e.span, format!("invalid string literal: {err}"), "write a quoted string"))
}
fn read(path: &Path, at: &Expr) -> Res<String> {
    std::fs::read_to_string(path).map_err(|err| Diag::new(Code::E011, at.span, format!("{}: {err}", path.display()), "name a WGSL file next to the schedule"))
}
fn expr_name(e: &Expr) -> Option<&str> {
    if let ExprKind::Name(n) = &e.kind { Some(n.as_str()) } else { None }
}

impl<'a> FramePass<'a> {
    pub(crate) fn draws(resources: &PassResources) -> bool {
        matches!(resources.body.stmts.as_slice(), [Stmt::Expr(Expr { kind: ExprKind::Call { callee, .. }, .. })] if callee.name == "draw")
    }

    /// `None`: the pass names no frame store, so it is an authored compute pass over its own tables.
    pub(crate) fn classify(
        p: &Prog<'a>, types: &mut Vec<Ty>, src: &Graph, overrides: &[(String, f64)],
        decl: &'a PassDecl, resources: &'a PassResources, compute: &AuthoredCompute,
    ) -> Res<Option<Self>> {
        let kinds_named = |n: &str| crate::kinds_named(p, n);
        let names = || resources.reads.iter().chain(&resources.writes);
        if !Self::draws(resources) && !names().any(|n| stock_store(&n.name) || kinds_named(&n.name).is_some() || p.targets.contains_key(n.name.as_str())) {
            return Ok(None);
        }
        let mut named = BTreeMap::new();
        for n in names() {
            let name = n.name.as_str();
            let resource = if let Some(&target) = p.targets.get(name) { Resource::Target(target) }
                else if let Some(id) = compute.tables.get(name).filter(|_| !p.bakes.contains_key(name)) {
                    Resource::Table(compute.bundle.tables[id.0 as usize].stride_bytes)
                } else if p.bakes.contains_key(name) { Resource::Bake }
                else if stock_store(name) || kinds_named(name).is_some() { continue }
                else {
                    return Err(Diag::new(Code::E520, n.span, format!("unknown frame resource `{name}`"),
                        "list a declared target, table, bake, kind or stock frame store"));
                };
            // The linker gives imported resources unique keys. WGSL uses the spelling in the pass.
            let written = src.files.get(usize::from(n.span.file))
                .and_then(|(_, s)| s.get(n.span.lo as usize..n.span.hi as usize)).unwrap_or(name);
            let global = written.rsplit("::").next().unwrap_or(written).trim();
            let global = if !global.is_empty() && global.chars().all(|c| c.is_ascii_alphanumeric() || c == '_') { global } else { name };
            if named.insert(global.to_owned(), (name, resource)).is_some_and(|(old, _)| old != name) {
                return Err(Diag::new(Code::E520, n.span, format!("two resources use WGSL name `{global}`"),
                    "list resources with distinct binding names"));
            }
        }
        let err = |msg: String, fix: &str| Diag::new(Code::E520, decl.label.span, msg, fix);
        let (mut reads, mut kinds, mut reads_kinds) = (vec![], vec![], false);
        for n in &resources.reads {
            match kinds_named(&n.name).filter(|_| !compute.tables.contains_key(&n.name)) {
                Some(found) => { kinds.extend(found); reads_kinds = true; }
                None => reads.push(n.name.as_str()),
            }
        }
        let writes: Vec<&str> = resources.writes.iter().map(|n| n.name.as_str()).collect();
        if writes.iter().any(|&w| kinds_named(w).is_some() && !compute.tables.contains_key(w)) {
            return Err(err("a frame pass cannot write a kind's rows".into(), "write rows with a law"));
        }
        if writes.iter().any(|&w| p.bakes.contains_key(w)) {
            return Err(err("a frame pass cannot write a baked image".into(), "write the bake through its initializer"));
        }
        let [Stmt::Expr(Expr { kind: ExprKind::Call { callee, args }, .. })] = resources.body.stmts.as_slice() else {
            return Err(err("a frame pass body is one dispatch(...) or draw(...) call".into(),
                "write dispatch(\"t.wgsl\", \"entry\", Pixels, hole: value) or draw(\"t.wgsl\", \"vs\", \"fs\", hole: value)"));
        };
        let positional: Vec<_> = args.iter().filter(|a| a.name.is_none()).map(|a| &a.value).collect();
        let (mut holes, mut cull, mut blend) = (Vec::<(String, &'a Expr)>::new(), None, None);
        for arg in args {
            let Some(name) = &arg.name else { continue };
            if callee.name == "draw" {
                let word = expr_name(&arg.value).unwrap_or("");
                match name.name.as_str() {
                    "cull" => {
                        let m = match word { "none" => CullMode::None, "front" => CullMode::Front, "back" => CullMode::Back,
                            _ => return Err(err("invalid cull mode".into(), "use cull: none, front or back")) };
                        if cull.replace(m).is_some() { return Err(err("cull is specified twice".into(), "specify cull once")); }
                        continue;
                    }
                    "blend" => {
                        let m = match word { "opaque" => BlendMode::Opaque, "additive" => BlendMode::Additive, "alpha" => BlendMode::Alpha,
                            _ => return Err(err("invalid blend mode".into(), "use blend: opaque, additive or alpha")) };
                        if blend.replace(m).is_some() { return Err(err("blend is specified twice".into(), "specify blend once")); }
                        continue;
                    }
                    _ => {}
                }
            }
            let key = name.name.to_ascii_uppercase();
            if holes.iter().any(|(k, _)| *k == key) {
                return Err(Diag::new(Code::E520, name.span, format!("hole `{}` is filled twice", name.name), "fill each hole once"));
            }
            holes.push((key, &arg.value));
        }
        let (template, form) = match (callee.name.as_str(), positional.as_slice()) {
            ("dispatch", [file, entry, extent]) => {
                let extent = match expr_name(extent).unwrap_or("") {
                    "Instances" => ExtentSpec::Instances,
                    "Pixels" => ExtentSpec::Pixels,
                    name if p.targets.contains_key(name) => {
                        if !reads.contains(&name) && !writes.contains(&name) {
                            return Err(err(format!("dispatch extent target {name} is absent from the pass"), "list the target in reads or writes"));
                        }
                        ExtentSpec::Target(name.to_owned())
                    }
                    _ => ExtentSpec::Groups(compute_extent(p, types, overrides, extent)?),
                };
                (*file, Form::Compute { entry: literal(entry)?, extent })
            }
            ("draw", [file, vertex, fragment]) => {
                let (mut colors, mut depth) = (vec![], None);
                for &name in &writes {
                    if let Some(t) = p.targets.get(name) {
                        if matches!(t.format, ImageFormat::Depth32Float) {
                            if depth.replace(name.to_owned()).is_some() {
                                return Err(err("a draw has at most one depth target".into(), "list one depth target in writes"));
                            }
                        } else {
                            if colors.iter().any(|c| c == name) {
                                return Err(err(format!("draw lists target `{name}` twice"), "list each attachment once"));
                            }
                            colors.push(name.to_owned());
                        }
                    } else if name == "Swapchain" {
                        colors.push(name.to_owned());
                    }
                }
                if colors.is_empty() && depth.is_none() {
                    return Err(err("draw needs a render target".into(), "list color or depth targets in writes"));
                }
                let raster = (cull.is_some() || blend.is_some()).then(|| (cull.unwrap_or_default(), blend.unwrap_or_default()));
                let stock = matches!(colors.as_slice(), [c] if c == "Swapchain");
                let targets = (!stock || depth.is_some() || raster.is_some()).then_some(DrawTargets { colors, depth, raster });
                (*file, Form::FullScreen { vertex: literal(vertex)?, fragment: literal(fragment)?, targets })
            }
            _ => return Err(err(format!("`{}` with {} positional arguments in a frame pass", callee.name, positional.len()),
                "write dispatch(template, entry, extent, ...) or draw(template, vertex, fragment, ...)")),
        };
        let path = src.source_path(template.span.file).with_file_name(literal(template)?);
        Ok(Some(Self { decl, template: path, form, holes, reads, writes, named, kinds, reads_kinds }))
    }

    pub(crate) fn sky(&self, p: &Prog<'a>) -> Option<&'a str> {
        if !matches!(&self.form, Form::FullScreen { targets, .. }
            if targets.as_ref().is_none_or(|t| t.colors.iter().any(|n| n == "Swapchain"))) { return None; }
        let n = expr_name(self.holes.iter().find(|(k, _)| k == "SKY")?.1)?;
        p.fns.get_key_value(n).map(|(&k, _)| k)
    }

    fn error(&self, msg: String, fix: impl Into<String>) -> Diag { Diag::new(Code::E520, self.decl.label.span, msg, fix) }

    pub(crate) fn module<'p>(&self, p: &Prog<'p>, types: &[Ty], src: &Graph, facts: &Facts<'p>) -> Res<String> {
        let (mut roots, mut values) = (vec![], BTreeMap::new());
        for (key, e) in &self.holes {
            let text = match Self::value(p, src, e, facts)? {
                Fragment::Text(t) => t,
                Fragment::Function(f) => { if !roots.contains(&f) { roots.push(f); } emit::fn_symbol(f) }
            };
            values.insert(key.as_str(), text);
        }
        let template = std::fs::read_to_string(&self.template)
            .map_err(|err| self.error(format!("{}: {err}", self.template.display()), "name a WGSL template next to the schedule"))?;
        let mut out = String::with_capacity(template.len());
        self.fill(&template, &values, 0, &mut out)?;
        Ok(emit::template_module(p, types, &roots, &out))
    }

    fn fill(&self, mut rest: &str, values: &BTreeMap<&str, String>, depth: u32, out: &mut String) -> Res<()> {
        while let Some((before, marker)) = rest.split_once("{{") {
            let Some((key, after)) = marker.split_once("}}") else {
                return Err(self.error("an unclosed `{{` in the template".into(), "close the hole with `}}`"));
            };
            let value = values.get(key).ok_or_else(|| self.error(
                format!("the template has hole {{{{{key}}}}}, which `{}` does not fill", self.decl.label.name),
                format!("add `{}: ...` to the call", key.to_ascii_lowercase())))?;
            if depth == MAX_NESTING {
                return Err(self.error(format!("hole {{{{{key}}}}} nests more than {MAX_NESTING} deep"), "a fragment must not name its own hole"));
            }
            out.push_str(before);
            self.fill(value, values, depth + 1, out)?;
            rest = after;
        }
        out.push_str(rest);
        Ok(())
    }

    fn value<'p>(p: &Prog<'p>, src: &Graph, e: &Expr, facts: &Facts<'p>) -> Res<Fragment<'p>> {
        let bad = |msg: String| Diag::new(Code::E520, e.span, msg,
            "fill a hole with WGSL text, a `.wgsl` fragment, a number, a library fn, or `if` over drawn, edges, aov and paper");
        match &e.kind {
            ExprKind::String(_) => {
                let text = literal(e)?;
                if text.ends_with(".wgsl") { return Ok(Fragment::Text(read(&src.source_path(e.span.file).with_file_name(&text), e)?)); }
                Ok(Fragment::Text(text))
            }
            ExprKind::Num { value, .. } if value.fract() == 0.0 => Ok(Fragment::Text((*value as i64).to_string())),
            ExprKind::Num { value, .. } => Ok(Fragment::Text(format!("{value:?}"))),
            ExprKind::Name(n) => match fact(n, facts) {
                Some(Fact::Paper(Some(f))) => Ok(Fragment::Function(f)),
                Some(Fact::Paper(None)) => Err(bad("`paper` is unset: the schedule has no outline_and_paper".into())),
                Some(Fact::Drawn(_) | Fact::Edges(_) | Fact::Aov(_)) => Err(bad(format!("`{n}` is a frame fact; compare it in an `if`"))),
                None => p.fns.get_key_value(n.as_str()).map(|(&k, _)| Fragment::Function(k)).ok_or_else(|| bad(format!("`{n}` is not a library fn"))),
            },
            ExprKind::If { condition, then, otherwise, cases: None } => {
                let arm = if Self::truth(condition, facts)? { then } else { otherwise };
                if !arm.body.stmts.is_empty() { return Err(bad("a hole's `if` arm is one value".into())); }
                Self::value(p, src, &arm.value, facts)
            }
            ExprKind::If { condition, then, otherwise, cases: Some(cases) } => {
                let number = if let ExprKind::Num { value, .. } = &condition.kind { *value }
                    else if let ExprKind::Name(n) = &condition.kind && let Some(Fact::Drawn(v)) = fact(n, facts) { f64::from(v) }
                    else { return Err(bad("a match in a template hole needs a numeric selector".into())); };
                let selected = cases.arms(&then.value).find(|((k, _), _)| *k as f64 == number)
                    .map_or(otherwise.value.as_ref(), |(_, v)| v);
                Self::value(p, src, selected, facts)
            }
            ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::Bool(_) | ExprKind::Member(..) | ExprKind::Index(..)
            | ExprKind::Call { .. } | ExprKind::Ctor { .. } | ExprKind::Binary(..) | ExprKind::Unary(..) => Err(bad("this is not a hole value".into())),
        }
    }

    fn truth(e: &Expr, facts: &Facts<'_>) -> Res<bool> {
        let bad = || Diag::new(Code::E520, e.span, "a hole condition compares a frame fact",
            "write `drawn == 1`, `edges == taps`, `aov != beauty` or `paper`, joined by && and ||");
        match &e.kind {
            ExprKind::Binary(BinOp::And, a, b) => Ok(Self::truth(a, facts)? & Self::truth(b, facts)?),
            ExprKind::Binary(BinOp::Or, a, b) => Ok(Self::truth(a, facts)? | Self::truth(b, facts)?),
            ExprKind::Binary(op @ (BinOp::Eq | BinOp::Ne), a, b) => Ok(equal(a, b, facts)? == (*op == BinOp::Eq)),
            ExprKind::Unary(UnOp::Not, a) => Ok(!Self::truth(a, facts)?),
            ExprKind::Bool(b) => Ok(*b),
            ExprKind::Name(n) => match fact(n, facts) {
                Some(Fact::Paper(f)) => Ok(f.is_some()),
                Some(Fact::Drawn(_) | Fact::Edges(_) | Fact::Aov(_)) | None => Err(bad()),
            },
            ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::If { .. } | ExprKind::Num { .. } | ExprKind::String(_)
            | ExprKind::Member(..) | ExprKind::Index(..) | ExprKind::Call { .. } | ExprKind::Ctor { .. } | ExprKind::Binary(..)
            | ExprKind::Unary(..) => Err(bad()),
        }
    }

    pub(crate) fn lowered(&self, module: &ShaderModule, index: usize) -> Res<AuthoredPass> {
        let (label, ir) = (&self.decl.label.name, &module.naga);
        let entry = |name: &str, stage: naga::ShaderStage| ir.entry_points.iter().enumerate()
            .find(|(_, e)| e.name == name && e.stage == stage)
            .ok_or_else(|| self.error(format!("the template has no {stage:?} entry `{name}`"), "name an entry the template declares"));
        let mut entries = vec![];
        let run = match &self.form {
            Form::Compute { entry: name, extent } => {
                let (i, ep) = entry(name, naga::ShaderStage::Compute)?;
                entries.push(i);
                let [x, y, _] = ep.workgroup_size;
                let extent = match extent {
                    ExtentSpec::Groups(g) => Extent::Groups(*g),
                    ExtentSpec::Instances => Extent::Instances { width: x },
                    ExtentSpec::Pixels => Extent::Pixels { tile: [x, y] },
                    ExtentSpec::Target(n) => Extent::Target { name: n.clone(), tile: [x, y] },
                };
                AuthoredRun::Compute { entry: name.clone(), extent }
            }
            Form::FullScreen { vertex, fragment, targets } => {
                entries.extend([entry(vertex, naga::ShaderStage::Vertex)?.0, entry(fragment, naga::ShaderStage::Fragment)?.0]);
                AuthoredRun::FullScreen { vertex: vertex.clone(), fragment: fragment.clone(), targets: targets.clone() }
            }
        };
        let usage = if self.named.is_empty() && !matches!(&run, AuthoredRun::FullScreen { targets: Some(_), .. }) { None } else {
            Some(naga::valid::Validator::new(naga::valid::ValidationFlags::all(), naga::valid::Capabilities::all())
                .validate(ir).map_err(|e| self.error(e.to_string(), "correct the WGSL module"))?)
        };
        let (mut bindings, mut named_bindings) = (vec![], vec![]);
        for (handle, global) in ir.global_variables.iter() {
            let Some(binding) = &global.binding else { continue };
            if binding.group == 0 || usage.as_ref().is_some_and(|info| entries.iter().all(|&i| info.get_entry_point(i)[handle].is_empty())) {
                continue;
            }
            let name = global.name.as_deref().unwrap_or_default();
            if let Some(&(resource, kind)) = self.named.get(name) {
                if matches!(&run, AuthoredRun::FullScreen { targets: Some(t), .. }
                    if t.colors.iter().any(|n| n == resource) || t.depth.as_deref() == Some(resource))
                {
                    return Err(self.error(format!("draw binds its own attachment `{resource}`"), "bind an image produced by another pass"));
                }
                let writes = resource_access(kind, global.space, &ir.types[global.ty].inner).ok_or_else(|| self.error(
                    format!("WGSL binding `{name}` has the wrong type for `{resource}`"), "match the image format and samples or the table row stride"))?;
                if !if writes { self.writes.contains(&resource) } else { self.reads.contains(&resource) } {
                    return Err(self.error(format!("WGSL binding `{name}` requires `{resource}` in {}", if writes { "writes" } else { "reads" }),
                        "declare the resource access on the pass"));
                }
                named_bindings.push((binding.group, binding.binding, resource.to_owned()));
                continue;
            }
            let (view, store, writes) = FrameView::stock(name).ok_or_else(|| self.error(
                format!("`{label}` binds `{name}`, which is not a frame resource"), "name a resource listed in the pass or use a stock frame binding"))?;
            let (listed, list, store) = match store {
                ViewStore::Kinds => (self.reads_kinds, "reads", "the drawn kinds"),
                ViewStore::Named(s) => (self.writes.contains(&s) || !writes && self.reads.contains(&s), if writes { "writes" } else { "reads" }, s),
            };
            if !listed { return Err(self.error(format!("`{label}` binds `{name}` of {store}"), format!("list {store} in `{list}`"))); }
            bindings.push((binding.group, binding.binding, view));
        }
        let tiled = matches!(&run, AuthoredRun::Compute { extent: Extent::Pixels { tile }, .. } if *tile == [abi::TILE; 2]);
        if self.writes.contains(&"TileLists") && !tiled {
            return Err(self.error(format!("TileLists holds {0}x{0} tiles", abi::TILE),
                format!("dispatch `{label}` over Pixels with @workgroup_size({0}, {0})", abi::TILE)));
        }
        let targets = self.named.values().filter_map(|&(n, k)| if let Resource::Target(t) = k { Some((n.to_owned(), t)) } else { None }).collect();
        Ok(AuthoredPass { label: label.clone(), module: index, run, bindings, named_bindings, targets })
    }
}

fn resource_access(resource: Resource, space: naga::AddressSpace, ty: &naga::TypeInner) -> Option<bool> {
    use naga::{AddressSpace, ImageClass, ImageDimension, ScalarKind, StorageAccess, StorageFormat, TypeInner};
    match resource {
        Resource::Table(row) => {
            if let (AddressSpace::Storage { access }, TypeInner::Array { stride, .. }) = (space, ty) {
                (*stride == row).then_some(access.intersects(StorageAccess::STORE | StorageAccess::ATOMIC))
            } else if matches!((space, ty), (AddressSpace::Handle, TypeInner::AccelerationStructure { .. })) {
                Some(false)
            } else {
                None
            }
        }
        Resource::Bake => matches!((space, ty), (AddressSpace::Handle, TypeInner::Image {
            class: ImageClass::Sampled { kind: ScalarKind::Float, multi: false }, ..
        })).then_some(false),
        Resource::Target(target) => {
            let (AddressSpace::Handle, TypeInner::Image { dim: ImageDimension::D2, arrayed: false, class }) = (space, ty) else { return None };
            let multi = target.samples > 1;
            if matches!((target.format, *class),
                (ImageFormat::Depth32Float, ImageClass::Depth { multi: a })
                | (ImageFormat::Rg32Uint, ImageClass::Sampled { kind: ScalarKind::Uint, multi: a })
                | (ImageFormat::Rgba16Float | ImageFormat::Rgba32Float, ImageClass::Sampled { kind: ScalarKind::Float, multi: a }) if multi == a)
            {
                Some(false)
            } else if let (ImageFormat::Rgba16Float, ImageClass::Storage { format: StorageFormat::Rgba16Float, access })
                | (ImageFormat::Rgba32Float, ImageClass::Storage { format: StorageFormat::Rgba32Float, access }) = (target.format, *class) && !multi
            {
                Some(access.intersects(StorageAccess::STORE | StorageAccess::ATOMIC))
            } else { None }
        }
    }
}

fn fact<'p>(name: &str, facts: &Facts<'p>) -> Option<Fact<'p>> {
    Some(match name {
        "drawn" => Fact::Drawn(facts.drawn),
        "edges" => Fact::Edges(match facts.edges { Visibility::Center => "none", Visibility::SubpixelEdges => "taps", Visibility::Coverage => "coverage" }),
        "aov" => Fact::Aov(match facts.aov {
            Aov::Beauty => "beauty", Aov::Albedo => "albedo", Aov::Normal => "normal", Aov::Depth => "depth",
            Aov::Id => "id", Aov::SdfSteps => "sdf_steps", Aov::LipschitzRatio => "lipschitz_ratio", Aov::Overdraw => "overdraw",
        }),
        "paper" => Fact::Paper(facts.paper),
        _ => return None,
    })
}

fn equal(a: &Expr, b: &Expr, facts: &Facts<'_>) -> Res<bool> {
    let (subject, other) = match (expr_name(a).and_then(|n| fact(n, facts)), expr_name(b).and_then(|n| fact(n, facts))) {
        (Some(f), None) => (f, b),
        (None, Some(f)) => (f, a),
        (Some(_), Some(_)) | (None, None) => return Err(Diag::new(Code::E520, a.span, "compare a frame fact with a value",
            "write `drawn == 1`, `edges == taps` or `aov != beauty`")),
    };
    let word = |allowed: &[&str], what: &str| match expr_name(other) {
        Some(w) if allowed.contains(&w) => Ok(w),
        Some(_) | None => Err(Diag::new(Code::E520, other.span, format!("`{what}` is one of {}", allowed.join(", ")), "compare with one of those words")),
    };
    match subject {
        Fact::Drawn(n) => {
            let ExprKind::Num { value, .. } = &other.kind else {
                return Err(Diag::new(Code::E520, other.span, "`drawn` is a count", "compare it with a number"));
            };
            Ok(f64::from(n) == *value)
        }
        Fact::Edges(v) => Ok(word(&EDGES, "edges")? == v),
        Fact::Aov(v) => Ok(word(&AOVS, "aov")? == v),
        Fact::Paper(_) => Err(Diag::new(Code::E520, other.span, "`paper` is tested, not compared", "write `paper` or `!paper`")),
    }
}
