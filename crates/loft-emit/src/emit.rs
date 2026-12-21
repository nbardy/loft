//! WGSL emit (plan §1 layer 2): one module per kind, never per instance, and one per schedule-authored frame pass.
use loft_builtins::{MotionClass, WgslLowering, lookup};
use loft_check::{Prog, FINITE_DIFF_STEP, TWIN_LIGHT, finite_diff_parameter, pose_field, program::{abi, Draw}, unit};
pub use loft_check::references::{References, fn_symbol, reachable};
use loft_ir::Res;
use loft_parse::ast::*;
use std::{collections::{BTreeMap, BTreeSet}, fmt::Write};

#[path = "aov.rs"] mod aov;
pub use aov::Aov;
mod lighting;
#[path = "material_shape.rs"] mod material_shape;
pub mod paths; pub mod shade_tiles; mod surface; mod thin;
pub use thin::segment_arguments;
use material_shape::{Combine, Shape, WORLD_MATERIAL, fn_shape, is_bsdf_mix, is_bsdf_select, is_lobe, is_with_normal, shape_of};

const PRELUDE: &str = include_str!("../../../stdlib/core/prelude.wgsl");
const LUTS: &str = concat!(include_str!("../../../stdlib/core/luts.wgsl"), "\n");

fn tpl(template: &str, values: &[(&str, &str)]) -> String {
    let (mut out, mut rest) = (String::with_capacity(template.len()), template);
    while let Some((before, marker)) = rest.split_once("{{") {
        let (key, after) = marker.split_once("}}").expect("closed WGSL template marker"); out.push_str(before);
        if let Some((_, v)) = values.iter().find(|(n, _)| *n == key) { out.push_str(v); }
        else { debug_assert_eq!(key, "NONCE", "unreplaced WGSL template marker"); let _ = write!(out, "{{{{{key}}}}}"); }
        rest = after;
    }
    out.push_str(rest); out
}

fn wty(t: &Ty) -> String {
    match t {
        Ty::Void => String::new(), Ty::Bool => "bool".into(), Ty::U32 | Ty::Id(_) => "u32".into(),
        Ty::I32 | Ty::AbstractInt => "i32".into(), Ty::F32 => "f32".into(), Ty::VecN(n) => format!("vec{n}<f32>"),
        Ty::Geo(..) => "vec3<f32>".into(), Ty::Xform(..) => "LoftXform".into(), Ty::Row(_) => "Row".into(),
        Ty::Frame(_) => "LoftFrame".into(), Ty::Bsdf => "Bsdf".into(), Ty::Array(t, n) => format!("array<{}, {n}>", wty(t)),
        Ty::Struct(k) if k == "World" => "u32".into(), Ty::Struct(k) => format!("loft_type_{k}"),
        Ty::Verdict => "CheckValue".into(), Ty::Table(_) => unreachable!("motion tables are lowered in a law"), Ty::Map(..) => unreachable!("maps are not values"),
    }
}

fn member_name(n: &str) -> String { if n == "emit" { "r_emit".into() } else { n.into() } }
fn param_slot_wgsl(slot: usize, width: u8) -> String {
    match width { 1 => format!("loft_params[{slot}u].x"), 2 => format!("loft_params[{slot}u].xy"), 3 => format!("loft_params[{slot}u].xyz"), _ => format!("loft_params[{slot}u]") }
}
pub fn wgsl_name(n: &str) -> String { match n.strip_prefix('#') { Some(s) => format!("loft_private_{s}"), None => format!("loft_local_{n}") } }
fn map_symbol(n: &str) -> String { format!("loft_map_{}_{n}", n.len()) }
fn f32_lit(v: f64) -> String { let s = format!("{:?}", v as f32); if s.contains('.') || s.contains('e') || s.contains("inf") || s.contains("NaN") { s } else { format!("{s}.0") } }

#[derive(Clone)]
enum MapStage { Mirror, Translate(String), Rot(char, String) }

/// A baked scan's place in the program's table buffer (frames of 12 words).
pub struct LutRef { pub name: String, pub offset: u32, pub n: u32, pub lo: f32, pub hi: f32 }

pub struct Emitter<'p, 'a> {
    p: &'p Prog<'a>, types: &'p [Ty], pub out: String, maps: Vec<(String, Vec<MapStage>)>, luts: &'p [LutRef],
    pub motion: bool, pub motion_tier: Determinism, pub locals: Vec<String>, temp: u32,
    prepare_light: Option<&'p str>, prepared_args: Option<[String; 3]>, sampled_bakes: BTreeSet<String>,
    kernel_atomics: BTreeMap<(String, String), AtomicScalar>, kernel_sampling: bool,
    pub fixed: &'p BTreeMap<(String, String), String>, pub tables: BTreeMap<String, String>,
    pub foreign_rows: BTreeSet<String>, material: Option<Shape>,
    bsdf_locals: Vec<(String, Option<Shape>)>, bsdf_structs: BTreeMap<String, String>, emitted_structs: BTreeSet<String>,
}

static NO_FIXED: BTreeMap<(String, String), String> = BTreeMap::new();

