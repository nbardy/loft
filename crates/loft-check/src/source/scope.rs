use super::Graph;
use loft_ir::{Code, Diag, Res, Span};
use loft_parse::ast::*;
use std::collections::{BTreeMap, HashMap, HashSet};

#[derive(Clone)]
struct Decl { key: String, span: Span, public: bool }

#[derive(Default)]
struct Names { values: BTreeMap<String, Decl>, spaces: BTreeMap<String, Decl> }

fn e011(span: Span, msg: impl Into<String>, fix: impl Into<String>) -> Diag { Diag::new(Code::E011, span, msg, fix) }
fn error(span: Span, name: &str) -> Diag { e011(span, format!("unresolved name `{name}`"), "import a public declaration or use a local name") }
fn private(site: Span, name: &str, declaration: Span) -> Diag {
    e011(site, format!("`{name}` is private"), "import a public declaration").note(declaration, "private declaration here")
}
fn shared_space(n: &str) -> bool { matches!(n, "World" | "Local") }
const DIRTY_KEYWORDS: &[&str] = &["viewport", "camera", "Casters", "cut", "first_frame"];

fn key(path: &str, name: &str) -> String {
    // Encode the portable lexical path, independently of DFS order or source text.
    let path: String = path.as_bytes().iter().map(|b| format!("{b:02x}")).collect();
    format!("loft_m_{path}_{name}")
}

impl Names {
    fn table(&self, space: bool) -> &BTreeMap<String, Decl> { if space { &self.spaces } else { &self.values } }
    fn insert(&mut self, space: bool, name: &str, decl: Decl, site: Span) -> Res<()> {
        let table = if space { &mut self.spaces } else { &mut self.values };
        if let Some(previous) = table.get(name) {
            if previous.span == decl.span { return Ok(()); }
            return Err(e011(site, format!("`{name}` is bound twice"), "select distinct names or use qualified imports")
                .note(previous.span, "first declaration here")
                .note(decl.span, "other declaration here"));
        }
        table.insert(name.into(), decl);
        Ok(())
    }
}

struct Linker<'a> {
    graph: &'a Graph,
    names: Vec<Names>,
    bare: HashSet<String>,
    bare_spaces: HashSet<String>,
    /// Unambiguous public values of the loaded standard library.
    stock_public: HashMap<String, Decl>,
}

impl<'a> Linker<'a> {
    fn new(graph: &'a Graph) -> Res<Self> {
        let mut names = Vec::with_capacity(graph.nodes.len());
        let mut stock_names = HashMap::new();
        for (_, node) in graph.nodes.iter().enumerate().filter(|(id, _)| graph.is_stdlib(*id)) {
            for item in &node.module.items {
                if matches!(item, Item::Camera(_)) { continue; }
                let space = matches!(item, Item::Space(_));
                for n in item.declarations() { *stock_names.entry((space, n.name.as_str())).or_insert(0usize) += 1; }
            }
        }
        let (mut bare, mut bare_spaces) = (HashSet::new(), HashSet::new());
        for (id, node) in graph.nodes.iter().enumerate() {
            let mut scope = Names::default();
            let (path, stock, root) = (&graph.sources.files[id].0, graph.is_stdlib(id), id == usize::from(graph.entry));
            for item in &node.module.items {
                if matches!(item, Item::Camera(_)) || matches!(item, Item::Schedule(s) if s.params.is_empty()) && root { continue; }
                let space = matches!(item, Item::Space(_));
                for n in item.declarations() {
                    if space && shared_space(&n.name) { continue; }
                    let count = stock_names.get(&(space, n.name.as_str())).copied().unwrap_or(0);
                    // Keep the existing bare ABI for unique library names.
                    let keep = n.name.starts_with('#') || stock && count == 1 || root && count == 0;
                    let key = if keep { n.name.clone() } else { key(path, &n.name) };
                    if keep { (if space { &mut bare_spaces } else { &mut bare }).insert(n.name.clone()); }
                    scope.insert(space, &n.name, Decl { key, span: n.span, public: node.module.public.contains(&n.span) }, n.span)?;
                }
            }
            names.push(scope);
        }
        let stock_public = names.iter().enumerate()
            .filter(|(id, _)| graph.is_stdlib(*id))
            .flat_map(|(_, scope)| scope.values.iter().filter(|(n, d)| d.public && d.key.as_str() == n.as_str()).map(|(n, d)| (n.clone(), d.clone())))
            .collect();
        Ok(Self { graph, names, bare, bare_spaces, stock_public })
    }

