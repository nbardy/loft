//! Convert the existing lowered schedule to the pass-derived bundle ABI.
use crate::{AuthoredCompute, Compiled, motion, program::{AuthoredRun, DispatchRows, Draw, Extent, FrameView, Pass, Program, abi}, shader::{push_module, push_table}};
use loft_ir::{*, execution::{self, Execution, Image, Initializer}, precision::{Precision, Resolved, Role}};
use naga::{AddressSpace, ShaderStage, StorageAccess, TypeInner, valid};
use std::collections::{BTreeMap, BTreeSet};

#[path = "bundle/segment_tiles.rs"]
mod segment_tiles;
pub use segment_tiles::SIDE as SEGMENT_TILE_SIDE;

type Result<T> = std::result::Result<T, String>;
type Address = (u32, u32);
type Resources = BTreeMap<Address, TableId>;
struct Entry { wgsl: String, resources: Vec<(Address, PassBinding)> }
type Bindings = BTreeMap<(String, ShaderStage), Entry>;
type ShadowBounds = ([f32; 3], [f32; 3], u32);
const FRAME_TIME_OFFSET: u32 = 140;

#[derive(Default)]
struct Builder { bundle: Bundle, bindings: Vec<Bindings>, baked_inputs: Resources, wave: u16, next_pass: u32 }

fn passes(decls: &[PassDecl]) -> impl Iterator<Item = &PassDecl> {
    let mut stack = vec![decls.iter()];
    std::iter::from_fn(move || loop {
        if let Some(pass) = stack.last_mut()?.next() {
            if let PassRun::PassLoop { body, .. } = &pass.run { stack.push(body.iter()); }
            return Some(pass);
        }
        stack.pop();
    })
}

pub(super) fn assign_pass(pass: &mut PassDecl, next: &mut u32, wave: u16) {
    (pass.id, pass.wave) = (PassId(*next), wave);
    *next += 1;
    if let PassRun::PassLoop { body, .. } = &mut pass.run {
        for child in body.iter_mut() { assign_pass(child, next, wave); }
    }
}

pub(super) fn after_pass(pass: &PassDecl) -> u32 {
    if let PassRun::PassLoop { body, .. } = &pass.run && let Some(last) = body.last() {
        after_pass(last)
    } else { pass.id.0 + 1 }
}

pub(super) fn repeat_pass(max_iters: u32, body: Vec<PassDecl>) -> PassDecl {
    PassDecl { id: PassId(0), wave: 0, queue: QueueClass::Graphics, bindings: Box::new([]),
        run: PassRun::PassLoop { max_iters, cond_buf: None, body: body.into() } }
}

fn retarget_hdr(ir: &mut naga::Module) {
    for (_, g) in ir.global_variables.iter_mut() {
        if g.name.as_deref() != Some("hdr") { continue; }
        let TypeInner::Image { dim, arrayed, class: naga::ImageClass::Storage { format: naga::StorageFormat::Rgba16Float, access } } = ir.types[g.ty].inner else { continue };
        g.ty = ir.types.insert(naga::Type { name: None, inner: TypeInner::Image { dim, arrayed, class: naga::ImageClass::Storage { format: naga::StorageFormat::Rgba32Float, access } } }, naga::Span::UNDEFINED);
    }
}

fn shader(mut ir: naga::Module, name: &str, nonce: Option<u32>, draw_words: u32, hdr: ImageFormat) -> Result<(String, Bindings)> {
    if matches!(hdr, ImageFormat::Rgba32Float) { retarget_hdr(&mut ir); }
    if let Some(nonce) = nonce && let Some((_, c)) = ir.constants.iter().find(|(_, c)| c.name.as_deref() == Some("LOFT_NONCE")) { ir.global_expressions[c.init] = naga::Expression::Literal(naga::Literal::U32(nonce)); }
    if let Some((_, v)) = ir.overrides.iter().find(|(_, v)| v.name.as_deref() == Some("loft_draw_words")) { ir.global_expressions[v.init.ok_or("missing cull stride override default")?] = naga::Expression::Literal(naga::Literal::U32(draw_words)); }
    let (mut slots, mut resources) = ([0; 4], Vec::new());
    for (handle, g) in ir.global_variables.iter_mut() {
        let Some(binding) = &mut g.binding else { continue };
        if binding.group == 0 { continue; }
        if g.space == AddressSpace::Uniform { g.space = AddressSpace::Storage { access: StorageAccess::LOAD }; }
        let access = if let AddressSpace::Storage { access } = g.space { if access == StorageAccess::LOAD { BindAccess::ReadStorage } else { BindAccess::ReadWriteStorage } }
            else if g.space != AddressSpace::Handle { return Err(format!("unsupported resource address space in {name}")); }
            else if matches!(ir.types[g.ty].inner, TypeInner::Sampler { .. }) { BindAccess::Sampler }
            else if let TypeInner::Image { class, .. } = ir.types[g.ty].inner { if matches!(class, naga::ImageClass::Storage { .. }) { BindAccess::StorageTex } else { BindAccess::SampledTex } }
            else if matches!(ir.types[g.ty].inner, TypeInner::BindingArray { .. }) { BindAccess::BindlessTexArray }
            else if matches!(ir.types[g.ty].inner, TypeInner::AccelerationStructure { .. }) { BindAccess::AccelerationStructure }
            else { return Err(format!("unsupported resource type in {name}")); };
        let (original, group) = ((binding.group, binding.binding), access.group());
        let slot = &mut slots[group as usize];
        (binding.group, binding.binding) = (u32::from(group), *slot);
        resources.push((handle, original, PassBinding { group, slot: *slot, resource: TableId(0), access }));
        *slot += 1;
    }
    let mut caps = valid::Capabilities::default();
    if resources.iter().any(|(_, _, b)| b.access == BindAccess::AccelerationStructure) { caps |= valid::Capabilities::RAY_QUERY; }
    let info = valid::Validator::new(valid::ValidationFlags::all(), caps).validate(&ir).map_err(|e| format!("{name}: {e:?}"))?;
    let bindings = ir.entry_points.iter().zip(crate::shader::wgsl_entries(&ir)).enumerate().map(|(i, (ep, wgsl))| {
        let usage = info.get_entry_point(i);
        let resources = resources.iter().filter(|(h, _, _)| !usage[*h].is_empty()).map(|(_, a, b)| (*a, *b)).collect();
        ((ep.name.clone(), ep.stage), Entry { wgsl, resources })
    }).collect();
    Ok((naga::back::wgsl::write_string(&ir, &info, naga::back::wgsl::WriterFlags::empty()).map_err(|e| format!("{name}: {e}"))?, bindings))
}

