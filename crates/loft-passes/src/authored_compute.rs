use crate::{
    AuthoredCompute, Prog, arg, emit, fail, program::ViewSpec,
    renderer_bundle::{after_pass, assign_pass, repeat_pass},
    shader::{attach_dirty_tables, entry_workgroup_bytes, format_stride_mismatch, naga_capabilities, naga_module, naga_module_from_ir, naga_reads_frame_clock, parse_wgsl, pass_determinism, push_module, push_table, record_views},
    source::Graph,
};
use loft_emit::{bake_tex::SAMPLE_TEXTURE_PREFIX, naga_ir};
use loft_eval::{eval::RowVal, stage0};
use loft_ir::{BindAccess, Code, Diag, DispatchExtent, ElemFormat, GpuFeatures, ModuleId, PassBinding, PassDecl as IrPassDecl, PassId, PassRun, QueueClass, Res, TableDecl, TableId, TableLifetime, Verdict, execution::{DESCRIPTOR, DIRTY_FLAG_CAMERA, DIRTY_FLAG_CUT, DIRTY_FLAG_FIRST_FRAME, DIRTY_FLAG_VIEWPORT, Execution, ModuleCaps, PassDeterminism, PassTrigger, TriggerSpec, VariantChoice, VariantGroup}};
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

pub(crate) fn eval_u64_stage0(p: &Prog<'_>, types: &mut Vec<Ty>, overrides: &[(String, f64)], value: &Expr, what: &str) -> Res<u64> {
    match stage0(p, types, value, overrides)? {
        RowVal::U(n) => Ok(u64::from(n)), RowVal::I(n) if n >= 0 => Ok(n as u64),
        RowVal::F(n) if n.is_finite() && n >= 0.0 && n.fract() == 0.0 => Ok(n as u64),
        RowVal::I(_) | RowVal::F(_) | RowVal::V(_) | RowVal::B(_) | RowVal::X(_) => fail(Code::E602, value.span, format!("invalid {what}"), "use a nonnegative integer expression"),
    }
}

pub(crate) fn parse_indirect_extent(p: &Prog<'_>, types: &mut Vec<Ty>, overrides: &[(String, f64)], expr: &Expr, tables: &BTreeMap<String, TableId>, decls: &[TableDecl]) -> Res<Option<(String, TableId, u32)>> {
    let ExprKind::Call { callee, args } = &expr.kind else { return Ok(None); };
    if callee.name != "indirect" { return Ok(None); }
    let first = args.first().filter(|a| a.name.is_none()).ok_or_else(|| Diag::new(Code::E520, expr.span, "indirect(...) requires a table name", "write indirect(Table) or indirect(Table, offset: bytes)"))?;
    let table_name = schedule_name(&first.value)?.to_owned();
    let &tid = tables.get(&table_name).ok_or_else(|| Diag::new(Code::E011, first.value.span, format!("unknown indirect dispatch table `{table_name}`"), "declare the table before using indirect(...)"))?;
    let offset = match &args[1..] {
        [] => 0u32,
        [arg] if arg.name.as_ref().is_none_or(|n| n.name == "offset") => u32::try_from(eval_u64_stage0(p, types, overrides, &arg.value, "indirect offset")?).map_err(|_| Diag::new(Code::E602, arg.value.span, "indirect offset exceeds u32", "use a smaller byte offset"))?,
        _ => return fail(Code::E520, expr.span, "indirect(...) takes a table and optional offset", "write indirect(Table, offset: bytes)"),
    };
    if !offset.is_multiple_of(4) { return fail(Code::E602, expr.span, format!("indirect offset {offset} must be 4-byte aligned"), "use a multiple of 4 bytes"); }
    if let Some(decl) = decls.get(tid.0 as usize) {
        let total = u64::from(decl.capacity).saturating_mul(u64::from(decl.stride_bytes));
        if !decl.lifetime.is_external() && total > 0 && u64::from(offset).saturating_add(12) > total {
            return fail(Code::E602, expr.span, format!("indirect({table_name}, offset: {offset}) needs 12 bytes, exceeding table size {total}"), "increase table capacity or reduce offset");
        }
    }
    Ok(Some((table_name, tid, offset)))
}

pub(crate) fn eval_resource_views(p: &Prog<'_>, types: &mut Vec<Ty>, overrides: &[(String, f64)], resources: &PassResources, tables: &BTreeMap<String, TableId>, decls: &[TableDecl]) -> Res<Vec<ViewSpec>> {
    let mut out = Vec::new();
    for (write, list) in [(false, &resources.read_views), (true, &resources.write_views)] {
        for rv in list {
            let (offset, size) = (eval_u64_stage0(p, types, overrides, &rv.offset, "view offset")?, eval_u64_stage0(p, types, overrides, &rv.size, "view size")?);
            if size == 0 || !offset.is_multiple_of(4) || !size.is_multiple_of(4) {
                return fail(Code::E602, rv.span, format!("view({}, {offset}, {size}) requires 4-byte aligned offset and positive size", rv.table.name), "use a 4-byte aligned byte offset and positive size");
            }
            if let Some(&tid) = tables.get(&rv.table.name) && let Some(decl) = decls.get(tid.0 as usize) {
                let total = u64::from(decl.capacity).saturating_mul(u64::from(decl.stride_bytes));
                if !decl.lifetime.is_external() && total > 0 && offset.saturating_add(size) > total {
                    return fail(Code::E602, rv.span, format!("view({}, {offset}, {size}) exceeds table byte length {total}", rv.table.name), "ensure offset + size <= capacity * stride_bytes");
                }
            }
            out.push(ViewSpec { table: rv.table.name.clone(), write, offset, size });
        }
    }
    Ok(out)
}

