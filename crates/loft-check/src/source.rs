//! Resolve authored modules before inference. Source IDs address diagnostics;
//! paths and ordered dependency edges are the input to the module cache.
use loft_ir::{Code, Diag, Res, Sources, Span};
use loft_parse::ast::{Import, ImportBinding, Item, Module, PassDecl, ScheduleDecl, ScheduleItem};
use std::{collections::HashMap, fs, io, ops::Deref, path::{Path, PathBuf}};

mod scope;

const CORE: &str = "stdlib/core.loft";
const REALTIME: &str = "stdlib/engines/realtime.loft";
const WOODBLOCK: &str = "stdlib/engines/woodblock.loft";

/// A source provider returns canonical identity and the bytes at the requested
/// path. An editor can overlay the bytes without changing the file's identity.
pub trait Provider {
    fn read(&self, path: &Path) -> io::Result<(PathBuf, String)>;
}

/// Strip Windows' `\\?\` verbatim drive prefix after `canonicalize()` so
/// downstream `Path::join("stdlib/...")` and `with_file_name("../render/...")`
/// resolve cleanly under Win32 `CreateFileW`.
fn clean_canonicalize(path: &Path) -> io::Result<PathBuf> {
    let canon = path.canonicalize()?;
    #[cfg(windows)]
    {
        if let Some(s) = canon.to_str()
            && let Some(stripped) = s.strip_prefix(r"\\?\")
            && !stripped.starts_with(r"UNC\")
        {
            return Ok(PathBuf::from(stripped));
        }
    }
    Ok(canon)
}

struct Disk;
impl Provider for Disk {
    fn read(&self, path: &Path) -> io::Result<(PathBuf, String)> {
        let canonical = clean_canonicalize(path)?;
        let text = fs::read_to_string(&canonical)?;
        Ok((canonical, text))
    }
}

#[derive(Clone)]
struct Node { path: PathBuf, module: Module, imports: Vec<(Import, Vec<u16>)> }

pub struct Graph {
    sources: Sources,
    assets: HashMap<PathBuf, String>,
    wgsl_files: HashMap<PathBuf, u16>,
    nodes: Vec<Node>,
    order: Vec<u16>,
    root: PathBuf,
    entry: u16,
    core: u16,
    recipe: Option<(u16, Span)>,
    next: u32,
    error: Option<Diag>,
}

impl Deref for Graph {
    type Target = Sources;
    fn deref(&self) -> &Sources { &self.sources }
}

/// Prefer the entry's checkout. For a loose file, use the invoking
/// workspace or the checkout the executable was built from.
pub fn workspace_root(path: &Path) -> Option<PathBuf> {
    let ancestor = |p: &Path| p.ancestors().find(|a| a.join("Cargo.toml").is_file() && a.join("stdlib").is_dir()).map(Path::to_path_buf);
    ancestor(path).or_else(|| ancestor(&std::env::current_dir().ok()?)).or_else(|| ancestor(Path::new(env!("CARGO_MANIFEST_DIR"))))
}

impl Graph {
    /// Load a scene from its nearest workspace. The suffix is source owned by
    /// a client, such as an observation bake appended to the entry scene.
    pub fn file(path: &Path, suffix: &str) -> Result<Self, String> {
        let entry = clean_canonicalize(path).map_err(|e| format!("{}: {e}", path.display()))?;
        let root = workspace_root(&entry)
            .ok_or_else(|| format!("{}: cannot find a workspace with stdlib/ and Cargo.toml", path.display()))?;
        Ok(Self::load(&root, &entry, &Disk, suffix))
    }

    /// Resolve and link the entry and its imports without lowering a program.
    pub fn validate_imports(&self) -> Res<()> { self.parsed().map(|_| ()) }

    /// Compile generated or edited scene text with the same dependency
    /// resolution as a file entry. The entry path anchors relative imports.
    pub fn text(root: &Path, entry: &Path, text: &str) -> Self {
        struct Overlay<'a> { entry: &'a Path, text: &'a str }
        impl Provider for Overlay<'_> {
            fn read(&self, path: &Path) -> io::Result<(PathBuf, String)> {
                if path == self.entry { Ok((path.into(), self.text.into())) } else { Disk.read(path) }
            }
        }
        let canonical = clean_canonicalize(root);
        let root = canonical.as_deref().unwrap_or(root);
        let entry = root.join(entry);
        Self::load(root, &entry, &Overlay { entry: &entry, text }, "")
    }

    pub fn load(root: &Path, entry: &Path, provider: &dyn Provider, suffix: &str) -> Self {
        let entry = root.join(entry);
        let mut loader = Loader {
            graph: Self {
                sources: Sources::default(), assets: HashMap::new(), wgsl_files: HashMap::new(), nodes: vec![], order: vec![], root: root.into(),
                entry: 0, core: 0, recipe: None, next: 0, error: None,
            },
            provider, interned: HashMap::new(), active: vec![], pending_wgsl: vec![],
        };
        if let Err(error) = loader.load(&entry, suffix) { loader.graph.error = Some(error); }
        loader.graph
    }

    /// Supply text assets relative to the entry module, including WGSL templates
    /// and fragments. Exact paths override disk for this graph only.
    pub fn with_assets(mut self, assets: &[(&str, &str)]) -> Self {
        if let Some(entry) = self.nodes.get(usize::from(self.entry)) {
            self.assets.extend(assets.iter().map(|&(name, text)| (entry.path.with_file_name(name), text.to_owned())));
        }
        self
    }

    pub fn wgsl_file_id(&self, path: &Path) -> Option<u16> {
        self.wgsl_files.get(path).copied().or_else(|| {
            clean_canonicalize(path).ok().and_then(|c| self.wgsl_files.get(&c).copied())
        })
    }

    pub fn read_asset(&self, path: &Path) -> io::Result<String> {
        self.assets.get(path).cloned().map_or_else(|| fs::read_to_string(path), Ok)
    }

    pub fn compute_only(&self) -> bool {
        schedule(&self.nodes[usize::from(self.entry)].module).is_some_and(|s| {
            let (mut has_compute, mut all_compute) = (false, true);
            visit_schedule_passes(s, &mut |p| {
                if p.fuse.is_some() { all_compute = false; }
                else if p.resources.is_some() || p.repeat.is_some() { has_compute = true; }
                else if p.verb.name != "table" { all_compute = false; }
            });
            has_compute && all_compute
        })
    }

    pub fn entry(&self) -> u16 { self.entry }
    pub fn source_path(&self, id: u16) -> &Path { &self.nodes[usize::from(id)].path }

    pub fn parsed(&self) -> Res<(Vec<Module>, u32)> {
        if let Some(error) = &self.error { return Err(error.clone()); }
        scope::link(self)
    }

    fn is_stdlib(&self, id: usize) -> bool {
        if id == usize::from(self.entry) && id != usize::from(self.core) { return false; }
        let path = Path::new(&self.sources.files[id].0);
        path.starts_with("stdlib") && path.extension().is_some_and(|ext| ext == "loft")
    }
}

struct Loader<'a> {
    graph: Graph,
    provider: &'a dyn Provider,
    interned: HashMap<PathBuf, u16>,
    active: Vec<PathBuf>,
    pending_wgsl: Vec<(PathBuf, Span)>,
}