    fn scope(&self, id: u16) -> Res<Scope<'_>> {
        let own = &self.names[usize::from(id)];
        let mut scope = Scope {
            own, module_path: &self.graph.sources.files[usize::from(id)].0,
            bare: &self.bare, bare_spaces: &self.bare_spaces, stock_public: &self.stock_public,
            imported: Names::default(), modules: HashMap::new(), wgsl_modules: HashMap::new(), selected_from: Vec::new(),
            intrinsic_modules: HashMap::new(), derivatives: HashMap::new(),
        };
        if id != self.graph.core {
            for (name, d) in &self.names[usize::from(self.graph.core)].values {
                if d.public { scope.imported.insert(false, name, d.clone(), d.span)?; }
            }
        }
        let node = &self.graph.nodes[usize::from(id)];
        for (import, ids) in &node.imports {
            let dependencies: Vec<_> = ids.iter().map(|&id| &self.names[usize::from(id)]).collect();
            let last = import.path.last().expect("parsed nonempty import");
            match &import.binding {
                ImportBinding::Module(alias) => {
                    let name = alias.as_ref().unwrap_or(last);
                    if let Some((_, first)) = scope.modules.insert(&name.name, (dependencies, name.span)) {
                        return Err(e011(name.span, format!("module alias `{}` is bound twice", name.name), "choose distinct module aliases")
                            .note(first, "first import here"));
                    }
                    if import.path[0].name == "std" && matches!(import.path[1].name.as_str(), "math" | "color" | "quant") {
                        scope.intrinsic_modules.insert(name.name.as_str(), import);
                    }
                    // Old engine selections exposed their authored renderer callbacks.
                    if import.path[0].name == "engines" {
                        for &dep in &scope.modules[name.name.as_str()].0 {
                            for (n, d) in &dep.values {
                                if d.public && !n.starts_with(char::is_uppercase) {
                                    scope.imported.insert(false, n, d.clone(), import.span)?;
                                }
                            }
                        }
                    }
                }
                ImportBinding::Selected(selected) => {
                    scope.selected_from.extend(dependencies.iter().copied());
                    for n in selected {
                        let mut found = false;
                        for dep in &dependencies {
                            for space in [false, true] {
                                if let Some(d) = dep.table(space).get(&n.name) {
                                    if !d.public { return Err(private(n.span, &n.name, d.span)); }
                                    scope.imported.insert(space, &n.name, d.clone(), n.span)?;
                                    found = true;
                                }
                            }
                        }
                        if found || intrinsic_alias(import, &n.name) { continue; }
                        if let Some(decl) = self.stock_public.get(&n.name) {
                            scope.imported.insert(false, &n.name, decl.clone(), n.span)?;
                            continue;
                        }
                        if crate::check::builtin_names().any(|b| b == n.name) {
                            return Err(e011(n.span, format!("`{}` is a builtin, not a member of this module", n.name),
                                "builtins are always in scope; remove it from the import list"));
                        }
                        if let Some(module) = exporter(&self.graph.root, &n.name) {
                            return Err(e011(n.span, format!("`{}` is not exported here; `{module}` exports it", n.name),
                                format!("import it with `use {module}::{{{}}}`", n.name)));
                        }
                        return Err(error(n.span, &n.name));
                    }
                }
                ImportBinding::Wildcard => {
                    for dep in dependencies {
                        for space in [false, true] {
                            for (name, d) in dep.table(space) {
                                if d.public { scope.imported.insert(space, name, d.clone(), import.span)?; }
                            }
                        }
                    }
                }
                ImportBinding::Wgsl(_) => {}
            }
        }
        for item in &node.module.items {
            if let Item::Use(Import { binding: ImportBinding::Wgsl(w), .. }) = item {
                let alias = w.alias.name.as_str();
                if let Some((_, first)) = scope.modules.get(alias) {
                    return Err(e011(w.alias.span, format!("module alias `{alias}` is bound twice"), "choose distinct module aliases")
                        .note(*first, "first import here"));
                }
                let mangled = key(scope.module_path, alias);
                if let Some((_, first)) = scope.wgsl_modules.insert(alias, (mangled, w.alias.span)) {
                    return Err(e011(w.alias.span, format!("module alias `{alias}` is bound twice"), "choose distinct module aliases")
                        .note(first, "first import here"));
                }
            }
        }
        for space in [false, true] {
            for (name, d) in own.table(space) {
                if let Some(previous) = scope.imported.table(space).get(name) {
                    let ns = if space { "space" } else { "name" };
                    return Err(e011(d.span, format!("{ns} `{name}` also imported"), "use a qualified import or rename the declaration")
                        .note(previous.span, "imported declaration here"));
                }
            }
        }
        Ok(scope)
    }
}

