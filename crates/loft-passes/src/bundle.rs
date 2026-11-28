//! Convert the existing lowered schedule to the pass-derived bundle ABI.
use crate::{
    AuthoredCompute, Compiled, motion,
    program::{AuthoredRun, DispatchRows, Draw, Extent, FrameView, Pass, Program},
    shader::{push_module, push_table},
};
use loft_ir::{*, execution::{self, Execution, Image, Initializer}, precision::{Precision, Resolved, Role}};
use naga::{AddressSpace, ShaderStage, StorageAccess, TypeInner, valid};
use std::collections::{BTreeMap, BTreeSet};

#[path = "bundle/segment_tiles.rs"]
mod segment_tiles;
pub use segment_tiles::SIDE as SEGMENT_TILE_SIDE;

type Result<T> = std::result::Result<T, String>;
type Resources = BTreeMap<Address, TableId>;
type Address = (u32, u32);
type Bindings = BTreeMap<(String, ShaderStage), Vec<(Address, PassBinding)>>;
type ShadowBounds = ([f32; 3], [f32; 3], u32);
const LOCKSTEP_PASSES: u32 = 1 << 30;

#[derive(Default)]
struct Builder {
    bundle: Bundle,
    bindings: Vec<Bindings>,
    baked_inputs: Resources,
    wave: u16,
}

/// Retarget `hdr` from `rgba16float` to `rgba32float` via a new type so baked `rgba16float` textures keep their format.
fn retarget_hdr(ir: &mut naga::Module) {
    for (_, g) in ir.global_variables.iter_mut() {
        if g.name.as_deref() != Some("hdr") { continue; }
        let TypeInner::Image { dim, arrayed, class: naga::ImageClass::Storage { format: naga::StorageFormat::Rgba16Float, access } } =
            ir.types[g.ty].inner else { continue };
        g.ty = ir.types.insert(naga::Type {
            name: None,
            inner: TypeInner::Image { dim, arrayed, class: naga::ImageClass::Storage { format: naga::StorageFormat::Rgba32Float, access } },
        }, naga::Span::UNDEFINED);
    }
}

fn shader(mut ir: naga::Module, name: &str, nonce: Option<u32>, draw_words: u32, hdr: ImageFormat) -> Result<(String, Bindings)> {
    if matches!(hdr, ImageFormat::Rgba32Float) { retarget_hdr(&mut ir); }
    if let Some(nonce) = nonce && let Some((_, c)) = ir.constants.iter().find(|(_, c)| c.name.as_deref() == Some("LOFT_NONCE")) {
        ir.global_expressions[c.init] = naga::Expression::Literal(naga::Literal::U32(nonce));
    }
    if let Some((_, v)) = ir.overrides.iter().find(|(_, v)| v.name.as_deref() == Some("loft_draw_words")) {
        let init = v.init.ok_or("missing cull stride override default")?;
        ir.global_expressions[init] = naga::Expression::Literal(naga::Literal::U32(draw_words));
    }
    let (mut slots, mut resources) = ([0; 4], Vec::new());
    for (handle, g) in ir.global_variables.iter_mut() {
        let Some(binding) = &mut g.binding else { continue };
        if binding.group == 0 { continue; }
        if g.space == AddressSpace::Uniform { g.space = AddressSpace::Storage { access: StorageAccess::LOAD }; }
        let access = if let AddressSpace::Storage { access } = g.space {
            if access == StorageAccess::LOAD { BindAccess::ReadStorage } else { BindAccess::ReadWriteStorage }
        } else if g.space != AddressSpace::Handle {
            return Err(format!("unsupported resource address space in {name}"));
        } else if matches!(ir.types[g.ty].inner, TypeInner::Sampler { .. }) {
            BindAccess::Sampler
        } else if let TypeInner::Image { class, .. } = ir.types[g.ty].inner {
            if matches!(class, naga::ImageClass::Storage { .. }) { BindAccess::StorageTex } else { BindAccess::SampledTex }
        } else if matches!(ir.types[g.ty].inner, TypeInner::BindingArray { .. }) {
            BindAccess::BindlessTexArray
        } else {
            return Err(format!("unsupported resource type in {name}"));
        };
        let (original, group) = ((binding.group, binding.binding), access.group());
        let slot = &mut slots[group as usize];
        (binding.group, binding.binding) = (u32::from(group), *slot);
        resources.push((handle, original, PassBinding { group, slot: *slot, resource: TableId(0), access }));
        *slot += 1;
    }
    let info = valid::Validator::new(valid::ValidationFlags::all(), valid::Capabilities::default())
        .validate(&ir).map_err(|e| format!("{name}: {e:?}"))?;
    let bindings = ir.entry_points.iter().enumerate().map(|(i, ep)| {
        let usage = info.get_entry_point(i);
        let used = resources.iter().filter(|(h, _, _)| !usage[*h].is_empty()).map(|(_, a, b)| (*a, *b)).collect();
        ((ep.name.clone(), ep.stage), used)
    }).collect();
    let code = naga::back::wgsl::write_string(&ir, &info, naga::back::wgsl::WriterFlags::empty())
        .map_err(|e| format!("{name}: {e}"))?;
    Ok((code, bindings))
}

