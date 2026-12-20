//! Frame passes a schedule writes: a WGSL template whose holes the schedule fills, bound to the frame's stores by name.
use crate::{
    AuthoredCompute, Prog,
    authored_compute::{compute_extent, compute_repeat, eval_resource_views, lower_trigger, parse_indirect_extent},
    emit, fail,
    program::{AuthoredPass, AuthoredRun, AuthoredTier, DrawTargets, Extent, FrameView, RepeatGroupInfo, ShaderModule, ViewSpec, ViewStore, abi},
    shader::{entry_workgroup_bytes, format_stride_mismatch, naga_capabilities, wgsl_reads_frame_clock},
    source::Graph,
};
use emit::{Aov, shade_tiles::Visibility};
use loft_check::check::Target;
use loft_ir::{
    Code, Diag, GpuFeatures, ImageFormat, Res,
    execution::{BlendMode, CullMode, PassTrigger},
};
use loft_parse::ast::*;
use std::{collections::{BTreeMap, BTreeSet}, path::{Path, PathBuf}};

pub(crate) fn stock_store(name: &str) -> bool {
    matches!(name, "FrameUniform" | "CameraSlot" | "IndirectBuf" | "Vis64" | "DepthBuf" | "ShadowMap" | "TileLists" | "ColorHdr" | "Swapchain" | "RowTables" | "LutTables" | "PoseBuf" | "VerdictBuf")
}
const EDGES: [&str; 3] = ["none", "taps", "coverage"];
const AOVS: [&str; 8] = ["beauty", "albedo", "normal", "depth", "id", "sdf_steps", "lipschitz_ratio", "overdraw"];
const MAX_NESTING: u32 = 8;

pub(crate) struct FrameTier<'a> {
    pub(crate) is_default: bool,
    pub(crate) requires: TierRequirements,
    template: PathBuf,
    form: Form,
    holes: Vec<(String, &'a Expr)>,
}

pub(crate) struct FramePass<'a> {
    pub(crate) decl: &'a PassDecl,
    template: PathBuf,
    form: Form,
    holes: Vec<(String, &'a Expr)>,
    pub(crate) tiers: Vec<FrameTier<'a>>,
    pub(crate) reads: Vec<&'a str>,
    pub(crate) writes: Vec<&'a str>,
    named: BTreeMap<String, (&'a str, Resource)>,
    pub(crate) kinds: Vec<&'a str>,
    pub(crate) reads_kinds: bool,
    pub(crate) views: Vec<ViewSpec>,
    pub(crate) trigger: Option<PassTrigger>,
    pub(crate) dirty_tables: Vec<String>,
    pub(crate) repeat_group: Option<RepeatGroupInfo>,
}

#[derive(Clone, Copy)]
enum Resource { Target(Target), Table(u32), Bake }
enum Form {
    Compute { entry: String, extent: ExtentSpec, repeat: u32 },
    FullScreen { vertex: String, fragment: String, targets: Option<DrawTargets> },
}
enum ExtentSpec {
    Groups([u32; 3]),
    Instances,
    Pixels,
    Target(String),
    Indirect { table: String, offset_bytes: u32 },
}

pub(crate) struct Facts<'p> { pub(crate) drawn: u32, pub(crate) edges: Visibility, pub(crate) aov: Aov, pub(crate) paper: Option<&'p str> }
enum Fact<'p> { Drawn(u32), Edges(&'static str), Aov(&'static str), Paper(Option<&'p str>) }
enum Fragment<'p> { Text(String), Function(&'p str) }

fn literal(e: &Expr) -> Res<String> {
    let ExprKind::String(text) = &e.kind else { return fail(Code::E003, e.span, "expected a quoted string", "quote the file or entry name"); };
    serde_json::from_str(text).map_err(|err| Diag::new(Code::E003, e.span, format!("invalid string literal: {err}"), "write a quoted string"))
}
fn read(path: &Path, at: &Expr) -> Res<String> { std::fs::read_to_string(path).map_err(|err| Diag::new(Code::E011, at.span, format!("{}: {err}", path.display()), "name a WGSL file next to the schedule")) }
fn expr_name(e: &Expr) -> Option<&str> { if let ExprKind::Name(n) = &e.kind { Some(n.as_str()) } else { None } }

fn body_draws(body: &Block) -> bool {
    matches!(body.stmts.as_slice(), [Stmt::Expr(Expr { kind: ExprKind::Call { callee, .. }, .. })] if callee.name == "draw")
}

fn scan_holes(mut rest: &str, out: &mut BTreeSet<String>) {
    while let Some((_, marker)) = rest.split_once("{{") {
        let Some((key, after)) = marker.split_once("}}") else { break };
        out.insert(key.to_owned());
        rest = after;
    }
}