pub(crate) fn lower_trigger(p: &Prog<'_>, types: &mut Vec<Ty>, overrides: &[(String, f64)], trig: &ScheduleTrigger, tables: &BTreeMap<String, TableId>) -> Res<(PassTrigger, Vec<String>)> {
    match trig {
        ScheduleTrigger::Load => Ok((PassTrigger::Load, Vec::new())),
        ScheduleTrigger::Every { period, phase, span } => {
            let period = u32::try_from(eval_u64_stage0(p, types, overrides, period, "on every period")?).ok().filter(|&n| n >= 1)
                .ok_or_else(|| Diag::new(Code::E602, *span, "on every(N) requires N >= 1", "use a positive integer period"))?;
            let phase = match phase {
                Some(e) => {
                    let ph = eval_u64_stage0(p, types, overrides, e, "on every phase")?;
                    u32::try_from(ph).ok().filter(|&n| n < period).ok_or_else(|| Diag::new(Code::E602, *span, format!("on every({period}, phase: {ph}) requires 0 <= phase < {period}"), "use a phase strictly less than period"))?
                }
                None => 0,
            };
            Ok((PassTrigger::Every { period, phase }, Vec::new()))
        }
        ScheduleTrigger::Dirty(names) => {
            let (mut params, mut table_ids, mut table_names, mut flags) = (Vec::new(), Vec::new(), Vec::new(), 0u8);
            for ident in names {
                match ident.name.as_str() {
                    "viewport" => flags |= DIRTY_FLAG_VIEWPORT, "camera" | "Casters" => flags |= DIRTY_FLAG_CAMERA,
                    "cut" => flags |= DIRTY_FLAG_CUT, "first_frame" => flags |= DIRTY_FLAG_FIRST_FRAME,
                    other => if let Some(w) = p.param_word(other) { params.push(w); }
                        else if let Some(&tid) = tables.get(other) { table_ids.push(tid); }
                        else if p.targets.contains_key(other) || p.bakes.contains_key(other) { table_names.push(other.to_owned()); }
                        else if p.kinds.contains_key(other) { flags |= DIRTY_FLAG_CAMERA; }
                        else { return fail(Code::E011, ident.span, format!("unknown dirty trigger dependency `{other}`"), "watch a declared param, table, target, viewport, camera or cut"); },
                }
            }
            Ok((PassTrigger::Dirty { params, tables: table_ids, flags }, table_names))
        }
    }
}

fn remap_pass(pass: &mut IrPassDecl, modules: &[ModuleId], tables: &BTreeMap<TableId, TableId>) {
    match &mut pass.run {
        PassRun::Compute { module, dispatch, .. } => {
            *module = modules[module.0 as usize];
            match dispatch {
                DispatchExtent::Fixed(_) => {}
                DispatchExtent::FromRowCount { table, .. } | DispatchExtent::Indirect { buf: table, .. } => *table = tables[table],
            }
        }
        PassRun::PassLoop { body, cond_buf, .. } => {
            *cond_buf = cond_buf.map(|(id, offset)| (tables[&id], offset));
            for child in body.iter_mut() { remap_pass(child, modules, tables); }
        }
        PassRun::ComputeFusedTicks { .. } | PassRun::ComputeNonDetTicks { .. } | PassRun::RenderBundle { .. } | PassRun::GenerateMips { .. } => unreachable!("authored compute"),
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

struct AllowedEntry { id: TableId, can_read: bool, can_write: bool, is_tex: bool }
impl AllowedEntry {
    fn accepts(&self, access: BindAccess) -> bool {
        match access {
            BindAccess::ReadStorage => !self.is_tex && self.can_read,
            BindAccess::ReadWriteStorage => !self.is_tex && self.can_write,
            BindAccess::SampledTex => self.is_tex && self.can_read,
            BindAccess::StorageTex | BindAccess::BindlessTexArray | BindAccess::Sampler | BindAccess::AccelerationStructure => false,
        }
    }
    fn expected_pairs(&self) -> Vec<(TableId, BindAccess)> {
        if self.is_tex { return vec![(self.id, BindAccess::SampledTex)]; }
        let mut v = Vec::new();
        if self.can_read { v.push((self.id, BindAccess::ReadStorage)); }
        if self.can_write { v.push((self.id, BindAccess::ReadWriteStorage)); }
        v
    }
}

pub(crate) struct AppendedCompute<'a> { pub(crate) passes: Vec<(usize, &'a str, IrPassDecl)>, pub(crate) module_map: Vec<ModuleId>, pub(crate) table_map: BTreeMap<TableId, TableId> }