/// An edited kind module is lowered like the original: its `hdr` store must match the bundle's radiance format.
pub fn replacement(source: &str, hdr: ImageFormat) -> Result<String> {
    let ir = naga::front::wgsl::parse_str(source).map_err(|e| e.emit_to_string(source))?;
    Ok(shader(ir, "replacement", None, 4, hdr)?.0)
}

impl Builder {
    fn new(program: &Program, nonce: Option<u32>, draw_words: u32, hdr: ImageFormat) -> Result<Self> {
        let mut b = Self::default();
        for (i, m) in program.modules.iter().enumerate() {
            // A template's declared images keep their exact formats, even for a global called `hdr`.
            let keep = program.passes.iter().any(|p| matches!(p, Pass::Authored(a)
                if a.module == i && !a.named_bindings.is_empty() && !a.bindings.iter().any(|(_, _, v)| *v == FrameView::HdrStore)));
            let (code, reflected) = shader(m.naga.clone(), &m.name, nonce, draw_words, if keep { ImageFormat::Rgba16Float } else { hdr })?;
            b.module(code, reflected);
        }
        Ok(b)
    }

    fn module(&mut self, code: String, bindings: Bindings) -> usize {
        let index = push_module(&mut self.bundle, code.into_bytes().into_boxed_slice());
        self.bindings.resize_with(index, Bindings::new);
        self.bindings.push(bindings);
        index
    }

    fn native_world(&mut self, program: &Program) -> Result<()> {
        let kind_modules: Vec<_> = program.kinds.iter().map(|k| k.module)
            .filter(|&id| program.modules[id].wgsl.contains("fn loft_tiled_node(") && program.modules[id].wgsl.contains("fn world_secondary("))
            .collect();
        if kind_modules.is_empty() || program.instances.is_empty() { return Ok(()); }
        let bounds = self.f32s(6, program.instances.iter().flat_map(|i| i.lo.into_iter().chain(i.hi)));
        self.baked_inputs.insert((3, u32::MAX), bounds);
        for index in kind_modules {
            let module = &mut self.bundle.modules[index];
            let code = std::str::from_utf8(&module.bytes).map_err(|e| e.to_string())?;
            let ir = naga::front::wgsl::parse_str(code).map_err(|e| e.emit_to_string(code))?;
            let slot = ir.global_variables.iter().filter_map(|(_, g)| g.binding)
                .filter(|b| b.group == 3).map(|b| b.binding + 1).max().unwrap_or(0);
            let start = code.find("fn world_secondary(").ok_or("missing World traversal entry")?;
            let end = start + code[start..].find("\n}").ok_or("missing World traversal body")? + 2;
            let mut query = include_str!("world_ray_query.wgsl").replace("RAY_QUERY_SLOT", &slot.to_string());
            let members = ir.types.iter().find_map(|(_, ty)| {
                if let TypeInner::Struct { members, .. } = &ty.inner && ty.name.as_deref() == Some("LoftRay") { Some(members) } else { None }
            }).filter(|m| m.len() == 4).ok_or("missing World ray type")?;
            for (member, key) in members.iter().zip(["RAY_ORIGIN", "RAY_DIRECTION", "RAY_NEAR", "RAY_FAR"]) {
                query = query.replace(key, member.name.as_deref().ok_or("unnamed World ray field")?);
            }
            let code = format!("enable wgpu_ray_query;\n{}{}{}", &code[..start], query, &code[end..]);
            let ir = naga::front::wgsl::parse_str(&code).map_err(|e| e.emit_to_string(&code))?;
            valid::Validator::new(valid::ValidationFlags::all(), valid::Capabilities::default() | valid::Capabilities::RAY_QUERY)
                .validate(&ir).map_err(|e| e.emit_to_string(&code))?;
            module.hash = *blake3::hash(code.as_bytes()).as_bytes();
            module.bytes = code.into_bytes().into_boxed_slice();
            self.bindings[index].get_mut(&("shade".into(), ShaderStage::Compute)).ok_or("missing tiled shade entry")?
                .push(((3, u32::MAX), PassBinding { group: 3, slot, resource: bounds, access: BindAccess::AccelerationStructure }));
        }
        Ok(())
    }

    fn next_wave(&mut self) -> Result<()> { self.wave = self.wave.checked_add(1).ok_or("too many pass waves")?; Ok(()) }
    fn next_pass_id(&self) -> PassId { PassId(self.bundle.passes.len() as u32) }
    fn table(&mut self, table: TableDecl) -> TableId { push_table(&mut self.bundle, table) }
    fn words(&mut self, stride: u32, words: impl IntoIterator<Item = u32>) -> TableId {
        let bytes: Box<[u8]> = words.into_iter().flat_map(u32::to_le_bytes).collect();
        self.table(motion::table(TableId(0), stride * 4, bytes.len() as u32 / (stride * 4), bytes))
    }
    fn f32s(&mut self, stride: u32, floats: impl IntoIterator<Item = f32>) -> TableId {
        self.words(stride, floats.into_iter().map(f32::to_bits))
    }
    fn empty(&mut self, stride: u32, capacity: u32, lifetime: TableLifetime) -> TableId {
        self.table(TableDecl { lifetime, ..motion::table(TableId(0), stride, capacity, Box::new([])) })
    }
    fn transient(&mut self, stride: u32, capacity: u32) -> TableId { self.empty(stride, capacity, TableLifetime::Transient) }
    fn external(&mut self) -> TableId { self.empty(4, 0, TableLifetime::External) }
    fn frame(&mut self, bytes: Vec<u8>) -> TableId {
        self.table(motion::table(TableId(0), bytes.len() as u32, 1, bytes.into_boxed_slice()))
    }
    fn texture(&mut self, format: ImageFormat, size: (u32, u32), samples: u8, clear: Option<[f64; 4]>) -> TableId {
        let table = self.external();
        self.bundle.resources.textures.push(TextureDecl { table, format, extent: [size.0, size.1, 1], samples, clear });
        table
    }

