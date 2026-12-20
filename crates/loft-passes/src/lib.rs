//! Layer 2 of the meta engine: every pass from source to `Program`, one module per pass.
mod authored_compute;
mod cache;
mod frame_pass;
pub mod motion;
mod pipeline;
mod provenance;
mod shade_schedule;
mod shader;

pub use loft_check::{Prog, TWIN_LIGHT, bsdf, check, diagnostics, kind_space, pose_field, source, world};
pub use loft_emit::emit;
pub use loft_eval::{ad, eval, lip};
pub use loft_gltf as gltf;
pub use loft_parse as parse;
pub use pipeline::param_key;
pub use telemetry::{BudgetDiagnostic, BundleBudget, PassBudget, audit_bundle, audit_prepared};

use crate::program::{Draw, Program};
use eval::{Eval, RowVal, Tables, Val};
use loft_check::{FINITE_DIFF_STEP, infer, unit};
use loft_eval::{as_f32, pack};
use loft_ir::{Code, Diag, Res, Span};
use loft_parse::ast::*;
use source::Graph;
use std::{collections::{BTreeMap, HashSet}, path::Path};

pub(crate) fn fail<T>(code: Code, span: Span, msg: impl Into<String>, fix: impl Into<String>) -> Res<T> { Err(Diag::new(code, span, msg, fix)) }

const CERTIFIED_SDF: [(&str, &str); 6] = [
    ("box_sdf", "103768bf7d29ffc6232109015b9f5dc3419951aeba89bac263e4b8bbf2c22035"),
    ("capsule", "d5969ede3cb6b897e19919fe25668130e063e5649a1287d6e2480e5e0113e261"),
    ("round_box", "f34d6300722e78c429d9810a41bb4b0f5c4ded1b2e05f5fbfab8acc926fa05c9"),
    ("smin", "90337285c51e676a04494e72cd5c0e7249e39f241ac12d77d4efa91c433117ca"),
    ("sphere", "f8de200152a8ad78550c80e959ea5d93e4bd9e0e4921063373e07fbaf5368add"),
    ("ssub", "0c3786ccda1d02f6cd30c6fca3cfb2645161b4365f2208a09f953edf00650697"),
];

pub fn parse_all(src: &Graph) -> Res<Vec<Module>> {
    let (mut modules, mut next) = src.parsed()?;
    let certified = {
        let (p, mut set) = (Prog::index(&modules)?, HashSet::new());
        for (name, hash) in CERTIFIED_SDF { if let Some(f) = p.fns.get(name) && cache::certificate(&p, f)? == hash { set.insert(f.name.span); } }
        set
    };
    for f in modules.iter_mut().flat_map(|m| &mut m.items).filter_map(|it| if let Item::Fn(f) = it { Some(f) } else { None }) {
        let sp = f.name.span;
        if !certified.contains(&sp) { continue; }
        let mut expr = |kind| { let id = next; next += 1; Expr { id, span: sp, kind } };
        let ax = match f.name.name.as_str() {
            "sphere" | "round_box" | "box_sdf" => expr(ExprKind::Name("v".into())),
            "capsule" => expr(ExprKind::Name("p".into())),
            "smin" | "ssub" => { let args = ["a", "b"].map(|n| Arg { name: None, value: expr(ExprKind::Name(n.into())) }).to_vec(); expr(ExprKind::Call { callee: Ident { name: "max".into(), span: sp }, args }) }
            _ => unreachable!("known certified function"),
        };
        f.attrs.push(Attr { name: Ident { name: "lipschitz".into(), span: sp }, args: vec![ax] });
    }
    infer::run(&mut modules)?;
    ad::run(&mut modules, &mut next)?;
    Ok(modules)
}

pub const GPU_ORDER: [&str; 6] = ["cull_indirect", "render_bundle", "find_shadow_map", "tile_classify", "shade_tiles", "tonemap_aces"];

