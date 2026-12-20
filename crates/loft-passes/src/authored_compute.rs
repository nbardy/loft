use crate::{
    AuthoredCompute, Prog, arg, emit, fail,
    program::ViewSpec,
    renderer_bundle::{after_pass, assign_pass, assign_pass_with_map, repeat_pass},
    shader::{entry_workgroup_bytes, format_stride_mismatch, naga_capabilities, naga_module, naga_module_from_ir, push_module, push_table, wgsl_reads_frame_clock},
    source::Graph,
};
use loft_emit::{bake_tex::SAMPLE_TEXTURE_PREFIX, naga_ir};
use loft_eval::{eval::RowVal, stage0};
use loft_ir::{
    BindAccess, Code, Diag, DispatchExtent, ElemFormat, GpuFeatures, ModuleId, PassBinding,
    PassDecl as IrPassDecl, PassId, PassRun, QueueClass, Res, TableDecl, TableId,
    TableLifetime, Verdict,
    execution::{
        DESCRIPTOR, DIRTY_FLAG_CAMERA, DIRTY_FLAG_CUT, DIRTY_FLAG_FIRST_FRAME, DIRTY_FLAG_VIEWPORT,
        Execution, ModuleCaps, PassDeterminism, PassTrigger, TriggerSpec, VariantChoice, VariantGroup,
    },
};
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
        RowVal::U(n) => Ok(u64::from(n)),
        RowVal::I(n) if n >= 0 => Ok(n as u64),
        RowVal::F(n) if n.is_finite() && n >= 0.0 && n.fract() == 0.0 => Ok(n as u64),
        RowVal::I(_) | RowVal::F(_) | RowVal::V(_) | RowVal::B(_) | RowVal::X(_) => {
            fail(Code::E602, value.span, format!("invalid {what}"), "use a nonnegative integer expression")
        }
    }
}

pub(crate) fn parse_indirect_extent(
    p: &Prog<'_>,
    types: &mut Vec<Ty>,
    overrides: &[(String, f64)],
    expr: &Expr,
    tables: &BTreeMap<String, TableId>,
    decls: &[TableDecl],
) -> Res<Option<(String, TableId, u32)>> {
    let ExprKind::Call { callee, args } = &expr.kind else { return Ok(None); };
    if callee.name != "indirect" { return Ok(None); }
    let first = args.first().filter(|a| a.name.is_none()).ok_or_else(|| {
        Diag::new(Code::E520, expr.span, "indirect(...) requires a table name", "write indirect(Table) or indirect(Table, offset: bytes)")
    })?;
    let table_name = schedule_name(&first.value)?.to_owned();
    let &tid = tables.get(&table_name).ok_or_else(|| {
        Diag::new(Code::E011, first.value.span, format!("unknown indirect dispatch table `{table_name}`"), "declare the table before using indirect(...)")
    })?;
    let offset = match &args[1..] {
        [] => 0u32,
        [arg] if arg.name.as_ref().is_none_or(|n| n.name == "offset") => {
            let off = eval_u64_stage0(p, types, overrides, &arg.value, "indirect offset")?;
            u32::try_from(off).map_err(|_| Diag::new(Code::E602, arg.value.span, "indirect offset exceeds u32", "use a smaller byte offset"))?
        }
        _ => return fail(Code::E520, expr.span, "indirect(...) takes a table and optional offset", "write indirect(Table, offset: bytes)"),
    };
    if !offset.is_multiple_of(4) {
        return fail(Code::E602, expr.span, format!("indirect offset {offset} must be 4-byte aligned"), "use a multiple of 4 bytes");
    }
    if let Some(decl) = decls.get(tid.0 as usize) {
        let total = u64::from(decl.capacity).saturating_mul(u64::from(decl.stride_bytes));
        if !decl.lifetime.is_external() && total > 0 && u64::from(offset).saturating_add(12) > total {
            return fail(
                Code::E602, expr.span,
                format!("indirect({table_name}, offset: {offset}) needs 12 bytes, exceeding table size {total}"),
                "increase table capacity or reduce offset",
            );
        }
    }
    Ok(Some((table_name, tid, offset)))
}

pub(crate) fn eval_resource_views(
    p: &Prog<'_>,
    types: &mut Vec<Ty>,
    overrides: &[(String, f64)],
    resources: &PassResources,
    tables: &BTreeMap<String, TableId>,
    decls: &[TableDecl],
) -> Res<Vec<ViewSpec>> {
    let mut out = Vec::new();
    for (write, list) in [(false, &resources.read_views), (true, &resources.write_views)] {
        for rv in list {
            let offset = eval_u64_stage0(p, types, overrides, &rv.offset, "view offset")?;
            let size = eval_u64_stage0(p, types, overrides, &rv.size, "view size")?;
            if size == 0 || !offset.is_multiple_of(4) || !size.is_multiple_of(4) {
                return fail(Code::E602, rv.span, format!("view({}, {offset}, {size}) requires 4-byte aligned offset and positive size", rv.table.name), "use a 4-byte aligned byte offset and positive size");
            }
            if let Some(&tid) = tables.get(&rv.table.name) && let Some(decl) = decls.get(tid.0 as usize) {
                let total = u64::from(decl.capacity).saturating_mul(u64::from(decl.stride_bytes));
                if !decl.lifetime.is_external() && total > 0 && offset.saturating_add(size) > total {
                    return fail(
                        Code::E602, rv.span,
                        format!("view({}, {offset}, {size}) exceeds table byte length {total}", rv.table.name),
                        "ensure offset + size <= capacity * stride_bytes",
                    );
                }
            }
            out.push(ViewSpec { table: rv.table.name.clone(), write, offset, size });
        }
    }
    Ok(out)
}