    fn pass(&mut self, run: PassRun, resources: &Resources) -> Result<()> {
        let index = self.bundle.passes.len().try_into().map_err(|_| "too many passes")?;
        let decl = self.decl(index, run, resources)?;
        self.bundle.passes.push(decl);
        Ok(())
    }

    /// A pass declaration with its entries' bindings resolved, not yet placed in the bundle.
    fn decl(&self, id: u32, run: PassRun, resources: &Resources) -> Result<PassDecl> {
        use ShaderStage::{Compute, Fragment, Vertex};
        let mut bindings = BTreeMap::new();
        let mut bind_entry = |module: ModuleId, name: &str, stage| -> Result<()> {
            let decl = self.bindings[module.0 as usize].get(&(name.to_owned(), stage))
                .ok_or_else(|| format!("module {} has no {stage:?} entry {name}", module.0))?;
            for (original, binding) in decl {
                let mut binding = *binding;
                binding.resource = resources.get(original).or_else(|| self.baked_inputs.get(original)).copied()
                    .ok_or_else(|| format!("entry {name} needs original binding {original:?}"))?;
                if bindings.insert((binding.group, binding.slot), binding).is_some_and(|b| b != binding) {
                    return Err(format!("entry {name} has incompatible bindings"));
                }
            }
            Ok(())
        };
        match &run {
            PassRun::Compute { module, entry, .. } | PassRun::ComputeFusedTicks { module, entry, .. }
            | PassRun::ComputeNonDetTicks { module, entry, .. } => bind_entry(*module, entry, Compute)?,
            PassRun::RenderBundle { draws, .. } => for draw in draws {
                bind_entry(draw.module, &draw.vertex_entry, Vertex)?;
                bind_entry(draw.module, &draw.fragment_entry, Fragment)?;
            },
            PassRun::PassLoop { .. } | PassRun::GenerateMips { .. } => {}
        }
        Ok(PassDecl { id: PassId(id), wave: self.wave, queue: QueueClass::Graphics, bindings: bindings.into_values().collect(), run })
    }

    fn compute(&mut self, module: usize, name: &str, dispatch: DispatchExtent, resources: &Resources) -> Result<()> {
        self.pass(PassRun::Compute { module: ModuleId(module as u32), entry: name.into(), dispatch }, resources)
    }

    fn draw(
        &mut self, module: usize, (vertex, fragment): (&str, &str), (args, offset_bytes, index): (TableId, u32, Option<TableId>),
        (colors, depth, msaa): (&[TableId], Option<TableId>, u8), resources: &Resources,
    ) -> Result<()> {
        self.pass(PassRun::RenderBundle {
            draws: Box::new([IndirectDraw {
                module: ModuleId(module as u32), vertex_entry: vertex.into(), fragment_entry: fragment.into(),
                args, offset_bytes, vertex: None, index,
            }]),
            color_targets: colors.iter().map(|&table| TargetDesc { table }).collect(),
            depth: depth.map(|table| DepthDesc { table, write: true }),
            msaa,
        }, resources)
    }
}

pub fn parameters(program: &Program, compiled: &Compiled) -> Result<Vec<ParamMeta>> {
    use crate::eval::{Eval, Val};
    let prog = compiled.prog();
    let names: Vec<_> = ["$sun", "$sky_zenith", "$sky_horizon"].into_iter()
        .chain(prog.continuous_params().map(|(name, _)| name)).collect();
    if program.params.len() != 4 * names.len() { return Err("compiler parameter layout changed".into()); }
    let mut eval = Eval::<f32>::new(&prog, &compiled.types, vec![], &[]);
    eval.luts = &compiled.luts;
    let mut number = |expr| {
        let v = match eval.expr(expr).map_err(|_| "cannot evaluate parameter range")? {
            Val::S(x) => x,
            Val::U(x) => x as f32,
            Val::I(x) => x as f32,
            Val::Void | Val::V(..) | Val::B(_) | Val::X(_) | Val::Row(..) | Val::MapRef(..) | Val::Bsdf(_) =>
                return Err("expected a scalar parameter range"),
        };
        if !v.is_finite() { return Err("non-finite parameter range"); }
        Ok(v)
    };
    names.into_iter().zip(program.params.as_chunks::<4>().0.iter().copied()).enumerate().map(|(i, (name, default))| {
        let range = prog.consts.get(name).and_then(|c| c.range.as_ref())
            .map(|r| crate::param_range(r, &mut number)).transpose()?
            .map(|[lo, hi]| ([lo, 0., 0., 0.], [hi, 0., 0., 0.]));
        Ok(ParamMeta {
            id: ParamId(i as u32), name: name.into(), ty: if i < 3 { IrTy::Vec4 } else { IrTy::F32 },
            offset_bytes: (i * 16) as u32, default, range,
        })
    }).collect()
}