pub fn replacement(source: &str, hdr: ImageFormat) -> Result<String> {
    Ok(shader(naga::front::wgsl::parse_str(source).map_err(|e| e.emit_to_string(source))?, "replacement", None, 4, hdr)?.0)
}

impl Builder {
    fn new(program: &Program, nonce: Option<u32>, draw_words: u32, hdr: ImageFormat) -> Result<Self> {
        let mut b = Self::default();
        for (i, m) in program.modules.iter().enumerate() {
            let keep = program.passes.iter().any(|p| matches!(p, Pass::Authored(a) if a.module == i && !a.named_bindings.is_empty() && !a.bindings.iter().any(|(_, _, v)| *v == FrameView::HdrStore)));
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
        let kind_modules: Vec<_> = program.kinds.iter().map(|k| k.module).filter(|&id| program.modules[id].wgsl.contains("fn loft_tiled_node(") && program.modules[id].wgsl.contains("fn world_secondary(")).collect();
        if kind_modules.is_empty() || program.instances.is_empty() { return Ok(()); }
        let bounds = self.f32s(6, program.instances.iter().flat_map(|i| i.lo.into_iter().chain(i.hi)));
        self.baked_inputs.insert((3, u32::MAX), bounds);
        for index in kind_modules {
            let module = &mut self.bundle.modules[index];
            let code = std::str::from_utf8(&module.bytes).map_err(|e| e.to_string())?;
            let ir = naga::front::wgsl::parse_str(code).map_err(|e| e.emit_to_string(code))?;
            let slot = ir.global_variables.iter().filter_map(|(_, g)| g.binding).filter(|b| b.group == 3).map(|b| b.binding + 1).max().unwrap_or(0);
            let start = code.find("fn world_secondary(").ok_or("missing World traversal entry")?;
            let end = start + code[start..].find("\n}").ok_or("missing World traversal body")? + 2;
            let mut query = include_str!("world_ray_query.wgsl").replace("RAY_QUERY_SLOT", &slot.to_string());
            let members = ir.types.iter().find_map(|(_, ty)| if let TypeInner::Struct { members, .. } = &ty.inner && ty.name.as_deref() == Some("LoftRay") { Some(members) } else { None }).filter(|m| m.len() == 4).ok_or("missing World ray type")?;
            for (member, key) in members.iter().zip(["RAY_ORIGIN", "RAY_DIRECTION", "RAY_NEAR", "RAY_FAR"]) { query = query.replace(key, member.name.as_deref().ok_or("unnamed World ray field")?); }
            let code = format!("enable wgpu_ray_query;\n{}{}{}", &code[..start], query, &code[end..]);
            let ir = naga::front::wgsl::parse_str(&code).map_err(|e| e.emit_to_string(&code))?;
            valid::Validator::new(valid::ValidationFlags::all(), valid::Capabilities::default() | valid::Capabilities::RAY_QUERY).validate(&ir).map_err(|e| e.emit_to_string(&code))?;
            (module.hash, module.bytes) = (*blake3::hash(code.as_bytes()).as_bytes(), code.into_bytes().into_boxed_slice());
            self.bindings[index].get_mut(&("shade".into(), ShaderStage::Compute)).ok_or("missing tiled shade entry")?.resources
                .push(((3, u32::MAX), PassBinding { group: 3, slot, resource: bounds, access: BindAccess::AccelerationStructure }));
        }
        Ok(())
    }

    fn next_wave(&mut self) -> Result<()> { self.wave = self.wave.checked_add(1).ok_or("too many pass waves")?; Ok(()) }
    fn next_pass_id(&self) -> PassId { PassId(self.next_pass) }
    fn table(&mut self, table: TableDecl) -> TableId { push_table(&mut self.bundle, table) }
    fn words(&mut self, stride: u32, words: impl IntoIterator<Item = u32>) -> TableId {
        let bytes: Box<[u8]> = words.into_iter().flat_map(u32::to_le_bytes).collect();
        self.table(motion::table(TableId(0), stride * 4, bytes.len() as u32 / (stride * 4), bytes))
    }
    fn f32s(&mut self, stride: u32, floats: impl IntoIterator<Item = f32>) -> TableId { self.words(stride, floats.into_iter().map(f32::to_bits)) }
    fn empty(&mut self, stride: u32, capacity: u32, lifetime: TableLifetime) -> TableId { self.table(TableDecl { lifetime, ..motion::table(TableId(0), stride, capacity, Box::new([])) }) }
    fn transient(&mut self, stride: u32, capacity: u32) -> TableId { self.empty(stride, capacity, TableLifetime::Transient) }
    fn external(&mut self) -> TableId { self.empty(4, 0, TableLifetime::External) }
    fn frame(&mut self, bytes: Vec<u8>) -> TableId { self.table(motion::table(TableId(0), bytes.len() as u32, 1, bytes.into_boxed_slice())) }
    fn texture(&mut self, format: ImageFormat, size: (u32, u32), samples: u8, clear: Option<[f64; 4]>) -> TableId {
        let table = self.external();
        self.bundle.resources.textures.push(TextureDecl { table, format, extent: [size.0, size.1, 1], samples, clear });
        table
    }

    fn pass(&mut self, run: PassRun, resources: &Resources) -> Result<()> {
        let decl = self.decl(run, resources)?;
        self.push(decl);
        Ok(())
    }

    fn push(&mut self, mut pass: PassDecl) {
        assign_pass(&mut pass, &mut self.next_pass, self.wave);
        self.bundle.passes.push(pass);
    }

    fn decl(&self, mut run: PassRun, resources: &Resources) -> Result<PassDecl> {
        use ShaderStage::{Compute, Fragment, Vertex};
        let mut bindings = BTreeMap::new();
        let mut bind_entry = |module: ModuleId, name: &mut String, stage| -> Result<()> {
            let entry = self.bindings[module.0 as usize].get(&(name.clone(), stage)).ok_or_else(|| format!("module {} has no {stage:?} entry {name}", module.0))?;
            for (original, binding) in &entry.resources {
                let mut binding = *binding;
                binding.resource = resources.get(original).or_else(|| self.baked_inputs.get(original)).copied().ok_or_else(|| format!("entry {name} needs original binding {original:?}"))?;
                if bindings.insert((binding.group, binding.slot), binding).is_some_and(|b| b != binding) { return Err(format!("entry {name} has incompatible bindings")); }
            }
            name.clone_from(&entry.wgsl);
            Ok(())
        };
        match &mut run {
            PassRun::Compute { module, entry, .. } | PassRun::ComputeFusedTicks { module, entry, .. } | PassRun::ComputeNonDetTicks { module, entry, .. } => bind_entry(*module, entry, Compute)?,
            PassRun::RenderBundle { draws, .. } => for d in draws { bind_entry(d.module, &mut d.vertex_entry, Vertex)?; bind_entry(d.module, &mut d.fragment_entry, Fragment)?; },
            PassRun::PassLoop { .. } | PassRun::GenerateMips { .. } => {}
        }
        Ok(PassDecl { id: PassId(0), wave: self.wave, queue: QueueClass::Graphics, bindings: bindings.into_values().collect(), run })
    }

    fn compute(&mut self, module: usize, name: &str, dispatch: DispatchExtent, resources: &Resources) -> Result<()> {
        self.pass(PassRun::Compute { module: ModuleId(module as u32), entry: name.into(), dispatch }, resources)
    }

    fn draw(&mut self, module: usize, (vertex, fragment): (&str, &str), (args, offset_bytes, index): (TableId, u32, Option<TableId>), (colors, depth, msaa): (&[TableId], Option<TableId>, u8), resources: &Resources) -> Result<()> {
        self.pass(PassRun::RenderBundle {
            draws: Box::new([IndirectDraw { module: ModuleId(module as u32), vertex_entry: vertex.into(), fragment_entry: fragment.into(), args, offset_bytes, vertex: None, index }]),
            color_targets: colors.iter().map(|&table| TargetDesc { table }).collect(),
            depth: depth.map(|table| DepthDesc { table, write: true }), msaa,
        }, resources)
    }
}

pub fn parameters(program: &Program, compiled: &Compiled) -> Result<Vec<ParamMeta>> {
    use crate::eval::{Eval, Val};
    let prog = compiled.prog();
    let names: Vec<_> = ["$sun", "$sky_zenith", "$sky_horizon"].into_iter().chain(prog.continuous_params().map(|(n, _)| n)).collect();
    if program.params.len() != 4 * names.len() { return Err("compiler parameter layout changed".into()); }
    let mut eval = Eval::<f32>::new(&prog, &compiled.types, vec![], &[]);
    eval.luts = &compiled.luts;
    let mut number = |expr| {
        let v = match eval.expr(expr).map_err(|_| "cannot evaluate parameter range")? {
            Val::S(x) => x, Val::U(x) => x as f32, Val::I(x) => x as f32,
            Val::Void | Val::V(..) | Val::B(_) | Val::X(_) | Val::Row(..) | Val::MapRef(..) | Val::Bsdf(_) => return Err("expected a scalar parameter range"),
        };
        v.is_finite().then_some(v).ok_or("non-finite parameter range")
    };
    names.into_iter().zip(program.params.as_chunks::<4>().0.iter().copied()).enumerate().map(|(i, (name, default))| {
        let range = prog.consts.get(name).and_then(|c| c.range.as_ref()).map(|r| crate::param_range(r, &mut number)).transpose()?.map(|[lo, hi]| ([lo, 0., 0., 0.], [hi, 0., 0., 0.]));
        Ok(ParamMeta { id: ParamId(i as u32), name: name.into(), ty: if i < 3 { IrTy::Vec4 } else { IrTy::F32 }, offset_bytes: (i * 16) as u32, default, range })
    }).collect()
}

pub fn lower(program: &Program, compiled: &Compiled, size: (u32, u32), frame: impl Fn(bool, Option<ShadowBounds>) -> Vec<u8>) -> Result<Bundle> {
    let params = parameters(program, compiled)?;
    prepare(program, params, size, Options::default(), frame, &compiled.compute).map(|p| p.bundle)
}

#[derive(Default)]
pub struct Options {
    pub nonce: Option<u32>, pub overdraw: bool, pub picture_only: bool, pub hardware_ray_query: bool,
    pub segment_tiles: bool, pub precision: Precision, pub features: GpuFeatures,
}

pub struct Prepared {
    pub bundle: Bundle, pub planes: Option<[TableId; 2]>, pub shadow: Option<ShadowBounds>,
    pub shadow_wave: Option<u16>, pub tiled_modules: BTreeSet<ModuleId>, pub precision: Resolved,
    pub named_tables: BTreeMap<String, TableId>, pub pass_waves: Vec<(String, u16, bool)>,
}

pub fn lower_program(program: &Program, params: Vec<ParamMeta>, size: (u32, u32), opts: Options, frame: impl Fn(bool, Option<ShadowBounds>) -> Vec<u8>) -> Result<Prepared> {
    prepare(program, params, size, opts, frame, &program.compute)
}

fn prepare(program: &Program, params: Vec<ParamMeta>, size: (u32, u32), opts: Options, frame: impl Fn(bool, Option<ShadowBounds>) -> Vec<u8>, compute: &AuthoredCompute) -> Result<Prepared> {
    let precision = opts.precision.resolve(opts.features);
    if compute.standalone && program.passes.is_empty() && program.dispatches.is_empty() {
        let mut bundle = compute.bundle.clone();
        bundle.params = params;
        let bundle = compute_bakes(program, &compute.tables, bundle)?;
        let pass_waves = compute.bundle.passes.iter().zip(&compute.labels).map(|(p, n)| (n.clone(), p.wave, false)).collect();
        return Ok(Prepared { bundle, planes: None, shadow: None, shadow_wave: None, tiled_modules: BTreeSet::new(), precision, named_tables: compute.tables.clone(), pass_waves });
    }
    let indexed = |k: &crate::program::KindTable| !opts.overdraw && program.modules[k.module].naga.entry_points.iter().any(|e| e.name == "vs_grid");
    let arg_words = if program.kinds.iter().any(indexed) { 5 } else { 4 };
    let hdr_format = Role::Radiance.format(if opts.overdraw { Resolved::HalfStorage } else { precision });
    let mut b = Builder::new(program, opts.nonce, arg_words, hdr_format)?;
    b.bundle.params = params;
    if opts.hardware_ray_query && !opts.overdraw { b.native_world(program)?; }
    let (mut execution, mut bases, mut total_rows) = (Execution::default(), Vec::new(), 0);
    let kinds: Vec<_> = program.kind_words().map(|words @ [id, start, count, _]| {
        let rows = b.table(motion::row_table(program, &DispatchRows::Drawable(id as usize), TableId(0)).1);
        b.bundle.rows.insert(KindId(id), rows);
        bases.push(start);
        total_rows = start + count;
        (rows, b.words(4, words))
    }).collect();
    let luts = b.f32s(1, program.luts.iter().copied());
    let read_table = |b: &mut Builder, input: &DispatchRows| match input { DispatchRows::Drawable(i) => kinds[*i].0, DispatchRows::Table { .. } => b.table(motion::row_table(program, input, TableId(0)).1) };
    let bind_motion = |b: &mut Builder, step: &crate::program::Dispatch, mut rows: Option<TableId>, live: &[(&str, TableId)]| {
        use crate::program::DispatchResource as R;
        let res = step.bindings.iter().map(|bi| ((bi.group, bi.slot), motion::shared_resource(step, bi.resource, rows, luts, live).unwrap_or_else(|| match bi.resource {
            R::Rows => *rows.insert(read_table(b, &step.input)),
            R::Read(j) => read_table(b, &step.reads[j as usize].input),
            R::Arguments | R::Results | R::Outbox | R::Previous => { let mut t = motion::motion_table(program, step, bi.resource); if bi.resource != R::Arguments { t.lifetime = TableLifetime::Transient; } b.table(t) }
            R::Luts => unreachable!("the frame always has a LUT table"),
        }))).collect();
        (rows, res)
    };
    for step in program.dispatches.iter().filter(|s| !opts.picture_only && !s.lockstep) {
        let (rows, res) = bind_motion(&mut b, step, None, &[]);
        b.pass(motion::ticks_run(step.tier, ModuleId(step.module as u32), &step.entry, rows.ok_or("fixed-step rows are missing")?), &res)?;
        b.next_wave()?;
    }
    let group: Vec<_> = program.dispatches.iter().filter(|s| s.lockstep).collect();
    if !group.is_empty() && !opts.picture_only {
        let live: Vec<_> = group.iter().map(|s| (s.input.view(&program.kinds).expect("validated dispatch").0, read_table(&mut b, &s.input))).collect();
        let mut body = vec![];
        for (step, &(_, rows)) in group.iter().zip(&live) {
            let (_, res) = bind_motion(&mut b, step, Some(rows), &live);
            for entry in motion::snapshot_entry(step).into_iter().chain([step.entry.as_str()]) {
                body.push(b.decl(motion::ticks_run(step.tier, ModuleId(step.module as u32), entry, rows), &res)?);
            }
        }
        b.pass(motion::loop_run(body), &Resources::new())?;
        b.next_wave()?;
    }

    let (count, side, empty, far) = (program.kinds.len() as u32, program.shadow_size.max(1), Some([f64::from(u32::MAX), 0., 0., 0.]), Some([1., 0., 0., 0.]));
    let instances = b.words(8, program.instances.iter().flat_map(|i| [i.lo[0].to_bits(), i.lo[1].to_bits(), i.lo[2].to_bits(), i.kind, i.hi[0].to_bits(), i.hi[1].to_bits(), i.hi[2].to_bits(), i.row]).chain(program.instances.is_empty().then_some([0; 8]).into_iter().flatten()));
    let bases = b.words(1, bases);
    let mut args_buf = |shadows| b.words(arg_words, program.kinds.iter().flat_map(|k| [k.draw.vertices(), if shadows { k.n_rows } else { 0 }, 0, 0, 0].into_iter().take(arg_words as usize)));
    let (draw_args, shadow_args) = (args_buf(false), args_buf(true));
    let (shade_args, present_args) = (b.words(3, (0..count).flat_map(|_| [0, 1, 1])), b.words(4, [3, 1, 0, 0]));
    let (visible, all_rows, tiles) = (b.transient(4, total_rows), b.words(1, program.kinds.iter().flat_map(|k| 0..k.n_rows)), b.transient(4, count * size.0.div_ceil(crate::program::abi::TILE) * size.1.div_ceil(crate::program::abi::TILE)));
    let (vis, depth, shadow, shadow_vis) = (b.texture(Role::Integer.format(precision), size, 1, empty), b.texture(Role::Depth.format(precision), size, 1, far), b.texture(Role::Depth.format(precision), (side, side), 1, far), b.texture(Role::Integer.format(precision), (side, side), 1, empty));
    let (sampler, hdr, target) = (b.external(), b.texture(hdr_format, size, 1, opts.overdraw.then_some([0.; 4])), b.external());
    b.bundle.resources.comparison_samplers.push(sampler);
    let shadow_bounds = program.passes.iter().find_map(|p| {
        let Pass::Shadow(ids) = p else { return None };
        let (mut lo, mut hi) = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3]);
        for i in program.instances.iter().filter(|i| ids.contains(&i.kind)) { for a in 0..3 { lo[a] = lo[a].min(i.lo[a]); hi[a] = hi[a].max(i.hi[a]); } }
        Some((lo, hi, side))
    });
    let (main, alternate, mut variants, mut grid_data) = (b.frame(frame(false, shadow_bounds)), shadow_bounds.map(|_| b.frame(frame(true, shadow_bounds))), Vec::new(), BTreeMap::new());
    for (k, kind) in program.kinds.iter().enumerate().filter(|(_, k)| indexed(k)) {
        let Draw::Surface { nu, nv } = kind.draw else { return Err("indexed draw needs a parametric surface".into()); };
        grid_data.insert(k, b.words(1, (0..nu * nv).flat_map(|c| (0..6).map(move |q| (c / nu + ((0x34_u32 >> q) & 1)) * (nu + 1) + c % nu + ((0x16_u32 >> q) & 1)))));
    }

    let mut bakes: Vec<_> = program.bakes.iter().collect();
    bakes.sort_by_key(|bake| &bake.name);
    if !bakes.is_empty() { let s = b.external(); b.baked_inputs.insert((3, 2), s); }
    let (mut images, mut named) = (BTreeMap::new(), BTreeMap::new());
    for (slot, bake) in (3..).zip(bakes) {
        let texture = b.transient(4, 0);
        b.baked_inputs.insert((3, slot), texture);
        named.insert(bake.name.as_str(), texture);
        execution.initializers.push(append_bake(&mut b, bake, texture)?);
    }
    let authored_passes = || program.passes.iter().filter_map(|p| if let Pass::Authored(a) = p { Some(a) } else { None });
    for pass in authored_passes() {
        for (name, decl) in &pass.targets {
            if images.contains_key(name.as_str()) { continue; }
            let [x, y] = target_size(name, decl.extent, size)?;
            // The first use sets the load contract. Pair opaque color with its fresh depth:
            // derivatives at a moving silhouette must never read normals from the preceding frame.
            let clear = match (decl.format, &pass.run) {
                (ImageFormat::Depth32Float, _) => Some([1., 0., 0., 0.]),
                (_, AuthoredRun::FullScreen { targets: Some(t), .. }) if t.depth.is_some()
                    && t.colors.contains(name) && t.raster.is_none_or(|(_, b)| b == execution::BlendMode::Opaque)
                    => Some([0.; 4]),
                _ => None,
            };
            let id = b.texture(decl.format, (x, y), decl.samples, clear);
            images.insert(name.as_str(), ([x, y], decl.samples, decl.format));
            named.insert(name.as_str(), id);
        }
    }
    let layout_base = b.bundle.struct_layouts.len() as u32;
    for pass in authored_passes() {
        for (_, _, name) in &pass.named_bindings {
            if named.contains_key(name.as_str()) { continue; }
            if let Some(input) = compute.inputs.get(name) {
                let table = b.external();
                if let crate::frame_pass::Input::Sampler { repeat } = input {
                    execution.samplers.push(execution::SamplerSpec { table, nearest: false, repeat: *repeat });
                }
                named.insert(name.as_str(), table);
                continue;
            }
            let src = compute.tables.get(name).ok_or_else(|| format!("missing authored table `{name}`"))?;
            let mut table = compute.bundle.tables.iter().find(|t| t.id == *src).cloned().ok_or_else(|| format!("missing allocation for table `{name}`"))?;
            if let ElemFormat::Struct(index) = &mut table.format { *index += layout_base; }
            named.insert(name.as_str(), b.table(table));
        }
    }
    let mut named_tables: BTreeMap<String, TableId> = named.iter().map(|(k, v)| ((*k).to_owned(), *v)).collect();
    if !opts.picture_only {
        for (i, k) in program.kinds.iter().enumerate() {
            let Some(module) = program.module_named(&format!("{}.bounds", k.name)) else { continue };
            let (rows, kp) = kinds[i];
            let mut res = Resources::from([((2, 0), rows), ((2, 1), instances), ((1, 2), kp), ((1, 3), luts)]);
            for (j, &r) in k.reads.iter().enumerate() { res.insert((1, 4 + j as u32), kinds[r as usize].0); }
            let entry = &program.modules[module].naga.entry_points[0].name;
            if entry == "refresh_rigid" { res.insert((1, 0), read_table(&mut b, &DispatchRows::Drawable(i))); }
            let n = if entry == "refresh_grid" { k.n_rows } else { k.n_rows.div_ceil(64) };
            b.compute(module, entry, DispatchExtent::Fixed([n.min(65535), n.div_ceil(65535), 1]), &res)?;
            b.next_wave()?;
        }
    }
    let fitted = if let (false, Some(module), Some(_)) = (opts.picture_only, program.module_named("loft.frame_bounds"), alternate) {
        let mask = program.passes.iter().filter_map(|p| if let Pass::Shadow(ids) = p { Some(ids) } else { None }).flatten().fold(0u32, |mask, &k| mask | (1 << k));
        let (fit_main, fit_alt) = (b.frame(vec![0; abi::FRAME_BYTES as usize]), b.frame(vec![0; abi::FRAME_BYTES as usize]));
        let res = Resources::from([((1, 0), instances), ((1, 1), b.words(1, [mask, side])), ((2, 0), fit_main), ((2, 1), fit_alt)]);
        b.compute(module, "fit", DispatchExtent::Fixed([1, 1, 1]), &res)?;
        b.next_wave()?;
        Some((b.next_pass_id(), fit_main, fit_alt))
    } else { None };
    let (mut authored, mut present) = (compute.append_to(&mut b.bundle, &named, &mut named_tables).peekable(), Resources::from([((1, 0), hdr), ((1, 1), vis)]));
    let spectral = program.path.as_ref().is_some_and(|p| matches!(p.integrator, crate::emit::paths::Integrator::Spectral));
    if let Some(path) = &program.path {
        present.extend(path_inputs(&mut b, program, path)?);
        if spectral {
            if !program.passes.iter().any(|p| matches!(p, Pass::Path(_))) { return Err("a path-traced program has a path pass".into()); }
            let bins = b.transient(4, 4 * 128 * 128);
            present.insert((2, 5), bins);
            b.bundle.resources.resets.push(bins);
        }
    }
    b.bundle.resources.resets.extend([draw_args, shade_args]);

    let mut tile_lists: BTreeMap<usize, segment_tiles::TileList> = BTreeMap::new();
    let mut pass_waves = Vec::new();
    for position in 0..=program.passes.len() {
        while authored.peek().is_some_and(|(slot, _, _)| *slot == position) {
            let (_, label, pass) = authored.next().expect("peeked authored pass");
            pass_waves.push((label.to_owned(), b.wave, false));
            b.push(pass);
            b.next_wave()?;
        }
        let Some(pass) = program.passes.get(position) else { break };
        pass_waves.push(match pass {
            Pass::Authored(a) => (a.label.clone(), b.wave, matches!(&a.run, AuthoredRun::FullScreen { .. } | AuthoredRun::Compute { extent: Extent::Pixels { .. } | Extent::Target { .. }, .. })),
            Pass::Vis(_) => ("Vis".into(), b.wave, true), Pass::Shadow(_) => ("Shadow".into(), b.wave, true), Pass::Shade(_) => ("Shade".into(), b.wave, true), Pass::Path(_) => ("Path".into(), b.wave, true),
        });
        match pass {
            Pass::Authored(a) => {
                let res: Resources = a.bindings.iter().map(|&(g, s, v)| ((g, s), match v {
                    FrameView::Instances => instances, FrameView::KindBases => bases, FrameView::DrawArgs => draw_args, FrameView::Visible => visible,
                    FrameView::Visibility => vis, FrameView::HdrStore | FrameView::HdrSample => hdr, FrameView::ShadeArgs => shade_args, FrameView::Tiles => tiles,
                    FrameView::ShadowMap => shadow, FrameView::ShadowSampler => sampler,
                })).chain(a.named_bindings.iter().map(|(g, s, n)| ((*g, *s), named[n.as_str()]))).collect();
                match &a.run {
                    AuthoredRun::Compute { entry, extent } => {
                        let groups = match extent {
                            Extent::Groups(g) => *g,
                            Extent::Instances { width } => [(program.instances.len() as u32).div_ceil(*width), 1, 1],
                            Extent::Pixels { tile } => [size.0.div_ceil(tile[0]), size.1.div_ceil(tile[1]), 1],
                            Extent::Target { name, tile } => { let ([x, y], _, _) = images[name.as_str()]; [x.div_ceil(tile[0]), y.div_ceil(tile[1]), 1] }
                        };
                        if a.repeat == 1 { b.compute(a.module, entry, DispatchExtent::Fixed(groups), &res)?; }
                        else {
                            let inner = b.decl(PassRun::Compute { module: ModuleId(a.module as u32), entry: entry.clone(), dispatch: DispatchExtent::Fixed(groups) }, &res)?;
                            b.push(repeat_pass(a.repeat, vec![inner]));
                        }
                    }
                    AuthoredRun::FullScreen { vertex, fragment, targets } => {
                        let (mut colors, mut depth_att, mut shape, mut shadow_pass) = (vec![], None, None, false);
                        let mut draw_args_buf = present_args;
                        if let Some(targets) = targets {
                            if let Some(v) = targets.vertices { draw_args_buf = b.words(4, [v, 1, 0, 0]); }
                            for name in targets.colors.iter().chain(&targets.depth) {
                                let (id, extent, samples, format) = match name.as_str() {
                                    "Swapchain" => (target, [size.0, size.1], 1, None),
                                    "ColorHdr" => (hdr, [size.0, size.1], 1, Some(hdr_format)),
                                    "Vis64" => (vis, [size.0, size.1], 1, Some(Role::Integer.format(precision))),
                                    "DepthBuf" => (depth, [size.0, size.1], 1, Some(Role::Depth.format(precision))),
                                    "ShadowMap" => { shadow_pass = true; (shadow, [side, side], 1, Some(Role::Depth.format(precision))) }
                                    _ => { let (e, s, f) = images[name.as_str()]; (named[name.as_str()], e, s, Some(f)) }
                                };
                                if shape.replace((extent, samples)).is_some_and(|old| old != (extent, samples)) { return Err(format!("pass `{}` has attachments with different extents or sample counts", a.label)); }
                                match format {
                                    Some(ImageFormat::Depth32Float) => depth_att = Some(id),
                                    Some(ImageFormat::Rg32Uint) if targets.raster.is_some_and(|(_, bl)| bl != execution::BlendMode::Opaque) => return Err(format!("pass `{}` blends into integer target `{name}`", a.label)),
                                    Some(ImageFormat::Rg32Uint | ImageFormat::Rgba16Float | ImageFormat::Rgba32Float) | None => colors.push(id),
                                }
                            }
                            if shadow_pass { variants.push((b.next_pass_id(), alternate.ok_or("missing alternate frame")?)); }
                            if let Some((cull, blend)) = targets.raster { execution.raster.push(execution::RasterState { pass: b.next_pass_id(), cull, blend }); }
                        } else { colors.push(target); }
                        b.draw(a.module, (vertex, fragment), (draw_args_buf, 0, None), (&colors, depth_att, shape.map_or(1, |(_, s)| s)), &res)?;
                    }
                }
            }
            Pass::Vis(ids) | Pass::Shadow(ids) | Pass::Shade(ids) => for &id in ids {
                let (k, (rows, kp)) = (id as usize, kinds[id as usize]);
                let mut res = Resources::from([((1, 0), rows), ((1, 2), kp), ((1, 3), luts)]);
                for (j, &r) in program.kinds[k].reads.iter().enumerate() { res.insert((1, 4 + j as u32), kinds[r as usize].0); }
                if (matches!(pass, Pass::Vis(_) | Pass::Shadow(_)) || opts.overdraw) && matches!(program.kinds[k].draw, Draw::Analytic | Draw::Traced) { b.bundle.resources.cull_front.push(b.next_pass_id()); }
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
                    Pass::Shade(_) if opts.overdraw => { res.insert((1, 1), visible); execution.additive.push(b.next_pass_id()); b.draw(program.kinds[k].module, ("vs", "fs_overdraw"), (draw_args, offset, None), (&[hdr], None, 1), &res)?; }
                    Pass::Shade(_) => { res.extend([((1, 1), visible), ((2, 0), vis), ((2, 1), hdr), ((2, 2), tiles), ((2, 3), shadow), ((2, 4), sampler), ((2, 5), depth)]); b.compute(program.kinds[k].module, "shade", DispatchExtent::Indirect { buf: shade_args, offset_bytes: id * 12 }, &res)?; }
                    Pass::Authored(_) | Pass::Path(_) => unreachable!(),
                }
            },
            Pass::Path(module) => {
                if spectral { b.compute(*module, "photons", DispatchExtent::Fixed([1024, 1, 1]), &present)?; b.next_wave()?; pass_waves.push(("Path".into(), b.wave, true)); }
                b.draw(*module, ("vs_present", "fs_present"), (present_args, 0, None), (&[target], None, 1), &present)?;
            }
        }
        if opts.segment_tiles && b.wave == 0 { tile_lists = segment_tiles::prepare(&mut b, program, size, &kinds, visible, draw_args, arg_words)?; }
        b.next_wave()?;
    }
    if authored.next().is_some() { return Err("authored compute position is outside the frame schedule".into()); }
    let shadow_wave = variants.first().and_then(|(id, _)| b.bundle.passes.iter().find(|p| p.id == *id)).map(|p| p.wave);
    if let Some((first, fit_main, fit_alt)) = fitted {
        let sun: BTreeSet<_> = variants.iter().map(|(id, _)| *id).collect();
        variants = passes(&b.bundle.passes).filter(|p| p.id.0 >= first.0).map(|p| (p.id, if sun.contains(&p.id) { fit_alt } else { fit_main })).collect();
    }
    b.bundle.resources.frame = Some(FrameData { main, variants, time_offset: FRAME_TIME_OFFSET });
    execution.ranges = buffer_ranges(&b.bundle);
    b.bundle.tables.extend(execution.table());
    let tiled_modules = tile_lists.keys().map(|&k| ModuleId(program.kinds[k].module as u32)).collect();
    Ok(Prepared { bundle: b.bundle, planes: Some([vis, depth]), shadow: shadow_bounds, shadow_wave, tiled_modules, precision, named_tables, pass_waves })
}

