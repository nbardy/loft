use super::{
    LoweredNaga, error, builder::{E, FnBuilder, Local, MapStage},
    types::{self, H, IoRole, TypeCache, insert, location_binding, resolve, vector_size},
};
use loft_builtins::{Builtin, PolyRule, SigRule, lookup};
use loft_check::{Prog, check::{Argument, MAP_OPS, ParameterList, bind_arguments, struct_fields}, references::{References, fn_symbol}};
use loft_ir::{Res, Span};
use loft_parse::ast::{BinOp as O, *};
use naga::{
    AddressSpace, ArraySize, Binding, BuiltIn, EntryPoint, Expression as X, Function, FunctionResult,
    GlobalVariable, Handle, ImageDimension, ImageQuery, Literal as L, MathFunction as M,
    RelationalFunction, ResourceBinding, SampleLevel, Scalar, ScalarKind, ShaderStage,
    Statement as S, StorageAccess, StorageFormat, SwitchCase, SwitchValue, SwizzleComponent,
    TypeInner as T, UnaryOperator, VectorSize,
};
use std::collections::{BTreeMap, BTreeSet};

pub(super) struct ModuleLowerer<'p, 'a> {
    pub out: LoweredNaga, pub cache: TypeCache, pub p: &'p Prog<'a>, types: &'p [Ty],
    functions: BTreeMap<String, Handle<Function>>, active: BTreeSet<String>, constants: BTreeSet<String>,
    frame: Option<Handle<GlobalVariable>>, params: Option<Handle<GlobalVariable>>,
    textures: BTreeMap<String, Handle<GlobalVariable>>, sampler: Option<Handle<GlobalVariable>>,
    stage: Option<ShaderStage>, table_slot: u32,
}

impl<'p, 'a> ModuleLowerer<'p, 'a> {
    pub fn new(p: &'p Prog<'a>, types: &'p [Ty], roots: &[&FnDecl]) -> Res<Self> {
        let mut lower = Self {
            out: LoweredNaga { module: naga::Module::default(), spans: Default::default() },
            cache: TypeCache::default(), p, types, functions: BTreeMap::new(), active: BTreeSet::new(),
            constants: BTreeSet::new(), frame: None, params: None, textures: BTreeMap::new(),
            sampler: None, stage: None, table_slot: 0,
        };
        // Seed the module before allocating any typed handles. Naga assigns
        // handles in dependency order, which can differ from declaration order.
        // Only reachable islands belong here. Other passes may require globals
        // (such as a frame uniform) that a texture bake does not declare.
        if p.fns.values().any(|f| f.raw.is_some()) || roots.iter().any(|f| f.raw.is_some()) {
            let mut wgsl = crate::emit::Emitter::new(p, types);
            let mut names = BTreeMap::new();
            let (deps, _) = loft_check::references::reachable(p, roots, &[]);
            for f in roots.iter().copied().chain(deps) {
                let Some(raw) = &f.raw else { continue };
                let symbol = fn_symbol(&f.name.name);
                if names.insert(symbol.clone(), f.name.name.clone()).is_some() { continue; }
                for t in f.params.iter().filter_map(|a| a.ty.as_ref()).chain(&f.ret) {
                    if !matches!(resolve(p, t)?, Ty::Bool | Ty::I32 | Ty::U32 | Ty::F32 | Ty::VecN(_) | Ty::Geo(..)) {
                        return Err(error(f.name.span, "a WGSL helper in a typed shader needs scalar or vector inputs and output"));
                    }
                }
                wgsl.signature(f, &symbol);
                wgsl.out.push_str(&raw.body);
                wgsl.out.push('\n');
                lower.out.spans.island(wgsl.out.len(), f.name.span);
            }
            if !names.is_empty() {
                let at = roots[0].name.span;
                let module = naga::front::wgsl::parse_str(&wgsl.out).map_err(|e| {
                    let origin = e.labels().find_map(|(s, _)| lower.out.spans.origin(s)).unwrap_or(at);
                    error(origin, e.emit_to_string(&wgsl.out))
                })?;
                if !module.global_variables.is_empty() || !module.entry_points.is_empty() || module.functions.len() != names.len() {
                    return Err(error(at, "expected only WGSL helper functions"));
                }
                for (id, f) in module.functions.iter() {
                    let name = f.name.as_ref().and_then(|n| names.remove(n)).ok_or_else(|| error(at, "unknown WGSL helper"))?;
                    lower.functions.insert(name, id);
                }
                lower.out.module = module;
            }
        }
        Ok(lower)
    }

    fn ty(&self, e: &Expr) -> Res<&'p Ty> { self.types.get(e.id as usize).ok_or_else(|| error(e.span, "expression has no checked type")) }
    pub fn ir_type(&mut self, ty: &Ty, at: Span) -> Res<H> { self.cache.get(&mut self.out.module, self.p, ty, at) }
    pub fn function(&mut self, f: &FnDecl) -> Res<Handle<Function>> { self.function_with_column(f, None) }
    fn push_entry(&mut self, name: String, stage: ShaderStage, workgroup_size: [u32; 3], function: Function) {
        self.out.module.entry_points.push(EntryPoint {
            name, stage, workgroup_size, function, early_depth_test: None,
            workgroup_size_overrides: None, mesh_info: None, task_payload: None, incoming_ray_payload: None,
        });
    }
    fn with_span<R>(&mut self, b: &mut FnBuilder, at: Span, f: impl FnOnce(&mut Self, &mut FnBuilder) -> Res<R>) -> Res<R> {
        let old = std::mem::replace(&mut b.span, self.out.spans.record(at));
        let res = f(self, b); b.span = old; res
    }
    fn in_block<R>(&mut self, b: &mut FnBuilder, f: impl FnOnce(&mut Self, &mut FnBuilder) -> Res<R>) -> Res<(naga::Block, R)> {
        b.push_block(); let res = f(self, b)?; Ok((b.pop_block(), res))
    }
    fn without_locals<R>(&mut self, b: &mut FnBuilder, f: impl FnOnce(&mut Self, &mut FnBuilder) -> Res<R>) -> Res<R> {
        let locals = std::mem::take(&mut b.locals); let res = f(self, b); b.locals = locals; res
    }
    fn with_stage(&mut self, stage: ShaderStage, f: impl FnOnce(&mut Self) -> Res<()>) -> Res<()> {
        self.stage = Some(stage); let res = f(self); self.stage = None; res
    }
    fn storage_global(&mut self, name: &str, row: &str, atomics: &BTreeMap<&str, Scalar>, (group, binding, access): (u32, u32, StorageAccess), at: Span) -> Res<Local> {
        let h = self.cache.storage(&mut self.out.module, self.p, name, row, atomics, at)?;
        Ok(Local::Global(self.global(name, AddressSpace::Storage { access }, group, binding, h, at)))
    }
    fn struct_member(&self, h: H, ty: &Ty, member: &Ident) -> Option<Res<(u32, H)>> {
        let T::Struct { members, .. } = &self.out.module.types[h].inner else { return None };
        let name = if matches!(ty, Ty::Frame(_)) { frame_field(&member.name) } else { &member.name };
        Some(members.iter().enumerate().find(|(_, m)| m.name.as_deref() == Some(name))
            .map(|(i, m)| (i as u32, m.ty)).ok_or_else(|| error(member.span, "unknown shader member")))
    }

    fn function_with_column(&mut self, f: &FnDecl, column: Option<u32>) -> Res<Handle<Function>> {
        let owner = self.p.kinds.values().find(|k| k.queries.iter().any(|(_, q)| std::ptr::eq(q, f)));
        let name = owner.map_or_else(|| f.name.name.clone(), |k| format!("{}#{}", k.name.name, f.name.name));
        if let Some(&handle) = self.functions.get(&name) { return Ok(handle); }
        if !self.active.insert(name.clone()) { return Err(error(f.name.span, "recursive shader function")); }
        let span = self.out.spans.record(f.name.span);
        let mut b = FnBuilder::new(fn_symbol(&name), span);
        for param in &f.params {
            let ty = if let Some(ty) = &param.ty { match resolve(self.p, ty)? { Ty::Id(k) => Ty::Row(k), other @ (Ty::Void | Ty::Bool | Ty::U32 | Ty::I32 | Ty::F32 | Ty::AbstractInt | Ty::VecN(_) | Ty::Geo(..) | Ty::Xform(..) | Ty::Map(..) | Ty::Row(_) | Ty::Struct(_) | Ty::Array(..) | Ty::Frame(_) | Ty::Bsdf | Ty::Table(_) | Ty::Verdict) => other } }
                else if let Some(k) = owner.filter(|_| param.name.name == "self") { Ty::Row(k.name.name.clone()) }
                else { return Err(error(param.name.span, "shader parameter needs a checked type")); };
            let h = self.ir_type(&ty, param.name.span)?;
            let arg = b.argument(&param.name.name, h, None);
            b.bind(&param.name.name, Local::Value(arg));
        }
        if let Some(id) = column {
            let h = self.ir_type(&Ty::F32, f.name.span)?;
            let arg = b.argument("loft_column_value", h, None);
            b.column = Some((id, arg));
        }
        self.body(&mut b, f)?;
        self.active.remove(&name);
        let handle = self.out.module.functions.append(b.finish(), span);
        self.functions.insert(name, handle);
        Ok(handle)
    }