impl<'p, 'a> Emitter<'p, 'a> {
    pub fn new(p: &'p Prog<'a>, types: &'p [Ty]) -> Self {
        Self { p, types, out: String::new(), maps: vec![], luts: &[], motion: false, motion_tier: Determinism::Det, locals: vec![], temp: 0, prepare_light: None, prepared_args: None, sampled_bakes: BTreeSet::new(), kernel_atomics: BTreeMap::new(), kernel_sampling: false, fixed: &NO_FIXED, tables: BTreeMap::new(), foreign_rows: BTreeSet::new(), material: None, bsdf_locals: vec![], bsdf_structs: BTreeMap::new(), emitted_structs: BTreeSet::new() }
    }
    pub fn for_scene(p: &'p Prog<'a>, types: &'p [Ty], luts: &'p [LutRef], fixed: &'p BTreeMap<(String, String), String>) -> Self { Self { luts, fixed, ..Self::new(p, types) } }
    fn ty_of(&self, e: &Expr) -> &'p Ty { &self.types[e.id as usize] }
    fn wt(&self, t: &Ty) -> String { if let Ty::Row(k) = t && self.foreign_rows.contains(k) { format!("Row_{k}") } else { wty(t) } }
    fn is_table(&self, e: &Expr) -> bool { matches!(self.ty_of(e), Ty::Table(_)) }
    pub fn resolve(&self, t: &TyExpr) -> Ty { loft_check::check::Ck::new(self.p, &mut vec![]).resolve(t, true).expect("checked signature") }
    fn fresh_temp(&mut self, prefix: &str) -> String { let id = self.temp; self.temp += 1; format!("{prefix}_{id}") }
    fn temp_var(&mut self, ty: &str) -> String { let n = self.fresh_temp("loft_tmp"); self.line(1, &format!("var {n}: {ty};")); n }
    fn exprs(&mut self, args: &[Arg]) -> Vec<String> { args.iter().map(|a| self.expr(&a.value)).collect() }
    fn line(&mut self, depth: usize, s: &str) { let _ = writeln!(self.out, "{}{s}", "  ".repeat(depth)); }

    fn bound_exprs(&mut self, params: loft_check::check::ParameterList<'a>, args: &[Arg], span: loft_ir::Span) -> Vec<String> {
        let slots = loft_check::check::bind_arguments(params, args, span, |i| loft_check::check::struct_fields(self.p, self.ty_of(&args[i].value), args[i].value.span)).expect("checked arguments");
        let vals: Vec<String> = args.iter().map(|a| {
            if self.is_table(&a.value) { return String::new(); }
            let v = self.expr(&a.value);
            if a.is_spread() && !matches!(a.value.kind, ExprKind::Name(_)) {
                let (name, ty) = (self.fresh_temp("loft_spread"), self.wt(self.ty_of(&a.value)));
                self.line(1, &format!("let {name}: {ty} = {v};")); name
            } else { v }
        }).collect();
        slots.into_iter().map(|slot| match slot {
            loft_check::check::Argument::Supplied(i) => vals[i].clone(),
            loft_check::check::Argument::Spread { argument, field } => {
                let fields = loft_check::check::struct_fields(self.p, self.ty_of(&args[argument].value), args[argument].value.span).expect("checked spread");
                format!("{}.{}", vals[argument], member_name(&fields[field].name.name))
            }
            loft_check::check::Argument::Default(_, def) => {
                let (saved, saved_bsdf) = (std::mem::take(&mut self.locals), std::mem::take(&mut self.bsdf_locals));
                let v = self.expr(def);
                self.locals = saved; self.bsdf_locals = saved_bsdf; v
            }
        }).collect()
    }

    fn collect_structs_ty(&self, ty: &Ty, out: &mut BTreeSet<String>) {
        match ty {
            Ty::Struct(n) if n != "World" && self.p.structs.contains_key(n.as_str()) => { out.insert(n.clone()); }
            Ty::Array(elem, _) => self.collect_structs_ty(elem, out),
            Ty::Void | Ty::Bool | Ty::U32 | Ty::I32 | Ty::F32 | Ty::AbstractInt | Ty::VecN(_) | Ty::Geo(..)
            | Ty::Xform(..) | Ty::Map(..) | Ty::Row(_) | Ty::Struct(_) | Ty::Frame(_) | Ty::Bsdf | Ty::Id(_) | Ty::Table(_) | Ty::Verdict => {}
        }
    }

    fn collect_structs_expr(&self, e: &Expr, out: &mut BTreeSet<String>) {
        if let Some(ty) = self.types.get(e.id as usize) { self.collect_structs_ty(ty, out); }
        match &e.kind {
            ExprKind::Unproved { step_scale, body } => { self.collect_structs_expr(step_scale, out); self.collect_structs_block(&body.body, out); self.collect_structs_expr(&body.value, out); }
            ExprKind::FiniteDiff { args, .. } | ExprKind::Ctor { args, .. } | ExprKind::Call { args, .. } => { for a in args { self.collect_structs_expr(&a.value, out); } }
            ExprKind::If { condition, then, otherwise, cases } => {
                self.collect_structs_expr(condition, out);
                self.collect_structs_block(&then.body, out); self.collect_structs_expr(&then.value, out);
                self.collect_structs_block(&otherwise.body, out); self.collect_structs_expr(&otherwise.value, out);
                if let Some(c) = cases { for (_, v) in &c.rest { self.collect_structs_expr(v, out); } }
            }
            ExprKind::Member(a, _) | ExprKind::Unary(_, a) => self.collect_structs_expr(a, out),
            ExprKind::Index(a, b) | ExprKind::Binary(_, a, b) => { self.collect_structs_expr(a, out); self.collect_structs_expr(b, out); }
            ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::String(_) | ExprKind::Name(_) => {}
        }
    }

    fn collect_structs_block(&self, b: &Block, out: &mut BTreeSet<String>) {
        for s in &b.stmts {
            match s {
                Stmt::Let { ty, value, .. } => { if let Some(t) = ty { self.collect_structs_ty(&self.resolve(t), out); } self.collect_structs_expr(value, out); }
                Stmt::Assign { target, value, .. } => { self.collect_structs_expr(target, out); self.collect_structs_expr(value, out); }
                Stmt::Map { head, stages, .. } => { self.collect_structs_expr(head, out); for (_, args) in stages { for a in args { self.collect_structs_expr(a, out); } } }
                Stmt::Return(v, _) => { if let Some(e) = v { self.collect_structs_expr(e, out); } }
                Stmt::If { cond, then, otherwise } => { self.collect_structs_expr(cond, out); self.collect_structs_block(then, out); if let Some(o) = otherwise { self.collect_structs_block(o, out); } }
                Stmt::Each { values, body, .. } => { for v in values { self.collect_structs_expr(v, out); } self.collect_structs_block(body, out); }
                Stmt::For { lo, hi, body, .. } => { self.collect_structs_expr(lo, out); self.collect_structs_expr(hi, out); self.collect_structs_block(body, out); }
                Stmt::Emit { fields, .. } => { for (_, e) in fields { self.collect_structs_expr(e, out); } }
                Stmt::ImportTable { index, .. } | Stmt::Expr(index) => self.collect_structs_expr(index, out),
            }
        }
    }

    fn emit_struct_dfs(&mut self, name: &str, visited: &mut BTreeSet<String>) {
        // A template can own the outer type but rely on Loft to declare its fields' types.
        // Traverse each dependency once. Only table_struct decides whether to write a definition.
        if name == "World" || !self.p.structs.contains_key(name) || !visited.insert(name.to_owned()) { return; }
        let fields = self.p.structs[name].1;
        let mut deps = BTreeSet::new();
        for f in fields { self.collect_structs_ty(&self.resolve(&f.ty), &mut deps); }
        for dep in deps { self.emit_struct_dfs(&dep, visited); }
        table_struct(self, &format!("loft_type_{name}"), name, None);
    }

    fn emit_reachable_structs(&mut self, fns: &[&FnDecl], consts: &BTreeSet<String>) {
        let mut names = BTreeSet::new();
        for f in fns {
            for prm in &f.params {
                if let Some(t) = &prm.ty && !matches!(t, TyExpr::Table(_)) { self.collect_structs_ty(&self.resolve(t), &mut names); }
                if let Some(d) = &prm.default { self.collect_structs_expr(d, &mut names); }
            }
            if let Some(r) = &f.ret { self.collect_structs_ty(&self.resolve(r), &mut names); }
            self.collect_structs_block(&f.body, &mut names);
        }
        for name in consts {
            let decl = self.p.consts[name.as_str()];
            if let Some(t) = &decl.ty { self.collect_structs_ty(&self.resolve(t), &mut names); }
            self.collect_structs_expr(&decl.value, &mut names);
        }
        let mut visited = BTreeSet::new();
        for name in names { self.emit_struct_dfs(&name, &mut visited); }
    }

    fn lobe_fields(&self, lobes: &[(&str, usize)], weights: usize, normals: usize) -> Vec<String> {
        lobes.iter().enumerate().flat_map(|(i, (lobe, arity))| (0..*arity).map(move |j| {
            let ty = if *lobe == WORLD_MATERIAL { "loft_type_Hit".into() } else { wty(&self.resolve(self.p.fns[lobe].params[j].ty.as_ref().expect("typed"))) };
            format!("  l{i}_{j}: {ty},")
        })).chain((0..weights).map(|k| format!("  mix{k}: f32,"))).chain((0..normals).map(|k| format!("  n{k}: vec3<f32>,"))).collect()
    }

    pub(crate) fn signature(&mut self, f: &FnDecl, name: &str) {
        let params: Vec<String> = f.params.iter().filter(|p| !matches!(&p.ty, Some(TyExpr::Table(_)))).map(|prm| match &prm.ty {
            Some(TyExpr::Name(n)) if self.p.kinds.contains_key(n.name.as_str()) => format!("{}: {}", wgsl_name(&prm.name.name), self.wt(&Ty::Row(n.name.clone()))),
            Some(t) => format!("{}: {}", if f.raw.is_some() { prm.name.name.clone() } else { wgsl_name(&prm.name.name) }, self.wt(&self.resolve(t))),
            None => format!("{}: Row", wgsl_name(&prm.name.name)),
        }).collect();
        let ret = f.ret.as_ref().map(|t| { let ty = self.resolve(t); format!(" -> {}", if ty == Ty::Bsdf { self.fn_struct(f) } else { self.wt(&ty) }) }).unwrap_or_default();
        let _ = write!(self.out, "fn {name}({}){ret} ", params.join(", "));
    }

    pub fn func(&mut self, f: &FnDecl, name: &str) {
        self.signature(f, name); self.out.push_str("{\n");
        if let Some(raw) = &f.raw { self.out.push_str(&crate::provenance::raw(f.name.span, &raw.body[1..raw.body.len() - 1])); self.out.push_str("\n}\n"); return; }
        self.maps.clear(); self.locals = f.params.iter().map(|p| p.name.name.clone()).collect();
        self.bsdf_locals = f.params.iter().map(|p| (p.name.name.clone(), if p.ty.as_ref().is_some_and(|t| matches!(t, TyExpr::Name(n) if n.name == "Bsdf")) { self.material.clone() } else { None })).collect();
        if self.prepare_light == Some(f.name.name.as_str()) {
            let args = std::array::from_fn(|i| f.params[i].name.name.clone()); let [b, n, v] = args.each_ref().map(|a| wgsl_name(a));
            self.line(1, &format!("let loft_lighting = loft_prepare_bsdf({b}, {n}, {v});")); self.prepared_args = Some(args);
        }
        self.block_body(&f.body, 1); self.prepared_args = None; self.out += "}\n\n";
    }

    pub fn block_body(&mut self, b: &Block, depth: usize) {
        let (maps, locals, bsdf) = (self.maps.len(), self.locals.len(), self.bsdf_locals.len());
        for s in &b.stmts { self.stmt(s, depth); }
        self.maps.truncate(maps); self.locals.truncate(locals); self.bsdf_locals.truncate(bsdf);
    }

    fn stmt(&mut self, s: &Stmt, d: usize) {
        match s {
            Stmt::Let { mutable, name, value, .. } => {
                let (v, shape) = (self.expr(value), (*self.ty_of(value) == Ty::Bsdf).then(|| self.shape(value)));
                let t = match &shape { Some(s) => self.bsdf_struct(s), None => self.wt(self.ty_of(value)) };
                self.line(d, &format!("{} {}: {t} = {v};", if *mutable { "var" } else { "let" }, wgsl_name(&name.name)));
                self.locals.push(name.name.clone()); self.bsdf_locals.push((name.name.clone(), shape));
            }
            Stmt::Assign { target, op, value } => { let (t, v) = (self.expr(target), self.expr(value)); self.line(d, &format!("{t} {} {v};", op.map_or("=".into(), |o| format!("{}=", o.wgsl())))); }
            Stmt::Map { name, head, stages } => {
                let n = &map_symbol(&name.name);
                let (point, mut all) = if let ExprKind::Call { callee, args } = &head.kind && loft_check::check::MAP_OPS.contains(&callee.name.as_str()) { (self.expr(&args[0].value), vec![(callee.name.as_str(), vec![])]) } else { (self.expr(head), vec![]) };
                for (op, args) in stages { all.push((op.name.as_str(), args.iter().map(|x| self.expr(x)).collect())); }
                self.line(d, &format!("let {n}_s0: vec3<f32> = {point};"));
                let mut recorded = vec![];
                for (i, (op, args)) in all.iter().enumerate() {
                    let (prev, cur) = (format!("{n}_s{i}"), format!("{n}_s{}", i + 1));
                    let (l1, l2, stage) = match *op {
                        "mirror_x" => (format!("let {n}_cell: f32 = select(-1.0, 1.0, {prev}.x >= 0.0);"), format!("let {cur}: vec3<f32> = vec3<f32>(abs({prev}.x), {prev}.yz);"), MapStage::Mirror),
                        "translate" => (format!("let {n}_t{i}: vec3<f32> = {};", args[0]), format!("let {cur}: vec3<f32> = {prev} + {n}_t{i};"), MapStage::Translate(format!("{n}_t{i}"))),
                        "rot_x" | "rot_y" | "rot_z" => { let axis = op.chars().last().expect("rot_?"); (format!("let {n}_a{i}: f32 = {};", args[0]), format!("let {cur}: vec3<f32> = loft_rot_{axis}({prev}, {n}_a{i});"), MapStage::Rot(axis, format!("{n}_a{i}"))) }
                        other => unreachable!("checked map stage {other}"),
                    };
                    self.line(d, &l1); self.line(d, &l2); recorded.push(stage);
                }
                self.line(d, &format!("let {}: vec3<f32> = {n}_s{};", wgsl_name(&name.name), all.len())); self.locals.push(name.name.clone()); self.maps.push((n.clone(), recorded));
            }
            Stmt::Return(v, _) => { let v = v.as_ref().map(|e| format!(" {}", self.expr(e))).unwrap_or_default(); self.line(d, &format!("return{v};")); }
            Stmt::If { cond, then, otherwise } => {
                let c = self.expr(cond); self.line(d, &format!("if {c} {{")); self.block_body(then, d + 1);
                if let Some(o) = otherwise { self.line(d, "} else {"); self.block_body(o, d + 1); }
                self.line(d, "}");
            }
            Stmt::For { var, lo, hi, body, .. } => {
                let lo_ty = self.ty_of(lo); let t = if matches!(lo_ty, Ty::I32 | Ty::AbstractInt) && *self.ty_of(hi) == Ty::U32 { "u32".into() } else { wty(lo_ty) };
                let (a, b, v) = (self.expr(lo), self.expr(hi), wgsl_name(&var.name));
                self.line(d, &format!("for (var {v}: {t} = {a}; {v} < {b}; {v}++) {{"));
                self.locals.push(var.name.clone()); self.block_body(body, d + 1); self.locals.pop(); self.line(d, "}");
            }
            Stmt::Each { .. } | Stmt::Emit { .. } | Stmt::ImportTable { .. } => unreachable!("checked: stage 0 only, never emitted"),
            Stmt::Expr(e) => { let v = self.expr(e); self.line(d, &format!("{}{v};", if matches!(e.kind, ExprKind::Call { .. }) && *self.ty_of(e) == Ty::Void { "" } else { "_ = " })); }
        }
    }

    fn shape(&self, e: &Expr) -> Shape { shape_of(self.p, e, &self.bsdf_locals, &mut BTreeSet::new()).expect("checked: a Bsdf expression has a static layout") }
    fn fn_struct(&mut self, f: &FnDecl) -> String { fn_shape(self.p, f, &mut BTreeSet::new()).map_or_else(|_| "Bsdf".into(), |s| self.bsdf_struct(&s)) }

    fn bsdf_struct(&mut self, shape: &Shape) -> String {
        if shape.same_as(&Shape::world()) { return "LoftWorldMaterial".into(); }
        if self.material.as_ref().is_some_and(|m| m.key() == shape.key()) { return "Bsdf".into(); }
        let hash = shape.key().bytes().fold(0xcbf29ce484222325u64, |h, b| (h ^ u64::from(b)).wrapping_mul(0x100000001b3));
        let name = format!("LoftBsdf_{hash:016x}");
        if !self.bsdf_structs.contains_key(&name) { let lobes: Vec<_> = shape.lobes.iter().map(|(l, a)| (l.as_str(), *a)).collect(); self.bsdf_structs.insert(name.clone(), format!("struct {name} {{\n{}\n}}\n", self.lobe_fields(&lobes, shape.weights, shape.normals).join("\n"))); }
        name
    }

    fn bsdf_fields(&mut self, e: &Expr) -> (Shape, Vec<String>, Vec<String>, Vec<String>) {
        let (a, b, combine, weight) = match &e.kind {
            ExprKind::Binary(BinOp::Add, a, b) => (a.as_ref(), b.as_ref(), Combine::Layer, None),
            ExprKind::Call { callee, args } if is_bsdf_select(self.p, &callee.name) || is_bsdf_mix(&callee.name) => {
                let [a, b, w] = args.as_slice() else { unreachable!("checked BSDF arity") };
                (&a.value, &b.value, if is_bsdf_select(self.p, &callee.name) { Combine::Select } else { Combine::Mix }, Some(&w.value))
            }
            ExprKind::Call { callee, args } if is_with_normal(self.p, &callee.name) => {
                let [n2, inner] = args.as_slice() else { unreachable!("checked with_normal") };
                let (shape, lobes, weights, mut normals) = self.bsdf_fields(&inner.value);
                normals.push(format!("normalize({})", self.expr(&n2.value)));
                return (Shape::with_normal(shape), lobes, weights, normals);
            }
            ExprKind::Call { callee, args } if is_lobe(self.p, &callee.name) => return (Shape::lobe(&callee.name, args.len()), self.exprs(args), vec![], vec![]),
            ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } | ExprKind::If { .. } | ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::String(_) | ExprKind::Name(_) | ExprKind::Member(..) | ExprKind::Index(..) | ExprKind::Call { .. } | ExprKind::Ctor { .. } | ExprKind::Binary(..) | ExprKind::Unary(..) => {
                let (shape, mut value) = (self.shape(e), self.expr(e));
                if !matches!(e.kind, ExprKind::Name(_)) { let (name, ty) = (self.fresh_temp("loft_tmp"), self.bsdf_struct(&shape)); self.line(1, &format!("let {name}: {ty} = {value};")); value = name; }
                return Self::fields_of(shape, &value);
            }
        };
        let ((sa, mut la, mut wa, mut na), (sb, lb, wb, nb)) = (self.bsdf_fields(a), self.bsdf_fields(b));
        let weight = weight.map(|e| self.expr(e));
        if combine == Combine::Select && sa.same_as(&sb) {
            let (name, ty) = (self.fresh_temp("loft_choice"), self.bsdf_struct(&sa)); la.extend(wa); la.extend(na);
            let b_args = lb.into_iter().chain(wb).chain(nb).collect::<Vec<_>>().join(", ");
            self.line(1, &format!("var {name} = {ty}({});", la.join(", ")));
            self.line(1, &format!("if ({}) {{ {name} = {ty}({b_args}); }}", weight.expect("checked select arity")));
            return Self::fields_of(sa, &name);
        }
        la.extend(lb); wa.extend(wb); na.extend(nb);
        if let Some(w) = weight { wa.push(if combine == Combine::Select { format!("select(0.0, 1.0, {w})") } else { w }); }
        (Shape::join(sa, sb, combine), la, wa, na)
    }

