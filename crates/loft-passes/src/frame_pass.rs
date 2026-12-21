//! Frame passes a schedule writes: a WGSL template whose holes the schedule fills, bound to the frame's stores by name.
use crate::{AuthoredCompute, Prog, authored_compute::{compute_extent, compute_repeat, eval_resource_views, lower_trigger, parse_indirect_extent}, emit, fail, legacy_holes, naga_fuse::{self, FuseBarrier, FuseCostBudget, FuseDomain, FuseNode, FusePolicy, FuseStageKind, FusedDispatchKind, FusedGroup}, naga_link::{self, LinkInput, LinkOptions}, program::{AuthoredPass, AuthoredRun, AuthoredTier, DrawTargets, Extent, FrameView, RepeatGroupInfo, ShaderModule, ViewSpec, ViewStore, abi}, shader::{entry_workgroup_bytes, format_stride_mismatch, naga_capabilities, naga_reads_frame_clock}, source::Graph};
use emit::{Aov, shade_tiles::Visibility};
use loft_check::check::Target;
use loft_ir::{Code, Diag, GpuFeatures, ImageFormat, Res, execution::{BlendMode, CullMode, PassTrigger}};
use loft_parse::ast::*;
use std::{collections::{BTreeMap, BTreeSet}, path::{Path, PathBuf}};

pub(crate) fn stock_store(name: &str) -> bool {
    matches!(name, "FrameUniform" | "CameraSlot" | "IndirectBuf" | "Vis64" | "DepthBuf" | "ShadowMap" | "TileLists" | "ColorHdr" | "Swapchain" | "RowTables" | "LutTables" | "PoseBuf" | "VerdictBuf")
}
const EDGES: [&str; 3] = ["none", "taps", "coverage"];
const AOVS: [&str; 8] = ["beauty", "albedo", "normal", "depth", "id", "sdf_steps", "lipschitz_ratio", "overdraw"];

#[derive(Clone)]
enum PassSource<'a> {
    Template(PathBuf),
    WgslUse {
        primary: &'a WgslUse,
        secondary: Option<&'a WgslUse>,
        overrides: BTreeMap<String, f64>,
    },
}

pub(crate) struct FrameTier<'a> { pub(crate) is_default: bool, pub(crate) requires: TierRequirements, source: PassSource<'a>, form: Form, holes: Vec<(String, &'a Expr)> }

pub(crate) struct FramePass<'a> {
    pub(crate) decl: &'a PassDecl, source: PassSource<'a>, form: Form, holes: Vec<(String, &'a Expr)>,
    pub(crate) tiers: Vec<FrameTier<'a>>, pub(crate) reads: Vec<&'a str>, pub(crate) writes: Vec<&'a str>,
    named: BTreeMap<String, (&'a str, Resource)>, stock_aliases: BTreeMap<String, &'a str>, pub(crate) kinds: Vec<&'a str>, pub(crate) reads_kinds: bool,
    pub(crate) views: Vec<ViewSpec>, pub(crate) trigger: Option<PassTrigger>,
    pub(crate) dirty_tables: Vec<String>, pub(crate) repeat_group: Option<RepeatGroupInfo>,
}

type ClassifiedBody<'a> = (PassSource<'a>, Form, Vec<(String, &'a Expr)>);

#[derive(Clone, Copy)]
enum Resource { Target(Target), Table(u32), Input(Input) }

#[derive(Clone, Copy)]
pub(crate) enum Input { Texture, Sampler { repeat: bool } }

impl Input {
    pub(crate) fn parse(decl: &PassDecl) -> Res<(&str, Self)> {
        let bad = || Diag::new(Code::E003, decl.verb.span, "invalid frame input", "write texture(Name) or sampler(Name, address: repeat|clamp)");
        let [Arg { name: None, value }, rest @ ..] = decl.args.as_slice() else { return Err(bad()) };
        let name = expr_name(value).ok_or_else(bad)?;
        if !decl.body.is_empty() { return Err(bad()); }
        let kind = match (decl.verb.name.as_str(), rest) {
            ("texture", []) => Self::Texture,
            ("sampler", [Arg { name: Some(key), value }]) if key.name == "address" => Self::Sampler {
                repeat: match expr_name(value) { Some("repeat") => true, Some("clamp") => false, _ => return Err(bad()) },
            },
            _ => return Err(bad()),
        };
        Ok((name, kind))
    }
}

#[derive(Clone)]
enum Form { Compute { entry: String, extent: ExtentSpec, repeat: u32 }, FullScreen { vertex: String, fragment: String, targets: Option<DrawTargets> } }
#[derive(Clone)]
enum ExtentSpec { Groups([u32; 3]), Instances, Pixels, Target(String), Indirect { table: String, offset_bytes: u32 } }

pub(crate) struct Facts<'p> { pub(crate) drawn: u32, pub(crate) edges: Visibility, pub(crate) aov: Aov, pub(crate) paper: Option<&'p str> }
enum Fact<'p> { Drawn(u32), Edges(&'static str), Aov(&'static str), Paper(Option<&'p str>) }
enum Fragment<'p> { Text(String), Function(&'p str) }

fn literal(e: &Expr) -> Res<String> {
    let ExprKind::String(text) = &e.kind else { return fail(Code::E003, e.span, "expected a quoted string", "quote the file or entry name"); };
    serde_json::from_str(text).map_err(|err| Diag::new(Code::E003, e.span, format!("invalid string literal: {err}"), "write a quoted string"))
}
fn read(src: &Graph, path: &Path, at: &Expr) -> Res<String> { src.read_asset(path).map_err(|err| Diag::new(Code::E011, at.span, format!("{}: {err}", path.display()), "name a WGSL file next to the schedule")) }
fn expr_name(e: &Expr) -> Option<&str> { if let ExprKind::Name(n) = &e.kind { Some(n.as_str()) } else { None } }
fn body_draws(body: &Block) -> bool { matches!(body.stmts.as_slice(), [Stmt::Expr(Expr { kind: ExprKind::Call { callee, .. }, .. })] if callee.name == "draw") }

fn collect_expr_holes(src: &Graph, e: &Expr, out: &mut BTreeSet<String>) -> Res<()> {
    match &e.kind {
        ExprKind::String(_) => {
            let t = literal(e)?;
            if t.ends_with(".wgsl") && let Ok(text) = src.read_asset(&src.source_path(e.span.file).with_file_name(&t)) { legacy_holes::scan_holes(&text, out); }
            else { legacy_holes::scan_holes(&t, out); }
        }
        ExprKind::If { then, otherwise, cases: None, .. } => { collect_expr_holes(src, &then.value, out)?; collect_expr_holes(src, &otherwise.value, out)?; }
        ExprKind::If { then, otherwise, cases: Some(cases), .. } => { for (_, v) in cases.arms(&then.value) { collect_expr_holes(src, v, out)?; } collect_expr_holes(src, &otherwise.value, out)?; }
        ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::Name(_) | ExprKind::Member(..) | ExprKind::Index(..) | ExprKind::Call { .. } | ExprKind::Ctor { .. } | ExprKind::Binary(..) | ExprKind::Unary(..) => {}
    }
    Ok(())
}

impl<'a> FramePass<'a> {
    pub(crate) fn draws(resources: &PassResources) -> bool { body_draws(&resources.body) || resources.tiers.iter().any(|t| body_draws(&t.body)) }