    fn body(&mut self, b: &mut FnBuilder, f: &FnDecl) -> Res<()> {
        if f.raw.is_some() { return Err(error(f.name.span, "raw WGSL requires the WGSL emitter")); }
        let ret = f.ret.as_ref().map(|t| resolve(self.p, t)).transpose()?.unwrap_or(Ty::Void);
        if ret != Ty::Void { b.function.result = Some(FunctionResult { ty: self.ir_type(&ret, f.name.span)?, binding: None }); }
        self.block(b, &f.body, &ret)?;
        Ok(())
    }

    pub fn compute(&mut self, f: &FnDecl, size: Option<[u32; 3]>, args: &[(&str, L)]) -> Res<()> {
        let (at, workgroup_size) = (f.name.span, workgroup(f, size)?);
        if f.ret.is_some() { return Err(error(at, "compute entry must return void")); }
        let mut atomics: BTreeMap<&str, BTreeMap<&str, Scalar>> = BTreeMap::new();
        for target in References::function(f).atomic_targets {
            let ExprKind::Member(row, field) = &target.kind else { return Err(error(target.span, "expected an atomic field")); };
            let ExprKind::Index(table, _) = &row.kind else { return Err(error(row.span, "expected an indexed table")); };
            let ExprKind::Name(name) = &table.kind else { return Err(error(table.span, "expected a table parameter")); };
            let scalar = match self.ty(target)? {
                Ty::U32 => Scalar::U32, Ty::I32 => Scalar::I32,
                ty @ (Ty::Void | Ty::Bool | Ty::F32 | Ty::AbstractInt | Ty::VecN(_) | Ty::Geo(..) | Ty::Xform(..) | Ty::Map(..) | Ty::Row(_) | Ty::Struct(_) | Ty::Array(..) | Ty::Frame(_) | Ty::Bsdf | Ty::Id(_) | Ty::Table(_) | Ty::Verdict) => return Err(error(target.span, format!("portable direct kernels cannot accumulate {ty} atomically"))),
            };
            atomics.entry(name).or_default().insert(&field.name, scalar);
        }
        self.frame(at)?;
        let mut b = FnBuilder::new(f.name.name.clone(), self.out.spans.record(at));
        let gid_ty = insert(&mut self.out.module, T::Vector { size: VectorSize::Tri, scalar: Scalar::U32 });
        let gid = b.argument("loft_gid", gid_ty, Some(Binding::BuiltIn(BuiltIn::GlobalInvocationId)));
        b.bind("#global_id", Local::Value(gid));
        let (mut slots, mut provided) = ([0; 3], BTreeMap::new());
        for &(name, arg) in args { if provided.insert(name, arg).is_some() { return Err(error(at, format!("duplicate compute argument {name}"))); } }
        for param in &f.params {
            let (name, pat) = (param.name.name.as_str(), param.name.span);
            let ty = resolve(self.p, param.ty.as_ref().ok_or_else(|| error(pat, "compute parameter needs a checked type"))?)?;
            let local = if let Ty::Table(row) = &ty {
                let fields = atomics.remove(name).unwrap_or_default();
                let (group, access) = if fields.is_empty() { (1, StorageAccess::LOAD) } else { (2, StorageAccess::LOAD | StorageAccess::STORE) };
                let binding = slots[group as usize]; slots[group as usize] += 1;
                self.storage_global(name, row, &fields, (group, binding, access), pat)?
            } else {
                let value = provided.remove(name).ok_or_else(|| error(pat, format!("missing compute argument {name}")))?;
                if !matches!((&ty, value), (Ty::Bool, L::Bool(_)) | (Ty::U32 | Ty::Id(_), L::U32(_)) | (Ty::I32, L::I32(_)) | (Ty::F32, L::F32(_))) {
                    return Err(error(pat, format!("expected a compute argument of type {ty}")));
                }
                if matches!(value, L::F32(n) if !n.is_finite()) { return Err(error(pat, "compute argument must be finite")); }
                Local::Value(b.literal(value))
            };
            b.bind(name, local);
        }
        if let Some((name, _)) = provided.first_key_value() { return Err(error(at, format!("unknown compute argument {name}"))); }
        self.with_stage(ShaderStage::Compute, |s| s.body(&mut b, f))?;
        self.push_entry(f.name.name.clone(), ShaderStage::Compute, workgroup_size, b.finish());
        Ok(())
    }

    pub fn vertex_fragment(&mut self, vs: &FnDecl, fs: &FnDecl) -> Res<()> {
        self.stage_entry(vs, ShaderStage::Vertex)?;
        self.stage_entry(fs, ShaderStage::Fragment)
    }

    fn stage_entry(&mut self, f: &FnDecl, stage: ShaderStage) -> Res<()> {
        let (at, vertex) = (f.name.span, stage == ShaderStage::Vertex);
        if f.raw.is_some() { return Err(error(at, "raw WGSL requires the WGSL emitter")); }
        if f.attrs.iter().any(|a| a.name.name == if vertex { "fragment" } else { "vertex" }) {
            return Err(error(at, format!("entry point attribute conflicts with {stage:?} stage")));
        }
        let mut b = FnBuilder::new(f.name.name.clone(), self.out.spans.record(at));
        let (mut next_loc, mut has_vi) = (0u32, false);
        let mut next = |ty: &T, interp: bool| { let l = next_loc; next_loc += 1; location_binding(l, ty, interp) };
        for param in &f.params {
            let (name, pat) = (param.name.name.as_str(), param.name.span);
            let ty = resolve(self.p, param.ty.as_ref().ok_or_else(|| error(pat, "entry parameter needs a checked type"))?)?;
            let local = if let Ty::Table(row) = &ty {
                let slot = self.table_slot; self.table_slot += 1;
                self.storage_global(name, row, &BTreeMap::new(), (1, slot, StorageAccess::LOAD), pat)?
            } else if let Ty::Struct(s) = &ty {
                let h = self.cache.io_struct(&mut self.out.module, self.p, s, if vertex { IoRole::VertexIn } else { IoRole::FragmentIn }, pat)?;
                Local::Value(b.argument(name, h, None))
            } else {
                let h = self.ir_type(&ty, pat)?;
                let binding = if vertex {
                    if ty == Ty::U32 && matches!(name, "ii" | "instance_index" | "instance_id") { Binding::BuiltIn(BuiltIn::InstanceIndex) }
                    else if ty == Ty::U32 && (matches!(name, "vi" | "vertex_index" | "vertex_id") || !has_vi) { has_vi = true; Binding::BuiltIn(BuiltIn::VertexIndex) }
                    else { next(&self.out.module.types[h].inner, false) }
                } else if ty == Ty::VecN(4) && matches!(name, "pos" | "position" | "frag_coord") { Binding::BuiltIn(BuiltIn::Position { invariant: false }) }
                else if ty == Ty::Bool && name == "front_facing" { Binding::BuiltIn(BuiltIn::FrontFacing) }
                else { next(&self.out.module.types[h].inner, true) };
                Local::Value(b.argument(name, h, Some(binding)))
            };
            b.bind(name, local);
        }
        let ret = f.ret.as_ref().map(|t| resolve(self.p, t)).transpose()?.unwrap_or(Ty::Void);
        if vertex || ret != Ty::Void {
            let (ty, binding) = if let Ty::Struct(s) = &ret {
                (self.cache.io_struct(&mut self.out.module, self.p, s, if vertex { IoRole::VertexOut } else { IoRole::FragmentOut }, at)?, None)
            } else if vertex {
                if ret != Ty::VecN(4) { return Err(error(at, "vertex entry must return vec4 position or an output struct")); }
                (self.ir_type(&ret, at)?, Some(Binding::BuiltIn(BuiltIn::Position { invariant: false })))
            } else { let h = self.ir_type(&ret, at)?; (h, Some(location_binding(0, &self.out.module.types[h].inner, false))) };
            b.function.result = Some(FunctionResult { ty, binding });
        }
        self.with_stage(stage, |s| { s.block(&mut b, &f.body, &ret)?; Ok(()) })?;
        self.push_entry(f.name.name.clone(), stage, [0, 0, 0], b.finish());
        Ok(())
    }