    fn fields_of(shape: Shape, value: &str) -> (Shape, Vec<String>, Vec<String>, Vec<String>) {
        let lobes = shape.lobes.iter().enumerate().flat_map(|(i, (_, a))| (0..*a).map(move |j| format!("{value}.l{i}_{j}"))).collect();
        let (weights, normals) = (shape.weights, shape.normals);
        (shape, lobes, (0..weights).map(|k| format!("{value}.mix{k}")).collect(), (0..normals).map(|k| format!("{value}.n{k}")).collect())
    }

    fn map_apply(&self, name: &str, inverse: bool, mut v: String, point: bool) -> String {
        let stages = &self.maps.iter().rev().find(|(n, _)| n == name).expect("checked: map in scope").1;
        let order: Vec<&MapStage> = if inverse { stages.iter().rev().collect() } else { stages.iter().collect() };
        for st in order {
            v = match st {
                MapStage::Mirror => format!("({v} * vec3<f32>({name}_cell, 1.0, 1.0))"),
                MapStage::Translate(t) if point => format!("({v} {} {t})", if inverse { "-" } else { "+" }),
                MapStage::Translate(_) => v, MapStage::Rot(axis, a) => format!("loft_rot_{axis}({v}, {}{a})", if inverse { "-" } else { "" }),
            };
        }
        v
    }

    pub fn expr(&mut self, e: &Expr) -> String { crate::provenance::expression(e.span, self.expression(e)) }

    fn match_expr(&mut self, e: &Expr, selector: &Expr, cases: &MatchCases, first: &Expr, fallback: &Expr) -> String {
        let id = self.temp; self.temp += 1;
        let (key, name, sel_ty) = (format!("loft_match_key_{id}"), format!("loft_tmp_{id}"), self.ty_of(selector).clone());
        let value = self.expr(selector); let ty = if *self.ty_of(e) == Ty::Bsdf { let s = self.shape(e); self.bsdf_struct(&s) } else { self.wt(self.ty_of(e)) };
        self.line(1, &format!("let {key}: {} = {value};", self.wt(&sel_ty))); self.line(1, &format!("var {name}: {ty};"));
        let switch = if sel_ty == Ty::F32 {
            let mut idx = format!("{}0u", "select(".repeat(1 + cases.rest.len()));
            for (i, ((pat, _), _)) in cases.arms(first).enumerate() { let _ = write!(idx, ", {}u, {key} == {})", i + 1, f32_lit(pat as f64)); } idx
        } else { key };
        self.line(1, &format!("switch {switch} {{"));
        for (label, arm) in cases.arms(first).enumerate().map(|(i, ((pat, _), arm))| (if sel_ty == Ty::F32 { format!("case {}u", i + 1) } else if sel_ty == Ty::U32 { format!("case {pat}u") } else { format!("case {pat}") }, arm)).chain(std::iter::once(("default".into(), fallback))) {
            self.line(2, &format!("{label}: {{")); let v = self.expr(arm); self.line(3, &format!("{name} = {v};")); self.line(2, "}");
        }
        self.line(1, "}"); name
    }

    fn assign_arm(&mut self, name: &str, arm: &ExprBlock) {
        let (locals, maps) = (self.locals.len(), self.maps.len());
        for stmt in &arm.body.stmts { self.stmt(stmt, 2); }
        let value = self.expr(&arm.value); self.line(2, &format!("{name} = {value};"));
        self.locals.truncate(locals); self.maps.truncate(maps);
    }

