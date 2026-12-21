use loft_ir::{Code, Diag, Res, Span, wgsl_abi::WgslModuleAbi};
use loft_parse::ast::*;
use std::collections::{BTreeMap, BTreeSet, HashMap, HashSet};

/// The program's items by name. Built from parsed modules; cheap to rebuild.
pub struct Prog<'a> {
    pub dimensions: HashMap<Span, Dimension>,
    links: BTreeMap<(u16, &'a str), &'a str>,
    pub identities: BTreeMap<&'a str, &'a SymbolIdentity>,
    pub fns: BTreeMap<&'a str, &'a FnDecl>,
    pub kinds: BTreeMap<&'a str, &'a KindDecl>,
    /// Declaration order; a kind's index here is its stage-0 table.
    pub kind_order: Vec<&'a str>,
    pub consts: BTreeMap<&'a str, &'a ConstDecl>,
    pub worlds: BTreeMap<&'a str, &'a [Ident]>,
    pub spaces: HashSet<&'a str>,
    pub structs: BTreeMap<&'a str, (&'a Ident, &'a [RowField])>,
    pub aliases: BTreeMap<&'a str, (&'a Ident, &'a TyExpr)>,
    pub scans: BTreeMap<&'a str, &'a ScanDecl>,
    pub schedule: Option<&'a ScheduleDecl>,
    pub kernels: BTreeMap<&'a str, &'a KernelDecl>,
    pub bakes: BTreeMap<&'a str, &'a BakeDecl>,
    pub targets: BTreeMap<&'a str, crate::check::Target>,
    pub laws: BTreeMap<&'a str, &'a LawDecl>,
    pub checks: BTreeMap<&'a str, &'a FnDecl>,
    pub wgsl_uses: BTreeMap<&'a str, &'a WgslUse>,
    pub wgsl_abis: BTreeMap<&'a str, &'a WgslModuleAbi>,
}

/// One uniform `vec4<f32>` slot in `loft_params` (starting at slot 3, after sun/zenith/horizon).
/// Scalar `param x: f = ...` has `field: None, width: 1`.
/// Struct `param look: LookCfg = ...` expands to one `ParamField` per struct column in declaration order,
/// with `full_name == "{const_name}.{field_name}"` and `width` in `1..=4` (f32 / vec2f / vec3f / vec4f).
#[derive(Clone, Debug)]
pub struct ParamField<'a> {
    pub full_name: String,
    pub const_name: &'a str,
    pub field: Option<&'a RowField>,
    /// Scalar bounds live on the declaration, grouped bounds on each individual field.
    pub range: Option<&'a RowRange>,
    pub decl: &'a ConstDecl,
    pub slot: usize,
    pub width: u8,
}

fn param_field_width(ty: &TyExpr, aliases: &BTreeMap<&str, (&Ident, &TyExpr)>, depth: u8) -> Option<u8> {
    if depth >= 8 { return None; }
    let TyExpr::Name(n) = ty else { return None };
    match n.name.as_str() {
        "f32" => Some(1),
        "vec2f" => Some(2),
        "vec3f" | "Radiance" => Some(3),
        "vec4f" => Some(4),
        other => aliases.get(other).and_then(|(_, target)| param_field_width(target, aliases, depth + 1)),
    }
}