    pub fn bake(&mut self, decl: &BakeDecl) -> Res<u32> {
        let (f, at) = (&decl.texel, decl.texel.name.span);
        let (dim, arrayed, coord_ty) = match decl.dim {
            TexDim::D2(..) => (ImageDimension::D2, false, Ty::VecN(2)),
            TexDim::D3(..) => (ImageDimension::D3, false, Ty::VecN(3)),
            TexDim::Cube(_) => (ImageDimension::D2, true, Ty::Geo(Geo::Dir, Space::Named("World".into()))),
        };
        let param = &f.params[0];
        if resolve(self.p, param.ty.as_ref().expect("typed bake coordinate"))? != coord_ty {
            return Err(loft_ir::Diag::new(loft_ir::Code::E003, param.name.span, "bake coordinate has the wrong type", "use v2 for 2D, v3 for 3D or d3@World for cube"));
        }
        let format = match decl.format.name.as_str() {
            "r8unorm" => StorageFormat::R8Unorm, "r16float" => StorageFormat::R16Float, "r32float" => StorageFormat::R32Float,
            "rgba8unorm" => StorageFormat::Rgba8Unorm, "rgba16float" => StorageFormat::Rgba16Float,
            other => return Err(error(decl.format.span, format!("unsupported storage format {other}"))),
        };
        let img_ty = types::storage_image(&mut self.out.module, dim, arrayed, format, StorageAccess::STORE);
        let img_var = self.global("baked", AddressSpace::Handle, 3, 0, img_ty, at);
        let column = match decl.dim { TexDim::D2(_, h) if h >= 64 => super::column::column(self.p, self.types, f), TexDim::D2(..) | TexDim::D3(..) | TexDim::Cube(_) => None };
        let (texel_fn, ret_ty) = (self.function_with_column(f, column.map(|(_, e)| e.id))?, resolve(self.p, f.ret.as_ref().expect("typed bake texel"))?);
        let mut b = FnBuilder::new("bake".into(), self.out.spans.record(at));
        let (size, workgroup_size) = (crate::bake_tex::size(decl.dim), crate::bake_tex::workgroup(decl.dim));
        let gid_ty = insert(&mut self.out.module, T::Vector { size: VectorSize::Tri, scalar: Scalar::U32 });
        let gid = b.argument("loft_gid", gid_ty, Some(Binding::BuiltIn(BuiltIn::GlobalInvocationId)));
        let ext = size.map(|n| b.u32(n)).to_vec();
        let extent = b.compose(gid_ty, ext);
        let (mut args, rows, mut loop_state, mut uv) = (Vec::with_capacity(2), if column.is_some() { 4 } else { 1 }, None, Vec::with_capacity(3));
        let id = if let Some((prefix, value)) = column {
            let (gx, gy) = (b.field(gid, 0), b.field(gid, 1));
            let (x, zero) = (bake_axis(&mut b, gx, size[0]), b.f32(0.0));
            let col_coord = self.compose(&mut b, &Ty::VecN(2), vec![x, zero], at)?;
            uv.push(x);
            let mark = b.locals.len();
            b.bind(&param.name.name, Local::Value(col_coord));
            for stmt in prefix { self.statement(&mut b, stmt, &ret_ty)?; }
            args.push(self.expr(&mut b, value, Some(&Ty::F32))?);
            b.locals.truncate(mark);
            let (count, zero_u, u32_ty) = (b.u32(rows), b.u32(0), self.ir_type(&Ty::U32, at)?);
            let (row, base) = (b.store_temp(u32_ty, zero_u), b.bin(O::Mul, gy, count));
            b.push_block();
            let dy = b.load(row);
            let done = b.bin(O::Ge, dy, count); b.guard(done, S::Break);
            let (y, z) = (b.bin(O::Add, base, dy), b.field(gid, 2));
            loop_state = Some((row, dy));
            b.compose(gid_ty, vec![gx, y, z])
        } else { gid };
        let outside = b.bin(O::Ge, id, extent);
        let any_out = b.rel(RelationalFunction::Any, outside);
        b.guard(any_out, if loop_state.is_some() { S::Break } else { S::Return { value: None } });
        for (i, n) in size.into_iter().enumerate().take(if dim == ImageDimension::D3 { 3 } else { 2 }).skip(uv.len()) {
            let lane = b.field(id, i as u32); uv.push(bake_axis(&mut b, lane, n));
        }
        let (coord, layer, value) = match decl.dim {
            TexDim::D3(..) => (b.cast(id, ScalarKind::Sint), None, self.compose(&mut b, &coord_ty, uv, at)?),
            TexDim::D2(..) | TexDim::Cube(_) => {
                use SwizzleComponent::{X as Xc, Y as Yc};
                let xy = b.swizzle(VectorSize::Bi, id, [Xc, Yc, Xc, Xc]);
                let coord = b.cast(xy, ScalarKind::Sint);
                if arrayed {
                    let face = b.field(id, 2);
                    (coord, Some(b.cast(face, ScalarKind::Sint)), self.cube_direction(&mut b, face, [uv[0], uv[1]], at)?)
                } else { (coord, None, self.compose(&mut b, &coord_ty, uv, at)?) }
            }
        };
        args.insert(0, value);
        let texel = b.call(texel_fn, args, true).expect("typed bake result");
        let rgba = if ret_ty == Ty::F32 { let (z, o) = (b.f32(0.0), b.f32(1.0)); self.compose(&mut b, &Ty::VecN(4), vec![texel, z, z, o], at)? } else { texel };
        let image = b.global(img_var);
        b.push_stmt(S::ImageStore { image, coordinate: coord, array_index: layer, value: rgba });
        if let Some((row, dy)) = loop_state {
            let next = b.bin_lit(O::Add, dy, L::U32(1)); b.store(row, next);
            let body = b.pop_block();
            b.push_stmt(S::Loop { body, continuing: naga::Block::new(), break_if: None });
        }
        self.push_entry("bake".into(), ShaderStage::Compute, workgroup_size, b.finish());
        Ok(rows)
    }

    fn cube_direction(&mut self, b: &mut FnBuilder, face: E, uv: [E; 2], at: Span) -> Res<E> {
        let (one, two) = (b.f32(1.0), b.f32(2.0));
        let [x, y] = uv.map(|v| { let d = b.bin(O::Mul, v, two); b.bin(O::Sub, d, one) });
        let (nx, ny, minus, ty) = (b.neg(x), b.neg(y), b.f32(-1.0), self.ir_type(&Ty::VecN(3), at)?);
        let ptr = b.temp(ty);
        let cases = [[one, ny, nx], [minus, ny, x], [x, one, y], [x, minus, ny], [x, ny, one], [nx, ny, minus]].into_iter().enumerate().map(|(i, v)| {
            b.push_block(); let vec = b.compose(ty, v.to_vec()); b.store(ptr, vec);
            SwitchCase { value: if i == 5 { SwitchValue::Default } else { SwitchValue::U32(i as u32) }, body: b.pop_block(), fall_through: false }
        }).collect();
        b.push_stmt(S::Switch { selector: face, cases });
        let d = b.load(ptr);
        Ok(b.math(M::Normalize, d, &[]))
    }

    fn global(&mut self, name: &str, space: AddressSpace, group: u32, binding: u32, ty: H, at: Span) -> Handle<GlobalVariable> {
        let span = self.out.spans.record(at);
        self.out.module.global_variables.append(GlobalVariable {
            name: Some(name.into()), space, binding: Some(ResourceBinding { group, binding }), ty, init: None, memory_decorations: Default::default(),
        }, span)
    }

    fn frame(&mut self, at: Span) -> Res<Handle<GlobalVariable>> {
        if let Some(frame) = self.frame { return Ok(frame); }
        let ty = self.cache.frame_uniform(&mut self.out.module, at)?;
        let frame = self.global("loft_frame", AddressSpace::Uniform, 0, 0, ty, at);
        self.frame = Some(frame);
        Ok(frame)
    }

    fn parameter(&mut self, b: &mut FnBuilder, slot: u32, at: Span) -> Res<E> {
        let global = if let Some(var) = self.params { var } else {
            let v4 = self.ir_type(&Ty::VecN(4), at)?;
            let ty = self.cache.array(&mut self.out.module, v4, ArraySize::Dynamic, at)?;
            let var = self.global("loft_params", AddressSpace::Storage { access: StorageAccess::LOAD }, 0, 2, ty, at);
            self.params = Some(var); var
        };
        let (base, index) = (b.global(global), b.u32(slot));
        let ptr = b.access(base, index);
        Ok(b.load(ptr))
    }

