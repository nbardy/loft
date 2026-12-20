//! Static counts over Naga IR and F39 WebGPU portable/native resource budget auditing.
use crate::{program::{Program, ShaderModule}, shader::{entry_workgroup_bytes, naga_capabilities, wgsl_entries}};
use loft_ir::{BindAccess, Bundle, GpuFeatures, PassDecl, PassId, PassRun, TableId, TableLifetime, execution::{DESCRIPTOR, Execution, PassTrigger}};
use naga::{AddressSpace, Block, Expression, Function, MathFunction, ShaderStage, Statement, TypeInner};
use serde::Serialize;
use std::collections::{BTreeMap, BTreeSet};

/// F39 portable & native WebGPU resource budget thresholds.
pub const WEBGPU_STORAGE_WARN: u32 = 8;
pub const WEBGPU_STORAGE_ERR: u32 = 10;
pub const WEBGPU_BINDING_WARN_BYTES: u64 = 128 * 1024 * 1024;
pub const WEBGPU_BINDING_ERR_BYTES: u64 = 512 * 1024 * 1024;
pub const WEBGPU_SHMEM_WARN_BYTES: u32 = 16 * 1024;
pub const WEBGPU_SHMEM_ERR_BYTES: u32 = 32 * 1024;

#[derive(Clone, Debug, Serialize)]
pub struct PassBudget {
    pub pass_id: u32,
    pub label: String,
    pub kind: String,
    pub trigger: String,
    pub storage_buffers: u32,
    pub max_binding_bytes: u64,
    pub workgroup_shmem_bytes: u32,
    pub det: bool,
}

#[derive(Clone, Debug, Serialize)]
pub struct BudgetDiagnostic {
    pub severity: String,
    pub code: String,
    pub pass: String,
    pub message: String,
    pub value: u64,
    pub limit: u64,
}

#[derive(Clone, Debug, Default, Serialize)]
pub struct BundleBudget {
    pub modules: usize,
    pub passes: Vec<PassBudget>,
    pub vram_tables_bytes: u64,
    pub vram_tables_mib: f64,
    pub max_binding_bytes: u64,
    pub max_binding_mib: f64,
    pub max_storage_per_stage: u32,
    pub max_workgroup_shmem_bytes: u32,
    pub diagnostics: Vec<BudgetDiagnostic>,
    pub has_errors: bool,
}