fn buffer_ranges(bundle: &Bundle) -> Vec<execution::BufferView> {
    let tables = &bundle.tables;
    passes(&bundle.passes).flat_map(|p| p.bindings.iter().filter_map(move |bi| match bi.access {
        BindAccess::ReadStorage | BindAccess::ReadWriteStorage => { let t = &tables[bi.resource.0 as usize]; Some(execution::BufferView { pass: p.id, group: bi.group, slot: bi.slot, offset: 0, size: (u64::from(t.capacity) * u64::from(t.stride_bytes)).max(4) }) }
        BindAccess::SampledTex | BindAccess::StorageTex | BindAccess::BindlessTexArray | BindAccess::Sampler | BindAccess::AccelerationStructure => None,
    })).collect()
}

fn target_size(name: &str, extent: loft_parse::ast::TargetExtent, size: (u32, u32)) -> Result<[u32; 2]> {
    match extent {
        loft_parse::ast::TargetExtent::Fixed(w, h) => Ok([w, h]),
        loft_parse::ast::TargetExtent::View(scale) => {
            let dims = [size.0, size.1].map(|s| (f64::from(s) * scale).ceil());
            if dims.iter().any(|s| !(1.0..=f64::from(u32::MAX)).contains(s)) { return Err(format!("target `{name}` has an out-of-range scaled view extent")); }
            Ok(dims.map(|s| s as u32))
        }
    }
}

