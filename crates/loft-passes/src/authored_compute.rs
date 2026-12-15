use crate::{AuthoredCompute, Prog, arg, emit, fail, renderer_bundle::{after_pass, assign_pass, repeat_pass}, shader::{naga_module, naga_module_from_ir, push_module, push_table}, source::Graph};
use loft_emit::{bake_tex::SAMPLE_TEXTURE_PREFIX, naga_ir};
use loft_eval::{eval::RowVal, stage0};
use loft_ir::{BindAccess, Code, Diag, DispatchExtent, ElemFormat, GpuFeatures, ModuleId, PassBinding, PassDecl as IrPassDecl, PassId, PassRun, QueueClass, Res, TableDecl, TableId, TableLifetime, Verdict, execution::DESCRIPTOR};
use loft_parse::ast::*;
use std::collections::{BTreeMap, HashSet};

fn schedule_name(expr: &Expr) -> Res<&str> {
    if let ExprKind::Name(name) = &expr.kind { Ok(name) } else { fail(Code::E003, expr.span, "expected a declared name", "supply the name without quotes") }
}

pub(crate) fn compute_repeat(p: &Prog<'_>, types: &mut Vec<Ty>, overrides: &[(String, f64)], value: &Expr) -> Res<u32> {
    let n = match stage0(p, types, value, overrides)? {
        RowVal::U(n) => f64::from(n), RowVal::I(n) => f64::from(n), RowVal::F(n) => f64::from(n),
        RowVal::V(_) | RowVal::B(_) | RowVal::X(_) => 0.0,
    };
    if n.fract() == 0.0 && (1.0..=1_000_000.0).contains(&n) { Ok(n as u32) }
    else { fail(Code::E602, value.span, "invalid compute repeat", "use an integer repeat count from 1 to 1_000_000") }
}

fn remap_pass(pass: &mut IrPassDecl, modules: u32, tables: &BTreeMap<TableId, TableId>) {
    match &mut pass.run {
        PassRun::Compute { module, dispatch, .. } => {
            module.0 += modules;
            match dispatch {
                DispatchExtent::Fixed(_) => {}
                DispatchExtent::FromRowCount { table, .. } | DispatchExtent::Indirect { buf: table, .. } => *table = tables[table],
            }
        }
        PassRun::PassLoop { body, cond_buf, .. } => {
            *cond_buf = cond_buf.map(|(id, offset)| (tables[&id], offset));
            for child in body.iter_mut() { remap_pass(child, modules, tables); }
        }
        PassRun::ComputeFusedTicks { .. } | PassRun::ComputeNonDetTicks { .. } | PassRun::RenderBundle { .. }
        | PassRun::GenerateMips { .. } => unreachable!("authored compute"),
    }
    for binding in &mut pass.bindings { binding.resource = tables[&binding.resource]; }
}

pub(crate) fn compute_extent(p: &Prog<'_>, types: &mut Vec<Ty>, overrides: &[(String, f64)], value: &Expr) -> Res<[u32; 3]> {
    let extent = match stage0(p, types, value, overrides)? {
        RowVal::U(x) if (1..=65535).contains(&x) => return Ok([x, 1, 1]),
        RowVal::I(x) if (1..=65535).contains(&x) => return Ok([x as u32, 1, 1]),
        RowVal::F(x) => [x, 1.0, 1.0], RowVal::V(v) if v.len() == 3 => [v[0], v[1], v[2]],
        RowVal::U(_) | RowVal::I(_) | RowVal::V(_) | RowVal::B(_) | RowVal::X(_) => [0.0; 3],
    };
    if extent.iter().all(|v| v.fract() == 0.0 && (1.0..=65535.0).contains(v)) { Ok(extent.map(|n| n as u32)) } else { fail(Code::E602, value.span, "invalid compute extent", "use one or three positive integer workgroup counts") }
}