/// Audit a lowered bundle against WebGPU portable (warn) and native (error) resource limits
/// plus transient dead-write detection.
pub fn audit_bundle(
    bundle: &Bundle,
    pass_labels: &[(PassId, String)],
    table_names: &BTreeMap<TableId, String>,
) -> BundleBudget {
    let exec = Execution::from_tables(&bundle.tables).unwrap_or_default();
    let label_map: BTreeMap<PassId, &str> = pass_labels.iter().map(|(id, s)| (*id, s.as_str())).collect();
    let table_map: BTreeMap<TableId, &loft_ir::TableDecl> = bundle.tables.iter().map(|t| (t.id, t)).collect();
    let range_map: BTreeMap<(PassId, u8, u32), u64> = exec.ranges.iter()
        .map(|r| ((r.pass, r.group, r.slot), r.size))
        .collect();

    let vram_tables_bytes: u64 = bundle.tables.iter()
        .filter(|t| t.id != DESCRIPTOR && !t.lifetime.is_external())
        .map(|t| u64::from(t.capacity).saturating_mul(u64::from(t.stride_bytes)).saturating_mul(t.lifetime.slot_count() as u64))
        .sum();

    let parsed_modules: Vec<Option<(naga::Module, naga::valid::ModuleInfo, BTreeMap<(String, ShaderStage), usize>)>> =
        bundle.modules.iter().map(|blob| {
            let src = std::str::from_utf8(&blob.bytes).ok()?;
            let ir = naga::front::wgsl::parse_str(src).ok()?;
            let caps = exec.module_caps(blob.id)
                .map_or_else(|| naga_capabilities(GpuFeatures::all()), |c| naga_capabilities(c.required_features));
            let info = naga::valid::Validator::new(naga::valid::ValidationFlags::all(), caps).validate(&ir).ok()?;
            let mut ep_map = BTreeMap::new();
            for (idx, (ep, exported)) in wgsl_entries(&ir).enumerate() {
                ep_map.insert((ep.name.clone(), ep.stage), idx);
                ep_map.insert((exported, ep.stage), idx);
            }
            Some((ir, info, ep_map))
        }).collect();

    let mut budget = BundleBudget {
        modules: bundle.modules.len(),
        vram_tables_bytes,
        vram_tables_mib: (vram_tables_bytes as f64) / (1024.0 * 1024.0),
        ..BundleBudget::default()
    };

    let mut ever_read: BTreeSet<TableId> = BTreeSet::new();
    let mut written_by: Vec<(TableId, String)> = Vec::new();
    let mut stack: Vec<(&PassDecl, String)> = bundle.passes.iter().rev()
        .map(|p| (p, label_map.get(&p.id).copied().unwrap_or("pass").to_owned()))
        .collect();

    while let Some((pass, default_label)) = stack.pop() {
        let label = label_map.get(&pass.id).copied().map_or(default_label, str::to_owned);
        let (kind, mut shmem, is_nondet_run) = match &pass.run {
            PassRun::Compute { module, entry, .. } => {
                let s = parsed_modules.get(module.0 as usize).and_then(Option::as_ref)
                    .and_then(|(ir, info, eps)| eps.get(&(entry.clone(), ShaderStage::Compute)).map(|&i| entry_workgroup_bytes(ir, info, i)))
                    .unwrap_or(0);
                let cap_s = exec.module_caps(*module).map_or(0, |c| c.min_workgroup_storage);
                ("compute".to_owned(), s.max(cap_s), false)
            }
            PassRun::ComputeFusedTicks { module, entry, .. } => {
                let s = parsed_modules.get(module.0 as usize).and_then(Option::as_ref)
                    .and_then(|(ir, info, eps)| eps.get(&(entry.clone(), ShaderStage::Compute)).map(|&i| entry_workgroup_bytes(ir, info, i)))
                    .unwrap_or(0);
                ("ticks".to_owned(), s, false)
            }
            PassRun::ComputeNonDetTicks { module, entry, .. } => {
                let s = parsed_modules.get(module.0 as usize).and_then(Option::as_ref)
                    .and_then(|(ir, info, eps)| eps.get(&(entry.clone(), ShaderStage::Compute)).map(|&i| entry_workgroup_bytes(ir, info, i)))
                    .unwrap_or(0);
                ("ticks".to_owned(), s, true)
            }
            PassRun::RenderBundle { .. } => ("render".to_owned(), 0, false),
            PassRun::PassLoop { body, .. } => {
                for child in body.iter().rev() {
                    let child_label = label_map.get(&child.id).copied().map_or_else(|| format!("{label}::{}", child.id.0), str::to_owned);
                    stack.push((child, child_label));
                }
                ("loop".to_owned(), 0, false)
            }
            PassRun::GenerateMips { .. } => ("mips".to_owned(), 0, false),
        };
        let trigger = match exec.trigger_for(pass.id) {
            None => "every_frame".to_owned(),
            Some(PassTrigger::Load) => "on_load".to_owned(),
            Some(PassTrigger::Dirty { .. }) => "on_dirty".to_owned(),
            Some(PassTrigger::Every { period, phase: 0 }) => format!("on_every({period})"),
            Some(PassTrigger::Every { period, phase }) => format!("on_every({period}, phase: {phase})"),
        };
        let det = !is_nondet_run && exec.is_pass_det(pass.id);

        let mut storage_buffers = 0u32;
        let mut pass_max_binding = 0u64;
        for bi in &pass.bindings {
            match bi.access {
                BindAccess::ReadStorage | BindAccess::ReadWriteStorage => {
                    storage_buffers += 1;
                    let sz = range_map.get(&(pass.id, bi.group, bi.slot)).copied().unwrap_or_else(|| {
                        table_map.get(&bi.resource).map_or(0, |t| u64::from(t.capacity).saturating_mul(u64::from(t.stride_bytes)))
                    });
                    pass_max_binding = pass_max_binding.max(sz);
                }
                BindAccess::SampledTex | BindAccess::StorageTex | BindAccess::BindlessTexArray
                | BindAccess::Sampler | BindAccess::AccelerationStructure => {}
            }
            match bi.access {
                BindAccess::ReadStorage | BindAccess::SampledTex | BindAccess::BindlessTexArray
                | BindAccess::Sampler | BindAccess::AccelerationStructure => {
                    ever_read.insert(bi.resource);
                }
                BindAccess::ReadWriteStorage | BindAccess::StorageTex => {
                    written_by.push((bi.resource, label.clone()));
                }
            }
        }
        // Indirect dispatch / loop condition buffers are also consumed by the pass.
        match &pass.run {
            PassRun::Compute { dispatch, .. } => {
                if let Some((buf, _)) = dispatch.indirect_source() { ever_read.insert(buf); }
                if let loft_ir::DispatchExtent::FromRowCount { table, .. } = dispatch { ever_read.insert(*table); }
            }
            PassRun::PassLoop { cond_buf: Some((buf, _)), .. } => { ever_read.insert(*buf); }
            PassRun::RenderBundle { draws, .. } => {
                for d in draws {
                    ever_read.insert(d.args);
                    if let Some(v) = d.vertex { ever_read.insert(v); }
                    if let Some(i) = d.index { ever_read.insert(i); }
                }
            }
            PassRun::ComputeFusedTicks { .. } | PassRun::ComputeNonDetTicks { .. }
            | PassRun::PassLoop { cond_buf: None, .. } | PassRun::GenerateMips { .. } => {}
        }

        if shmem == 0 && let PassRun::Compute { module, .. } = &pass.run {
            if let Some(caps) = exec.module_caps(*module) {
                shmem = caps.min_workgroup_storage;
            }
        }

        budget.max_storage_per_stage = budget.max_storage_per_stage.max(storage_buffers);
        budget.max_binding_bytes = budget.max_binding_bytes.max(pass_max_binding);
        budget.max_workgroup_shmem_bytes = budget.max_workgroup_shmem_bytes.max(shmem);

        if storage_buffers > WEBGPU_STORAGE_ERR {
            budget.has_errors = true;
            budget.diagnostics.push(BudgetDiagnostic {
                severity: "error".into(), code: "E_WEBGPU_STORAGE_BUFFERS".into(), pass: label.clone(),
                message: format!("pass `{label}` binds {storage_buffers} storage buffers (limit {WEBGPU_STORAGE_ERR})"),
                value: u64::from(storage_buffers), limit: u64::from(WEBGPU_STORAGE_ERR),
            });
        } else if storage_buffers > WEBGPU_STORAGE_WARN {
            budget.diagnostics.push(BudgetDiagnostic {
                severity: "warning".into(), code: "W_WEBGPU_STORAGE_BUFFERS".into(), pass: label.clone(),
                message: format!("pass `{label}` binds {storage_buffers} storage buffers (portable WebGPU limit {WEBGPU_STORAGE_WARN})"),
                value: u64::from(storage_buffers), limit: u64::from(WEBGPU_STORAGE_WARN),
            });
        }

        if pass_max_binding > WEBGPU_BINDING_ERR_BYTES {
            budget.has_errors = true;
            budget.diagnostics.push(BudgetDiagnostic {
                severity: "error".into(), code: "E_WEBGPU_BINDING_SIZE".into(), pass: label.clone(),
                message: format!("pass `{label}` binds {:.1} MiB storage buffer (limit 512 MiB)", pass_max_binding as f64 / (1024.0 * 1024.0)),
                value: pass_max_binding, limit: WEBGPU_BINDING_ERR_BYTES,
            });
        } else if pass_max_binding > WEBGPU_BINDING_WARN_BYTES {
            budget.diagnostics.push(BudgetDiagnostic {
                severity: "warning".into(), code: "W_WEBGPU_BINDING_SIZE".into(), pass: label.clone(),
                message: format!("pass `{label}` binds {:.1} MiB storage buffer (portable WebGPU limit 128 MiB; use view(...) to slice)", pass_max_binding as f64 / (1024.0 * 1024.0)),
                value: pass_max_binding, limit: WEBGPU_BINDING_WARN_BYTES,
            });
        }

        if shmem > WEBGPU_SHMEM_ERR_BYTES {
            budget.has_errors = true;
            budget.diagnostics.push(BudgetDiagnostic {
                severity: "error".into(), code: "E_WEBGPU_SHMEM".into(), pass: label.clone(),
                message: format!("pass `{label}` uses {shmem} B workgroup shared memory (limit {WEBGPU_SHMEM_ERR_BYTES} B)"),
                value: u64::from(shmem), limit: u64::from(WEBGPU_SHMEM_ERR_BYTES),
            });
        } else if shmem > WEBGPU_SHMEM_WARN_BYTES {
            budget.diagnostics.push(BudgetDiagnostic {
                severity: "warning".into(), code: "W_WEBGPU_SHMEM".into(), pass: label.clone(),
                message: format!("pass `{label}` uses {shmem} B workgroup shared memory (portable WebGPU limit {WEBGPU_SHMEM_WARN_BYTES} B)"),
                value: u64::from(shmem), limit: u64::from(WEBGPU_SHMEM_WARN_BYTES),
            });
        }

        budget.passes.push(PassBudget {
            pass_id: pass.id.0, label, kind, trigger, storage_buffers,
            max_binding_bytes: pass_max_binding, workgroup_shmem_bytes: shmem, det,
        });
    }

    // Dead-write notes: transient tables written by a pass and never read anywhere in the bundle.
    let mut reported_dead: BTreeSet<TableId> = BTreeSet::new();
    for (tid, pass_label) in written_by {
        if ever_read.contains(&tid) || !reported_dead.insert(tid) { continue; }
        let Some(decl) = table_map.get(&tid) else { continue };
        if decl.lifetime != TableLifetime::Transient { continue; }
        let tname = table_names.get(&tid).map(String::as_str).unwrap_or("transient");
        budget.diagnostics.push(BudgetDiagnostic {
            severity: "note".into(), code: "N_DEAD_WRITE".into(), pass: pass_label.clone(),
            message: format!("pass `{pass_label}` writes transient table `{tname}` (table #{}) which is never read", tid.0),
            value: u64::from(tid.0), limit: 0,
        });
    }

    budget.max_binding_mib = (budget.max_binding_bytes as f64) / (1024.0 * 1024.0);
    budget
}