/// Lower a checked program to the same bundle used by the standalone loader.
pub fn lower(
    program: &Program, compiled: &Compiled, size: (u32, u32), frame: impl Fn(bool, Option<ShadowBounds>) -> Vec<u8>,
) -> Result<Bundle> {
    let params = parameters(program, compiled)?;
    if compiled.compute.standalone && program.passes.is_empty() && program.dispatches.is_empty() {
        let mut bundle = compiled.compute.bundle.clone();
        bundle.params = params;
        compute_bakes(program, &compiled.compute.tables, &mut bundle)?;
        return Ok(bundle);
    }
    prepare(program, params, size, Options::default(), frame, &compiled.compute).map(|p| p.bundle)
}

#[derive(Default)]
pub struct Options {
    pub nonce: Option<u32>,
    pub overdraw: bool,
    pub picture_only: bool,
    pub hardware_ray_query: bool,
    pub segment_tiles: bool,
    pub precision: Precision,
    pub features: GpuFeatures,
}

pub struct Prepared {
    pub bundle: Bundle,
    pub visibility: TableId,
    pub depth: TableId,
    pub shadow: Option<ShadowBounds>,
    pub shadow_wave: Option<u16>,
    pub tiled_modules: BTreeSet<ModuleId>,
    pub precision: Resolved,
}

pub fn lower_program(
    program: &Program, params: Vec<ParamMeta>, size: (u32, u32), opts: Options,
    frame: impl Fn(bool, Option<ShadowBounds>) -> Vec<u8>,
) -> Result<Prepared> {
    prepare(program, params, size, opts, frame, &AuthoredCompute::default())
}