fn collect_expr_holes(src: &Graph, e: &Expr, out: &mut BTreeSet<String>) -> Res<()> {
    match &e.kind {
        ExprKind::String(_) => {
            let t = literal(e)?;
            if t.ends_with(".wgsl") {
                if let Ok(text) = std::fs::read_to_string(src.source_path(e.span.file).with_file_name(&t)) {
                    scan_holes(&text, out);
                } else {
                    scan_holes(&t, out);
                }
            } else {
                scan_holes(&t, out);
            }
        }
        ExprKind::If { then, otherwise, cases: None, .. } => {
            collect_expr_holes(src, &then.value, out)?;
            collect_expr_holes(src, &otherwise.value, out)?;
        }
        ExprKind::If { then, otherwise, cases: Some(cases), .. } => {
            for (_, v) in cases.arms(&then.value) {
                collect_expr_holes(src, v, out)?;
            }
            collect_expr_holes(src, &otherwise.value, out)?;
        }
        ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::Num { .. } | ExprKind::Bool(_)
        | ExprKind::Name(_) | ExprKind::Member(..) | ExprKind::Index(..) | ExprKind::Call { .. }
        | ExprKind::Ctor { .. } | ExprKind::Binary(..) | ExprKind::Unary(..) => {}
    }
    Ok(())
}

impl<'a> FramePass<'a> {
    pub(crate) fn draws(resources: &PassResources) -> bool {
        body_draws(&resources.body) || resources.tiers.iter().any(|t| body_draws(&t.body))
    }