    fn expression(&mut self, e: &Expr) -> String {
        if *self.ty_of(e) == Ty::Bsdf && (matches!(&e.kind, ExprKind::Binary(BinOp::Add, ..)) || matches!(&e.kind, ExprKind::Call { callee, .. } if is_bsdf_mix(&callee.name) || is_bsdf_select(self.p, &callee.name) || is_with_normal(self.p, &callee.name) || is_lobe(self.p, &callee.name))) {
            let (shape, mut fields, weights, normals) = self.bsdf_fields(e); fields.extend(weights); fields.extend(normals); return format!("{}({})", self.bsdf_struct(&shape), fields.join(", "));
        }
        match &e.kind {
            ExprKind::Unproved { body, .. } if body.body.stmts.is_empty() => self.expr(&body.value),
            ExprKind::Unproved { body, .. } => { let ty = self.wt(self.ty_of(e)); let name = self.temp_var(&ty); self.line(1, "{"); self.assign_arm(&name, body); self.line(1, "}"); name }
            ExprKind::FiniteDiff { function, parameter, args } => {
                let (param, mut args) = (finite_diff_parameter(self.p.fns[function.name.as_str()], parameter), self.exprs(args));
                let (val, step, sym) = (args[param].clone(), FINITE_DIFF_STEP, fn_symbol(&function.name));
                args[param] = format!("({val} + {step})"); let hi = args.join(", "); args[param] = format!("({val} - {step})");
                format!("(({sym}({hi}) - {sym}({})) / {})", args.join(", "), 2.0 * step)
            }
            ExprKind::If { condition, then, otherwise, cases: Some(cases) } => self.match_expr(e, condition, cases, &then.value, &otherwise.value),
            ExprKind::If { condition, then, otherwise, cases: None } => {
                let (ty, cond) = (self.wt(self.ty_of(e)), self.expr(condition)); let name = self.temp_var(&ty);
                self.line(1, &format!("if {cond} {{")); self.assign_arm(&name, then); self.line(1, "} else {"); self.assign_arm(&name, otherwise); self.line(1, "}"); name
            }
            ExprKind::Num { value, text, .. } => match self.ty_of(e) {
                Ty::U32 => format!("{}u", *value as u32), Ty::I32 => format!("{}i", *value as i32), Ty::AbstractInt => text.clone(),
                Ty::Void | Ty::Bool | Ty::F32 | Ty::VecN(_) | Ty::Geo(..) | Ty::Xform(..) | Ty::Map(..) | Ty::Row(_) | Ty::Frame(_) | Ty::Table(_) | Ty::Verdict | Ty::Struct(_) | Ty::Array(..) | Ty::Id(_) | Ty::Bsdf => f32_lit(*value),
            },
            ExprKind::Bool(b) => b.to_string(), ExprKind::String(_) => unreachable!("Stage 0 literal"),
            ExprKind::Name(n) if n == "time" && !self.locals.contains(n) => if self.motion { "loft_tick_time" } else { "frame.eye.w" }.into(),
            ExprKind::Name(n) if !self.locals.contains(n) && self.p.consts.contains_key(n.as_str()) => {
                if let Some(i) = self.p.param_slot(n) { return format!("loft_params[{i}u].x"); }
                if let Some((sname, fields)) = self.p.struct_param_slots(n) {
                    let args: Vec<_> = fields.into_iter().map(|(s, w)| param_slot_wgsl(s, w)).collect();
                    return format!("loft_type_{sname}({})", args.join(", "));
                }
                let name = format!("{}_{n}{}", if self.motion { "motion_const" } else { "loft_const" }, if self.p.runtime_constant(n) { "()" } else { "" });
                let (declared, used) = (wty(self.ty_of(&self.p.consts[n.as_str()].value)), wty(self.ty_of(e)));
                let scalar = |t: &str| matches!(t, "u32" | "i32" | "f32");
                if declared != used && scalar(&declared) && scalar(&used) { format!("{used}({name})") } else { name }
            }
            ExprKind::Name(n) if n == "SceneWorld" && !self.locals.contains(n) => "0u".into(),
            ExprKind::Name(n) if self.p.worlds.contains_key(n.as_str()) && !self.locals.contains(n) => format!("{}u", 1 + self.p.worlds.keys().position(|k| *k == n).expect("checked world")),
            ExprKind::Name(n) => wgsl_name(n),
            ExprKind::Member(base, m) => {
                if let Some((table, _, field)) = atomic_target(e) && let Some(ty) = self.kernel_atomics.get(&(table.to_owned(), field.to_owned())).copied() {
                    let load = format!("atomicLoad(&{})", self.member(base, m));
                    return match ty { AtomicScalar::U32 | AtomicScalar::I32 | AtomicScalar::Float(FloatAtomics::Native) => load, AtomicScalar::Float(FloatAtomics::Fixed(_)) => format!("loft_fixed_decode({load})") };
                }
                if let ExprKind::Name(n) = &base.kind && !self.locals.contains(n) && let Some((slot, width)) = self.p.struct_param_field(n, &m.name) { return param_slot_wgsl(slot, width); }
                if let ExprKind::Name(n) = &base.kind && m.name == "cell" && self.maps.iter().any(|(k, _)| k == &map_symbol(n)) { return format!("{}_cell", map_symbol(n)); }
                self.member(base, m)
            }
            ExprKind::Index(a, i) if matches!(self.ty_of(a), Ty::Table(k) if self.tables.contains_key(k)) => { let Ty::Table(k) = self.ty_of(a) else { unreachable!("matched a table") }; let loader = self.tables[k].clone(); format!("{loader}(u32({}))", self.expr(i)) }
            ExprKind::Index(a, i) => format!("{}[{}]", self.expr(a), self.expr(i)),
            ExprKind::Unary(op, x) => format!("({}{})", match op { UnOp::Neg => "-", UnOp::Not => "!" }, self.expr(x)),
            ExprKind::Binary(op, a, b) => {
                let point = matches!(self.ty_of(b), Ty::Geo(Geo::Pt, _));
                if matches!(self.ty_of(a), Ty::Map(..)) && let ExprKind::Member(base, m) = &a.kind {
                    let ExprKind::Name(n) = &base.kind else { unreachable!("checked map ref") }; let x = self.expr(b); self.map_apply(&map_symbol(n), m.name == "to_parent", x, point)
                } else if matches!(self.ty_of(a), Ty::Xform(..)) {
                    let f = if matches!(self.ty_of(b), Ty::Xform(..)) { "loft_xf_mul" } else if point { "loft_xf_pt" } else { "loft_xf_vec" }; format!("{f}({}, {})", self.expr(a), self.expr(b))
                } else { format!("({} {} {})", self.expr(a), op.wgsl(), self.expr(b)) }
            }
            ExprKind::Ctor { args, .. } => {
                let (a, t) = (self.exprs(args), self.ty_of(e));
                if matches!(t, Ty::Geo(Geo::Dir | Geo::Norm, _)) { format!("normalize(vec3<f32>({}))", a.join(", ")) }
                else if matches!(t, Ty::Xform(..)) { format!("loft_xform_yaw({}, {})", a[0], a[1]) } else { format!("{}({})", wty(t), a.join(", ")) }
            }
            ExprKind::Call { callee, args } if matches!(callee.name.as_str(), "sample" | "sample_lod") && !self.p.fns.contains_key(callee.name.as_str()) => {
                let ExprKind::Name(name) = &args[0].value.kind else { unreachable!("checked texture name") }; self.sampled_bakes.insert(name.clone());
                let (coord, lod) = (self.expr(&args[1].value), args.get(2).map_or_else(|| "0.0".into(), |a| self.expr(&a.value)));
                crate::bake_tex::sample_expression(self.p.bakes[name.as_str()], &coord, &lod, self.kernel_sampling)
            }
            ExprKind::Call { callee, args } if matches!(callee.name.as_str(), "sample_c2" | "loft_dsample") => {
                let ExprKind::Name(n) = &args[0].value.kind else { unreachable!("checked scan name") }; let l = self.luts.iter().find(|l| &l.name == n).expect("baked scan");
                format!("{}({}u, {}u, {}, {}, {})", if callee.name == "sample_c2" { "loft_sample" } else { "loft_dsample" }, l.offset, l.n, f32_lit(f64::from(l.lo)), f32_lit(f64::from(l.hi)), self.exprs(&args[1..]).join(", "))
            }
            ExprKind::Call { callee, .. } if callee.name == "loft_zero" => match self.ty_of(e) {
                Ty::U32 => "0u".into(), Ty::I32 | Ty::AbstractInt => "0i".into(), Ty::F32 => "0.0".into(),
                Ty::Frame(_) => "LoftFrame(vec3<f32>(0.0), vec3<f32>(0.0), vec3<f32>(0.0), vec3<f32>(0.0))".into(),
                t @ (Ty::VecN(_) | Ty::Geo(..)) => format!("{}(0.0)", wty(t)),
                other @ (Ty::Void | Ty::Bool | Ty::Xform(..) | Ty::Map(..) | Ty::Row(_) | Ty::Table(_) | Ty::Verdict | Ty::Struct(_) | Ty::Array(..) | Ty::Id(_) | Ty::Bsdf) => unreachable!("checked zero of {other}"),
            },
            ExprKind::Call { callee, args } if callee.name == "loft_vec" => self.expr(&args[0].value),
            ExprKind::Call { callee, args } if callee.name == "eval_bsdf" && !self.p.fns.contains_key("eval_bsdf") && args.len() == 4 && self.prepared_args.as_ref().is_some_and(|params| args.iter().zip(params).all(|(arg, key)| matches!(&arg.value.kind, ExprKind::Name(name) if name == key) && self.locals.iter().filter(|name| *name == key).count() == 1)) => {
                let [b, n, v] = self.prepared_args.as_ref().unwrap().each_ref().map(|a| wgsl_name(a));
                format!("loft_eval_prepared({b}, {n}, {v}, {}, loft_lighting)", self.expr(&args[3].value))
            }
            ExprKind::Call { callee, args } => self.call_expr(e, callee, args),
        }
    }

