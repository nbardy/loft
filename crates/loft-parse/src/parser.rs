//! Recursive descent over flat tokens. Newlines are virtual separators;
//! all expression and diagnostic spans still address the original UTF-8.
use crate::ast::*;
use crate::lex::{Kind, Lex, lex, unit};
use loft_ir::{Code, Diag, Res, Span};
use std::collections::{BTreeSet, HashMap, HashSet};

pub fn parse(file: u16, source: &str, next: &mut u32) -> Res<Module> {
    let mut p = Parser {
        tokens: lex(file, source)?, at: 0, next,
        module: Module { file: Some(file), ..Module::default() },
        generics: HashSet::new(), fields: HashSet::new(), locals: HashSet::new(), maps: HashSet::new(),
        geometry: false, in_opt_out: false, proof: GeometryProof::Required,
        derivatives: vec![], kind_helpers: HashMap::new(), trace_normal: None, before_block: None,
    };
    p.seps();
    while !p.is("") {
        let attrs = p.shader_attrs()?;
        let public = p.eat("pub");
        let item = if attrs.is_empty() {
            p.item(public)?
        } else {
            p.expect("fn")?;
            let mut f = p.function(false, public, false, attrs)?;
            if let Some(ShaderStage::Compute(_)) = f.shader_stage()? {
                // Naga reads exactly three numeric arguments even if Loft omits trailing axes.
                let attr = &mut f.attrs[0];
                while attr.args.len() < 3 { attr.args.push(p.num(1.0, false, attr.name.span)); }
            }
            Item::Fn(f)
        };
        let names = item.declarations();
        if let Some(body) = names.first().and_then(|n| p.module.bodies.get_mut(&n.span)) {
            body.hi = p.tokens[p.at - 1].span.hi;
        }
        if public {
            if names.is_empty() { return p.err("a named declaration after pub"); }
            p.module.public.extend(names.iter().map(|n| n.span));
        }
        p.module.items.push(item);
        p.end()?;
    }
    p.module.diffs = p.derivatives;
    Ok(p.module)
}

struct Parser<'a, 'b> {
    tokens: Vec<Lex<'a>>,
    at: usize,
    next: &'b mut u32,
    module: Module,
    generics: HashSet<String>,
    fields: HashSet<String>,
    locals: HashSet<String>,
    maps: HashSet<String>,
    geometry: bool,
    in_opt_out: bool,
    proof: GeometryProof,
    derivatives: Vec<(Ident, Ident)>,
    kind_helpers: HashMap<String, String>,
    trace_normal: Option<String>,
    before_block: Option<usize>,
}

#[derive(Clone, Copy)]
enum Csg { Union, Intersect, Subtract }

impl Csg {
    fn negate_for_min(self, first: bool) -> bool {
        match self { Self::Union => false, Self::Intersect => true, Self::Subtract => first }
    }
}

enum Shape {
    Leaf { distance: Expr, material: Expr },
    Group { op: Csg, width: Option<Expr>, parts: Vec<Shape>, span: Span },
}

fn named(name: &str, span: Span) -> Ident { Ident { name: name.into(), span } }
fn ty(name: &str, span: Span) -> TyExpr { TyExpr::Name(named(name, span)) }
fn diag(code: Code, span: Span, msg: impl Into<String>, fix: impl Into<String>) -> Diag { Diag::new(code, span, msg, fix) }
fn fn_decl(name: Ident, params: Vec<Param>, ret: Option<TyExpr>, body: Block) -> FnDecl {
    FnDecl { comptime: false, attrs: vec![], name, params, ret, body, raw: None }
}
fn shape_query_conflict(span: Span) -> Diag {
    diag(Code::E405, span, "shape supplies both trace and material", "declare one shape or write separate trace and material queries")
}
fn csg_let(stmts: &mut Vec<Stmt>, value: Expr, ty: TyExpr) -> Ident {
    let name = named(&format!("#csg_value_{}", value.id), value.span);
    stmts.push(Stmt::Let { mutable: false, name: name.clone(), ty: Some(ty), value });
    name
}