    fn texture_global(&mut self, name: &str, bake: &BakeDecl, at: Span) -> Res<Handle<GlobalVariable>> {
        if let Some(&var) = self.textures.get(name) { return Ok(var); }
        let index = self.p.bakes.keys().position(|&k| k == name).ok_or_else(|| error(at, format!("unknown baked texture {name}")))?;
        let dim = match bake.dim { TexDim::D2(..) => ImageDimension::D2, TexDim::D3(..) => ImageDimension::D3, TexDim::Cube(_) => ImageDimension::Cube };
        let ty = types::sampled_image(&mut self.out.module, dim, false, ScalarKind::Float, false);
        let var = self.global(&format!("{}{name}", crate::bake_tex::SAMPLE_TEXTURE_PREFIX), AddressSpace::Handle, 3, index as u32 + 3, ty, at);
        self.textures.insert(name.to_owned(), var);
        Ok(var)
    }

    fn sampler_global(&mut self, at: Span) -> Handle<GlobalVariable> {
        if let Some(var) = self.sampler { return var; }
        let ty = types::sampler(&mut self.out.module, false);
        let var = self.global("loft_bake_sampler", AddressSpace::Handle, 3, 2, ty, at);
        self.sampler = Some(var); var
    }

    fn sample_texture(&mut self, b: &mut FnBuilder, args: &[Arg], ty: &Ty, at: Span) -> Res<E> {
        let [tex_arg, coord_arg, rest @ ..] = args else { return Err(error(at, "sample requires a texture name and coordinate")); };
        let ExprKind::Name(tex_name) = &tex_arg.value.kind else { return Err(error(tex_arg.value.span, "expected a baked texture name")); };
        let bake = *self.p.bakes.get(tex_name.as_str()).ok_or_else(|| error(tex_arg.value.span, format!("unknown baked texture {tex_name}")))?;
        let tex_var = self.texture_global(tex_name, bake, at)?;
        let (coord, lod) = (self.expr(b, &coord_arg.value, None)?, rest.first().map(|a| self.expr(b, &a.value, Some(&Ty::F32))).transpose()?);
        let image = b.global(tex_var);
        let texel = if bake.format.name == "r32float" || self.stage == Some(ShaderStage::Compute) {
            let vec_size = match bake.dim {
                TexDim::D2(..) => VectorSize::Bi, TexDim::D3(..) => VectorSize::Tri,
                TexDim::Cube(_) => return Err(error(at, "cube texture load requires a filterable sampler")),
            };
            let levels = b.push_expr(X::ImageQuery { image, query: ImageQuery::NumLevels });
            let max_u = b.bin_lit(O::Sub, levels, L::U32(1));
            let (max_f, zero_f) = (b.cast(max_u, ScalarKind::Float), b.f32(0.0));
            let rounded = b.math(M::Round, lod.unwrap_or(zero_f), &[]);
            let clamped = b.math(M::Clamp, rounded, &[zero_f, max_f]);
            let level = b.cast(clamped, ScalarKind::Sint);
            let size_u = b.push_expr(X::ImageQuery { image, query: ImageQuery::Size { level: Some(level) } });
            let (size_i, size_f) = (b.cast(size_u, ScalarKind::Sint), b.cast(size_u, ScalarKind::Float));
            let scaled = b.bin(O::Mul, coord, size_f);
            let floored = b.math(M::Floor, scaled, &[]);
            let (coord_i, zero_vi, one_vi) = (b.cast(floored, ScalarKind::Sint), b.splat_lit(vec_size, L::I32(0)), b.splat_lit(vec_size, L::I32(1)));
            let max_i = b.bin(O::Sub, size_i, one_vi);
            let pixel = b.math(M::Clamp, coord_i, &[zero_vi, max_i]);
            b.push_expr(X::ImageLoad { image, coordinate: pixel, array_index: None, sample: None, level: Some(level) })
        } else {
            let sampler = b.global(self.sampler_global(at));
            let level = lod.map_or(SampleLevel::Zero, SampleLevel::Exact);
            b.push_expr(X::ImageSample { image, sampler, gather: None, coordinate: coord, array_index: None, offset: None, level, depth_ref: None, clamp_to_edge: false })
        };
        Ok(if *ty == Ty::F32 { b.field(texel, 0) } else { texel })
    }

    fn block(&mut self, b: &mut FnBuilder, block: &Block, ret: &Ty) -> Res<bool> {
        for stmt in &block.stmts { if self.statement(b, stmt, ret)? { return Ok(true); } }
        Ok(false)
    }

    fn statement(&mut self, b: &mut FnBuilder, stmt: &Stmt, ret: &Ty) -> Res<bool> {
        let at = match stmt {
            Stmt::Let { name, .. } | Stmt::Map { name, .. } => name.span,
            Stmt::Assign { target, .. } => target.span, Stmt::If { cond, .. } | Stmt::Expr(cond) => cond.span,
            Stmt::Return(_, at) | Stmt::For { span: at, .. } | Stmt::Each { span: at, .. } | Stmt::Emit { span: at, .. } | Stmt::ImportTable { span: at, .. } => *at,
        };
        self.with_span(b, at, |s, b| s.stmt(b, stmt, ret, at))
    }

    fn stmt(&mut self, b: &mut FnBuilder, stmt: &Stmt, ret: &Ty, at: Span) -> Res<bool> {
        match stmt {
            Stmt::Let { mutable, name, value, .. } => {
                let (first, v) = (b.function.expressions.len(), self.expr(b, value, None)?);
                let local = if *mutable {
                    let var = b.var(Some(name.name.clone()), self.ir_type(self.ty(value)?, name.span)?);
                    let ptr = b.local(var); b.store(ptr, v); Local::Var(var)
                } else {
                    if v.index() >= first && !b.function.expressions[v].needs_pre_emit() { b.function.named_expressions.insert(v, name.name.clone()); }
                    Local::Value(v)
                };
                b.bind(&name.name, local);
            }
            Stmt::Assign { target, op, value } => {
                let (ptr, physical) = self.place(b, target)?.ok_or_else(|| error(at, "expected an assignable shader location"))?;
                let ty = self.ty(target)?;
                let v = if let Some(op) = op {
                    let logical = self.ir_type(ty, at)?;
                    let (old, rhs) = (self.read(b, ptr, physical, logical, at)?, self.expr(b, value, Some(ty))?);
                    b.bin(*op, old, rhs)
                } else { self.expr(b, value, Some(ty))? };
                let v = if *ty == Ty::Bool && self.out.module.types[physical].inner == T::Scalar(Scalar::U32) { b.select_lit(v, L::U32(1), L::U32(0)) } else { v };
                b.store(ptr, v);
            }
            Stmt::If { cond, then, otherwise } => {
                let condition = self.expr(b, cond, None)?;
                let (accept, yes) = self.in_block(b, |s, b| s.block(b, then, ret))?;
                let (reject, no) = self.in_block(b, |s, b| otherwise.as_ref().map(|o| s.block(b, o, ret)).transpose().map(Option::unwrap_or_default))?;
                b.push_stmt(S::If { condition, accept, reject });
                return Ok(yes && no);
            }
            Stmt::For { var, lo, hi, body, .. } => {
                let ty = self.ty(lo)?;
                let var_h = b.var(Some(var.name.clone()), self.ir_type(ty, at)?);
                let (ptr, first) = (b.local(var_h), self.expr(b, lo, None)?);
                b.store(ptr, first);
                let (body, ()) = self.in_block(b, |s, b| {
                    let (i, end) = (b.load(ptr), s.expr(b, hi, Some(ty))?);
                    let cond = b.bin(O::Ge, i, end); b.guard(cond, S::Break);
                    b.bind(&var.name, Local::Var(var_h)); s.block(b, body, ret)?; Ok(())
                })?;
                let (continuing, ()) = self.in_block(b, |_, b| {
                    let i = b.load(ptr);
                    let next = b.bin_lit(O::Add, i, if *ty == Ty::U32 { L::U32(1) } else { L::I32(1) });
                    b.store(ptr, next); Ok(())
                })?;
                b.push_stmt(S::Loop { body, continuing, break_if: None });
            }
            Stmt::Return(value, _) => {
                let value = match value {
                    Some(e) if *self.ty(e)? == Ty::Void => { self.effect(b, e)?; None }
                    Some(e) => Some(self.expr(b, e, Some(ret))?),
                    None => None,
                };
                b.push_stmt(S::Return { value }); return Ok(true);
            }
            Stmt::Expr(e) => self.effect(b, e)?,
            Stmt::Map { name, head, stages } => self.map(b, name, head, stages)?,
            Stmt::Each { .. } | Stmt::Emit { .. } | Stmt::ImportTable { .. } => return Err(error(at, "stage-0 statement cannot be emitted as a shader")),
        }
        Ok(false)
    }