fn prepare(
    program: &Program, params: Vec<ParamMeta>, size: (u32, u32), opts: Options,
    frame: impl Fn(bool, Option<ShadowBounds>) -> Vec<u8>, compute: &AuthoredCompute,
) -> Result<Prepared> {
    let indexed = |k: &crate::program::KindTable| !opts.overdraw && program.modules[k.module].naga.entry_points.iter().any(|e| e.name == "vs_grid");
    let arg_words = if program.kinds.iter().any(indexed) { 5 } else { 4 };
    let precision = opts.precision.resolve(opts.features);
    let hdr_format = Role::Radiance.format(if opts.overdraw { Resolved::HalfStorage } else { precision });
    let mut b = Builder::new(program, opts.nonce, arg_words, hdr_format)?;
    b.bundle.params = params;
    if opts.hardware_ray_query && !opts.overdraw { b.native_world(program)?; }
    let (mut execution, mut kinds, mut bases, mut base) = (Execution::default(), Vec::new(), Vec::new(), 0);
    for (i, kind) in program.kinds.iter().enumerate() {
        let rows = b.table(motion::row_table(program, &DispatchRows::Drawable(i), TableId(0)).1);
        let kp = b.words(4, [i as u32, base, kind.n_rows, 0]);
        bases.push(base);
        base += kind.n_rows;
        b.bundle.rows.insert(KindId(i as u32), rows);
        kinds.push((rows, kp));
    }

    let luts = b.f32s(1, program.luts.iter().copied());
    let read_table = |b: &mut Builder, input: &DispatchRows| match input {
        DispatchRows::Drawable(i) => kinds[*i].0,
        DispatchRows::Table { .. } => b.table(motion::row_table(program, input, TableId(0)).1),
    };
    let bind_motion = |b: &mut Builder, step: &crate::program::Dispatch, mut rows: Option<TableId>, live: &[(&str, TableId)]| {
        use crate::program::DispatchResource as R;
        let res = step.bindings.iter().map(|binding| {
            let id = match binding.resource {
                R::Rows => *rows.get_or_insert_with(|| read_table(b, &step.input)),
                R::Luts => luts,
                R::Read(j) => {
                    let read = &step.reads[j as usize];
                    live.iter().find(|(n, _)| *n == read.kind.as_str()).map_or_else(|| read_table(b, &read.input), |&(_, r)| r)
                }
                r @ (R::Arguments | R::Results | R::Outbox | R::Previous) => {
                    let mut t = motion::motion_table(program, step, r);
                    if r != R::Arguments { t.lifetime = TableLifetime::Transient; }
                    b.table(t)
                }
            };
            ((binding.group, binding.slot), id)
        }).collect();
        (rows, res)
    };
    for step in program.dispatches.iter().filter(|s| !opts.picture_only && !s.lockstep) {
        let (rows, res) = bind_motion(&mut b, step, None, &[]);
        b.pass(motion::ticks_run(step.tier, ModuleId(step.module as u32), &step.entry, rows.ok_or("fixed-step rows are missing")?), &res)?;
        b.wave += 1;
    }
    let group: Vec<_> = program.dispatches.iter().filter(|s| s.lockstep).collect();
    if !group.is_empty() && !opts.picture_only {
        let live: Vec<_> = group.iter().map(|s| (s.input.view(&program.kinds).expect("validated dispatch").0, read_table(&mut b, &s.input))).collect();
        let mut body = vec![];
        for (step, &(_, rows)) in group.iter().zip(&live) {
            let (_, res) = bind_motion(&mut b, step, Some(rows), &live);
            let module = ModuleId(step.module as u32);
            for entry in step.reads.iter().any(|r| r.previous).then_some("snapshot").into_iter().chain([step.entry.as_str()]) {
                body.push(b.decl(LOCKSTEP_PASSES + body.len() as u32, motion::ticks_run(step.tier, module, entry, rows), &res)?);
            }
        }
        b.pass(PassRun::PassLoop { max_iters: loft_abi::AdvanceArgs::MAX_TICKS, cond_buf: None, body: body.into() }, &Resources::new())?;
        b.wave += 1;
    }

    let count = program.kinds.len() as u32;
    let instances = b.words(8, program.instances.iter().flat_map(|i| [
        i.lo[0].to_bits(), i.lo[1].to_bits(), i.lo[2].to_bits(), i.kind,
        i.hi[0].to_bits(), i.hi[1].to_bits(), i.hi[2].to_bits(), i.row,
    ]).chain(program.instances.is_empty().then_some([0; 8]).into_iter().flatten()));
    let bases = b.words(1, bases);
    let mut args_buf = |shadows| b.words(arg_words, program.kinds.iter().flat_map(|k|
        [k.draw.vertices(), if shadows { k.n_rows } else { 0 }, 0, 0, 0].into_iter().take(arg_words as usize)));
    let (draw_args, shadow_args) = (args_buf(false), args_buf(true));
    let shade_args = b.words(3, (0..count).flat_map(|_| [0, 1, 1]));
    let present_args = b.words(4, [3, 1, 0, 0]);
    let visible = b.transient(4, base);
    let all_rows = b.words(1, program.kinds.iter().flat_map(|k| 0..k.n_rows));
    let tiles = b.transient(4, count * size.0.div_ceil(8) * size.1.div_ceil(8));
    let (empty, far) = (Some([f64::from(u32::MAX), 0., 0., 0.]), Some([1., 0., 0., 0.]));
    let vis = b.texture(Role::Integer.format(precision), size, 1, empty);
    let depth = b.texture(Role::Depth.format(precision), size, 1, far);
    let side = program.shadow_size.max(1);
    let shadow = b.texture(Role::Depth.format(precision), (side, side), 1, far);
    let shadow_vis = b.texture(Role::Integer.format(precision), (side, side), 1, empty);
    let sampler = b.external();
    b.bundle.resources.comparison_samplers.push(sampler);
    let hdr = b.texture(hdr_format, size, 1, opts.overdraw.then_some([0.; 4]));
    let target = b.external();
    let shadow_bounds = program.passes.iter().find_map(|p| {
        let Pass::Shadow(ids) = p else { return None };
        let (mut lo, mut hi) = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3]);
        for i in program.instances.iter().filter(|i| ids.contains(&i.kind)) {
            for a in 0..3 { lo[a] = lo[a].min(i.lo[a]); hi[a] = hi[a].max(i.hi[a]); }
        }
        Some((lo, hi, side))
    });
    let main = b.frame(frame(false, shadow_bounds));
    let alternate = shadow_bounds.map(|_| b.frame(frame(true, shadow_bounds)));
    let (mut variants, mut grid_data) = (Vec::new(), BTreeMap::new());
    for (k, kind) in program.kinds.iter().enumerate().filter(|(_, k)| indexed(k)) {
        let Draw::Surface { nu, nv } = kind.draw else { return Err("indexed draw needs a parametric surface".into()); };
        let index = b.words(1, (0..nu * nv).flat_map(|c| (0..6).map(move |q|
            (c / nu + ((0x34_u32 >> q) & 1)) * (nu + 1) + c % nu + ((0x16_u32 >> q) & 1))));
        grid_data.insert(k, index);
    }

    let mut bakes: Vec<_> = program.bakes.iter().collect();
    bakes.sort_by_key(|bake| &bake.name);
    if !bakes.is_empty() { let s = b.external(); b.baked_inputs.insert((3, 2), s); }
    let (mut images, mut named) = (BTreeMap::new(), BTreeMap::new());
    for (slot, bake) in (3..).zip(bakes) {
        let texture = b.transient(4, 0);
        b.baked_inputs.insert((3, slot), texture);
        named.insert(bake.name.as_str(), texture);
        execution.initializers.push(append_bake(&mut b.bundle, bake, texture, &mut b.wave)?);
    }
    for pass in &program.passes {
        let Pass::Authored(pass) = pass else { continue };
        for (name, decl) in &pass.targets {
            if images.contains_key(name.as_str()) { continue; }
            let [x, y] = target_size(name, decl.extent, size)?;
            let id = b.texture(decl.format, (x, y), decl.samples, matches!(decl.format, ImageFormat::Depth32Float).then_some([1., 0., 0., 0.]));
            images.insert(name.as_str(), ([x, y], decl.samples, decl.format));
            named.insert(name.as_str(), id);
        }
    }
    let layout_base = b.bundle.struct_layouts.len() as u32;
    for pass in &program.passes {
        let Pass::Authored(pass) = pass else { continue };
        for (_, _, name) in &pass.named_bindings {
            if named.contains_key(name.as_str()) { continue; }
            let src = compute.tables.get(name).ok_or_else(|| format!("missing authored table `{name}`"))?;
            let mut table = compute.bundle.tables.iter().find(|t| t.id == *src).cloned()
                .ok_or_else(|| format!("missing allocation for table `{name}`"))?;
            if let ElemFormat::Struct(index) = &mut table.format { *index += layout_base; }
            named.insert(name.as_str(), b.table(table));
        }
    }
    let mut authored = compute.append_to(&mut b.bundle, &named).peekable();
    let mut present = Resources::from([((1, 0), hdr), ((1, 1), vis)]);
    let spectral = program.path.as_ref().is_some_and(|p| matches!(p.integrator, crate::emit::paths::Integrator::Spectral));
    if let Some(path) = &program.path {
        for (symbol, data) in path_words(program, path)? { present.insert(symbol, b.words(1, data)); }
        if spectral {
            if !program.passes.iter().any(|p| matches!(p, Pass::Path(_))) { return Err("a path-traced program has a path pass".into()); }
            let bins = b.transient(4, 4 * 128 * 128);
            present.insert((2, 5), bins);
            b.bundle.resources.resets.push(bins);
        }
    }
    b.bundle.resources.resets.extend([draw_args, shade_args]);

    let mut tile_lists: BTreeMap<usize, segment_tiles::TileList> = BTreeMap::new();
    for position in 0..=program.passes.len() {
        while authored.peek().is_some_and(|(slot, _)| *slot == position) {
            let (_, mut pass) = authored.next().expect("peeked authored pass");
            (pass.id, pass.wave) = (b.next_pass_id(), b.wave);
            b.bundle.passes.push(pass);
            b.next_wave()?;
        }
        let Some(pass) = program.passes.get(position) else { break };
        match pass {
            Pass::Authored(a) => {
                let res: Resources = a.bindings.iter().map(|&(g, s, v)| ((g, s), match v {
                    FrameView::Instances => instances, FrameView::KindBases => bases, FrameView::DrawArgs => draw_args,
                    FrameView::Visible => visible, FrameView::Visibility => vis, FrameView::HdrStore | FrameView::HdrSample => hdr,
                    FrameView::ShadeArgs => shade_args, FrameView::Tiles => tiles,
                })).chain(a.named_bindings.iter().map(|(g, s, n)| ((*g, *s), named[n.as_str()]))).collect();
                match &a.run {
                    AuthoredRun::Compute { entry, extent } => {
                        let groups = match extent {
                            Extent::Groups(g) => *g,
                            Extent::Instances { width } => [(program.instances.len() as u32).div_ceil(*width), 1, 1],
                            Extent::Pixels { tile } => [size.0.div_ceil(tile[0]), size.1.div_ceil(tile[1]), 1],
                            Extent::Target { name, tile } => {
                                let ([x, y], _, _) = images[name.as_str()];
                                [x.div_ceil(tile[0]), y.div_ceil(tile[1]), 1]
                            }
                        };
                        b.compute(a.module, entry, DispatchExtent::Fixed(groups), &res)?;
                    }
                    AuthoredRun::FullScreen { vertex, fragment, targets } => {
                        let (mut colors, mut depth, mut shape) = (vec![], None, None);
                        if let Some(targets) = targets {
                            for name in targets.colors.iter().chain(&targets.depth) {
                                let (id, extent, samples, format) = if name == "Swapchain" { (target, [size.0, size.1], 1, None) } else {
                                    let (extent, samples, format) = images[name.as_str()];
                                    (named[name.as_str()], extent, samples, Some(format))
                                };
                                if shape.replace((extent, samples)).is_some_and(|old| old != (extent, samples)) {
                                    return Err(format!("pass `{}` has attachments with different extents or sample counts", a.label));
                                }
                                match format {
                                    Some(ImageFormat::Depth32Float) => depth = Some(id),
                                    Some(ImageFormat::Rg32Uint) if targets.raster.is_some_and(|(_, bl)| bl != execution::BlendMode::Opaque) =>
                                        return Err(format!("pass `{}` blends into integer target `{name}`", a.label)),
                                    Some(ImageFormat::Rg32Uint | ImageFormat::Rgba16Float | ImageFormat::Rgba32Float) | None => colors.push(id),
                                }
                            }
                            if let Some((cull, blend)) = targets.raster {
                                execution.raster.push(execution::RasterState { pass: b.next_pass_id(), cull, blend });
                            }
                        } else { colors.push(target); }
                        b.draw(a.module, (vertex, fragment), (present_args, 0, None), (&colors, depth, shape.map_or(1, |(_, s)| s)), &res)?;
                    }
                }
            }
            Pass::Vis(ids) | Pass::Shadow(ids) | Pass::Shade(ids) => for &id in ids {
                let k = id as usize;
                let (rows, kp) = kinds[k];
                let mut res = Resources::from([((1, 0), rows), ((1, 2), kp), ((1, 3), luts)]);
                for (j, &r) in program.kinds[k].reads.iter().enumerate() { res.insert((1, 4 + j as u32), kinds[r as usize].0); }
                if (matches!(pass, Pass::Vis(_) | Pass::Shadow(_)) || opts.overdraw) && matches!(program.kinds[k].draw, Draw::Analytic | Draw::Traced) {
                    b.bundle.resources.cull_front.push(b.next_pass_id());
                }
                let (index, offset) = (grid_data.get(&k).copied(), id * arg_words * 4);
                let vs = if index.is_some() { "vs_grid" } else { "vs" };
                match pass {
                    Pass::Vis(_) | Pass::Shadow(_) => {
                        let (list, args, offset, color, depth) = if matches!(pass, Pass::Shadow(_)) {
                            variants.push((b.next_pass_id(), alternate.ok_or("missing alternate frame")?));
                            (all_rows, shadow_args, offset, shadow_vis, shadow)
                        } else {
                            let (list, args, offset) = tile_lists.get(&k).map_or((visible, draw_args, offset), |t| (t.rows, t.args, 0));
                            (list, args, offset, vis, depth)
                        };
                        res.insert((1, 1), list);
                        b.draw(program.kinds[k].module, (vs, "fs"), (args, offset, index), (&[color], Some(depth), 1), &res)?;
                    }
                    Pass::Shade(_) if opts.overdraw => {
                        res.insert((1, 1), visible);
                        execution.additive.push(b.next_pass_id());
                        b.draw(program.kinds[k].module, ("vs", "fs_overdraw"), (draw_args, offset, None), (&[hdr], None, 1), &res)?;
                    }
                    Pass::Shade(_) => {
                        res.extend([((1, 1), visible), ((2, 0), vis), ((2, 1), hdr), ((2, 2), tiles), ((2, 3), shadow), ((2, 4), sampler)]);
                        b.compute(program.kinds[k].module, "shade", DispatchExtent::Indirect { buf: shade_args, offset_bytes: id * 12 }, &res)?;
                    }
                    Pass::Authored(_) | Pass::Path(_) => unreachable!(),
                }
            },
            Pass::Path(module) => {
                if spectral { b.compute(*module, "photons", DispatchExtent::Fixed([1024, 1, 1]), &present)?; b.next_wave()?; }
                b.draw(*module, ("vs_present", "fs_present"), (present_args, 0, None), (&[target], None, 1), &present)?;
            }
        }
        if opts.segment_tiles && b.wave == 0 {
            tile_lists = segment_tiles::prepare(&mut b, program, size, &kinds, visible, draw_args, arg_words)?;
        }
        b.next_wave()?;
    }
    if authored.next().is_some() { return Err("authored compute position is outside the frame schedule".into()); }
    let shadow_wave = variants.first().map(|(id, _)| b.bundle.passes[id.0 as usize].wave);
    b.bundle.resources.frame = Some(FrameData { main, variants, time_offset: 140 });
    let tables = &b.bundle.tables;
    execution.ranges = b.bundle.passes.iter().flat_map(|p| p.bindings.iter().filter_map(move |bi| match bi.access {
        BindAccess::ReadStorage | BindAccess::ReadWriteStorage => {
            let t = &tables[bi.resource.0 as usize];
            Some(execution::BufferView { pass: p.id, group: bi.group, slot: bi.slot, offset: 0,
                size: (u64::from(t.capacity) * u64::from(t.stride_bytes)).max(4) })
        }
        BindAccess::SampledTex | BindAccess::StorageTex | BindAccess::BindlessTexArray | BindAccess::Sampler
        | BindAccess::AccelerationStructure => None,
    })).collect();
    b.bundle.tables.extend(execution.table());
    let tiled_modules = tile_lists.keys().map(|&k| ModuleId(program.kinds[k].module as u32)).collect();
    Ok(Prepared { bundle: b.bundle, visibility: vis, depth, shadow: shadow_bounds, shadow_wave, tiled_modules, precision })
}