impl AuthoredCompute {
    pub(super) fn append_to(&self, bundle: &mut loft_ir::Bundle, baked_tables: &BTreeMap<&str, TableId>, resolved: &mut BTreeMap<String, TableId>) -> AppendedCompute<'_> {
        let layouts = bundle.struct_layouts.len() as u32;
        bundle.struct_layouts.extend(self.bundle.struct_layouts.iter().cloned());
        let aliases: BTreeMap<_, _> = baked_tables.iter().filter_map(|(n, id)| Some((*self.tables.get(*n)?, *id))).collect();
        let table_map: BTreeMap<_, _> = self.bundle.tables.iter().filter(|t| t.id != DESCRIPTOR).cloned().map(|mut t| {
            let source = t.id;
            if let Some(&id) = aliases.get(&source) { return (source, id); }
            if let ElemFormat::Struct(index) = &mut t.format { *index += layouts; }
            (source, push_table(bundle, t))
        }).collect();
        for (name, orig) in &self.tables { if let Some(&id) = table_map.get(orig) { resolved.insert(name.clone(), id); } }
        bundle.resources.resets.extend(self.bundle.resources.resets.iter().map(|t| table_map[t]));
        let module_map: Vec<ModuleId> = self.bundle.modules.iter().map(|m| ModuleId(push_module(bundle, m.bytes.clone()) as u32)).collect();
        let passes = self.positions.iter().copied().zip(self.labels.iter().map(String::as_str)).zip(self.bundle.passes.iter().cloned())
            .map(|((pos, label), mut pass)| { remap_pass(&mut pass, &module_map, &table_map); (pos, label, pass) }).collect();
        AppendedCompute { passes, module_map, table_map }
    }

    pub(super) fn merge_execution_into(&self, exec: &mut Execution, view_overrides: &mut BTreeMap<(PassId, TableId, bool), (u64, u64)>, pass_id_map: &BTreeMap<PassId, PassId>, module_map: &[ModuleId], table_map: &BTreeMap<TableId, TableId>, named_tables: &BTreeMap<String, TableId>) {
        let map_pass = |id: PassId| pass_id_map.get(&id).copied().unwrap_or(id);
        for (&(old_p, old_t, wr), &rng) in &self.view_overrides { view_overrides.insert((map_pass(old_p), table_map.get(&old_t).copied().unwrap_or(old_t), wr), rng); }
        for caps in &self.execution.module_caps {
            let module = module_map.get(caps.module.0 as usize).copied().unwrap_or(caps.module);
            if !exec.module_caps.iter().any(|c| c.module == module) { exec.module_caps.push(ModuleCaps { module, ..*caps }); }
        }
        let base_group = exec.variant_groups.iter().map(|g| g.group_id + 1).max().unwrap_or(0);
        for (idx, g) in self.execution.variant_groups.iter().enumerate() {
            exec.variant_groups.push(VariantGroup {
                group_id: base_group + idx as u32,
                choices: g.choices.iter().map(|c| VariantChoice {
                    required_features: c.required_features, min_workgroup_storage: c.min_workgroup_storage,
                    min_storage_binding: c.min_storage_binding, passes: c.passes.iter().map(|&pid| map_pass(pid)).collect(),
                }).collect(),
            });
        }
        for det in &self.execution.determinism { exec.determinism.push(PassDeterminism { pass: map_pass(det.pass), ..*det }); }
        let trigger_base = exec.triggers.len();
        for spec in &self.execution.triggers {
            let trigger = match &spec.trigger {
                PassTrigger::Load => PassTrigger::Load,
                PassTrigger::Every { period, phase } => PassTrigger::Every { period: *period, phase: *phase },
                PassTrigger::Dirty { params, tables, flags } => PassTrigger::Dirty { params: params.clone(), tables: tables.iter().map(|t| table_map.get(t).copied().unwrap_or(*t)).collect(), flags: *flags },
            };
            exec.triggers.push(TriggerSpec { passes: spec.passes.iter().map(|&pid| map_pass(pid)).collect(), trigger });
        }
        attach_dirty_tables(&mut exec.triggers, trigger_base, &self.dirty_table_names, named_tables);
    }

    pub(super) fn declare_table<'a>(&mut self, p: &Prog<'a>, types: &mut Vec<Ty>, src: &Graph, overrides: &[(String, f64)], decl: &'a PassDecl) -> Res<(&'a str, &'a str)> {
        let name = decl.args.first().filter(|a| a.name.is_none()).ok_or_else(|| Diag::new(Code::E003, decl.verb.span, "table needs a name and capacity", "write table(Name, capacity: n)"))?;
        let (name, mut options) = (schedule_name(&name.value)?, HashSet::new());
        for opt in &decl.args[1..] {
            if !opt.name.as_ref().is_some_and(|n| matches!(n.name.as_str(), "capacity" | "row" | "lifetime" | "from") && options.insert(n.name.as_str())) {
                return fail(Code::E003, opt.value.span, "invalid table option", "use capacity, row, lifetime and/or from once each");
            }
        }
        let opt = |k: &str| -> Option<&'a Arg> { decl.args.iter().find(|a| a.name.as_ref().is_some_and(|n| n.name == k)) };
        let row = opt("row").map_or(Ok(name), |a| schedule_name(&a.value))?;
        if !p.structs.contains_key(row) && !p.kinds.contains_key(row) { return fail(Code::E011, decl.verb.span, format!("unknown storage row {row}"), "declare a struct to define the row layout"); }
        if self.tables.contains_key(name) || p.bakes.contains_key(name) { return fail(Code::E011, decl.verb.span, format!("duplicate table {name}"), "give the table a unique name"); }
        let lifetime = match opt("lifetime") {
            None => TableLifetime::Static,
            Some(o) => match schedule_name(&o.value)? {
                "static" => TableLifetime::Static, "transient" => TableLifetime::Transient, "ping_pong" => TableLifetime::PingPong, "external" => TableLifetime::External,
                other => return fail(Code::E602, o.value.span, format!("unknown table lifetime `{other}`"), "use static, transient, ping_pong or external"),
            },
        };
        let layout = naga_ir::struct_layout(p, row, decl.verb.span)?;
        let stride_bytes = layout.stride_bytes;
        let initial: Box<[u8]> = match opt("from") {
            None => Box::new([]),
            Some(o) => {
                if lifetime.is_external() { return fail(Code::E602, o.value.span, "external table cannot specify `from:` initial bytes", "use static or ping_pong lifetime with `from:`"); }
                let ExprKind::String(raw) = &o.value.kind else { return fail(Code::E003, o.value.span, "`from:` expects a quoted file path", "write from: \"weights.bin\""); };
                let rel: String = serde_json::from_str(raw).map_err(|e| Diag::new(Code::E003, o.value.span, format!("invalid path literal: {e}"), "write a valid quoted path"))?;
                let path = src.source_path(o.value.span.file).with_file_name(&rel);
                let bytes = std::fs::read(&path).map_err(|e| Diag::new(Code::E011, o.value.span, format!("{}: {e}", path.display()), "supply a readable binary file next to the scene"))?;
                if !bytes.len().is_multiple_of(stride_bytes as usize) { return fail(Code::E602, o.value.span, format!("initial file `{rel}` has {} bytes, which is not a multiple of row stride {stride_bytes}", bytes.len()), "match the binary file length to an exact multiple of the row struct stride"); }
                bytes.into_boxed_slice()
            }
        };
        let capacity = match opt("capacity") {
            Some(o) => match stage0(p, types, &o.value, overrides)? {
                RowVal::U(n) => n, RowVal::I(n) if n > 0 => n as u32,
                RowVal::I(_) | RowVal::F(_) | RowVal::V(_) | RowVal::B(_) | RowVal::X(_) => return fail(Code::E602, o.value.span, "invalid table capacity", "use a positive integer row count"),
            },
            None if !initial.is_empty() => u32::try_from(initial.len() / stride_bytes as usize).map_err(|_| Diag::new(Code::E602, decl.verb.span, "initial file row count exceeds u32", "use a smaller binary file"))?,
            None => { let expr = arg(decl, "capacity")?; return fail(Code::E602, expr.span, "invalid table capacity", "use a positive integer row count"); }
        };
        if capacity == 0 || stride_bytes.checked_mul(capacity).is_none() { return fail(Code::E602, decl.verb.span, "table byte size is out of range", "use a smaller positive capacity"); }
        if (initial.len() as u64) > u64::from(stride_bytes) * u64::from(capacity) {
            return fail(Code::E602, decl.verb.span, format!("initial bytes ({}) exceed table capacity {} ({} bytes)", initial.len(), capacity, u64::from(stride_bytes) * u64::from(capacity)), "increase table capacity to hold the initial data");
        }
        let format = ElemFormat::Struct(self.bundle.struct_layouts.len() as u32);
        self.bundle.struct_layouts.push(layout);
        let id = push_table(&mut self.bundle, TableDecl { id: TableId(0), stride_bytes, capacity, format, lifetime, initial });
        self.tables.insert(name.to_owned(), id);
        Ok((name, row))
    }

    #[allow(clippy::too_many_arguments)]
    fn emit_passes(&mut self, passes: Vec<IrPassDecl>, next: &mut u32, wave: u16, label: &str, views: &[ViewSpec], record_det: bool, det: bool, tol: Option<ToleranceSpec>) -> Vec<PassId> {
        let mut ids = Vec::with_capacity(passes.len());
        for mut pass in passes {
            assign_pass(&mut pass, next, wave, None);
            let pid = pass.id;
            record_views(&pass, views, |name| self.tables.get(name).copied(), &mut self.view_overrides);
            if record_det { self.execution.determinism.push(pass_determinism(pid, det, tol)); }
            self.bundle.passes.push(pass);
            self.labels.push(label.to_owned());
            ids.push(pid);
        }
        ids
    }

    pub(super) fn lower(&mut self, p: &Prog<'_>, types: &mut Vec<Ty>, src: &Graph, overrides: &[(String, f64)], (decl, resources, rows): (&PassDecl, &PassResources, &BTreeMap<&str, &str>), features: GpuFeatures) -> Res<()> {
        let err = |msg: String| Diag::new(Code::E520, decl.label.span, msg, "match the pass body, tables and declared resource effects");
        if self.truth.contains_key(&decl.label.name) { return Err(err(format!("duplicate compute pass {}", decl.label.name))); }
        let allowed = self.allowed_resources(p, resources, err)?;
        let mut alias_map: BTreeMap<&str, &str> = BTreeMap::new();
        for (list, aliases) in [(&resources.reads, &resources.read_aliases), (&resources.writes, &resources.write_aliases)] {
            for a in aliases {
                let res = list.get(a.index).ok_or_else(|| err(format!("resource alias `{}` index out of range", a.global.name)))?;
                if alias_map.insert(a.global.name.as_str(), res.name.as_str()).is_some_and(|old| old != res.name.as_str()) {
                    return Err(err(format!("two resources use WGSL name `{}`", a.global.name)));
                }
            }
        }
        let views = eval_resource_views(p, types, overrides, resources, &self.tables, &self.bundle.tables)?;
        let trigger_info = decl.effective_trigger().map(|t| lower_trigger(p, types, overrides, &t, &self.tables)).transpose()?;
        let cached = matches!(&trigger_info, Some((PassTrigger::Load | PassTrigger::Dirty { .. }, _)));
        let (pass_det, pass_tol) = (decl.is_det(), decl.tolerance());
        let (mut next, wave) = (self.bundle.passes.last().map_or(0, after_pass), self.bundle.passes.len().try_into().map_err(|_| err("too many compute passes".into()))?);
        let (emitted_ids, combined_tier) = if !resources.tiers.is_empty() {
            let (mut choices, mut combined) = (Vec::with_capacity(resources.tiers.len()), Determinism::Det);
            for tier in &resources.tiers {
                let tier_det_cap = !tier.requires.gpu_features().requires_nondet();
                let (tp, td) = self.lower_stmts(p, types, src, overrides, decl, &tier.body.stmts, rows, &allowed, &alias_map, features, Some(&tier.requires), tier_det_cap && cached)?;
                let this_det = tier_det_cap && td.is_det();
                if !this_det { combined = Determinism::NonDet; }
                choices.push((tier.requires.clone(), tp, this_det));
            }
            let (group_id, mut ir_choices, mut all_ids) = (self.execution.variant_groups.len() as u32, Vec::with_capacity(choices.len()), Vec::new());
            for (req, tp, this_det) in choices {
                let choice_ids = self.emit_passes(tp, &mut next, wave, &decl.label.name, &views, true, this_det, pass_tol);
                all_ids.extend_from_slice(&choice_ids);
                ir_choices.push(VariantChoice { required_features: req.gpu_features(), min_workgroup_storage: req.shmem_bytes, min_storage_binding: req.storage_binding_bytes, passes: choice_ids });
            }
            self.execution.variant_groups.push(VariantGroup { group_id, choices: ir_choices });
            (all_ids, combined)
        } else {
            let (bp, td) = self.lower_stmts(p, types, src, overrides, decl, &resources.body.stmts, rows, &allowed, &alias_map, features, None, pass_det && cached)?;
            let combined = if !pass_det { Determinism::NonDet } else { td };
            let ids = self.emit_passes(bp, &mut next, wave, &decl.label.name, &views, decl.determinism.is_some() || !combined.is_det(), pass_det && combined.is_det(), pass_tol);
            (ids, combined)
        };
        if let Some((trigger, dirty_names)) = trigger_info {
            let idx = self.execution.triggers.len();
            self.execution.triggers.push(TriggerSpec { passes: emitted_ids, trigger });
            self.dirty_table_names.extend(dirty_names.into_iter().map(|n| (idx, n)));
        }
        self.tiers.insert(decl.label.name.clone(), combined_tier);
        self.truth.insert(decl.label.name.clone(), Verdict::Unknown { reason: "NoCpuTwin".into() });
        Ok(())
    }

    #[allow(clippy::too_many_arguments)]
    pub(super) fn lower_repeat(&mut self, p: &Prog<'_>, types: &mut Vec<Ty>, src: &Graph, overrides: &[(String, f64)], decl: &PassDecl, rep: &RepeatDecl, rows: &BTreeMap<&str, &str>, features: GpuFeatures) -> Res<()> {
        let err = |msg: String| Diag::new(Code::E520, rep.span, msg, "check repeat count, condition buffer, and body passes");
        let max_iters = compute_repeat(p, types, overrides, &rep.count)?;
        let cond_buf = rep.cond.as_ref().map(|cond| -> Res<_> {
            let &tid = self.tables.get(&cond.table.name).ok_or_else(|| Diag::new(Code::E011, cond.table.span, format!("unknown repeat condition table `{}`", cond.table.name), "declare the condition table before the repeat loop"))?;
            let off = u32::try_from(eval_u64_stage0(p, types, overrides, &cond.offset, "repeat condition offset")?).map_err(|_| Diag::new(Code::E602, cond.offset.span, "repeat condition offset exceeds u32", "use a smaller byte offset"))?;
            Ok((tid, off))
        }).transpose()?;
        let trigger_info = decl.effective_trigger().map(|t| lower_trigger(p, types, overrides, &t, &self.tables)).transpose()?;
        let (first_child_id, start_len, start_groups, start_dets, start_triggers) = (self.bundle.passes.last().map_or(0, after_pass), self.bundle.passes.len(), self.execution.variant_groups.len(), self.execution.determinism.len(), self.execution.triggers.len());
        for child in &rep.passes {
            let resources = child.resources.as_ref().ok_or_else(|| err(format!("repeat body pass `{}` must be a compute pass with reads/writes", child.label.name)))?;
            self.lower(p, types, src, overrides, (child, resources, rows), features)?;
        }
        let body: Vec<IrPassDecl> = self.bundle.passes.drain(start_len..).collect();
        self.labels.truncate(start_len);
        if body.is_empty() { return Err(err("repeat body must contain at least one pass".into())); }
        let mut loop_pass = IrPassDecl { id: PassId(u32::MAX), wave: 0, queue: QueueClass::Graphics, bindings: Box::new([]), run: PassRun::PassLoop { max_iters, cond_buf, body: body.into() } };
        let (mut next, wave, mut id_map) = (first_child_id, self.bundle.passes.len().try_into().map_err(|_| err("too many compute passes".into()))?, BTreeMap::new());
        assign_pass(&mut loop_pass, &mut next, wave, Some(&mut id_map));
        let (loop_id, remap) = (loop_pass.id, |pid: PassId| id_map.get(&pid).copied().unwrap_or(pid));
        for g in &mut self.execution.variant_groups[start_groups..] { for c in &mut g.choices { for pid in &mut c.passes { *pid = remap(*pid); } } }
        for d in &mut self.execution.determinism[start_dets..] { d.pass = remap(d.pass); }
        for s in &mut self.execution.triggers[start_triggers..] { for pid in &mut s.passes { *pid = remap(*pid); } }
        let remapped: Vec<_> = self.view_overrides.iter().filter(|((pid, _, _), _)| pid.0 >= first_child_id)
            .filter_map(|(&(pid, tid, acc), &rng)| id_map.get(&pid).map(|&np| ((pid, tid, acc), (np, tid, acc), rng))).collect();
        for (old_k, _, _) in &remapped { self.view_overrides.remove(old_k); }
        for (_, new_k, rng) in remapped { self.view_overrides.insert(new_k, rng); }
        if let Some((trigger, dirty_names)) = trigger_info {
            let idx = self.execution.triggers.len();
            self.execution.triggers.push(TriggerSpec { passes: vec![loop_id], trigger });
            self.dirty_table_names.extend(dirty_names.into_iter().map(|n| (idx, n)));
        }
        self.bundle.passes.push(loop_pass);
        self.labels.push(decl.label.name.clone());
        Ok(())
    }

    #[allow(clippy::too_many_arguments)]
    fn lower_stmts(&mut self, p: &Prog<'_>, types: &mut Vec<Ty>, src: &Graph, overrides: &[(String, f64)], decl: &PassDecl, body_stmts: &[Stmt], rows: &BTreeMap<&str, &str>, allowed: &BTreeMap<&str, AllowedEntry>, alias_map: &BTreeMap<&str, &str>, host_features: GpuFeatures, tier_caps: Option<&TierRequirements>, forbid_clock: bool) -> Res<(Vec<IrPassDecl>, Determinism)> {
        let err = |msg: String| Diag::new(Code::E520, decl.label.span, msg, "match the pass body, tables and declared resource effects");
        let clock_err = |what: &str| fail(Code::E504, decl.label.span, format!("Det pass `{}` with `on load`/`on dirty` reads `time`/`frame_idx`{what}", decl.label.name), "remove `time`/`frame_idx` read, mark the pass `nondet`, or run it every frame");
        let (outer_repeat, stmts): (u32, &[Stmt]) = match body_stmts {
            [Stmt::For { lo, hi, body, span, .. }] => {
                let mut eval_int = |e: &Expr| match stage0(p, types, e, overrides)? {
                    RowVal::U(n) => Ok(i64::from(n)), RowVal::I(n) => Ok(i64::from(n)), RowVal::F(n) if n.fract() == 0.0 => Ok(n as i64),
                    RowVal::F(_) | RowVal::V(_) | RowVal::B(_) | RowVal::X(_) => fail(Code::E602, e.span, "invalid compute repeat", "use an integer repeat count from 1 to 1_000_000"),
                };
                let count = eval_int(hi)? - eval_int(lo)?;
                if !(1..=1_000_000).contains(&count) { return fail(Code::E602, *span, "invalid compute repeat", "use an integer repeat count from 1 to 1_000_000"); }
                if body.stmts.is_empty() { return Err(err("a compute loop needs at least one compute(...) or dispatch(...) call".into())); }
                (count as u32, body.stmts.as_slice())
            }
            many if !many.is_empty() => (1, many),
            _ => return Err(err("a compute pass needs one compute(...) or dispatch(...) call".into())),
        };
        let (multi, expected_pairs) = (stmts.len() > 1, allowed.values().flat_map(AllowedEntry::expected_pairs).collect::<HashSet<_>>());
        let (mut all_mapped, mut all_passes, mut combined_tier) = (HashSet::new(), Vec::new(), Determinism::Det);
        for stmt in stmts {
            let Stmt::Expr(Expr { kind: ExprKind::Call { callee, args }, .. }) = stmt else { return Err(err("a compute pass needs compute(...) or dispatch(...) calls".into())); };
            let (mut repeat, mut call_args) = (None, Vec::new());
            for arg in args {
                if arg.name.as_ref().is_some_and(|n| n.name == "repeat") {
                    if repeat.replace(compute_repeat(p, types, overrides, &arg.value)?).is_some() { return Err(err("repeat is specified twice".into())); }
                } else { call_args.push(arg); }
            }
            let repeat = repeat.unwrap_or(1);
            let mut parse_dispatch = |extent_expr: &Expr, mapped: &mut HashSet<(TableId, BindAccess)>| -> Res<(DispatchExtent, bool)> {
                Ok(match parse_indirect_extent(p, types, overrides, extent_expr, &self.tables, &self.bundle.tables)? {
                    Some((_, tid, offset_bytes)) => { mapped.insert((tid, BindAccess::ReadStorage)); (DispatchExtent::Indirect { buf: tid, offset_bytes }, true) }
                    None => (DispatchExtent::Fixed(compute_extent(p, types, overrides, extent_expr)?), false),
                })
            };
            let (entry, dispatch, wgsl, ir, mut bindings, converted, tier, shmem, eff_feat) = match (callee.name.as_str(), call_args.as_slice()) {
                ("dispatch", [Arg { name: None, value: Expr { kind: ExprKind::Name(qualified), span: qspan, .. } }, extent, extra @ ..])
                    if qualified.contains("::") =>
                {
                    let (alias_key, entry_name) = qualified.split_once("::").expect("checked ::");
                    let wgsl_use = p.wgsl_uses.get(alias_key).copied()
                        .ok_or_else(|| Diag::new(Code::E011, *qspan, format!("unknown WGSL module alias `{alias_key}`"), "import the WGSL file with `use wgsl \"file.wgsl\" as alias`"))?;
                    let (dispatch, indirect) = parse_dispatch(&extent.value, &mut all_mapped)?;
                    let mut ov_map = BTreeMap::new();
                    for (k, v) in &wgsl_use.overrides {
                        ov_map.insert(k.name.clone(), crate::naga_link::eval_override_f64(p, types, overrides, v)?);
                    }
                    for arg in extra {
                        let Some(k) = &arg.name else { return Err(err("unexpected positional argument in `use wgsl` dispatch".into())); };
                        ov_map.insert(k.name.clone(), crate::naga_link::eval_override_f64(p, types, overrides, &arg.value)?);
                    }
                    let mut substitutions = BTreeMap::new();
                    for (sub_alias, sub_path, sub_span) in &wgsl_use.with {
                        substitutions.insert(sub_alias.name.clone(), src.source_path(sub_span.file).with_file_name(sub_path));
                    }
                    let tier_feat = tier_caps.map_or(host_features, TierRequirements::gpu_features);
                    let link_opts = crate::naga_link::LinkOptions {
                        substitutions, overrides: ov_map, retain_entries: vec![entry_name.to_owned()],
                        features: tier_feat, compact: true, rebind_loft_groups: false,
                    };
                    let entry_path = src.source_path(wgsl_use.path_span.file).with_file_name(&wgsl_use.path);
                    let linked = crate::naga_link::link_wgsl_from_graph(&entry_path, src, &link_opts)?;
                    if !linked.module.entry_points.iter().any(|ep| ep.stage == naga::ShaderStage::Compute && ep.name == entry_name) {
                        return Err(err(format!("WGSL entry `{entry_name}` is not a @compute entry point")));
                    }
                    let ep_profile = linked.reflected.entry_points.first().map(|e| e.profile);
                    let tier_det_cap = tier_caps.is_none_or(|req| !req.gpu_features().requires_nondet());
                    if decl.is_det() && tier_det_cap && ep_profile.is_some_and(|pr| !pr.det) {
                        return Err(Diag::new(Code::E504, decl.label.span, format!("Det dispatch `{}` invokes non-deterministic WGSL entry `{entry_name}`", decl.label.name), "mark the pass `nondet` or avoid f16 / float32_atomics / ray_query / subgroups"));
                    }
                    let shmem = entry_workgroup_bytes(&linked.module, &linked.info, 0);
                    let bindings = reflect_compute(&linked.module, linked.info.get_entry_point(0), allowed, &self.bundle.tables,
                        |_, name| Some(alias_map.get(name).copied().unwrap_or(name).to_owned()), !multi && !indirect).map_err(err)?;
                    let consumes_nondet = bindings.iter()
                        .filter(|b| matches!(b.access, BindAccess::ReadStorage | BindAccess::SampledTex))
                        .find_map(|b| self.producers.get(&b.resource).copied())
                        .or_else(|| dispatch.indirect_source().and_then(|(buf, _)| self.producers.get(&buf).copied()));
                    if tier_det_cap && decl.is_det() && let Some(prod) = consumes_nondet {
                        return Err(Diag::new(Code::E504, decl.label.span, format!("Det dispatch `{}` consumes a NonDet table", decl.label.name), "use a Det producer or tag the consumer nondet").note(prod, "NonDet producer"));
                    }
                    let (_, exported) = crate::shader::wgsl_entries(&linked.module).next().expect("selected compute entry");
                    let tier = if tier_det_cap && ep_profile.is_none_or(|pr| pr.det) && consumes_nondet.is_none() { Determinism::Det } else { Determinism::NonDet };
                    (exported, dispatch, linked.wgsl, linked.module, bindings, Vec::new(), tier, shmem, tier_feat)
                }
                ("dispatch", [Arg { value: Expr { kind: ExprKind::String(file), .. }, .. }, Arg { value: Expr { kind: ExprKind::String(entry), .. }, .. }, extent]) => {
                    let (dispatch, indirect) = parse_dispatch(&extent.value, &mut all_mapped)?;
                    let (file, entry) = (serde_json::from_str::<String>(file).map_err(|e| err(format!("invalid WGSL file literal: {e}")))?, serde_json::from_str::<String>(entry).map_err(|e| err(format!("invalid WGSL entry literal: {e}")))?);
                    let path = src.source_path(decl.label.span.file).with_file_name(file);
                    let source = src.read_asset(&path).map_err(|e| err(format!("{}: {e}", path.display())))?;
                    let tier_feat = tier_caps.map_or(host_features, TierRequirements::gpu_features);
                    let (entry, wgsl, ir, bindings, shmem) = link_raw_compute(&source, &entry, allowed, alias_map, &self.bundle.tables, !multi && !indirect, tier_caps.map(TierRequirements::gpu_features), host_features).map_err(err)?;
                    let tier_det_cap = tier_caps.is_some_and(|req| !req.gpu_features().requires_nondet());
                    let consumes_nondet = bindings.iter()
                        .filter(|b| matches!(b.access, BindAccess::ReadStorage | BindAccess::SampledTex))
                        .find_map(|b| self.producers.get(&b.resource).copied())
                        .or_else(|| dispatch.indirect_source().and_then(|(buf, _)| self.producers.get(&buf).copied()));
                    if tier_det_cap && decl.is_det() && let Some(prod) = consumes_nondet {
                        return Err(Diag::new(Code::E504, decl.label.span, format!("Det dispatch `{}` consumes a NonDet table", decl.label.name), "use a Det producer or tag the consumer nondet").note(prod, "NonDet producer"));
                    }
                    let tier = if tier_det_cap && consumes_nondet.is_none() { Determinism::Det } else { Determinism::NonDet };
                    (entry, dispatch, wgsl, ir, bindings, Vec::new(), tier, shmem, tier_feat)
                }
                ("compute", args) => {
                    let (bad, mut named) = (|| err("write compute(entry: kernel_name, extent: n, parameter: value, ...)".into()), BTreeMap::new());
                    for arg in args { if named.insert(arg.name.as_ref().ok_or_else(bad)?.name.as_str(), &arg.value).is_some() { return Err(bad()); } }
                    let entry = schedule_name(named.remove("entry").ok_or_else(bad)?)?;
                    let (dispatch, indirect) = parse_dispatch(named.remove("extent").ok_or_else(bad)?, &mut all_mapped)?;
                    if let Some(kernel) = p.kernels.get(entry) {
                        if forbid_clock && kernel_reads_frame_clock(p, &kernel.f) { return clock_err(&format!(" via kernel `{entry}`")); }
                        let tier_feat = tier_caps.map_or_else(|| if kernel.allow.contains(&KernelCapability::Subgroups) { host_features | GpuFeatures::SUBGROUPS } else { host_features }, TierRequirements::gpu_features);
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
                                if tier_feat.contains(GpuFeatures::FLOAT32_ATOMICS) { emit::FloatAtomics::Native } else { emit::FloatAtomics::Fixed(scale) }
                            }
                        };
                        let (mut arguments, mut bindings, mut table_args, mut slots, mut used_pairs) = (vec![], vec![], vec![], [0; 4], HashSet::new());
                        for param in &kernel.f.params {
                            let (name, value, ty) = (param.name.name.as_str(), named.remove(param.name.name.as_str()).ok_or_else(|| err(format!("kernel {entry} is missing {}", param.name.name)))?, param.ty.as_ref().expect("checked kernel parameter"));
                            if let TyExpr::Table(row) = ty {
                                let table = schedule_name(value)?;
                                if rows.get(table) != Some(&row.name.as_str()) { return Err(err(format!("{name} needs a table of {}", row.name))); }
                                let ea = allowed.get(table).ok_or_else(|| err(format!("{table} is absent from reads and writes")))?;
                                let access = if kernel.writes.contains_key(name) { BindAccess::ReadWriteStorage } else { BindAccess::ReadStorage };
                                if !ea.accepts(access) { return Err(err(format!("declared access for {table} disagrees with kernel {entry}"))); }
                                if !used_pairs.insert((ea.id, access)) { return Err(err(format!("{table} is bound to more than one kernel parameter with the same access"))); }
                                if kernel.tier.is_det() && let Some(prod) = self.producers.get(&ea.id) { return Err(Diag::new(Code::E504, value.span, format!("Det kernel {entry} consumes NonDet table {table}"), "use a Det producer or tag the consumer nondet").note(*prod, "NonDet producer")); }
                                let (group, slot) = (access.group(), &mut slots[access.group() as usize]);
                                let binding = PassBinding { group, slot: *slot, resource: ea.id, access };
                                *slot += 1;
                                table_args.push((name, row.name.as_str(), binding, self.bundle.tables[ea.id.0 as usize].capacity));
                                bindings.push(binding);
                            } else { arguments.push(loft_eval::kernel_argument(p, types, kernel, value, ty, overrides)?); }
                        }
                        if !named.is_empty() { return Err(bad()); }
                        let (wgsl, converted) = emit::kernel_module(p, types, kernel, &arguments, &table_args, workgroup, float_atomics);
                        let module = naga_module(entry, wgsl, src, tier_feat)?;
                        let shmem = naga::valid::Validator::new(naga::valid::ValidationFlags::all(), naga_capabilities(tier_feat)).validate(&module.naga).ok()
                            .and_then(|info| module.naga.entry_points.iter().position(|e| e.name == "main").map(|i| entry_workgroup_bytes(&module.naga, &info, i))).unwrap_or(0);
                        for (_, g) in module.naga.global_variables.iter() {
                            let Some(name) = g.name.as_deref().and_then(|n| n.strip_prefix(SAMPLE_TEXTURE_PREFIX)) else { continue };
                            let ea = allowed.get(name).filter(|e| e.accepts(BindAccess::SampledTex)).ok_or_else(|| err(format!("{name} is absent from reads")))?;
                            bindings.push(PassBinding { group: 3, slot: g.binding.as_ref().expect("generated texture binding").binding, resource: ea.id, access: BindAccess::SampledTex });
                            used_pairs.insert((ea.id, BindAccess::SampledTex));
                        }
                        if !multi && !indirect && used_pairs.len() != expected_pairs.len() { return Err(bad()); }
                        ("main".into(), dispatch, module.wgsl, module.naga, bindings, converted, kernel.tier, shmem, tier_feat)
                    } else {
                        let f = p.fns.get(entry).copied().ok_or_else(|| err(format!("unknown kernel {entry}")))?;
                        if !matches!(f.shader_stage()?, Some(ShaderStage::Compute(_))) { return Err(err(format!("{entry} needs a compute attribute"))); }
                        if forbid_clock && kernel_reads_frame_clock(p, f) { return clock_err(&format!(" via compute entry `{entry}`")); }
                        let (workgroup, mut constants, mut tables) = (named.remove("workgroup").map(|e| compute_extent(p, types, overrides, e)).transpose()?, Vec::new(), BTreeMap::new());
                        for param in &f.params {
                            let (name, value) = (param.name.name.as_str(), named.remove(param.name.name.as_str()).ok_or_else(|| err(format!("compute entry {entry} is missing {}", param.name.name)))?);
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
                        let shmem = entry_workgroup_bytes(&module.naga, &info, 0);
                        let bindings = reflect_compute(&module.naga, info.get_entry_point(0), allowed, &self.bundle.tables, |sp, n| (if sp == naga::AddressSpace::Handle { n.strip_prefix(SAMPLE_TEXTURE_PREFIX) } else { tables.get(n).copied() }).map(str::to_owned), !multi && !indirect).map_err(err)?;
                        for b in &bindings { if let Some(prod) = self.producers.get(&b.resource) { return Err(Diag::new(Code::E504, decl.label.span, format!("Det compute entry {entry} consumes a NonDet table"), "use a Det producer").note(*prod, "NonDet producer")); } }
                        ("main".into(), dispatch, module.wgsl, module.naga, bindings, Vec::new(), Determinism::Det, shmem, tier_caps.map_or(GpuFeatures::empty(), TierRequirements::gpu_features))
                    }
                }
                _ => return Err(err("write dispatch(\"module.wgsl\", \"entry\", extent) or compute(entry: kernel, extent: n, ...)".into())),
            };
            if forbid_clock && tier.is_det() && naga_reads_frame_clock(&ir, &[]) { return clock_err(""); }
            bindings.sort_by_key(|b| (b.group, b.slot));
            for b in &bindings { all_mapped.insert((b.resource, b.access)); }
            if !tier.is_det() { combined_tier = Determinism::NonDet; }
            for b in bindings.iter().filter(|b| b.access == BindAccess::ReadWriteStorage) {
                self.determinism.insert(b.resource, tier);
                if !tier.is_det() { self.producers.entry(b.resource).or_insert(decl.label.span); }
            }
            let module = ModuleId(push_module(&mut self.bundle, wgsl.into_bytes().into_boxed_slice()) as u32);
            if let Some(req) = tier_caps && !self.execution.module_caps.iter().any(|c| c.module == module) {
                self.execution.module_caps.push(ModuleCaps { module, required_features: eff_feat, min_workgroup_storage: req.shmem_bytes.max(shmem), min_storage_binding: req.storage_binding_bytes, subgroup_size_range: req.subgroup_size_range });
            }
            let conv = converted.iter().map(|b| self.bundle.tables[b.resource.0 as usize].capacity.div_ceil(64)).max().map(|g| [g.min(65535), 1, 1]);
            let mut passes = Vec::new();
            let mut append = |entry, dispatch, bindings: Vec<_>| passes.push(IrPassDecl { id: PassId(0), wave: 0, queue: QueueClass::Graphics, bindings: bindings.into_boxed_slice(), run: PassRun::Compute { module, entry, dispatch } });
            if let Some(groups) = conv { append("loft_fixed_prepare".into(), DispatchExtent::Fixed(groups), converted.clone()); }
            append(entry, dispatch, bindings);
            if let Some(groups) = conv { append("loft_fixed_finish".into(), DispatchExtent::Fixed(groups), converted); }
            if repeat > 1 { passes = vec![repeat_pass(repeat, passes)]; }
            all_passes.extend(passes);
        }
        if !expected_pairs.is_subset(&all_mapped) { return Err(err("pass declares resources unused by its selected shader entries".into())); }
        Ok((if outer_repeat > 1 { vec![repeat_pass(outer_repeat, all_passes)] } else { all_passes }, combined_tier))
    }

    fn allowed_resources<'a>(&mut self, p: &Prog<'_>, resources: &'a PassResources, err: impl Fn(String) -> Diag) -> Res<BTreeMap<&'a str, AllowedEntry>> {
        let mut allowed: BTreeMap<&'a str, AllowedEntry> = BTreeMap::new();
        for (is_write, names) in [(false, &resources.reads), (true, &resources.writes)] {
            for name in names {
                let key = name.name.as_str();
                if p.bakes.contains_key(key) {
                    if is_write { return Err(err(format!("{key} is written by its texture bake"))); }
                    if allowed.contains_key(key) { return Err(err(format!("{key} is listed more than once"))); }
                    let id = *self.tables.entry(name.name.clone()).or_insert_with(|| push_table(&mut self.bundle, TableDecl { id: TableId(0), format: ElemFormat::F32, lifetime: TableLifetime::External, stride_bytes: 4, capacity: 0, initial: Box::new([]) }));
                    allowed.insert(key, AllowedEntry { id, can_read: true, can_write: false, is_tex: true });
                } else {
                    let id = *self.tables.get(key).ok_or_else(|| err(format!("{key} is not a declared custom table")))?;
                    let pp = self.bundle.tables.get(id.0 as usize).is_some_and(|t| t.lifetime.is_ping_pong());
                    if let Some(ex) = allowed.get_mut(key) {
                        if !pp || (is_write && ex.can_write) || (!is_write && ex.can_read) { return Err(err(format!("{key} is listed more than once"))); }
                        if is_write { ex.can_write = true; } else { ex.can_read = true; }
                    } else { allowed.insert(key, AllowedEntry { id, can_read: !is_write, can_write: is_write, is_tex: false }); }
                }
            }
        }
        Ok(allowed)
    }
}