    fn effect(&mut self, b: &mut FnBuilder, e: &Expr) -> Res<()> {
        if *self.ty(e)? != Ty::Void { self.expr(b, e, None)?; return Ok(()); }
        let ExprKind::Call { callee, args } = &e.kind else { return Err(error(e.span, "expected a shader call")); };
        self.with_span(b, e.span, |s, b| { s.call(b, callee, args, &Ty::Void, e.span)?; Ok(()) })
    }

    fn expr(&mut self, b: &mut FnBuilder, e: &Expr, expected: Option<&Ty>) -> Res<E> {
        if let Some((id, value)) = b.column && id == e.id { return Ok(value); }
        let checked = self.ty(e)?;
        let ty = if *checked == Ty::AbstractInt { expected.unwrap_or(checked) } else { checked };
        self.with_span(b, e.span, |s, b| s.value(b, e, ty))
    }

    fn value(&mut self, b: &mut FnBuilder, e: &Expr, ty: &Ty) -> Res<E> {
        let at = e.span;
        match &e.kind {
            ExprKind::Num { value, .. } => Ok(b.literal(number(ty, *value, at)?)),
            ExprKind::Bool(v) => Ok(b.literal(L::Bool(*v))),
            ExprKind::Name(_) | ExprKind::Member(..) | ExprKind::Index(..) => self.access(b, e, ty),
            ExprKind::Unary(op, arg) => {
                if *op == UnOp::Neg && matches!(ty, Ty::I32 | Ty::AbstractInt) && let ExprKind::Num { value, .. } = arg.kind {
                    return Ok(b.literal(number(ty, -value, at)?));
                }
                let expr = self.expr(b, arg, Some(ty))?;
                Ok(b.push_expr(X::Unary { op: match op { UnOp::Neg => UnaryOperator::Negate, UnOp::Not => UnaryOperator::LogicalNot }, expr }))
            }
            ExprKind::Binary(op, a, c) => self.binary(b, *op, a, c, ty, at),
            ExprKind::Call { callee, args } => self.call(b, callee, args, ty, at)?.ok_or_else(|| error(at, "void call used as a value")),
            ExprKind::Ctor { args, .. } => {
                let values = args.iter().enumerate().map(|(i, a)| {
                    self.expr(b, &a.value, (matches!(ty, Ty::Xform(..)) && i == 1 || width(ty).is_some()).then_some(&Ty::F32))
                }).collect::<Res<Vec<_>>>()?;
                if matches!(ty, Ty::Xform(..)) && let [point, angle] = values.as_slice() { return self.yaw(b, ty, *point, *angle, at); }
                let value = self.vector_or_record(b, ty, args, values, at)?;
                Ok(if matches!(ty, Ty::Geo(Geo::Dir | Geo::Norm, _)) { b.math(M::Normalize, value, &[]) } else { value })
            }
            ExprKind::If { condition, then, otherwise, cases } => {
                let (selector, ptr) = (self.expr(b, condition, None)?, b.temp(self.ir_type(ty, at)?));
                let stmt = if let Some(cases) = cases { self.switch(b, (selector, self.ty(condition)?), cases, (then, otherwise), (ptr, ty))? }
                    else { let (accept, reject) = (self.arm(b, then, ptr, ty)?, self.arm(b, otherwise, ptr, ty)?); S::If { condition: selector, accept, reject } };
                b.push_stmt(stmt); Ok(b.load(ptr))
            }
            ExprKind::Unproved { body, .. } if body.body.stmts.is_empty() => self.expr(b, &body.value, Some(ty)),
            ExprKind::Unproved { body, .. } => {
                let ptr = b.temp(self.ir_type(ty, at)?);
                let body = self.arm(b, body, ptr, ty)?;
                b.push_stmt(S::Block(body)); Ok(b.load(ptr))
            }
            ExprKind::FiniteDiff { function, parameter, args } => {
                let f = self.p.fns.get(function.name.as_str()).copied().ok_or_else(|| error(at, "unknown differentiated function"))?;
                let (param, handle) = (loft_check::finite_diff_parameter(f, parameter), self.function(f)?);
                let mut args = self.operands(b, ParameterList::Function(f), args, at)?;
                let (orig, step) = (args[param], loft_check::FINITE_DIFF_STEP);
                let h = b.f32(step);
                args[param] = b.bin(O::Add, orig, h);
                let hi = b.call(handle, args.clone(), true).expect("checked finite difference");
                args[param] = b.bin(O::Sub, orig, h);
                let lo = b.call(handle, args, true).expect("checked finite difference");
                let (diff, mut denom) = (b.bin(O::Sub, hi, lo), b.f32(2.0 * step));
                if let Some(size) = width(ty) { denom = b.splat(vector_size(size, at)?, denom); }
                Ok(b.bin(O::Div, diff, denom))
            }
            ExprKind::String(_) => Err(error(at, "strings are stage-0 values")),
        }
    }

    fn arm(&mut self, b: &mut FnBuilder, arm: &ExprBlock, ptr: E, ty: &Ty) -> Res<naga::Block> {
        Ok(self.in_block(b, |s, b| {
            if !s.block(b, &arm.body, &Ty::Void)? { let v = s.expr(b, &arm.value, Some(ty))?; b.store(ptr, v); }
            Ok(())
        })?.0)
    }

    fn switch(
        &mut self, b: &mut FnBuilder, (mut selector, key_ty): (E, &Ty), cases: &MatchCases,
        (first, fallback): (&ExprBlock, &ExprBlock), (ptr, ty): (E, &Ty),
    ) -> Res<S> {
        let key = selector;
        if *key_ty == Ty::F32 { selector = b.u32(0); }
        let mut out = Vec::new();
        for (i, ((pattern, at), expr)) in cases.arms(&first.value).enumerate() {
            let tag = i as u32 + 1;
            let value = match key_ty {
                Ty::F32 => { let (c, a) = (b.bin_lit(O::Eq, key, L::F32(pattern as f32)), b.u32(tag)); selector = b.select(c, a, selector); SwitchValue::U32(tag) }
                Ty::U32 => SwitchValue::U32(pattern as u32),
                Ty::I32 | Ty::AbstractInt => SwitchValue::I32(pattern as i32),
                Ty::Void | Ty::Bool | Ty::VecN(_) | Ty::Geo(..) | Ty::Xform(..) | Ty::Map(..) | Ty::Row(_) | Ty::Struct(_)
                | Ty::Array(..) | Ty::Frame(_) | Ty::Bsdf | Ty::Id(_) | Ty::Table(_) | Ty::Verdict => return Err(error(at, format!("unsupported switch selector {key_ty}"))),
            };
            let body = if i == 0 { self.arm(b, first, ptr, ty)? }
                else { self.in_block(b, |s, b| { let v = s.expr(b, expr, Some(ty))?; b.store(ptr, v); Ok(()) })?.0 };
            out.push(SwitchCase { value, body, fall_through: false });
        }
        out.push(SwitchCase { value: SwitchValue::Default, body: self.arm(b, fallback, ptr, ty)?, fall_through: false });
        Ok(S::Switch { selector, cases: out })
    }