impl<'a> Prog<'a> {
    pub fn index(modules: &'a [Module]) -> Res<Prog<'a>> {
        let mut p = Prog {
            dimensions: modules.iter().flat_map(|m| m.dimensions.iter().copied()).collect(),
            links: modules.iter().filter_map(|m| m.file.map(|file| (file, &m.links)))
                .flat_map(|(file, links)| links.iter().map(move |(name, key)| ((file, name.as_str()), key.as_str()))).collect(),
            identities: modules.iter().flat_map(|m| m.identities.iter().map(|(k, v)| (k.as_str(), v))).collect(),
            fns: BTreeMap::new(), kinds: BTreeMap::new(), kind_order: vec![], consts: BTreeMap::new(),
            worlds: BTreeMap::new(), spaces: HashSet::new(), structs: BTreeMap::new(), aliases: BTreeMap::new(),
            scans: BTreeMap::new(), kernels: BTreeMap::new(), bakes: BTreeMap::new(), targets: BTreeMap::new(),
            schedule: None, laws: BTreeMap::new(), checks: BTreeMap::new(),
            wgsl_uses: BTreeMap::new(),
            wgsl_abis: modules.iter().flat_map(|m| m.wgsl_abis.iter().map(|(k, v)| (k.as_str(), v))).collect(),
        };
        let mut seen: BTreeMap<&str, Span> = BTreeMap::new();
        let mut name = |n: &'a Ident| -> Res<()> {
            if let Some(prev) = seen.insert(&n.name, n.span) {
                return Err(Diag::new(Code::E011, n.span, format!("`{}` is declared twice", n.name), "rename one").note(prev, "first declared here"));
            }
            Ok(())
        };
        for item in modules.iter().flat_map(|m| &m.items) {
            match item {
                Item::Space(names) => for n in names {
                    if !p.spaces.insert(&n.name) {
                        return Err(Diag::new(Code::E011, n.span, format!("space `{}` is declared twice", n.name), "declare it once"));
                    }
                },
                Item::Use(Import { binding: ImportBinding::Wgsl(w), .. }) => {
                    p.wgsl_uses.insert(&w.alias.name, w);
                }
                Item::Use(_) | Item::Camera(_) => {}
                Item::Target(t) => { name(&t.name)?; p.targets.insert(&t.name.name, crate::check::target(t)?); }
                Item::World(n, kinds) => {
                    name(n)?;
                    let mut uniq = HashSet::new();
                    for kind in kinds {
                        if !uniq.insert(&kind.name) {
                            return Err(Diag::new(Code::E003, kind.span, "duplicate world kind", "list each world kind once"));
                        }
                    }
                    p.worlds.insert(&n.name, kinds.as_slice());
                }
                Item::Bake(b) => { name(&b.texel.name)?; p.fns.insert(&b.texel.name.name, &b.texel); p.bakes.insert(&b.texel.name.name, b); }
                Item::Kernel(k) => { name(&k.f.name)?; p.kernels.insert(&k.f.name.name, k); }
                Item::Law(l) => { name(&l.f.name)?; p.laws.insert(&l.f.name.name, l); }
                Item::Check(f) => { name(&f.name)?; p.checks.insert(&f.name.name, f); }
                Item::Struct(n, fields) => { name(n)?; p.structs.insert(&n.name, (n, fields)); }
                Item::TypeAlias(n, ty) => { name(n)?; p.aliases.insert(&n.name, (n, ty)); }
                Item::Const(c) => { name(&c.name)?; p.consts.insert(&c.name.name, c); }
                Item::Build(f) | Item::Fn(f) => { name(&f.name)?; p.fns.insert(&f.name.name, f); }
                Item::Kind(k) => { name(&k.name)?; p.kinds.insert(&k.name.name, k); p.kind_order.push(&k.name.name); }
                Item::Scan(sc) => { name(&sc.name)?; p.scans.insert(&sc.name.name, sc); }
                Item::Schedule(s) => {
                    if let Some(prev) = p.schedule {
                        return Err(Diag::new(Code::E520, s.name.span, "a program has one schedule", "remove one").note(prev.name.span, "first schedule here"));
                    }
                    p.schedule = Some(s);
                }
            }
        }
        for kind in p.worlds.values().copied().flatten() {
            if !p.kinds.contains_key(kind.name.as_str()) {
                return Err(Diag::new(Code::E011, kind.span, format!("unknown world kind {}", kind.name), "declare the kind before using it in the world"));
            }
        }
        if let Some((n, target)) = p.schedule.and_then(|s| s.radiance.as_ref()) { p.aliases.insert(&n.name, (n, target)); }
        Ok(p)
    }