fn append_bake(b: &mut Builder, bake: &crate::bake_tex::Bake, texture: TableId) -> Result<Initializer> {
    use crate::bake_tex::{Clock, TexDim};
    let mut ids = Vec::new();
    for pass in bake.passes(texture, b.next_pass_id()) {
        ids.push(b.next_pass_id());
        b.push(pass);
        b.next_wave()?;
    }
    let dimension = match bake.dim { TexDim::D2(..) => execution::Dimension::Plane, TexDim::D3(..) => execution::Dimension::Volume, TexDim::Cube(_) => execution::Dimension::Cube };
    let clock = match &bake.clock { Clock::Load => execution::Clock::Load, Clock::Dirty(w) => execution::Clock::Dirty(w.clone()) };
    Ok(Initializer { name: bake.name.clone(), passes: ids, clock, image: Some(Image { table: texture, dimension, extent: bake.size(), levels: bake.mip_count(), format: bake.storage()? }) })
}

fn compute_bakes(program: &Program, tables: &BTreeMap<String, TableId>, bundle: Bundle) -> Result<Bundle> {
    let next_pass = bundle.passes.last().map_or(0, after_pass);
    let wave = bundle.passes.last().map_or(Ok(0), |p| p.wave.checked_add(1).ok_or("too many pass waves"))?;
    let mut b = Builder { bundle, wave, next_pass, ..Builder::default() };
    let mut execution = Execution::default();
    for bake in &program.bakes {
        let Some(&texture) = tables.get(&bake.name) else { continue };
        b.bundle.tables.iter_mut().find(|t| t.id == texture).ok_or("unknown compute bake image")?.lifetime = TableLifetime::Transient;
        let orig = &program.modules[bake.module];
        let (code, _) = shader(orig.naga.clone(), &orig.name, None, 4, ImageFormat::Rgba16Float)?;
        let mut bake = bake.clone();
        bake.module = push_module(&mut b.bundle, code.into_bytes().into_boxed_slice());
        execution.initializers.push(append_bake(&mut b, &bake, texture)?);
    }
    execution.ranges = buffer_ranges(&b.bundle);
    b.bundle.tables.extend(execution.table());
    Ok(b.bundle)
}