    fn place(&mut self, b: &mut FnBuilder, e: &Expr) -> Res<Option<(E, H)>> {
        let pair = match &e.kind {
            ExprKind::Name(name) => match b.lookup(name) {
                Some(&Local::Var(h)) => (b.local(h), b.function.local_variables[h].ty),
                Some(&Local::Global(h)) => (b.global(h), self.out.module.global_variables[h].ty),
                Some(Local::Value(_) | Local::Map(..)) | None => return Ok(None),
            },
            ExprKind::Member(base, member) => {
                let ty = self.ty(base)?;
                if width(ty).is_some() { return Ok(None); }
                let Some((ptr, base)) = self.place(b, base)? else { return Ok(None); };
                let Some(found) = self.struct_member(base, ty, member) else { return Ok(None); };
                let (i, mty) = found?; (b.field(ptr, i), mty)
            }
            ExprKind::Index(base, index) => {
                if width(self.ty(base)?).is_some() { return Ok(None); }
                let Some((ptr, base)) = self.place(b, base)? else { return Ok(None); };
                let T::Array { base: item, .. } = self.out.module.types[base].inner else { return Ok(None); };
                let index = self.expr(b, index, None)?; (b.access(ptr, index), item)
            }
            ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::String(_) | ExprKind::Unary(..) | ExprKind::Binary(..)
            | ExprKind::Ctor { .. } | ExprKind::Call { .. } | ExprKind::If { .. } | ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } => return Ok(None),
        };
        Ok(Some(pair))
    }

    fn access(&mut self, b: &mut FnBuilder, e: &Expr, ty: &Ty) -> Res<E> {
        if let ExprKind::Member(base, m) = &e.kind && m.name == "cell"
            && let ExprKind::Name(n) = &base.kind && let Some(Local::Map(_, stages)) = b.lookup(n)
            && let Some(MapStage::Mirror(cell)) = stages.iter().find(|s| matches!(s, MapStage::Mirror(_)))
        { return Ok(*cell); }
        if let Some((ptr, physical)) = self.place(b, e)? {
            let logical = self.ir_type(ty, e.span)?;
            return self.read(b, ptr, physical, logical, e.span);
        }
        match &e.kind {
            ExprKind::Name(n) => self.name(b, n, ty, e.span),
            ExprKind::Index(base, index) => { let (base, idx) = (self.expr(b, base, None)?, self.expr(b, index, None)?); Ok(b.access(base, idx)) }
            ExprKind::Member(base, member) => {
                let (v, ty) = (self.expr(b, base, None)?, self.ty(base)?);
                if width(ty).is_some() {
                    let (mut pat, len) = ([SwizzleComponent::X; 4], member.name.len());
                    if !(1..=4).contains(&len) { return Err(error(member.span, "invalid swizzle length")); }
                    for (lane, c) in pat.iter_mut().zip(member.name.bytes()) {
                        *lane = match c {
                            b'x' | b'r' => SwizzleComponent::X, b'y' | b'g' => SwizzleComponent::Y,
                            b'z' | b'b' => SwizzleComponent::Z, b'w' | b'a' => SwizzleComponent::W,
                            _ => return Err(error(member.span, "invalid swizzle component")),
                        };
                    }
                    return Ok(if len == 1 { b.field(v, pat[0] as u32) } else { b.swizzle(vector_size(len as u8, member.span)?, v, pat) });
                }
                let h = self.ir_type(ty, base.span)?;
                let (i, _) = self.struct_member(h, ty, member).ok_or_else(|| error(member.span, "expected a shader record"))??;
                Ok(b.field(v, i))
            }
            ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::String(_) | ExprKind::Unary(..) | ExprKind::Binary(..)
            | ExprKind::Ctor { .. } | ExprKind::Call { .. } | ExprKind::If { .. } | ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } => Err(error(e.span, "expected a shader access")),
        }
    }

    fn read(&self, b: &mut FnBuilder, ptr: E, physical: H, logical: H, at: Span) -> Res<E> {
        match (&self.out.module.types[physical].inner, &self.out.module.types[logical].inner) {
            (T::Scalar(Scalar::U32), T::Scalar(Scalar::BOOL)) => { let v = b.load(ptr); Ok(b.bin_lit(O::Ne, v, L::U32(0))) }
            (T::Atomic(a), T::Scalar(c)) if a == c => Ok(b.load(ptr)),
            _ if physical == logical => Ok(b.load(ptr)),
            (T::Struct { members: src, .. }, T::Struct { members: dst, .. }) if src.len() == dst.len() => {
                let cs = src.iter().zip(dst).enumerate().map(|(i, (s, d))| { let f = b.field(ptr, i as u32); self.read(b, f, s.ty, d.ty, at) }).collect::<Res<Vec<_>>>()?;
                Ok(b.compose(logical, cs))
            }
            (T::Array { base: src, size: ArraySize::Constant(n), .. }, T::Array { base: dst, size: ArraySize::Constant(m), .. }) if n == m => {
                let cs = (0..n.get()).map(|i| { let f = b.field(ptr, i); self.read(b, f, *src, *dst, at) }).collect::<Res<Vec<_>>>()?;
                Ok(b.compose(logical, cs))
            }
            _ => Err(error(at, "storage and shader value representations differ")),
        }
    }

    fn name(&mut self, b: &mut FnBuilder, name: &str, ty: &Ty, at: Span) -> Res<E> {
        if let Some(&Local::Value(v) | &Local::Map(v, _)) = b.lookup(name) { return Ok(v); }
        if name == "time" { let ptr = b.global(self.frame(at)?); let eye = b.field(ptr, 2); let t = b.field(eye, 3); return Ok(b.load(t)); }
        if name == "SceneWorld" { return Ok(b.u32(0)); }
        if let Some(i) = self.p.worlds.keys().position(|&n| n == name) { return Ok(b.u32(i as u32 + 1)); }
        if let Some(c) = self.p.consts.get(name).copied() {
            if let Some(slot) = self.p.param_slot(name) { let row = self.parameter(b, slot as u32, at)?; return Ok(b.field(row, 0)); }
            if !self.constants.insert(name.into()) { return Err(error(at, "cyclic shader constant")); }
            let res = self.without_locals(b, |s, b| s.expr(b, &c.value, Some(ty)));
            self.constants.remove(name);
            return res;
        }
        Err(error(at, format!("unbound shader value {name}")))
    }

    fn binary(&mut self, b: &mut FnBuilder, op: O, lhs: &Expr, rhs: &Expr, ty: &Ty, at: Span) -> Res<E> {
        let (lt, rt) = (self.ty(lhs)?, self.ty(rhs)?);
        if matches!(lt, Ty::Map(..)) { return self.map_apply(b, lhs, rhs, at); }
        if matches!(lt, Ty::Xform(..)) { let (l, r) = (self.expr(b, lhs, None)?, self.expr(b, rhs, None)?); return self.transform(b, l, r, rt, ty, at); }
        let vec = width(lt).or_else(|| width(rt));
        let expected = if vec.is_some() { Some(&Ty::F32) } else { numeric(ty).or_else(|| numeric(lt)).or_else(|| numeric(rt)) };
        let mut left = self.expr(b, lhs, expected)?;
        if matches!(op, O::And | O::Or) {
            let ptr = b.store_temp(self.ir_type(&Ty::Bool, at)?, left);
            let (branch, ()) = self.in_block(b, |s, b| { let v = s.expr(b, rhs, None)?; b.store(ptr, v); Ok(()) })?;
            let (accept, reject) = if op == O::And { (branch, naga::Block::new()) } else { (naga::Block::new(), branch) };
            b.push_stmt(S::If { condition: left, accept, reject }); return Ok(b.load(ptr));
        }
        let shift = matches!(op, O::Shl | O::Shr);
        let mut right = self.expr(b, rhs, if shift { Some(&Ty::U32) } else { expected })?;
        if shift && matches!(rt, Ty::I32) { right = b.cast(right, ScalarKind::Uint); }
        if let Some(n) = vec {
            let size = vector_size(n, at)?;
            for (v, t) in [(&mut left, lt), (&mut right, rt)] { if width(t).is_none() { *v = broadcast(b, *v, t, size); } }
        }
        let value = b.bin(op, left, right);
        if vec.is_some() && matches!(op, O::Eq | O::Ne) {
            return Ok(b.rel(if op == O::Eq { RelationalFunction::All } else { RelationalFunction::Any }, value));
        }
        Ok(value)
    }

    fn operands(&mut self, b: &mut FnBuilder, params: ParameterList<'a>, args: &[Arg], at: Span) -> Res<Vec<E>> {
        let decls: Vec<_> = match params {
            ParameterList::Function(f) => f.params.iter().map(|p| p.ty.as_ref()).collect(),
            ParameterList::Struct(fields) => fields.iter().map(|f| Some(&f.ty)).collect(),
        };
        let slots = bind_arguments(params, args, at, |i| struct_fields(self.p, self.ty(&args[i].value)?, args[i].value.span))?;
        let expected = decls.into_iter().map(|t| t.map(|t| resolve(self.p, t)).transpose()).collect::<Res<Vec<_>>>()?;
        let mut by_source = vec![None; args.len()];
        for (slot, want) in slots.iter().zip(&expected) { if let Argument::Supplied(i) = *slot { by_source[i] = want.as_ref(); } }
        let values = args.iter().zip(by_source).map(|(arg, ty)| self.expr(b, &arg.value, ty)).collect::<Res<Vec<_>>>()?;
        slots.into_iter().zip(&expected).map(|(slot, want)| match slot {
            Argument::Supplied(i) => Ok(values[i]),
            Argument::Spread { argument, field } => Ok(b.field(values[argument], field as u32)),
            Argument::Default(_, e) => self.without_locals(b, |s, b| s.expr(b, e, want.as_ref())),
        }).collect()
    }

    fn call(&mut self, b: &mut FnBuilder, id: &Ident, args: &[Arg], ty: &Ty, at: Span) -> Res<Option<E>> {
        if let Some(&(_, fields)) = self.p.structs.get(id.name.as_str()) {
            let values = self.operands(b, ParameterList::Struct(fields), args, at)?;
            return self.compose(b, ty, values, at).map(Some);
        }
        if let Some(f) = self.p.fns.get(id.name.as_str()).copied() {
            if *ty == Ty::Bsdf { return Err(error(at, "use a static material lobe list to lower a BSDF")); }
            let (handle, args) = (self.function(f)?, self.operands(b, ParameterList::Function(f), args, at)?);
            return Ok(b.call(handle, args, *ty != Ty::Void));
        }
        let name = builtin_name(&id.name);
        match (name, args) {
            ("global_id", [axis]) => {
                let Some(&Local::Value(base)) = b.lookup("#global_id") else { return Err(error(at, "global_id requires a compute entry")); };
                let index = self.expr(b, &axis.value, Some(&Ty::U32))?; return Ok(Some(b.access(base, index)));
            }
            ("workgroup_barrier", []) => { b.push_stmt(S::ControlBarrier(naga::Barrier::WORK_GROUP)); return Ok(None); }
            ("atomic_add", [dst, val]) => {
                let (pointer, h) = self.place(b, &dst.value)?.ok_or_else(|| error(at, "invalid atomic destination"))?;
                if !matches!(self.out.module.types[h].inner, T::Atomic(_)) { return Err(error(at, "expected an atomic field")); }
                let value = self.expr(b, &val.value, Some(self.ty(&dst.value)?))?;
                b.push_stmt(S::Atomic { pointer, fun: naga::AtomicFunction::Add, value, result: None }); return Ok(None);
            }
            ("any" | "all", [arg]) => { let v = self.expr(b, &arg.value, None)?; return Ok(Some(b.rel(if name == "any" { RelationalFunction::Any } else { RelationalFunction::All }, v))); }
            ("sun_color" | "sky_zenith" | "sky_horizon" | "has_sky", []) => {
                let value = self.parameter(b, match name { "sun_color" => 0, "sky_horizon" => 2, _ => 1 }, at)?;
                if name == "has_sky" { let f = b.field(value, 3); return Ok(Some(b.bin_lit(O::Ne, f, L::F32(0.0)))); }
                return Ok(Some(b.swizzle_xyz(value)));
            }
            ("sample" | "sample_lod", _) => return self.sample_texture(b, args, ty, at).map(Some),
            _ => {}
        }
        let spec = lookup(name).ok_or_else(|| error(at, format!("unsupported shader call {name}")))?;
        if !(usize::from(spec.min_arity)..=usize::from(spec.max_arity)).contains(&args.len()) { return Err(error(at, format!("invalid arity for {name}"))); }
        if spec.id == Builtin::LoftZero { let h = self.ir_type(ty, at)?; return Ok(Some(b.push_expr(X::ZeroValue(h)))); }
        let mut a = Vec::with_capacity(args.len());
        for arg in args {
            let expected = match spec.sig {
                SigRule::Poly(PolyRule::VectorConstructor(_) | PolyRule::Place) => Some(&Ty::F32),
                SigRule::Fixed(_, _) if let ExprKind::Num { value, .. } = arg.value.kind && value > f64::from(i32::MAX) && matches!(spec.id, Builtin::U32 | Builtin::F32) =>
                    Some(if spec.id == Builtin::U32 { &Ty::U32 } else { &Ty::F32 }),
                SigRule::Poly(PolyRule::Componentwise | PolyRule::Mix | PolyRule::Select) => if width(ty).is_some() { Some(&Ty::F32) } else { numeric(ty) },
                SigRule::Fixed(shapes, _) if shapes.get(a.len()) == Some(&loft_builtins::ArgShape::Float) => Some(&Ty::F32),
                SigRule::Fixed(..) | SigRule::Poly(_) => None,
            };
            let (t, mut value) = (self.ty(&arg.value)?, self.expr(b, &arg.value, expected)?);
            if let SigRule::Poly(PolyRule::Componentwise | PolyRule::Mix) = spec.sig && let Some(n) = width(ty) && width(t).is_none() {
                value = broadcast(b, value, t, vector_size(n, at)?);
            }
            a.push(value);
        }
        let x = a.first().copied().ok_or_else(|| error(at, format!("unsupported shader builtin {name}")))?;
        if let Some(fun) = math_builtin(spec.id) {
            let fun = if spec.id == Builtin::Length && *self.ty(&args[0].value)? == Ty::F32 { M::Abs } else { fun };
            return Ok(Some(if spec.id == Builtin::Abs && *ty == Ty::U32 { x } else { b.math(fun, x, &a[1..]) }));
        }
        let value = match (spec.id, a.as_slice()) {
            (Builtin::Vec2 | Builtin::Vec2f | Builtin::Vec3 | Builtin::Vec3f | Builtin::Vec4 | Builtin::Vec4f | Builtin::FrameAxes, _) => self.vector_or_record(b, ty, args, a, at)?,
            (Builtin::F32, _) => b.cast(x, ScalarKind::Float), (Builtin::I32, _) => b.cast(x, ScalarKind::Sint), (Builtin::U32, _) => b.cast(x, ScalarKind::Uint),
            (Builtin::Coords | Builtin::LoftVec, _) => x,
            (Builtin::Select | Builtin::Conditional, _) => {
                if width(ty).is_some() || matches!(ty, Ty::Bool | Ty::U32 | Ty::I32 | Ty::AbstractInt | Ty::F32 | Ty::Id(_)) { b.select(a[2], a[1], x) }
                else { let ptr = b.store_temp(self.ir_type(ty, at)?, x); b.guard(a[2], S::Store { pointer: ptr, value: a[1] }); b.load(ptr) }
            }
            (Builtin::Place, _) => { let angle = a.get(1).copied().unwrap_or_else(|| b.f32(0.0)); self.yaw(b, ty, x, angle, at)? }
            (Builtin::Inv, _) => {
                let (r, t) = (b.field(x, 0), b.field(x, 1));
                let r = b.math(M::Transpose, r, &[]); let rt = b.bin(O::Mul, r, t); let nt = b.neg(rt);
                self.compose(b, ty, vec![r, nt], at)?
            }
            _ => return Err(error(at, format!("unsupported shader builtin {name}"))),
        };
        Ok(Some(value))
    }

    fn vector_or_record(&mut self, b: &mut FnBuilder, ty: &Ty, args: &[Arg], components: Vec<E>, at: Span) -> Res<E> {
        if let (Some(n), [arg], [v]) = (width(ty), args, components.as_slice()) {
            return Ok(if width(self.ty(&arg.value)?).is_some() { *v } else { b.splat(vector_size(n, at)?, *v) });
        }
        self.compose(b, ty, components, at)
    }

    fn compose(&mut self, b: &mut FnBuilder, ty: &Ty, components: Vec<E>, at: Span) -> Res<E> { let h = self.ir_type(ty, at)?; Ok(b.compose(h, components)) }

    fn yaw(&mut self, b: &mut FnBuilder, ty: &Ty, point: E, angle: E, at: Span) -> Res<E> {
        let (s, c) = (b.math(M::Sin, angle, &[]), b.math(M::Cos, angle, &[]));
        let (ns, zero, one) = (b.neg(s), b.f32(0.0), b.f32(1.0));
        let cols = [[c, zero, ns], [zero, one, zero], [s, zero, c]].into_iter().map(|col| self.compose(b, &Ty::VecN(3), col.to_vec(), at)).collect::<Res<Vec<_>>>()?;
        let r = b.compose(insert(&mut self.out.module, T::Matrix { columns: VectorSize::Tri, rows: VectorSize::Tri, scalar: Scalar::F32 }), cols);
        self.compose(b, ty, vec![r, point], at)
    }

    fn transform(&mut self, b: &mut FnBuilder, a: E, c: E, rt: &Ty, ty: &Ty, at: Span) -> Res<E> {
        let r = b.field(a, 0);
        if matches!(rt, Ty::Xform(..)) {
            let (cr, ct, t) = (b.field(c, 0), b.field(c, 1), b.field(a, 1));
            let (rot, rct) = (b.bin(O::Mul, r, cr), b.bin(O::Mul, r, ct));
            let t = b.bin(O::Add, rct, t);
            return self.compose(b, ty, vec![rot, t], at);
        }
        let value = b.bin(O::Mul, r, c);
        if matches!(rt, Ty::Geo(Geo::Pt, _)) { let t = b.field(a, 1); return Ok(b.bin(O::Add, value, t)); }
        Ok(value)
    }

    fn map(&mut self, b: &mut FnBuilder, name: &Ident, head: &Expr, stages: &[(Ident, Vec<Expr>)]) -> Res<()> {
        let mut ops: Vec<(&Ident, &[Expr])> = Vec::new();
        let point = if let ExprKind::Call { callee, args } = &head.kind && MAP_OPS.contains(&callee.name.as_str()) {
            let [point] = args.as_slice() else { return Err(error(head.span, "a map head takes one point")); };
            ops.push((callee, &[])); &point.value
        } else { head };
        ops.extend(stages.iter().map(|(id, args)| (id, args.as_slice())));
        let (mut point, mut lowered) = (self.expr(b, point, None)?, Vec::new());
        for (id, args) in ops {
            let stage = match (id.name.as_str(), args) {
                ("mirror_x", []) => {
                    let x = b.field(point, 0);
                    let cond = b.bin_lit(O::Ge, x, L::F32(0.0));
                    let (cell, ax, y, z) = (b.select_lit(cond, L::F32(1.0), L::F32(-1.0)), b.math(M::Abs, x, &[]), b.field(point, 1), b.field(point, 2));
                    point = self.compose(b, &Ty::VecN(3), vec![ax, y, z], id.span)?;
                    lowered.push(MapStage::Mirror(cell)); continue;
                }
                ("translate", [v]) => MapStage::Translate(self.expr(b, v, None)?),
                (axis @ ("rot_x" | "rot_y" | "rot_z"), [angle]) =>
                    MapStage::Rotate(["rot_x", "rot_y", "rot_z"].iter().position(|&op| op == axis).expect("known rotation"), self.expr(b, angle, Some(&Ty::F32))?),
                _ => return Err(error(id.span, "unknown map stage or invalid operands")),
            };
            point = self.map_stage(b, stage, point, true, false, id.span)?;
            lowered.push(stage);
        }
        b.bind(&name.name, Local::Map(point, lowered));
        Ok(())
    }

    fn map_apply(&mut self, b: &mut FnBuilder, map: &Expr, value: &Expr, at: Span) -> Res<E> {
        let ExprKind::Member(base, member) = &map.kind else { return Err(error(at, "expected a map transform")); };
        let ExprKind::Name(name) = &base.kind else { return Err(error(at, "expected a map name")); };
        let Some(Local::Map(_, stages)) = b.lookup(name) else { return Err(error(at, "map is out of scope")); };
        let inverse = member.name == "to_parent";
        let stages: Vec<_> = if inverse { stages.iter().rev().copied().collect() } else { stages.clone() };
        let (point, mut value) = (matches!(self.ty(value)?, Ty::Geo(Geo::Pt, _)), self.expr(b, value, None)?);
        for stage in stages { value = self.map_stage(b, stage, value, point, inverse, at)?; }
        Ok(value)
    }

    fn map_stage(&mut self, b: &mut FnBuilder, stage: MapStage, value: E, point: bool, inverse: bool, at: Span) -> Res<E> {
        match stage {
            MapStage::Translate(t) if point => Ok(b.bin(if inverse { O::Sub } else { O::Add }, value, t)),
            MapStage::Translate(_) => Ok(value),
            MapStage::Mirror(cell) => { let one = b.f32(1.0); let scale = self.compose(b, &Ty::VecN(3), vec![cell, one, one], at)?; Ok(b.bin(O::Mul, value, scale)) }
            MapStage::Rotate(axis, angle) => {
                let angle = if inverse { b.neg(angle) } else { angle };
                let (s, c, mut lanes) = (b.math(M::Sin, angle, &[]), b.math(M::Cos, angle, &[]), [0, 1, 2].map(|i| b.field(value, i)));
                let [i, j] = [[1, 2], [0, 2], [0, 1]][axis];
                let (ci, sj, cj, si) = (b.bin(O::Mul, c, lanes[i]), b.bin(O::Mul, s, lanes[j]), b.bin(O::Mul, c, lanes[j]), b.bin(O::Mul, s, lanes[i]));
                (lanes[i], lanes[j]) = (b.bin(O::Add, ci, sj), b.bin(O::Sub, cj, si));
                self.compose(b, &Ty::VecN(3), lanes.to_vec(), at)
            }
        }
    }
}