fn target_size(name: &str, extent: loft_parse::ast::TargetExtent, size: (u32, u32)) -> Result<[u32; 2]> {
    match extent {
        loft_parse::ast::TargetExtent::Fixed(w, h) => Ok([w, h]),
        loft_parse::ast::TargetExtent::View(scale) => {
            let dims = [size.0, size.1].map(|s| (f64::from(s) * scale).ceil());
            if dims.iter().any(|s| !(1.0..=f64::from(u32::MAX)).contains(s)) {
                return Err(format!("target `{name}` has an out-of-range scaled view extent"));
            }
            Ok(dims.map(|s| s as u32))
        }
    }
}

fn append_bake(bundle: &mut Bundle, bake: &crate::bake_tex::Bake, texture: TableId, wave: &mut u16) -> Result<Initializer> {
    let mut passes = bake.passes(texture, PassId(bundle.passes.len() as u32));
    let ids = passes.iter().map(|p| p.id).collect();
    for p in &mut passes { p.wave = *wave; *wave = wave.checked_add(1).ok_or("too many pass waves")?; }
    bundle.passes.extend(passes);
    use crate::bake_tex::{Clock, TexDim};
    let dimension = match bake.dim { TexDim::D2(..) => execution::Dimension::Plane, TexDim::D3(..) => execution::Dimension::Volume, TexDim::Cube(_) => execution::Dimension::Cube };
    let clock = match &bake.clock { Clock::Load => execution::Clock::Load, Clock::Dirty(w) => execution::Clock::Dirty(w.clone()) };
    Ok(Initializer { name: bake.name.clone(), passes: ids, clock,
        image: Some(Image { table: texture, dimension, extent: bake.size(), levels: bake.mip_count(), format: bake.storage()? }) })
}