impl<'src> Parser<'src, '_> {
    fn cur(&self) -> Lex<'src> { self.tokens[self.at] }
    fn is(&self, s: &str) -> bool { self.cur().text == s }
    fn peek_is(&self, offset: usize, s: &str) -> bool { self.tokens.get(self.at + offset).is_some_and(|t| t.text == s) }
    fn pop(&mut self) -> Lex<'src> {
        let i = self.at;
        if self.tokens[i].kind != Kind::End { self.at += 1; }
        self.tokens[i]
    }
    fn eat(&mut self, s: &str) -> bool { if self.is(s) { self.pop(); true } else { false } }
    fn err<T>(&self, msg: &str) -> Res<T> {
        Err(diag(Code::E001, self.cur().span, format!("expected {msg}, found `{}`", self.cur().text), format!("write {msg} here")))
    }
    fn expect(&mut self, s: &str) -> Res<()> { if self.eat(s) { Ok(()) } else { self.err(s) } }
    fn seps(&mut self) { while self.eat(";") {} }
    fn end(&mut self) -> Res<()> {
        if self.is("}") || self.is("") { return Ok(()); }
        self.expect(";")?;
        self.seps();
        Ok(())
    }
    fn comma_list<T>(&mut self, close: &str, mut item: impl FnMut(&mut Self) -> Res<T>) -> Res<Vec<T>> {
        let mut out = vec![];
        while !self.eat(close) {
            out.push(item(self)?);
            if !self.eat(",") { self.expect(close)?; break; }
        }
        Ok(out)
    }
    fn ident(&mut self) -> Res<Ident> {
        if self.cur().kind != Kind::Word { return self.err("an identifier"); }
        let t = self.pop();
        Ok(named(t.text, t.span))
    }
    fn reference(&mut self) -> Res<Ident> {
        let mut name = self.ident()?;
        if self.eat("::") {
            let member = self.ident()?;
            name.name.push_str("::");
            name.name.push_str(&member.name);
            name.span = name.span.to(member.span);
        }
        Ok(name)
    }
    fn node(&mut self, span: Span, kind: ExprKind) -> Expr {
        let id = *self.next;
        *self.next += 1;
        Expr { id, span, kind }
    }
    fn num(&mut self, value: f64, float: bool, span: Span) -> Expr {
        self.node(span, ExprKind::Num { value, suffix: NumSuffix::None, text: value.to_string(), float })
    }
    fn space(&mut self) -> Res<SpaceRef> {
        let n = self.reference()?;
        Ok(SpaceRef { var: self.generics.contains(&n.name), name: n.name, span: n.span })
    }
    fn parse_table_generic(&mut self) -> Res<TyExpr> {
        self.expect("<")?;
        let row = self.reference()?;
        self.expect(">")?;
        Ok(TyExpr::Table(row))
    }
    fn ty(&mut self) -> Res<TyExpr> {
        let span = self.cur().span;
        if self.eat("array") {
            self.expect("[")?;
            let element = self.ty()?;
            self.expect(",")?;
            let count = self.integer()?;
            let span = span.to(self.cur().span);
            self.expect("]")?;
            return Ok(TyExpr::Array(Box::new(element), count, span));
        }
        if self.eat("[") {
            let inner = self.ty()?;
            if self.eat(";") {
                let count = self.integer()?;
                let end = self.cur().span;
                self.expect("]")?;
                return Ok(TyExpr::Array(Box::new(inner), count, span.to(end)));
            }
            self.expect("]")?;
            return match inner {
                TyExpr::Name(t) => Ok(TyExpr::Table(t)),
                TyExpr::Array(..) | TyExpr::Geo(..) | TyExpr::Xform(..) | TyExpr::Field(_) | TyExpr::Frame(_) | TyExpr::Table(_) =>
                    Err(diag(Code::E001, span, "expected a kind/struct name for table type `[K]` or `; N]` for array type", "write `[Kind]` or `[f; 4]`")),
            };
        }
        if self.is("Table") && self.peek_is(1, "<") {
            self.pop();
            return self.parse_table_generic();
        }
        if unit(self.cur().text) || self.is("1") {
            let (mut dim, mut sign) = ([0.; 4], 1.);
            loop {
                if !unit(self.cur().text) && !self.is("1") { return self.err("a unit atom"); }
                let atom = self.pop();
                let mut power = sign;
                if self.eat("^") {
                    if self.eat("-") { power = -power; }
                    power *= f64::from(self.integer()?);
                }
                add_unit(&mut dim, atom.text, power);
                if self.eat("/") { sign = -1.; } else if self.eat("*") { sign = 1.; } else { break; }
            }
            self.module.dimensions.push((span, dim));
            return Ok(ty("f32", span));
        }
        let n = self.reference()?;
        if matches!(n.name.as_str(), "Pt" | "Vec" | "Dir" | "Norm" | "Xform" | "Field") {
            return Err(diag(Code::E001, n.span, "Syntax A type in E+ source",
                "write p3@Space, v3@Space, d3@Space, n3@Space or xf@A>B"));
        }
        if self.eat("@") {
            let a = self.space()?;
            return Ok(match n.name.as_str() {
                "xf" => { self.expect(">")?; TyExpr::Xform(a, self.space()?) }
                "attach" => TyExpr::Geo(Geo::Attach, a),
                "target" => TyExpr::Geo(Geo::Target, a),
                "frame" => TyExpr::Frame(a),
                "p3" => TyExpr::Geo(Geo::Pt, a),
                "v3" => TyExpr::Geo(Geo::Vec, a),
                "d3" => TyExpr::Geo(Geo::Dir, a),
                "n3" => TyExpr::Geo(Geo::Norm, a),
                _ => return self.err("a space-qualified geometry type"),
            });
        }
        let name = TYPE_ALIASES.iter().find_map(|&(short, full)| (n.name == short).then_some(full)).unwrap_or(&n.name);
        Ok(ty(name, n.span))
    }
    fn upper_ident(&mut self) -> Res<Ident> {
        if !self.cur().text.as_bytes().first().is_some_and(u8::is_ascii_uppercase) {
            return self.err("an uppercase identifier");
        }
        self.ident()
    }
    fn column(&mut self) -> Res<RowField> {
        let name = self.ident()?;
        self.expect(":")?;
        let ty = self.ty()?;
        let range = self.range()?;
        let default = if self.eat("=") { Some(self.expr(0)?) } else { None };
        Ok(RowField { name, ty, range, default })
    }
    fn unquote_string(&mut self, what: &str) -> Res<(String, Span)> {
        let tok = self.cur();
        if tok.kind != Kind::String { return self.err(what); }
        self.pop();
        let inner = &tok.text[1..tok.text.len() - 1];
        let (mut out, mut chars) = (String::with_capacity(inner.len()), inner.chars());
        while let Some(c) = chars.next() {
            if c == '\\' {
                match chars.next() {
                    Some('\\') => out.push('\\'), Some('"') => out.push('"'),
                    Some('n') => out.push('\n'), Some('t') => out.push('\t'), Some('r') => out.push('\r'),
                    Some(_) | None => return Err(diag(Code::E001, tok.span, "invalid escape in string literal", "use valid string escapes")),
                }
            } else { out.push(c); }
        }
        if out.is_empty() { return Err(diag(Code::E001, tok.span, format!("{what} cannot be empty"), "supply a relative .wgsl path")); }
        Ok((out, tok.span))
    }
    fn resources(&mut self, keyword: &str) -> Res<(Vec<Ident>, Vec<ResourceView>, Vec<ResourceAlias>)> {
        if !self.eat(keyword) { return Ok((vec![], vec![], vec![])); }
        self.expect("[")?;
        let (mut names, mut views, mut aliases) = (vec![], vec![], vec![]);
        while !self.eat("]") {
            let index = names.len();
            let start = self.cur().span;
            if self.is("view") && self.peek_is(1, "(") {
                self.pop(); self.expect("(")?;
                let table = self.reference()?; self.expect(",")?;
                let offset = self.expr(0)?; self.expect(",")?;
                let size = self.expr(0)?;
                let end = self.cur().span; self.expect(")")?;
                views.push(ResourceView { index, table: table.clone(), offset, size, span: start.to(end) });
                names.push(table);
            } else { names.push(self.reference()?); }
            if self.eat("as") { aliases.push(ResourceAlias { index, global: self.ident()? }); }
            if !self.eat(",") { self.expect("]")?; break; }
        }
        Ok((names, views, aliases))
    }
    fn integer(&mut self) -> Res<u32> {
        let t = self.cur();
        let n = t.text.parse().map_err(|_| diag(Code::E001, t.span, "expected a nonnegative integer", "write an integer literal"))?;
        self.pop();
        Ok(n)
    }

    fn item(&mut self, public: bool) -> Res<Item> {
        let build = self.eat("build");
        let start = self.cur().span;
        if build && self.is("{") {
            let mut f = fn_decl(named(&format!("#build_{}_{}", start.file, start.lo), start), vec![], None, self.block(false)?);
            f.comptime = true;
            return Ok(Item::Build(f));
        }
        if self.eat("fn") { return Ok(Item::Fn(self.function(build, public, false, vec![])?)); }
        if build { return self.err("a build block or build fn"); }
        if self.eat("lobe") { return Ok(Item::Fn(self.function(false, public, true, vec![])?)); }
        if self.eat("space") {
            let mut ns = vec![self.ident()?];
            while self.cur().kind == Kind::Word { ns.push(self.ident()?); }
            return Ok(Item::Space(ns));
        }
        if self.eat("struct") {
            let name = self.upper_ident()?;
            self.body_start(&name);
            self.expect("{")?;
            self.seps();
            let mut fields = vec![];
            while !self.eat("}") {
                fields.push(self.column()?);
                if !self.eat(",") { self.end()?; }
                self.seps();
            }
            return Ok(Item::Struct(name, fields));
        }
        if self.eat("type") {
            let name = self.upper_ident()?;
            self.expect("=")?;
            return Ok(Item::TypeAlias(name, self.ty()?));
        }
        let parameter = self.eat("param");
        if parameter || self.eat("const") {
            let name = self.ident()?;
            let ty = if self.eat(":") { Some(self.ty()?) } else { None };
            self.expect("=")?;
            let value = self.expr(0)?;
            let range = if parameter { self.range()? } else { None };
            return Ok(Item::Const(ConstDecl { range, comptime: parameter, name, ty, value }));
        }
        if self.eat("bake_tex") { return self.bake_tex().map(Item::Bake); }
        if self.eat("kind") { return self.kind().map(Item::Kind); }
        if self.eat("schedule") { return self.schedule().map(Item::Schedule); }
        if self.eat("world") {
            let name = self.upper_ident()?;
            self.body_start(&name);
            self.expect("{")?; self.seps(); self.expect("things")?; self.expect(":")?; self.expect("[")?; self.seps();
            let mut things = Vec::new();
            while !self.eat("]") {
                things.push(self.reference()?);
                if !self.eat(",") { self.expect("]")?; break; }
                self.seps();
            }
            self.eat(","); self.seps(); self.expect("}")?;
            return Ok(Item::World(name, things));
        }
        if self.eat("camera") {
            let name = self.ident()?;
            self.body_start(&name);
            self.expect("{")?;
            return Ok(Item::Camera(CameraDecl { name, fields: self.fields("}")? }));
        }
        if self.eat("target") { return self.target(start).map(Item::Target); }
        if self.eat("scan") { return self.scan().map(|s| Item::Scan(Box::new(s))); }
        if self.eat("kernel") { return self.kernel().map(Item::Kernel); }
        if self.eat("law") { return self.law().map(Item::Law); }
        if self.eat("check") {
            let (name, params) = (self.ident()?, self.params()?);
            self.expect("->")?;
            let ret = Some(self.ty()?);
            let body = self.named_body(&name, true)?;
            return Ok(Item::Check(fn_decl(name, params, ret, body)));
        }
        if self.eat("use") {
            if self.is("wgsl") && self.tokens.get(self.at + 1).is_some_and(|t| t.kind == Kind::String) {
                return self.parse_use_wgsl(start);
            }
            let mut path = vec![self.ident()?];
            let binding = loop {
                if !self.eat("::") { break ImportBinding::Module(self.eat("as").then(|| self.ident()).transpose()?); }
                if self.eat("*") { break ImportBinding::Wildcard; }
                if self.eat("{") {
                    let names = self.comma_list("}", Self::ident)?;
                    if names.is_empty() { return self.err("an identifier"); }
                    break ImportBinding::Selected(names);
                }
                path.push(self.ident()?);
            };
            return Ok(Item::Use(Import { path, binding, span: start.to(self.tokens[self.at - 1].span) }));
        }
        Err(diag(Code::E404, start, format!("unsupported module item `{}`", self.cur().text),
            "declare a v1 item or put row generation inside build { ... }"))
    }

    fn parse_wgsl_with(&mut self) -> Res<Vec<(Ident, String, Span)>> {
        let mut out = Vec::new();
        loop {
            let sub = self.ident()?;
            self.expect("=")?;
            let (path, span) = self.unquote_string("a WGSL substitution path")?;
            out.push((sub, path, span));
            if !self.eat(",") || self.is("as") || self.is("override") || self.is(";") || self.is("") { break; }
        }
        Ok(out)
    }

    fn parse_use_wgsl(&mut self, start: Span) -> Res<Item> {
        self.expect("wgsl")?;
        let (path, path_span) = self.unquote_string("a WGSL file path")?;
        let mut with = if self.eat("with") { self.parse_wgsl_with()? } else { vec![] };
        self.expect("as")?;
        let alias = self.ident()?;
        if with.is_empty() && self.eat("with") { with = self.parse_wgsl_with()?; }
        let overrides = if self.eat("override") {
            self.expect("{")?;
            self.fields("}")?
        } else { vec![] };
        let span = start.to(self.tokens[self.at - 1].span);
        Ok(Item::Use(Import { path: vec![], binding: ImportBinding::Wgsl(Box::new(WgslUse { path, path_span, alias, with, overrides })), span }))
    }

    fn skip_header_newlines(&mut self) { while self.cur().kind == Kind::Newline { self.pop(); } }

    fn split_trigger(trigger: Option<ScheduleTrigger>) -> (Option<BakeClock>, Option<ScheduleTrigger>) {
        match trigger {
            None => (None, None),
            Some(ScheduleTrigger::Load) => (Some(BakeClock::Load), None),
            Some(ScheduleTrigger::Dirty(names)) => (Some(BakeClock::Dirty(names)), None),
            Some(trig @ ScheduleTrigger::Every { .. }) => (None, Some(trig)),
        }
    }

    fn split_schedule_items(raw: Vec<ScheduleItem>) -> (Vec<PassDecl>, Vec<ScheduleItem>) {
        if raw.iter().all(|it| matches!(it, ScheduleItem::Pass(_))) {
            let ps = raw.into_iter().map(|it| match it {
                ScheduleItem::Pass(p) => p,
                ScheduleItem::BuildForRange { .. } | ScheduleItem::BuildForEach { .. } | ScheduleItem::BuildIf { .. } => unreachable!(),
            }).collect();
            (ps, vec![])
        } else { (vec![], raw) }
    }

    fn eat_trigger(&mut self, slot: &mut Option<ScheduleTrigger>) -> Res<()> {
        if self.eat("on") {
            if slot.is_some() { return Err(diag(Code::E001, self.tokens[self.at - 1].span, "duplicate `on` trigger", "specify `on` once")); }
            *slot = Some(self.trigger()?);
        }
        Ok(())
    }

    fn parse_determinism(&mut self) -> Res<DeterminismSpec> {
        if !self.eat("nondet") { return Ok(DeterminismSpec::DET); }
        if !self.eat("(") { return Ok(DeterminismSpec { tier: Determinism::NonDet, tolerance: None }); }
        let (mut tol, mut seen) = (ToleranceSpec::default(), HashSet::new());
        let entries = self.comma_list(")", |p| { let k = p.ident()?; p.expect(":")?; Ok((k, p.expr(0)?)) })?;
        if entries.is_empty() { return self.err("at least one tolerance key (`max_abs`, `max_rel`, or `psnr_min`)"); }
        for (key, val) in entries {
            if !seen.insert(key.name.clone()) { return Err(diag(Code::E011, key.span, format!("duplicate tolerance key `{}`", key.name), "specify each tolerance bound once")); }
            let ExprKind::Num { value, .. } = &val.kind else { return Err(diag(Code::E003, val.span, "tolerance bound must be a nonnegative numeric literal", "write e.g. `max_rel: 2e-2`")); };
            if !value.is_finite() || *value < 0.0 { return Err(diag(Code::E003, val.span, "tolerance bound must be a nonnegative numeric literal", "write e.g. `max_rel: 2e-2`")); }
            match key.name.as_str() {
                "max_abs" => tol.max_abs = *value as f32, "max_rel" => tol.max_rel = *value as f32, "psnr_min" => tol.psnr_min = *value as f32,
                _ => return Err(diag(Code::E001, key.span, format!("unknown tolerance key `{}`", key.name), "use `max_abs`, `max_rel`, or `psnr_min`")),
            }
        }
        Ok(DeterminismSpec { tier: Determinism::NonDet, tolerance: Some(tol) })
    }

    fn parse_byte_size(&mut self) -> Res<u64> {
        const UNITS: &[(&str, u64)] = &[("", 1), ("B", 1), ("KiB", 1024), ("MiB", 1024 * 1024), ("GiB", 1024 * 1024 * 1024), ("KB", 1000), ("MB", 1_000_000), ("GB", 1_000_000_000)];
        let tok = self.cur();
        if tok.kind != Kind::Number { return self.err("a byte size (e.g. `32 KiB`, `400 MiB`, or bytes)"); }
        self.pop();
        let (digits, inline_unit) = tok.text.split_at(tok.text.bytes().take_while(u8::is_ascii_digit).count());
        let value = digits.parse::<u64>().map_err(|_| diag(Code::E001, tok.span, "invalid byte size", "use a nonnegative integer"))?;
        let unit_str = if !inline_unit.is_empty() { inline_unit }
            else if self.cur().kind == Kind::Word && UNITS.iter().any(|&(u, _)| !u.is_empty() && u == self.cur().text) { self.pop().text }
            else { "" };
        let mult = UNITS.iter().find_map(|&(u, m)| (u == unit_str).then_some(m))
            .ok_or_else(|| diag(Code::E001, tok.span, format!("unknown byte size unit `{unit_str}`"), "use B, KiB, MiB, GiB, KB, MB or GB"))?;
        value.checked_mul(mult).ok_or_else(|| diag(Code::E001, tok.span, "byte size overflow", "use a smaller byte limit"))
    }

    fn parse_tier_requirements(&mut self) -> Res<TierRequirements> {
        use loft_ir::GpuFeatures as F;
        const FEATURES: &[(&str, F)] = &[
            ("coop_matrix", F::COOP_MATRIX), ("f16", F::F16), ("subgroups", F::SUBGROUPS),
            ("float32_atomics", F::FLOAT32_ATOMICS), ("ray_query", F::RAY_QUERY), ("packed_int8_dot", F::PACKED_INT8_DOT),
            ("int_atomics", F::INT_ATOMICS), ("multi_draw_indirect", F::MULTI_DRAW_INDIRECT),
            ("bindless_textures", F::BINDLESS_TEXTURES), ("timestamps", F::TIMESTAMPS), ("pipeline_cache", F::PIPELINE_CACHE),
        ];
        self.expect("(")?;
        let (mut req, mut seen) = (TierRequirements::default(), HashSet::new());
        let items = self.comma_list(")", |p| {
            let name = p.ident()?;
            if !p.eat(":") { return Ok((name, 0u8, 0)); }
            if name.name == "subgroup_size" {
                let lo = p.integer()?; p.expect("..")?;
                return Ok((name, 2u8, (u64::from(lo) << 32) | u64::from(p.integer()?)));
            }
            Ok((name, 1u8, p.parse_byte_size()?))
        })?;
        for (name, kind, val) in items {
            if !seen.insert(name.name.clone()) { return Err(diag(Code::E011, name.span, format!("duplicate tier requirement `{}`", name.name), "list each requirement once")); }
            if kind == 0 && let Some((_, feat)) = FEATURES.iter().find(|&&(k, _)| k == name.name) { req.features |= feat.bits(); continue; }
            match (kind, name.name.as_str()) {
                (1, "shmem") => req.shmem_bytes = u32::try_from(val).map_err(|_| diag(Code::E001, name.span, "shmem limit exceeds u32", "use a smaller workgroup memory limit"))?,
                (1, "storage_binding") => req.storage_binding_bytes = val,
                (2, "subgroup_size") => req.subgroup_size_range = [(val >> 32) as u32, (val & 0xFFFF_FFFF) as u32],
                _ => return Err(diag(Code::E001, name.span, format!("unknown tier requirement `{}`", name.name),
                    "use coop_matrix, f16, subgroups, float32_atomics, ray_query, packed_int8_dot, shmem: <size>, or storage_binding: <size>")),
            }
        }
        Ok(req)
    }

    fn pass_tier(&mut self) -> Res<PassTier> {
        let start = self.cur().span;
        self.expect("tier")?;
        let (is_default, requires) = if self.eat("default") {
            (true, if self.eat("requires") { self.parse_tier_requirements()? } else { TierRequirements::default() })
        } else { self.expect("requires")?; (false, self.parse_tier_requirements()?) };
        let body = self.block(false)?;
        Ok(PassTier { is_default, requires, body, span: start.to(self.tokens[self.at - 1].span) })
    }

    fn pass_body(&mut self) -> Res<(Block, Vec<PassTier>)> {
        let mut look = self.at + 1;
        while self.tokens.get(look).is_some_and(|t| t.text == ";") { look += 1; }
        if !self.is("{") || !self.tokens.get(look).is_some_and(|t| t.text == "tier") { return Ok((self.block(false)?, vec![])); }
        self.expect("{")?; self.seps();
        let mut tiers = vec![];
        while !self.eat("}") { tiers.push(self.pass_tier()?); self.end()?; }
        Ok((Block { stmts: vec![] }, tiers))
    }

    fn schedule_item_block(&mut self) -> Res<Vec<ScheduleItem>> {
        self.expect("{")?; self.seps();
        let mut items = vec![];
        while !self.eat("}") { items.push(self.schedule_item()?); self.end()?; }
        Ok(items)
    }

    fn schedule_build_if(&mut self, start: Span) -> Res<ScheduleItem> {
        let (cond, then) = (self.expr_before_block()?, self.schedule_item_block()?);
        let otherwise = if self.eat("else") {
            if self.eat("build") { let n = self.cur().span; self.expect("if")?; vec![self.schedule_build_if(n)?] }
            else if self.eat("if") { vec![self.schedule_build_if(self.tokens[self.at - 1].span)?] }
            else { self.schedule_item_block()? }
        } else { vec![] };
        Ok(ScheduleItem::BuildIf { cond, then, otherwise, span: start.to(self.tokens[self.at - 1].span) })
    }

    fn parse_fuse_policy(&mut self, allow_bare: bool) -> Res<FusePolicyHint> {
        let has_at = self.eat("@");
        if !has_at && !allow_bare { return Ok(FusePolicyHint::Auto); }
        let policy = match self.cur().text {
            "tile" => { self.pop(); FusePolicyHint::Tile }
            "compute" => { self.pop(); FusePolicyHint::Compute }
            "no_fuse" => { self.pop(); FusePolicyHint::NoFuse }
            _ if has_at => return self.err("`tile`, `compute`, or `no_fuse` after `@`"),
            _ => FusePolicyHint::Auto,
        };
        Ok(policy)
    }

    fn parse_fuse(&mut self, start: Span) -> Res<ScheduleItem> {
        let policy = self.parse_fuse_policy(true)?;
        let mut output = if self.eat("->") { Some(self.reference()?) } else { None };
        self.skip_header_newlines();
        let mut determinism = if self.is("nondet") { Some(self.parse_determinism()?) } else { None };
        self.skip_header_newlines();
        let mut trig = None;
        self.eat_trigger(&mut trig)?; self.skip_header_newlines();
        if determinism.is_none() && self.is("nondet") { determinism = Some(self.parse_determinism()?); self.skip_header_newlines(); }
        self.expect("{")?; self.seps();
        let mut stmts = vec![];
        while !self.eat("}") {
            let stmt_start = self.cur().span;
            let bind = if self.eat("let") {
                let b = self.ident()?;
                self.expect("=")?;
                Some(b)
            } else if self.cur().kind == Kind::Word && self.peek_is(1, "=") {
                let sink = self.ident()?;
                self.expect("=")?;
                if output.replace(sink.clone()).is_some() {
                    return Err(diag(Code::E011, sink.span, "duplicate output target in fuse block", "specify the sink target once via `-> Target` or final assignment"));
                }
                None
            } else {
                None
            };
            let paren = self.eat("(");
            let first = self.reference()?;
            let input = if self.eat("+") {
                let mut ids = vec![first, self.reference()?];
                while self.eat("+") { ids.push(self.reference()?); }
                FuseInput::Add(ids)
            } else {
                FuseInput::Target(first)
            };
            if paren { self.expect(")")?; }
            let mut stages = vec![];
            while self.eat("|>") {
                let st_start = self.cur().span;
                let st_policy = self.parse_fuse_policy(false)?;
                let callee = self.reference()?;
                let args = if self.is("(") { self.expect("(")?; self.list(")", true)? } else { vec![] };
                let st_end = self.tokens[self.at - 1].span;
                stages.push(FuseStage { callee, args, policy: st_policy, span: st_start.to(st_end) });
            }
            stmts.push(FuseStmt { bind, input, stages, span: stmt_start.to(self.tokens[self.at - 1].span) });
            self.end()?;
        }
        self.eat_trigger(&mut trig)?;
        let (clock, trigger) = Self::split_trigger(trig);
        let span = start.to(self.tokens[self.at - 1].span);
        Ok(ScheduleItem::Pass(PassDecl {
            label: named(&format!("fuse_{}_{}", start.file, start.lo), start),
            verb: named("fuse", start),
            call_site: None, args: vec![], body: vec![], resources: None,
            clock, trigger, determinism, repeat: None,
            fuse: Some(Box::new(FuseBlock { policy, output, stmts, span })),
        }))
    }

    fn schedule_item(&mut self) -> Res<ScheduleItem> {
        let start = self.cur().span;
        if self.is("for") {
            return Err(diag(Code::E520, start, "bare `for` is not allowed directly in a schedule",
                "use `build for v in lo..hi { ... }` for compile-time unrolling (max 64) or `repeat N as step { ... }` for a runtime GPU loop"));
        }
        if self.eat("build") {
            if self.eat("for") {
                let var = self.ident()?; self.expect("in")?;
                if self.eat("[") {
                    let values = self.list("]", false)?.into_iter().map(|a| a.value).collect();
                    let body = self.schedule_item_block()?;
                    return Ok(ScheduleItem::BuildForEach { var, values, body, span: start.to(self.tokens[self.at - 1].span) });
                }
                let lo = self.expr(0)?; self.expect("..")?;
                let (hi, body) = (self.expr_before_block()?, self.schedule_item_block()?);
                return Ok(ScheduleItem::BuildForRange { var, lo, hi, body, span: start.to(self.tokens[self.at - 1].span) });
            }
            if self.eat("if") { return self.schedule_build_if(start); }
            return self.err("`for` or `if` after `build` in schedule");
        }
        if self.eat("repeat") {
            let count = self.expr_before_block()?;
            let cond = if self.eat("while") {
                let cstart = self.cur().span;
                let table = self.reference()?; self.expect("[")?;
                let offset = self.expr(0)?; self.expect("]")?; self.expect("!=")?;
                let zspan = self.cur().span;
                let zero = self.expr_before_block()?;
                if !matches!(&zero.kind, ExprKind::Num { value, .. } if *value == 0.0) {
                    return Err(diag(Code::E520, zspan, "repeat while condition must test `!= 0`", "write `while Table[off] != 0`"));
                }
                Some(RepeatCond { table, offset, span: cstart.to(zspan) })
            } else { None };
            let var = if self.eat("as") { self.ident()? } else { named("step", start) };
            let mut trig = None;
            self.eat_trigger(&mut trig)?;
            let (passes, items) = Self::split_schedule_items(self.schedule_item_block()?);
            self.eat_trigger(&mut trig)?;
            let (clock, trigger) = Self::split_trigger(trig);
            let span = start.to(self.tokens[self.at - 1].span);
            return Ok(ScheduleItem::Pass(PassDecl {
                label: named(&format!("repeat_{}_{}", start.file, start.lo), start), verb: named("repeat", start),
                call_site: None, args: vec![], body: vec![], resources: None, clock, trigger, determinism: None,
                repeat: Some(Box::new(RepeatDecl { count, cond, var, passes, items, span })), fuse: None,
            }));
        }
        if self.is("fuse") && !self.peek_is(1, "(") { self.pop(); return self.parse_fuse(start); }
        let explicit = self.eat("pass");
        let verb = self.reference()?;
        let (mut args, mut body, mut resources, mut determinism, mut trig) = (vec![], vec![], None, None, None);
        if explicit {
            self.skip_header_newlines();
            if self.is("nondet") { determinism = Some(self.parse_determinism()?); self.skip_header_newlines(); }
            self.eat_trigger(&mut trig)?; self.skip_header_newlines();
            let (reads, read_views, read_aliases) = self.resources("reads")?; self.skip_header_newlines();
            let (writes, write_views, write_aliases) = self.resources("writes")?; self.skip_header_newlines();
            if determinism.is_none() && self.is("nondet") { determinism = Some(self.parse_determinism()?); self.skip_header_newlines(); }
            self.eat_trigger(&mut trig)?; self.skip_header_newlines();
            let (pass_block, tiers) = self.pass_body()?;
            resources = Some(PassResources { reads, writes, read_views, write_views, read_aliases, write_aliases, body: pass_block, tiers });
        } else {
            args = self.args()?;
            if self.eat("{") {
                self.seps();
                while !self.eat("}") { let f = self.ident()?; body.push((f, self.args()?)); self.end()?; }
            }
        }
        self.eat_trigger(&mut trig)?;
        let (clock, trigger) = Self::split_trigger(trig);
        Ok(ScheduleItem::Pass(PassDecl { label: verb.clone(), verb, call_site: None, args, body, resources, clock, trigger, determinism, repeat: None, fuse: None }))
    }

    fn schedule(&mut self) -> Res<ScheduleDecl> {
        let name = self.ident()?;
        let params = if self.is("(") { self.schedule_params()? } else { vec![] };
        // body_start records the next token as the body's opening, so it must follow the parameter list.
        self.body_start(&name);
        self.expect("{")?; self.seps();
        let (mut radiance, mut raw_items) = (None, vec![]);
        while !self.eat("}") {
            if self.eat("type") {
                let n = self.cur().span;
                self.expect("Radiance")?; self.expect("=")?;
                if radiance.replace((named("Radiance", n), self.ty()?)).is_some() { return Err(diag(Code::E011, n, "duplicate Radiance binding", "bind Radiance once")); }
                self.end()?; continue;
            }
            raw_items.push(self.schedule_item()?);
            self.end()?;
        }
        let (passes, items) = Self::split_schedule_items(raw_items);
        Ok(ScheduleDecl { implicit: false, name, params, passes, items, radiance })
    }

    fn scan(&mut self) -> Res<ScanDecl> {
        let (name, var) = (self.ident()?, self.ident()?);
        self.expect("in")?;
        let lo = self.expr(0)?;
        self.expect("..")?;
        let hi = self.expr(0)?;
        self.expect("by")?;
        let steps = self.primary()?;
        self.expect("on")?; self.expect("bake_lut")?;
        self.body_start(&name);
        self.expect("{")?; self.seps();
        self.expect("init")?; self.expect("=")?;
        let init = self.expr(0)?;
        self.end()?;
        self.expect("step")?;
        let prev = self.ident()?;
        self.expect("=")?;
        let step = self.expr(0)?;
        self.end()?; self.expect("}")?;
        Ok(ScanDecl { name, at: var.clone(), var_ty: ty("f32", var.span), var, lo, hi, steps, init, prev, step, elem: None })
    }

    fn kernel(&mut self) -> Res<KernelDecl> {
        let (name, params) = (self.ident()?, self.params()?);
        let det = self.parse_determinism()?;
        let mut allow = BTreeSet::new();
        if self.eat("allow") {
            self.expect("(")?;
            let caps = self.comma_list(")", |p| {
                let cap = p.ident()?;
                let value = match cap.name.as_str() {
                    "atomics" => KernelCapability::Atomics,
                    "workgroup" => KernelCapability::Workgroup,
                    "subgroups" => KernelCapability::Subgroups,
                    "dynamic_loops" => KernelCapability::DynamicLoops,
                    _ => return Err(diag(Code::E001, cap.span, "unknown kernel capability",
                        "use atomics, workgroup, subgroups or dynamic_loops")),
                };
                Ok((cap.span, value))
            })?;
            if caps.is_empty() { return self.err("a kernel capability"); }
            for (span, value) in caps {
                if !allow.insert(value) {
                    return Err(diag(Code::E011, span, "duplicate kernel capability", "list it once"));
                }
            }
        }
        self.body_start(&name);
        let body = self.block(false)?;
        Ok(KernelDecl { f: fn_decl(name, params, None, body), tier: det.tier, tolerance: det.tolerance, allow, writes: Default::default() })
    }

    fn law(&mut self) -> Res<LawDecl> {
        let (name, params) = (self.ident()?, self.params()?);
        let det = self.parse_determinism()?;
        self.seps(); self.expect("writes")?;
        let owner = self.ident()?;
        if params.first().map(|p| &p.name.name) != Some(&owner.name) {
            return Err(diag(Code::E501, owner.span, "writes targets a different row", "name the first law parameter"));
        }
        self.expect(".")?; self.expect("{")?;
        let writes = self.comma_list("}", Self::ident)?;
        self.seps(); self.body_start(&name);
        let body = self.block(false)?;
        Ok(LawDecl { tier: det.tier, tolerance: det.tolerance, f: fn_decl(name, params, None, body), writes })
    }

    fn target(&mut self, start: Span) -> Res<TargetDecl> {
        let name = self.upper_ident()?;
        self.expect(":")?;
        let format = self.ident()?;
        let extent = if self.eat("view") {
            let scale = if self.eat("*") {
                let token = self.cur();
                let scale = token.text.parse().map_err(|_| diag(Code::E001, token.span, "invalid target scale", "use a decimal number"))?;
                self.pop();
                scale
            } else { 1.0 };
            TargetExtent::View(scale)
        } else if self.cur().kind == Kind::Grid {
            let token = self.pop();
            let (width, height) = token.text.split_once('x').expect("grid token");
            let dim = |text: &str| text.parse::<u32>().map_err(|_| diag(Code::E001, token.span, "invalid target dimensions", "write two integer sides as WxH"));
            TargetExtent::Fixed(dim(width)?, dim(height)?)
        } else if self.cur().kind == Kind::Number {
            let width = self.integer()?;
            self.expect("x")?;
            TargetExtent::Fixed(width, self.integer()?)
        } else {
            TargetExtent::View(1.0)
        };
        let (mut samples, mut has_msaa, mut persistent, mut reset_on_cut, mut ping_pong) = (1, false, false, false, false);
        loop {
            if self.eat("msaa") {
                if has_msaa { return Err(diag(Code::E001, self.tokens[self.at - 1].span, "duplicate `msaa` on target", "specify `msaa` once")); }
                (samples, has_msaa) = (self.integer()?, true);
            } else if self.eat("persistent") {
                if persistent { return Err(diag(Code::E001, self.tokens[self.at - 1].span, "duplicate `persistent` on target", "specify `persistent` once")); }
                persistent = true;
                if self.eat("(") { self.expect("reset")?; self.expect(":")?; self.expect("cut")?; self.expect(")")?; reset_on_cut = true; }
            } else if self.eat("ping_pong") {
                if ping_pong { return Err(diag(Code::E001, self.tokens[self.at - 1].span, "duplicate `ping_pong` on target", "specify `ping_pong` once")); }
                ping_pong = true;
            } else { break; }
        }
        Ok(TargetDecl { name, format, extent, samples, persistent, reset_on_cut, ping_pong, span: start.to(self.tokens[self.at - 1].span) })
    }

    fn bake_tex(&mut self) -> Res<BakeDecl> {
        let name = self.upper_ident()?;
        let cube = self.eat("cube");
        let grid = self.cur();
        let err = || diag(Code::E001, grid.span, "invalid bake dimensions", "use WxH, WxHxD or cube NxN with positive sides");
        let size = grid.text.split('x').map(str::parse::<u32>).collect::<Result<Vec<_>, _>>().map_err(|_| err())?;
        let dim = match (cube, size.as_slice()) {
            (true, [w, h]) if w == h && *w > 0 => TexDim::Cube(*w),
            (false, [w, h]) if *w > 0 && *h > 0 => TexDim::D2(*w, *h),
            (false, [w, h, d]) if *w > 0 && *h > 0 && *d > 0 => TexDim::D3(*w, *h, *d),
            _ => return Err(err()),
        };
        self.pop();
        let format = self.ident()?;
        let ret = match format.name.as_str() {
            "r8unorm" | "r16float" | "r32float" => "f32",
            "rgba8unorm" | "rgba16float" => "vec4f",
            _ => return Err(diag(Code::E405, format.span, "unsupported bake format", "use r8unorm, r16float, r32float, rgba8unorm or rgba16float")),
        };
        self.expect("on")?;
        let trig = self.trigger()?;
        let (clock, trigger) = match trig {
            ScheduleTrigger::Load => (BakeClock::Load, None),
            ScheduleTrigger::Dirty(names) => (BakeClock::Dirty(names), None),
            t @ ScheduleTrigger::Every { .. } => (BakeClock::Load, Some(t)),
        };
        self.expect("mips")?; self.expect("(")?;
        let mips = if self.eat("true") { true } else { self.expect("false")?; false };
        self.expect(")")?;
        let params = self.params()?;
        if params.len() != 1 || params[0].ty.is_none() {
            return Err(diag(Code::E003, name.span, "bake needs one typed coordinate", "use v2, v3 or d3@World for a 2D, 3D or cube bake"));
        }
        self.locals = params.iter().map(|p| p.name.name.clone()).collect();
        self.body_start(&name);
        let body = self.block(true)?;
        self.locals.clear();
        Ok(BakeDecl { texel: fn_decl(name, params, Some(ty(ret, format.span)), body), dim, format, clock, trigger, mips })
    }

    /// After `on`: `load`, `dirty(name, ...)`, `every(N)` or `every(N, phase: K)`.
    fn trigger(&mut self) -> Res<ScheduleTrigger> {
        let start = self.cur().span;
        if self.eat("load") { return Ok(ScheduleTrigger::Load); }
        if self.eat("dirty") {
            self.expect("(")?;
            let mut names = vec![self.reference()?];
            while self.eat(",") && !self.is(")") { names.push(self.reference()?); }
            self.expect(")")?;
            return Ok(ScheduleTrigger::Dirty(names));
        }
        if self.eat("every") {
            self.expect("(")?;
            let period = self.expr(0)?;
            let phase = if self.eat(",") {
                if self.is("phase") && self.peek_is(1, ":") { self.pop(); self.pop(); }
                Some(self.expr(0)?)
            } else { None };
            let end = self.cur().span; self.expect(")")?;
            return Ok(ScheduleTrigger::Every { period, phase, span: start.to(end) });
        }
        self.err("`load`, `dirty(...)`, or `every(N)`")
    }

    fn schedule_params(&mut self) -> Res<Vec<ScheduleParam>> {
        self.expect("(")?;
        self.comma_list(")", |p| {
            if p.eat("..") { return Ok(ScheduleParam::Rest(p.ident()?)); }
            let name = p.ident()?;
            let default = if p.eat("=") { Some(p.expr(0)?) } else { None };
            Ok(ScheduleParam::One { name, default })
        })
    }

    fn params(&mut self) -> Res<Vec<Param>> { self.parameter_list(false, false) }
    fn parameter_list(&mut self, build: bool, shader: bool) -> Res<Vec<Param>> {
        self.expect("(")?;
        let mut out = vec![];
        while !self.eat(")") {
            let name = self.ident()?;
            let ty = if self.eat(":") { Some(if shader { self.shader_param_type()? } else { self.ty()? }) } else { None };
            let default = if build && self.eat("=") { Some(self.expr(0)?) } else { None };
            if build && out.iter().any(|p: &Param| p.name.name == name.name) {
                return Err(diag(Code::E003, name.span, "duplicate build parameter", "give each parameter its own name"));
            }
            out.push(Param { name, ty, default });
            if !self.eat(",") { self.expect(")")?; break; }
        }
        Ok(out)
    }

    fn shader_attrs(&mut self) -> Res<Vec<Attr>> {
        let mut attrs = vec![];
        while self.eat("@") {
            if !matches!(self.cur().text, "compute" | "vertex" | "fragment") {
                return self.err("@compute, @vertex or @fragment");
            }
            let name = self.ident()?;
            let args = if name.name == "compute" {
                self.expect("(")?;
                self.comma_list(")", |p| {
                    if p.cur().kind != Kind::Number { return p.err("an integer literal workgroup dimension"); }
                    let axis = p.pop();
                    p.number(axis.text, axis.span)
                })?
            } else { vec![] };
            attrs.push(Attr { name, args });
            if self.cur().kind == Kind::Newline { self.pop(); }
        }
        Ok(attrs)
    }

    fn shader_param_type(&mut self) -> Res<TyExpr> {
        let start = self.cur();
        if self.eat("&") {
            self.expect("Table")?;
            return self.parse_table_generic();
        }
        if matches!(start.text, "Image" | "Image2D" | "Image3D" | "SampledImage2D" | "StorageImage2D") && self.peek_is(1, "<") {
            self.pop();
            self.expect("<")?;
            let format = self.ident()?;
            let end = self.cur().span;
            self.expect(">")?;
            return Ok(ty(&format!("{GPU_HANDLE_PREFIX}{}<{}>", start.text, format.name), start.span.to(end)));
        }
        if matches!(start.text, "Depth2D" | "Sampler" | "ComparisonSampler" | "Tlas") {
            self.pop();
            return Ok(ty(&format!("{GPU_HANDLE_PREFIX}{}", start.text), start.span));
        }
        self.ty()
    }

    fn function(&mut self, build: bool, public: bool, lobe: bool, mut attrs: Vec<Attr>) -> Res<FnDecl> {
        let n = self.ident()?;
        self.generics.clear();
        if self.eat("[") {
            let names = self.comma_list("]", Self::ident)?;
            if names.is_empty() { return self.err("an identifier"); }
            self.generics.extend(names.into_iter().map(|s| s.name));
        }
        let compute = attrs.iter().any(|a| a.name.name == "compute");
        let params = self.parameter_list(build, !attrs.is_empty())?;
        let ret = if self.eat("->") { Some(self.ty()?) } else if lobe { Some(ty("vec4f", n.span)) } else { None };
        if public && !lobe && (params.iter().any(|p| p.ty.is_none()) || ret.is_none() && !build && !compute) {
            return Err(diag(Code::E003, n.span, "public function needs a signature", "annotate its parameters and result"));
        }
        if lobe { attrs.push(Attr { name: named("lobe", n.span), args: vec![] }); }
        self.locals = params.iter().map(|p| p.name.name.clone()).collect();
        let body = self.named_body(&n, !build || ret.is_some())?;
        self.generics.clear();
        self.locals.clear();
        Ok(FnDecl { comptime: build, attrs, name: n, params, ret, body, raw: None })
    }

    fn range(&mut self) -> Res<Option<RowRange>> {
        Ok(if self.eat("in") {
            let lo = self.expr(0)?;
            self.expect("..")?;
            Some(RowRange { lo, hi: Some(self.expr(0)?), strict: false })
        } else if self.is(">") || self.is(">=") {
            let strict = self.eat(">");
            if !strict { self.expect(">=")?; }
            Some(RowRange { lo: self.expr(0)?, hi: None, strict })
        } else { None })
    }

    fn kind(&mut self) -> Res<KindDecl> {
        let name = self.ident()?;
        let params = if self.eat("[") {
            let list = self.comma_list("]", |p| {
                let n = p.ident()?;
                p.expect(":")?;
                let t = p.ty()?;
                let range = if p.eat("in") { let lo = p.expr(0)?; p.expect("..")?; Some((lo, p.expr(0)?)) } else { None };
                Ok(KindParam { span: n.span, name: n, ty: t, range })
            })?;
            if list.is_empty() { return self.err("a kind parameter"); }
            list
        } else { vec![] };
        self.expect("@")?;
        let space = self.space()?;
        // A kind without fields may omit `()`: `kind Sand @World { ... }`.
        let mut row = if self.eat("(") { self.comma_list(")", Self::column)? } else { vec![] };
        // A kind parameter is also a column, so CPU evaluation, tables and hosts read it from the
        // row as before; only the GPU modules fold it to a constant (one compiled variant).
        row.extend(params.iter().map(|prm| RowField { name: prm.name.clone(), ty: prm.ty.clone(), range: None, default: None }));
        self.fields = row.iter().map(|f| f.name.name.clone()).collect();
        self.body_start(&name);
        self.expect("{")?;
        self.seps();
        self.proof = GeometryProof::Required;
        let (mut queries, mut maps) = (vec![], vec![]);
        let (start, mut nested) = (self.at, 0usize);
        while !self.is("") {
            if self.is("}") && nested == 0 { break; }
            if nested == 0 && self.eat("fn") {
                let n = self.ident()?;
                if self.kind_helpers.insert(n.name.clone(), format!("{}#{}", name.name, n.name)).is_some() {
                    return Err(diag(Code::E011, n.span, "duplicate kind helper", "declare one helper with this name"));
                }
                continue;
            }
            if nested == 0 && self.eat("map") {
                let n = self.ident()?; self.expect("(")?; let param = self.ident()?; self.expect(")")?; self.expect("=")?;
                maps.push((n, param, self.at));
                continue;
            }
            match self.pop().text { "{" => nested += 1, "}" => nested -= 1, _ => {} }
        }
        self.at = start;
        let mut has_shape = false;
        while !self.eat("}") {
            if self.eat("map") {
                let n = self.ident()?; self.expect("(")?; self.ident()?; self.expect(")")?; self.expect("=")?;
                self.map(n)?;
            } else if self.eat("fn") {
                let mut f = self.function(false, false, false, vec![])?;
                f.name.name = self.kind_helpers[&f.name.name].clone();
                // Lift the lexically resolved declaration once. All passes use the same symbol.
                self.module.items.push(Item::Fn(f));
            } else if self.is("shape") {
                let n = self.ident()?;
                if queries.iter().any(|(q, _)| matches!(q, QueryKind::Trace | QueryKind::Material)) {
                    return Err(shape_query_conflict(n.span));
                }
                queries.extend(self.shape_queries(&n, &space, &maps)?);
                has_shape = true;
            } else {
                queries.push(self.kind_query(&space, &maps, has_shape)?);
            }
            self.end()?;
        }
        self.fields.clear();
        self.kind_helpers.clear();
        Ok(KindDecl { proof: self.proof, name, params, row, queries, fns: vec![] })
    }

    fn kind_query(&mut self, space: &SpaceRef, maps: &[(Ident, Ident, usize)], has_shape: bool) -> Res<(QueryKind, FnDecl)> {
        let n = self.ident()?;
        let q = match n.name.as_str() {
            "trace" => QueryKind::Trace,
            "bound" => QueryKind::Bound,
            "material" => QueryKind::Material,
            "visible" => QueryKind::Visible,
            "surface" => QueryKind::Surface,
            "lipschitz" => return Err(diag(Code::E210, n.span, "authored Lipschitz bound", "remove the bound and refine the row columns")),
            _ => return Err(diag(Code::E405, n.span, "unknown or unsupported kind query", "write shape, trace, material, visible, surface or bound")),
        };
        if has_shape && matches!(q, QueryKind::Trace | QueryKind::Material) {
            return Err(shape_query_conflict(n.span));
        }
        let mut ps = self.params()?;
        let scalar = ty("f32", n.span);
        let geo = |g| TyExpr::Geo(g, space.clone());
        let (sig, ret) = match q {
            QueryKind::Bound => (vec![ty("bool", n.span)], geo(Geo::Pt)),
            QueryKind::Trace => (vec![geo(Geo::Pt)], TyExpr::Field(space.clone())),
            QueryKind::Visible => (vec![geo(Geo::Pt), geo(Geo::Dir)], scalar.clone()),
            QueryKind::Surface => (vec![scalar.clone(), scalar], geo(Geo::Pt)),
            QueryKind::Material => (vec![geo(Geo::Pt), geo(Geo::Norm), ty("vec2f", n.span)], ty("Bsdf", n.span)),
        };
        for (p, t) in ps.iter_mut().zip(sig) { p.ty.get_or_insert(t); }
        self.locals = ps.iter().map(|p| p.name.name.clone()).collect();
        let mut attrs = vec![];
        if q == QueryKind::Surface {
            self.expect("grid")?;
            let t = self.cur();
            let (x, y) = t.text.split_once('x').ok_or_else(|| diag(Code::E001, t.span, "invalid grid", "write nu x nv as 96x32"))?;
            let (x, y) = (x.parse::<u32>(), y.parse::<u32>());
            self.pop();
            let (Ok(x), Ok(y)) = (x, y) else { return self.err("a grid dimension"); };
            attrs.push(Attr { name: named("grid", t.span), args: vec![self.num(x.into(), false, t.span), self.num(y.into(), false, t.span)] });
        }
        self.maps.clear();
        let mut pre = if matches!(q, QueryKind::Trace | QueryKind::Material) { self.query_maps(maps, ps.first())? } else { vec![] };
        self.geometry = matches!(q, QueryKind::Trace | QueryKind::Surface);
        let mut b = self.named_body(&n, true)?;
        self.geometry = false;
        pre.append(&mut b.stmts);
        b.stmts = pre;
        ps.insert(0, Param { name: named("self", n.span), ty: None, default: None });
        self.maps.clear();
        self.locals.clear();
        let mut f = fn_decl(n, ps, Some(ret), b);
        f.attrs = attrs;
        Ok((q, f))
    }

    fn query_maps(&mut self, maps: &[(Ident, Ident, usize)], point: Option<&Param>) -> Res<Vec<Stmt>> {
        let body = self.at;
        let mut stmts = Vec::with_capacity(maps.len());
        for (name, formal, pos) in maps {
            self.at = *pos;
            let mut stmt = self.map(name.clone())?;
            if let Stmt::Map { head, .. } = &mut stmt
                && matches!(&head.kind, ExprKind::Name(x) if x == &formal.name)
                && let Some(point) = point
            {
                head.kind = ExprKind::Name(point.name.name.clone());
            }
            self.maps.insert(name.name.clone());
            stmts.push(stmt);
        }
        self.at = body;
        Ok(stmts)
    }

    fn shape_queries(&mut self, name: &Ident, space: &SpaceRef, maps: &[(Ident, Ident, usize)]) -> Res<[(QueryKind, FnDecl); 2]> {
        let mut params = self.params()?;
        let [point, normal] = params.as_mut_slice() else {
            return Err(diag(Code::E003, name.span, "shape takes two parameters", "write shape(q, n)"));
        };
        point.ty.get_or_insert_with(|| TyExpr::Geo(Geo::Pt, space.clone()));
        normal.ty.get_or_insert_with(|| TyExpr::Geo(Geo::Norm, space.clone()));
        if point.name.name == normal.name.name || point.name.name == "self" || normal.name.name == "self" {
            return Err(diag(Code::E003, name.span, "shape parameters must have distinct names", "write shape(q, n)"));
        }
        let (body, start) = (self.at, self.cur().span);
        let mut lower = |query, mut ps: Vec<Param>, ret, symbol| -> Res<_> {
            self.at = body;
            self.maps.clear();
            self.locals = ps.iter().map(|p| p.name.name.clone()).collect();
            self.trace_normal = (query == QueryKind::Trace).then(|| params[1].name.name.clone());
            let mut stmts = self.query_maps(maps, params.first())?;
            self.geometry = true;
            let (explicit, block) = (self.eat("="), self.eat("{"));
            if block {
                self.seps();
                while self.is("let") || self.is("map") {
                    stmts.push(self.stmt()?);
                    self.expect(";")?;
                    self.seps();
                }
                self.eat("return");
            } else if !explicit {
                return self.err("= shape expression or a block");
            }
            let shape = self.shape_term()?;
            if block { self.seps(); self.expect("}")?; }
            self.geometry = false;
            self.trace_normal = None;
            let value = if query == QueryKind::Trace { self.shape_distance(shape) } else { self.shape_material(shape, &mut stmts).1 };
            stmts.push(Stmt::Return(Some(value), start));
            ps.insert(0, Param { name: named("self", name.span), ty: None, default: None });
            Ok((query, fn_decl(named(symbol, name.span), ps, Some(ret), Block { stmts })))
        };
        let trace = lower(QueryKind::Trace, params[..1].to_vec(), TyExpr::Field(space.clone()), SHAPE_TRACE)?;
        // Parsing again gives the second preamble and every distance read a fresh expression ID.
        let material = lower(QueryKind::Material, params.clone(), ty("Bsdf", name.span), "material")?;
        self.module.bodies.insert(name.span, start.to(self.tokens[self.at - 1].span));
        self.maps.clear();
        self.locals.clear();
        Ok([trace, material])
    }

    fn group_end(&self, start: usize, open: &str, close: &str) -> Option<usize> {
        let mut depth = 0;
        for (i, token) in self.tokens.iter().enumerate().skip(start) {
            if token.text == open { depth += 1; }
            else if token.text == close {
                depth -= 1;
                if depth == 0 { return Some(i); }
            }
        }
        None
    }

    fn csg_head(&self) -> Option<(Csg, usize)> {
        let op = match self.cur().text {
            "union" | "smooth_union" => Csg::Union,
            "intersect" => Csg::Intersect,
            "subtract" => Csg::Subtract,
            _ => return None,
        };
        let open = match self.tokens.get(self.at + 1)?.text {
            "{" if !self.is("smooth_union") => self.at + 1,
            "(" => self.group_end(self.at + 1, "(", ")")? + 1,
            _ => return None,
        };
        if self.tokens.get(open)?.text != "{" { return None; }
        if let Some(start) = self.before_block
            && let Some(close) = self.group_end(open, "{", "}")
            && matches!(self.tokens[close + 1].text, "else" | ";" | "}" | "")
            && self.tokens[start..self.at].iter().fold(0, |d, t| match t.text {
                "(" | "[" | "{" => d + 1, ")" | "]" | "}" => d - 1, _ => d,
            }) == 0
        {
            // In `if union(k) { ... } else ...`, the braces belong to the if.
            return None;
        }
        Some((op, open))
    }

    fn expr_before_block(&mut self) -> Res<Expr> {
        let outer = self.before_block.replace(self.at);
        let value = self.expr(0);
        self.before_block = outer;
        value
    }

    fn csg_parts<T>(&mut self, mut part: impl FnMut(&mut Self) -> Res<T>) -> Res<(Option<Expr>, Vec<T>, Span)> {
        let start = self.pop().span;
        let width = if self.eat("(") { let v = self.expr(0)?; self.expect(")")?; Some(v) } else { None };
        self.expect("{")?; self.seps();
        let first = part(self)?;
        self.expect(";")?; self.seps();
        let mut parts = vec![first, part(self)?];
        while !self.is("}") {
            self.expect(";")?; self.seps();
            if !self.is("}") { parts.push(part(self)?); }
        }
        Ok((width, parts, start.to(self.pop().span)))
    }

    fn shape_term(&mut self) -> Res<Shape> {
        if let Some((op, open)) = self.csg_head()
            && let Some(close) = self.group_end(open, "{", "}")
            && matches!(self.tokens[close + 1].text, ";" | "}" | "")
        {
            let (width, parts, span) = self.csg_parts(Self::shape_term)?;
            return Ok(Shape::Group { op, width, parts, span });
        }
        let distance = self.expr(0)?;
        self.expect("with")?;
        let geometry = std::mem::replace(&mut self.geometry, false);
        let material = self.expr(0)?;
        self.geometry = geometry;
        Ok(Shape::Leaf { distance, material })
    }

    fn shape_distance(&mut self, shape: Shape) -> Expr {
        match shape {
            Shape::Leaf { distance, .. } => distance,
            Shape::Group { op, width, parts, span } => {
                let parts = parts.into_iter().map(|part| self.shape_distance(part)).collect();
                self.csg_distance(op, width, parts, span)
            }
        }
    }

    fn shape_material(&mut self, shape: Shape, stmts: &mut Vec<Stmt>) -> (Expr, Expr) {
        let (op, width, parts, span) = match shape {
            Shape::Leaf { distance, material } => return (distance, material),
            Shape::Group { op, width, parts, span } => (op, width, parts, span),
        };
        let k = width.map(|v| csg_let(stmts, v, ty("f32", span)));
        let mut parts = parts.into_iter();
        let (distance, mut material) = self.shape_material(parts.next().expect("first CSG term"), stmts);
        let mut distance = self.csg_negate(distance, op.negate_for_min(true));
        for part in parts {
            let a = csg_let(stmts, distance, ty("f32", span));
            let (rhs, next_material) = self.shape_material(part, stmts);
            let rhs = self.csg_negate(rhs, op.negate_for_min(false));
            let b = csg_let(stmts, rhs, ty("f32", span));
            let [right, left] = [self.read(&b), self.read(&a)];
            let choose_b = self.csg_binary(BinOp::Lt, right, left, span);
            if let Some(k) = &k {
                let overlap = self.csg_overlap(&a, &b, k, span);
                let t = csg_let(stmts, overlap, ty("f32", span));
                let [one, t1] = [self.num(1.0, true, span), self.read(&t)];
                let complement = self.csg_binary(BinOp::Sub, one, t1, span);
                let t2 = self.read(&t);
                let weight = self.csg_builtin("select", [t2, complement, choose_b], span);
                material = self.csg_builtin("mix_bsdf", [material, next_material, weight], span);
                distance = self.csg_smooth_min(&a, &b, k, &t, span);
            } else {
                material = self.csg_builtin("select", [material, next_material, choose_b], span);
                let [a, b] = [self.read(&a), self.read(&b)];
                distance = self.csg_builtin("min", [a, b], span);
            }
        }
        (self.csg_negate(distance, !matches!(op, Csg::Union)), material)
    }

    fn csg_distance(&mut self, op: Csg, width: Option<Expr>, parts: Vec<Expr>, span: Span) -> Expr {
        if let Some(width) = width {
            let callee = self.csg_smooth_fn(parts.len(), span);
            let args = parts.into_iter().enumerate()
                .map(|(i, part)| self.csg_negate(part, op.negate_for_min(i == 0)))
                .chain(std::iter::once(width)).collect::<Vec<_>>();
            let distance = self.csg_call(callee, args, span);
            return self.csg_negate(distance, !matches!(op, Csg::Union));
        }
        let builtin = if matches!(op, Csg::Union) { "min" } else { "max" };
        let mut parts = parts.into_iter();
        let first = parts.next().expect("first CSG term");
        parts.fold(first, |left, right| {
            let right = self.csg_negate(right, matches!(op, Csg::Subtract));
            self.csg_builtin(builtin, [left, right], span)
        })
    }

    fn csg_smooth_fn(&mut self, count: usize, span: Span) -> Ident {
        let name = named(&if count == 2 { format!("{CSG_SMIN_PREFIX}{}", span.file) } else { format!("#csg_fold_{}_{count}", span.file) }, span);
        if self.module.items.iter().any(|i| matches!(i, Item::Fn(f) if f.name.name == name.name)) { return name; }
        let parts: Vec<_> = (0..count).map(|i| named(&format!("d{i}"), span)).collect();
        let (k, mut stmts) = (named("k", span), vec![]);
        let distance = if count == 2 {
            let overlap = self.csg_overlap(&parts[0], &parts[1], &k, span);
            let t = csg_let(&mut stmts, overlap, ty("f32", span));
            self.csg_smooth_min(&parts[0], &parts[1], &k, &t, span)
        } else {
            let pair = self.csg_smooth_fn(2, span);
            let first = self.read(&parts[0]);
            parts[1..].iter().fold(first, |a, b| {
                let [b, k] = [self.read(b), self.read(&k)];
                self.csg_call(pair.clone(), [a, b, k], span)
            })
        };
        stmts.push(Stmt::Return(Some(distance), span));
        let params = parts.into_iter().chain([k]).map(|name| Param { name, ty: Some(ty("f32", span)), default: None }).collect();
        self.module.items.push(Item::Fn(fn_decl(name.clone(), params, Some(ty("f32", span)), Block { stmts })));
        name
    }

    // Half the normalized overlap. For k <= 0 the numerator is zero, giving hard CSG.
    fn csg_overlap(&mut self, a: &Ident, b: &Ident, k: &Ident, span: Span) -> Expr {
        let [a, b] = [self.read(a), self.read(b)];
        let delta = self.csg_binary(BinOp::Sub, a, b, span);
        let gap = self.csg_builtin("abs", [delta], span);
        let w1 = self.read(k);
        let diff = self.csg_binary(BinOp::Sub, w1, gap, span);
        let z1 = self.num(0.0, true, span);
        let overlap = self.csg_builtin("max", [diff, z1], span);
        let [w2, z2] = [self.read(k), self.num(0.0, true, span)];
        let positive = self.csg_binary(BinOp::Gt, w2, z2, span);
        let [one, w3] = [self.num(1.0, true, span), self.read(k)];
        let denominator = self.csg_builtin("select", [one, w3, positive], span);
        let ratio = self.csg_binary(BinOp::Div, overlap, denominator, span);
        let half = self.num(0.5, true, span);
        self.csg_binary(BinOp::Mul, ratio, half, span)
    }

    fn csg_smooth_min(&mut self, a: &Ident, b: &Ident, k: &Ident, t: &Ident, span: Span) -> Expr {
        let [a, b] = [self.read(a), self.read(b)];
        let min = self.csg_builtin("min", [a, b], span);
        let [k, t1] = [self.read(k), self.read(t)];
        let kt = self.csg_binary(BinOp::Mul, k, t1, span);
        let t2 = self.read(t);
        let correction = self.csg_binary(BinOp::Mul, kt, t2, span);
        self.csg_binary(BinOp::Sub, min, correction, span)
    }

    fn read(&mut self, id: &Ident) -> Expr { self.node(id.span, ExprKind::Name(id.name.clone())) }
    fn csg_negate(&mut self, value: Expr, negate: bool) -> Expr {
        if negate { self.node(value.span, ExprKind::Unary(UnOp::Neg, Box::new(value))) } else { value }
    }
    fn csg_binary(&mut self, op: BinOp, a: Expr, b: Expr, span: Span) -> Expr {
        self.node(span, ExprKind::Binary(op, Box::new(a), Box::new(b)))
    }
    fn csg_builtin(&mut self, name: &str, args: impl IntoIterator<Item = Expr>, span: Span) -> Expr {
        self.csg_call(named(&format!("{CSG_BUILTIN_PREFIX}{name}"), span), args, span)
    }
    fn csg_call(&mut self, callee: Ident, args: impl IntoIterator<Item = Expr>, span: Span) -> Expr {
        let args = args.into_iter().map(|value| Arg { name: None, value }).collect();
        self.node(span, ExprKind::Call { callee, args })
    }
    fn body_start(&mut self, name: &Ident) { self.module.bodies.insert(name.span, self.cur().span); }
    fn named_body(&mut self, name: &Ident, value: bool) -> Res<Block> {
        let start = self.cur().span;
        let body = self.body(value)?;
        self.module.bodies.insert(name.span, start.to(self.tokens[self.at - 1].span));
        Ok(body)
    }

    fn body(&mut self, value: bool) -> Res<Block> {
        let eq = self.eat("=");
        if self.is("{") { return self.block(value); }
        if !eq { return self.err("= expression or a block"); }
        if self.eat("if") { return Ok(Block { stmts: vec![self.if_stmt(value)?] }); }
        // `trace(p) =` then `let` lines and a final expression: a block without braces.
        if value && (self.is("let") || self.is("var")) {
            let (locals, maps) = (self.locals.clone(), self.maps.clone());
            let mut stmts = vec![];
            while self.is("let") || self.is("var") {
                stmts.push(self.stmt()?);
                self.expect(";")?; self.seps();
            }
            let e = self.expr(0)?;
            stmts.push(Stmt::Return(Some(e.clone()), e.span));
            (self.locals, self.maps) = (locals, maps);
            return Ok(Block { stmts });
        }
        let e = self.expr(0)?;
        Ok(Block { stmts: vec![Stmt::Return(Some(e.clone()), e.span)] })
    }

    fn block(&mut self, value: bool) -> Res<Block> {
        self.expect("{")?; self.seps();
        let (locals, maps) = (self.locals.clone(), self.maps.clone());
        let mut stmts = vec![];
        while !self.eat("}") {
            stmts.push(self.stmt()?);
            self.end()?;
        }
        fn tail(stmts: &mut [Stmt]) {
            if let Some(last) = stmts.last_mut() {
                match last {
                    Stmt::Expr(_) => {
                        let Stmt::Expr(e) = std::mem::replace(last, Stmt::Return(None, Span::NONE)) else { unreachable!() };
                        *last = Stmt::Return(Some(e.clone()), e.span);
                    }
                    Stmt::If { then, otherwise: Some(no), .. } => { tail(&mut then.stmts); tail(&mut no.stmts); }
                    Stmt::If { otherwise: None, .. } | Stmt::Let { .. } | Stmt::Assign { .. } | Stmt::Map { .. }
                    | Stmt::Return(..) | Stmt::Each { .. } | Stmt::For { .. } | Stmt::Emit { .. }
                    | Stmt::ImportTable { .. } => {}
                }
            }
        }
        if value { tail(&mut stmts); }
        (self.locals, self.maps) = (locals, maps);
        Ok(Block { stmts })
    }

    fn fields(&mut self, end: &str) -> Res<Vec<(Ident, Expr)>> {
        self.fields_with_spread(end, end == ")")
    }

    fn fields_with_spread(&mut self, end: &str, allow_spread: bool) -> Res<Vec<(Ident, Expr)>> {
        self.seps();
        let (mut fs, mut spreading) = (vec![], false);
        while !self.eat(end) {
            let n = if allow_spread && self.is("..") {
                spreading = true;
                named("..", self.pop().span)
            } else {
                if spreading { return self.err("another spread or the end of the argument list"); }
                let n = self.ident()?;
                self.expect(":")?;
                n
            };
            fs.push((n, self.expr(0)?));
            if !self.eat(",") && !self.is(";") && !self.is(end) { return self.err("a field separator"); }
            self.seps();
        }
        Ok(fs)
    }

    fn looks_like_struct_lit(&self) -> bool {
        if !self.is("{") || self.before_block.is_some() { return false; }
        let mut i = self.at + 1;
        while self.tokens.get(i).is_some_and(|t| t.text == ";") { i += 1; }
        match self.tokens.get(i) {
            Some(t) if t.text == "}" || t.text == ".." => true,
            Some(t) if t.kind == Kind::Word => self.tokens.get(i + 1).is_some_and(|n| n.text == ":"),
            Some(_) | None => false,
        }
    }

    fn emit(&mut self, bind: Option<Ident>, span: Span) -> Res<Stmt> {
        let kind = self.reference()?;
        self.expect("(")?;
        Ok(Stmt::Emit { kind, fields: self.fields(")")?, span, bind })
    }

    fn loop_body(&mut self, var: &Ident) -> Res<Block> {
        // The binder shadows a row column only after the range/list has been parsed.
        let fresh = self.locals.insert(var.name.clone());
        let body = self.block(false);
        if fresh { self.locals.remove(&var.name); }
        body
    }

    fn if_stmt(&mut self, value: bool) -> Res<Stmt> {
        let cond = self.expr_before_block()?;
        let then = self.block(value)?;
        let otherwise = if self.eat("else") {
            Some(if self.eat("if") { Block { stmts: vec![self.if_stmt(value)?] } } else { self.block(value)? })
        } else if value {
            return self.err("an else branch");
        } else { None };
        Ok(Stmt::If { cond, then, otherwise })
    }

    fn stmt(&mut self) -> Res<Stmt> {
        let sp = self.cur().span;
        if self.is("let") || self.is("var") {
            let mutable = self.eat("var");
            if !mutable { self.expect("let")?; }
            let name = self.ident()?;
            let ty = if self.eat(":") { Some(self.ty()?) } else { None };
            self.expect("=")?;
            if self.eat("emit") { return self.emit(Some(name), sp); }
            let value = self.expr(0)?;
            self.locals.insert(name.name.clone());
            return Ok(Stmt::Let { mutable, name, ty, value });
        }
        if self.eat("map") {
            let n = self.ident()?;
            self.expect("=")?;
            let m = self.map(n.clone())?;
            self.maps.insert(n.name);
            return Ok(m);
        }
        if self.eat("return") { return Ok(Stmt::Return(Some(self.expr(0)?), sp)); }
        if self.eat("emit") { return self.emit(None, sp); }
        if self.eat("import_table") {
            self.expect("(")?;
            if self.cur().kind != Kind::String { return self.err("a binary table path"); }
            let path = self.pop().text.to_string();
            self.expect(",")?; let kind = self.reference()?; self.expect(",")?;
            let index = self.expr(0)?;
            self.expect(")")?;
            return Ok(Stmt::ImportTable { kind, path, index, span: sp });
        }
        let build = self.eat("build");
        if build || self.is("for") {
            self.expect("for")?;
            let var = self.ident()?;
            self.expect("in")?;
            if build && self.eat("[") {
                let values = self.list("]", false)?.into_iter().map(|arg| arg.value).collect();
                let body = self.loop_body(&var)?;
                return Ok(Stmt::Each { var, values, body, span: sp });
            }
            let lo = self.expr(0)?;
            self.expect("..")?;
            let hi = self.expr_before_block()?;
            let body = self.loop_body(&var)?;
            return Ok(Stmt::For { comptime: build, var, lo, hi, body, span: sp });
        }
        if self.eat("if") { return self.if_stmt(false); }
        let e = self.expr(0)?;
        Ok(if self.eat("=") { Stmt::Assign { target: e, op: None, value: self.expr(0)? } } else { Stmt::Expr(e) })
    }

    fn map(&mut self, name: Ident) -> Res<Stmt> {
        let head = self.expr(1)?;
        let mut stages = vec![];
        while self.eat("|>") {
            let mut op = self.ident()?;
            if op.name == "move" { op.name = "translate".into(); }
            let args = if self.is("(") { self.args()?.into_iter().map(|a| a.value).collect() } else { vec![] };
            stages.push((op, args));
        }
        Ok(Stmt::Map { name, head, stages })
    }

    fn args(&mut self) -> Res<Vec<Arg>> { self.expect("(")?; self.list(")", false) }
    fn list(&mut self, end: &str, allow_spreads: bool) -> Res<Vec<Arg>> {
        let mut spreading = false;
        self.comma_list(end, |p| {
            let name = if allow_spreads && p.is("..") {
                spreading = true;
                Some(named("..", p.pop().span))
            } else if spreading {
                return p.err("another spread or the end of the argument list");
            } else if p.peek_is(1, ":") {
                let n = p.ident()?;
                p.expect(":")?;
                Some(n)
            } else { None };
            Ok(Arg { name, value: p.expr(0)? })
        })
    }

    fn expr(&mut self, min: u8) -> Res<Expr> {
        let sp = self.cur().span;
        let mut a = if self.is("-") || self.is("!") {
            let op = if self.eat("-") { UnOp::Neg } else { self.pop(); UnOp::Not };
            let b = self.expr(10)?;
            self.node(sp.to(b.span), ExprKind::Unary(op, Box::new(b)))
        } else {
            self.primary()?
        };
        loop {
            if self.eat(".") {
                let mut m = self.ident()?;
                let s = a.span.to(m.span);
                if let ExprKind::Name(n) = &a.kind && self.maps.contains(n) {
                    match m.name.as_str() {
                        "p" => continue,
                        "stretch" => { a = self.num(1., true, s); continue; }
                        "pt" => {
                            let ty = TyExpr::Geo(Geo::Pt, SpaceRef { name: n.clone(), var: true, span: m.span });
                            let args = self.args()?;
                            a = self.node(s, ExprKind::Ctor { ty, args });
                            continue;
                        }
                        "out" | "in" => {
                            m.name = if m.name == "out" { "to_parent" } else { "from_parent" }.into();
                            let op = self.node(s, ExprKind::Member(Box::new(a), m));
                            self.expect("(")?;
                            let x = self.expr(0)?;
                            self.expect(")")?;
                            a = self.node(s.to(x.span), ExprKind::Binary(BinOp::Mul, Box::new(op), Box::new(x)));
                            continue;
                        }
                        _ => (),
                    }
                }
                if self.is("(") {
                    let mut args = self.args()?;
                    args.insert(0, Arg { name: None, value: a });
                    // A receiver call carries a distinct internal symbol from an ordinary function.
                    m.name.insert(0, '.');
                    a = self.node(s.to(self.tokens[self.at - 1].span), ExprKind::Call { callee: m, args });
                    continue;
                }
                a = self.node(s, ExprKind::Member(Box::new(a), m));
                continue;
            }
            if self.eat("[") {
                let i = self.expr(0)?;
                self.expect("]")?;
                a = self.node(sp.to(i.span), ExprKind::Index(Box::new(a), Box::new(i)));
                continue;
            }
            let Some((bp, op)) = operator(self.cur().text) else { break };
            if bp <= min { break; }
            self.pop();
            let b = self.expr(bp)?;
            a = self.node(sp.to(b.span), ExprKind::Binary(op, Box::new(a), Box::new(b)));
        }
        while min == 0 && self.eat("|>") {
            let mut callee = self.reference()?;
            let mut args = if self.is("(") { self.args()? } else { vec![] };
            let end = self.tokens[self.at - 1].span;
            args.insert(0, Arg { name: None, value: a });
            if let Some(resolved) = self.kind_helpers.get(&callee.name) { callee.name = resolved.clone(); }
            a = self.node(sp.to(end), ExprKind::Call { callee, args });
        }
        Ok(a)
    }

    fn expr_arm(&mut self) -> Res<ExprBlock> {
        let mut body = self.block(false)?;
        let value = match body.stmts.pop() {
            Some(Stmt::Expr(e) | Stmt::Return(Some(e), _)) => e,
            _ => return self.err("a value at the end of the block"),
        };
        Ok(ExprBlock { body, value: Box::new(value) })
    }

    fn match_arm(&mut self) -> Res<((i64, Span), Expr)> {
        let start = self.cur().span;
        let negative = self.eat("-");
        let token = self.cur();
        let invalid = || diag(Code::E001, token.span, "expected an integer match pattern", "write a signed or unsigned integer literal");
        if token.kind != Kind::Number { return Err(invalid()); }
        self.pop();
        let n = if let Some(hex) = token.text.strip_prefix("0x") {
            u32::from_str_radix(hex, 16)
        } else {
            token.text.strip_suffix(['u', 'i']).unwrap_or(token.text).parse::<u32>()
        }.map_err(|_| invalid())?;
        let key = if negative { -i64::from(n) } else { i64::from(n) };
        self.expect("=>")?; self.seps();
        Ok(((key, start.to(token.span)), self.expr(0)?))
    }

    fn match_expr(&mut self, start: Span) -> Res<Expr> {
        let condition = Box::new(self.expr(0)?);
        self.expect("{")?; self.seps();
        let (first, then) = self.match_arm()?;
        self.expect(",")?;
        let mut rest = vec![];
        while !self.eat("_") {
            rest.push(self.match_arm()?);
            self.expect(",")?;
        }
        self.expect("=>")?; self.seps();
        let otherwise = self.expr(0)?;
        self.eat(","); self.seps();
        let end = self.cur().span;
        self.expect("}")?;
        let arm = |value| ExprBlock { body: Block { stmts: vec![] }, value: Box::new(value) };
        Ok(self.node(start.to(end), ExprKind::If {
            condition, then: arm(then), otherwise: arm(otherwise), cases: Some(Box::new(MatchCases { first, rest })),
        }))
    }

    fn primary(&mut self) -> Res<Expr> {
        let span = self.cur().span;
        if let Some((op, _)) = self.csg_head() {
            let (width, parts, span) = self.csg_parts(|p| p.expr(0))?;
            return Ok(self.csg_distance(op, width, parts, span));
        }
        if self.cur().kind == Kind::String {
            let literal = self.pop();
            return Ok(self.node(span, ExprKind::String(literal.text.into())));
        }
        if self.eat("unproved") {
            if !self.geometry {
                return Err(diag(Code::E405, span, "unproved outside a geometry query", "place the block inside trace or surface"));
            }
            self.expect("(")?;
            if self.is("step_scale") && self.peek_is(1, ":") { self.pop(); self.pop(); }
            let step_scale = Box::new(self.expr(0)?);
            self.expect(")")?;
            let outer = std::mem::replace(&mut self.in_opt_out, true);
            let body = self.expr_arm()?;
            self.in_opt_out = outer;
            self.proof = GeometryProof::Unproved(UnprovedReason::AuthorOptOut);
            return Ok(self.node(span.to(body.value.span), ExprKind::Unproved { step_scale, body }));
        }
        if self.eat("wgsl") {
            let params = self.params()?;
            if let Some(p) = params.iter().find(|p| p.ty.is_none()) {
                return Err(diag(Code::E003, p.name.span, "WGSL capture requires a type", "annotate the boundary parameter"));
            }
            self.expect("->")?;
            let ret = self.ty()?;
            if self.cur().kind != Kind::Raw { return self.err("a balanced WGSL block"); }
            let island = self.pop();
            let raw = RawWgsl { body: island.text.into(), references: vec![] };
            let name = named(&format!("#raw_{}_{}", span.file, span.lo), span);
            let args = params.iter().map(|prm| Arg { name: None, value: self.read(&prm.name) }).collect();
            // Two generated queries can capture the same authored WGSL island.
            if !self.module.items.iter().any(|i| matches!(i, Item::Fn(f) if f.name.name == name.name)) {
                let mut f = fn_decl(name.clone(), params, Some(ret), Block { stmts: vec![] });
                f.raw = Some(raw);
                self.module.items.push(Item::Fn(f));
            }
            return Ok(self.node(span.to(island.span), ExprKind::Call { callee: name, args }));
        }
        if self.eat("if") {
            let condition = Box::new(self.expr_before_block()?);
            let then = self.expr_arm()?;
            self.expect("else")?;
            let otherwise = if self.is("if") {
                ExprBlock { body: Block { stmts: vec![] }, value: Box::new(self.primary()?) }
            } else { self.expr_arm()? };
            return Ok(self.node(span, ExprKind::If { condition, then, otherwise, cases: None }));
        }
        if self.eat("match") { return self.match_expr(span); }
        if self.eat("(") { let e = self.expr(0)?; self.expect(")")?; return Ok(e); }
        if self.eat("[") {
            let args = self.list("]", false)?;
            let end = self.tokens[self.at - 1].span;
            if self.eat("@") {
                let space = self.space()?;
                return Ok(self.node(span.to(space.span), ExprKind::Ctor { ty: TyExpr::Geo(Geo::Pt, space), args }));
            }
            if args.is_empty() { return self.err("at least one array or vector element"); }
            if let Some(arg) = args.iter().find(|a| a.name.is_some()) {
                return Err(diag(Code::E001, arg.value.span, "bracket literal elements must be positional", "remove the label"));
            }
            let count = u32::try_from(args.len()).map_err(|_| diag(Code::E001, span, "array literal too large", "use fewer elements"))?;
            let arr_ty = TyExpr::Array(Box::new(ty(BRACKET_ARRAY, span)), count, span.to(end));
            return Ok(self.node(span.to(end), ExprKind::Ctor { ty: arr_ty, args }));
        }
        if self.cur().kind == Kind::Number {
            let s = self.pop().text.to_owned();
            return self.number(&s, span);
        }
        let mut n = self.reference()?;
        if n.name == "true" || n.name == "false" { return Ok(self.node(span, ExprKind::Bool(n.name == "true"))); }
        if self.eat("'") || n.name == "diff" && self.is("(") {
            let (f, x) = if n.name == "diff" {
                self.expect("(")?; let f = self.reference()?; self.expect(",")?; let x = self.ident()?; self.expect(")")?;
                (f, x)
            } else { (n.clone(), named("", span)) };
            if self.in_opt_out {
                let args = self.args()?;
                return Ok(self.node(span, ExprKind::FiniteDiff { function: f, parameter: x, args }));
            }
            n.name = format!("{}__d_{}", f.name, x.name);
            self.derivatives.push((f, x));
        }
        if self.is("(") {
            self.expect("(")?;
            let mut args = self.list(")", true)?;
            if matches!(n.name.as_str(), "p3" | "v3" | "d3" | "n3") && self.eat("@") {
                if args.is_empty() || args.iter().any(|arg| arg.name.is_some()) {
                    return self.err("positional point or vector components");
                }
                let mut space = self.space()?;
                space.var |= self.maps.contains(&space.name);
                let geo = match n.name.as_str() {
                    "p3" => Geo::Pt, "v3" => Geo::Vec, "d3" => Geo::Dir, _ => Geo::Norm,
                };
                return Ok(self.node(span.to(space.span), ExprKind::Ctor { ty: TyExpr::Geo(geo, space), args }));
            }
            if self.module.items.iter().any(|i| matches!(i, Item::Scan(sc) if sc.name.name == n.name)) {
                args.insert(0, Arg { name: None, value: self.node(span, ExprKind::Name(n.name.clone())) });
                n.name = "sample_c2".into();
            }
            if let Some(resolved) = self.kind_helpers.get(&n.name) {
                n.name = resolved.clone();
                return Ok(self.node(span, ExprKind::Call { callee: n, args }));
            }
            if matches!(n.name.as_str(), "rgb" | "v2" | "v3" | "v4") {
                if let Some(arg) = args.iter().find(|arg| arg.is_spread()) {
                    return Err(diag(Code::E003, arg.value.span, "vector constructors take components", "pass the components by position"));
                }
                let target = match n.name.as_str() { "v2" => "vec2f", "v4" => "vec4f", _ => "vec3f" };
                return Ok(self.node(span, ExprKind::Ctor { ty: ty(target, span), args }));
            }
            if let Some(op) = match n.name.as_str() { "xor" => Some(BinOp::BitXor), "shr" => Some(BinOp::Shr), "bit_and" => Some(BinOp::BitAnd), _ => None } {
                if args.len() != 2 || args.iter().any(Arg::is_spread) { return self.err("two integer operands"); }
                let (rhs, lhs) = (args.pop().unwrap().value, args.pop().unwrap().value);
                return Ok(self.node(span, ExprKind::Binary(op, Box::new(lhs), Box::new(rhs))));
            }
            return Ok(self.node(span, ExprKind::Call { callee: n, args }));
        }
        if n.name.rsplit("::").next().is_some_and(|s| s.as_bytes().first().is_some_and(u8::is_ascii_uppercase))
            && self.looks_like_struct_lit()
        {
            self.expect("{")?;
            let fields = self.fields_with_spread("}", true)?;
            let end = self.tokens[self.at - 1].span;
            let args = fields.into_iter().map(|(label, value)| Arg { name: Some(label), value }).collect();
            return Ok(self.node(span.to(end), ExprKind::Call { callee: n, args }));
        }
        if self.maps.contains(&n.name) && !self.is(".") {
            return Err(diag(Code::E106, n.span, "a map is not a point", "use its .p, .pt(...), .in(...) or .out(...) member"));
        }
        // Keep the authored normal from resolving to a row column or a module constant in trace.
        if self.trace_normal.as_deref() == Some(n.name.as_str()) && !self.locals.contains(&n.name) && !self.maps.contains(&n.name) {
            return Ok(self.node(span, ExprKind::Name(format!("{SHAPE_NORMAL_PREFIX}{}", n.name))));
        }
        if self.fields.contains(&n.name) && !self.locals.contains(&n.name) {
            let base = self.node(span, ExprKind::Name("self".into()));
            return Ok(self.node(span, ExprKind::Member(Box::new(base), n)));
        }
        Ok(self.node(span, ExprKind::Name(n.name)))
    }

    fn number(&mut self, s: &str, sp: Span) -> Res<Expr> {
        let bad = || diag(Code::E001, sp, format!("invalid number or unit `{s}`"), "use a decimal number and a declared unit symbol");
        // WGSL's integer suffixes: `0u`, `3i`. The literal stays an integer typed by its context, as `0` is.
        if let Some(int) = s.strip_suffix(['u', 'i']) && !int.is_empty() && int.bytes().all(|b| b.is_ascii_digit()) {
            return Ok(self.num(int.parse::<u32>().map_err(|_| bad())?.into(), false, sp));
        }
        if let Some(hex) = s.strip_prefix("0x") {
            return Ok(self.num(u32::from_str_radix(hex, 16).map_err(|_| bad())?.into(), false, sp));
        }
        let end = s.char_indices().take_while(|&(_, ch)| ch.is_ascii_digit() || matches!(ch, '.' | 'e' | 'E' | '+' | '-'))
            .last().map_or(0, |(i, _)| i + 1);
        let (num, units) = s.split_at(end);
        let mut value = num.parse::<f64>().map_err(|_| bad())?;
        let suffix = if units.is_empty() {
            NumSuffix::None
        } else {
            let (mut dim, mut op, mut at) = ([0.; 4], 1, 0);
            while at < units.len() {
                let rest = &units[at..];
                let n = rest.bytes().take_while(u8::is_ascii_alphabetic).count();
                let sym = &rest[..n];
                if !unit(sym) { return Err(bad()); }
                at += n;
                let mut power = 1;
                if units[at..].starts_with('^') {
                    at += 1;
                    let start = at;
                    if units[at..].starts_with('-') { at += 1; }
                    at += units[at..].bytes().take_while(u8::is_ascii_digit).count();
                    power = units[start..at].parse::<i32>().map_err(|_| bad())?;
                }
                let factor: f64 = match sym { "mm" => 0.001, "deg" => std::f64::consts::PI / 180., _ => 1. };
                let exponent = power.checked_mul(op).ok_or_else(bad)?;
                add_unit(&mut dim, sym, f64::from(exponent));
                value *= factor.powi(exponent);
                if at < units.len() {
                    op = match units.as_bytes()[at] { b'/' => -1, b'*' => 1, _ => return Err(bad()) };
                    at += 1;
                }
            }
            self.module.dimensions.push((sp, dim));
            NumSuffix::Unit
        };
        Ok(self.node(sp, ExprKind::Num { value, suffix, text: s.to_string(), float: num.contains(['.', 'e', 'E']) || !units.is_empty() }))
    }
}