impl AuthoredCompute {
    pub(super) fn append_to(&self, bundle: &mut loft_ir::Bundle, baked_tables: &BTreeMap<&str, TableId>, resolved: &mut BTreeMap<String, TableId>) -> impl Iterator<Item = (usize, &str, IrPassDecl)> + use<'_> {
        let layouts = bundle.struct_layouts.len() as u32;
        bundle.struct_layouts.extend(self.bundle.struct_layouts.iter().cloned());
        let aliases: BTreeMap<_, _> = baked_tables.iter().filter_map(|(n, id)| Some((*self.tables.get(*n)?, *id))).collect();
        let tables: BTreeMap<_, _> = self.bundle.tables.iter().filter(|t| t.id != DESCRIPTOR).cloned().map(|mut t| {
            let source = t.id;
            if let Some(&id) = aliases.get(&source) { return (source, id); }
            if let ElemFormat::Struct(index) = &mut t.format { *index += layouts; }
            (source, push_table(bundle, t))
        }).collect();
        for (name, orig) in &self.tables {
            if let Some(&id) = tables.get(orig) {
                resolved.insert(name.clone(), id);
            }
        }
        bundle.resources.resets.extend(self.bundle.resources.resets.iter().map(|t| tables[t]));
        let modules = bundle.modules.len() as u32;
        bundle.modules.extend(self.bundle.modules.iter().cloned().map(|mut m| { m.id.0 += modules; m }));
        self.positions.iter().copied().zip(self.labels.iter().map(String::as_str)).zip(self.bundle.passes.iter().cloned()).map(move |((pos, label), mut pass)| {
            remap_pass(&mut pass, modules, &tables);
            (pos, label, pass)
        })
    }

    pub(super) fn declare_table<'a>(&mut self, p: &Prog<'a>, types: &mut Vec<Ty>, overrides: &[(String, f64)], decl: &'a PassDecl) -> Res<(&'a str, &'a str)> {
        let name = decl.args.first().filter(|a| a.name.is_none()).ok_or_else(|| Diag::new(Code::E003, decl.verb.span, "table needs a name and capacity", "write table(Name, capacity: n)"))?;
        let (name, mut options) = (schedule_name(&name.value)?, HashSet::new());
        for opt in &decl.args[1..] {
            if !opt.name.as_ref().is_some_and(|n| matches!(n.name.as_str(), "capacity" | "row") && options.insert(n.name.as_str())) {
                return fail(Code::E003, opt.value.span, "invalid table option", "use capacity and optionally row once each");
            }
        }
        let row = decl.args.iter().find(|a| a.name.as_ref().is_some_and(|n| n.name == "row")).map_or(Ok(name), |a| schedule_name(&a.value))?;
        if !p.structs.contains_key(row) && !p.kinds.contains_key(row) { return fail(Code::E011, decl.verb.span, format!("unknown storage row {row}"), "declare a struct to define the row layout"); }
        if self.tables.contains_key(name) || p.bakes.contains_key(name) { return fail(Code::E011, decl.verb.span, format!("duplicate table {name}"), "give the table a unique name"); }
        let expr = arg(decl, "capacity")?;
        let capacity = match stage0(p, types, expr, overrides)? {
            RowVal::U(n) => n, RowVal::I(n) if n > 0 => n as u32,
            RowVal::I(_) | RowVal::F(_) | RowVal::V(_) | RowVal::B(_) | RowVal::X(_) => return fail(Code::E602, expr.span, "invalid table capacity", "use a positive integer row count"),
        };
        let layout = naga_ir::struct_layout(p, row, decl.verb.span)?;
        let stride_bytes = layout.stride_bytes;
        if capacity == 0 || stride_bytes.checked_mul(capacity).is_none() { return fail(Code::E602, expr.span, "table byte size is out of range", "use a smaller positive capacity"); }
        let format = ElemFormat::Struct(self.bundle.struct_layouts.len() as u32);
        self.bundle.struct_layouts.push(layout);
        let id = push_table(&mut self.bundle, TableDecl { id: TableId(0), stride_bytes, capacity, format, lifetime: TableLifetime::Static, initial: Box::new([]) });
        self.tables.insert(name.to_owned(), id);
        Ok((name, row))
    }

    pub(super) fn lower(&mut self, p: &Prog<'_>, types: &mut Vec<Ty>, src: &Graph, overrides: &[(String, f64)], (decl, resources, rows): (&PassDecl, &PassResources, &BTreeMap<&str, &str>), features: GpuFeatures) -> Res<()> {
        let err = |msg: String| Diag::new(Code::E520, decl.label.span, msg, "match the pass body, tables and declared resource effects");
        if self.truth.contains_key(&decl.label.name) { return Err(err(format!("duplicate compute pass {}", decl.label.name))); }
        let allowed = self.allowed_resources(p, resources, err)?;
        let (outer_repeat, stmts): (u32, &[Stmt]) = match resources.body.stmts.as_slice() {
            [Stmt::For { lo, hi, body, span, .. }] => {
                let mut eval_int = |e: &Expr| -> Res<i64> {
                    match stage0(p, types, e, overrides)? {
                        RowVal::U(n) => Ok(i64::from(n)),
                        RowVal::I(n) => Ok(i64::from(n)),
                        RowVal::F(n) if n.fract() == 0.0 => Ok(n as i64),
                        RowVal::F(_) | RowVal::V(_) | RowVal::B(_) | RowVal::X(_) => fail(Code::E602, e.span, "invalid compute repeat", "use an integer repeat count from 1 to 1_000_000"),
                    }
                };
                let (a, b) = (eval_int(lo)?, eval_int(hi)?);
                let count = b - a;
                if !(1..=1_000_000).contains(&count) {
                    return fail(Code::E602, *span, "invalid compute repeat", "use an integer repeat count from 1 to 1_000_000");
                }
                if body.stmts.is_empty() {
                    return Err(err("a compute loop needs at least one compute(...) or dispatch(...) call".into()));
                }
                (count as u32, body.stmts.as_slice())
            }
            many if !many.is_empty() => (1, many),
            _ => return Err(err("a compute pass needs one compute(...) or dispatch(...) call".into())),
        };
        let multi = stmts.len() > 1;
        let mut all_mapped: HashSet<TableId> = HashSet::new();
        let mut all_passes: Vec<IrPassDecl> = Vec::new();
        let mut combined_tier = Determinism::Det;
        for stmt in stmts {
            let Stmt::Expr(Expr { kind: ExprKind::Call { callee, args }, .. }) = stmt else {
                return Err(err("a compute pass needs compute(...) or dispatch(...) calls".into()));
            };
            let mut repeat = None;
            let mut call_args = Vec::new();
            for arg in args {
                if arg.name.as_ref().is_some_and(|name| name.name == "repeat") {
                    if repeat.is_some() { return Err(err("repeat is specified twice".into())); }
                    repeat = Some(compute_repeat(p, types, overrides, &arg.value)?);
                } else {
                    call_args.push(arg);
                }
            }
            let repeat = repeat.unwrap_or(1);
            let (entry, extent, wgsl, mut bindings, converted, tier) = match (callee.name.as_str(), call_args.as_slice()) {
                ("dispatch", [Arg { value: Expr { kind: ExprKind::String(file), .. }, .. }, Arg { value: Expr { kind: ExprKind::String(entry), .. }, .. }, extent]) => {
                    let (extent, file, entry) = (compute_extent(p, types, overrides, &extent.value)?, serde_json::from_str::<String>(file).map_err(|e| err(format!("invalid WGSL file literal: {e}")))?, serde_json::from_str::<String>(entry).map_err(|e| err(format!("invalid WGSL entry literal: {e}")))?);
                    let path = src.source_path(decl.label.span.file).with_file_name(file);
                    let (entry, wgsl, bindings) = link_raw_compute(&std::fs::read_to_string(&path).map_err(|e| err(format!("{}: {e}", path.display())))?, &entry, &allowed, &self.bundle.tables, !multi).map_err(err)?;
                    (entry, extent, wgsl, bindings, Vec::new(), Determinism::NonDet)
                }
                ("compute", args) => {
                    let (bad, mut named) = (|| err("write compute(entry: kernel_name, extent: n, parameter: value, ...)".into()), BTreeMap::new());
                    for arg in args { if named.insert(arg.name.as_ref().ok_or_else(bad)?.name.as_str(), &arg.value).is_some() { return Err(bad()); } }
                    let (entry, extent) = (schedule_name(named.remove("entry").ok_or_else(bad)?)?, compute_extent(p, types, overrides, named.remove("extent").ok_or_else(bad)?)?);
                    if let Some(kernel) = p.kernels.get(entry) {
                        let workgroup = named.remove("workgroup").map_or(Ok([1; 3]), |e| compute_extent(p, types, overrides, e))?;
                        if workgroup[0] > 256 || workgroup[1] > 256 || workgroup[2] > 64 || workgroup.into_iter().product::<u32>() > 256 { return Err(err("workgroup size exceeds the portable device limits".into())); }
                        let float_atomics = match (emit::kernel_uses_float(kernel, types), named.remove("fixed_scale")) {
                            (false, None) => emit::FloatAtomics::Native,
                            (false, Some(_)) => return Err(err("fixed_scale requires a float atomic destination".into())),
                            (true, None) => return Err(err("float atomic compute requires a portable fixed_scale".into())),
                            (true, Some(scale)) => {
                                let scale = match stage0(p, types, scale, overrides)? {
                                    RowVal::U(n) if n.is_power_of_two() && n <= (1 << 24) => n,
                                    RowVal::I(n) if n > 0 && (n as u32).is_power_of_two() && n <= (1 << 24) => n as u32,
                                    RowVal::U(_) | RowVal::I(_) | RowVal::F(_) | RowVal::V(_) | RowVal::B(_) | RowVal::X(_) => return Err(err("fixed_scale must be a positive integer power of two up to 2^24".into())),
                                };
                                if features.contains(GpuFeatures::FLOAT32_ATOMICS) { emit::FloatAtomics::Native } else { emit::FloatAtomics::Fixed(scale) }
                            }
                        };
                        let (mut arguments, mut bindings, mut table_args, mut slots, mut used_tables) = (vec![], vec![], vec![], [0; 4], HashSet::new());
                        for param in &kernel.f.params {
                            let name = param.name.name.as_str();
                            let (value, ty) = (named.remove(name).ok_or_else(|| err(format!("kernel {entry} is missing {name}")))?, param.ty.as_ref().expect("checked kernel parameter"));
                            if let TyExpr::Table(row) = ty {
                                let table = schedule_name(value)?;
                                if rows.get(table) != Some(&row.name.as_str()) { return Err(err(format!("{name} needs a table of {}", row.name))); }
                                let &(id, declared) = allowed.get(table).ok_or_else(|| err(format!("{table} is absent from reads and writes")))?;
                                if !used_tables.insert(table) { return Err(err(format!("{table} is bound to more than one kernel parameter"))); }
                                if kernel.tier.is_det() && let Some(producer) = self.producers.get(&id) {
                                    return Err(Diag::new(Code::E504, value.span, format!("Det kernel {entry} consumes NonDet table {table}"), "use a Det producer or tag the consumer nondet").note(*producer, "NonDet producer"));
                                }
                                let access = if kernel.writes.contains_key(name) { BindAccess::ReadWriteStorage } else { BindAccess::ReadStorage };
                                if access != declared { return Err(err(format!("declared access for {table} disagrees with kernel {entry}"))); }
                                let (group, slot) = (access.group(), &mut slots[access.group() as usize]);
                                let binding = PassBinding { group, slot: *slot, resource: id, access };
                                *slot += 1;
                                table_args.push((name, row.name.as_str(), binding, self.bundle.tables[id.0 as usize].capacity));
                                bindings.push(binding);
                            } else { arguments.push(loft_eval::kernel_argument(p, types, kernel, value, ty, overrides)?); }
                        }
                        if !named.is_empty() { return Err(bad()); }
                        let (wgsl, converted) = emit::kernel_module(p, types, kernel, &arguments, &table_args, workgroup, float_atomics);
                        let module = naga_module(entry, wgsl, src, features | GpuFeatures::SUBGROUPS)?;
                        for (_, global) in module.naga.global_variables.iter() {
                            let Some(name) = global.name.as_deref().and_then(|n| n.strip_prefix(SAMPLE_TEXTURE_PREFIX)) else { continue };
                            let &(resource, access) = allowed.get(name).filter(|(_, a)| *a == BindAccess::SampledTex).ok_or_else(|| err(format!("{name} is absent from reads")))?;
                            bindings.push(PassBinding { group: 3, slot: global.binding.as_ref().expect("generated texture binding").binding, resource, access });
                            used_tables.insert(name);
                        }
                        if !multi && used_tables.len() != allowed.len() { return Err(bad()); }
                        ("main".into(), extent, module.wgsl, bindings, converted, kernel.tier)
                    } else {
                        let f = p.fns.get(entry).copied().ok_or_else(|| err(format!("unknown kernel {entry}")))?;
                        if !matches!(f.shader_stage()?, Some(ShaderStage::Compute(_))) { return Err(err(format!("{entry} needs a compute attribute"))); }
                        let (workgroup, mut constants, mut tables) = (named.remove("workgroup").map(|e| compute_extent(p, types, overrides, e)).transpose()?, Vec::new(), BTreeMap::new());
                        for param in &f.params {
                            let name = param.name.name.as_str();
                            let value = named.remove(name).ok_or_else(|| err(format!("compute entry {entry} is missing {name}")))?;
                            let ty = loft_check::check::Ck::new(p, types).resolve(param.ty.as_ref().expect("checked compute parameter"), true)?;
                            if let Ty::Table(row) = &ty {
                                let table = schedule_name(value)?;
                                if rows.get(table) != Some(&row.as_str()) { return Err(err(format!("{name} needs a table of {row}"))); }
                                tables.insert(name, table);
                            } else { constants.push((name, compute_argument(p, types, overrides, value, &ty)?)); }
                        }
                        if !named.is_empty() { return Err(bad()); }
                        let mut lowered = naga_ir::lower_compute_module(p, types, f, workgroup, &constants)?;
                        lowered.module.entry_points[0].name = "main".into();
                        let (module, info) = naga_module_from_ir(entry, lowered, f.name.span, Some(src))?;
                        let bindings = reflect_compute(&module.naga, info.get_entry_point(0), &allowed, &self.bundle.tables, |space, name| if space == naga::AddressSpace::Handle { name.strip_prefix(SAMPLE_TEXTURE_PREFIX) } else { tables.get(name).copied() }, !multi).map_err(err)?;
                        for binding in &bindings {
                            if let Some(producer) = self.producers.get(&binding.resource) {
                                return Err(Diag::new(Code::E504, decl.label.span, format!("Det compute entry {entry} consumes a NonDet table"), "use a Det producer").note(*producer, "NonDet producer"));
                            }
                        }
                        ("main".into(), extent, module.wgsl, bindings, Vec::new(), Determinism::Det)
                    }
                }
                _ => return Err(err("write dispatch(\"module.wgsl\", \"entry\", extent) or compute(entry: kernel, extent: n, ...)".into())),
            };
            bindings.sort_by_key(|b| (b.group, b.slot));
            for b in &bindings {
                all_mapped.insert(b.resource);
            }
            if !tier.is_det() { combined_tier = Determinism::NonDet; }
            for b in bindings.iter().filter(|b| b.access == BindAccess::ReadWriteStorage) {
                self.determinism.insert(b.resource, tier);
                if !tier.is_det() { self.producers.entry(b.resource).or_insert(decl.label.span); }
            }
            let module = ModuleId(push_module(&mut self.bundle, wgsl.into_bytes().into_boxed_slice()) as u32);
            let conv = converted.iter().map(|b| self.bundle.tables[b.resource.0 as usize].capacity.div_ceil(64)).max().map(|g| [g.min(65535), 1, 1]);
            let mut passes = Vec::new();
            let mut append = |entry, extent, bindings: Vec<_>| passes.push(IrPassDecl {
                id: PassId(0), wave: 0, queue: QueueClass::Graphics, bindings: bindings.into_boxed_slice(),
                run: PassRun::Compute { module, entry, dispatch: DispatchExtent::Fixed(extent) },
            });
            if let Some(groups) = conv { append("loft_fixed_prepare".into(), groups, converted.clone()); }
            append(entry, extent, bindings);
            if let Some(groups) = conv { append("loft_fixed_finish".into(), groups, converted); }
            if repeat > 1 { passes = vec![repeat_pass(repeat, passes)]; }
            all_passes.extend(passes);
        }
        if all_mapped.len() != allowed.len() {
            return Err(err("pass declares resources unused by its selected shader entries".into()));
        }
        let passes = if outer_repeat > 1 { vec![repeat_pass(outer_repeat, all_passes)] } else { all_passes };
        let mut next = self.bundle.passes.last().map_or(0, after_pass);
        for mut pass in passes {
            let wave = self.bundle.passes.len().try_into().map_err(|_| err("too many compute passes".into()))?;
            assign_pass(&mut pass, &mut next, wave);
            self.bundle.passes.push(pass);
            self.labels.push(decl.label.name.clone());
        }
        self.tiers.insert(decl.label.name.clone(), combined_tier);
        self.truth.insert(decl.label.name.clone(), Verdict::Unknown { reason: "NoCpuTwin".into() });
        Ok(())
    }

    fn allowed_resources<'a>(&mut self, p: &Prog<'_>, resources: &'a PassResources, err: impl Fn(String) -> Diag) -> Res<BTreeMap<&'a str, (TableId, BindAccess)>> {
        let mut allowed = BTreeMap::new();
        for (access, names) in [(BindAccess::ReadStorage, &resources.reads), (BindAccess::ReadWriteStorage, &resources.writes)] {
            for name in names {
                if allowed.contains_key(name.name.as_str()) { return Err(err(format!("{} is listed more than once", name.name))); }
                if p.bakes.contains_key(name.name.as_str()) {
                    if access != BindAccess::ReadStorage { return Err(err(format!("{} is written by its texture bake", name.name))); }
                    let id = *self.tables.entry(name.name.clone()).or_insert_with(|| push_table(&mut self.bundle, TableDecl { id: TableId(0), format: ElemFormat::F32, lifetime: TableLifetime::External, stride_bytes: 4, capacity: 0, initial: Box::new([]) }));
                    allowed.insert(name.name.as_str(), (id, BindAccess::SampledTex));
                } else {
                    allowed.insert(name.name.as_str(), (*self.tables.get(&name.name).ok_or_else(|| err(format!("{} is not a declared custom table", name.name)))?, access));
                }
            }
        }
        Ok(allowed)
    }
}

