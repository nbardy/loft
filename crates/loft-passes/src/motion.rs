//! Lower consecutive row-local operations to a single fixed-step compute entry.
use crate::{
    Prog,
    program::{Dispatch, DispatchBinding, DispatchRead, DispatchResource, DispatchRows, Program, abi},
    shader::{push_module, push_table},
};
pub use loft_abi::advance;
use loft_abi::AdvanceArgs;
use loft_emit::emit::{Emitter, References, fn_symbol, reachable, wgsl_name};
pub use loft_emit::events::{event_tag, event_wgsl};
use loft_ir::{
    BindAccess, Bundle, Code, Diag, ElemFormat, IrTy, ModuleId, ParamId, ParamMeta, PassBinding,
    PassDecl, PassId, PassRun, QueueClass, Res, Span, StateStoreDecl, TableDecl, TableId, TableLifetime,
};
use loft_parse::ast::*;
use std::fmt::Write;

pub const ROWS: TableId = TableId(0);
pub const RESULTS: TableId = TableId(2);

fn unsupported(sp: Span, what: &str) -> Diag { Diag::new(Code::E405, sp, what, "use a row-local operation on a kind") }

pub(crate) fn motion_module(
    p: &Prog, types: &[Ty], kind: &KindDecl, fixed: &std::collections::BTreeMap<(String, String), String>,
    schedule: &[crate::check::Scheduled<'_>],
    output: impl FnOnce() -> Res<(usize, DispatchRows)>, rows_of: impl Fn(&str, Span) -> Res<DispatchRows>,
) -> Res<Option<(String, Dispatch)>> {
    let (mut laws, mut checks, mut fields, mut reads, mut tier) = (vec![], vec![], vec![], Vec::<(String, Span)>::new(), Determinism::Det);
    let mut tables = |f: &FnDecl, from: usize| -> Res<()> {
        for prm in &f.params[from..] {
            let Some(TyExpr::Table(k)) = &prm.ty else {
                return Err(unsupported(prm.name.span, "a law takes its row, dt and `[Kind]` tables; a check its row and tables"));
            };
            if !reads.iter().any(|(r, _)| *r == k.name) { reads.push((k.name.clone(), k.span)); }
        }
        Ok(())
    };
    for s in schedule {
        let f = s.f;
        let Some(target) = s.target else { return Err(unsupported(f.name.span, "motion target requires a kind")); };
        if target.name != kind.name.name { continue; }
        if let Some(law) = s.law {
            if !checks.is_empty() {
                return Err(Diag::new(Code::E505, s.span, "law scheduled after its checks", "schedule the row laws first and the checks last"));
            }
            if f.params.len() < 2 || f.params[1].name.name != "dt" {
                return Err(unsupported(f.name.span, "row-local laws take the target row and dt"));
            }
            tables(f, 2)?;
            tier = tier.max(law.tier);
            fields.extend(law.writes.iter().map(|w| w.name.clone()));
            laws.push(f);
        } else {
            if f.params.is_empty() { return Err(unsupported(f.name.span, "row-local checks take one target row")); }
            tables(f, 1)?;
            checks.push(f);
        }
    }
    if laws.is_empty() && checks.is_empty() { return Ok(None); }

    let (module, input) = output()?;
    let mut em = Emitter::new(p, types);
    em.fixed = fixed;
    em.header(abi::NONCE_PLACEHOLDER);
    em.motion = true;
    em.row_header(kind);
    let previous = reads.iter().any(|(r, _)| *r == kind.name.name);
    for (j, (read, _)) in reads.iter().enumerate() {
        if *read == kind.name.name {
            em.out.push_str("@group(2) @binding(3) var<storage, read_write> loft_prev: array<f32>;\n");
            em.row_loader(kind, "Row", "loft_prev", &format!("loft_read_{read}"));
            em.tables.insert(read.clone(), format!("loft_read_{read}"));
        } else {
            em.foreign_table(p.kinds[read.as_str()], 1, 4 + j as u32);
        }
    }
    em.motion_tier = tier;
    em.out.push_str(if tier.is_det() { loft_abi::DET_WGSL } else { "var<private> loft_tick_time: f32;\n" });
    em.out.push_str(AdvanceArgs::WGSL);
    em.out.push_str("\nstruct DispatchArgs { ticks: AdvanceArgs, first_row: u32, end_row: u32, instance_id: u32 }\n\
        @group(1) @binding(0) var<storage, read> loft_advance_args: DispatchArgs;\n\
        @group(2) @binding(1) var<storage, read_write> loft_results: array<u32>;\n\
        struct CheckValue { tag: u32, reason: u32, value: f32 }\nvar<private> loft_tick: u32;\n");
    let roots: Vec<_> = laws.iter().chain(&checks).copied().collect();
    let (lib, constants) = reachable(p, &roots, &[]);
    let has_events = roots.iter().chain(&lib).any(|f| References::function(f).calls.iter().any(|c| c.name == "emit_event"));
    if has_events { em.out.push_str(&event_wgsl(2, 2, "loft_tick")); }
    em.constants(&constants);
    for f in lib { em.func(f, &format!("motion_{}", fn_symbol(&f.name.name))); }
    for (f, law) in laws.iter().map(|f| (f, true)).chain(checks.iter().map(|f| (f, false))) {
        em.locals = f.params.iter().map(|p| p.name.name.clone()).collect();
        let (row, name) = (wgsl_name(&f.params[0].name.name), &f.name.name);
        if law { let _ = writeln!(em.out, "fn law_{name}(initial: Row, loft_local_dt: f32) -> Row {{ var {row} = initial;"); }
        else { let _ = writeln!(em.out, "fn check_{name}({row}: Row) -> CheckValue {{"); }
        em.block_body(&f.body, 1);
        if law { let _ = writeln!(em.out, "return {row}; }}"); } else { em.out.push_str("}\n"); }
    }
    let hash = event_tag(&em.out);
    writeln!(em.out, "\n@compute @workgroup_size(64) fn advance(@builtin(global_invocation_id) gid: vec3<u32>) {{\n\
        \x20   let i = gid.x + loft_advance_args.first_row;\n\
        \x20   if i >= loft_advance_args.end_row {{ return; }}\n\
        \x20   var state = load_row(i);\n\
        \x20   let from_tick = loft_advance_args.ticks.from_tick;\n\
        \x20   let to_tick = loft_advance_args.ticks.to_tick;\n\
        \x20   let dt = 1.0 / 120.0;\n\
        \x20   for (var step = 0u; step < {}u; step += 1u) {{\n\
        \x20       if step >= to_tick - from_tick {{ break; }}\n\
        \x20       loft_tick = from_tick + step + 1u;\n\
        \x20       loft_tick_time = f32(loft_tick) * dt;\n", AdvanceArgs::MAX_TICKS).unwrap();
    for f in &laws { writeln!(em.out, "        state = law_{}(state, dt);", f.name.name).unwrap(); }
    em.out.push_str("    }\n");
    let (mut dispatch_fields, mut layout, mut offset) = (vec![], blake3::Hasher::new(), 0);
    for f in &kind.row {
        let ty = em.resolve(&f.ty);
        let width = ty.words().expect("checked row field");
        layout.update(format!("{}:{ty}:{offset}:{width}\n", f.name.name).as_bytes());
        if fields.contains(&f.name.name) {
            let field = format!("state.r_{}", f.name.name);
            for j in 0..width {
                let lane = match ty {
                    Ty::F32 => field.clone(),
                    Ty::I32 | Ty::U32 | Ty::Id(_) => format!("bitcast<f32>({field})"),
                    Ty::Bool => format!("select(0.0, 1.0, {field})"),
                    Ty::VecN(_) | Ty::Geo(..) => format!("{field}[{j}u]"),
                    Ty::Xform(..) if j < 9 => format!("{field}.r[{}u][{}u]", j / 3, j % 3),
                    Ty::Xform(..) => format!("{field}.t[{}u]", j - 9),
                    Ty::Void | Ty::AbstractInt | Ty::Map(..) | Ty::Row(_) | Ty::Frame(_) | Ty::Table(_)
                    | Ty::Verdict | Ty::Struct(_) | Ty::Array(..) | Ty::Bsdf => unreachable!("checked row field"),
                };
                writeln!(em.out, "    rows[i * STRIDE + {}u] = {lane};", offset + j).unwrap();
            }
            dispatch_fields.push((f.name.name.clone(), offset));
        }
        offset += width;
    }
    if !checks.is_empty() { em.out.push_str("    loft_tick_time = f32(to_tick) * dt;\n"); }
    for (j, f) in checks.iter().enumerate() {
        writeln!(em.out, "\n    let v{j} = check_{}(state);\n\
            \x20   let dst{j} = (i * {}u + {j}u) * 8u;\n\
            \x20   let finite{j} = (bitcast<u32>(v{j}.value) & 0x7f800000u) != 0x7f800000u;\n\
            \x20   loft_results[dst{j}] = {j}u;\n\
            \x20   loft_results[dst{j} + 1u] = loft_advance_args.instance_id;\n\
            \x20   loft_results[dst{j} + 2u] = i;\n\
            \x20   loft_results[dst{j} + 3u] = to_tick;\n\
            \x20   loft_results[dst{j} + 4u] = select(3u, v{j}.tag, finite{j});\n\
            \x20   loft_results[dst{j} + 5u] = select(2u, v{j}.reason, finite{j});\n\
            \x20   loft_results[dst{j} + 6u] = bitcast<u32>(v{j}.value);\n\
            \x20   loft_results[dst{j} + 7u] = {hash}u;", f.name.name, checks.len()).unwrap();
    }
    em.out.push_str("}\n");
    if previous {
        em.out.push_str("\n@compute @workgroup_size(64) fn snapshot(@builtin(global_invocation_id) gid: vec3<u32>) {\n\
            \x20   let i = gid.x + loft_advance_args.first_row;\n\
            \x20   if i >= loft_advance_args.end_row { return; }\n\
            \x20   for (var w = 0u; w < STRIDE; w += 1u) { loft_prev[i * STRIDE + w] = rows[i * STRIDE + w]; }\n}\n");
    }
    use DispatchResource as R;
    let mut bindings = vec![(1, 0, R::Arguments), (2, 0, R::Rows)];
    bindings.extend((!checks.is_empty()).then_some((2, 1, R::Results)));
    bindings.extend(has_events.then_some((2, 2, R::Outbox)));
    let mut dispatch_reads = vec![];
    for (j, (read, span)) in reads.iter().enumerate() {
        let own = *read == kind.name.name;
        bindings.push(if own { (2, 3, R::Previous) } else { (1, 4 + j as u32, R::Read(j as u32)) });
        dispatch_reads.push(DispatchRead { kind: read.clone(), input: if own { input.clone() } else { rows_of(read, *span)? }, previous: own });
    }
    Ok(Some((em.out, Dispatch {
        tier, module, entry: AdvanceArgs::ENTRY.into(), workgroup_x: 64, input,
        bindings: bindings.into_iter().map(|(group, slot, resource)| DispatchBinding { group, slot, resource }).collect(),
        fields: dispatch_fields, layout_hash: *layout.finalize().as_bytes(),
        checks: checks.iter().map(|c| c.name.name.clone()).collect(), reads: dispatch_reads, lockstep: false,
    })))
}

fn motion_params(program: &Program) -> Vec<ParamMeta> {
    const ENV_WORDS: usize = 12;
    let numeric = |i: usize, v| ParamMeta {
        id: ParamId(i as u32), name: i.to_string(), ty: IrTy::F32, offset_bytes: i as u32 * 4, default: [v, 0., 0., 0.], range: None,
    };
    if program.param_ranges.is_empty() {
        return program.params.iter().copied().enumerate().map(|(i, v)| numeric(i, v)).collect();
    }
    let mut result: Vec<_> = program.params.iter().copied().take(ENV_WORDS).enumerate()
        .map(|(i, v)| ParamMeta { id: ParamId(u32::MAX - i as u32), ..numeric(i, v) }).collect();
    result.extend(program.param_ranges.iter().enumerate().map(|(i, (name, range))| {
        let word = ENV_WORDS + i * 4;
        ParamMeta {
            id: ParamId(i as u32), name: name.clone(), ty: IrTy::F32, offset_bytes: word as u32 * 4,
            default: [program.params[word], 0., 0., 0.], range: range.map(|[lo, hi]| ([lo, 0., 0., 0.], [hi, 0., 0., 0.])),
        }
    }));
    result
}

pub(super) fn snapshot_entry(step: &Dispatch) -> Option<&'static str> {
    step.reads.iter().any(|r| r.previous).then_some("snapshot")
}