    pub fn linked(&self, owner: Span, name: &str) -> Res<&'a str> {
        if let Some(&key) = self.links.get(&(owner.file, name)) { return Ok(key); }
        let keys: BTreeSet<&'a str> = self.links.iter().filter(|((_, n), _)| *n == name).map(|(_, &key)| key).collect();
        match keys.into_iter().collect::<Vec<&'a str>>()[..] {
            [key] => Ok(key),
            _ => Err(Diag::new(Code::E011, owner, format!("missing renderer binding `{name}`"),
                format!("import it in this file, e.g. `use stdlib::post::display::{{{name}}}`"))),
        }
    }

    pub fn continuous_params(&self) -> impl Iterator<Item = (&'a str, &'a ConstDecl)> {
        self.consts.iter().filter(|(_, c)| c.comptime && matches!(&c.ty, Some(TyExpr::Name(n)) if n.name == "f32")).map(|(&name, &c)| (name, c))
    }

    /// Deterministic BTreeMap-ordered list of all live `loft_params` slots (scalar `f` + struct `param` fields).
    /// When a program has only scalar `f` params, slots are identical to `3 + i` from `continuous_params()`.
    pub fn param_slots(&self) -> Vec<ParamField<'a>> {
        let (mut out, mut slot) = (Vec::new(), 3usize);
        for (&name, &decl) in &self.consts {
            if !decl.comptime { continue; }
            let Some(TyExpr::Name(n)) = &decl.ty else { continue };
            if n.name == "f32" {
                out.push(ParamField { full_name: name.to_owned(), const_name: name, field: None, range: decl.range.as_ref(), decl, slot, width: 1 });
                slot += 1;
            } else if let Some(&(_, fields)) = self.structs.get(n.name.as_str()) {
                for rf in fields {
                    let width = param_field_width(&rf.ty, &self.aliases, 0).unwrap_or(1);
                    out.push(ParamField { full_name: format!("{name}.{}", rf.name.name), const_name: name, field: Some(rf), range: rf.range.as_ref(), decl, slot, width });
                    slot += 1;
                }
            }
        }
        out
    }

    pub fn param_slot(&self, name: &str) -> Option<usize> {
        self.param_slots().into_iter().find(|p| p.full_name == name).map(|p| p.slot)
    }

    /// If `name` is a struct `param`, returns `(struct_name, Vec<(slot, width)>)` in field declaration order.
    pub fn struct_param_slots(&self, name: &str) -> Option<(&'a str, Vec<(usize, u8)>)> {
        let decl = self.consts.get(name)?;
        if !decl.comptime { return None; }
        let Some(TyExpr::Name(sn)) = &decl.ty else { return None };
        if !self.structs.contains_key(sn.name.as_str()) { return None; }
        let fields = self.param_slots().into_iter().filter(|p| p.const_name == name).map(|p| (p.slot, p.width)).collect();
        Some((sn.name.as_str(), fields))
    }

    /// If `const_name` is a struct `param` with column `field_name`, returns `(slot, width)`.
    pub fn struct_param_field(&self, const_name: &str, field_name: &str) -> Option<(usize, u8)> {
        self.param_slots().into_iter()
            .find(|p| p.const_name == const_name && p.field.is_some_and(|f| f.name.name == field_name))
            .map(|p| (p.slot, p.width))
    }

    pub fn param_word(&self, name: &str) -> Option<usize> { self.param_slot(name).map(|slot| slot * 4) }
    pub fn kind_index(&self, name: &str) -> usize { self.kind_order.iter().position(|k| *k == name).expect("checked kind") }

    /// Clean `(module, name, symbol)` identity for a linked symbol (never leaks `loft_m_<hex>_*` as `name`).
    pub fn symbol_identity(&self, symbol: &str) -> SymbolIdentity {
        if let Some(id) = self.identities.get(symbol) {
            return (*id).clone();
        }
        crate::diagnostics::decode_symbol_identity(symbol)
    }

    pub fn runtime_constant(&self, name: &str) -> bool {
        let (mut pending, mut known) = (vec![name], HashSet::new());
        while let Some(name) = pending.pop() {
            if !known.insert(name) { continue; }
            let mut refs = crate::references::References::default();
            refs.expr(&self.consts[name].value, &[]);
            if matches!(self.consts[name].value.kind, ExprKind::If { .. }) || refs.has_match || !refs.calls.is_empty()
                || refs.names.iter().any(|(n, _)| *n == "time" || self.param_slot(n).is_some() || self.struct_param_slots(n).is_some())
            {
                return true;
            }
            pending.extend(refs.names.into_iter().map(|(n, _)| n).filter(|n| self.consts.contains_key(n)));
        }
        false
    }
}

/// The space a kind's queries are asked in: the surface's point, or the first point parameter.
pub fn kind_space(k: &KindDecl) -> &str {
    let t = match k.queries.iter().find(|(q, _)| *q != QueryKind::Bound) {
        Some((QueryKind::Surface, f)) => f.ret.as_ref(),
        Some((QueryKind::Visible | QueryKind::Trace | QueryKind::Material, f)) => f.params.get(1).and_then(|p| p.ty.as_ref()),
        Some((QueryKind::Bound, _)) | None => None,
    };
    match t { Some(TyExpr::Geo(_, s)) => &s.name, _ => "World" }
}

/// The row field that places a kind asked in its own space (`Xform[S -> World]`), checked to be unique.
pub fn pose_field(k: &KindDecl) -> Option<usize> {
    let s = if k.name.name == "Mesh" && k.queries.is_empty() { "Local" } else { kind_space(k) };
    if s == "World" { return None; }
    k.row.iter().position(|f| matches!(&f.ty, TyExpr::Xform(a, b) if a.name == s && b.name == "World"))
}

/// The light direction the twin evaluates materials under (world, normalised in use).
pub const TWIN_LIGHT: [f32; 3] = [0.3, 0.8, 0.5];

pub fn unit(v: [f32; 3]) -> [f32; 3] {
    let l = (v[0] * v[0] + v[1] * v[1] + v[2] * v[2]).sqrt();
    v.map(|x| x / l)
}

/// Explicit finite differences inside an opted-out geometry expression.
pub fn finite_diff_parameter(f: &FnDecl, parameter: &Ident) -> usize {
    if parameter.name.is_empty() { return 0; }
    f.params.iter().position(|p| p.name.name == parameter.name).expect("checked parameter")
}

pub const FINITE_DIFF_STEP: f32 = 1e-3;