    pub(crate) fn classify(p: &Prog<'a>, types: &mut Vec<Ty>, src: &Graph, overrides: &[(String, f64)], decl: &'a PassDecl, resources: &'a PassResources, compute: &AuthoredCompute) -> Res<Option<Self>> {
        let (kinds_named, names) = (|n: &str| crate::kinds_named(p, n), || resources.reads.iter().chain(&resources.writes));
        if !Self::draws(resources) && !names().any(|n| compute.inputs.contains_key(&n.name) || stock_store(&n.name) || kinds_named(&n.name).is_some() || p.targets.contains_key(n.name.as_str())) { return Ok(None); }
        let (named, stock_aliases) = collect_resource_bindings(p, src, resources, compute)?;
        let err = |msg: String, fix: &str| Diag::new(Code::E520, decl.label.span, msg, fix);
        let (mut reads, mut kinds, mut reads_kinds) = (vec![], vec![], false);
        for n in &resources.reads {
            match kinds_named(&n.name).filter(|_| !compute.tables.contains_key(&n.name)) {
                Some(found) => { kinds.extend(found); reads_kinds = true; }
                None => reads.push(n.name.as_str()),
            }
        }
        let writes: Vec<&str> = resources.writes.iter().map(|n| n.name.as_str()).collect();
        if writes.iter().any(|&w| kinds_named(w).is_some() && !compute.tables.contains_key(w)) { return Err(err("a frame pass cannot write a kind's rows".into(), "write rows with a law")); }
        // Repeats classify their children directly, so check imported inputs here too.
        if let Some(n) = resources.writes.iter().find(|n| compute.inputs.contains_key(&n.name)) {
            return fail(Code::E520, n.span, format!("frame input {} is read-only", n.name), "write a target instead");
        }
        if writes.iter().any(|&w| p.bakes.contains_key(w)) { return Err(err("a frame pass cannot write a baked image".into(), "write the bake through its initializer")); }
        let views = eval_resource_views(p, types, overrides, resources, &compute.tables, &compute.bundle.tables)?;
        let (trigger, dirty_tables) = decl.effective_trigger().map(|t| lower_trigger(p, types, overrides, &t, &compute.tables)).transpose()?.map_or((None, Vec::new()), |(t, d)| (Some(t), d));
        let mut tiers = Vec::new();
        let (source, form, holes) = if !resources.tiers.is_empty() {
            for tier in &resources.tiers {
                let (source, form, holes) = Self::classify_body(p, types, src, overrides, decl, &tier.body, &reads, &writes, compute)?;
                tiers.push(FrameTier { is_default: tier.is_default, requires: tier.requires.clone(), source, form, holes });
            }
            let def = tiers.iter().find(|t| t.is_default).unwrap_or(&tiers[0]);
            (def.source.clone(), def.form.clone(), def.holes.clone())
        } else {
            Self::classify_body(p, types, src, overrides, decl, &resources.body, &reads, &writes, compute)?
        };
        Ok(Some(Self { decl, source, form, holes, tiers, reads, writes, named, stock_aliases, kinds, reads_kinds, views, trigger, dirty_tables, repeat_group: None }))
    }