pub fn front(src: &Graph) -> Res<(Vec<Module>, Vec<Ty>)> {
    let (mut modules, mut types) = (parse_all(src)?, vec![]);
    check_modules(&mut modules, &mut types)?;
    loft_eval::refine::check(&Prog::index(&modules)?, &types, &[])?;
    Ok((modules, types))
}

fn check_modules(modules: &mut [Module], types: &mut Vec<Ty>) -> Res<()> {
    let mut effects = check::check(&Prog::index(modules)?, types)?;
    for item in modules.iter_mut().flat_map(|m| &mut m.items) { if let Item::Kernel(k) = item { k.writes = effects.kernels.remove(&k.f.name.name).expect("checked kernel"); } }
    Ok(())
}

pub struct KindReport {
    pub name: String, pub proof: GeometryProof, pub rows: usize, pub shapes: usize, pub l_min: f64, pub l_max: f64,
    pub evals: u64, pub cache_hits: usize, pub guard_words: std::ops::Range<usize>, pub derive_s: f64, pub draw: Draw,
}
pub struct Report { pub kinds: Vec<KindReport>, pub ms: Vec<(&'static str, f64)> }

pub struct Compiled {
    pub modules: Vec<Module>, pub types: Vec<Ty>, pub tables: Tables, pub luts: Vec<eval::Lut>,
    pub drawn: Vec<(usize, String)>, pub meshes: Vec<gltf::Mesh>, pub compute: AuthoredCompute,
}

#[derive(Clone, Default)]
pub struct AuthoredCompute {
    standalone: bool, positions: Vec<usize>, labels: Vec<String>, pub bundle: loft_ir::Bundle, pub tables: BTreeMap<String, loft_ir::TableId>,
    pub determinism: BTreeMap<loft_ir::TableId, Determinism>, pub truth: BTreeMap<String, loft_ir::Verdict>,
    pub tiers: BTreeMap<String, Determinism>, producers: BTreeMap<loft_ir::TableId, Span>,
    pub(crate) execution: loft_ir::execution::Execution,
    pub(crate) view_overrides: BTreeMap<(loft_ir::PassId, loft_ir::TableId, bool), (u64, u64)>,
    pub(crate) dirty_table_names: Vec<(usize, String)>,
}

pub struct CpuQuery { pub trace: f32, pub visible: f32, pub material: [f32; 3], pub surf_p: [f32; 3], pub surf_n: [f32; 3] }

pub fn rot(r: &eval::Rigid, v: [f32; 3]) -> [f32; 3] { [0, 1, 2].map(|i| r.r[i][0] * v[0] + r.r[i][1] * v[1] + r.r[i][2] * v[2]) }
fn transform_point(r: &eval::Rigid, p: [f32; 3]) -> [f32; 3] { let p = rot(r, p); [0, 1, 2].map(|i| p[i] + r.t[i]) }
fn twin_light(n: [f32; 3]) -> [f32; 3] {
    let a = unit(TWIN_LIGHT);
    let t = unit([n[1] * a[2] - n[2] * a[1], n[2] * a[0] - n[0] * a[2], n[0] * a[1] - n[1] * a[0]]);
    [0, 1, 2].map(|i| n[i] * 0.5 + t[i] * 0.866_025_4)
}
fn v3<S: eval::Scalar>(x: [f32; 3]) -> Val<S> { Val::V(x.iter().map(|c| S::c(f64::from(*c))).collect(), 0.0) }
fn of_v3(v: Val<f32>) -> [f32; 3] { let Val::V(c, _) = v else { unreachable!("a vec3, got {v:?}") }; [c[0], c[1], c[2]] }

fn param_range<'a, T>(range: &'a RowRange, mut number: impl FnMut(&'a Expr) -> Result<f32, T>) -> Result<[f32; 2], T> {
    let (lo, hi) = (number(&range.lo)?, range.hi.as_ref().map_or(Ok(f32::MAX), number)?);
    Ok([if range.strict { lo.next_up() } else { lo }, hi])
}

fn reflect_params(prog: &Prog<'_>, types: &[Ty]) -> Res<Vec<(String, Option<[f32; 2]>)>> {
    let mut eval: Eval<f32> = Eval::new(prog, types, vec![], &[]);
    prog.continuous_params().map(|(name, decl)| Ok((name.to_owned(), decl.range.as_ref().map(|r| param_range(r, |e| as_f32(eval::concrete(&eval.module_expr(e)?, e.span)?, e.span))).transpose()?))).collect()
}

impl Compiled {
    pub fn prog(&self) -> Prog<'_> { Prog::index(&self.modules).expect("indexed once already") }

    pub fn cpu_query(&self, kind_id: usize, row: usize, p: [f32; 3], rd: [f32; 3]) -> Res<CpuQuery> {
        let (prog, (table, name)) = (self.prog(), &self.drawn[kind_id]);
        let (k, mut ev) = (prog.kinds[name.as_str()], Eval::<f32>::new(&prog, &self.types, self.tables.clone(), &[]));
        ev.luts = &self.luts;
        let pose = pose_field(k).map_or_else(|| eval::Rigid::yaw([0.0; 3], 0.0), |i| { let RowVal::X(pose) = self.tables[*table][row][i] else { unreachable!("checked pose") }; pose });
        let (to_local, me, sp) = (pose.inv(), Val::Row(*table, row), Span::default());
        let f32_of = |v: Val<f32>| { let Val::S(s) = v else { unreachable!("query returns f32, got {v:?}") }; s };
        let mut out = CpuQuery { trace: 0.0, visible: 0.0, material: [0.0; 3], surf_p: [0.0; 3], surf_n: [0.0; 3] };
        if name == "Mesh" && k.queries.is_empty() {
            let RowVal::U(asset) = self.tables[*table][row][1] else { unreachable!("checked asset") };
            let (mesh, n) = (&self.meshes[asset as usize], unit(rd));
            out.visible = mesh.hit(transform_point(&to_local, p), unit(rot(&to_local, rd)));
            let b = Val::Bsdf(vec![eval::Layer::Lobe(prog.linked(k.name.span, "ggx")?.into(), vec![v3(mesh.color), Val::S(mesh.roughness), Val::S(mesh.metal)])]);
            out.material = of_v3(ev.eval_bsdf(&b, &v3(n), &v3(n), &v3(twin_light(n)), sp)?);
            return Ok(out);
        }
        let (pl, nl, nw, uv) = match k.query(QueryKind::Surface) {
            Some(surf) => {
                let (u, v) = (Val::S(p[0]), Val::S(p[1]));
                let at = of_v3(ev.call_fn(surf, vec![me.clone(), u.clone(), v.clone()], sp)?);
                let (du, dv) = match k.proof {
                    GeometryProof::Required => {
                        let jvp = k.fns.iter().find(|f| f.name.name == "surface__jvp").expect("generated");
                        (of_v3(ev.call_fn(jvp, vec![me.clone(), u.clone(), v.clone(), Val::S(1.0), Val::S(0.0)], sp)?), of_v3(ev.call_fn(jvp, vec![me.clone(), u, v, Val::S(0.0), Val::S(1.0)], sp)?))
                    }
                    GeometryProof::Unproved(_) => {
                        let mut tap = |dx: f32, dy: f32| ev.call_fn(surf, vec![me.clone(), Val::S(p[0] + dx * FINITE_DIFF_STEP), Val::S(p[1] + dy * FINITE_DIFF_STEP)], sp).map(of_v3);
                        let [a, b, c, d] = [tap(-1., -1.)?, tap(1., -1.)?, tap(-1., 1.)?, tap(1., 1.)?];
                        ([0, 1, 2].map(|i| (b[i] - a[i]) + (d[i] - c[i])), [0, 1, 2].map(|i| (c[i] - a[i]) + (d[i] - b[i])))
                    }
                };
                let n = unit([du[1] * dv[2] - du[2] * dv[1], du[2] * dv[0] - du[0] * dv[2], du[0] * dv[1] - du[1] * dv[0]]);
                (out.surf_p, out.surf_n) = (transform_point(&pose, at), rot(&pose, n));
                (at, n, out.surf_n, Some([p[0], p[1]]))
            }
            None => {
                let (pl, dl) = (transform_point(&to_local, p), unit(rot(&to_local, rd)));
                out.trace = f32_of(ev.call_fn(k.query(QueryKind::Trace).expect("checked"), vec![me.clone(), v3(pl)], sp)?);
                if let Some(f) = k.query(QueryKind::Visible) { out.visible = f32_of(ev.call_fn(f, vec![me.clone(), v3(pl), v3(dl)], sp)?); }
                (pl, dl, unit(rd), None)
            }
        };
        let mut args = vec![me, v3(pl), v3(nl)];
        if let Some(uv) = uv { args.push(Val::V(uv.to_vec(), 0.0)); }
        let b = ev.call_fn(k.query(QueryKind::Material).expect("checked"), args, sp)?;
        let (lit, glow) = (of_v3(ev.eval_bsdf(&b, &v3(nw), &v3(nw), &v3(twin_light(nw)), sp)?), of_v3(ev.eval_bsdf(&b, &v3(nw), &v3(nw), &v3([0.0; 3]), sp)?));
        out.material = [0, 1, 2].map(|i| lit[i] + glow[i]);
        Ok(out)
    }
}

fn named_arg<'e>(pd: &'e PassDecl, name: &str) -> Option<&'e Expr> { pd.args.iter().find(|a| a.name.as_ref().is_some_and(|n| n.name == name)).map(|a| &a.value) }
fn arg<'e>(pd: &'e PassDecl, name: &str) -> Res<&'e Expr> { named_arg(pd, name).ok_or_else(|| Diag::new(Code::E520, pd.verb.span, format!("`{}` needs `{name}: ...`", pd.verb.name), format!("add `{name}: ...`"))) }