fn intrinsic_alias(import: &Import, name: &str) -> bool {
    import.path[0].name == "std" && match import.path[1].name.as_str() {
        "quant" => crate::quant::Quant::resolve(name).is_some(),
        "math" => name == "TAU",
        _ => false,
    }
}

struct Scope<'a> {
    own: &'a Names,
    module_path: &'a str,
    bare: &'a HashSet<String>,
    bare_spaces: &'a HashSet<String>,
    stock_public: &'a HashMap<String, Decl>,
    imported: Names,
    modules: HashMap<&'a str, (Vec<&'a Names>, Span)>,
    wgsl_modules: HashMap<&'a str, (String, Span)>,
    /// Modules the file imports a selected list from.
    selected_from: Vec<&'a Names>,
    intrinsic_modules: HashMap<&'a str, &'a Import>,
    derivatives: HashMap<String, String>,
}

impl Scope<'_> {
    fn resolve(&self, name: &str, span: Span, space: bool) -> Res<Option<String>> {
        if let Some(derived) = self.derivatives.get(name) { return Ok(Some(derived.clone())); }
        if let Some((alias, member)) = name.split_once("::") {
            if !space && let Some((wgsl_key, _)) = self.wgsl_modules.get(alias) {
                return Ok(Some(format!("{wgsl_key}::{member}")));
            }
            let (modules, _) = self.modules.get(alias).ok_or_else(|| error(span, alias))?;
            for module in modules {
                if let Some(decl) = module.table(space).get(member) {
                    if !decl.public { return Err(private(span, member, decl.span)); }
                    return Ok(Some(decl.key.clone()));
                }
            }
            if self.intrinsic_modules.get(alias).is_some_and(|import| intrinsic_alias(import, member)) {
                return Ok(Some(member.to_owned()));
            }
            return Err(error(span, name));
        }
        let bare = if space { self.bare_spaces } else { self.bare };
        if let Some(decl) = self.own.table(space).get(name).or_else(|| self.imported.table(space).get(name)) {
            return Ok(Some(decl.key.clone()));
        }
        if let Some((kind, helper)) = name.split_once('#') && let Some(decl) = self.own.values.get(kind) {
            return Ok(Some(format!("{}#{helper}", decl.key)));
        }
        if !space && let Some(decl) = self.stock_public.get(name) { return Ok(Some(decl.key.clone())); }
        if !space {
            let mut found = self.selected_from.iter().filter_map(|m| m.values.get(name).filter(|d| d.public));
            if let (Some(decl), None) = (found.next(), found.next()) { return Ok(Some(decl.key.clone())); }
        }
        if bare.contains(name) { return Err(error(span, name)); }
        Ok(None)
    }

    fn ident(&self, n: &mut Ident) -> Res<()> {
        if let Some(key) = self.resolve(&n.name, n.span, false)? { n.name = key; }
        Ok(())
    }

    fn space(&self, n: &mut SpaceRef, locals: &[String]) -> Res<()> {
        if !n.var && !locals.contains(&n.name) && let Some(key) = self.resolve(&n.name, n.span, true)? { n.name = key; }
        Ok(())
    }

    fn ty(&self, ty: &mut TyExpr, locals: &[String]) -> Res<()> {
        match ty {
            // Renderer recipes bind this ABI type when the complete program is linked.
            TyExpr::Name(n) if n.name == "Radiance" || n.name.starts_with(GPU_HANDLE_PREFIX) => Ok(()),
            TyExpr::Name(n) | TyExpr::Table(n) => self.ident(n),
            TyExpr::Array(ty, _, _) => self.ty(ty, locals),
            TyExpr::Geo(_, n) | TyExpr::Field(n) | TyExpr::Frame(n) => self.space(n, locals),
            TyExpr::Xform(a, b) => { self.space(a, locals)?; self.space(b, locals) }
        }
    }

    fn expr(&self, e: &mut Expr, locals: &[String]) -> Res<()> {
        match &mut e.kind {
            ExprKind::Name(n) if n.starts_with(SHAPE_NORMAL_PREFIX) => {
                return Err(Diag::new(Code::E003, e.span, "shape geometry reads the material normal",
                    "use the normal in a material binding after `with`"));
            }
            ExprKind::Name(n) if !locals.contains(n) => {
                if let Some(key) = self.resolve(n, e.span, false)? { *n = key; }
            }
            ExprKind::Name(_) | ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::String(_) => {}
            ExprKind::Call { callee, args } => { self.ident(callee)?; self.args(args, locals)?; }
            ExprKind::Ctor { ty, args } => { self.ty(ty, locals)?; self.args(args, locals)?; }
            ExprKind::FiniteDiff { function, args, .. } => { self.ident(function)?; self.args(args, locals)?; }
            ExprKind::Member(base, _) | ExprKind::Unary(_, base) => self.expr(base, locals)?,
            ExprKind::Binary(_, a, b) | ExprKind::Index(a, b) => { self.expr(a, locals)?; self.expr(b, locals)?; }
            ExprKind::If { condition, then, otherwise, cases } => {
                self.expr(condition, locals)?;
                if let Some(cases) = cases { for (_, value) in &mut cases.rest { self.expr(value, locals)?; } }
                self.arm(then, locals)?;
                self.arm(otherwise, locals)?;
            }
            ExprKind::Unproved { step_scale, body } => { self.expr(step_scale, locals)?; self.arm(body, locals)?; }
        }
        Ok(())
    }

    fn arm(&self, arm: &mut ExprBlock, locals: &[String]) -> Res<()> {
        let mut locals = locals.to_vec();
        self.block(&mut arm.body, &mut locals)?;
        self.expr(&mut arm.value, &locals)
    }
    fn args(&self, args: &mut [Arg], locals: &[String]) -> Res<()> {
        for arg in args { self.expr(&mut arg.value, locals)?; }
        Ok(())
    }
    fn fields(&self, fields: &mut [(Ident, Expr)], locals: &[String]) -> Res<()> {
        for (_, expr) in fields { self.expr(expr, locals)?; }
        Ok(())
    }
    fn block(&self, block: &mut Block, locals: &mut Vec<String>) -> Res<()> {
        for stmt in &mut block.stmts { self.stmt(stmt, locals)?; }
        Ok(())
    }
    fn scoped_block(&self, body: &mut Block, locals: &[String], var: &str) -> Res<()> {
        let mut inside = locals.to_vec();
        inside.push(var.to_owned());
        self.block(body, &mut inside)
    }

    fn stmt(&self, stmt: &mut Stmt, locals: &mut Vec<String>) -> Res<()> {
        match stmt {
            Stmt::Let { name, ty, value, .. } => {
                if let Some(ty) = ty { self.ty(ty, locals)?; }
                self.expr(value, locals)?;
                locals.push(name.name.clone());
            }
            Stmt::Assign { target, value, .. } => { self.expr(target, locals)?; self.expr(value, locals)?; }
            Stmt::Map { name, head, stages } => {
                self.expr(head, locals)?;
                for e in stages.iter_mut().flat_map(|(_, args)| args) { self.expr(e, locals)?; }
                locals.push(name.name.clone());
            }
            Stmt::Return(value, _) => if let Some(e) = value { self.expr(e, locals)?; },
            Stmt::If { cond, then, otherwise } => {
                self.expr(cond, locals)?;
                self.block(then, &mut locals.clone())?;
                if let Some(other) = otherwise { self.block(other, &mut locals.clone())?; }
            }
            Stmt::Each { var, values, body, .. } => {
                for e in values { self.expr(e, locals)?; }
                self.scoped_block(body, locals, &var.name)?;
            }
            Stmt::For { var, lo, hi, body, .. } => {
                self.expr(lo, locals)?;
                self.expr(hi, locals)?;
                self.scoped_block(body, locals, &var.name)?;
            }
            Stmt::Emit { kind, fields, bind, .. } => {
                self.ident(kind)?;
                self.fields(fields, locals)?;
                if let Some(n) = bind { locals.push(n.name.clone()); }
            }
            Stmt::ImportTable { kind, index, .. } => { self.ident(kind)?; self.expr(index, locals)?; }
            Stmt::Expr(e) => self.expr(e, locals)?,
        }
        Ok(())
    }

    fn range(&self, range: &mut RowRange) -> Res<()> {
        self.expr(&mut range.lo, &[])?;
        if let Some(hi) = &mut range.hi { self.expr(hi, &[])?; }
        Ok(())
    }

    fn columns(&self, fields: &mut [RowField]) -> Res<()> {
        for field in fields {
            self.ty(&mut field.ty, &[])?;
            if let Some(range) = &mut field.range { self.range(range)?; }
            if let Some(value) = &mut field.default { self.expr(value, &[])?; }
        }
        Ok(())
    }

    fn function(&self, f: &mut FnDecl) -> Res<()> {
        let mut locals: Vec<_> = f.params.iter().map(|p| p.name.name.clone()).collect();
        for p in &mut f.params {
            if let Some(default) = &mut p.default { self.expr(default, &[])?; }
            if let Some(ty) = &mut p.ty { self.ty(ty, &[])?; }
        }
        if let Some(ty) = &mut f.ret { self.ty(ty, &[])?; }
        for expr in f.attrs.iter_mut().flat_map(|a| &mut a.args) { self.expr(expr, &locals)?; }
        self.block(&mut f.body, &mut locals)?;
        if let Some(raw) = &mut f.raw {
            let mut resolved = String::with_capacity(raw.body.len());
            for token in raw.body.split_inclusive(|c: char| !(c.is_ascii_alphanumeric() || c == '_')) {
                let word = token.trim_end_matches(|c: char| !(c.is_ascii_alphanumeric() || c == '_'));
                if let Some(name) = word.strip_prefix("loft_user_") {
                    let key = self.resolve(name, f.name.span, false)?.ok_or_else(|| error(f.name.span, name))?;
                    resolved.push_str(&crate::references::fn_symbol(&key));
                    raw.references.push(Ident { name: key, span: f.name.span });
                    resolved.push_str(&token[word.len()..]);
                } else { resolved.push_str(token); }
            }
            raw.body = resolved;
        }
        Ok(())
    }

    fn dirty_name(&self, n: &mut Ident, params: &[String]) -> Res<()> {
        if !params.contains(&n.name) && !DIRTY_KEYWORDS.contains(&n.name.as_str()) { self.ident(n)?; }
        Ok(())
    }

    fn trigger(&self, trigger: &mut ScheduleTrigger, params: &[String]) -> Res<()> {
        match trigger {
            ScheduleTrigger::Load => Ok(()),
            ScheduleTrigger::Dirty(names) => { for n in names { self.dirty_name(n, params)?; } Ok(()) }
            ScheduleTrigger::Every { period, phase, .. } => {
                self.expr(period, params)?;
                if let Some(p) = phase { self.expr(p, params)?; }
                Ok(())
            }
        }
    }

    fn check_pass_block_spread(block: &Block) -> Res<()> {
        if let [Stmt::Expr(Expr { kind: ExprKind::Call { args, .. }, .. })] = block.stmts.as_slice()
            && let Some(arg) = args.iter().find(|arg| arg.is_spread())
        {
            return Err(Diag::new(Code::E003, arg.value.span, "a pass operation cannot take a record spread", "give the dispatch or draw arguments directly"));
        }
        Ok(())
    }

    fn schedule_pass(&self, pass: &mut PassDecl, params: &[String]) -> Res<()> {
        if let Some(BakeClock::Dirty(names)) = &mut pass.clock { for n in names { self.dirty_name(n, params)?; } }
        if let Some(trig) = &mut pass.trigger { self.trigger(trig, params)?; }
        if let Some(rep) = &mut pass.repeat {
            self.expr(&mut rep.count, params)?;
            if let Some(cond) = &mut rep.cond {
                if !params.contains(&cond.table.name) { self.ident(&mut cond.table)?; }
                self.expr(&mut cond.offset, params)?;
            }
            let mut inner = params.to_vec();
            inner.push(rep.var.name.clone());
            for child in &mut rep.passes { self.schedule_pass(child, &inner)?; }
            return self.schedule_items(&mut rep.items, &inner);
        }
        if let Some(fuse) = &mut pass.fuse {
            if let Some(out) = &mut fuse.output && !params.contains(&out.name) { self.ident(out)?; }
            let mut local_bindings = params.to_vec();
            for stmt in &mut fuse.stmts {
                match &mut stmt.input {
                    FuseInput::Target(id) => if !local_bindings.contains(&id.name) { self.ident(id)?; },
                    FuseInput::Add(ids) => for id in ids { if !local_bindings.contains(&id.name) { self.ident(id)?; } },
                }
                for stage in &mut stmt.stages {
                    if !local_bindings.contains(&stage.callee.name) { self.ident(&mut stage.callee)?; }
                    self.args(&mut stage.args, &local_bindings)?;
                }
                if let Some(bind) = &stmt.bind { local_bindings.push(bind.name.clone()); }
            }
            return Ok(());
        }
        if pass.resources.is_none() && !params.contains(&pass.verb.name) { self.ident(&mut pass.verb)?; }
        for arg in &mut pass.args {
            if !(pass.verb.name == "table" && arg.name.as_ref().is_some_and(|n| n.name == "lifetime")) { self.expr(&mut arg.value, params)?; }
        }
        for (name, args) in &mut pass.body { self.ident(name)?; self.args(args, params)?; }
        if let Some(res) = &mut pass.resources {
            Self::check_pass_block_spread(&res.body)?;
            for t in &res.tiers { Self::check_pass_block_spread(&t.body)?; }
            for tex in res.reads.iter_mut().chain(&mut res.writes).filter(|t| !params.contains(&t.name)) { self.ident(tex)?; }
            for v in res.read_views.iter_mut().chain(&mut res.write_views) {
                if !params.contains(&v.table.name) { self.ident(&mut v.table)?; }
                self.expr(&mut v.offset, params)?; self.expr(&mut v.size, params)?;
            }
            self.block(&mut res.body, &mut params.to_vec())?;
            for tier in &mut res.tiers { self.block(&mut tier.body, &mut params.to_vec())?; }
        }
        Ok(())
    }

    fn schedule_items(&self, items: &mut [ScheduleItem], params: &[String]) -> Res<()> {
        for item in items {
            match item {
                ScheduleItem::Pass(p) => self.schedule_pass(p, params)?,
                ScheduleItem::BuildForRange { var, lo, hi, body, .. } => {
                    self.expr(lo, params)?; self.expr(hi, params)?;
                    let mut inner = params.to_vec(); inner.push(var.name.clone());
                    self.schedule_items(body, &inner)?;
                }
                ScheduleItem::BuildForEach { var, values, body, .. } => {
                    for v in values { self.expr(v, params)?; }
                    let mut inner = params.to_vec(); inner.push(var.name.clone());
                    self.schedule_items(body, &inner)?;
                }
                ScheduleItem::BuildIf { cond, then, otherwise, .. } => {
                    self.expr(cond, params)?; self.schedule_items(then, params)?; self.schedule_items(otherwise, params)?;
                }
            }
        }
        Ok(())
    }

    fn item(&self, item: &mut Item) -> Res<()> {
        match item {
            Item::Use(Import { binding: ImportBinding::Wgsl(w), .. }) => {
                for (_, expr) in &mut w.overrides { self.expr(expr, &[])?; }
                if let Some((wgsl_key, _)) = self.wgsl_modules.get(w.alias.name.as_str()) {
                    w.alias.name.clone_from(wgsl_key);
                }
            }
            Item::Use(_) | Item::Space(_) | Item::Target(_) => {}
            Item::Fn(f) | Item::Check(f) | Item::Build(f) => self.function(f)?,
            Item::Law(l) => self.function(&mut l.f)?,
            Item::Kernel(k) => self.function(&mut k.f)?,
            Item::Bake(b) => {
                self.function(&mut b.texel)?;
                if let BakeClock::Dirty(names) = &mut b.clock { for n in names { self.dirty_name(n, &[])?; } }
                if let Some(trig) = &mut b.trigger { self.trigger(trig, &[])?; }
            }
            Item::TypeAlias(_, ty) => self.ty(ty, &[])?,
            Item::Struct(_, fields) => self.columns(fields)?,
            Item::World(_, kinds) => for kind in kinds { self.ident(kind)?; },
            Item::Camera(c) => self.fields(&mut c.fields, &[])?,
            Item::Const(c) => {
                if let Some(ty) = &mut c.ty { self.ty(ty, &[])?; }
                if let Some(range) = &mut c.range { self.range(range)?; }
                self.expr(&mut c.value, &[])?;
            }
            Item::Kind(k) => {
                for p in &mut k.params {
                    self.ty(&mut p.ty, &[])?;
                    if let Some((lo, hi)) = &mut p.range { self.expr(lo, &[])?; self.expr(hi, &[])?; }
                }
                self.columns(&mut k.row)?;
                for (_, f) in &mut k.queries {
                    if f.name.name == SHAPE_TRACE { retain_trace_preamble(f); f.name.name = "trace".into(); }
                    self.function(f)?;
                }
            }
            Item::Scan(s) => {
                self.ty(&mut s.var_ty, &[])?;
                if let Some(ty) = &mut s.elem { self.ty(ty, &[])?; }
                for e in [&mut s.lo, &mut s.hi, &mut s.steps, &mut s.init] { self.expr(e, &[])?; }
                self.expr(&mut s.step, &[s.prev.name.clone(), s.at.name.clone(), s.var.name.clone()])?;
            }
            Item::Schedule(s) => {
                if let Some((_, ty)) = &mut s.radiance { self.ty(ty, &[])?; }
                let params: Vec<String> = s.params.iter().map(|p| match p {
                    ScheduleParam::One { name, .. } | ScheduleParam::Rest(name) => name.name.clone(),
                }).collect();
                for param in &mut s.params {
                    if let ScheduleParam::One { default: Some(value), .. } = param {
                        let dirty_kw = matches!(&value.kind, ExprKind::Name(n)
                            if DIRTY_KEYWORDS.contains(&n.as_str())
                                && !self.own.values.contains_key(n.as_str())
                                && !self.imported.values.contains_key(n.as_str()));
                        if !dirty_kw { self.expr(value, &[])?; }
                    }
                }
                for pass in &mut s.passes {
                    self.schedule_pass(pass, &params)?;
                }
                self.schedule_items(&mut s.items, &params)?;
            }
        }
        self.rename(item);
        Ok(())
    }

    fn rename(&self, item: &mut Item) {
        let name = match item {
            Item::Use(_) | Item::Build(_) => return,
            Item::Space(names) => {
                for n in names { if let Some(d) = self.own.spaces.get(&n.name) { n.name.clone_from(&d.key); } }
                return;
            }
            Item::Struct(n, _) | Item::TypeAlias(n, _) | Item::World(n, _) => n,
            Item::Const(x) => &mut x.name,
            Item::Fn(x) | Item::Check(x) => &mut x.name,
            Item::Kind(x) => &mut x.name,
            Item::Scan(x) => &mut x.name,
            Item::Schedule(x) => &mut x.name,
            Item::Law(x) => &mut x.f.name,
            Item::Kernel(x) => &mut x.f.name,
            Item::Camera(x) => &mut x.name,
            Item::Target(x) => &mut x.name,
            Item::Bake(x) => &mut x.texel.name,
        };
        if let Some(d) = self.own.values.get(&name.name) { name.name.clone_from(&d.key); }
    }

    fn rewrite(&mut self, module: &mut Module) -> Res<()> {
        for (f, x) in &mut module.diffs {
            let authored = format!("{}__d_{}", f.name, x.name);
            self.ident(f)?;
            self.derivatives.insert(authored, format!("{}__d_{}", f.name, x.name));
        }
        for (name, decl) in &self.own.values {
            if !name.starts_with('#') {
                module.identities.insert(decl.key.clone(), SymbolIdentity {
                    module: self.module_path.to_owned(),
                    name: name.clone(),
                    symbol: decl.key.clone(),
                });
            }
        }
        for (name, decl) in self.own.values.iter().chain(&self.imported.values) {
            if !name.starts_with('#') { module.links.push((name.clone(), decl.key.clone())); }
        }
        for item in &mut module.items { self.item(item)?; }
        Ok(())
    }
}