    fn call_expr(&mut self, e: &Expr, callee: &Ident, args: &[Arg]) -> String {
        if callee.name == "unknown" && !self.p.fns.contains_key("unknown") {
            let ExprKind::Name(reason) = &args[0].value.kind else { unreachable!("checked reason") }; return format!("CheckValue(3u, {}u, 0.0)", loft_check::reason(reason).expect("checked reason") as u32);
        }
        if callee.name == "emit_event" {
            let tag = if let ExprKind::Name(name) = &args[0].value.kind { format!("{}u", crate::events::event_tag(name)) } else { self.expr(&args[0].value) };
            return format!("emit_event({tag}, {})", self.exprs(&args[1..]).join(", "));
        }
        if callee.name == "atomic_add" {
            let ((table, index, field), value) = (atomic_target(&args[0].value).expect("checked atomic destination"), self.expr(&args[1].value));
            if matches!(self.kernel_atomics.get(&(table.to_owned(), field.to_owned())), Some(AtomicScalar::Float(FloatAtomics::Fixed(_)))) { return format!("{}(u32({}), {value})", float_atomic_symbol(table, field), self.expr(index)); }
            let ExprKind::Member(base, member) = &args[0].value.kind else { unreachable!("checked atomic destination") }; return format!("atomicAdd(&{}, {value})", self.member(base, member));
        }
        if let Some(&(_, fields)) = self.p.structs.get(callee.name.as_str()) {
            let ordered = self.bound_exprs(loft_check::check::ParameterList::Struct(fields), args, e.span);
            return format!("loft_type_{}({})", callee.name, ordered.join(", "));
        }
        if let Some(&f) = self.p.fns.get(callee.name.as_str()) && (args.iter().any(|x| x.name.is_some()) || args.len() != f.params.len()) {
            let ordered: Vec<_> = self.bound_exprs(loft_check::check::ParameterList::Function(f), args, e.span)
                .into_iter().zip(&f.params).filter_map(|(v, prm)| (!matches!(&prm.ty, Some(TyExpr::Table(_)))).then_some(v)).collect();
            return format!("{}{}({})", if self.motion { "motion_" } else { "" }, fn_symbol(&callee.name), ordered.join(", "));
        }
        let a: Vec<String> = args.iter().filter_map(|x| (!self.is_table(&x.value)).then(|| self.expr(&x.value))).collect();
        match callee.name.as_str() {
            "place" => return format!("loft_xform_yaw({}, {})", a[0], a.get(1).map(String::as_str).unwrap_or("0.0")),
            "workgroup_barrier" => return "workgroupBarrier()".into(), "subgroup_add" => return format!("subgroupAdd({})", a[0]),
            "global_id" => return format!("loft_gid[{}]", a[0]), "coords" => return a[0].clone(),
            "sky_zenith" => return "loft_params[1u].xyz".into(), "sky_horizon" => return "loft_params[2u].xyz".into(),
            "has_sky" => return "(loft_params[1u].w != 0.0)".into(), "sun_color" => return "loft_params[0u].xyz".into(),
            "inscatter_joint" => return format!("loft_authored_volume({}, {}, {}, {}, {})", a[0], a[1], a[2], if a.len() == 5 { a[3].as_str() } else { "24u" }, a.last().unwrap()),
            _ => {}
        }
        if self.p.fns.contains_key(callee.name.as_str()) { return format!("{}{}({})", if self.motion { "motion_" } else { "" }, fn_symbol(&callee.name), a.join(", ")); }
        if let Ok(Some(call)) = loft_check::world::WorldCall::resolve(&callee.name, &a, e.span) {
            use loft_check::world::{LightSelection, WorldQuery::*};
            let w = call.world.as_deref().unwrap_or("0u");
            return match call.query {
                Trace { ray } => format!("loft_trace({w}, {ray})"), Visible { a, b } => format!("loft_visible({w}, {a}, {b})"),
                Sky { direction } => format!("{}({direction})", fn_symbol(self.p.linked(callee.span, "sky_dome").expect("checked sky binding"))),
                Medium { point } => format!("loft_medium({w}, {point})"), Material { hit } => format!("loft_material({w}, {hit})"),
                Light { selection: LightSelection::Indexed(i), point, rng } => format!("loft_light({w}, {i}, {point}, {rng})"),
                Light { selection: LightSelection::Pick, point, rng } => format!("loft_pick_light({w}, {point}, {rng})"),
            };
        }
        let name = builtin_name(&callee.name);
        if name == "eval_bsdf" && shape_of(self.p, &args[0].value, &self.bsdf_locals, &mut BTreeSet::new()).is_ok_and(|s| s.same_as(&Shape::world())) { return format!("loft_eval_material({})", a.join(", ")); }
        if matches!(name, "held" | "missed") { return format!("CheckValue({}u, 0u, {})", if name == "held" { 1 } else { 2 }, a[0]); }
        let symbol = match lookup(name) {
            Some(s) if self.motion && self.motion_tier.is_det() && s.motion_math == MotionClass::Fixed => return format!("det_{}({})", s.name, a.join(", ")),
            Some(s) => match s.wgsl { WgslLowering::Direct(sym) => sym, WgslLowering::Custom => name }, None => name,
        };
        format!("{symbol}({})", a.join(", "))
    }

    fn member(&mut self, base: &Expr, name: &Ident) -> String {
        if let Ty::Row(kind) = self.ty_of(base) && let Some(v) = self.fixed.get(&(kind.clone(), name.name.clone())) { return v.clone(); }
        let field = if matches!(self.ty_of(base), Ty::Frame(_)) { frame_field(&name.name).to_owned() } else if matches!(self.ty_of(base), Ty::Row(_)) { format!("r_{}", name.name) } else { member_name(&name.name) };
        format!("{}.{field}", self.expr(base))
    }

    pub fn header(&mut self, nonce: &str) { self.out += &tpl(PRELUDE, &[("NONCE", nonce)]); self.out += concat!(include_str!("../../../stdlib/core/xform_yaw.wgsl"), "\n"); }
    fn sampled_textures(&mut self) { self.out.push_str(&crate::bake_tex::sampled_declarations(self.p, &self.sampled_bakes, self.kernel_sampling)); }

    fn row_parts(&self, k: &KindDecl, buffer: &str) -> (Vec<String>, Vec<String>, u32) {
        let (mut fields, mut loads, mut offset) = (vec![], vec![], 0);
        let word = |i| format!("{buffer}[o + {i}u]"); let words = |r: std::ops::Range<u32>| r.map(word).collect::<Vec<_>>().join(", "); let vec3 = |s| format!("vec3<f32>({})", words(s..s + 3));
        for rf in &k.row {
            let t = self.resolve(&rf.ty);
            let load = self.fixed.get(&(k.name.name.clone(), rf.name.name.clone())).cloned().unwrap_or_else(|| match &t {
                Ty::F32 => word(offset), Ty::U32 | Ty::Id(_) => format!("bitcast<u32>({})", word(offset)), Ty::I32 => format!("bitcast<i32>({})", word(offset)),
                Ty::Bool => format!("({} != 0.0)", word(offset)), Ty::VecN(n) => format!("vec{n}<f32>({})", words(offset..offset + u32::from(*n))), Ty::Geo(..) => vec3(offset),
                Ty::Xform(..) => format!("LoftXform(mat3x3<f32>({}), {})", words(offset..offset + 9), vec3(offset + 9)),
                Ty::Frame(_) => format!("LoftFrame({}, {}, {}, {})", vec3(offset), vec3(offset + 3), vec3(offset + 6), vec3(offset + 9)),
                other @ (Ty::Void | Ty::AbstractInt | Ty::Map(..) | Ty::Row(_) | Ty::Table(_) | Ty::Verdict | Ty::Struct(_) | Ty::Array(..) | Ty::Bsdf) => unreachable!("checked row field type {other}"),
            });
            fields.push(format!("  r_{}: {},", rf.name.name, wty(&t))); loads.push(load); offset += t.words().expect("checked storable");
        }
        fields.push("  loft_lo: vec3<f32>,\n  loft_hi: vec3<f32>,\n  loft_lip: f32,".into()); loads.extend([vec3(offset), vec3(offset + 3), word(offset + 6)]); (fields, loads, offset + abi::HIDDEN_WORDS)
    }

    pub fn row_loader(&mut self, k: &KindDecl, name: &str, buffer: &str, loader: &str) {
        let (fields, loads, stride) = self.row_parts(k, buffer);
        if name != "Row" { let _ = writeln!(self.out, "struct {name} {{\n{}\n}}", fields.join("\n")); }
        let _ = writeln!(self.out, "fn {loader}(i: u32) -> {name} {{\n  let o = i * {stride}u;\n  return {name}(\n    {}\n  );\n}}", loads.join(",\n    "));
    }

    pub fn foreign_table(&mut self, k: &KindDecl, group: u32, binding: u32) {
        let n = &k.name.name; let _ = writeln!(self.out, "@group({group}) @binding({binding}) var<storage, read> loft_rows_{n}: array<f32>;");
        self.row_loader(k, &format!("Row_{n}"), &format!("loft_rows_{n}"), &format!("loft_read_{n}"));
        self.foreign_rows.insert(n.clone()); self.tables.insert(n.clone(), format!("loft_read_{n}"));
    }

    pub fn row_header(&mut self, k: &KindDecl) {
        self.out.push_str(&self.kind_row(k, "rows", "i * STRIDE"));
        self.out.push_str("struct KindParams { kind_id: u32, base: u32, n_rows: u32, pad: u32 }\n");
        self.out.push_str(if self.motion { "@group(2) @binding(0) var<storage, read_write> rows: array<f32>;\n" } else { "@group(1) @binding(0) var<storage, read> rows: array<f32>;\n" });
        self.out.push_str("@group(1) @binding(1) var<storage, read> visible: array<u32>;\n@group(1) @binding(2) var<uniform> kp: KindParams;\n@group(1) @binding(3) var<storage, read> luts: array<f32>;\n");
        self.out.push_str(LUTS);
    }