fn kinds_named<'a>(p: &Prog<'a>, name: &str) -> Option<Vec<&'a str>> {
    if p.schedule.is_some_and(|s| s.implicit) && matches!(name, "Drawables" | "Casters") {
        return Some(p.kind_order.iter().copied().filter(|k| { let kind = p.kinds[k]; (!kind.queries.is_empty() || *k == "Mesh") && (name == "Drawables" || pose_field(kind).is_some()) }).collect());
    }
    p.kinds.get_key_value(name).map(|(&kind, _)| vec![kind])
}

fn kind_args<'a, 'e>(p: &Prog<'a>, args: impl Iterator<Item = &'e Expr>) -> Res<Vec<&'a str>> {
    let mut kinds = vec![];
    for arg in args {
        let ExprKind::Name(name) = &arg.kind else { return fail(Code::E011, arg.span, "expected kind name", "name a declared drawable kind"); };
        kinds.extend(kinds_named(p, name).ok_or_else(|| Diag::new(Code::E011, arg.span, format!("unknown kind {name}"), "name a declared drawable kind"))?);
    }
    Ok(kinds)
}

fn fn_name_arg<'e>(p: &Prog, pd: &'e PassDecl, name: &str) -> Res<&'e str> {
    let e = arg(pd, name)?;
    let ExprKind::Name(n) = &e.kind else { return fail(Code::E011, e.span, format!("`{name}:` names a library fn"), "write the fn's name, e.g. `sky: sky_color`"); };
    if !p.fns.contains_key(n.as_str()) { return fail(Code::E011, e.span, format!("`{n}` is not declared or imported in this file"), format!("import it from the catalog module that lists it, e.g. `use stdlib::integrators::direct::{{{n}}}`")); }
    Ok(n)
}