fn retain_trace_preamble(f: &mut FnDecl) {
    // Shape preambles are copied before linking. Drop lets used only by a material
    // leaf, so a shading-only binding never enters the distance query or its proof.
    let mut used = HashSet::new();
    f.body.stmts.reverse();
    f.body.stmts.retain(|stmt| {
        if let Stmt::Let { name, .. } = stmt && !used.remove(&name.name) { return false; }
        if let Stmt::Map { name, .. } = stmt { used.remove(&name.name); }
        let mut refs = crate::references::References::default();
        refs.statement(stmt, &mut vec![]);
        used.extend(refs.names.into_iter().map(|(name, _)| name.to_owned()));
        true
    });
    f.body.stmts.reverse();
}

pub(super) fn link(graph: &Graph) -> Res<(Vec<Module>, u32)> {
    let linker = Linker::new(graph)?;
    let (mut recipe, mut library, mut modules) = (None, vec![], Vec::with_capacity(graph.nodes.len()));
    for &id in &graph.order {
        let mut module = graph.nodes[usize::from(id)].module.clone();
        linker.scope(id)?.rewrite(&mut module)?;
        module.items.retain(|item| {
            if let Item::Schedule(s) = item && !s.params.is_empty() { library.push(s.clone()); false } else { true }
        });
        if id == graph.entry {
            for item in &mut module.items {
                if let Item::Schedule(s) = item && module.public.contains(&s.name.span) { s.implicit = true; }
            }
        } else {
            module.items.retain_mut(|item| match item {
                Item::Build(_) | Item::Camera(_) => false,
                Item::Schedule(s) => {
                    if graph.recipe.is_some_and(|(r, _)| r == id) { recipe = Some(s.clone()); }
                    false
                }
                Item::Space(names) => { names.retain(|n| !shared_space(&n.name)); !names.is_empty() }
                Item::Use(_) | Item::Struct(..) | Item::TypeAlias(..) | Item::Const(_) | Item::Fn(_)
                | Item::Kind(_) | Item::Scan(_) | Item::Law(_) | Item::Kernel(_) | Item::Check(_)
                | Item::Target(_) | Item::World(..) | Item::Bake(_) => true,
            });
        }
        // Stable ABI order is separate from the traversal and diagnostic file IDs.
        let rank = match graph.sources.files[usize::from(id)].0.as_str() {
            _ if id == graph.core => 0,
            "stdlib/geometry/mesh.loft" => 1,
            "stdlib/lighting/emitters.loft" => 2,
            "stdlib/lighting/world.loft" => 3,
            _ if id == graph.entry => 5,
            _ => 4,
        };
        modules.push((rank, module));
    }
    modules.sort_by_key(|(rank, _)| *rank);
    let mut modules = modules.into_iter().map(|(_, module)| module).collect();
    let mut next = graph.next;
    crate::defaults::schedule(&mut modules, &mut next, recipe, &library)?;
    Ok((modules, next))
}