    fn kind_row(&self, k: &KindDecl, buffer: &str, base: &str) -> String {
        let (fields, loads, stride) = self.row_parts(k, buffer);
        let pose = pose_field(k).map_or_else(|| "LoftXform(mat3x3<f32>(1.0, 0.0, 0.0, 0.0, 1.0, 0.0, 0.0, 0.0, 1.0), vec3<f32>(0.0))".into(), |i| format!("r.r_{}", k.row[i].name.name));
        format!("// kind {}: one module for every instance; rows are data.\nstruct Row {{\n{}\n}}\nconst STRIDE: u32 = {stride}u;\nfn load_row(i: u32) -> Row {{\n  let o = {base};\n  return Row(\n    {}\n  );\n}}\nfn loft_pose(r: Row) -> LoftXform {{ return {pose}; }}\n\n", k.name.name, fields.join("\n"), loads.join(",\n    "))
    }

    pub fn constants(&mut self, constants: &BTreeSet<String>) {
        self.locals.clear();
        for name in constants {
            if self.p.param_slot(name).is_some() || self.p.struct_param_slots(name).is_some() { continue; }
            let decl = self.p.consts[name.as_str()]; let (t, pfx) = (wty(self.ty_of(&decl.value)), if self.motion { "motion_const" } else { "loft_const" });
            if self.p.runtime_constant(name) { let _ = writeln!(self.out, "fn {pfx}_{name}() -> {t} {{"); let v = self.expr(&decl.value); let _ = writeln!(self.out, "  return {v};\n}}"); }
            else { let v = self.expr(&decl.value); let _ = writeln!(self.out, "const {pfx}_{name}: {t} = {v};"); }
        }
    }

    fn library(&mut self, fns: &[&FnDecl], consts: &BTreeSet<String>) { self.emit_reachable_structs(fns, consts); self.constants(consts); for f in fns { self.func(f, &fn_symbol(&f.name.name)); } }
}

fn material_layout(p: &Prog, k: &KindDecl) -> Res<Shape> {
    let f = k.query(QueryKind::Material).expect("checked material"); let shape = fn_shape(p, f, &mut BTreeSet::new())?;
    if shape.lobes.iter().any(|(name, _)| name == WORLD_MATERIAL) { return Err(loft_ir::Diag::new(loft_ir::Code::E405, f.name.span, "a kind material needs a static lobe layout", "evaluate World materials in a World shader")); } Ok(shape)
}