fn require_schedule_fn(p: &Prog, types: &mut Vec<Ty>, name: &str, span: Span, (params, output): (&[Ty], Ty), help: &str) -> Res<()> {
    let (f, checker) = (p.fns[name], check::Ck::new(p, types));
    if f.comptime || !schedule_params(&checker, f)?.iter().map(Option::as_ref).eq(params.iter().map(Some)) || f.ret.as_ref().map(|ty| checker.resolve(ty, true)).transpose()? != Some(output) {
        return fail(Code::E003, span, format!("invalid schedule callback signature for {name}"), help);
    }
    Ok(())
}

fn schedule_params(checker: &check::Ck<'_, '_>, f: &FnDecl) -> Res<Vec<Option<Ty>>> { f.params.iter().map(|a| a.ty.as_ref().map(|ty| checker.resolve(ty, true)).transpose()).collect() }
fn as_v3(v: &RowVal, span: Span) -> Res<[f32; 3]> {
    if let RowVal::V(c) = v && let [x, y, z] = c.as_slice() { Ok([*x, *y, *z]) } else { fail(Code::E003, span, format!("expected a vec3, found {v:?}"), "pass vec3(x, y, z) or Pt[S](...)") }
}

/// Compile-time target profile controlling whether `tier requires(...)` groups stay fat or are pruned.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash, serde::Serialize, serde::Deserialize)]
pub enum BuildTarget {
    /// Emit one fat `.loftb` retaining every declared capability tier.
    #[default]
    Portable,
    /// Prune each `VariantGroup` to the best tier supported by the host features.
    Native,
    /// Prune strictly to baseline WebGPU (`features = empty`, 16 KiB shmem, 128 MiB storage binding).
    WebGpuBaseline,
    /// Prune to Apple M4 Metal profile (`F16 | SUBGROUPS | INT_ATOMICS | MULTI_DRAW_INDIRECT | RAY_QUERY`, 32 KiB shmem, 1 GiB storage binding).
    MetalM4,
    /// Prune to Vulkan RTX profile (`F16 | SUBGROUPS | FLOAT32_ATOMICS | COOP_MATRIX | RAY_QUERY | PACKED_INT8_DOT | INT_ATOMICS | MULTI_DRAW_INDIRECT | BINDLESS_TEXTURES`, 48 KiB shmem, 2 GiB storage binding).
    VulkanRtx,
}