pub(super) fn loop_run(body: Vec<PassDecl>) -> PassRun {
    PassRun::PassLoop { max_iters: AdvanceArgs::MAX_TICKS, cond_buf: None, body: body.into() }
}

/// A tick pass running `entry` of `module` over the rows of `instances`.
pub(crate) fn ticks_run(tier: Determinism, module: ModuleId, entry: &str, instances: TableId) -> PassRun {
    let (entry, max_ticks) = (entry.to_owned(), AdvanceArgs::MAX_TICKS);
    match tier {
        Determinism::Det => PassRun::ComputeFusedTicks { module, entry, max_ticks, instances },
        Determinism::NonDet => PassRun::ComputeNonDetTicks { module, entry, max_ticks, instances },
    }
}

pub(super) fn table(id: TableId, stride_bytes: u32, capacity: u32, initial: Box<[u8]>) -> TableDecl {
    TableDecl { id, lifetime: TableLifetime::Static, format: ElemFormat::U32, stride_bytes, capacity, initial }
}

pub(super) fn row_table<'a>(program: &'a Program, input: &'a DispatchRows, id: TableId) -> (&'a str, TableDecl) {
    let (name, rows, stride, words) = input.view(&program.kinds).expect("validated dispatch rows");
    (name, table(id, stride * 4, rows, words.iter().flat_map(|f| f.to_le_bytes()).collect()))
}