fn path_inputs(b: &mut Builder, program: &Program, path: &crate::emit::paths::PathTrace) -> Result<[(Address, TableId); 5]> {
    let mut arena = vec![0.0; 12];
    loft_eval::bvh::pack_world(&program.kinds, &program.instances, path, &mut arena)
        .map_err(|d| d.msg.strip_prefix("invalid tiled World bounds: ").map_or_else(|| "World arena exceeds its word address range".into(), |s| format!("invalid world BVH: {s}")))?;
    let ([rows, nodes, leaves, lamps, end], zero) = ([0, 1, 2, 3, 5].map(|i| arena[i].to_bits() as usize), [0.0; 8]);
    let mut t = |slot, words: &[f32]| ((2, slot), b.f32s(1, words.iter().copied()));
    Ok([t(0, &arena[rows..nodes]), t(1, if nodes == leaves { &zero } else { &arena[nodes..leaves] }), t(4, if leaves == lamps { &zero[..2] } else { &arena[leaves..lamps] }), t(2, &program.luts), t(3, &arena[lamps..end])])
}

pub fn lower_twin(ir: naga::Module, lut: &[f32], kind: [u32; 4], rows_bytes: u64, params: Vec<ParamMeta>, frame: Vec<u8>, samples: &[f32]) -> Result<(Bundle, TableId, TableId)> {
    if !samples.len().is_multiple_of(8) || samples.is_empty() { return Err("invalid twin sample extent".into()); }
    let (count, (code, bindings), mut b) = (u32::try_from(samples.len() / 8).map_err(|_| "too many twin samples")?, shader(ir, "twin", None, 4, ImageFormat::Rgba16Float)?, Builder::default());
    b.module(code, bindings);
    b.bundle.params = params;
    let rows = b.empty(4, u32::try_from(rows_bytes / 4).map_err(|_| "twin row extent")?, TableLifetime::External);
    let (luts, kp, input, output, frame) = (b.f32s(1, lut.iter().copied()), b.words(4, kind), b.f32s(8, samples.iter().copied()), b.transient(64, count), b.frame(frame));
    b.bundle.resources.frame = Some(FrameData { main: frame, variants: vec![], time_offset: FRAME_TIME_OFFSET });
    b.compute(0, "twin", DispatchExtent::Fixed([count.div_ceil(64), 1, 1]), &Resources::from([((1, 0), rows), ((1, 3), luts), ((1, 2), kp), ((3, 0), input), ((3, 1), output)]))?;
    Ok((b.bundle, rows, output))
}