pub struct KindModule { raster_prefix: String, queries: String, raster_bindings: String, shade: String, twin: String, sampled_bakes: BTreeSet<String> }
impl KindModule {
    pub fn source(&self, p: &Prog<'_>) -> String { let tex = crate::bake_tex::sampled_declarations(p, &self.sampled_bakes, false); format!("{}{}{tex}{}{}{}", self.raster_prefix, self.queries, self.raster_bindings, self.shade, self.twin) }
}

pub fn kind_reads(p: &Prog, k: &KindDecl) -> Vec<String> {
    let mut roots: Vec<&FnDecl> = k.queries.iter().map(|(_, f)| f).chain(&k.fns).collect(); roots.extend(reachable(p, &roots, &[]).0);
    let mut reads = Vec::new();
    for f in roots { for (n, _) in References::function(f).names { if n != k.name.name && p.kinds.contains_key(n) && !reads.iter().any(|r| r == n) { reads.push(n.to_owned()); } } }
    reads
}

pub fn bounds_module(mut em: Emitter<'_, '_>, k: &KindDecl, draw: Draw) -> String {
    em.header(abi::NONCE_PLACEHOLDER); em.motion = true; em.row_header(k); em.motion = false;
    let template = if let Some(q) = k.query(QueryKind::Bound).or_else(|| k.query(QueryKind::Surface)) {
        let p = em.p; em.tables.insert(k.name.name.clone(), "load_row".into());
        for (j, read) in kind_reads(p, k).iter().enumerate() { em.foreign_table(p.kinds[read.as_str()], 1, 4 + j as u32); }
        let (lib, consts) = reachable(p, &[q], &[]); em.library(&lib, &consts); em.emit_reachable_structs(&[q], &BTreeSet::new()); em.func(q, "loft_live_bound"); em.sampled_textures();
        if k.query(QueryKind::Bound).is_some() { include_str!("../../../stdlib/core/bounds_query.wgsl").to_owned() }
        else if let Draw::Surface { nu, nv } = draw { tpl(include_str!("../../../stdlib/core/bounds_grid.wgsl"), &[("NU", &nu.to_string()), ("NV", &nv.to_string())]) } else { unreachable!("surface query draws a grid") }
    } else { em.row_loader(k, "Row", "loft_initial_rows", "loft_initial_row"); include_str!("../../../stdlib/core/bounds_rigid.wgsl").into() };
    em.out + include_str!("../../../stdlib/core/bounds_store.wgsl") + &template
}

pub fn tile_form(p: &Prog, k: &KindDecl, draw: Draw, aov: Aov, sources: &loft_ir::Sources) -> bool { draw == Draw::Analytic && aov == Aov::Beauty && segment_arguments(p, k, sources).is_some() }

fn traced_march(count_steps: bool, guard: Option<(u32, f32)>) -> String {
    let prefix = guard.map_or_else(String::new, |(b, r)| tpl(include_str!("../../../stdlib/core/march_guard.wgsl"), &[("HEADER", &b.to_string()), ("EYE_REACH", &format!("{r:?}"))]));
    let step = |s| if count_steps { s } else { "" };
    tpl(include_str!("../../../stdlib/core/march.wgsl"), &[("GUARD", &prefix), ("STEPS_INIT", step("  var steps = 0u;\n")), ("STEPS_4", step("    steps += 1u;\n")), ("STEPS_8", step("        steps += 1u;\n"))])
}

pub fn emit_kind_module<'a>(mut em: Emitter<'a, '_>, k: &KindDecl, lighting: shade_tiles::Lighting<'a>, draw: Draw, (aov, split_ao): (Aov, bool), guard: Option<(u32, f32)>, sources: &loft_ir::Sources) -> Res<KindModule> {
    let p = em.p;
    let (light, coverage, contact) = match lighting { shade_tiles::Lighting::Bsdf(b, vis) => (Some(b.callback), matches!(vis, shade_tiles::Visibility::Coverage), b.contact), shade_tiles::Lighting::World { .. } => (None, false, false) };
    em.header(abi::NONCE_PLACEHOLDER);
    let (roots, mesh): (Vec<&FnDecl>, _) = (k.queries.iter().filter(|(q, _)| *q != QueryKind::Bound).map(|(_, f)| f).chain(&k.fns).collect(), matches!(draw, Draw::Mesh { .. }));
    let mesh_lobe = mesh.then(|| p.linked(k.name.span, "ggx")).transpose()?;
    let (lib, consts) = reachable(p, &roots, &light.into_iter().chain(mesh_lobe).collect::<Vec<_>>());
    em.row_header(k); em.tables.insert(k.name.name.clone(), "load_row".into());
    for (j, read) in kind_reads(p, k).iter().enumerate() { em.foreign_table(p.kinds[read.as_str()], 1, 4 + j as u32); }
    let raster_prefix = std::mem::take(&mut em.out);
    let layout = if mesh { Shape::default() } else { material_layout(p, k)? };
    em.material = Some(mesh_lobe.map_or_else(|| layout.clone(), |lobe| Shape::lobe(lobe, 3)));
    let mut lobes: Vec<_> = layout.lobes.iter().map(|(n, a)| (n.as_str(), *a)).collect();
    let mut lobe_normals = layout.lobe_normals.clone();
    if let Some(lobe) = mesh_lobe { lobes.push((lobe, 3)); lobe_normals.push(None); }
    let prepare = light.filter(|n| lighting::uses_bsdf_loop(&em, p.fns[*n]));
    let invariants: Vec<_> = lobes.iter().map(|(n, _)| if prepare.is_some() { lighting::invariant_lets(p, p.fns[n]) } else { Vec::new() }).collect();
    let (bfields, mut evals, mut prepared_evals) = (em.lobe_fields(&lobes, layout.weights, layout.normals), String::new(), String::new());
    for (i, (name, arity)) in lobes.iter().enumerate() {
        let n_expr = lobe_normals[i].map_or_else(|| "n".into(), |k| format!("b.n{k}"));
        let args = (0..*arity).map(|j| format!("b.l{i}_{j}")).chain([n_expr, "v".into(), "l".into()]).collect::<Vec<_>>().join(", ");
        let sym = fn_symbol(name); let _ = writeln!(evals, "  let r{i} = {sym}({args});");
        let _ = writeln!(prepared_evals, "  let r{i} = {};", if invariants[i].is_empty() { format!("{sym}({args})") } else { format!("loft_prepared_lobe_{i}({args}, prepared)") });
        if layout.weights == 0 { let line = if *name == "emit_lobe" { format!("  emission += r{i}.xyz;\n") } else { format!("  c = c * r{i}.w + r{i}.xyz;\n") }; evals.push_str(&line); prepared_evals.push_str(&line); }
    }
    let result = if layout.weights == 0 { "c + emission".into() } else {
        em.out.push_str("struct LoftMaterial { c: vec3<f32>, t: f32, e: vec3<f32> }\n");
        let mut combine = String::new(); let res = layout.eval(&mut combine); evals.push_str(&combine); prepared_evals.push_str(&combine); res
    };
    let (mut horizon, mut finite_support) = ("0.0".to_owned(), layout.normals == 0);
    for (i, (name, _)) in lobes.iter().enumerate() { match *name { "ggx" | "coat" | "film" | "lambert" | "sheen" | "emit_lobe" | "ggx_bump" | "coat_bump" | "sheen_bump" => {} "sss" => horizon = format!("max({horizon}, clamp(b.l{i}_1 * 4.0, 0.0, 1.0))"), _ => finite_support = false } }
    let support = if finite_support { format!("  if dot(n, l) <= -{horizon} && dot(l, l) > 0.0 {{ return vec3<f32>(0.0); }}\n") } else { String::new() };
    let _ = write!(em.out, "// The material's lobes, bottom first; `l = 0` asks for emitted radiance.\nstruct Bsdf {{\n{}\n}}\nfn eval_bsdf(b: Bsdf, n: vec3<f32>, v: vec3<f32>, l: vec3<f32>) -> vec3<f32> {{\n{support}  var c = vec3<f32>(0.0);\n  var emission = vec3<f32>(0.0);\n{evals}  return {result};\n}}\n\n", bfields.join("\n"));
    if invariants.iter().any(|idx| !idx.is_empty()) { lighting::emit_prepared(&mut em, &lobes, &lobe_normals, &invariants, &format!("{support}  var c = vec3f(0.0);\n  var emission = vec3f(0.0);\n{prepared_evals}  return {result};\n")); em.prepare_light = prepare; }
    em.library(&lib, &consts); em.emit_reachable_structs(&roots, &BTreeSet::new()); for f in &k.fns { em.func(f, "loft_surface_jvp"); }
    for (which, f) in &k.queries { em.func(f, match which { QueryKind::Bound => continue, QueryKind::Visible => "q_visible", QueryKind::Trace => "q_trace", QueryKind::Material => "q_material", QueryKind::Surface => "q_surface" }); }
    let (count_steps, uses_world_hit) = (aov == Aov::SdfSteps && draw == Draw::Traced, light.is_none() && aov == Aov::Beauty);
    let surface_cross = |uv: &str| if k.proof == GeometryProof::Required { format!("let cr = cross(loft_surface_jvp(row, {uv}.x, {uv}.y, 1.0, 0.0), loft_surface_jvp(row, {uv}.x, {uv}.y, 0.0, 1.0));") } else {
        let s = FINITE_DIFF_STEP; format!("let a0 = q_surface(row, {uv}.x - {s}, {uv}.y - {s});\n  let a1 = q_surface(row, {uv}.x + {s}, {uv}.y - {s});\n  let a2 = q_surface(row, {uv}.x - {s}, {uv}.y + {s});\n  let a3 = q_surface(row, {uv}.x + {s}, {uv}.y + {s});\n  let cr = cross((a1 - a0) + (a3 - a2), (a2 - a0) + (a3 - a1));")
    };
    let (vis, mut geometry, twin_geo, has_contact) = match draw {
        Draw::Surface { nu, nv } => (
            tpl(include_str!("../../../stdlib/core/surface_vis.wgsl"), &[("NU", &nu.to_string()), ("NV", &nv.to_string())]) + &surface::indexed_grid(p, k.query(QueryKind::Surface).expect("surface query"), nu, nv),
            tpl(include_str!("../../../stdlib/render/surface_geometry.wgsl"), &[("CROSS", &surface_cross("uv"))]),
            tpl(include_str!("../../../stdlib/render/surface_twin.wgsl"), &[("CROSS", &surface_cross("a"))]), false,
        ),
        Draw::Mesh { .. } => { let (v, g, t) = crate::mesh::draw(); (v, g, t, false) }
        Draw::Analytic | Draw::Traced => {
            let primary_dir = if uses_world_hit { "loft_ray(v.pos.xy)" } else { "normalize(v.wp - ro)" };
            let (row_id, corner_id) = if tile_form(p, k, draw, aov, sources) { ("var slot = kp.base + ii; if vi >= 36u { slot = (vi / 36u - 1u) * kp.n_rows + ii; } let r = visible[slot];", "vi % 36u") } else { ("let r = visible[kp.base + ii];", "vi") };
            let (hit, split_ao) = match draw {
                Draw::Analytic if uses_world_hit => ("  let near = select(0.0001, 0.0, frame.cold.y == 1u);\n  let local_t = q_visible(row, loft_xf_pt(xf, ro + near * rd), lrd);\n  if local_t < 0.0 { discard; }\n  let t = near + local_t;\n".to_owned(), false),
                Draw::Analytic => ("  let t = q_visible(row, lro, lrd);\n  if t < 0.0 { discard; }\n".to_owned(), split_ao && aov == Aov::Beauty),
                Draw::Traced => (traced_march(count_steps, guard), false), Draw::Surface { .. } | Draw::Mesh { .. } => unreachable!("ray draw"),
            };
            let dist = if count_steps { "((bitcast<u32>(t) & 0xffffff00u) | steps)" } else { "bitcast<u32>(t)" };
            let vis_twin = if k.query(QueryKind::Visible).is_some() { "q_visible(row, pl, dl)" } else { "0.0" };
            let use_contact = contact && aov == Aov::Beauty && !split_ao;
            let geo_tpl = if split_ao { include_str!("../../../stdlib/render/ray_geometry_split_ao.wgsl") } else if use_contact { include_str!("../../../stdlib/render/ray_geometry_contact.wgsl") } else { include_str!("../../../stdlib/render/ray_geometry.wgsl") };
            (tpl(include_str!("../../../stdlib/core/ray_vis.wgsl"), &[("ROW_ID", row_id), ("CORNER_ID", corner_id), ("PRIMARY_DIRECTION", primary_dir), ("HIT", &hit), ("DISTANCE", dist)]), tpl(geo_tpl, &[("DISTANCE_BITS", if count_steps { "v.y & 0xffffff00u" } else { "v.y" })]), tpl(include_str!("../../../stdlib/core/ray_twin.wgsl"), &[("VISIBLE_TWIN", vis_twin)]), use_contact)
        }
    };
    let black = "vec3<f32>(0.0)";
    let (shade, diagnostics) = match aov {
        Aov::Beauty => (light.map_or_else(|| black.into(), |l| {
            let (shadow, ao) = if contact {
                let ao = match draw { Draw::Surface { .. } | Draw::Mesh { .. } => "loft_screen_ao(p, n, px)", Draw::Analytic | Draw::Traced => "min(ao, loft_screen_ao(p, n, px))" };
                (if has_contact { "loft_shadow(p, n, px) * loft_contact_shadow" } else { "loft_shadow(p, n, px) * loft_screen_contact_shadow(p, n, sun, px)" }, ao)
            } else { ("loft_shadow(p, n)", "ao") };
            format!("{}(b, n, -rd, sun, {shadow}, {ao})", fn_symbol(l))
        }), ""),
        Aov::Albedo => (layout.first_field(|i, name| { let f = p.fns[name]; f.params.iter().take(f.params.len().saturating_sub(3)).position(|p| p.name.name == "albedo").map(|j| format!("b.l{i}_{j}")) }, black).unwrap_or_else(|| black.into()), ""),
        Aov::Normal => ("n * 0.5 + 0.5".into(), ""), Aov::Depth => ("vec3<f32>(min(log2(1.0 + distance(p, frame.eye.xyz)) / 10.0, 254.0 / 255.0))".into(), ""),
        Aov::Id => ("loft_id(v.x)".into(), aov::ID_HASH), Aov::SdfSteps => (format!("loft_steps({})", if count_steps { "f32(v.y & 255u) / 192.0" } else { "0.0" }), aov::TRACE_STEPS),
        Aov::LipschitzRatio if matches!(draw, Draw::Surface { .. }) => (black.into(), aov::LIPSCHITZ_RATIO),
        Aov::LipschitzRatio => { geometry.push_str(include_str!("../../../stdlib/core/ray_lipschitz.wgsl")); ("loft_ratio(ratio)".into(), aov::LIPSCHITZ_RATIO) }
        Aov::Overdraw => (black.into(), aov::OVERDRAW),
    };
    em.out.extend(std::mem::take(&mut em.bsdf_structs).into_values());
    let (edge_helpers, ownership, alpha) = if coverage && aov == Aov::Beauty && matches!(draw, Draw::Analytic | Draw::Traced) { (shade_tiles::bsdf_coverage(), shade_tiles::COVERAGE_OWNER, "loft_alpha") } else { (String::new(), "  if v.x == LOFT_EMPTY || (v.x >> 24u) != kp.kind_id { return; }\n", "1.0") };
    let shadow_wgsl = if contact { include_str!("../../../stdlib/core/shadow_soft.wgsl") } else { include_str!("../../../stdlib/core/shadow.wgsl") };
    let contact_wgsl = if contact && aov == Aov::Beauty { concat!("\n\n", include_str!("../../../stdlib/core/screen_contact.wgsl")) } else { "" };
    let raster_bindings = tpl(include_str!("../../../stdlib/render/raster_bindings.wgsl"), &[("VIS", &vis), ("DIAGNOSTICS", diagnostics), ("SHADOW", shadow_wgsl), ("CONTACT", contact_wgsl)]);
    let shade = edge_helpers + &tpl(include_str!("../../../stdlib/render/shade_raster.wgsl"), &[("OWNERSHIP", ownership), ("GEOMETRY", &geometry), ("SHADE", &shade), ("ALPHA", alpha)]);
    let [l0, l1, l2] = unit(TWIN_LIGHT).map(|v| f32_lit(f64::from(v)));
    let twin = tpl(include_str!("../../../stdlib/render/query_twin.wgsl"), &[("TWIN_GEO", &twin_geo), ("L0", &l0), ("L1", &l1), ("L2", &l2)]);
    Ok(KindModule { raster_prefix, queries: em.out, raster_bindings, shade, twin, sampled_bakes: em.sampled_bakes })
}