    #[allow(clippy::too_many_arguments)]
    fn classify_body(p: &Prog<'a>, types: &mut Vec<Ty>, src: &Graph, overrides: &[(String, f64)], decl: &'a PassDecl, body: &'a Block, reads: &[&'a str], writes: &[&'a str], compute: &AuthoredCompute) -> Res<ClassifiedBody<'a>> {
        let err = |msg: String, fix: &str| Diag::new(Code::E520, decl.label.span, msg, fix);
        let [Stmt::Expr(Expr { kind: ExprKind::Call { callee, args }, .. })] = body.stmts.as_slice() else {
            return Err(err("a frame pass body is one dispatch(...) or draw(...) call".into(), "write dispatch(alias::entry, extent) or draw(alias::vs, alias::fs, ...)"));
        };
        let (positional, mut holes, mut raw_named, mut cull, mut blend, mut vertices, mut repeat) = (args.iter().filter(|a| a.name.is_none()).map(|a| &a.value).collect::<Vec<_>>(), Vec::<(String, &'a Expr)>::new(), Vec::<(&'a str, &'a Expr)>::new(), None, None, None, None);
        for arg in args {
            let Some(name) = &arg.name else { continue };
            if callee.name == "dispatch" && name.name == "repeat" {
                if repeat.replace(compute_repeat(p, types, overrides, &arg.value)?).is_some() { return Err(err("repeat is specified twice".into(), "specify repeat once")); }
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
                        Rv::U(n) if n > 0 => n, Rv::I(n) if n > 0 => n as u32,
                        Rv::F(n) if n.fract() == 0.0 && (1.0..=f64::from(u32::MAX)).contains(&f64::from(n)) => n as u32,
                        Rv::U(_) | Rv::I(_) | Rv::F(_) | Rv::V(_) | Rv::B(_) | Rv::X(_) => return Err(err("invalid draw vertex count".into(), "use a positive integer expression for vertices")),
                    };
                    if vertices.replace(n).is_some() { return Err(err("vertices is specified twice".into(), "specify vertices once")); }
                    continue;
                }
            }
            let key = name.name.to_ascii_uppercase();
            if holes.iter().any(|(k, _)| *k == key) { return fail(Code::E520, name.span, format!("hole `{}` is filled twice", name.name), "fill each hole once"); }
            holes.push((key, &arg.value));
            raw_named.push((name.name.as_str(), &arg.value));
        }
        let parse_extent = |types: &mut Vec<Ty>, extent: &Expr| -> Res<ExtentSpec> {
            if let Some((table, _, offset_bytes)) = parse_indirect_extent(p, types, overrides, extent, &compute.tables, &compute.bundle.tables)? {
                Ok(ExtentSpec::Indirect { table, offset_bytes })
            } else {
                Ok(match expr_name(extent).unwrap_or("") {
                    "Instances" => ExtentSpec::Instances, "Pixels" => ExtentSpec::Pixels,
                    name if p.targets.contains_key(name) => {
                        if !reads.contains(&name) && !writes.contains(&name) { return Err(err(format!("dispatch extent target {name} is absent from the pass"), "list the target in reads or writes")); }
                        ExtentSpec::Target(name.to_owned())
                    }
                    _ => ExtentSpec::Groups(compute_extent(p, types, overrides, extent)?),
                })
            }
        };
        let parse_draw_targets = || -> Res<Option<DrawTargets>> {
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
            Ok((!matches!(colors.as_slice(), [c] if c == "Swapchain") || depth.is_some() || raster.is_some() || vertices.is_some()).then_some(DrawTargets { colors, depth, raster, vertices }))
        };
        match (callee.name.as_str(), positional.as_slice()) {
            ("dispatch", [entry_ref, extent]) => {
                let (primary, entry) = resolve_wgsl_entry(p, entry_ref)?;
                let mut ov_map = BTreeMap::new();
                merge_overrides(p, types, overrides, &primary.overrides, &mut ov_map)?;
                for (k, v) in raw_named { ov_map.insert(k.to_owned(), naga_link::eval_override_f64(p, types, overrides, v)?); }
                Ok((PassSource::WgslUse { primary, secondary: None, overrides: ov_map }, Form::Compute { entry, extent: parse_extent(types, extent)?, repeat: repeat.unwrap_or(1) }, vec![]))
            }
            ("draw", [vs_ref, fs_ref]) => {
                let ((primary, vertex), (fs_use, fragment)) = (resolve_wgsl_entry(p, vs_ref)?, resolve_wgsl_entry(p, fs_ref)?);
                let secondary = (primary.alias.name != fs_use.alias.name).then_some(fs_use);
                let mut ov_map = BTreeMap::new();
                merge_overrides(p, types, overrides, &primary.overrides, &mut ov_map)?;
                if let Some(sec) = secondary { merge_overrides(p, types, overrides, &sec.overrides, &mut ov_map)?; }
                for (k, v) in raw_named { ov_map.insert(k.to_owned(), naga_link::eval_override_f64(p, types, overrides, v)?); }
                Ok((PassSource::WgslUse { primary, secondary, overrides: ov_map }, Form::FullScreen { vertex, fragment, targets: parse_draw_targets()? }, vec![]))
            }
            ("dispatch", [file, entry, extent]) => {
                let extent = parse_extent(types, extent)?;
                Ok((PassSource::Template(src.source_path(file.span.file).with_file_name(literal(file)?)), Form::Compute { entry: literal(entry)?, extent, repeat: repeat.unwrap_or(1) }, holes))
            }
            ("draw", [file, vertex, fragment]) => {
                let targets = parse_draw_targets()?;
                Ok((PassSource::Template(src.source_path(file.span.file).with_file_name(literal(file)?)), Form::FullScreen { vertex: literal(vertex)?, fragment: literal(fragment)?, targets }, holes))
            }
            _ => Err(err(format!("`{}` with {} positional arguments in a frame pass", callee.name, positional.len()), "write dispatch(alias::entry, extent) or draw(alias::vs, alias::fs, ...)")),
        }
    }

    pub(crate) fn sky<'p>(&self, p: &Prog<'p>) -> Option<&'p str> {
        if !matches!(&self.form, Form::FullScreen { targets, .. } if targets.as_ref().is_none_or(|t| t.colors.iter().any(|n| n == "Swapchain"))) { return None; }
        p.fns.get_key_value(expr_name(self.holes.iter().find(|(k, _)| k == "SKY")?.1)?).map(|(&k, _)| k)
    }

    fn error(&self, msg: String, fix: impl Into<String>) -> Diag { Diag::new(Code::E520, self.decl.label.span, msg, fix) }
    pub(crate) fn module<'p>(&self, p: &Prog<'p>, types: &[Ty], src: &Graph, facts: &Facts<'p>) -> Res<String> {
        self.expand_source(&self.source, &self.form, &self.holes, GpuFeatures::empty(), p, types, src, facts)
    }

    pub(crate) fn tier_modules<'p>(&self, p: &Prog<'p>, types: &[Ty], src: &Graph, facts: &Facts<'p>) -> Res<Vec<(String, GpuFeatures, String)>> {
        self.tiers.iter().enumerate().map(|(i, t)| Ok((format!("{}__tier{i}", self.decl.label.name), t.requires.gpu_features(), self.expand_source(&t.source, &t.form, &t.holes, t.requires.gpu_features(), p, types, src, facts)?))).collect()
    }

    #[allow(clippy::too_many_arguments)]
    fn expand_source<'p>(&self, source: &PassSource<'a>, form: &Form, holes: &[(String, &Expr)], tier_features: GpuFeatures, p: &Prog<'p>, types: &[Ty], src: &Graph, facts: &Facts<'p>) -> Res<String> {
        match source {
            PassSource::Template(path) => self.expand_template(path, holes, p, types, src, facts),
            PassSource::WgslUse { primary, secondary, overrides } => {
                let (p_path, p_subs) = wgsl_use_paths(src, primary);
                let link_one = |path: PathBuf, substitutions, retain_entries, ovs, compact| naga_link::link_wgsl_from_graph(&path, src, &LinkOptions { substitutions, overrides: ovs, retain_entries, features: tier_features, compact, rebind_loft_groups: false });
                let linked = match (secondary, form) {
                    (Some(sec), Form::FullScreen { vertex, fragment, .. }) => {
                        let (s_path, s_subs) = wgsl_use_paths(src, sec);
                        let (a, b) = (link_one(p_path, p_subs, vec![vertex.clone()], BTreeMap::new(), false)?, link_one(s_path, s_subs, vec![fragment.clone()], BTreeMap::new(), false)?);
                        let inputs = [LinkInput { prefix: "vs", module: &a.module, file_id: None, span_table: None, call_site: None, pinned_structs: Vec::new() }, LinkInput { prefix: "fs", module: &b.module, file_id: None, span_table: None, call_site: None, pinned_structs: Vec::new() }];
                        naga_link::link_modules(&inputs, src, &LinkOptions { overrides: overrides.clone(), features: tier_features, compact: true, ..Default::default() })?
                    }
                    (None, Form::FullScreen { vertex, fragment, .. }) => link_one(p_path, p_subs, vec![vertex.clone(), fragment.clone()], overrides.clone(), true)?,
                    (Some(_) | None, Form::Compute { entry, .. }) => link_one(p_path, p_subs, vec![entry.clone()], overrides.clone(), true)?,
                };
                Ok(linked.wgsl)
            }
        }
    }

    fn expand_template<'p>(&self, template_path: &Path, holes: &[(String, &Expr)], p: &Prog<'p>, types: &[Ty], src: &Graph, facts: &Facts<'p>) -> Res<String> {
        let (mut roots, mut values) = (vec![], BTreeMap::new());
        for (key, e) in holes {
            let text = match Self::value(p, src, e, facts)? { Fragment::Text(t) => t, Fragment::Function(f) => { if !roots.contains(&f) { roots.push(f); } emit::fn_symbol(f) } };
            values.insert(key.as_str(), text);
        }
        let template = src.read_asset(template_path).map_err(|err| self.error(format!("{}: {err}", template_path.display()), "name a WGSL template next to the schedule"))?;
        let mut template_holes = BTreeSet::new();
        legacy_holes::scan_holes(&template, &mut template_holes);
        if std::env::var_os("LOFT_FORBID_HOLES").is_some() && !template_holes.is_empty() {
            legacy_holes::check_forbid_holes(&template, &template_path.display().to_string(), self.decl.label.span)?;
        }
        for _ in 0..=legacy_holes::MAX_NESTING {
            let before = template_holes.len();
            for (key, e) in holes { if template_holes.contains(key) { collect_expr_holes(src, e, &mut template_holes)?; } }
            if template_holes.len() == before { break; }
        }
        let (mut out, mut used_keys) = (String::with_capacity(template.len()), BTreeSet::new());
        legacy_holes::fill(&template, &values, 0, &self.decl.label.name, self.decl.label.span, &mut out, &mut used_keys)?;
        // Resolving the presentation schedule consumes its sky callback even
        // when an earlier atmosphere pass has already shaded the background.
        if std::ptr::eq(holes, self.holes.as_slice()) && self.sky(p).is_some() {
            used_keys.insert("SKY".into());
        }
        let unused_args: Vec<&str> = holes.iter().map(|(k, _)| k.as_str()).filter(|k| !used_keys.contains(*k) && !template_holes.contains(*k) && !values.get(*k).is_some_and(String::is_empty)).collect();
        if !unused_args.is_empty() {
            let known: Vec<&str> = template_holes.iter().map(String::as_str).collect();
            let rm = unused_args.iter().map(|k| k.to_ascii_lowercase()).collect::<Vec<_>>().join(", ");
            return Err(self.error(format!("E520_UNUSED_HOLE in `{}`: unused_args={unused_args:?}, template_holes={known:?}", self.decl.label.name), format!("remove unused hole argument(s) `{rm}` or add {{{{...}}}} placeholders to `{}`", template_path.display())));
        }
        Ok(emit::template_module(p, types, &roots, &out))
    }

    fn value<'p>(p: &Prog<'p>, src: &Graph, e: &Expr, facts: &Facts<'p>) -> Res<Fragment<'p>> {
        let bad = |msg: String| Diag::new(Code::E520, e.span, msg, "fill a hole with WGSL text, a `.wgsl` fragment, a number, a library fn, or `if` over drawn, edges, aov and paper");
        match &e.kind {
            ExprKind::String(_) => { let t = literal(e)?; Ok(Fragment::Text(if t.ends_with(".wgsl") { read(src, &src.source_path(e.span.file).with_file_name(&t), e)? } else { t })) }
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
            ExprKind::Binary(BinOp::And, a, b) => Ok(Self::truth(a, facts)? && Self::truth(b, facts)?),
            ExprKind::Binary(BinOp::Or, a, b) => Ok(Self::truth(a, facts)? || Self::truth(b, facts)?),
            ExprKind::Binary(op @ (BinOp::Eq | BinOp::Ne), a, b) => Ok(equal(a, b, facts)? == (*op == BinOp::Eq)),
            ExprKind::Unary(UnOp::Not, a) => Ok(!Self::truth(a, facts)?),
            ExprKind::Bool(b) => Ok(*b),
            ExprKind::Name(n) => match fact(n, facts) { Some(Fact::Paper(f)) => Ok(f.is_some()), Some(Fact::Drawn(_) | Fact::Edges(_) | Fact::Aov(_)) | None => Err(bad()) },
            ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::If { .. } | ExprKind::Num { .. } | ExprKind::String(_) | ExprKind::Member(..) | ExprKind::Index(..) | ExprKind::Call { .. } | ExprKind::Ctor { .. } | ExprKind::Binary(..) | ExprKind::Unary(..) => Err(bad()),
        }
    }

    fn make_authored(&self, module: usize, run: AuthoredRun, repeat: u32, bindings: Vec<(u32, u32, FrameView)>, named_bindings: Vec<(u32, u32, String)>, tiers: Vec<AuthoredTier>) -> AuthoredPass {
        let targets = self.named.values().filter_map(|&(n, k)| if let Resource::Target(t) = k { Some((n.to_owned(), t)) } else { None }).collect();
        AuthoredPass {
            label: self.decl.label.name.clone(), module, run, repeat, bindings, named_bindings, targets,
            views: self.views.clone(), trigger: self.trigger.clone(), dirty_tables: self.dirty_tables.clone(),
            determinism: self.decl.determinism, tiers, repeat_group: self.repeat_group.clone(),
        }
    }

    pub(crate) fn lowered(&self, module: &ShaderModule, index: usize) -> Res<AuthoredPass> {
        let (run, repeat, bindings, named_bindings, _, _) = self.lower_form(&self.form, module, None)?;
        Ok(self.make_authored(index, run, repeat, bindings, named_bindings, Vec::new()))
    }

    pub(crate) fn lowered_tiered(&self, modules: &[(usize, &ShaderModule)]) -> Res<AuthoredPass> {
        let mut authored_tiers = Vec::with_capacity(self.tiers.len());
        for (tier, &(module, m)) in self.tiers.iter().zip(modules) {
            let (run, repeat, bindings, named_bindings, shmem, det) = self.lower_form(&tier.form, m, Some(tier.requires.gpu_features()))?;
            authored_tiers.push(AuthoredTier {
                module, required_features: tier.requires.gpu_features(), det,
                min_workgroup_storage: tier.requires.shmem_bytes.max(shmem), min_storage_binding: tier.requires.storage_binding_bytes,
                run, repeat, bindings, named_bindings,
            });
        }
        let def_idx = self.tiers.iter().position(|t| t.is_default).unwrap_or(0);
        let d = authored_tiers[def_idx].clone();
        Ok(self.make_authored(d.module, d.run, d.repeat, d.bindings, d.named_bindings, authored_tiers))
    }

    fn check_det_cached_clock(&self, ir: &naga::Module, entries: &[usize], tier_is_det: bool) -> Res<()> {
        if matches!(self.trigger, Some(PassTrigger::Load | PassTrigger::Dirty { .. })) && tier_is_det && naga_reads_frame_clock(ir, entries) {
            return fail(Code::E504, self.decl.label.span, format!("Det pass `{}` with `on load`/`on dirty` reads `time`/`frame_idx`", self.decl.label.name), "remove `time`/`frame_idx` read, mark the pass `nondet`, or run it every frame");
        }
        Ok(())
    }

    #[allow(clippy::type_complexity)]
    fn lower_form(&self, form: &Form, module: &ShaderModule, tier_features: Option<GpuFeatures>) -> Res<(AuthoredRun, u32, Vec<(u32, u32, FrameView)>, Vec<(u32, u32, String)>, u32, bool)> {
        let (label, ir, mut entries) = (&self.decl.label.name, &module.naga, vec![]);
        let entry = |name: &str, stage: naga::ShaderStage| ir.entry_points.iter().enumerate().find(|(_, e)| e.name == name && e.stage == stage)
            .ok_or_else(|| self.error(format!("the template has no {stage:?} entry `{name}`"), "name an entry the template declares"));
        let (run, repeat) = match form {
            Form::Compute { entry: name, extent, repeat } => {
                let (i, ep) = entry(name, naga::ShaderStage::Compute)?;
                entries.push(i);
                let [x, y, _] = ep.workgroup_size;
                let ext = match extent {
                    ExtentSpec::Groups(g) => Extent::Groups(*g), ExtentSpec::Instances => Extent::Instances { width: x },
                    ExtentSpec::Pixels => Extent::Pixels { tile: [x, y] }, ExtentSpec::Target(n) => Extent::Target { name: n.clone(), tile: [x, y] },
                    ExtentSpec::Indirect { table, offset_bytes } => Extent::Indirect { table: table.clone(), offset_bytes: *offset_bytes },
                };
                (AuthoredRun::Compute { entry: name.clone(), extent: ext }, *repeat)
            }
            Form::FullScreen { vertex, fragment, targets } => {
                entries.extend([entry(vertex, naga::ShaderStage::Vertex)?.0, entry(fragment, naga::ShaderStage::Fragment)?.0]);
                (AuthoredRun::FullScreen { vertex: vertex.clone(), fragment: fragment.clone(), targets: targets.clone() }, 1)
            }
        };
        let det_caps = naga_capabilities(GpuFeatures::all().difference(GpuFeatures::NONDET_FEATURES));
        let tier_is_det = tier_features.map_or_else(|| self.decl.is_det(), |tf| !tf.requires_nondet());
        self.check_det_cached_clock(ir, &entries, tier_is_det)?;
        let caps = tier_features.map_or_else(|| if self.decl.is_det() { det_caps } else { naga::valid::Capabilities::all() }, naga_capabilities);
        let usage = if self.named.is_empty() && self.stock_aliases.is_empty() && !matches!(&run, AuthoredRun::FullScreen { targets: Some(_), .. }) && tier_features.is_none() && !self.decl.is_det() { None }
            else {
                Some(naga::valid::Validator::new(naga::valid::ValidationFlags::all(), caps).validate(ir).map_err(|e| {
                    if self.decl.is_det() && tier_features.is_none()
                        && naga::valid::Validator::new(naga::valid::ValidationFlags::all(), naga::valid::Capabilities::all()).validate(ir).is_ok()
                    {
                        Diag::new(Code::E504, self.decl.label.span, format!("Det frame pass `{label}` uses non-deterministic GPU capability: {e}"), "mark the pass `nondet` or avoid f16 / float32_atomics / ray_query / coop_matrix")
                    } else { self.error(e.to_string(), "correct the WGSL module") }
                })?)
            };
        let actual_det = tier_is_det && (tier_features.is_none() || naga::valid::Validator::new(naga::valid::ValidationFlags::all(), det_caps).validate(ir).is_ok());
        let shmem = usage.as_ref().map_or(0, |info| entries.iter().map(|&i| entry_workgroup_bytes(ir, info, i)).max().unwrap_or(0));
        let (mut bindings, mut named_bindings) = (vec![], vec![]);
        for (handle, global) in ir.global_variables.iter() {
            let Some(binding) = &global.binding else { continue };
            if binding.group == 0 || usage.as_ref().is_some_and(|info| entries.iter().all(|&i| info.get_entry_point(i)[handle].is_empty())) { continue; }
            let name = global.name.as_deref().unwrap_or_default();
            if let Some(&(resource, kind)) = self.named.get(name) {
                let pp = matches!(kind, Resource::Target(t) if t.ping_pong);
                if !pp && matches!(&run, AuthoredRun::FullScreen { targets: Some(t), .. } if t.colors.iter().any(|n| n == resource) || t.depth.as_deref() == Some(resource)) {
                    return Err(self.error(format!("draw binds its own attachment `{resource}`"), "bind an image produced by another pass"));
                }
                let writes = resource_access(ir, name, resource, kind, global.space, &ir.types[global.ty].inner)
                    .map_err(|msg| self.error(msg, "align the WGSL struct layout (std430 padding/alignment) or match the image format and samples"))?;
                if !if writes { self.writes.contains(&resource) } else { self.reads.contains(&resource) } {
                    return Err(self.error(format!("WGSL binding `{name}` requires `{resource}` in {}", if writes { "writes" } else { "reads" }), "declare the resource access on the pass"));
                }
                named_bindings.push((binding.group, binding.binding, resource.to_owned()));
                continue;
            }
            if let Some(&store_name) = self.stock_aliases.get(name) {
                let (view, writes) = stock_alias_view(store_name, global.space, &ir.types[global.ty].inner)
                    .ok_or_else(|| self.error(format!("WGSL binding `{name}` has incompatible type for aliased stock store `{store_name}`"), "match the stock store's texture or sampler type"))?;
                if !if writes { self.writes.contains(&store_name) } else { self.reads.contains(&store_name) } {
                    return Err(self.error(format!("WGSL binding `{name}` requires `{store_name}` in {}", if writes { "writes" } else { "reads" }), "declare the resource access on the pass"));
                }
                bindings.push((binding.group, binding.binding, view));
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
        Ok((run, repeat, bindings, named_bindings, shmem, actual_det))
    }
}

fn collect_resource_bindings<'a>(p: &Prog<'a>, src: &Graph, resources: &'a PassResources, compute: &AuthoredCompute) -> Res<(BTreeMap<String, (&'a str, Resource)>, BTreeMap<String, &'a str>)> {
    for (list, aliases) in [(&resources.reads, &resources.read_aliases), (&resources.writes, &resources.write_aliases)] {
        for a in aliases {
            if a.index >= list.len() { return fail(Code::E520, a.global.span, format!("resource alias `{}` index out of range", a.global.name), "alias a listed resource"); }
        }
    }
    let (mut named, mut stock_aliases) = (BTreeMap::new(), BTreeMap::<String, &'a str>::new());
    for (is_write, (idx, n)) in resources.reads.iter().enumerate().map(|x| (false, x)).chain(resources.writes.iter().enumerate().map(|x| (true, x))) {
        let name = n.name.as_str();
        let explicit = (if is_write { &resources.write_aliases } else { &resources.read_aliases }).iter().find(|a| a.index == idx).map(|a| a.global.name.as_str());
        let resource = if let Some(&target) = p.targets.get(name) { Resource::Target(target) }
            else if let Some(id) = compute.tables.get(name).filter(|_| !p.bakes.contains_key(name)) { Resource::Table(compute.bundle.tables[id.0 as usize].stride_bytes) }
            else if let Some(&input) = compute.inputs.get(name) { Resource::Input(input) }
            else if p.bakes.contains_key(name) { Resource::Input(Input::Texture) }
            else if stock_store(name) {
                if let Some(global) = explicit && (named.contains_key(global) || stock_aliases.insert(global.to_owned(), name).is_some_and(|old| old != name)) {
                    return fail(Code::E520, n.span, format!("two resources use WGSL name `{global}`"), "list resources with distinct binding names");
                }
                continue;
            } else if crate::kinds_named(p, name).is_some() { continue }
            else { return fail(Code::E520, n.span, format!("unknown frame resource `{name}`"), "list a target, table, texture, sampler, bake, kind or stock frame store"); };
        let global = if let Some(alias) = explicit { alias } else {
            let written = src.files.get(usize::from(n.span.file)).and_then(|(_, s)| s.get(n.span.lo as usize..n.span.hi as usize)).unwrap_or(name);
            let g = written.rsplit("::").next().unwrap_or(written).trim();
            if !g.is_empty() && g.chars().all(|c| c.is_ascii_alphanumeric() || c == '_') { g } else { name }
        };
        if stock_aliases.contains_key(global) || named.insert(global.to_owned(), (name, resource)).is_some_and(|(old, _)| old != name) {
            return fail(Code::E520, n.span, format!("two resources use WGSL name `{global}`"), "list resources with distinct binding names");
        }
    }
    Ok((named, stock_aliases))
}