fn lut_table(program: &Program) -> TableDecl {
    table(TableId(4), 4, program.luts.len() as u32, program.luts.iter().flat_map(|f| f.to_le_bytes()).collect())
}

pub(super) fn motion_table(program: &Program, step: &Dispatch, resource: DispatchResource) -> TableDecl {
    use DispatchResource as R;
    let (_, rows, stride, _) = step.input.view(&program.kinds).expect("validated dispatch");
    match resource {
        R::Rows => row_table(program, &step.input, ROWS).1,
        R::Arguments => table(TableId(1), 24, 1, Box::new([0; 24])),
        R::Results => table(RESULTS, step.checks.len() as u32 * 32, rows, Box::new([])),
        R::Outbox => table(TableId(3), 4, 4096, Box::new([])),
        R::Luts => lut_table(program),
        R::Read(j) => row_table(program, &step.reads[j as usize].input, TableId(5 + j)).1,
        R::Previous => table(TableId(5 + step.reads.len() as u32), stride * 4, rows, Box::new([])),
    }
}

pub(super) fn shared_resource(
    step: &Dispatch, resource: DispatchResource, rows: Option<TableId>, luts: TableId, live: &[(&str, TableId)],
) -> Option<TableId> {
    use DispatchResource as R;
    match resource {
        R::Rows => rows,
        R::Luts => Some(luts),
        R::Read(j) => live.iter().find(|(name, _)| *name == step.reads[j as usize].kind.as_str()).map(|&(_, table)| table),
        R::Arguments | R::Results | R::Outbox | R::Previous => None,
    }
}