fn visit_pass(p: &PassDecl, f: &mut impl FnMut(&PassDecl)) {
    f(p);
    if let Some(rep) = &p.repeat {
        for child in &rep.passes { visit_pass(child, f); }
        visit_items(&rep.items, f);
    }
}
fn visit_items(items: &[ScheduleItem], f: &mut impl FnMut(&PassDecl)) {
    for item in items {
        match item {
            ScheduleItem::Pass(p) => visit_pass(p, f),
            ScheduleItem::BuildForRange { body, .. } | ScheduleItem::BuildForEach { body, .. } => visit_items(body, f),
            ScheduleItem::BuildIf { then, otherwise, .. } => { visit_items(then, f); visit_items(otherwise, f); }
        }
    }
}
fn visit_schedule_passes(s: &ScheduleDecl, f: &mut impl FnMut(&PassDecl)) {
    for p in &s.passes { visit_pass(p, f); }
    visit_items(&s.items, f);
}
fn schedule_has_verb(s: &ScheduleDecl, verb: &str) -> bool {
    let mut found = false;
    visit_schedule_passes(s, &mut |p| found |= p.verb.name == verb);
    found
}

fn schedule(module: &Module) -> Option<&ScheduleDecl> {
    module.items.iter().find_map(|item| if let Item::Schedule(s) = item && s.params.is_empty() { Some(s) } else { None })
}