    pub(crate) fn classify(
        p: &Prog<'a>,
        types: &mut Vec<Ty>,
        src: &Graph,
        overrides: &[(String, f64)],
        decl: &'a PassDecl,
        resources: &'a PassResources,
        compute: &AuthoredCompute,
    ) -> Res<Option<Self>> {
        let (kinds_named, names) = (|n: &str| crate::kinds_named(p, n), || resources.reads.iter().chain(&resources.writes));
        if !Self::draws(resources) && !names().any(|n| stock_store(&n.name) || kinds_named(&n.name).is_some() || p.targets.contains_key(n.name.as_str())) {
            return Ok(None);
        }
        let mut named = BTreeMap::new();
        for n in names() {
            let name = n.name.as_str();
            let resource = if let Some(&target) = p.targets.get(name) { Resource::Target(target) }
                else if let Some(id) = compute.tables.get(name).filter(|_| !p.bakes.contains_key(name)) { Resource::Table(compute.bundle.tables[id.0 as usize].stride_bytes) }
                else if p.bakes.contains_key(name) { Resource::Bake }
                else if stock_store(name) || kinds_named(name).is_some() { continue }
                else { return fail(Code::E520, n.span, format!("unknown frame resource `{name}`"), "list a declared target, table, bake, kind or stock frame store"); };
            let written = src.files.get(usize::from(n.span.file)).and_then(|(_, s)| s.get(n.span.lo as usize..n.span.hi as usize)).unwrap_or(name);
            let global = written.rsplit("::").next().unwrap_or(written).trim();
            let global = if !global.is_empty() && global.chars().all(|c| c.is_ascii_alphanumeric() || c == '_') { global } else { name };
            if named.insert(global.to_owned(), (name, resource)).is_some_and(|(old, _)| old != name) {
                return fail(Code::E520, n.span, format!("two resources use WGSL name `{global}`"), "list resources with distinct binding names");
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
        let views = eval_resource_views(p, types, overrides, resources, &compute.tables, &compute.bundle.tables)?;
        let (trigger, dirty_tables) = match decl.effective_trigger() {
            Some(t) => {
                let (tr, dt) = lower_trigger(p, types, overrides, &t, &compute.tables)?;
                (Some(tr), dt)
            }
            None => (None, Vec::new()),
        };

        let mut tiers = Vec::new();
        let (template, form, holes) = if !resources.tiers.is_empty() {
            for tier in &resources.tiers {
                let (tpl, form, holes) = Self::classify_body(p, types, src, overrides, decl, &tier.body, &reads, &writes, compute)?;
                tiers.push(FrameTier { is_default: tier.is_default, requires: tier.requires.clone(), template: tpl, form, holes });
            }
            // Keep placeholder primary fields from default tier for inspection helpers (`sky`, etc.).
            let def_body = &resources.tiers.iter().find(|t| t.is_default).unwrap_or(&resources.tiers[0]).body;
            Self::classify_body(p, types, src, overrides, decl, def_body, &reads, &writes, compute)?
        } else {
            Self::classify_body(p, types, src, overrides, decl, &resources.body, &reads, &writes, compute)?
        };

        Ok(Some(Self {
            decl, template, form, holes, tiers, reads, writes, named, kinds, reads_kinds,
            views, trigger, dirty_tables, repeat_group: None,
        }))
    }

    #[allow(clippy::too_many_arguments)]
    fn classify_body(
        p: &Prog<'a>,
        types: &mut Vec<Ty>,
        src: &Graph,
        overrides: &[(String, f64)],
        decl: &'a PassDecl,
        body: &'a Block,
        reads: &[&'a str],
        writes: &[&'a str],
        compute: &AuthoredCompute,
    ) -> Res<(PathBuf, Form, Vec<(String, &'a Expr)>)> {
        let err = |msg: String, fix: &str| Diag::new(Code::E520, decl.label.span, msg, fix);
        let [Stmt::Expr(Expr { kind: ExprKind::Call { callee, args }, .. })] = body.stmts.as_slice() else {
            return Err(err("a frame pass body is one dispatch(...) or draw(...) call".into(), "write dispatch(\"t.wgsl\", \"entry\", Pixels, hole: value) or draw(\"t.wgsl\", \"vs\", \"fs\", hole: value)"));
        };
        let (positional, mut holes, mut cull, mut blend, mut vertices) = (
            args.iter().filter(|a| a.name.is_none()).map(|a| &a.value).collect::<Vec<_>>(),
            Vec::<(String, &'a Expr)>::new(), None, None, None,
        );
        let mut repeat = None;
        for arg in args {
            let Some(name) = &arg.name else { continue };
            if callee.name == "dispatch" && name.name == "repeat" {
                if repeat.is_some() { return Err(err("repeat is specified twice".into(), "specify repeat once")); }
                repeat = Some(compute_repeat(p, types, overrides, &arg.value)?);
                continue;
            }
            if callee.name == "draw" {
                let word = expr_name(&arg.value).unwrap_or("");
                if name.name == "cull" {
                    let m = match word { "none" => CullMode::None, "front" => CullMode::Front, "back" => CullMode::Back, _ => return Err(err("invalid cull mode".into(), "use cull: none, front or back")) };
                    if cull.replace(m).is_some() { return Err(err("cull is specified twice".into(), "specify cull once")); }
                    continue;
                } else if name.name == "blend" {
                    let m = match word { "opaque" => BlendMode::Opaque, "additive" => BlendMode::Additive, "alpha" => BlendMode::Alpha, _ => return Err(err("invalid blend mode".into(), "use blend: opaque, additive or alpha")) };
                    if blend.replace(m).is_some() { return Err(err("blend is specified twice".into(), "specify blend once")); }
                    continue;
                } else if name.name == "vertices" {
                    use loft_eval::eval::RowVal as Rv;
                    let n = match loft_eval::stage0(p, types, &arg.value, overrides)? {
                        Rv::U(n) if n > 0 => n,
                        Rv::I(n) if n > 0 => n as u32,
                        Rv::F(n) if n.fract() == 0.0 && (1.0..=f64::from(u32::MAX)).contains(&f64::from(n)) => n as u32,
                        Rv::U(_) | Rv::I(_) | Rv::F(_) | Rv::V(_) | Rv::B(_) | Rv::X(_) => {
                            return Err(err("invalid draw vertex count".into(), "use a positive integer expression for vertices"));
                        }
                    };
                    if vertices.replace(n).is_some() { return Err(err("vertices is specified twice".into(), "specify vertices once")); }
                    continue;
                }
            }
            let key = name.name.to_ascii_uppercase();
            if holes.iter().any(|(k, _)| *k == key) { return fail(Code::E520, name.span, format!("hole `{}` is filled twice", name.name), "fill each hole once"); }
            holes.push((key, &arg.value));
        }
        let (template, form) = match (callee.name.as_str(), positional.as_slice()) {
            ("dispatch", [file, entry, extent]) => {
                let extent = if let Some((table, _, offset_bytes)) = parse_indirect_extent(p, types, overrides, extent, &compute.tables, &compute.bundle.tables)? {
                    ExtentSpec::Indirect { table, offset_bytes }
                } else {
                    match expr_name(extent).unwrap_or("") {
                        "Instances" => ExtentSpec::Instances,
                        "Pixels" => ExtentSpec::Pixels,
                        name if p.targets.contains_key(name) => {
                            if !reads.contains(&name) && !writes.contains(&name) { return Err(err(format!("dispatch extent target {name} is absent from the pass"), "list the target in reads or writes")); }
                            ExtentSpec::Target(name.to_owned())
                        }
                        _ => ExtentSpec::Groups(compute_extent(p, types, overrides, extent)?),
                    }
                };
                (*file, Form::Compute { entry: literal(entry)?, extent, repeat: repeat.unwrap_or(1) })
            }
            ("draw", [file, vertex, fragment]) => {
                let (mut colors, mut depth) = (vec![], None);
                for &name in writes {
                    if let Some(t) = p.targets.get(name) {
                        if matches!(t.format, ImageFormat::Depth32Float) {
                            if depth.replace(name.to_owned()).is_some() { return Err(err("a draw has at most one depth target".into(), "list one depth target in writes")); }
                        } else {
                            if colors.iter().any(|c| c == name) { return Err(err(format!("draw lists target `{name}` twice"), "list each attachment once")); }
                            colors.push(name.to_owned());
                        }
                    } else if matches!(name, "Swapchain" | "ColorHdr" | "Vis64") {
                        if colors.iter().any(|c| c == name) { return Err(err(format!("draw lists target `{name}` twice"), "list each attachment once")); }
                        colors.push(name.to_owned());
                    } else if matches!(name, "DepthBuf" | "ShadowMap") && depth.replace(name.to_owned()).is_some() {
                        return Err(err("a draw has at most one depth target".into(), "list one depth target in writes"));
                    }
                }
                if colors.is_empty() && depth.is_none() { return Err(err("draw needs a render target".into(), "list color or depth targets in writes")); }
                let raster = (cull.is_some() || blend.is_some()).then(|| (cull.unwrap_or_default(), blend.unwrap_or_default()));
                let targets = (!matches!(colors.as_slice(), [c] if c == "Swapchain") || depth.is_some() || raster.is_some() || vertices.is_some())
                    .then_some(DrawTargets { colors, depth, raster, vertices });
                (*file, Form::FullScreen { vertex: literal(vertex)?, fragment: literal(fragment)?, targets })
            }
            _ => return Err(err(format!("`{}` with {} positional arguments in a frame pass", callee.name, positional.len()), "write dispatch(template, entry, extent, ...) or draw(template, vertex, fragment, ...)")),
        };
        Ok((src.source_path(template.span.file).with_file_name(literal(template)?), form, holes))
    }

    pub(crate) fn sky(&self, p: &Prog<'a>) -> Option<&'a str> {
        if !matches!(&self.form, Form::FullScreen { targets, .. } if targets.as_ref().is_none_or(|t| t.colors.iter().any(|n| n == "Swapchain"))) { return None; }
        p.fns.get_key_value(expr_name(self.holes.iter().find(|(k, _)| k == "SKY")?.1)?).map(|(&k, _)| k)
    }

    fn error(&self, msg: String, fix: impl Into<String>) -> Diag { Diag::new(Code::E520, self.decl.label.span, msg, fix) }

    pub(crate) fn module<'p>(&self, p: &Prog<'p>, types: &[Ty], src: &Graph, facts: &Facts<'p>) -> Res<String> {
        self.expand_template(&self.template, &self.holes, p, types, src, facts)
    }

    pub(crate) fn tier_modules<'p>(&self, p: &Prog<'p>, types: &[Ty], src: &Graph, facts: &Facts<'p>) -> Res<Vec<(String, GpuFeatures, String)>> {
        self.tiers.iter().enumerate().map(|(i, tier)| {
            let name = format!("{}__tier{i}", self.decl.label.name);
            let wgsl = self.expand_template(&tier.template, &tier.holes, p, types, src, facts)?;
            Ok((name, tier.requires.gpu_features(), wgsl))
        }).collect()
    }

    fn expand_template<'p>(
        &self,
        template_path: &Path,
        holes: &[(String, &Expr)],
        p: &Prog<'p>,
        types: &[Ty],
        src: &Graph,
        facts: &Facts<'p>,
    ) -> Res<String> {
        let (mut roots, mut values) = (vec![], BTreeMap::new());
        for (key, e) in holes {
            let text = match Self::value(p, src, e, facts)? {
                Fragment::Text(t) => t,
                Fragment::Function(f) => { if !roots.contains(&f) { roots.push(f); } emit::fn_symbol(f) }
            };
            values.insert(key.as_str(), text);
        }
        let template = std::fs::read_to_string(template_path)
            .map_err(|err| self.error(format!("{}: {err}", template_path.display()), "name a WGSL template next to the schedule"))?;

        // F21: Collect all template holes reachable from the root template and any branch of referenced hole fragments.
        let mut template_holes = BTreeSet::new();
        scan_holes(&template, &mut template_holes);
        for _ in 0..=MAX_NESTING {
            let before = template_holes.len();
            for (key, e) in holes {
                if template_holes.contains(key) {
                    collect_expr_holes(src, e, &mut template_holes)?;
                }
            }
            if template_holes.len() == before { break; }
        }

        let mut out = String::with_capacity(template.len());
        let mut used_keys = BTreeSet::new();
        self.fill(&template, &values, 0, &mut out, &mut used_keys)?;

        let unused_args: Vec<&str> = holes.iter()
            .map(|(k, _)| k.as_str())
            .filter(|k| {
                !used_keys.contains(*k)
                    && !template_holes.contains(*k)
                    && !values.get(*k).is_some_and(String::is_empty)
            })
            .collect();
        if !unused_args.is_empty() {
            let known: Vec<&str> = template_holes.iter().map(String::as_str).collect();
            let remove_list = unused_args.iter().map(|k| k.to_ascii_lowercase()).collect::<Vec<_>>().join(", ");
            return Err(self.error(
                format!(
                    "E520_UNUSED_HOLE in `{}`: unused_args={unused_args:?}, template_holes={known:?}",
                    self.decl.label.name
                ),
                format!("remove unused hole argument(s) `{remove_list}` or add {{{{...}}}} placeholders to `{}`", template_path.display()),
            ));
        }

        Ok(emit::template_module(p, types, &roots, &out))
    }

    fn fill(
        &self,
        mut rest: &str,
        values: &BTreeMap<&str, String>,
        depth: u32,
        out: &mut String,
        used_keys: &mut BTreeSet<String>,
    ) -> Res<()> {
        while let Some((before, marker)) = rest.split_once("{{") {
            let Some((key, after)) = marker.split_once("}}") else {
                return Err(self.error("an unclosed `{{` in the template".into(), "close the hole with `}}`"));
            };
            let value = values.get(key).ok_or_else(|| self.error(
                format!("the template has hole {{{{{key}}}}}, which `{}` does not fill", self.decl.label.name),
                format!("add `{}: ...` to the call", key.to_ascii_lowercase()),
            ))?;
            if depth == MAX_NESTING {
                return Err(self.error(format!("hole {{{{{key}}}}} nests more than {MAX_NESTING} deep"), "a fragment must not name its own hole"));
            }
            used_keys.insert(key.to_owned());
            out.push_str(before);
            self.fill(value, values, depth + 1, out, used_keys)?;
            rest = after;
        }
        out.push_str(rest);
        Ok(())
    }

    fn value<'p>(p: &Prog<'p>, src: &Graph, e: &Expr, facts: &Facts<'p>) -> Res<Fragment<'p>> {
        let bad = |msg: String| Diag::new(Code::E520, e.span, msg, "fill a hole with WGSL text, a `.wgsl` fragment, a number, a library fn, or `if` over drawn, edges, aov and paper");
        match &e.kind {
            ExprKind::String(_) => { let t = literal(e)?; Ok(Fragment::Text(if t.ends_with(".wgsl") { read(&src.source_path(e.span.file).with_file_name(&t), e)? } else { t })) }
            ExprKind::Num { value, .. } if value.fract() == 0.0 => Ok(Fragment::Text((*value as i64).to_string())),
            ExprKind::Num { value, .. } => Ok(Fragment::Text(format!("{value:?}"))),
            ExprKind::Unary(UnOp::Neg, inner) if matches!(inner.kind, ExprKind::Num { .. }) => {
                let ExprKind::Num { value, .. } = inner.kind else { unreachable!() };
                Ok(Fragment::Text(if value.fract() == 0.0 { format!("-{}", value as i64) } else { format!("-{value:?}") }))
            }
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
                Self::value(p, src, cases.arms(&then.value).find(|((k, _), _)| *k as f64 == number).map_or(otherwise.value.as_ref(), |(_, v)| v), facts)
            }
            ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::Bool(_) | ExprKind::Member(..) | ExprKind::Index(..) | ExprKind::Call { .. } | ExprKind::Ctor { .. } | ExprKind::Binary(..) | ExprKind::Unary(..) => Err(bad("this is not a hole value".into())),
        }
    }

    fn truth(e: &Expr, facts: &Facts<'_>) -> Res<bool> {
        let bad = || Diag::new(Code::E520, e.span, "a hole condition compares a frame fact", "write `drawn == 1`, `edges == taps`, `aov != beauty` or `paper`, joined by && and ||");
        match &e.kind {
            ExprKind::Binary(BinOp::And, a, b) => Ok(Self::truth(a, facts)? & Self::truth(b, facts)?),
            ExprKind::Binary(BinOp::Or, a, b) => Ok(Self::truth(a, facts)? | Self::truth(b, facts)?),
            ExprKind::Binary(op @ (BinOp::Eq | BinOp::Ne), a, b) => Ok(equal(a, b, facts)? == (*op == BinOp::Eq)),
            ExprKind::Unary(UnOp::Not, a) => Ok(!Self::truth(a, facts)?),
            ExprKind::Bool(b) => Ok(*b),
            ExprKind::Name(n) => match fact(n, facts) { Some(Fact::Paper(f)) => Ok(f.is_some()), Some(Fact::Drawn(_) | Fact::Edges(_) | Fact::Aov(_)) | None => Err(bad()) },
            ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::If { .. } | ExprKind::Num { .. } | ExprKind::String(_) | ExprKind::Member(..) | ExprKind::Index(..) | ExprKind::Call { .. } | ExprKind::Ctor { .. } | ExprKind::Binary(..) | ExprKind::Unary(..) => Err(bad()),
        }
    }

    pub(crate) fn lowered(&self, module: &ShaderModule, index: usize) -> Res<AuthoredPass> {
        self.check_det_cached_clock(module)?;
        let (run, repeat, bindings, named_bindings, _) = self.lower_form(&self.form, module, None)?;
        let targets = self.named.values().filter_map(|&(n, k)| if let Resource::Target(t) = k { Some((n.to_owned(), t)) } else { None }).collect();
        Ok(AuthoredPass {
            label: self.decl.label.name.clone(),
            module: index,
            run,
            repeat,
            bindings,
            named_bindings,
            targets,
            views: self.views.clone(),
            trigger: self.trigger.clone(),
            dirty_tables: self.dirty_tables.clone(),
            determinism: self.decl.determinism,
            tiers: Vec::new(),
            repeat_group: self.repeat_group.clone(),
        })
    }

    pub(crate) fn lowered_tiered(&self, modules: &[(usize, &ShaderModule)]) -> Res<AuthoredPass> {
        let mut authored_tiers = Vec::with_capacity(self.tiers.len());
        for (tier, &(idx, module)) in self.tiers.iter().zip(modules) {
            self.check_det_cached_clock(module)?;
            let (run, repeat, bindings, named_bindings, shmem) = self.lower_form(&tier.form, module, Some(tier.requires.gpu_features()))?;
            authored_tiers.push(AuthoredTier {
                is_default: tier.is_default,
                module: idx,
                required_features: tier.requires.gpu_features(),
                min_workgroup_storage: tier.requires.shmem_bytes.max(shmem),
                min_storage_binding: tier.requires.storage_binding_bytes,
                subgroup_size_range: tier.requires.subgroup_size_range,
                run,
                repeat,
                bindings,
                named_bindings,
            });
        }
        let default_tier = authored_tiers.iter().find(|t| t.is_default).unwrap_or(&authored_tiers[0]).clone();
        let targets = self.named.values().filter_map(|&(n, k)| if let Resource::Target(t) = k { Some((n.to_owned(), t)) } else { None }).collect();
        Ok(AuthoredPass {
            label: self.decl.label.name.clone(),
            module: default_tier.module,
            run: default_tier.run,
            repeat: default_tier.repeat,
            bindings: default_tier.bindings,
            named_bindings: default_tier.named_bindings,
            targets,
            views: self.views.clone(),
            trigger: self.trigger.clone(),
            dirty_tables: self.dirty_tables.clone(),
            determinism: self.decl.determinism,
            tiers: authored_tiers,
            repeat_group: self.repeat_group.clone(),
        })
    }

    fn check_det_cached_clock(&self, module: &ShaderModule) -> Res<()> {
        let is_cached = matches!(self.trigger, Some(PassTrigger::Load | PassTrigger::Dirty { .. }));
        if is_cached && self.decl.is_det() && wgsl_reads_frame_clock(&module.wgsl) {
            return fail(
                Code::E504, self.decl.label.span,
                format!("Det pass `{}` with `on load`/`on dirty` reads `time`/`frame_idx`", self.decl.label.name),
                "remove `time`/`frame_idx` read, mark the pass `nondet`, or run it every frame",
            );
        }
        Ok(())
    }

    #[allow(clippy::type_complexity)]
    fn lower_form(
        &self,
        form: &Form,
        module: &ShaderModule,
        tier_features: Option<GpuFeatures>,
    ) -> Res<(AuthoredRun, u32, Vec<(u32, u32, FrameView)>, Vec<(u32, u32, String)>, u32)> {
        let (label, ir, mut entries) = (&self.decl.label.name, &module.naga, vec![]);
        let entry = |name: &str, stage: naga::ShaderStage| ir.entry_points.iter().enumerate().find(|(_, e)| e.name == name && e.stage == stage)
            .ok_or_else(|| self.error(format!("the template has no {stage:?} entry `{name}`"), "name an entry the template declares"));
        let (run, repeat) = match form {
            Form::Compute { entry: name, extent, repeat } => {
                let (i, ep) = entry(name, naga::ShaderStage::Compute)?;
                entries.push(i);
                let [x, y, _] = ep.workgroup_size;
                let ext = match extent {
                    ExtentSpec::Groups(g) => Extent::Groups(*g),
                    ExtentSpec::Instances => Extent::Instances { width: x },
                    ExtentSpec::Pixels => Extent::Pixels { tile: [x, y] },
                    ExtentSpec::Target(n) => Extent::Target { name: n.clone(), tile: [x, y] },
                    ExtentSpec::Indirect { table, offset_bytes } => Extent::Indirect { table: table.clone(), offset_bytes: *offset_bytes },
                };
                (AuthoredRun::Compute { entry: name.clone(), extent: ext }, *repeat)
            }
            Form::FullScreen { vertex, fragment, targets } => {
                entries.extend([entry(vertex, naga::ShaderStage::Vertex)?.0, entry(fragment, naga::ShaderStage::Fragment)?.0]);
                (AuthoredRun::FullScreen { vertex: vertex.clone(), fragment: fragment.clone(), targets: targets.clone() }, 1)
            }
        };
        let caps = tier_features.map_or_else(naga::valid::Capabilities::all, naga_capabilities);
        let usage = if self.named.is_empty() && !matches!(&run, AuthoredRun::FullScreen { targets: Some(_), .. }) && tier_features.is_none() {
            None
        } else {
            Some(naga::valid::Validator::new(naga::valid::ValidationFlags::all(), caps).validate(ir).map_err(|e| self.error(e.to_string(), "correct the WGSL module"))?)
        };
        let shmem = usage.as_ref().map_or(0, |info| {
            entries.iter().map(|&i| entry_workgroup_bytes(ir, info, i)).max().unwrap_or(0)
        });
        let (mut bindings, mut named_bindings) = (vec![], vec![]);
        for (handle, global) in ir.global_variables.iter() {
            let Some(binding) = &global.binding else { continue };
            if binding.group == 0 || usage.as_ref().is_some_and(|info| entries.iter().all(|&i| info.get_entry_point(i)[handle].is_empty())) { continue; }
            let name = global.name.as_deref().unwrap_or_default();
            if let Some(&(resource, kind)) = self.named.get(name) {
                let is_ping_pong_target = matches!(kind, Resource::Target(t) if t.ping_pong);
                if !is_ping_pong_target && matches!(&run, AuthoredRun::FullScreen { targets: Some(t), .. } if t.colors.iter().any(|n| n == resource) || t.depth.as_deref() == Some(resource)) {
                    return Err(self.error(format!("draw binds its own attachment `{resource}`"), "bind an image produced by another pass"));
                }
                let writes = match resource_access(ir, name, resource, kind, global.space, &ir.types[global.ty].inner) {
                    Ok(w) => w,
                    Err(msg) => return Err(self.error(msg, "align the WGSL struct layout (std430 padding/alignment) or match the image format and samples")),
                };
                if !if writes { self.writes.contains(&resource) } else { self.reads.contains(&resource) } {
                    return Err(self.error(format!("WGSL binding `{name}` requires `{resource}` in {}", if writes { "writes" } else { "reads" }), "declare the resource access on the pass"));
                }
                named_bindings.push((binding.group, binding.binding, resource.to_owned()));
                continue;
            }
            let (view, store, writes) = FrameView::stock(name).ok_or_else(|| self.error(format!("`{label}` binds `{name}`, which is not a frame resource"), "name a resource listed in the pass or use a stock frame binding"))?;
            let (listed, list, store) = match store {
                ViewStore::Kinds => (self.reads_kinds, "reads", "the drawn kinds"),
                ViewStore::Named(s) => (self.writes.contains(&s) || !writes && self.reads.contains(&s), if writes { "writes" } else { "reads" }, s),
            };
            if !listed { return Err(self.error(format!("`{label}` binds `{name}` of {store}"), format!("list {store} in `{list}`"))); }
            bindings.push((binding.group, binding.binding, view));
        }
        if self.writes.contains(&"TileLists") && !matches!(&run, AuthoredRun::Compute { extent: Extent::Pixels { tile }, .. } if *tile == [abi::TILE; 2]) {
            return Err(self.error(format!("TileLists holds {0}x{0} tiles", abi::TILE), format!("dispatch `{label}` over Pixels with @workgroup_size({0}, {0})", abi::TILE)));
        }
        Ok((run, repeat, bindings, named_bindings, shmem))
    }
}

fn resource_access(
    ir: &naga::Module,
    binding_name: &str,
    resource_name: &str,
    resource: Resource,
    space: naga::AddressSpace,
    ty: &naga::TypeInner,
) -> Result<bool, String> {
    use naga::{AddressSpace, ImageClass, ImageDimension, ScalarKind, StorageAccess, StorageFormat, TypeInner};
    let wrong = || format!("WGSL binding `{binding_name}` has the wrong type for `{resource_name}`");
    match resource {
        Resource::Table(row) => {
            if let (AddressSpace::Storage { access }, TypeInner::Array { base, stride, .. }) = (space, ty) {
                if *stride != row {
                    return Err(format_stride_mismatch(ir, *base, binding_name, resource_name, *stride, row));
                }
                Ok(access.intersects(StorageAccess::STORE | StorageAccess::ATOMIC))
            } else if matches!((space, ty), (AddressSpace::Handle, TypeInner::AccelerationStructure { .. })) {
                Ok(false)
            } else {
                Err(wrong())
            }
        }
        Resource::Bake => {
            if matches!((space, ty), (AddressSpace::Handle, TypeInner::Image { class: ImageClass::Sampled { kind: ScalarKind::Float, multi: false }, .. })) {
                Ok(false)
            } else {
                Err(wrong())
            }
        }
        Resource::Target(target) => {
            let (AddressSpace::Handle, TypeInner::Image { dim: ImageDimension::D2, arrayed: false, class }) = (space, ty) else { return Err(wrong()); };
            let multi = target.samples > 1;
            if matches!((target.format, *class), (ImageFormat::Depth32Float, ImageClass::Depth { multi: a }) | (ImageFormat::Rg32Uint, ImageClass::Sampled { kind: ScalarKind::Uint, multi: a })
                | (ImageFormat::Rgba16Float | ImageFormat::Rgba32Float, ImageClass::Sampled { kind: ScalarKind::Float, multi: a }) if multi == a) {
                Ok(false)
            } else if let (ImageFormat::Rgba16Float, ImageClass::Storage { format: StorageFormat::Rgba16Float, access }) | (ImageFormat::Rgba32Float, ImageClass::Storage { format: StorageFormat::Rgba32Float, access }) = (target.format, *class) && !multi {
                Ok(access.intersects(StorageAccess::STORE | StorageAccess::ATOMIC))
            } else {
                Err(wrong())
            }
        }
    }
}

fn fact<'p>(name: &str, facts: &Facts<'p>) -> Option<Fact<'p>> {
    Some(match name {
        "drawn" => Fact::Drawn(facts.drawn),
        "edges" => Fact::Edges(match facts.edges { Visibility::Center => "none", Visibility::SubpixelEdges => "taps", Visibility::Coverage => "coverage" }),
        "aov" => Fact::Aov(match facts.aov { Aov::Beauty => "beauty", Aov::Albedo => "albedo", Aov::Normal => "normal", Aov::Depth => "depth", Aov::Id => "id", Aov::SdfSteps => "sdf_steps", Aov::LipschitzRatio => "lipschitz_ratio", Aov::Overdraw => "overdraw" }),
        "paper" => Fact::Paper(facts.paper),
        _ => return None,
    })
}

fn equal(a: &Expr, b: &Expr, facts: &Facts<'_>) -> Res<bool> {
    let (subject, other) = match (expr_name(a).and_then(|n| fact(n, facts)), expr_name(b).and_then(|n| fact(n, facts))) {
        (Some(f), None) => (f, b), (None, Some(f)) => (f, a),
        (Some(_), Some(_)) | (None, None) => return fail(Code::E520, a.span, "compare a frame fact with a value", "write `drawn == 1`, `edges == taps` or `aov != beauty`"),
    };
    let word = |allowed: &[&str], what: &str| match expr_name(other) {
        Some(w) if allowed.contains(&w) => Ok(w),
        Some(_) | None => fail(Code::E520, other.span, format!("`{what}` is one of {}", allowed.join(", ")), "compare with one of those words"),
    };
    match subject {
        Fact::Drawn(n) => if let ExprKind::Num { value, .. } = &other.kind { Ok(f64::from(n) == *value) } else { fail(Code::E520, other.span, "`drawn` is a count", "compare it with a number") },
        Fact::Edges(v) => Ok(word(&EDGES, "edges")? == v),
        Fact::Aov(v) => Ok(word(&AOVS, "aov")? == v),
        Fact::Paper(_) => fail(Code::E520, other.span, "`paper` is tested, not compared", "write `paper` or `!paper`"),
    }
}