fn compute_argument(p: &Prog<'_>, types: &mut Vec<Ty>, overrides: &[(String, f64)], value: &Expr, want: &Ty) -> Res<naga::Literal> {
    use naga::Literal as L;
    let (v, actual) = (stage0(p, types, value, overrides)?, &types[value.id as usize]);
    let invalid = || Diag::new(Code::E003, value.span, format!("expected a finite compute argument of type {want}, found {actual}"), "supply a stage-0 scalar of the declared type");
    if *actual == Ty::AbstractInt && let ExprKind::Num { value: n, .. } = value.kind {
        return match want {
            Ty::U32 if (0.0..=f64::from(u32::MAX)).contains(&n) => Ok(L::U32(n as u32)),
            Ty::I32 if (f64::from(i32::MIN)..=f64::from(i32::MAX)).contains(&n) => Ok(L::I32(n as i32)),
            Ty::F32 if (n as f32).is_finite() => Ok(L::F32(n as f32)),
            Ty::F32 | Ty::U32 | Ty::I32 | Ty::Void | Ty::Bool | Ty::AbstractInt | Ty::VecN(_) | Ty::Geo(..) | Ty::Xform(..) | Ty::Map(..) | Ty::Row(_) | Ty::Frame(_) | Ty::Table(_) | Ty::Verdict | Ty::Struct(_) | Ty::Array(..) | Ty::Id(_) | Ty::Bsdf => Err(invalid()),
        };
    }
    Ok(match (actual, want, v) {
        (Ty::Bool, Ty::Bool, RowVal::B(v)) => L::Bool(v), (Ty::U32, Ty::U32, RowVal::U(v)) => L::U32(v), (Ty::I32 | Ty::AbstractInt, Ty::I32, RowVal::I(v)) => L::I32(v),
        (Ty::F32, Ty::F32, RowVal::F(v)) if v.is_finite() => L::F32(v), (Ty::AbstractInt, Ty::F32, RowVal::I(v)) => L::F32(v as f32), (Ty::AbstractInt, Ty::U32, RowVal::I(v)) if v >= 0 => L::U32(v as u32),
        _ => return Err(invalid()),
    })
}