fn bake_axis(b: &mut FnBuilder, lane: E, extent: u32) -> E {
    let f = b.cast(lane, ScalarKind::Float); let num = b.bin_lit(O::Add, f, L::F32(0.5)); b.bin_lit(O::Div, num, L::F32(extent as f32))
}

fn workgroup(f: &FnDecl, supplied: Option<[u32; 3]>) -> Res<[u32; 3]> {
    use loft_parse::ast::ShaderStage as Stage;
    let at = f.name.span;
    let size = match f.shader_stage()? {
        Some(Stage::Compute(size)) if supplied.is_none_or(|n| n == size) => size,
        Some(Stage::Compute(_)) => return Err(error(at, "conflicting workgroup sizes")),
        Some(Stage::Vertex | Stage::Fragment) => return Err(error(at, "expected a compute entry")),
        None => supplied.ok_or_else(|| error(at, "compute entry needs a workgroup size"))?,
    };
    if size.contains(&0) || size[0] > 256 || size[1] > 256 || size[2] > 64 || size.into_iter().product::<u32>() > 256 {
        return Err(error(at, "workgroup size exceeds portable limits"));
    }
    Ok(size)
}

fn width(ty: &Ty) -> Option<u8> { if let Ty::VecN(n) = ty { Some(*n) } else if matches!(ty, Ty::Geo(..)) { Some(3) } else { None } }
fn numeric(ty: &Ty) -> Option<&Ty> { matches!(ty, Ty::U32 | Ty::I32 | Ty::F32).then_some(ty) }
fn number(ty: &Ty, n: f64, at: Span) -> Res<L> {
    Ok(match (ty, n) {
        (Ty::F32, n) if (n as f32).is_finite() => L::F32(n as f32),
        (Ty::U32 | Ty::Id(_), n) if (0.0..=f64::from(u32::MAX)).contains(&n) => L::U32(n as u32),
        (Ty::I32 | Ty::AbstractInt, n) if (f64::from(i32::MIN)..=f64::from(i32::MAX)).contains(&n) => L::I32(n as i32),
        _ => return Err(error(at, format!("numeric literal cannot be represented as {ty}"))),
    })
}
fn broadcast(b: &mut FnBuilder, value: E, ty: &Ty, size: VectorSize) -> E {
    let v = if matches!(ty, Ty::I32 | Ty::U32) { b.cast(value, ScalarKind::Float) } else { value }; b.splat(size, v)
}