fn stock_alias_view(store_name: &str, space: naga::AddressSpace, ty: &naga::TypeInner) -> Option<(FrameView, bool)> {
    use naga::{AddressSpace, ImageClass, StorageAccess, TypeInner};
    if store_name == "ColorHdr" && matches!((space, ty), (AddressSpace::Handle, TypeInner::Image { class: ImageClass::Sampled { .. }, .. })) { Some((FrameView::HdrSample, false)) }
    else if store_name == "ColorHdr" && let (AddressSpace::Handle, TypeInner::Image { class: ImageClass::Storage { access, .. }, .. }) = (space, ty) { Some((FrameView::HdrStore, access.intersects(StorageAccess::STORE | StorageAccess::ATOMIC))) }
    else if store_name == "Vis64" && matches!((space, ty), (AddressSpace::Handle, TypeInner::Image { class: ImageClass::Sampled { .. }, .. })) { Some((FrameView::Visibility, false)) }
    else if store_name == "ShadowMap" && matches!((space, ty), (AddressSpace::Handle, TypeInner::Image { class: ImageClass::Depth { .. }, .. })) { Some((FrameView::ShadowMap, false)) }
    else if store_name == "ShadowMap" && matches!((space, ty), (AddressSpace::Handle, TypeInner::Sampler { .. })) { Some((FrameView::ShadowSampler, false)) }
    else { None }
}