/// Audit a lowered `bundle::Prepared` plan using its pass labels and named tables.
pub fn audit_prepared(prepared: &crate::bundle::Prepared) -> BundleBudget {
    prepared.audit()
}

#[derive(Debug, Serialize)]
pub struct StorageEntry { pub entry: String, pub stage: naga::ShaderStage, pub bindings: Vec<(u32, u32)> }

pub fn storage_entries(module: &naga::Module) -> Result<Vec<StorageEntry>, String> {
    let info = naga::valid::Validator::new(naga::valid::ValidationFlags::all(), naga::valid::Capabilities::all())
        .validate(module).map_err(|e| e.to_string())?;
    Ok(module.entry_points.iter().enumerate().map(|(i, entry)| {
        let uses = info.get_entry_point(i);
        let mut bindings: Vec<_> = module.global_variables.iter().filter_map(|(h, var)| {
            let b = var.binding.as_ref()?;
            (matches!(var.space, AddressSpace::Storage { .. }) && !uses[h].is_empty()).then_some((b.group, b.binding))
        }).collect();
        bindings.sort_unstable();
        StorageEntry { entry: entry.name.clone(), stage: entry.stage, bindings }
    }).collect())
}

#[derive(Debug, Default, Serialize)]
pub struct ModuleTelemetry {
    pub module_id: String, pub wgsl_lines: u32, pub alu_ops: u32, pub transcendentals: u32,
    pub storage_loads: u32, pub storage_stores: u32, pub texture_samples: u32,
    pub workgroup_bytes: u32, pub max_loop_depth: u32, pub branch_count: u32, pub call_sites: u32,
}