fn add_unit(dim: &mut Dimension, symbol: &str, power: f64) {
    let base = match symbol {
        "1" => [0, 0, 0, 0], "m" | "mm" => [1, 0, 0, 0], "s" => [0, 1, 0, 0], "kg" => [0, 0, 1, 0],
        "rad" | "deg" => [0, 0, 0, 1], "Hz" => [0, -1, 0, 0], "N" => [1, -2, 1, 0], "J" => [2, -2, 1, 0],
        _ => unreachable!("validated unit symbol"),
    };
    for (v, e) in dim.iter_mut().zip(base) { *v += power * f64::from(e); }
}

pub const TYPE_ALIASES: &[(&str, &str)] = &[
    ("f", "f32"), ("u", "u32"), ("i", "i32"),
    ("v2", "vec2f"), ("rgb", "vec3f"), ("v3", "vec3f"), ("v4", "vec4f"),
];

fn operator(s: &str) -> Option<(u8, BinOp)> {
    use BinOp::*;
    Some(match s {
        "||" => (1, Or), "&&" => (2, And),
        "==" => (3, Eq), "!=" => (3, Ne), "<" => (3, Lt), "<=" => (3, Le), ">" => (3, Gt), ">=" => (3, Ge),
        "|" => (4, BitOr), "^" => (5, BitXor), "&" => (6, BitAnd), "<<" => (7, Shl), ">>" => (7, Shr),
        "+" => (8, Add), "-" => (8, Sub), "*" => (9, Mul), "/" => (9, Div), "%" => (9, Rem),
        _ => return None,
    })
}