fn wgsl_use_paths(src: &Graph, u: &WgslUse) -> (PathBuf, BTreeMap<String, PathBuf>) {
    (src.source_path(u.path_span.file).with_file_name(&u.path), u.with.iter().map(|(sub, sp, sspan)| (sub.name.clone(), src.source_path(sspan.file).with_file_name(sp))).collect())
}

fn merge_overrides(p: &Prog<'_>, types: &mut Vec<Ty>, cli: &[(String, f64)], list: &[(Ident, Expr)], dst: &mut BTreeMap<String, f64>) -> Res<()> {
    for (k, v) in list { dst.insert(k.name.clone(), naga_link::eval_override_f64(p, types, cli, v)?); }
    Ok(())
}

fn strip_fuse_module_prefix(name: &str) -> &str {
    if let Some(rest) = name.strip_prefix('m') && let Some((digits, tail)) = rest.split_once("__") && !digits.is_empty() && digits.bytes().all(|b| b.is_ascii_digit()) { tail } else { name }
}

fn resolve_wgsl_entry<'a>(p: &Prog<'a>, expr: &Expr) -> Res<(&'a WgslUse, String)> {
    if let ExprKind::Name(q) = &expr.kind && let Some((alias, entry)) = q.split_once("::") {
        let u = p.wgsl_uses.get(alias).copied()
            .ok_or_else(|| Diag::new(Code::E011, expr.span, format!("unknown WGSL module alias `{alias}`"), "import the WGSL file with `use wgsl \"file.wgsl\" as alias`"))?;
        return Ok((u, entry.to_owned()));
    }
    fail(Code::E003, expr.span, "expected `alias::entry`", "reference an entry from a `use wgsl` import")
}

const DEFAULT_FUSE_TARGET: Target = Target { format: ImageFormat::Rgba16Float, extent: TargetExtent::View(1.0), samples: 1, persistent: false, reset_on_cut: false, ping_pong: false };

struct LoadedFuseModule { prefix: String, module: naga::Module, spans: naga_link::LinkedSpanTable }
struct OpaqueStageSpec<'a> { wgsl_use: &'a WgslUse, entry: String, overrides: BTreeMap<String, f64> }

pub(crate) struct FusePass<'a> {
    pub(crate) decl: &'a PassDecl, policy: FusePolicy, nodes: Vec<FuseNode>, modules: Vec<LoadedFuseModule>,
    opaque: BTreeMap<usize, OpaqueStageSpec<'a>>, wire_targets: BTreeMap<String, Target>,
    pub(crate) external_reads: Vec<String>, pub(crate) external_writes: Vec<String>,
    trigger: Option<PassTrigger>, dirty_tables: Vec<String>,
}

fn map_fuse_policy(h: FusePolicyHint) -> FusePolicy { match h { FusePolicyHint::Auto => FusePolicy::Auto, FusePolicyHint::Tile => FusePolicy::Tile, FusePolicyHint::Compute => FusePolicy::Compute, FusePolicyHint::NoFuse => FusePolicy::NoFuse } }

struct FuseBuilder<'a, 'b> {
    p: &'b Prog<'a>, types: &'b mut Vec<Ty>, src: &'b Graph, overrides: &'b [(String, f64)],
    decl: &'a PassDecl, block_policy: FusePolicy, features: GpuFeatures, trigger: Option<PassTrigger>,
    compute: &'b AuthoredCompute, locals: BTreeMap<String, String>,
    mod_cache: BTreeMap<(String, Vec<(String, u64)>), usize>,
    wire_targets: BTreeMap<String, Target>, nodes: Vec<FuseNode>, modules: Vec<LoadedFuseModule>,
    opaque: BTreeMap<usize, OpaqueStageSpec<'a>>, external_reads: Vec<String>, external_writes: Vec<String>,
}