fn link_raw_compute(source: &str, entry: &str, allowed: &BTreeMap<&str, (TableId, BindAccess)>, tables: &[TableDecl], require_all: bool) -> Result<(String, String, Vec<PassBinding>), String> {
    use naga::{ShaderStage, valid};
    let mut ir = naga::front::wgsl::parse_str(source).map_err(|e| e.emit_to_string(source))?;
    let validate = |ir: &naga::Module| valid::Validator::new(valid::ValidationFlags::all(), valid::Capabilities::default() | valid::Capabilities::SUBGROUP).validate(ir).map_err(|e| e.emit_to_string(source));
    let entry_index = ir.entry_points.iter().position(|ep| ep.stage == ShaderStage::Compute && ep.name == entry).ok_or_else(|| format!("WGSL has no compute entry {entry}"))?;
    let bindings = reflect_compute(&ir, validate(&ir)?.get_entry_point(entry_index), allowed, tables, |_, name| Some(name), require_all)?;
    ir.entry_points.retain(|ep| ep.stage == ShaderStage::Compute && ep.name == entry);
    let (_, exported) = crate::shader::wgsl_entries(&ir).next().expect("selected compute entry");
    Ok((exported, naga_ir::to_wgsl(&ir, &validate(&ir)?).map_err(|e| e.to_string())?, bindings))
}