impl BuildTarget {
    pub fn parse(s: &str) -> Option<Self> {
        match s {
            "portable" => Some(Self::Portable),
            "native" => Some(Self::Native),
            "webgpu-baseline" | "webgpu_baseline" => Some(Self::WebGpuBaseline),
            "metal-m4" | "metal_m4" => Some(Self::MetalM4),
            "vulkan-rtx" | "vulkan_rtx" => Some(Self::VulkanRtx),
            _ => None,
        }
    }

    pub const fn name(self) -> &'static str {
        match self {
            Self::Portable => "portable",
            Self::Native => "native",
            Self::WebGpuBaseline => "webgpu-baseline",
            Self::MetalM4 => "metal-m4",
            Self::VulkanRtx => "vulkan-rtx",
        }
    }

    pub const fn is_fat(self) -> bool {
        matches!(self, Self::Portable)
    }

    pub const fn profile_limits(self, host_features: loft_ir::GpuFeatures) -> (loft_ir::GpuFeatures, u32, u64) {
        use loft_ir::GpuFeatures as F;
        match self {
            Self::Portable => (host_features, u32::MAX, u64::MAX),
            Self::Native => (host_features, 64 * 1024, 512 * 1024 * 1024),
            Self::WebGpuBaseline => (
                F::empty(),
                loft_ir::execution::PORTABLE_MAX_WORKGROUP_STORAGE,
                loft_ir::execution::PORTABLE_MAX_STORAGE_BINDING,
            ),
            Self::MetalM4 => (
                F::from_bits_truncate(
                    F::F16.bits() | F::SUBGROUPS.bits() | F::INT_ATOMICS.bits()
                        | F::MULTI_DRAW_INDIRECT.bits() | F::RAY_QUERY.bits(),
                ),
                32 * 1024,
                1024 * 1024 * 1024,
            ),
            Self::VulkanRtx => (
                F::from_bits_truncate(
                    F::F16.bits() | F::SUBGROUPS.bits() | F::FLOAT32_ATOMICS.bits()
                        | F::COOP_MATRIX.bits() | F::RAY_QUERY.bits() | F::PACKED_INT8_DOT.bits()
                        | F::INT_ATOMICS.bits() | F::MULTI_DRAW_INDIRECT.bits() | F::BINDLESS_TEXTURES.bits(),
                ),
                48 * 1024,
                2 * 1024 * 1024 * 1024,
            ),
        }
    }
}