/// The stdlib module that publicly declares `name`, read from disk on the error path only.
fn exporter(root: &std::path::Path, name: &str) -> Option<String> {
    fn walk(dir: &std::path::Path, out: &mut Vec<std::path::PathBuf>) {
        let Ok(entries) = std::fs::read_dir(dir) else { return };
        for entry in entries.flatten() {
            let path = entry.path();
            if path.is_dir() { walk(&path, out); }
            else if path.extension().is_some_and(|ext| ext == "loft") { out.push(path); }
        }
    }
    let stdlib = root.join("stdlib");
    let mut files = vec![];
    walk(&stdlib, &mut files);
    files.sort();
    files.into_iter().find_map(|path| {
        let text = std::fs::read_to_string(&path).ok()?;
        let declares = text.lines().any(|line| {
            let mut words = line.split_whitespace().skip_while(|w| *w != "pub").skip(1).skip_while(|w| *w == "build");
            words.next().is_some_and(|kind| matches!(kind, "fn" | "lobe" | "kind" | "const" | "type" | "schedule"))
                && words.next().is_some_and(|w| w.split(|c: char| !(c.is_alphanumeric() || c == '_')).next() == Some(name))
        });
        let module = path.strip_prefix(&stdlib).ok()?.with_extension("");
        declares.then(|| format!("stdlib::{}", module.components()
            .map(|c| c.as_os_str().to_string_lossy().into_owned()).collect::<Vec<_>>().join("::")))
    })
}