fn reflect_compute<'a>(ir: &'a naga::Module, usage: &naga::valid::FunctionInfo, allowed: &BTreeMap<&str, (TableId, BindAccess)>, tables: &[TableDecl], resource_name: impl Fn(naga::AddressSpace, &'a str) -> Option<&'a str>, require_all: bool) -> Result<Vec<PassBinding>, String> {
    use naga::{AddressSpace, StorageAccess, TypeInner};
    let (mut mapped, mut bindings) = (HashSet::new(), Vec::new());
    for (handle, global) in ir.global_variables.iter() {
        let Some(binding) = &global.binding else { continue };
        if usage[handle].is_empty() || binding.group == 0 { continue; }
        let name = global.name.as_deref().ok_or("shader global has no resource name")?;
        let key = resource_name(global.space, name).ok_or_else(|| format!("shader binding {name} is absent from reads and writes"))?;
        let &(resource, access) = allowed.get(key).ok_or_else(|| format!("shader binding {key} is absent from reads and writes"))?;
        let ty = &ir.types[global.ty].inner;
        let expected = if let (AddressSpace::Storage { access }, TypeInner::Array { stride, .. }) = (global.space, ty) && *stride == tables[resource.0 as usize].stride_bytes {
            if access == StorageAccess::LOAD { BindAccess::ReadStorage } else { BindAccess::ReadWriteStorage }
        } else if matches!((global.space, ty), (AddressSpace::Handle, TypeInner::Image { class: naga::ImageClass::Sampled { kind: naga::ScalarKind::Float, multi: false }, .. })) { BindAccess::SampledTex }
        else { return Err(format!("shader resource {key} does not match its declared table layout")); };
        if access != expected { return Err(format!("shader access for {key} disagrees with the pass")); }
        if !mapped.insert(resource) { return Err(format!("{key} is bound to more than one parameter")); }
        let group = access.group();
        if binding.group != u32::from(group) { return Err(format!("shader binding {} must use group {group} for {access:?}", binding.binding)); }
        bindings.push(PassBinding { group, slot: binding.binding, resource, access });
    }
    if require_all && mapped.len() != allowed.len() { return Err("pass declares resources unused by its selected shader entry".into()); }
    Ok(bindings)
}