fn compute_bakes(program: &Program, tables: &BTreeMap<String, TableId>, bundle: &mut Bundle) -> Result<()> {
    let mut execution = Execution::default();
    let mut wave = bundle.passes.last().map_or(Ok(0), |p| p.wave.checked_add(1).ok_or("too many pass waves"))?;
    for bake in &program.bakes {
        let Some(&texture) = tables.get(&bake.name) else { continue };
        bundle.tables.iter_mut().find(|t| t.id == texture).ok_or("unknown compute bake image")?.lifetime = TableLifetime::Transient;
        let orig = &program.modules[bake.module];
        let (code, _) = shader(orig.naga.clone(), &orig.name, None, 4, ImageFormat::Rgba16Float)?;
        let mut bake = bake.clone();
        bake.module = push_module(bundle, code.into_bytes().into_boxed_slice());
        execution.initializers.push(append_bake(bundle, &bake, texture, &mut wave)?);
    }
    bundle.tables.extend(execution.table());
    Ok(())
}

fn append_bvh(nodes: &mut Vec<u32>, leaves: &mut Vec<u32>, tree: &loft_eval::bvh::Bvh2) -> Result<u32> {
    let node_base = u32::try_from(nodes.len() / 8).map_err(|_| "World BVH node address overflow")?;
    let leaf_base = u32::try_from(leaves.len() / 2).map_err(|_| "World BVH leaf address overflow")?;
    let root = if tree.nodes().is_empty() { 0 } else { node_base.checked_add(1).ok_or("World root overflow")? };
    for n in tree.nodes() {
        nodes.extend(n.lo.map(f32::to_bits));
        nodes.push(n.left_or_first.checked_add(if n.count == 0 { node_base } else { leaf_base }).ok_or("World BVH offset overflow")?);
        nodes.extend(n.hi.map(f32::to_bits));
        nodes.push(n.count);
    }
    leaves.extend(tree.leaves().iter().flat_map(|r| [r.kind_id, r.row_id]));
    Ok(root)
}