fn motion_pass(
    bundle: &mut Bundle, program: &Program, step: &Dispatch, rows: TableId,
    mut bind: impl FnMut(&mut Bundle, DispatchResource) -> TableId,
) -> PassDecl {
    use DispatchResource as R;
    let module = ModuleId(push_module(bundle, program.modules[step.module].wgsl.as_bytes().into()) as u32);
    let bindings = step.bindings.iter().map(|b| {
        let access = match b.resource {
            R::Arguments | R::Luts | R::Read(_) => BindAccess::ReadStorage,
            R::Rows | R::Results | R::Outbox | R::Previous => BindAccess::ReadWriteStorage,
        };
        PassBinding { group: b.group as u8, slot: b.slot, resource: bind(bundle, b.resource), access }
    }).collect();
    PassDecl { id: PassId(0), wave: 0, queue: QueueClass::AsyncCompute, bindings, run: ticks_run(step.tier, module, &step.entry, rows) }
}

pub fn motion_bundle(program: &Program, step: &Dispatch, checkpoint_slots: u32) -> Bundle {
    let state = StateStoreDecl { table: ROWS, layout_hash: step.layout_hash, checkpoint_slots: if step.tier.is_det() { checkpoint_slots } else { 0 } };
    let mut bundle = Bundle { params: motion_params(program), state: Some(state), ..Default::default() };
    let pass = motion_pass(&mut bundle, program, step, ROWS, |bundle, resource| {
        let table = motion_table(program, step, resource);
        let id = table.id;
        bundle.tables.push(table);
        id
    });
    bundle.passes.push(pass);
    bundle
}