#[derive(Clone, Copy)]
pub struct CompileOptions<'a> {
    pub overrides: &'a [(String, f64)], pub samples: &'a [program::MotionSample], pub cache: &'a Path,
    pub aov: emit::Aov, pub features: loft_ir::GpuFeatures, pub target: BuildTarget, pub det_only: bool,
}
impl Default for CompileOptions<'_> {
    fn default() -> Self {
        Self {
            overrides: &[], samples: &[], cache: Path::new("target/loft_cache"),
            aov: emit::Aov::Beauty, features: loft_ir::GpuFeatures::empty(),
            target: BuildTarget::Portable, det_only: false,
        }
    }
}
impl<'a> CompileOptions<'a> {
    pub fn with_cache(mut self, cache: &'a Path) -> Self { self.cache = cache; self }
    pub fn with_aov(mut self, aov: emit::Aov) -> Self { self.aov = aov; self }
    pub fn with_features(mut self, features: loft_ir::GpuFeatures) -> Self { self.features = features; self }
    pub fn with_target(mut self, target: BuildTarget) -> Self { self.target = target; self }
    pub fn with_det_only(mut self, det_only: bool) -> Self { self.det_only = det_only; self }
}

pub fn compile_with(src: &Graph, opts: &CompileOptions<'_>) -> Res<(Program, Report, Compiled)> { pipeline::compile(src, opts) }
pub fn compile(src: &Graph, overrides: &[(String, f64)]) -> Res<(Program, Report, Compiled)> { compile_with(src, &CompileOptions { overrides, ..Default::default() }) }
pub fn compile_cached(src: &Graph, overrides: &[(String, f64)], cache: &Path) -> Res<(Program, Report, Compiled)> { compile_with(src, &CompileOptions { overrides, cache, ..Default::default() }) }
pub fn compile_snapshot(src: &Graph, overrides: &[(String, f64)], samples: &[program::MotionSample]) -> Res<(Program, Report, Compiled)> { compile_with(src, &CompileOptions { overrides, samples, ..Default::default() }) }
pub fn compile_snapshot_aov(src: &Graph, overrides: &[(String, f64)], samples: &[program::MotionSample], aov: emit::Aov) -> Res<(Program, Report, Compiled)> { compile_with(src, &CompileOptions { overrides, samples, aov, ..Default::default() }) }
pub fn compile_aov(src: &Graph, overrides: &[(String, f64)], aov: emit::Aov) -> Res<(Program, Report, Compiled)> { compile_with(src, &CompileOptions { overrides, aov, ..Default::default() }) }
pub fn compile_for_device(src: &Graph, overrides: &[(String, f64)], aov: emit::Aov, features: loft_ir::GpuFeatures) -> Res<(Program, Report, Compiled)> { compile_with(src, &CompileOptions { overrides, aov, features, ..Default::default() }) }
pub fn compile_for_target(src: &Graph, overrides: &[(String, f64)], target: BuildTarget, det_only: bool) -> Res<(Program, Report, Compiled)> { compile_with(src, &CompileOptions { overrides, target, det_only, ..Default::default() }) }

pub mod bake_tex;
pub mod program;
pub mod quant;
pub mod telemetry;
#[path = "bundle.rs"]
mod renderer_bundle;
pub mod bundle { pub use super::renderer_bundle::{Options, Prepared, SEGMENT_TILE_SIDE, lower, lower_program, lower_twin, parameters, replacement}; }