impl Loader<'_> {
    fn load(&mut self, entry: &Path, suffix: &str) -> Res<()> {
        self.graph.core = self.visit(&self.graph.root.join(CORE), Span::NONE, "")?;
        // The entry's parse can fail before visit returns its ID. Its source
        // map slot still belongs to the entry and must survive that error.
        self.graph.entry = u16::try_from(self.graph.sources.files.len()).expect("source IDs");
        self.graph.entry = self.visit(entry, Span::NONE, suffix)?;
        let root = &self.graph.nodes[usize::from(self.graph.entry)];
        let authored = schedule(&root.module);
        if authored.is_some_and(|s| schedule_has_verb(s, "render_bundle")) {
            return self.register_pending_wgsl();
        }
        let mut candidates = Vec::new();
        for (import, ids) in &root.imports {
            for id in ids {
                let node = &self.graph.nodes[usize::from(*id)];
                let mut exported = node.module.items.iter().filter_map(|item| {
                    if let Item::Schedule(s) = item && node.module.public.contains(&s.name.span) && s.params.is_empty() { Some(s) } else { None }
                });
                if let Some(first) = exported.next() && let Some(second) = exported.next() {
                    return Err(Diag::new(Code::E520, second.name.span, "multiple entry schedules in one module", "export a single schedule")
                        .note(first.name.span, "first exported schedule"));
                }
                if schedule(&node.module).is_some_and(|s| node.module.public.contains(&s.name.span))
                    && !candidates.iter().any(|(seen, _)| seen == id)
                {
                    candidates.push((*id, import.span));
                }
            }
        }
        match candidates.as_slice() {
            [] => {
                let path = if authored.is_some_and(|s| schedule_has_verb(s, "woodblock")) { WOODBLOCK } else { REALTIME };
                let span = authored.map_or(Span::NONE, |s| s.name.span);
                self.graph.recipe = Some((self.visit(&self.graph.root.join(path), span, "")?, span));
            }
            [candidate] => self.graph.recipe = Some(*candidate),
            [first, second, ..] => {
                return Err(Diag::new(Code::E520, second.1, "multiple engine schedules are selected", "import one engine or write a complete scene schedule")
                    .note(first.1, "other engine selected here"));
            }
        }
        self.register_pending_wgsl()
    }

    fn register_pending_wgsl(&mut self) -> Res<()> {
        let mut idx = 0;
        while idx < self.pending_wgsl.len() {
            let (target, span) = self.pending_wgsl[idx].clone();
            idx += 1;
            let (canon, text) = self.provider.read(&target).map_err(|e| {
                Diag::new(Code::E011, span, format!("cannot read WGSL module {}: {e}", target.display()),
                    "import an existing .wgsl file relative to this .loft file")
            })?;
            if self.graph.wgsl_files.contains_key(&canon) {
                self.graph.assets.entry(target).or_insert(text);
                continue;
            }
            for line in text.lines() {
                if let Some(after) = line.trim_start().strip_prefix("//@import").and_then(|s| s.trim_start().strip_prefix('"'))
                    && let Some(close) = after.find('"')
                {
                    self.pending_wgsl.push((canon.with_file_name(&after[..close]), span));
                }
            }
            let shown = canon.strip_prefix(&self.graph.root)
                .or_else(|_| target.strip_prefix(&self.graph.root))
                .unwrap_or(&canon);
            let file_id = self.graph.sources.add(shown.to_string_lossy().into_owned(), text.clone());
            self.graph.wgsl_files.insert(canon.clone(), file_id);
            self.graph.assets.insert(canon, text.clone());
            self.graph.assets.insert(target, text);
        }
        Ok(())
    }

    fn visit(&mut self, path: &Path, span: Span, suffix: &str) -> Res<u16> {
        let (canonical, mut text) = self.provider.read(path).map_err(|e| {
            Diag::new(Code::E011, span, format!("cannot read module {}: {e}", path.display()), "import an existing .loft file")
        })?;
        if let Some(start) = self.active.iter().position(|p| p == &canonical) {
            let chain = self.active[start..].iter().chain([&canonical])
                .map(|p| p.strip_prefix(&self.graph.root).unwrap_or(p).display().to_string()).collect::<Vec<_>>().join(" -> ");
            return Err(Diag::new(Code::E011, span, format!("module cycle: {chain}"), "remove one dependency"));
        }
        if let Some(&id) = self.interned.get(&canonical) { return Ok(id); }
        if !suffix.is_empty() { text.push('\n'); text.push_str(suffix); }
        let shown = canonical.strip_prefix(&self.graph.root).or_else(|_| path.strip_prefix(&self.graph.root)).unwrap_or(&canonical);
        let id = self.graph.sources.add(shown.to_string_lossy().into_owned(), text);
        let module = loft_parse::parse(id, &self.graph.sources.files[usize::from(id)].1, &mut self.graph.next)?;
        self.graph.nodes.push(Node { path: canonical.clone(), module, imports: vec![] });
        self.interned.insert(canonical.clone(), id);
        self.active.push(canonical.clone());
        let uses: Vec<_> = self.graph.nodes[usize::from(id)].module.items.iter()
            .filter_map(|item| if let Item::Use(i) = item { Some(i.clone()) } else { None }).collect();
        let mut imports = Vec::with_capacity(uses.len());
        for import in uses {
            if let ImportBinding::Wgsl(wgsl) = &import.binding {
                self.pending_wgsl.push((canonical.with_file_name(&wgsl.path), wgsl.path_span));
                for (_, sub_path, sub_span) in &wgsl.with {
                    self.pending_wgsl.push((canonical.with_file_name(sub_path), *sub_span));
                }
                continue;
            }
            let parts: Vec<_> = import.path.iter().map(|n| n.name.as_str()).collect();
            let targets = self.targets(&parts, &canonical, import.span)?;
            let ids = targets.iter().map(|p| self.visit(p, import.span, "")).collect::<Res<_>>()?;
            imports.push((import, ids));
        }
        self.active.pop();
        self.graph.nodes[usize::from(id)].imports = imports;
        self.graph.order.push(id);
        Ok(id)
    }

    fn targets(&self, parts: &[&str], importing: &Path, span: Span) -> Res<Vec<PathBuf>> {
        let root = &self.graph.root;
        let under = |mut path: PathBuf, components: &[&str]| { path.extend(components); path.with_extension("loft") };
        let supers = parts.iter().take_while(|&&p| p == "super").count();
        if supers > 0 {
            let Some((first, rest)) = parts[supers..].split_first() else {
                return Err(Diag::new(Code::E011, span, format!("incomplete import {}", parts.join("::")), "name a module after `super::`"));
            };
            let mut base = importing.parent().ok_or_else(|| {
                Diag::new(Code::E011, span, "cannot resolve `super::` from rootless path", "import from a file inside the workspace")
            })?;
            for _ in 0..supers {
                base = base.parent().ok_or_else(|| {
                    Diag::new(Code::E011, span, format!("too many `super::` segments in {}", parts.join("::")), "stay within the workspace directory")
                })?;
            }
            if importing.starts_with(root) && !base.starts_with(root) {
                return Err(Diag::new(Code::E011, span, format!("import {} escapes the workspace root", parts.join("::")), "keep relative imports inside the workspace"));
            }
            return Ok(vec![under(base.join(first), rest)]);
        }
        let aliases: &[&str] = match parts {
            ["stdlib", first, rest @ ..] => return Ok(vec![under(root.join("stdlib").join(first), rest)]),
            ["self", first, rest @ ..] => return Ok(vec![under(importing.with_file_name(first), rest)]),
            ["engines", "woodblock"] => return Ok(vec![
                root.join(WOODBLOCK), root.join("stdlib/styles/woodblock.loft"), root.join("stdlib/post/display.loft"),
            ]),
            ["engines", name @ ("realtime" | "reference" | "spectral_caustic")] => {
                return Ok(vec![under(root.join("stdlib/engines").join(name), &[])]);
            }
            ["std", "geom"] => &["geometry/analytic", "geometry/mesh", "geometry/layout", "sdf/solid", "frames/transport"],
            ["std", "light"] => &["lighting/world", "lighting/emitters", "sky/environment", "integrators/direct", "materials/bsdf"],
            ["std", "noise"] => &["noise/value"],
            ["std", "math" | "color" | "quant"] => &[],
            _ => return Err(Diag::new(Code::E011, span, format!("unsupported import {}", parts.join("::")), "start a module path with stdlib::, self::, or super::")),
        };
        Ok(aliases.iter().map(|part| root.join(format!("stdlib/{part}.loft"))).collect())
    }
}