impl<'a, 'b> FuseBuilder<'a, 'b> {
    fn is_external_wire(&self, n: &str) -> bool { n == "ColorHdr" || self.p.targets.contains_key(n) || self.compute.inputs.contains_key(n) || self.p.bakes.contains_key(n) || stock_store(n) }
    fn resolve_wire(&mut self, id: &Ident) -> Res<String> {
        let n = id.name.as_str();
        if let Some(w) = self.locals.get(n) { return Ok(w.clone()); }
        if !self.is_external_wire(n) || n == "Swapchain" { return fail(Code::E520, id.span, format!("unknown fuse input `{n}`"), "reference a `let` wire, declared `target`, texture, bake, or `ColorHdr`"); }
        if !self.external_writes.iter().any(|w| w == n) && !self.external_reads.iter().any(|r| r == n) { self.external_reads.push(id.name.clone()); }
        if n == "ColorHdr" || self.p.targets.contains_key(n) { self.wire_targets.entry(id.name.clone()).or_insert_with(|| self.p.targets.get(n).copied().unwrap_or(DEFAULT_FUSE_TARGET)); }
        Ok(id.name.clone())
    }
    fn out_target(&mut self, out: &str, is_ext: bool, fallback_in: Option<&str>) -> Target {
        let t = if is_ext { self.p.targets.get(out).copied() } else { fallback_in.and_then(|n| self.wire_targets.get(n).copied()) }.unwrap_or(DEFAULT_FUSE_TARGET);
        if out != "Swapchain" && out != "ColorHdr" { self.wire_targets.entry(out.to_owned()).or_insert(t); }
        t
    }
    fn push_node(&mut self, span: loft_ir::Span, suffix: &str, inputs: Vec<String>, out: String, is_ext: bool, policy: FusePolicy, kind: FuseStageKind, module_index: usize) {
        let target = self.out_target(&out, is_ext, inputs.first().map(String::as_str));
        let idx = self.nodes.len();
        self.nodes.push(FuseNode {
            id: format!("{}__n{idx}_{suffix}", self.decl.label.name), inputs, output: out.clone(),
            output_persistent: is_ext && out != "Swapchain", output_format: target.format, is_swapchain: out == "Swapchain",
            policy, domain: FuseDomain { extent: target.extent, samples: target.samples, trigger: self.trigger.clone(), determinism: self.decl.determinism.map_or(Determinism::Det, |d| d.tier), frame_template: 0, tier_group: None, blend: BlendMode::Opaque },
            kind, module_index, call_site: span,
        });
    }
    fn load_wgsl_module(&mut self, wgsl_use: &'a WgslUse, ov_map: &BTreeMap<String, f64>) -> Res<usize> {
        let key = (wgsl_use.alias.name.clone(), ov_map.iter().map(|(k, v)| (k.clone(), v.to_bits())).collect());
        if let Some(&idx) = self.mod_cache.get(&key) { return Ok(idx); }
        let (entry_path, substitutions) = wgsl_use_paths(self.src, wgsl_use);
        let linked = naga_link::link_wgsl_from_graph(&entry_path, self.src, &LinkOptions { substitutions, overrides: ov_map.clone(), retain_entries: Vec::new(), features: self.features, compact: false, rebind_loft_groups: false })?;
        let idx = self.modules.len();
        self.modules.push(LoadedFuseModule { prefix: format!("m{idx}"), module: linked.module, spans: linked.spans });
        self.mod_cache.insert(key, idx);
        Ok(idx)
    }
    fn flatten_fuse_body(&mut self, fuse: &'a FuseBlock) -> Res<()> {
        let sink = fuse.output.as_ref().map_or("Swapchain", |i| i.name.as_str());
        if sink != "Swapchain" && sink != "ColorHdr" && !self.p.targets.contains_key(sink) {
            let sp = fuse.output.as_ref().map_or(fuse.span, |i| i.span);
            return fail(Code::E520, sp, format!("unknown fuse output target `{sink}`"), "fuse output must be Swapchain, ColorHdr, or a declared target");
        }
        for (si, stmt) in fuse.stmts.iter().enumerate() {
            let is_last = si + 1 == fuse.stmts.len();
            let final_out = match (&stmt.bind, is_last) {
                (Some(b), _) => format!("__fuse_{}_{}", self.decl.label.name, b.name),
                (None, true) => sink.to_owned(),
                (None, false) => return fail(Code::E520, stmt.span, "intermediate fuse statement must bind a name", "write `let name = ...`"),
            };
            let mut cur = match &stmt.input {
                FuseInput::Target(id) => self.resolve_wire(id)?,
                FuseInput::Add(ids) => {
                    if ids.len() < 2 { return fail(Code::E520, stmt.span, "additive fuse input needs at least two operands", "write `a + b`"); }
                    let mut acc = self.resolve_wire(&ids[0])?;
                    for (k, rhs_id) in ids[1..].iter().enumerate() {
                        let rhs = self.resolve_wire(rhs_id)?;
                        let tail = stmt.stages.is_empty() && k + 2 == ids.len();
                        let out = if tail { final_out.clone() } else { format!("__fuse_{}_add_{si}_{k}", self.decl.label.name) };
                        self.push_node(stmt.span, "add", vec![acc, rhs], out.clone(), tail && stmt.bind.is_none(), self.block_policy, FuseStageKind::CombineAdd, 0);
                        acc = out;
                    }
                    acc
                }
            };
            for (sj, stage) in stmt.stages.iter().enumerate() {
                let stage_last = sj + 1 == stmt.stages.len();
                let out = if stage_last { final_out.clone() } else { format!("__fuse_{}_{si}_{sj}", self.decl.label.name) };
                let policy = if matches!(stage.policy, FusePolicyHint::Auto) { self.block_policy } else { map_fuse_policy(stage.policy) };
                let (mut inputs, mut ov_map) = (vec![cur.clone()], BTreeMap::new());
                for arg in &stage.args {
                    if let Some(k) = &arg.name {
                        ov_map.insert(k.name.clone(), naga_link::eval_override_f64(self.p, self.types, self.overrides, &arg.value)?);
                    } else if let ExprKind::Name(n) = &arg.value.kind && (self.locals.contains_key(n) || self.is_external_wire(n)) {
                        inputs.push(self.resolve_wire(&Ident { name: n.clone(), span: arg.value.span })?);
                    } else {
                        return fail(Code::E520, arg.value.span, "positional fuse stage arguments must be pixel wires or targets", "pass scalar parameters via `use wgsl ... override { ... }` or named override args");
                    }
                }
                let (mod_idx, kind) = if let Some((alias, member)) = stage.callee.name.split_once("::") && let Some(&wgsl_use) = self.p.wgsl_uses.get(alias) {
                    let mut merged = BTreeMap::new();
                    merge_overrides(self.p, self.types, self.overrides, &wgsl_use.overrides, &mut merged)?;
                    merged.extend(ov_map);
                    let mi = self.load_wgsl_module(wgsl_use, &merged)?;
                    let m = &self.modules[mi].module;
                    let kind = if m.entry_points.iter().any(|ep| ep.stage == naga::ShaderStage::Compute && ep.name == member) {
                        self.opaque.insert(self.nodes.len(), OpaqueStageSpec { wgsl_use, entry: member.to_owned(), overrides: merged });
                        FuseStageKind::OpaquePass
                    } else if m.functions.iter().any(|(_, f)| f.name.as_deref() == Some(member)) {
                        FuseStageKind::Pointwise { fn_name: member.to_owned() }
                    } else {
                        return fail(Code::E011, stage.callee.span, format!("WGSL module has no function or @compute entry `{member}`"), "name a pointwise `fn(vec4f) -> vec4f` or `@compute` entry");
                    };
                    (mi, kind)
                } else if let Some(&f) = self.p.fns.get(stage.callee.name.as_str()) {
                    if !ov_map.is_empty() { return fail(Code::E520, stage.callee.span, ".loft fuse stages do not accept WGSL override arguments", "pass overrides only to `use wgsl` stages"); }
                    let lowered = loft_emit::naga_ir::lower_fn_module(self.p, self.types, &[f])?;
                    let sym = emit::fn_symbol(&f.name.name);
                    let fn_name = lowered.module.functions.iter().find_map(|(_, fi)| fi.name.clone().filter(|n| n == &sym || n == &f.name.name))
                        .ok_or_else(|| Diag::new(Code::E701, stage.callee.span, format!("lowered `.loft` fuse stage `{}` missing", f.name.name), "declare a pure pointwise fn"))?;
                    let mi = self.modules.len();
                    self.modules.push(LoadedFuseModule { prefix: format!("m{mi}"), module: lowered.module, spans: naga_link::LinkedSpanTable::new() });
                    (mi, FuseStageKind::Pointwise { fn_name })
                } else {
                    return fail(Code::E011, stage.callee.span, format!("unknown fuse stage `{}`", stage.callee.name), "name a `use wgsl` stage `alias::fn` or a declared `.loft` function");
                };
                let suffix = stage.callee.name.rsplit("::").next().unwrap_or(stage.callee.name.as_str());
                self.push_node(stage.span, suffix, inputs, out.clone(), stage_last && stmt.bind.is_none(), policy, kind, mod_idx);
                cur = out;
            }
            if let Some(bind) = &stmt.bind { self.locals.insert(bind.name.clone(), cur); } else if is_last { self.external_writes.push(sink.to_owned()); }
        }
        Ok(())
    }
}

enum FuseEmitItem { Group(FusedGroup), Opaque(usize) }