pub fn collect(program: &Program) -> Vec<ModuleTelemetry> { program.modules.iter().map(ModuleTelemetry::from_shader).collect() }

impl ModuleTelemetry {
    pub fn from_shader(shader: &ShaderModule) -> Self {
        let (module, ctx) = (&shader.naga, shader.naga.to_ctx());
        let mut count = Self {
            module_id: shader.name.clone(), wgsl_lines: shader.wgsl.lines().count() as u32,
            workgroup_bytes: module.global_variables.iter().filter(|(_, v)| v.space == AddressSpace::WorkGroup)
                .map(|(_, v)| module.types[v.ty].inner.size(ctx)).sum(), ..Self::default()
        };
        let mut visited = vec![false; module.functions.len()];
        for entry in &module.entry_points { count.function(module, &entry.function, &mut visited); }
        count
    }

    fn function(&mut self, module: &naga::Module, function: &Function, visited: &mut [bool]) {
        use MathFunction::*;
        for (_, expr) in function.expressions.iter() {
            if let Expression::Math { fun, .. } = *expr {
                let t = matches!(fun, Sin | Cos | Tan | Asin | Acos | Atan | Atan2 | Sinh | Cosh | Tanh | Asinh | Acosh | Atanh | Exp | Exp2 | Log | Log2 | Pow | Sqrt | InverseSqrt);
                (self.transcendentals, self.alu_ops) = (self.transcendentals + u32::from(t), self.alu_ops + u32::from(!t));
            } else if matches!(expr, Expression::Unary { .. } | Expression::Binary { .. }) { self.alu_ops += 1; }
            else if let Expression::Load { pointer } = *expr { self.storage_loads += u32::from(storage(module, function, pointer)); }
            else if matches!(expr, Expression::ImageSample { .. } | Expression::ImageLoad { .. }) { self.texture_samples += 1; }
        }
        self.block(module, function, &function.body, 0, visited);
    }