pub(crate) fn lower_trigger(
    p: &Prog<'_>,
    types: &mut Vec<Ty>,
    overrides: &[(String, f64)],
    trig: &ScheduleTrigger,
    tables: &BTreeMap<String, TableId>,
) -> Res<(PassTrigger, Vec<String>)> {
    match trig {
        ScheduleTrigger::Load => Ok((PassTrigger::Load, Vec::new())),
        ScheduleTrigger::Every { period, phase, span } => {
            let period_u64 = eval_u64_stage0(p, types, overrides, period, "on every period")?;
            let period = u32::try_from(period_u64).ok().filter(|&n| n >= 1)
                .ok_or_else(|| Diag::new(Code::E602, *span, "on every(N) requires N >= 1", "use a positive integer period"))?;
            let phase = match phase {
                Some(e) => {
                    let ph = eval_u64_stage0(p, types, overrides, e, "on every phase")?;
                    u32::try_from(ph).ok().filter(|&n| n < period)
                        .ok_or_else(|| Diag::new(Code::E602, *span, format!("on every({period}, phase: {ph}) requires 0 <= phase < {period}"), "use a phase strictly less than period"))?
                }
                None => 0,
            };
            Ok((PassTrigger::Every { period, phase }, Vec::new()))
        }
        ScheduleTrigger::Dirty(names) => {
            let (mut params, mut table_ids, mut table_names, mut flags) = (Vec::new(), Vec::new(), Vec::new(), 0u8);
            for ident in names {
                match ident.name.as_str() {
                    "viewport" => flags |= DIRTY_FLAG_VIEWPORT,
                    "camera" => flags |= DIRTY_FLAG_CAMERA,
                    "cut" => flags |= DIRTY_FLAG_CUT,
                    "first_frame" => flags |= DIRTY_FLAG_FIRST_FRAME,
                    "Casters" => flags |= DIRTY_FLAG_CAMERA,
                    other => {
                        if let Some(word) = p.param_word(other) {
                            params.push(word);
                        } else if let Some(&tid) = tables.get(other) {
                            table_ids.push(tid);
                        } else if p.targets.contains_key(other) || p.bakes.contains_key(other) {
                            table_names.push(other.to_owned());
                        } else if p.kinds.contains_key(other) {
                            flags |= DIRTY_FLAG_CAMERA;
                        } else {
                            return fail(
                                Code::E011, ident.span,
                                format!("unknown dirty trigger dependency `{other}`"),
                                "watch a declared param, table, target, viewport, camera or cut",
                            );
                        }
                    }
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

struct AllowedEntry {
    id: TableId,
    can_read: bool,
    can_write: bool,
    is_tex: bool,
}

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
        if self.is_tex {
            return vec![(self.id, BindAccess::SampledTex)];
        }
        let mut v = Vec::new();
        if self.can_read { v.push((self.id, BindAccess::ReadStorage)); }
        if self.can_write { v.push((self.id, BindAccess::ReadWriteStorage)); }
        v
    }
}

pub(crate) struct AppendedCompute<'a> {
    pub(crate) passes: Vec<(usize, &'a str, IrPassDecl)>,
    pub(crate) module_map: Vec<ModuleId>,
    pub(crate) table_map: BTreeMap<TableId, TableId>,
}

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
        for (name, orig) in &self.tables {
            if let Some(&id) = table_map.get(orig) {
                resolved.insert(name.clone(), id);
            }
        }
        bundle.resources.resets.extend(self.bundle.resources.resets.iter().map(|t| table_map[t]));
        let module_map: Vec<ModuleId> = self.bundle.modules.iter()
            .map(|m| ModuleId(push_module(bundle, m.bytes.clone()) as u32))
            .collect();
        let passes = self.positions.iter().copied()
            .zip(self.labels.iter().map(String::as_str))
            .zip(self.bundle.passes.iter().cloned())
            .map(|((pos, label), mut pass)| {
                remap_pass(&mut pass, &module_map, &table_map);
                (pos, label, pass)
            })
            .collect();
        AppendedCompute { passes, module_map, table_map }
    }

    pub(super) fn merge_execution_into(
        &self,
        exec: &mut Execution,
        view_overrides: &mut BTreeMap<(PassId, TableId, bool), (u64, u64)>,
        pass_id_map: &BTreeMap<PassId, PassId>,
        module_map: &[ModuleId],
        table_map: &BTreeMap<TableId, TableId>,
        named_tables: &BTreeMap<String, TableId>,
    ) {
        let map_pass = |id: PassId| pass_id_map.get(&id).copied().unwrap_or(id);
        for (&(old_pass, old_tbl, is_write), &range) in &self.view_overrides {
            let new_tbl = table_map.get(&old_tbl).copied().unwrap_or(old_tbl);
            view_overrides.insert((map_pass(old_pass), new_tbl, is_write), range);
        }
        for caps in &self.execution.module_caps {
            let module = module_map.get(caps.module.0 as usize).copied().unwrap_or(caps.module);
            if !exec.module_caps.iter().any(|c| c.module == module) {
                exec.module_caps.push(ModuleCaps { module, ..*caps });
            }
        }
        let base_group = exec.variant_groups.iter().map(|g| g.group_id + 1).max().unwrap_or(0);
        for (idx, group) in self.execution.variant_groups.iter().enumerate() {
            let choices = group.choices.iter().map(|c| VariantChoice {
                required_features: c.required_features,
                min_workgroup_storage: c.min_workgroup_storage,
                min_storage_binding: c.min_storage_binding,
                passes: c.passes.iter().map(|&pid| map_pass(pid)).collect(),
            }).collect();
            exec.variant_groups.push(VariantGroup { group_id: base_group + idx as u32, choices });
        }
        for det in &self.execution.determinism {
            exec.determinism.push(PassDeterminism { pass: map_pass(det.pass), ..*det });
        }
        let trigger_base = exec.triggers.len();
        for spec in &self.execution.triggers {
            let trigger = match &spec.trigger {
                PassTrigger::Load => PassTrigger::Load,
                PassTrigger::Every { period, phase } => PassTrigger::Every { period: *period, phase: *phase },
                PassTrigger::Dirty { params, tables, flags } => PassTrigger::Dirty {
                    params: params.clone(),
                    tables: tables.iter().map(|t| table_map.get(t).copied().unwrap_or(*t)).collect(),
                    flags: *flags,
                },
            };
            exec.triggers.push(TriggerSpec {
                passes: spec.passes.iter().map(|&pid| map_pass(pid)).collect(),
                trigger,
            });
        }
        for (idx, name) in &self.dirty_table_names {
            if let Some(&tid) = named_tables.get(name)
                && let Some(spec) = exec.triggers.get_mut(trigger_base + *idx)
                && let PassTrigger::Dirty { tables, .. } = &mut spec.trigger
                && !tables.contains(&tid)
            {
                tables.push(tid);
            }
        }
    }

    pub(super) fn declare_table<'a>(
        &mut self,
        p: &Prog<'a>,
        types: &mut Vec<Ty>,
        src: &Graph,
        overrides: &[(String, f64)],
        decl: &'a PassDecl,
    ) -> Res<(&'a str, &'a str)> {
        let name = decl.args.first().filter(|a| a.name.is_none())
            .ok_or_else(|| Diag::new(Code::E003, decl.verb.span, "table needs a name and capacity", "write table(Name, capacity: n)"))?;
        let (name, mut options) = (schedule_name(&name.value)?, HashSet::new());
        for opt in &decl.args[1..] {
            if !opt.name.as_ref().is_some_and(|n| matches!(n.name.as_str(), "capacity" | "row" | "lifetime" | "from") && options.insert(n.name.as_str())) {
                return fail(Code::E003, opt.value.span, "invalid table option", "use capacity, row, lifetime and/or from once each");
            }
        }
        let row = decl.args.iter().find(|a| a.name.as_ref().is_some_and(|n| n.name == "row")).map_or(Ok(name), |a| schedule_name(&a.value))?;
        if !p.structs.contains_key(row) && !p.kinds.contains_key(row) {
            return fail(Code::E011, decl.verb.span, format!("unknown storage row {row}"), "declare a struct to define the row layout");
        }
        if self.tables.contains_key(name) || p.bakes.contains_key(name) {
            return fail(Code::E011, decl.verb.span, format!("duplicate table {name}"), "give the table a unique name");
        }
        let lifetime = match decl.args.iter().find(|a| a.name.as_ref().is_some_and(|n| n.name == "lifetime")) {
            None => TableLifetime::Static,
            Some(opt) => match schedule_name(&opt.value)? {
                "static" => TableLifetime::Static,
                "transient" => TableLifetime::Transient,
                "ping_pong" => TableLifetime::PingPong,
                "external" => TableLifetime::External,
                other => return fail(Code::E602, opt.value.span, format!("unknown table lifetime `{other}`"), "use static, transient, ping_pong or external"),
            },
        };
        let layout = naga_ir::struct_layout(p, row, decl.verb.span)?;
        let stride_bytes = layout.stride_bytes;
        let initial: Box<[u8]> = match decl.args.iter().find(|a| a.name.as_ref().is_some_and(|n| n.name == "from")) {
            None => Box::new([]),
            Some(opt) => {
                if lifetime.is_external() {
                    return fail(Code::E602, opt.value.span, "external table cannot specify `from:` initial bytes", "use static or ping_pong lifetime with `from:`");
                }
                let ExprKind::String(raw) = &opt.value.kind else {
                    return fail(Code::E003, opt.value.span, "`from:` expects a quoted file path", "write from: \"weights.bin\"");
                };
                let rel: String = serde_json::from_str(raw)
                    .map_err(|e| Diag::new(Code::E003, opt.value.span, format!("invalid path literal: {e}"), "write a valid quoted path"))?;
                let path = src.source_path(opt.value.span.file).with_file_name(&rel);
                let bytes = std::fs::read(&path)
                    .map_err(|e| Diag::new(Code::E011, opt.value.span, format!("{}: {e}", path.display()), "supply a readable binary file next to the scene"))?;
                if !bytes.len().is_multiple_of(stride_bytes as usize) {
                    return fail(
                        Code::E602, opt.value.span,
                        format!("initial file `{rel}` has {} bytes, which is not a multiple of row stride {stride_bytes}", bytes.len()),
                        "match the binary file length to an exact multiple of the row struct stride",
                    );
                }
                bytes.into_boxed_slice()
            }
        };
        let capacity = match decl.args.iter().find(|a| a.name.as_ref().is_some_and(|n| n.name == "capacity")) {
            Some(opt) => match stage0(p, types, &opt.value, overrides)? {
                RowVal::U(n) => n,
                RowVal::I(n) if n > 0 => n as u32,
                RowVal::I(_) | RowVal::F(_) | RowVal::V(_) | RowVal::B(_) | RowVal::X(_) => {
                    return fail(Code::E602, opt.value.span, "invalid table capacity", "use a positive integer row count");
                }
            },
            None if !initial.is_empty() => {
                u32::try_from(initial.len() / stride_bytes as usize)
                    .map_err(|_| Diag::new(Code::E602, decl.verb.span, "initial file row count exceeds u32", "use a smaller binary file"))?
            }
            None => {
                let expr = arg(decl, "capacity")?;
                return fail(Code::E602, expr.span, "invalid table capacity", "use a positive integer row count");
            }
        };
        let total_bytes = u64::from(stride_bytes).checked_mul(u64::from(capacity));
        if capacity == 0 || stride_bytes.checked_mul(capacity).is_none() || total_bytes.is_none() {
            return fail(Code::E602, decl.verb.span, "table byte size is out of range", "use a smaller positive capacity");
        }
        if (initial.len() as u64) > u64::from(stride_bytes) * u64::from(capacity) {
            return fail(
                Code::E602, decl.verb.span,
                format!("initial bytes ({}) exceed table capacity {} ({} bytes)", initial.len(), capacity, u64::from(stride_bytes) * u64::from(capacity)),
                "increase table capacity to hold the initial data",
            );
        }
        let format = ElemFormat::Struct(self.bundle.struct_layouts.len() as u32);
        self.bundle.struct_layouts.push(layout);
        let id = push_table(&mut self.bundle, TableDecl { id: TableId(0), stride_bytes, capacity, format, lifetime, initial });
        self.tables.insert(name.to_owned(), id);
        Ok((name, row))
    }

    pub(super) fn lower(
        &mut self,
        p: &Prog<'_>,
        types: &mut Vec<Ty>,
        src: &Graph,
        overrides: &[(String, f64)],
        (decl, resources, rows): (&PassDecl, &PassResources, &BTreeMap<&str, &str>),
        features: GpuFeatures,
    ) -> Res<()> {
        let err = |msg: String| Diag::new(Code::E520, decl.label.span, msg, "match the pass body, tables and declared resource effects");
        if self.truth.contains_key(&decl.label.name) { return Err(err(format!("duplicate compute pass {}", decl.label.name))); }
        let allowed = self.allowed_resources(p, resources, &err)?;
        let views = eval_resource_views(p, types, overrides, resources, &self.tables, &self.bundle.tables)?;
        let trigger_info = decl.effective_trigger()
            .map(|t| lower_trigger(p, types, overrides, &t, &self.tables))
            .transpose()?;
        let is_cached_trigger = matches!(&trigger_info, Some((PassTrigger::Load | PassTrigger::Dirty { .. }, _)));
        let pass_det = decl.is_det();
        let pass_tol = decl.tolerance();

        let (passes, variant_choices, combined_tier) = if !resources.tiers.is_empty() {
            let mut all_tier_passes = Vec::new();
            let mut choices: Vec<(TierRequirements, Vec<IrPassDecl>)> = Vec::new();
            let mut combined = if pass_det { Determinism::Det } else { Determinism::NonDet };
            for tier in &resources.tiers {
                let (tier_passes, tier_det) = self.lower_stmts(
                    p, types, src, overrides, decl, &tier.body.stmts, rows, &allowed,
                    features, Some(&tier.requires), pass_det && is_cached_trigger,
                )?;
                if !tier_det.is_det() { combined = Determinism::NonDet; }
                all_tier_passes.extend(tier_passes.iter().cloned());
                choices.push((tier.requires.clone(), tier_passes));
            }
            (all_tier_passes, Some(choices), combined)
        } else {
            let (body_passes, tier_det) = self.lower_stmts(
                p, types, src, overrides, decl, &resources.body.stmts, rows, &allowed,
                features, None, pass_det && is_cached_trigger,
            )?;
            let combined = if !pass_det { Determinism::NonDet } else { tier_det };
            (body_passes, None, combined)
        };

        let mut next = self.bundle.passes.last().map_or(0, after_pass);
        let wave: u16 = self.bundle.passes.len().try_into().map_err(|_| err("too many compute passes".into()))?;
        let mut emitted_ids = Vec::new();

        if let Some(choices) = variant_choices {
            let group_id = self.execution.variant_groups.len() as u32;
            let mut ir_choices = Vec::with_capacity(choices.len());
            for (req, tier_passes) in choices {
                let mut choice_ids = Vec::new();
                for mut pass in tier_passes {
                    assign_pass(&mut pass, &mut next, wave);
                    let pid = pass.id;
                    choice_ids.push(pid);
                    emitted_ids.push(pid);
                    self.record_pass_views(&pass, &views);
                    self.record_pass_det(pid, pass_det && combined_tier.is_det(), pass_tol);
                    self.bundle.passes.push(pass);
                    self.labels.push(decl.label.name.clone());
                }
                ir_choices.push(VariantChoice {
                    required_features: req.gpu_features(),
                    min_workgroup_storage: req.shmem_bytes,
                    min_storage_binding: req.storage_binding_bytes,
                    passes: choice_ids,
                });
            }
            self.execution.variant_groups.push(VariantGroup { group_id, choices: ir_choices });
        } else {
            for mut pass in passes {
                assign_pass(&mut pass, &mut next, wave);
                let pid = pass.id;
                emitted_ids.push(pid);
                self.record_pass_views(&pass, &views);
                if decl.determinism.is_some() || !combined_tier.is_det() {
                    self.record_pass_det(pid, pass_det && combined_tier.is_det(), pass_tol);
                }
                self.bundle.passes.push(pass);
                self.labels.push(decl.label.name.clone());
            }
        }

        if let Some((trigger, dirty_names)) = trigger_info {
            let idx = self.execution.triggers.len();
            self.execution.triggers.push(TriggerSpec { passes: emitted_ids, trigger });
            for name in dirty_names {
                self.dirty_table_names.push((idx, name));
            }
        }
        self.tiers.insert(decl.label.name.clone(), combined_tier);
        self.truth.insert(decl.label.name.clone(), Verdict::Unknown { reason: "NoCpuTwin".into() });
        Ok(())
    }

    pub(super) fn lower_repeat(
        &mut self,
        p: &Prog<'_>,
        types: &mut Vec<Ty>,
        src: &Graph,
        overrides: &[(String, f64)],
        decl: &PassDecl,
        rep: &RepeatDecl,
        rows: &BTreeMap<&str, &str>,
        features: GpuFeatures,
    ) -> Res<()> {
        let err = |msg: String| Diag::new(Code::E520, rep.span, msg, "check repeat count, condition buffer, and body passes");
        let max_iters = compute_repeat(p, types, overrides, &rep.count)?;
        let cond_buf = match &rep.cond {
            None => None,
            Some(cond) => {
                let &tid = self.tables.get(&cond.table.name).ok_or_else(|| {
                    Diag::new(Code::E011, cond.table.span, format!("unknown repeat condition table `{}`", cond.table.name), "declare the condition table before the repeat loop")
                })?;
                let off = eval_u64_stage0(p, types, overrides, &cond.offset, "repeat condition offset")?;
                let offset = u32::try_from(off).map_err(|_| Diag::new(Code::E602, cond.offset.span, "repeat condition offset exceeds u32", "use a smaller byte offset"))?;
                Some((tid, offset))
            }
        };
        let trigger_info = decl.effective_trigger()
            .map(|t| lower_trigger(p, types, overrides, &t, &self.tables))
            .transpose()?;

        let first_child_id = self.bundle.passes.last().map_or(0, after_pass);
        let start_len = self.bundle.passes.len();
        let start_groups = self.execution.variant_groups.len();
        let start_dets = self.execution.determinism.len();
        let start_triggers = self.execution.triggers.len();
        for child in &rep.passes {
            let Some(resources) = &child.resources else {
                return Err(err(format!("repeat body pass `{}` must be a compute pass with reads/writes", child.label.name)));
            };
            self.lower(p, types, src, overrides, (child, resources, rows), features)?;
        }
        let body: Vec<IrPassDecl> = self.bundle.passes.drain(start_len..).collect();
        self.labels.truncate(start_len);
        if body.is_empty() {
            return Err(err("repeat body must contain at least one pass".into()));
        }
        let mut loop_pass = IrPassDecl {
            id: PassId(u32::MAX),
            wave: 0,
            queue: QueueClass::Graphics,
            bindings: Box::new([]),
            run: PassRun::PassLoop { max_iters, cond_buf, body: body.into() },
        };
        let mut next = first_child_id;
        let wave: u16 = self.bundle.passes.len().try_into().map_err(|_| err("too many compute passes".into()))?;
        let mut id_map = BTreeMap::new();
        assign_pass_with_map(&mut loop_pass, &mut next, wave, &mut id_map);
        let loop_id = loop_pass.id;

        // Remap PassIds recorded for child passes inside the newly created PassLoop.
        let remap = |pid: PassId| id_map.get(&pid).copied().unwrap_or(pid);
        for group in &mut self.execution.variant_groups[start_groups..] {
            for choice in &mut group.choices {
                for pid in &mut choice.passes { *pid = remap(*pid); }
            }
        }
        for det in &mut self.execution.determinism[start_dets..] {
            det.pass = remap(det.pass);
        }
        for spec in &mut self.execution.triggers[start_triggers..] {
            for pid in &mut spec.passes { *pid = remap(*pid); }
        }
        let remapped_views: Vec<_> = self.view_overrides.iter()
            .filter(|((pid, _, _), _)| pid.0 >= first_child_id)
            .filter_map(|(&(pid, tid, acc), &rng)| id_map.get(&pid).map(|&new_pid| ((pid, tid, acc), (new_pid, tid, acc), rng)))
            .collect();
        for (old_k, _, _) in &remapped_views {
            self.view_overrides.remove(old_k);
        }
        for (_, new_k, rng) in remapped_views {
            self.view_overrides.insert(new_k, rng);
        }

        if let Some((trigger, dirty_names)) = trigger_info {
            let idx = self.execution.triggers.len();
            self.execution.triggers.push(TriggerSpec { passes: vec![loop_id], trigger });
            for name in dirty_names {
                self.dirty_table_names.push((idx, name));
            }
        }
        self.bundle.passes.push(loop_pass);
        self.labels.push(decl.label.name.clone());
        Ok(())
    }

    fn record_pass_views(&mut self, pass: &IrPassDecl, views: &[ViewSpec]) {
        if views.is_empty() { return; }
        match &pass.run {
            PassRun::PassLoop { body, .. } => {
                for child in body { self.record_pass_views(child, views); }
            }
            PassRun::Compute { .. } | PassRun::ComputeFusedTicks { .. } | PassRun::ComputeNonDetTicks { .. }
            | PassRun::RenderBundle { .. } | PassRun::GenerateMips { .. } => {
                for v in views {
                    if let Some(&tid) = self.tables.get(&v.table) {
                        self.view_overrides.insert((pass.id, tid, v.write), (v.offset, v.size));
                    }
                }
            }
        }
    }

    fn record_pass_det(&mut self, pass: PassId, det: bool, tol: Option<ToleranceSpec>) {
        let entry = if det {
            PassDeterminism::exact(pass)
        } else if let Some(t) = tol {
            PassDeterminism::nondet(pass, t.max_abs, t.max_rel, t.psnr_min)
        } else {
            PassDeterminism::nondet(pass, f32::INFINITY, f32::INFINITY, 0.0)
        };
        self.execution.determinism.push(entry);
    }

    #[allow(clippy::too_many_arguments)]
    fn lower_stmts(
        &mut self,
        p: &Prog<'_>,
        types: &mut Vec<Ty>,
        src: &Graph,
        overrides: &[(String, f64)],
        decl: &PassDecl,
        body_stmts: &[Stmt],
        rows: &BTreeMap<&str, &str>,
        allowed: &BTreeMap<&str, AllowedEntry>,
        host_features: GpuFeatures,
        tier_caps: Option<&TierRequirements>,
        forbid_frame_clock: bool,
    ) -> Res<(Vec<IrPassDecl>, Determinism)> {
        let err = |msg: String| Diag::new(Code::E520, decl.label.span, msg, "match the pass body, tables and declared resource effects");
        let (outer_repeat, stmts): (u32, &[Stmt]) = match body_stmts {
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
        let expected_pairs: HashSet<(TableId, BindAccess)> = allowed.values().flat_map(AllowedEntry::expected_pairs).collect();
        let mut all_mapped: HashSet<(TableId, BindAccess)> = HashSet::new();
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
            let (entry, dispatch, wgsl, mut bindings, converted, tier, shmem_bytes, effective_features) = match (callee.name.as_str(), call_args.as_slice()) {
                ("dispatch", [Arg { value: Expr { kind: ExprKind::String(file), .. }, .. }, Arg { value: Expr { kind: ExprKind::String(entry), .. }, .. }, extent]) => {
                    let (dispatch, indirect_tid) = match parse_indirect_extent(p, types, overrides, &extent.value, &self.tables, &self.bundle.tables)? {
                        Some((_, tid, offset_bytes)) => (DispatchExtent::Indirect { buf: tid, offset_bytes }, Some(tid)),
                        None => (DispatchExtent::Fixed(compute_extent(p, types, overrides, &extent.value)?), None),
                    };
                    if let Some(tid) = indirect_tid {
                        all_mapped.insert((tid, BindAccess::ReadStorage));
                    }
                    let file = serde_json::from_str::<String>(file).map_err(|e| err(format!("invalid WGSL file literal: {e}")))?;
                    let entry = serde_json::from_str::<String>(entry).map_err(|e| err(format!("invalid WGSL entry literal: {e}")))?;
                    let path = src.source_path(decl.label.span.file).with_file_name(file);
                    let source = std::fs::read_to_string(&path).map_err(|e| err(format!("{}: {e}", path.display())))?;
                    let tier_features = tier_caps.map_or(host_features, TierRequirements::gpu_features);
                    let require_all = !multi && indirect_tid.is_none();
                    let (entry, wgsl, bindings, shmem) = link_raw_compute(
                        &source, &entry, allowed, &self.bundle.tables, require_all, tier_caps.map(TierRequirements::gpu_features), host_features,
                    ).map_err(err)?;
                    let raw_tier = if tier_caps.is_some() && decl.is_det() { Determinism::Det } else { Determinism::NonDet };
                    (entry, dispatch, wgsl, bindings, Vec::new(), raw_tier, shmem, tier_features)
                }
                ("compute", args) => {
                    let (bad, mut named) = (|| err("write compute(entry: kernel_name, extent: n, parameter: value, ...)".into()), BTreeMap::new());
                    for arg in args { if named.insert(arg.name.as_ref().ok_or_else(bad)?.name.as_str(), &arg.value).is_some() { return Err(bad()); } }
                    let entry = schedule_name(named.remove("entry").ok_or_else(bad)?)?;
                    let extent_expr = named.remove("extent").ok_or_else(bad)?;
                    let (dispatch, indirect_tid) = match parse_indirect_extent(p, types, overrides, extent_expr, &self.tables, &self.bundle.tables)? {
                        Some((_, tid, offset_bytes)) => (DispatchExtent::Indirect { buf: tid, offset_bytes }, Some(tid)),
                        None => (DispatchExtent::Fixed(compute_extent(p, types, overrides, extent_expr)?), None),
                    };
                    if let Some(tid) = indirect_tid {
                        all_mapped.insert((tid, BindAccess::ReadStorage));
                    }
                    if let Some(kernel) = p.kernels.get(entry) {
                        if forbid_frame_clock && kernel_reads_frame_clock(p, &kernel.f) {
                            return fail(
                                Code::E504, decl.label.span,
                                format!("Det pass `{}` with `on load`/`on dirty` reads `time`/`frame_idx` via kernel `{entry}`", decl.label.name),
                                "remove `time`/`frame_idx` read, mark the pass `nondet`, or run it every frame",
                            );
                        }
                        let tier_features = match tier_caps {
                            Some(req) => req.gpu_features(),
                            None => if kernel.allow.contains(&KernelCapability::Subgroups) {
                                host_features | GpuFeatures::SUBGROUPS
                            } else {
                                host_features
                            },
                        };
                        let workgroup = named.remove("workgroup").map_or(Ok([1; 3]), |e| compute_extent(p, types, overrides, e))?;
                        if workgroup[0] > 256 || workgroup[1] > 256 || workgroup[2] > 64 || workgroup.into_iter().product::<u32>() > 256 {
                            return Err(err("workgroup size exceeds the portable device limits".into()));
                        }
                        let float_atomics = match (emit::kernel_uses_float(kernel, types), named.remove("fixed_scale")) {
                            (false, None) => emit::FloatAtomics::Native,
                            (false, Some(_)) => return Err(err("fixed_scale requires a float atomic destination".into())),
                            (true, None) => return Err(err("float atomic compute requires a portable fixed_scale".into())),
                            (true, Some(scale)) => {
                                let scale = match stage0(p, types, scale, overrides)? {
                                    RowVal::U(n) if n.is_power_of_two() && n <= (1 << 24) => n,
                                    RowVal::I(n) if n > 0 && (n as u32).is_power_of_two() && n <= (1 << 24) => n as u32,
                                    RowVal::U(_) | RowVal::I(_) | RowVal::F(_) | RowVal::V(_) | RowVal::B(_) | RowVal::X(_) => {
                                        return Err(err("fixed_scale must be a positive integer power of two up to 2^24".into()));
                                    }
                                };
                                if tier_features.contains(GpuFeatures::FLOAT32_ATOMICS) { emit::FloatAtomics::Native } else { emit::FloatAtomics::Fixed(scale) }
                            }
                        };
                        let (mut arguments, mut bindings, mut table_args, mut slots, mut used_pairs) = (vec![], vec![], vec![], [0; 4], HashSet::new());
                        for param in &kernel.f.params {
                            let name = param.name.name.as_str();
                            let (value, ty) = (named.remove(name).ok_or_else(|| err(format!("kernel {entry} is missing {name}")))?, param.ty.as_ref().expect("checked kernel parameter"));
                            if let TyExpr::Table(row) = ty {
                                let table = schedule_name(value)?;
                                if rows.get(table) != Some(&row.name.as_str()) { return Err(err(format!("{name} needs a table of {}", row.name))); }
                                let entry_allowed = allowed.get(table).ok_or_else(|| err(format!("{table} is absent from reads and writes")))?;
                                let access = if kernel.writes.contains_key(name) { BindAccess::ReadWriteStorage } else { BindAccess::ReadStorage };
                                if !entry_allowed.accepts(access) { return Err(err(format!("declared access for {table} disagrees with kernel {entry}"))); }
                                if !used_pairs.insert((entry_allowed.id, access)) { return Err(err(format!("{table} is bound to more than one kernel parameter with the same access"))); }
                                if kernel.tier.is_det() && let Some(producer) = self.producers.get(&entry_allowed.id) {
                                    return Err(Diag::new(Code::E504, value.span, format!("Det kernel {entry} consumes NonDet table {table}"), "use a Det producer or tag the consumer nondet").note(*producer, "NonDet producer"));
                                }
                                let (group, slot) = (access.group(), &mut slots[access.group() as usize]);
                                let binding = PassBinding { group, slot: *slot, resource: entry_allowed.id, access };
                                *slot += 1;
                                table_args.push((name, row.name.as_str(), binding, self.bundle.tables[entry_allowed.id.0 as usize].capacity));
                                bindings.push(binding);
                            } else { arguments.push(loft_eval::kernel_argument(p, types, kernel, value, ty, overrides)?); }
                        }
                        if !named.is_empty() { return Err(bad()); }
                        let (wgsl, converted) = emit::kernel_module(p, types, kernel, &arguments, &table_args, workgroup, float_atomics);
                        let module = naga_module(entry, wgsl, src, tier_features)?;
                        let shmem = naga::valid::Validator::new(naga::valid::ValidationFlags::all(), naga_capabilities(tier_features))
                            .validate(&module.naga).ok()
                            .and_then(|info| module.naga.entry_points.iter().position(|e| e.name == "main").map(|i| entry_workgroup_bytes(&module.naga, &info, i)))
                            .unwrap_or(0);
                        for (_, global) in module.naga.global_variables.iter() {
                            let Some(name) = global.name.as_deref().and_then(|n| n.strip_prefix(SAMPLE_TEXTURE_PREFIX)) else { continue };
                            let entry_allowed = allowed.get(name).filter(|e| e.accepts(BindAccess::SampledTex)).ok_or_else(|| err(format!("{name} is absent from reads")))?;
                            bindings.push(PassBinding { group: 3, slot: global.binding.as_ref().expect("generated texture binding").binding, resource: entry_allowed.id, access: BindAccess::SampledTex });
                            used_pairs.insert((entry_allowed.id, BindAccess::SampledTex));
                        }
                        if !multi && indirect_tid.is_none() && used_pairs.len() != expected_pairs.len() { return Err(bad()); }
                        ("main".into(), dispatch, module.wgsl, bindings, converted, kernel.tier, shmem, tier_features)
                    } else {
                        let f = p.fns.get(entry).copied().ok_or_else(|| err(format!("unknown kernel {entry}")))?;
                        if !matches!(f.shader_stage()?, Some(ShaderStage::Compute(_))) { return Err(err(format!("{entry} needs a compute attribute"))); }
                        if forbid_frame_clock && kernel_reads_frame_clock(p, f) {
                            return fail(
                                Code::E504, decl.label.span,
                                format!("Det pass `{}` with `on load`/`on dirty` reads `time`/`frame_idx` via compute entry `{entry}`", decl.label.name),
                                "remove `time`/`frame_idx` read, mark the pass `nondet`, or run it every frame",
                            );
                        }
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
                        let shmem = entry_workgroup_bytes(&module.naga, &info, 0);
                        let require_all = !multi && indirect_tid.is_none();
                        let bindings = reflect_compute(
                            &module.naga, info.get_entry_point(0), allowed, &self.bundle.tables,
                            |space, name| if space == naga::AddressSpace::Handle { name.strip_prefix(SAMPLE_TEXTURE_PREFIX) } else { tables.get(name).copied() },
                            require_all,
                        ).map_err(err)?;
                        for binding in &bindings {
                            if let Some(producer) = self.producers.get(&binding.resource) {
                                return Err(Diag::new(Code::E504, decl.label.span, format!("Det compute entry {entry} consumes a NonDet table"), "use a Det producer").note(*producer, "NonDet producer"));
                            }
                        }
                        let tier_features = tier_caps.map_or(GpuFeatures::empty(), TierRequirements::gpu_features);
                        ("main".into(), dispatch, module.wgsl, bindings, Vec::new(), Determinism::Det, shmem, tier_features)
                    }
                }
                _ => return Err(err("write dispatch(\"module.wgsl\", \"entry\", extent) or compute(entry: kernel, extent: n, ...)".into())),
            };

            if forbid_frame_clock && tier.is_det() && wgsl_reads_frame_clock(&wgsl) {
                return fail(
                    Code::E504, decl.label.span,
                    format!("Det pass `{}` with `on load`/`on dirty` reads `time`/`frame_idx`", decl.label.name),
                    "remove `time`/`frame_idx` read, mark the pass `nondet`, or run it every frame",
                );
            }

            bindings.sort_by_key(|b| (b.group, b.slot));
            for b in &bindings {
                all_mapped.insert((b.resource, b.access));
            }
            if !tier.is_det() { combined_tier = Determinism::NonDet; }
            for b in bindings.iter().filter(|b| b.access == BindAccess::ReadWriteStorage) {
                self.determinism.insert(b.resource, tier);
                if !tier.is_det() { self.producers.entry(b.resource).or_insert(decl.label.span); }
            }
            let module = ModuleId(push_module(&mut self.bundle, wgsl.into_bytes().into_boxed_slice()) as u32);
            if let Some(req) = tier_caps {
                if !self.execution.module_caps.iter().any(|c| c.module == module) {
                    self.execution.module_caps.push(ModuleCaps {
                        module,
                        required_features: effective_features,
                        min_workgroup_storage: req.shmem_bytes.max(shmem_bytes),
                        min_storage_binding: req.storage_binding_bytes,
                        subgroup_size_range: req.subgroup_size_range,
                    });
                }
            }
            let conv = converted.iter().map(|b| self.bundle.tables[b.resource.0 as usize].capacity.div_ceil(64)).max().map(|g| [g.min(65535), 1, 1]);
            let mut passes = Vec::new();
            let mut append = |entry, dispatch, bindings: Vec<_>| passes.push(IrPassDecl {
                id: PassId(0), wave: 0, queue: QueueClass::Graphics, bindings: bindings.into_boxed_slice(),
                run: PassRun::Compute { module, entry, dispatch },
            });
            if let Some(groups) = conv { append("loft_fixed_prepare".into(), DispatchExtent::Fixed(groups), converted.clone()); }
            append(entry, dispatch, bindings);
            if let Some(groups) = conv { append("loft_fixed_finish".into(), DispatchExtent::Fixed(groups), converted); }
            if repeat > 1 { passes = vec![repeat_pass(repeat, passes)]; }
            all_passes.extend(passes);
        }
        if !expected_pairs.is_subset(&all_mapped) {
            return Err(err("pass declares resources unused by its selected shader entries".into()));
        }
        let passes = if outer_repeat > 1 { vec![repeat_pass(outer_repeat, all_passes)] } else { all_passes };
        Ok((passes, combined_tier))
    }

    fn allowed_resources<'a>(&mut self, p: &Prog<'_>, resources: &'a PassResources, err: impl Fn(String) -> Diag) -> Res<BTreeMap<&'a str, AllowedEntry>> {
        let mut allowed: BTreeMap<&'a str, AllowedEntry> = BTreeMap::new();
        for (is_write, names) in [(false, &resources.reads), (true, &resources.writes)] {
            for name in names {
                let key = name.name.as_str();
                if p.bakes.contains_key(key) {
                    if is_write { return Err(err(format!("{key} is written by its texture bake"))); }
                    if allowed.contains_key(key) { return Err(err(format!("{key} is listed more than once"))); }
                    let id = *self.tables.entry(name.name.clone()).or_insert_with(|| push_table(&mut self.bundle, TableDecl {
                        id: TableId(0), format: ElemFormat::F32, lifetime: TableLifetime::External, stride_bytes: 4, capacity: 0, initial: Box::new([]),
                    }));
                    allowed.insert(key, AllowedEntry { id, can_read: true, can_write: false, is_tex: true });
                } else {
                    let id = *self.tables.get(key).ok_or_else(|| err(format!("{key} is not a declared custom table")))?;
                    let is_ping_pong = self.bundle.tables.get(id.0 as usize).is_some_and(|t| t.lifetime.is_ping_pong());
                    if let Some(existing) = allowed.get_mut(key) {
                        if !is_ping_pong || (is_write && existing.can_write) || (!is_write && existing.can_read) {
                            return Err(err(format!("{key} is listed more than once")));
                        }
                        if is_write { existing.can_write = true; } else { existing.can_read = true; }
                    } else {
                        allowed.insert(key, AllowedEntry { id, can_read: !is_write, can_write: is_write, is_tex: false });
                    }
                }
            }
        }
        Ok(allowed)
    }
}