impl<'a> FusePass<'a> {
    #[allow(clippy::too_many_arguments)]
    pub(crate) fn classify(p: &Prog<'a>, types: &mut Vec<Ty>, src: &Graph, overrides: &[(String, f64)], decl: &'a PassDecl, fuse: &'a FuseBlock, compute: &AuthoredCompute, features: GpuFeatures) -> Res<Self> {
        let block_policy = map_fuse_policy(fuse.policy);
        let (trigger, dirty_tables) = decl.effective_trigger().map(|t| lower_trigger(p, types, overrides, &t, &compute.tables)).transpose()?.map_or((None, Vec::new()), |(t, d)| (Some(t), d));
        let mut b = FuseBuilder {
            p, types, src, overrides, decl, block_policy, features, trigger: trigger.clone(), compute,
            locals: BTreeMap::new(), mod_cache: BTreeMap::new(), wire_targets: BTreeMap::new(),
            nodes: Vec::new(), modules: Vec::new(), opaque: BTreeMap::new(), external_reads: Vec::new(), external_writes: Vec::new(),
        };
        b.flatten_fuse_body(fuse)?;
        if b.nodes.is_empty() || b.external_writes.is_empty() {
            return fail(Code::E520, fuse.span, "fuse block must write at least one target or Swapchain", "pipe at least one stage into a target or Swapchain");
        }
        Ok(Self { decl, policy: block_policy, nodes: b.nodes, modules: b.modules, opaque: b.opaque, wire_targets: b.wire_targets, external_reads: b.external_reads, external_writes: b.external_writes, trigger, dirty_tables })
    }

    fn bind_wire(&self, res_name: &str, rb: &naga::ResourceBinding, hdr_view: FrameView, bindings: &mut Vec<(u32, u32, FrameView)>, named_bindings: &mut Vec<(u32, u32, String)>, pass_targets: &mut BTreeMap<String, Target>) {
        if res_name == "ColorHdr" { bindings.push((rb.group, rb.binding, hdr_view)); }
        else {
            named_bindings.push((rb.group, rb.binding, res_name.to_owned()));
            if !stock_store(res_name) && let Some(&t) = self.wire_targets.get(res_name) { pass_targets.entry(res_name.to_owned()).or_insert(t); }
        }
    }

    #[allow(clippy::too_many_arguments)]
    fn bind_non_wire(&self, ir: &naga::Module, gv: &naga::GlobalVariable, rb: &naga::ResourceBinding, at: loft_ir::Span, compute: &AuthoredCompute, bindings: &mut Vec<(u32, u32, FrameView)>, named_bindings: &mut Vec<(u32, u32, String)>) -> Res<()> {
        let gname = gv.name.as_deref().unwrap_or_default();
        let base = if compute.tables.contains_key(gname) { gname } else { strip_fuse_module_prefix(gname) };
        if let Some(&tid) = compute.tables.get(base) {
            let stride = compute.bundle.tables[tid.0 as usize].stride_bytes;
            let writes = resource_access(ir, gname, base, Resource::Table(stride), gv.space, &ir.types[gv.ty].inner)
                .map_err(|msg| Diag::new(Code::E520, at, msg, "align the WGSL struct layout (std430) with the Loft table row"))?;
            if writes { return fail(Code::E520, at, format!("fuse pass `{}` cannot write storage table `{base}`", self.decl.label.name), "bind storage tables as `var<storage, read>` inside `fuse`"); }
            named_bindings.push((rb.group, rb.binding, base.to_owned()));
            return Ok(());
        }
        if let Some((view, store, writes)) = FrameView::stock(gname) {
            let ok = match store { ViewStore::Kinds => false, ViewStore::Named(s) => self.external_writes.iter().any(|w| w == s) || (!writes && self.external_reads.iter().any(|r| r == s)) };
            if !ok { return fail(Code::E520, self.decl.label.span, format!("fuse pass `{}` binds stock view `{gname}` without referencing its store", self.decl.label.name), "reference the store in the `fuse` block"); }
            bindings.push((rb.group, rb.binding, view));
            return Ok(());
        }
        fail(Code::E520, at, format!("fuse pass `{}` binds unknown resource `{gname}`", self.decl.label.name), "keep pointwise fuse stages pure by-value or bind a read-only table / stock view")
    }

    fn push_authored(&self, label: String, mod_idx: usize, run: AuthoredRun, bindings: Vec<(u32, u32, FrameView)>, named_bindings: Vec<(u32, u32, String)>, targets: BTreeMap<String, Target>) -> AuthoredPass {
        AuthoredPass { label, module: mod_idx, run, repeat: 1, bindings, named_bindings, targets, views: Vec::new(), trigger: self.trigger.clone(), dirty_tables: self.dirty_tables.clone(), determinism: self.decl.determinism, tiers: Vec::new(), repeat_group: None }
    }