/// Advance past a `//` line comment (stopping before `\n`) or one step inside nested `/* ... */`.
pub fn skip_wgsl_comment(b: &[u8], i: &mut usize, depth: &mut usize) -> bool {
    if *depth > 0 {
        if b[*i..].starts_with(b"/*") { *depth += 1; *i += 2; } else if b[*i..].starts_with(b"*/") { *depth -= 1; *i += 2; } else { *i += 1; }
        return true;
    }
    if b[*i..].starts_with(b"//") { while *i < b.len() && b[*i] != b'\n' { *i += 1; } return true; }
    if b[*i..].starts_with(b"/*") { *depth = 1; *i += 2; return true; }
    false
}

// An expanded template still has unresolved callback symbols, so its types
// cannot be read from a validated Naga module yet. Keep the body verbatim.
fn template_types(body: &str) -> BTreeSet<String> {
    let (b, mut i, mut depth) = (body.as_bytes(), 0, 0);
    let mut types = BTreeSet::new();
    let mut declares = false;
    // Loft names are ASCII. Keep non-ASCII identifier continuations in the
    // same token, so a longer WGSL name never hides a Loft declaration.
    let word = |c: u8| c.is_ascii_alphanumeric() || c == b'_' || !c.is_ascii();
    while i < b.len() {
        if skip_wgsl_comment(b, &mut i, &mut depth) { continue; }
        if !word(b[i]) {
            if !b[i].is_ascii_whitespace() { declares = false; }
            i += 1;
            continue;
        }
        let start = i;
        while i < b.len() && word(b[i]) { i += 1; }
        let token = &body[start..i];
        if declares && let Some(name) = token.strip_prefix("loft_type_") { types.insert(name.to_owned()); }
        declares = matches!(token, "struct" | "alias");
    }
    types
}

pub fn template_module(p: &Prog, types: &[Ty], functions: &[&str], body: &str) -> String {
    let (mut directives, mut rest) = (String::new(), String::with_capacity(body.len()));
    for line in body.lines() { let t = line.trim_start(); let dst = if (t.starts_with("enable ") || t.starts_with("requires ")) && t.ends_with(';') { &mut directives } else { &mut rest }; let _ = writeln!(dst, "{line}"); }
    let header = if functions.is_empty() { tpl(PRELUDE, &[("NONCE", abi::NONCE_PLACEHOLDER)]) } else {
        let mut em = Emitter::new(p, types);
        em.header(abi::NONCE_PLACEHOLDER);
        em.emitted_structs.extend(template_types(&rest));
        let (lib, consts) = reachable(p, &[], functions);
        em.library(&lib, &consts);
        em.out
    };
    format!("{directives}{header}{rest}")
}

fn atomic_target(expr: &Expr) -> Option<(&str, &Expr, &str)> {
    let ExprKind::Member(base, field) = &expr.kind else { return None }; let ExprKind::Index(table, index) = &base.kind else { return None };
    let ExprKind::Name(table) = &table.kind else { return None }; Some((table, index, &field.name))
}

#[derive(Clone, Copy)] pub enum FloatAtomics { Native, Fixed(u32) }
#[derive(Clone, Copy)] enum AtomicScalar { I32, U32, Float(FloatAtomics) }

fn float_atomic_symbol(table: &str, field: &str) -> String { format!("loft_atomic_add_{}_{table}_{field}", table.len()) }
fn storage_fields<'a>(p: &Prog<'a>, row: &str) -> &'a [RowField] { p.kinds.get(row).map_or_else(|| p.structs[row].1, |k| &k.row) }
fn row_field_name(p: &Prog<'_>, row: &str, field: &str) -> String { if p.kinds.contains_key(row) { format!("r_{field}") } else { member_name(field) } }

fn table_struct(em: &mut Emitter<'_, '_>, symbol: &str, row: &str, parameter: Option<&str>) {
    if parameter.is_none() && symbol.starts_with("loft_type_") && !em.emitted_structs.insert(row.to_owned()) { return; }
    let _ = writeln!(em.out, "struct {symbol} {{");
    for field in storage_fields(em.p, row) {
        let name = &field.name.name;
        let ty = match parameter.and_then(|p| em.kernel_atomics.get(&(p.to_owned(), name.clone()))) {
            Some(AtomicScalar::U32) => "atomic<u32>".into(), Some(AtomicScalar::Float(FloatAtomics::Native)) => "atomic<f32>".into(),
            Some(AtomicScalar::I32 | AtomicScalar::Float(FloatAtomics::Fixed(_))) => "atomic<i32>".into(), None => wty(&em.resolve(&field.ty)),
        };
        let _ = writeln!(em.out, "  {}: {ty},", row_field_name(em.p, row, name));
    }
    em.out.push_str("}\n");
}

fn nested_table_structs(em: &mut Emitter<'_, '_>, rows: &[&str]) {
    let (mut emitted, mut pending) = (BTreeSet::new(), rows.to_vec());
    while let Some(row) = pending.pop() {
        for field in storage_fields(em.p, row) {
            let mut ty = em.resolve(&field.ty); while let Ty::Array(elem, _) = ty { ty = *elem; }
            if let Ty::Struct(n) = ty && let Some((&n, _)) = em.p.structs.get_key_value(n.as_str()) && n != "World" && emitted.insert(n) { pending.push(n); }
        }
    }
    for name in emitted { table_struct(em, &format!("loft_type_{name}"), name, None); }
}

pub fn kernel_uses_float(k: &KernelDecl, types: &[Ty]) -> bool { References::function(&k.f).atomic_targets.iter().any(|t| types[t.id as usize] == Ty::F32) }

pub fn kernel_module(p: &Prog<'_>, types: &[Ty], k: &KernelDecl, arguments: &[String], bindings: &[(&str, &str, loft_ir::PassBinding, u32)], workgroup: [u32; 3], float_atomics: FloatAtomics) -> (String, Vec<loft_ir::PassBinding>) {
    let mut em = Emitter::new(p, types); em.kernel_sampling = true; em.header(abi::NONCE_PLACEHOLDER);
    for target in References::function(&k.f).atomic_targets {
        let (table, _, field) = atomic_target(target).expect("checked atomic destination");
        let scalar = match em.ty_of(target) {
            Ty::U32 => AtomicScalar::U32, Ty::I32 => AtomicScalar::I32, Ty::F32 => AtomicScalar::Float(float_atomics),
            Ty::Void | Ty::Bool | Ty::AbstractInt | Ty::VecN(_) | Ty::Geo(..) | Ty::Xform(..) | Ty::Map(..) | Ty::Row(_) | Ty::Frame(_) | Ty::Table(_) | Ty::Verdict | Ty::Struct(_) | Ty::Array(..) | Ty::Id(_) | Ty::Bsdf => unreachable!("checked atomic scalar"),
        };
        em.kernel_atomics.insert((table.to_owned(), field.to_owned()), scalar);
    }
    let (mut encode, mut decode, mut converted) = (String::new(), String::new(), Vec::new());
    let (helpers, consts) = reachable(p, &[&k.f], &[]);
    nested_table_structs(&mut em, &bindings.iter().map(|(_, r, _, _)| *r).collect::<Vec<_>>());
    em.library(&helpers, &consts); em.emit_reachable_structs(&[&k.f], &BTreeSet::new());
    for (param, row, binding, capacity) in bindings {
        let (ty, resource) = (format!("LoftTable_{param}"), wgsl_name(param)); table_struct(&mut em, &ty, row, Some(param));
        let access = if binding.access == loft_ir::BindAccess::ReadStorage { "read" } else { "read_write" };
        let _ = writeln!(em.out, "@group({}) @binding({}) var<storage, {access}> {resource}: array<{ty}>;", binding.group, binding.slot);
        let mut conversions = Vec::new();
        for ((table, field), kind) in &em.kernel_atomics {
            if table != param || !matches!(kind, AtomicScalar::Float(FloatAtomics::Fixed(_))) { continue; }
            let (function, field) = (float_atomic_symbol(table, field), row_field_name(p, row, field));
            em.out += &tpl(include_str!("../../../stdlib/core/kernel_atomic.wgsl"), &[("FUNCTION", &function), ("RESOURCE", &resource), ("FIELD", &field)]); conversions.push(field);
        }
        if !conversions.is_empty() {
            converted.push(*binding);
            for body in [&mut encode, &mut decode] { let _ = writeln!(body, "for (var i = gid.x; i < {capacity}u; i += groups.x * 64u) {{"); }
            for field in conversions {
                let ptr = format!("&{resource}[i].{field}");
                let _ = writeln!(encode, "atomicStore({ptr}, loft_fixed_encode(bitcast<f32>(atomicLoad({ptr}))));");
                let _ = writeln!(decode, "atomicStore({ptr}, bitcast<i32>(loft_fixed_decode(atomicLoad({ptr}))));");
            }
            for body in [&mut encode, &mut decode] { body.push_str("}\n"); }
        }
    }
    if let FloatAtomics::Fixed(scale) = float_atomics && !converted.is_empty() { em.out += &tpl(include_str!("../../../stdlib/core/kernel_fixed.wgsl"), &[("SCALE", &scale.to_string()), ("ENCODE", &encode), ("DECODE", &decode)]); }
    let mut f = k.f.clone(); f.params.retain(|p| !matches!(p.ty, Some(TyExpr::Table(_))));
    em.out.push_str("var<private> loft_gid: vec3<u32>;\n"); em.func(&f, "loft_kernel"); em.sampled_textures();
    let [x, y, z] = workgroup;
    em.out += &tpl(include_str!("../../../stdlib/core/kernel.wgsl"), &[("X", &x.to_string()), ("Y", &y.to_string()), ("Z", &z.to_string()), ("ARGS", &arguments.join(", "))]);
    (em.out, converted)
}