fn kernel_reads_frame_clock(p: &Prog<'_>, f: &FnDecl) -> bool {
    let (helpers, _) = emit::reachable(p, &[f], &[]);
    std::iter::once(f).chain(helpers).any(|func| {
        emit::References::function(func).names.iter().any(|&(n, _)| matches!(n, "time" | "frame_idx"))
    })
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

fn link_raw_compute(
    source: &str,
    entry: &str,
    allowed: &BTreeMap<&str, AllowedEntry>,
    tables: &[TableDecl],
    require_all: bool,
    tier_features: Option<GpuFeatures>,
    host_features: GpuFeatures,
) -> Result<(String, String, Vec<PassBinding>, u32), String> {
    use naga::{ShaderStage, valid};
    let mut ir = naga::front::wgsl::parse_str(source).map_err(|e| e.emit_to_string(source))?;
    let caps = match tier_features {
        Some(f) => naga_capabilities(f),
        None => naga_capabilities(host_features) | valid::Capabilities::SUBGROUP | valid::Capabilities::SHADER_FLOAT32_ATOMIC,
    };
    let validate = |ir: &naga::Module| valid::Validator::new(valid::ValidationFlags::all(), caps).validate(ir).map_err(|e| e.emit_to_string(source));
    let entry_index = ir.entry_points.iter().position(|ep| ep.stage == ShaderStage::Compute && ep.name == entry).ok_or_else(|| format!("WGSL has no compute entry {entry}"))?;
    let info = validate(&ir)?;
    let shmem = entry_workgroup_bytes(&ir, &info, entry_index);
    let bindings = reflect_compute(&ir, info.get_entry_point(entry_index), allowed, tables, |_, name| Some(name), require_all)?;
    ir.entry_points.retain(|ep| ep.stage == ShaderStage::Compute && ep.name == entry);
    let (_, exported) = crate::shader::wgsl_entries(&ir).next().expect("selected compute entry");
    Ok((exported, naga_ir::to_wgsl(&ir, &validate(&ir)?).map_err(|e| e.to_string())?, bindings, shmem))
}

fn reflect_compute<'a>(
    ir: &'a naga::Module,
    usage: &naga::valid::FunctionInfo,
    allowed: &BTreeMap<&str, AllowedEntry>,
    tables: &[TableDecl],
    resource_name: impl Fn(naga::AddressSpace, &'a str) -> Option<&'a str>,
    require_all: bool,
) -> Result<Vec<PassBinding>, String> {
    use naga::{AddressSpace, StorageAccess, TypeInner};
    let (mut mapped, mut bindings) = (HashSet::new(), Vec::new());
    for (handle, global) in ir.global_variables.iter() {
        let Some(binding) = &global.binding else { continue };
        if usage[handle].is_empty() || binding.group == 0 { continue; }
        let name = global.name.as_deref().ok_or("shader global has no resource name")?;
        let key = resource_name(global.space, name).ok_or_else(|| format!("shader binding {name} is absent from reads and writes"))?;
        let entry_allowed = allowed.get(key).ok_or_else(|| format!("shader binding {key} is absent from reads and writes"))?;
        let resource = entry_allowed.id;
        let ty = &ir.types[global.ty].inner;
        let actual_access = match (global.space, ty) {
            (AddressSpace::Storage { access }, TypeInner::Array { base, stride, .. }) => {
                let row = tables[resource.0 as usize].stride_bytes;
                if *stride != row {
                    return Err(format_stride_mismatch(ir, *base, name, key, *stride, row));
                }
                if access == StorageAccess::LOAD { BindAccess::ReadStorage } else { BindAccess::ReadWriteStorage }
            }
            (AddressSpace::Handle, TypeInner::Image { class: naga::ImageClass::Sampled { kind: naga::ScalarKind::Float, multi: false }, .. }) => {
                BindAccess::SampledTex
            }
            _ => return Err(format!("shader resource {key} does not match its declared table layout")),
        };
        if !entry_allowed.accepts(actual_access) {
            return Err(format!("shader access for {key} disagrees with the pass"));
        }
        if !mapped.insert((resource, actual_access)) {
            return Err(format!("{key} is bound to more than one parameter with the same access"));
        }
        let group = actual_access.group();
        if binding.group != u32::from(group) {
            return Err(format!("shader binding {} must use group {group} for {actual_access:?}", binding.binding));
        }
        bindings.push(PassBinding { group, slot: binding.binding, resource, access: actual_access });
    }
    let expected_count: usize = allowed.values().map(|e| e.expected_pairs().len()).sum();
    if require_all && mapped.len() != expected_count {
        return Err("pass declares resources unused by its selected shader entry".into());
    }
    Ok(bindings)
}