fn path_words(program: &Program, path: &crate::emit::paths::PathTrace) -> Result<[(Address, Vec<u32>); 5]> {
    let (mut words, mut nodes, mut leaves) = (vec![0u32; 1 + 2 * program.kinds.len()], Vec::new(), Vec::new());
    let word = |n: usize| u32::try_from(n).map_err(|_| "World arena exceeds its word address range");
    let media_count = word(path.media.len())?;
    let mut world_data = vec![word(path.worlds.len())?, media_count];
    for world in &path.worlds {
        let insts: Vec<_> = program.instances.iter().filter(|r| world.kinds.contains(&r.kind)).copied().collect();
        let tree = loft_eval::bvh::Bvh2::build(&insts).map_err(|e| format!("invalid world BVH: {e:?}"))?;
        world_data.extend([append_bvh(&mut nodes, &mut leaves, &tree)?, if world.media { media_count } else { 0 }]);
    }
    world_data.extend(path.media.as_flattened().as_flattened().iter().map(|v| v.to_bits()));
    for (i, k) in program.kinds.iter().enumerate() {
        (words[1 + i * 2], words[2 + i * 2]) = (word(words.len())?, k.stride);
        words.extend(k.rows.iter().map(|v| v.to_bits()));
    }
    words[0] = word(words.len())?;
    words.extend(world_data);
    if nodes.is_empty() { nodes.resize(8, 0); }
    if leaves.is_empty() { leaves.resize(2, 0); }
    Ok([
        ((2, 0), words), ((2, 1), nodes), ((2, 4), leaves),
        ((2, 2), program.luts.iter().map(|v| v.to_bits()).collect()),
        ((2, 3), path.lamps.as_flattened().as_flattened().iter().map(|v| v.to_bits()).collect()),
    ])
}

/// Declare the compiler's GPU twin with the same fixed frame ABI and pass-derived groups.
pub fn lower_twin(
    ir: naga::Module, lut: &[f32], kind: [u32; 4], rows_bytes: u64,
    params: Vec<ParamMeta>, frame: Vec<u8>, samples: &[f32],
) -> Result<(Bundle, TableId, TableId)> {
    if !samples.len().is_multiple_of(8) || samples.is_empty() { return Err("invalid twin sample extent".into()); }
    let count = u32::try_from(samples.len() / 8).map_err(|_| "too many twin samples")?;
    let (code, bindings) = shader(ir, "twin", None, 4, ImageFormat::Rgba16Float)?;
    let mut b = Builder::default();
    b.module(code, bindings);
    b.bundle.params = params;
    let rows = b.empty(4, u32::try_from(rows_bytes / 4).map_err(|_| "twin row extent")?, TableLifetime::External);
    let (luts, kp, input, output, frame) = (
        b.f32s(1, lut.iter().copied()), b.words(4, kind), b.f32s(8, samples.iter().copied()),
        b.transient(64, count), b.frame(frame),
    );
    b.bundle.resources.frame = Some(FrameData { main: frame, variants: vec![], time_offset: 140 });
    b.compute(0, "twin", DispatchExtent::Fixed([count.div_ceil(64), 1, 1]),
        &Resources::from([((1, 0), rows), ((1, 3), luts), ((1, 2), kp), ((3, 0), input), ((3, 1), output)]))?;
    Ok((b.bundle, rows, output))
}