fn kernel_reads_frame_clock(p: &Prog<'_>, f: &FnDecl) -> bool {
    let (helpers, _) = emit::reachable(p, &[f], &[]);
    std::iter::once(f).chain(helpers).any(|func| emit::References::function(func).names.iter().any(|&(n, _)| matches!(n, "time" | "frame_idx")))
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

#[allow(clippy::too_many_arguments)]
fn link_raw_compute(source: &str, entry: &str, allowed: &BTreeMap<&str, AllowedEntry>, alias_map: &BTreeMap<&str, &str>, tables: &[TableDecl], require_all: bool, tier_features: Option<GpuFeatures>, host_features: GpuFeatures) -> Result<(String, String, naga::Module, Vec<PassBinding>, u32), String> {
    use naga::{ShaderStage, valid};
    let caps = tier_features.map_or_else(|| naga_capabilities(host_features) | valid::Capabilities::SUBGROUP | valid::Capabilities::SHADER_FLOAT32_ATOMIC, naga_capabilities);
    let mut ir = parse_wgsl(source, caps).map_err(|e| e.emit_to_string(source))?;
    let validate = |ir: &naga::Module| valid::Validator::new(valid::ValidationFlags::all(), caps).validate(ir).map_err(|e| e.emit_to_string(source));
    let entry_index = ir.entry_points.iter().position(|ep| ep.stage == ShaderStage::Compute && ep.name == entry).ok_or_else(|| format!("WGSL has no compute entry {entry}"))?;
    let info = validate(&ir)?;
    let (shmem, bindings) = (entry_workgroup_bytes(&ir, &info, entry_index), reflect_compute(&ir, info.get_entry_point(entry_index), allowed, tables, |_, name| Some(alias_map.get(name).copied().unwrap_or(name).to_owned()), require_all)?);
    ir.entry_points.retain(|ep| ep.stage == ShaderStage::Compute && ep.name == entry);
    naga::compact::compact(&mut ir, naga::compact::KeepUnused::No);
    let (_, exported) = crate::shader::wgsl_entries(&ir).next().expect("selected compute entry");
    let wgsl = naga_ir::to_wgsl(&ir, &validate(&ir)?).map_err(|e| e.to_string())?;
    Ok((exported, wgsl, ir, bindings, shmem))
}

fn reflect_compute(ir: &naga::Module, usage: &naga::valid::FunctionInfo, allowed: &BTreeMap<&str, AllowedEntry>, tables: &[TableDecl], resource_name: impl Fn(naga::AddressSpace, &str) -> Option<String>, require_all: bool) -> Result<Vec<PassBinding>, String> {
    use naga::{AddressSpace, StorageAccess, TypeInner};
    let (mut mapped, mut bindings) = (HashSet::new(), Vec::new());
    for (handle, global) in ir.global_variables.iter() {
        let Some(binding) = &global.binding else { continue };
        if usage[handle].is_empty() || binding.group == 0 { continue; }
        let name = global.name.as_deref().ok_or("shader global has no resource name")?;
        let key = resource_name(global.space, name).ok_or_else(|| format!("shader binding {name} is absent from reads and writes"))?;
        let ea = allowed.get(key.as_str()).ok_or_else(|| format!("shader binding {key} is absent from reads and writes"))?;
        let (resource, ty) = (ea.id, &ir.types[global.ty].inner);
        let actual = match (global.space, ty) {
            (AddressSpace::Storage { access }, TypeInner::Array { base, stride, .. }) => {
                let row = tables[resource.0 as usize].stride_bytes;
                if *stride != row { return Err(format_stride_mismatch(ir, *base, name, &key, *stride, row)); }
                if access == StorageAccess::LOAD { BindAccess::ReadStorage } else { BindAccess::ReadWriteStorage }
            }
            (AddressSpace::Handle, TypeInner::Image { class: naga::ImageClass::Sampled { kind: naga::ScalarKind::Float, multi: false }, .. }) => BindAccess::SampledTex,
            _ => return Err(format!("shader resource {key} does not match its declared table layout")),
        };
        if !ea.accepts(actual) { return Err(format!("shader access for {key} disagrees with the pass")); }
        if !mapped.insert((resource, actual)) { return Err(format!("{key} is bound to more than one parameter with the same access")); }
        let group = actual.group();
        if binding.group != u32::from(group) { return Err(format!("shader binding {} must use group {group} for {actual:?}", binding.binding)); }
        bindings.push(PassBinding { group, slot: binding.binding, resource, access: actual });
    }
    if require_all && mapped.len() != allowed.values().map(|e| e.expected_pairs().len()).sum::<usize>() {
        return Err("pass declares resources unused by its selected shader entry".into());
    }
    Ok(bindings)
}