    pub(crate) fn lower_all(&self, _p: &Prog<'_>, src: &Graph, features: GpuFeatures, compute: &AuthoredCompute, shader_modules: &mut Vec<ShaderModule>) -> Res<Vec<AuthoredPass>> {
        let link_inputs: Vec<LinkInput<'_>> = self.modules.iter().map(|m| LinkInput { prefix: &m.prefix, module: &m.module, file_id: None, span_table: Some(&m.spans), call_site: None, pinned_structs: vec!["PixelCtx".into()] }).collect();
        let plan = naga_fuse::fuse_dag(&self.nodes, &link_inputs, src, naga_fuse::effective_global_policy(self.policy), &FuseCostBudget::default())?;
        let node_index: BTreeMap<&str, usize> = self.nodes.iter().enumerate().map(|(i, n)| (n.id.as_str(), i)).collect();
        let mut ordered: Vec<(usize, FuseEmitItem)> = Vec::new();
        for group in plan.groups {
            let first = group.node_ids.iter().map(|id| node_index[id.as_str()]).min().unwrap_or(0);
            ordered.push((first, FuseEmitItem::Group(group)));
        }
        for (id, barriers) in plan.unfused_nodes {
            let idx = node_index[id.as_str()];
            let node = &self.nodes[idx];
            match &node.kind {
                FuseStageKind::OpaquePass => ordered.push((idx, FuseEmitItem::Opaque(idx))),
                FuseStageKind::Pointwise { .. } | FuseStageKind::CombineAdd => {
                    if barriers.contains(&FuseBarrier::SwapchainFragmentSink) {
                        return Err(Diag::new(Code::E520, node.call_site, format!("fuse stage `{}` writes Swapchain, which requires fragment execution", node.id), "use `fuse` (auto) or `fuse tile` instead of `fuse compute`"));
                    } else if barriers.contains(&FuseBarrier::PolicyNoFuse) {
                        ordered.push((idx, FuseEmitItem::Group(naga_fuse::synthesize_single_stage(node, &link_inputs, src)?)));
                    } else {
                        let why = barriers.iter().find_map(|b| if let FuseBarrier::ImpureStage(r) = b { Some(r.as_str()) } else { None }).unwrap_or("barrier");
                        return Err(Diag::new(Code::E520, node.call_site, format!("fuse stage `{}` cannot run: {why}", node.id), "write a pure pointwise `fn(vec4f) -> vec4f` or a `@compute` entry point"));
                    }
                }
            }
        }
        ordered.sort_by_key(|(first, _)| *first);
        let mut out = Vec::with_capacity(ordered.len());
        for (_, item) in ordered {
            match item {
                FuseEmitItem::Group(group) => {
                    if self.decl.is_det() && group.linked.reflected.entry_points.iter().any(|e| !e.profile.det) {
                        return fail(Code::E504, self.decl.label.span, format!("Det fuse pass `{}` uses non-deterministic GPU operations", self.decl.label.name), "mark the `fuse` block `nondet` or avoid f16 / derivatives / frame clock reads");
                    }
                    let (mut bindings, mut named_bindings, mut pass_targets) = (Vec::new(), Vec::new(), BTreeMap::new());
                    for (_, gv) in group.linked.module.global_variables.iter() {
                        let Some(rb) = &gv.binding else { continue };
                        if rb.group == 0 { continue; }
                        let gname = gv.name.as_deref().unwrap_or_default();
                        if let Some(k) = gname.strip_prefix("loft_fuse_in_").and_then(|s| s.parse::<usize>().ok()) {
                            self.bind_wire(&group.external_inputs[k], rb, FrameView::HdrSample, &mut bindings, &mut named_bindings, &mut pass_targets);
                        } else if gname == "loft_fuse_out" {
                            self.bind_wire(&group.output, rb, FrameView::HdrStore, &mut bindings, &mut named_bindings, &mut pass_targets);
                        } else { self.bind_non_wire(&group.linked.module, gv, rb, self.decl.label.span, compute, &mut bindings, &mut named_bindings)?; }
                    }
                    if group.output != "Swapchain" && group.output != "ColorHdr" && !stock_store(&group.output) && let Some(&t) = self.wire_targets.get(&group.output) {
                        pass_targets.entry(group.output.clone()).or_insert(t);
                    }
                    let run = match group.dispatch {
                        FusedDispatchKind::Compute { entry, workgroup_size: [wx, wy, _] } => AuthoredRun::Compute { entry, extent: if group.output == "ColorHdr" { Extent::Pixels { tile: [wx, wy] } } else { Extent::Target { name: group.output.clone(), tile: [wx, wy] } } },
                        FusedDispatchKind::Fragment { vertex_entry, fragment_entry } => AuthoredRun::FullScreen { vertex: vertex_entry, fragment: fragment_entry, targets: (group.output != "Swapchain").then(|| DrawTargets { colors: vec![group.output.clone()], depth: None, raster: None, vertices: None }) },
                    };
                    let mod_idx = shader_modules.len();
                    let origins = naga_link::collect_origins(&group.linked.module, &group.linked.spans, src);
                    shader_modules.push(ShaderModule { origins, name: group.name.clone(), wgsl: group.linked.wgsl, span: None, naga: group.linked.module });
                    out.push(self.push_authored(format!("{}::{}", self.decl.label.name, group.name), mod_idx, run, bindings, named_bindings, pass_targets));
                }
                FuseEmitItem::Opaque(idx) => {
                    let (node, spec) = (&self.nodes[idx], &self.opaque[&idx]);
                    if node.output == "Swapchain" { return fail(Code::E520, node.call_site, format!("opaque @compute fuse stage `{}` cannot write Swapchain", spec.entry), "pipe the compute stage into a pointwise stage or bind it to `let`"); }
                    let (entry_path, substitutions) = wgsl_use_paths(src, spec.wgsl_use);
                    let linked = naga_link::link_wgsl_from_graph(&entry_path, src, &LinkOptions { substitutions, overrides: spec.overrides.clone(), retain_entries: vec![spec.entry.clone()], features, compact: true, rebind_loft_groups: false })?;
                    let ep_idx = linked.module.entry_points.iter().position(|e| e.stage == naga::ShaderStage::Compute && e.name == spec.entry)
                        .ok_or_else(|| Diag::new(Code::E520, node.call_site, format!("opaque fuse stage `{}` is not a @compute entry point", spec.entry), "declare `@compute @workgroup_size(...)`"))?;
                    if self.decl.is_det() && linked.reflected.entry_points.iter().find(|e| e.name == spec.entry).is_some_and(|e| !e.profile.det) { return fail(Code::E504, node.call_site, format!("Det opaque fuse stage `{}` uses non-deterministic GPU operations", spec.entry), "mark the `fuse` block `nondet`"); }
                    let [wx, wy, _] = linked.module.entry_points[ep_idx].workgroup_size;
                    let (usage, mut bindings, mut named_bindings, mut pass_targets, mut in_cursor, mut wrote_out) = (linked.info.get_entry_point(ep_idx), Vec::new(), Vec::new(), BTreeMap::new(), 0usize, false);
                    for (gh, gv) in linked.module.global_variables.iter() {
                        let Some(rb) = &gv.binding else { continue };
                        if rb.group == 0 || usage[gh].is_empty() { continue; }
                        let ty_inner = &linked.module.types[gv.ty].inner;
                        if matches!((gv.space, ty_inner), (naga::AddressSpace::Handle, naga::TypeInner::Image { class: naga::ImageClass::Sampled { .. } | naga::ImageClass::Depth { .. }, .. })) {
                            let Some(res_name) = node.inputs.get(in_cursor) else { return fail(Code::E520, node.call_site, format!("opaque fuse stage `{}` expects more sampled inputs than provided ({})", spec.entry, node.inputs.len()), "pass all required input textures"); };
                            in_cursor += 1;
                            self.bind_wire(res_name, rb, FrameView::HdrSample, &mut bindings, &mut named_bindings, &mut pass_targets);
                        } else if let (naga::AddressSpace::Handle, naga::TypeInner::Image { class: naga::ImageClass::Storage { access, .. }, .. }) = (gv.space, ty_inner) && access.intersects(naga::StorageAccess::STORE | naga::StorageAccess::ATOMIC) {
                            wrote_out = true;
                            self.bind_wire(&node.output, rb, FrameView::HdrStore, &mut bindings, &mut named_bindings, &mut pass_targets);
                        } else { self.bind_non_wire(&linked.module, gv, rb, node.call_site, compute, &mut bindings, &mut named_bindings)?; }
                    }
                    if !wrote_out { return fail(Code::E520, node.call_site, format!("opaque fuse stage `{}` does not write an output storage texture", spec.entry), "declare a `texture_storage_2d<..., write>` output binding"); }
                    let mod_idx = shader_modules.len();
                    let origins = naga_link::collect_origins(&linked.module, &linked.spans, src);
                    shader_modules.push(ShaderModule { origins, name: format!("{}::{}", self.decl.label.name, spec.entry), wgsl: linked.wgsl, span: None, naga: linked.module });
                    let extent = if node.output == "ColorHdr" { Extent::Pixels { tile: [wx, wy] } } else { Extent::Target { name: node.output.clone(), tile: [wx, wy] } };
                    out.push(self.push_authored(format!("{}::{}", self.decl.label.name, spec.entry), mod_idx, AuthoredRun::Compute { entry: spec.entry.clone(), extent }, bindings, named_bindings, pass_targets));
                }
            }
        }
        Ok(out)
    }
}

fn resource_access(ir: &naga::Module, binding_name: &str, resource_name: &str, resource: Resource, space: naga::AddressSpace, ty: &naga::TypeInner) -> Result<bool, String> {
    use naga::{AddressSpace, ImageClass, ImageDimension, ScalarKind, StorageAccess, StorageFormat, TypeInner};
    let wrong = || format!("WGSL binding `{binding_name}` has the wrong type for `{resource_name}`");
    match resource {
        Resource::Table(row) => if let (AddressSpace::Storage { access }, TypeInner::Array { base, stride, .. }) = (space, ty) {
            if *stride != row { return Err(format_stride_mismatch(ir, *base, binding_name, resource_name, *stride, row)); }
            Ok(access.intersects(StorageAccess::STORE | StorageAccess::ATOMIC))
        } else if matches!((space, ty), (AddressSpace::Handle, TypeInner::AccelerationStructure { .. })) { Ok(false) } else { Err(wrong()) },
        Resource::Input(Input::Sampler { .. }) => matches!((space, ty), (AddressSpace::Handle, TypeInner::Sampler { comparison: false })).then_some(false).ok_or_else(wrong),
        Resource::Input(Input::Texture) => matches!((space, ty), (AddressSpace::Handle, TypeInner::Image { class: ImageClass::Sampled { kind: ScalarKind::Float, multi: false }, .. })).then_some(false).ok_or_else(wrong),
        Resource::Target(target) => {
            let (AddressSpace::Handle, TypeInner::Image { dim: ImageDimension::D2, arrayed: false, class }) = (space, ty) else { return Err(wrong()); };
            let multi = target.samples > 1;
            if matches!((target.format, *class), (ImageFormat::Depth32Float, ImageClass::Depth { multi: a }) | (ImageFormat::Rg32Uint, ImageClass::Sampled { kind: ScalarKind::Uint, multi: a })
                | (ImageFormat::Rgba16Float | ImageFormat::Rgba32Float, ImageClass::Sampled { kind: ScalarKind::Float, multi: a }) if multi == a) { Ok(false) }
            else if let (ImageFormat::Rgba16Float, ImageClass::Storage { format: StorageFormat::Rgba16Float, access }) | (ImageFormat::Rgba32Float, ImageClass::Storage { format: StorageFormat::Rgba32Float, access }) = (target.format, *class) && !multi {
                Ok(access.intersects(StorageAccess::STORE | StorageAccess::ATOMIC))
            } else { Err(wrong()) }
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