    fn block(&mut self, module: &naga::Module, function: &Function, block: &Block, depth: u32, visited: &mut [bool]) {
        for stmt in block {
            match stmt {
                Statement::Block(body) => self.block(module, function, body, depth, visited),
                Statement::If { accept, reject, .. } => {
                    self.branch_count += 1;
                    self.block(module, function, accept, depth, visited);
                    self.block(module, function, reject, depth, visited);
                }
                Statement::Switch { cases, .. } => {
                    self.branch_count += 1;
                    for case in cases { self.block(module, function, &case.body, depth, visited); }
                }
                Statement::Loop { body, continuing, .. } => {
                    self.max_loop_depth = self.max_loop_depth.max(depth + 1);
                    self.block(module, function, body, depth + 1, visited);
                    self.block(module, function, continuing, depth + 1, visited);
                }
                Statement::Store { pointer, .. } => self.storage_stores += u32::from(storage(module, function, *pointer)),
                Statement::Call { function: target, .. } => {
                    self.call_sites += 1;
                    if !std::mem::replace(&mut visited[target.index()], true) { self.function(module, &module.functions[*target], visited); }
                }
                Statement::Emit(_) | Statement::Break | Statement::Continue | Statement::Return { .. } | Statement::Kill
                | Statement::ControlBarrier(_) | Statement::MemoryBarrier(_) | Statement::ImageStore { .. } | Statement::Atomic { .. }
                | Statement::ImageAtomic { .. } | Statement::WorkGroupUniformLoad { .. } | Statement::RayQuery { .. }
                | Statement::RayPipelineFunction(_) | Statement::SubgroupBallot { .. } | Statement::SubgroupGather { .. }
                | Statement::SubgroupCollectiveOperation { .. } | Statement::CooperativeStore { .. } => {}
            }
        }
    }
}

fn storage(module: &naga::Module, function: &Function, mut pointer: naga::Handle<Expression>) -> bool {
    while let Expression::Access { base, .. } | Expression::AccessIndex { base, .. } = function.expressions[pointer] { pointer = base; }
    let expr = &function.expressions[pointer];
    if let Expression::GlobalVariable(g) = *expr { matches!(module.global_variables[g].space, AddressSpace::Storage { .. }) }
    else if let Expression::FunctionArgument(i) = *expr { matches!(module.types[function.arguments[i as usize].ty].inner, TypeInner::Pointer { space: AddressSpace::Storage { .. }, .. }) }
    else { false }
}

#[cfg(test)]
mod tests {
    use super::*;
    fn counts(wgsl: &str) -> ModuleTelemetry {
        let naga = naga::front::wgsl::parse_str(wgsl).unwrap();
        naga::valid::Validator::new(naga::valid::ValidationFlags::all(), naga::valid::Capabilities::default()).validate(&naga).unwrap();
        ModuleTelemetry::from_shader(&ShaderModule { name: "fixture".into(), wgsl: wgsl.into(), naga, span: None, origins: vec![] })
    }
    #[test]
    fn l23a_exact_naga_counts_and_json() {
        assert_eq!(serde_json::to_value(counts(include_str!("../../../tests/fixtures/telemetry.wgsl"))).unwrap(), serde_json::json!({
            "module_id": "fixture", "wgsl_lines": 10, "alu_ops": 2, "transcendentals": 1, "storage_loads": 1,
            "storage_stores": 1, "texture_samples": 0, "workgroup_bytes": 64, "max_loop_depth": 1, "branch_count": 1, "call_sites": 1
        }));
    }
    #[test]
    fn l23a_detects_five_inline_bsdf_copies() {
        let (entry, lobe) = ("@compute @workgroup_size(32) fn main(@builtin(local_invocation_index) i: u32) { var x = f32(i);", "x = (x * x + 0.2) / (x + 0.4);");
        let original = counts(&format!("fn lobe(v: f32) -> f32 {{ var x = v; {lobe} return x; }} {entry} x = lobe(x); }}"));
        let mutant = counts(&format!("{entry} {} }}", lobe.repeat(5)));
        assert_eq!(((original.alu_ops, original.call_sites), (mutant.alu_ops, mutant.call_sites)), ((4, 1), (20, 0)));
    }
}