fn math_builtin(b: Builtin) -> Option<M> {
    use Builtin::*;
    Some(match b {
        Abs => M::Abs, Acos => M::Acos, Asin => M::Asin, Atan => M::Atan, Atan2 => M::Atan2,
        Clamp => M::Clamp, Cos => M::Cos, Exp => M::Exp, Exp2 => M::Exp2, Floor => M::Floor, Fma => M::Fma,
        Fract => M::Fract, Log => M::Log, Log2 => M::Log2, Max => M::Max, Min => M::Min, Pow => M::Pow,
        Round => M::Round, Saturate => M::Saturate, Sign => M::Sign, Sin => M::Sin, Smoothstep => M::SmoothStep,
        Sqrt => M::Sqrt, Step => M::Step, Tan => M::Tan, Mix => M::Mix, Length => M::Length,
        Distance | Dist => M::Distance, Dot => M::Dot, Cross => M::Cross, Normalize | Dir => M::Normalize,
        Dot4I8 => M::Dot4I8Packed, Dot4U8 => M::Dot4U8Packed,
        Select | Conditional | F32 | I32 | U32 | Vec2 | Vec2f | Vec3 | Vec3f | Vec4 | Vec4f | Coords
        | LoftVec | LoftZero | Place | Inv | FrameAxes | Smootherstep | DSmoothstep | DSmootherstep
        | Sample | SampleLod | SampleC2 | DSample | HasSky | SkyZenith | SkyHorizon | SunColor | Held | Missed
        | Unknown | EvalBsdf | MixBsdf | GgxEnergy | UnpackBf16x2 | PackBf16x2 | UnpackU4Lo | UnpackU4Hi
        | UnpackI4Lo | UnpackI4Hi | UnpackU2 | UnpackFp8E4m3 | UnpackFp8E5m2 => return None,
    })
}