pub struct GroupTables { pub rows: TableId, pub results: Option<TableId> }

/// Bundle the steps in program order, with snapshots before each step that reads its own previous rows.
pub fn motion_group(program: &Program, steps: &[usize]) -> (Bundle, Vec<GroupTables>) {
    use DispatchResource as R;
    let mut bundle = Bundle { params: motion_params(program), ..Default::default() };
    let rows: Vec<_> = steps.iter().map(|&i| {
        let (name, table) = row_table(program, &program.dispatches[i].input, ROWS);
        (name, push_table(&mut bundle, table))
    }).collect();
    let luts = push_table(&mut bundle, lut_table(program));
    let (mut body, mut out) = (Vec::new(), Vec::new());
    for (&index, &(_, row)) in steps.iter().zip(&rows) {
        let step = &program.dispatches[index];
        let mut results = None;
        let mut pass = motion_pass(&mut bundle, program, step, row, |bundle, resource| {
            if let Some(id) = shared_resource(step, resource, Some(row), luts, &rows) { return id; }
            let id = push_table(bundle, motion_table(program, step, resource));
            if resource == R::Results { results = Some(id); }
            id
        });
        if let Some(snapshot) = snapshot_entry(step) {
            let module = ModuleId(bundle.modules.len() as u32 - 1);
            body.push(PassDecl { id: PassId(body.len() as u32 + 1), run: ticks_run(step.tier, module, snapshot, row), ..pass.clone() });
        }
        pass.id = PassId(body.len() as u32 + 1);
        body.push(pass);
        out.push(GroupTables { rows: row, results });
    }
    bundle.passes.push(PassDecl {
        id: PassId(0), wave: 0, queue: QueueClass::AsyncCompute, bindings: Box::new([]),
        run: loop_run(body),
    });
    (bundle, out)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn dispatch_tier_keeps_nondet_in_either_order() {
        for laws in ["loose, exact", "exact, loose"] {
            let source = format!("space World\nkind Agent @World () {{}}\nlaw loose(a: Agent, dt) nondet writes a.{{}} {{}}\n\
                law exact(a: Agent, dt) writes a.{{}} {{}}\nschedule Main {{ run_laws({laws}) }}");
            let modules = [loft_parse::parse(0, &source, &mut 0).unwrap()];
            let p = Prog::index(&modules).unwrap();
            let (wgsl, dispatch) = motion_module(
                &p, &[], p.kinds["Agent"], &Default::default(), &crate::check::motion_schedule(&p).unwrap(),
                || Ok((0, DispatchRows::Drawable(0))), |_, _| unreachable!("no reads"),
            ).unwrap().unwrap();
            assert_eq!(dispatch.tier, Determinism::NonDet);
            assert!(!wgsl.contains("fn det_sin"));
        }
    }
}
