use super::{
    LoweredNaga, error,
    builder::{E, FnBuilder, Local, MapStage},
    types::{self, H, IoRole, TypeCache, insert, location_binding, resolve, vector_size},
};
use loft_builtins::{Builtin, PolyRule, SigRule, lookup};
use loft_check::{Prog, check::{Argument, MAP_OPS, ParameterList, bind_arguments, struct_fields}, references::{References, fn_symbol}};
use loft_ir::{Res, Span};
use loft_parse::ast::*;
use naga::{
    AddressSpace, ArraySize, Binding, BuiltIn, EntryPoint, Expression as X, Function, FunctionResult,
    GlobalVariable, Handle, ImageDimension, ImageQuery, Literal as L, MathFunction as M,
    RelationalFunction, ResourceBinding, SampleLevel, Scalar, ScalarKind, ShaderStage,
    Statement as S, StorageAccess, StorageFormat, SwitchCase, SwitchValue, SwizzleComponent,
    TypeInner as T, UnaryOperator, VectorSize,
};
use std::collections::{BTreeMap, BTreeSet};

pub(super) struct ModuleLowerer<'p, 'a> {
    pub out: LoweredNaga,
    pub cache: TypeCache,
    pub p: &'p Prog<'a>,
    types: &'p [Ty],
    functions: BTreeMap<String, Handle<Function>>,
    active: BTreeSet<String>,
    constants: BTreeSet<String>,
    frame: Option<Handle<GlobalVariable>>,
    params: Option<Handle<GlobalVariable>>,
    textures: BTreeMap<String, Handle<GlobalVariable>>,
    sampler: Option<Handle<GlobalVariable>>,
    stage: Option<ShaderStage>,
    table_slot: u32,
}

impl<'p, 'a> ModuleLowerer<'p, 'a> {
    pub fn new(p: &'p Prog<'a>, types: &'p [Ty]) -> Self {
        Self {
            out: LoweredNaga { module: naga::Module::default(), spans: Default::default() },
            cache: TypeCache::default(), p, types, functions: BTreeMap::new(), active: BTreeSet::new(),
            constants: BTreeSet::new(), frame: None, params: None, textures: BTreeMap::new(), sampler: None,
            stage: None, table_slot: 0,
        }
    }

    fn ty(&self, e: &Expr) -> Res<&'p Ty> {
        self.types.get(e.id as usize).ok_or_else(|| error(e.span, "expression has no checked type"))
    }

    pub fn ir_type(&mut self, ty: &Ty, at: Span) -> Res<H> {
        self.cache.get(&mut self.out.module, self.p, ty, at)
    }

    pub fn function(&mut self, f: &FnDecl) -> Res<Handle<Function>> {
        self.function_with_column(f, None)
    }

    fn function_with_column(&mut self, f: &FnDecl, column: Option<u32>) -> Res<Handle<Function>> {
        let owner = self.p.kinds.values().find(|k| k.queries.iter().any(|(_, q)| std::ptr::eq(q, f)));
        let name = owner.map_or_else(|| f.name.name.clone(), |k| format!("{}#{}", k.name.name, f.name.name));
        if let Some(&handle) = self.functions.get(&name) { return Ok(handle); }
        if !self.active.insert(name.clone()) { return Err(error(f.name.span, "recursive shader function")); }
        let span = self.out.spans.record(f.name.span);
        let mut b = FnBuilder::new(fn_symbol(&name), span);
        for param in &f.params {
            let ty = if let Some(ty) = &param.ty {
                let ty = resolve(self.p, ty)?;
                if let Ty::Id(k) = ty { Ty::Row(k) } else { ty }
            } else if let Some(k) = owner.filter(|_| param.name.name == "self") {
                Ty::Row(k.name.name.clone())
            } else { return Err(error(param.name.span, "shader parameter needs a checked type")); };
            let ty = self.ir_type(&ty, param.name.span)?;
            let value = b.argument(&param.name.name, ty, None);
            b.bind(&param.name.name, Local::Value(value));
        }
        if let Some(id) = column {
            let ty = self.ir_type(&Ty::F32, f.name.span)?;
            let value = b.argument("loft_column_value", ty, None);
            b.column = Some((id, value));
        }
        self.body(&mut b, f)?;
        self.active.remove(&name);
        // Calls recursively append callees before the caller, even for shared dependencies.
        let handle = self.out.module.functions.append(b.finish(), span);
        self.functions.insert(name, handle);
        Ok(handle)
    }

    fn body(&mut self, b: &mut FnBuilder, f: &FnDecl) -> Res<()> {
        if f.raw.is_some() { return Err(error(f.name.span, "raw WGSL requires the WGSL emitter")); }
        let ret = f.ret.as_ref().map(|t| resolve(self.p, t)).transpose()?.unwrap_or(Ty::Void);
        if ret != Ty::Void {
            b.function.result = Some(FunctionResult { ty: self.ir_type(&ret, f.name.span)?, binding: None });
        }
        self.block(b, &f.body, &ret)?;
        Ok(())
    }

    pub fn compute(&mut self, f: &FnDecl, size: Option<[u32; 3]>, args: &[(&str, L)]) -> Res<()> {
        let at = f.name.span;
        let workgroup_size = workgroup(f, size)?;
        if f.ret.is_some() { return Err(error(at, "compute entry must return void")); }
        let mut atomics: BTreeMap<&str, BTreeMap<&str, Scalar>> = BTreeMap::new();
        for target in References::function(f).atomic_targets {
            let ExprKind::Member(row, field) = &target.kind else { return Err(error(target.span, "expected an atomic field")); };
            let ExprKind::Index(table, _) = &row.kind else { return Err(error(row.span, "expected an indexed table")); };
            let ExprKind::Name(name) = &table.kind else { return Err(error(table.span, "expected a table parameter")); };
            let ty = self.ty(target)?;
            let scalar = if *ty == Ty::U32 { Scalar::U32 } else if *ty == Ty::I32 { Scalar::I32 }
                else { return Err(error(target.span, format!("portable direct kernels cannot accumulate {ty} atomically"))); };
            atomics.entry(name).or_default().insert(&field.name, scalar);
        }
        self.frame(at)?;
        let span = self.out.spans.record(at);
        let mut b = FnBuilder::new(f.name.name.clone(), span);
        let gid_ty = insert(&mut self.out.module, T::Vector { size: VectorSize::Tri, scalar: Scalar::U32 });
        let gid = b.argument("loft_gid", gid_ty, Some(Binding::BuiltIn(BuiltIn::GlobalInvocationId)));
        b.bind("#global_id", Local::Value(gid));
        let mut slots = [0; 3];
        let mut provided = BTreeMap::new();
        for &(name, arg) in args {
            if provided.insert(name, arg).is_some() { return Err(error(at, format!("duplicate compute argument {name}"))); }
        }
        for param in &f.params {
            let name = param.name.name.as_str();
            let at = param.name.span;
            let syntax = param.ty.as_ref().ok_or_else(|| error(at, "compute parameter needs a checked type"))?;
            let ty = resolve(self.p, syntax)?;
            let local = if let Ty::Table(row) = &ty {
                let fields = atomics.remove(name).unwrap_or_default();
                let (group, access) = if fields.is_empty() { (1, StorageAccess::LOAD) }
                    else { (2, StorageAccess::LOAD | StorageAccess::STORE) };
                let ty = self.cache.storage(&mut self.out.module, self.p, name, row, &fields, at)?;
                let binding = slots[group as usize];
                slots[group as usize] += 1;
                Local::Global(self.global(name, AddressSpace::Storage { access }, group, binding, ty, at))
            } else {
                let value = provided.remove(name).ok_or_else(|| error(at, format!("missing compute argument {name}")))?;
                if !matches!((&ty, value), (Ty::Bool, L::Bool(_)) | (Ty::U32 | Ty::Id(_), L::U32(_))
                    | (Ty::I32, L::I32(_)) | (Ty::F32, L::F32(_)))
                {
                    return Err(error(at, format!("expected a compute argument of type {ty}")));
                }
                if matches!(value, L::F32(n) if !n.is_finite()) {
                    return Err(error(at, "compute argument must be finite"));
                }
                Local::Value(b.literal(value))
            };
            b.bind(name, local);
        }
        if let Some((name, _)) = provided.first_key_value() { return Err(error(at, format!("unknown compute argument {name}"))); }
        self.stage = Some(ShaderStage::Compute);
        let lowered = self.body(&mut b, f);
        self.stage = None;
        lowered?;
        self.out.module.entry_points.push(EntryPoint {
            name: f.name.name.clone(), stage: ShaderStage::Compute, early_depth_test: None,
            workgroup_size, workgroup_size_overrides: None, function: b.finish(), mesh_info: None,
            task_payload: None, incoming_ray_payload: None,
        });
        Ok(())
    }

    pub fn vertex_fragment(&mut self, vs: &FnDecl, fs: &FnDecl) -> Res<()> {
        self.stage_entry(vs, ShaderStage::Vertex)?;
        self.stage_entry(fs, ShaderStage::Fragment)
    }

    fn stage_entry(&mut self, f: &FnDecl, stage: ShaderStage) -> Res<()> {
        let at = f.name.span;
        if f.raw.is_some() { return Err(error(at, "raw WGSL requires the WGSL emitter")); }
        let forbidden = if stage == ShaderStage::Vertex { "fragment" } else { "vertex" };
        if f.attrs.iter().any(|a| a.name.name == forbidden) {
            return Err(error(at, format!("entry point attribute conflicts with {stage:?} stage")));
        }
        let span = self.out.spans.record(at);
        let mut b = FnBuilder::new(f.name.name.clone(), span);
        let mut next_loc = 0u32;
        let mut has_vertex_index = false;
        for param in &f.params {
            let name = param.name.name.as_str();
            let pat = param.name.span;
            let syntax = param.ty.as_ref().ok_or_else(|| error(pat, "entry parameter needs a checked type"))?;
            let ty = resolve(self.p, syntax)?;
            let local = if let Ty::Table(row) = &ty {
                let h = self.cache.storage(&mut self.out.module, self.p, name, row, &BTreeMap::new(), pat)?;
                let slot = self.table_slot;
                self.table_slot += 1;
                Local::Global(self.global(name, AddressSpace::Storage { access: StorageAccess::LOAD }, 1, slot, h, pat))
            } else if let Ty::Struct(sname) = &ty {
                let role = if stage == ShaderStage::Vertex { IoRole::VertexIn } else { IoRole::FragmentIn };
                let h = self.cache.io_struct(&mut self.out.module, self.p, sname, role, pat)?;
                Local::Value(b.argument(name, h, None))
            } else {
                let h = self.ir_type(&ty, pat)?;
                let binding = if stage == ShaderStage::Vertex {
                    if ty == Ty::U32 && matches!(name, "vi" | "vertex_index" | "vertex_id") {
                        has_vertex_index = true;
                        Binding::BuiltIn(BuiltIn::VertexIndex)
                    } else if ty == Ty::U32 && matches!(name, "ii" | "instance_index" | "instance_id") {
                        Binding::BuiltIn(BuiltIn::InstanceIndex)
                    } else if ty == Ty::U32 && !has_vertex_index {
                        has_vertex_index = true;
                        Binding::BuiltIn(BuiltIn::VertexIndex)
                    } else {
                        let loc = next_loc;
                        next_loc += 1;
                        location_binding(loc, &self.out.module.types[h].inner, false)
                    }
                } else if ty == Ty::VecN(4) && matches!(name, "pos" | "position" | "frag_coord") {
                    Binding::BuiltIn(BuiltIn::Position { invariant: false })
                } else if ty == Ty::Bool && name == "front_facing" {
                    Binding::BuiltIn(BuiltIn::FrontFacing)
                } else {
                    let loc = next_loc;
                    next_loc += 1;
                    location_binding(loc, &self.out.module.types[h].inner, true)
                };
                Local::Value(b.argument(name, h, Some(binding)))
            };
            b.bind(name, local);
        }
        let ret = f.ret.as_ref().map(|t| resolve(self.p, t)).transpose()?.unwrap_or(Ty::Void);
        if stage == ShaderStage::Vertex {
            b.function.result = Some(if let Ty::Struct(sname) = &ret {
                FunctionResult { ty: self.cache.io_struct(&mut self.out.module, self.p, sname, IoRole::VertexOut, at)?, binding: None }
            } else if ret == Ty::VecN(4) {
                FunctionResult { ty: self.ir_type(&ret, at)?, binding: Some(Binding::BuiltIn(BuiltIn::Position { invariant: false })) }
            } else {
                return Err(error(at, "vertex entry must return vec4 position or an output struct"));
            });
        } else if ret != Ty::Void {
            b.function.result = Some(if let Ty::Struct(sname) = &ret {
                FunctionResult { ty: self.cache.io_struct(&mut self.out.module, self.p, sname, IoRole::FragmentOut, at)?, binding: None }
            } else {
                let h = self.ir_type(&ret, at)?;
                FunctionResult { ty: h, binding: Some(location_binding(0, &self.out.module.types[h].inner, false)) }
            });
        }
        self.stage = Some(stage);
        let lowered = self.block(&mut b, &f.body, &ret);
        self.stage = None;
        lowered?;
        self.out.module.entry_points.push(EntryPoint {
            name: f.name.name.clone(), stage, early_depth_test: None, workgroup_size: [0, 0, 0],
            workgroup_size_overrides: None, function: b.finish(), mesh_info: None,
            task_payload: None, incoming_ray_payload: None,
        });
        Ok(())
    }

    pub fn bake(&mut self, decl: &BakeDecl) -> Res<u32> {
        let f = &decl.texel;
        let at = f.name.span;
        let (dim, arrayed, coord_ty) = match decl.dim {
            TexDim::D2(..) => (ImageDimension::D2, false, Ty::VecN(2)),
            TexDim::D3(..) => (ImageDimension::D3, false, Ty::VecN(3)),
            TexDim::Cube(_) => (ImageDimension::D2, true, Ty::Geo(Geo::Dir, Space::Named("World".into()))),
        };
        let param = &f.params[0];
        if resolve(self.p, param.ty.as_ref().expect("typed bake coordinate"))? != coord_ty {
            return Err(loft_ir::Diag::new(loft_ir::Code::E003, param.name.span, "bake coordinate has the wrong type",
                "use v2 for 2D, v3 for 3D or d3@World for cube"));
        }
        let format = match decl.format.name.as_str() {
            "r8unorm" => StorageFormat::R8Unorm,
            "r16float" => StorageFormat::R16Float,
            "r32float" => StorageFormat::R32Float,
            "rgba8unorm" => StorageFormat::Rgba8Unorm,
            "rgba16float" => StorageFormat::Rgba16Float,
            other => return Err(error(decl.format.span, format!("unsupported storage format {other}"))),
        };
        let img_ty = types::storage_image(&mut self.out.module, dim, arrayed, format, StorageAccess::STORE);
        let img_var = self.global("baked", AddressSpace::Handle, 3, 0, img_ty, at);
        let column = match decl.dim {
            TexDim::D2(_, h) if h >= 64 => super::column::column(self.p, self.types, f),
            TexDim::D2(..) | TexDim::D3(..) | TexDim::Cube(_) => None,
        };
        let texel_fn = self.function_with_column(f, column.map(|(_, e)| e.id))?;
        let ret_ty = resolve(self.p, f.ret.as_ref().expect("typed bake texel"))?;
        let span = self.out.spans.record(at);
        let mut b = FnBuilder::new("bake".into(), span);
        let size = crate::bake_tex::size(decl.dim);
        let workgroup_size = crate::bake_tex::workgroup(decl.dim);
        let gid_ty = insert(&mut self.out.module, T::Vector { size: VectorSize::Tri, scalar: Scalar::U32 });
        let gid = b.argument("loft_gid", gid_ty, Some(Binding::BuiltIn(BuiltIn::GlobalInvocationId)));
        let extent = size.map(|n| b.literal(L::U32(n))).to_vec();
        let extent = b.push_expr(X::Compose { ty: gid_ty, components: extent });
        let mut args = Vec::with_capacity(2);
        let rows = if column.is_some() { 4 } else { 1 };
        let mut loop_state = None;
        let mut uv = Vec::with_capacity(3);
        let id = if let Some((prefix, value)) = column {
            let gx = b.field(gid, 0);
            let gy = b.field(gid, 1);
            let x = bake_axis(&mut b, gx, size[0]);
            let zero = b.literal(L::F32(0.0));
            let column_coord = self.compose(&mut b, &Ty::VecN(2), vec![x, zero], at)?;
            uv.push(x);
            // The checked prefix and selected expression depend only on the column.
            let mark = b.locals.len();
            b.bind(&param.name.name, Local::Value(column_coord));
            for stmt in prefix { self.statement(&mut b, stmt, &ret_ty)?; }
            let value = self.expr(&mut b, value, Some(&Ty::F32))?;
            b.locals.truncate(mark);
            args.push(value);

            let count = b.literal(L::U32(rows));
            let u32_ty = self.ir_type(&Ty::U32, at)?;
            let row = b.temp(u32_ty);
            let zero = b.literal(L::U32(0));
            b.store(row, zero);
            let base = b.bin(BinOp::Mul, gy, count);
            b.push_block();
            let dy = b.load(row);
            let done = b.bin(BinOp::Ge, dy, count);
            bake_guard(&mut b, done, S::Break);
            let y = b.bin(BinOp::Add, base, dy);
            loop_state = Some((row, dy));
            let z = b.field(gid, 2);
            b.push_expr(X::Compose { ty: gid_ty, components: vec![gx, y, z] })
        } else { gid };
        let outside = b.bin(BinOp::Ge, id, extent);
        let outside = b.push_expr(X::Relational { fun: RelationalFunction::Any, argument: outside });
        bake_guard(&mut b, outside, if loop_state.is_some() { S::Break } else { S::Return { value: None } });
        let lanes = if dim == ImageDimension::D3 { 3 } else { 2 };
        for (i, n) in size.into_iter().enumerate().take(lanes).skip(uv.len()) {
            let lane = b.field(id, i as u32);
            uv.push(bake_axis(&mut b, lane, n));
        }
        let (coord, layer, value) = match decl.dim {
            TexDim::D3(..) => (cast(&mut b, id, ScalarKind::Sint), None,
                self.compose(&mut b, &coord_ty, uv, at)?),
            TexDim::D2(..) | TexDim::Cube(_) => {
                use SwizzleComponent::{X as Xc, Y as Yc};
                let xy = b.push_expr(X::Swizzle { size: VectorSize::Bi, vector: id, pattern: [Xc, Yc, Xc, Xc] });
                let coord = cast(&mut b, xy, ScalarKind::Sint);
                if arrayed {
                    let face = b.field(id, 2);
                    (coord, Some(cast(&mut b, face, ScalarKind::Sint)), self.cube_direction(&mut b, face, [uv[0], uv[1]], at)?)
                } else { (coord, None, self.compose(&mut b, &coord_ty, uv, at)?) }
            }
        };
        args.insert(0, value);
        let texel = b.call(texel_fn, args, true).expect("typed bake result");
        let rgba = if ret_ty == Ty::F32 {
            let zero = b.literal(L::F32(0.0));
            let one = b.literal(L::F32(1.0));
            self.compose(&mut b, &Ty::VecN(4), vec![texel, zero, zero, one], at)?
        } else { texel };
        let image = b.push_expr(X::GlobalVariable(img_var));
        b.image_store(image, coord, layer, rgba);
        if let Some((row, dy)) = loop_state {
            let one = b.literal(L::U32(1));
            let next = b.bin(BinOp::Add, dy, one);
            b.store(row, next);
            let body = b.pop_block();
            b.push_stmt(S::Loop { body, continuing: naga::Block::new(), break_if: None });
        }
        self.out.module.entry_points.push(EntryPoint {
            name: "bake".into(), stage: ShaderStage::Compute, early_depth_test: None,
            workgroup_size, workgroup_size_overrides: None, function: b.finish(), mesh_info: None,
            task_payload: None, incoming_ray_payload: None,
        });
        Ok(rows)
    }

    fn cube_direction(&mut self, b: &mut FnBuilder, face: E, uv: [E; 2], at: Span) -> Res<E> {
        let one = b.literal(L::F32(1.0));
        let two = b.literal(L::F32(2.0));
        let [x, y] = uv.map(|v| {
            let doubled = b.bin(BinOp::Mul, v, two);
            b.bin(BinOp::Sub, doubled, one)
        });
        let (nx, ny, minus) = (neg(b, x), neg(b, y), b.literal(L::F32(-1.0)));
        let ty = self.ir_type(&Ty::VecN(3), at)?;
        let ptr = b.temp(ty);
        let mut cases = Vec::new();
        for (i, v) in [[one, ny, nx], [minus, ny, x], [x, one, y], [x, minus, ny], [x, ny, one], [nx, ny, minus]].into_iter().enumerate() {
            b.push_block();
            let vector = b.push_expr(X::Compose { ty, components: v.to_vec() });
            b.store(ptr, vector);
            let value = if i == 5 { SwitchValue::Default } else { SwitchValue::U32(i as u32) };
            cases.push(SwitchCase { value, body: b.pop_block(), fall_through: false });
        }
        b.push_stmt(S::Switch { selector: face, cases });
        let d = b.load(ptr);
        Ok(b.math(M::Normalize, d, &[]))
    }

    fn global(&mut self, name: &str, space: AddressSpace, group: u32, binding: u32, ty: H, at: Span) -> Handle<GlobalVariable> {
        let span = self.out.spans.record(at);
        self.out.module.global_variables.append(GlobalVariable {
            name: Some(name.into()), space, binding: Some(ResourceBinding { group, binding }), ty,
            init: None, memory_decorations: Default::default(),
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
            self.params = Some(var);
            var
        };
        let base = b.push_expr(X::GlobalVariable(global));
        let index = b.literal(L::U32(slot));
        let pointer = b.push_expr(X::Access { base, index });
        Ok(b.load(pointer))
    }

    fn texture_global(&mut self, name: &str, bake: &BakeDecl, at: Span) -> Res<Handle<GlobalVariable>> {
        if let Some(&var) = self.textures.get(name) { return Ok(var); }
        let index = self.p.bakes.keys().position(|&k| k == name)
            .ok_or_else(|| error(at, format!("unknown baked texture {name}")))?;
        let dim = match bake.dim {
            TexDim::D2(..) => ImageDimension::D2,
            TexDim::D3(..) => ImageDimension::D3,
            TexDim::Cube(_) => ImageDimension::Cube,
        };
        let ty = types::sampled_image(&mut self.out.module, dim, false, ScalarKind::Float, false);
        let symbol = format!("{}{name}", crate::bake_tex::SAMPLE_TEXTURE_PREFIX);
        let var = self.global(&symbol, AddressSpace::Handle, 3, index as u32 + 3, ty, at);
        self.textures.insert(name.to_owned(), var);
        Ok(var)
    }

    fn sampler_global(&mut self, at: Span) -> Handle<GlobalVariable> {
        if let Some(var) = self.sampler { return var; }
        let ty = types::sampler(&mut self.out.module, false);
        let var = self.global("loft_bake_sampler", AddressSpace::Handle, 3, 2, ty, at);
        self.sampler = Some(var);
        var
    }

    fn sample_texture(&mut self, b: &mut FnBuilder, args: &[Arg], ty: &Ty, at: Span) -> Res<E> {
        let [tex_arg, coord_arg, rest @ ..] = args else {
            return Err(error(at, "sample requires a texture name and coordinate"));
        };
        let ExprKind::Name(tex_name) = &tex_arg.value.kind else {
            return Err(error(tex_arg.value.span, "expected a baked texture name"));
        };
        let bake = *self.p.bakes.get(tex_name.as_str())
            .ok_or_else(|| error(tex_arg.value.span, format!("unknown baked texture {tex_name}")))?;
        let tex_var = self.texture_global(tex_name, bake, at)?;
        let coord = self.expr(b, &coord_arg.value, None)?;
        let lod = rest.first().map(|a| self.expr(b, &a.value, Some(&Ty::F32))).transpose()?;
        let image = b.push_expr(X::GlobalVariable(tex_var));
        let texel = if bake.format.name == "r32float" || self.stage == Some(ShaderStage::Compute) {
            let vec_size = match bake.dim {
                TexDim::D2(..) => VectorSize::Bi,
                TexDim::D3(..) => VectorSize::Tri,
                TexDim::Cube(_) => return Err(error(at, "cube texture load requires a filterable sampler")),
            };
            let levels = b.image_query(image, ImageQuery::NumLevels);
            let one_u = b.literal(L::U32(1));
            let max_level_u = b.bin(BinOp::Sub, levels, one_u);
            let max_level_f = cast(b, max_level_u, ScalarKind::Float);
            let zero_f = b.literal(L::F32(0.0));
            let lod_f = lod.unwrap_or(zero_f);
            let rounded = b.math(M::Round, lod_f, &[]);
            let clamped_f = b.math(M::Clamp, rounded, &[zero_f, max_level_f]);
            let level = cast(b, clamped_f, ScalarKind::Sint);
            let size_u = b.image_query(image, ImageQuery::Size { level: Some(level) });
            let size_i = cast(b, size_u, ScalarKind::Sint);
            let size_f = cast(b, size_u, ScalarKind::Float);
            let scaled = b.bin(BinOp::Mul, coord, size_f);
            let floored = b.math(M::Floor, scaled, &[]);
            let coord_i = cast(b, floored, ScalarKind::Sint);
            let zero_i = b.literal(L::I32(0));
            let zero_vi = b.push_expr(X::Splat { size: vec_size, value: zero_i });
            let one_i = b.literal(L::I32(1));
            let one_vi = b.push_expr(X::Splat { size: vec_size, value: one_i });
            let max_i = b.bin(BinOp::Sub, size_i, one_vi);
            let pixel = b.math(M::Clamp, coord_i, &[zero_vi, max_i]);
            b.image_load(image, pixel, None, None, Some(level))
        } else {
            let sampler_var = self.sampler_global(at);
            let sampler = b.push_expr(X::GlobalVariable(sampler_var));
            let level = lod.map_or(SampleLevel::Zero, SampleLevel::Exact);
            b.image_sample(image, sampler, coord, level)
        };
        Ok(if *ty == Ty::F32 { b.field(texel, 0) } else { texel })
    }

    fn block(&mut self, b: &mut FnBuilder, block: &Block, ret: &Ty) -> Res<bool> {
        for stmt in &block.stmts {
            if self.statement(b, stmt, ret)? { return Ok(true); }
        }
        Ok(false)
    }

    fn statement(&mut self, b: &mut FnBuilder, stmt: &Stmt, ret: &Ty) -> Res<bool> {
        let at = match stmt {
            Stmt::Let { name, .. } | Stmt::Map { name, .. } => name.span,
            Stmt::Assign { target, .. } => target.span,
            Stmt::If { cond, .. } | Stmt::Expr(cond) => cond.span,
            Stmt::Return(_, at) | Stmt::For { span: at, .. } | Stmt::Each { span: at, .. }
            | Stmt::Emit { span: at, .. } | Stmt::ImportTable { span: at, .. } => *at,
        };
        let span = self.out.spans.record(at);
        let old = std::mem::replace(&mut b.span, span);
        let result = self.stmt(b, stmt, ret, at);
        b.span = old;
        result
    }

    fn stmt(&mut self, b: &mut FnBuilder, stmt: &Stmt, ret: &Ty, at: Span) -> Res<bool> {
        match stmt {
            Stmt::Let { mutable, name, value, .. } => {
                let first = b.function.expressions.len();
                let v = self.expr(b, value, None)?;
                let local = if *mutable {
                    let ty = self.ir_type(self.ty(value)?, name.span)?;
                    let var = b.var(Some(name.name.clone()), ty);
                    let ptr = b.push_expr(X::LocalVariable(var));
                    b.store(ptr, v);
                    Local::Var(var)
                } else {
                    // Keep named loads visible to WGSL reflection even when the value has no later uses.
                    if v.index() >= first && !b.function.expressions[v].needs_pre_emit() {
                        b.function.named_expressions.insert(v, name.name.clone());
                    }
                    Local::Value(v)
                };
                b.bind(&name.name, local);
            }
            Stmt::Assign { target, op, value } => {
                let (ptr, physical) = self.place(b, target)?.ok_or_else(|| error(at, "expected an assignable shader location"))?;
                let ty = self.ty(target)?;
                let v = if let Some(op) = op {
                    let logical = self.ir_type(ty, at)?;
                    let old = self.read(b, ptr, physical, logical, at)?;
                    let rhs = self.expr(b, value, Some(ty))?;
                    b.bin(*op, old, rhs)
                } else { self.expr(b, value, Some(ty))? };
                let v = if *ty == Ty::Bool && self.out.module.types[physical].inner == T::Scalar(Scalar::U32) {
                    let zero = b.literal(L::U32(0));
                    let one = b.literal(L::U32(1));
                    b.push_expr(X::Select { condition: v, accept: one, reject: zero })
                } else { v };
                b.store(ptr, v);
            }
            Stmt::If { cond, then, otherwise } => {
                let condition = self.expr(b, cond, None)?;
                b.push_block();
                let yes = self.block(b, then, ret)?;
                let accept = b.pop_block();
                b.push_block();
                let no = otherwise.as_ref().map(|o| self.block(b, o, ret)).transpose()?.unwrap_or(false);
                let reject = b.pop_block();
                b.push_stmt(S::If { condition, accept, reject });
                return Ok(yes && no);
            }
            Stmt::For { var, lo, hi, body, .. } => {
                let ty = self.ty(lo)?;
                let h = self.ir_type(ty, at)?;
                let var_handle = b.var(Some(var.name.clone()), h);
                let ptr = b.push_expr(X::LocalVariable(var_handle));
                let first = self.expr(b, lo, None)?;
                b.store(ptr, first);
                b.push_block();
                // The upper bound is re-evaluated per iteration in the enclosing Loft scope.
                let i = b.load(ptr);
                let end = self.expr(b, hi, Some(ty))?;
                let condition = b.bin(BinOp::Ge, i, end);
                let mut accept = naga::Block::new();
                accept.push(S::Break, b.span);
                b.push_stmt(S::If { condition, accept, reject: naga::Block::new() });
                b.bind(&var.name, Local::Var(var_handle));
                self.block(b, body, ret)?;
                let body = b.pop_block();
                b.push_block();
                let i = b.load(ptr);
                let one = b.literal(if *ty == Ty::U32 { L::U32(1) } else { L::I32(1) });
                let next = b.bin(BinOp::Add, i, one);
                b.store(ptr, next);
                let continuing = b.pop_block();
                b.push_stmt(S::Loop { body, continuing, break_if: None });
            }
            Stmt::Return(value, _) => {
                let value = match value {
                    Some(e) if *self.ty(e)? == Ty::Void => { self.effect(b, e)?; None }
                    Some(e) => Some(self.expr(b, e, Some(ret))?),
                    None => None,
                };
                b.push_stmt(S::Return { value });
                return Ok(true);
            }
            Stmt::Expr(e) => self.effect(b, e)?,
            Stmt::Map { name, head, stages } => self.map(b, name, head, stages)?,
            Stmt::Each { .. } | Stmt::Emit { .. } | Stmt::ImportTable { .. } =>
                return Err(error(at, "stage-0 statement cannot be emitted as a shader")),
        }
        Ok(false)
    }

    fn effect(&mut self, b: &mut FnBuilder, e: &Expr) -> Res<()> {
        if *self.ty(e)? != Ty::Void { self.expr(b, e, None)?; return Ok(()); }
        let ExprKind::Call { callee, args } = &e.kind else { return Err(error(e.span, "expected a shader call")); };
        let old = std::mem::replace(&mut b.span, self.out.spans.record(e.span));
        self.call(b, callee, args, &Ty::Void, e.span)?;
        b.span = old;
        Ok(())
    }

    fn expr(&mut self, b: &mut FnBuilder, e: &Expr, expected: Option<&Ty>) -> Res<E> {
        if let Some((id, value)) = b.column && id == e.id { return Ok(value); }
        let checked = self.ty(e)?;
        let ty = if *checked == Ty::AbstractInt { expected.unwrap_or(checked) } else { checked };
        let old = std::mem::replace(&mut b.span, self.out.spans.record(e.span));
        let result = self.value(b, e, ty);
        b.span = old;
        result
    }

    fn value(&mut self, b: &mut FnBuilder, e: &Expr, ty: &Ty) -> Res<E> {
        let at = e.span;
        match &e.kind {
            ExprKind::Num { value, .. } => Ok(b.literal(number(ty, *value, at)?)),
            ExprKind::Bool(v) => Ok(b.literal(L::Bool(*v))),
            ExprKind::Name(_) | ExprKind::Member(..) | ExprKind::Index(..) => self.access(b, e, ty),
            ExprKind::Unary(op, arg) => {
                if *op == UnOp::Neg && matches!(ty, Ty::I32 | Ty::AbstractInt)
                    && let ExprKind::Num { value, .. } = arg.kind
                {
                    return Ok(b.literal(number(ty, -value, at)?));
                }
                let expr = self.expr(b, arg, Some(ty))?;
                let op = match op { UnOp::Neg => UnaryOperator::Negate, UnOp::Not => UnaryOperator::LogicalNot };
                Ok(b.push_expr(X::Unary { op, expr }))
            }
            ExprKind::Binary(op, a, c) => self.binary(b, *op, a, c, ty, at),
            ExprKind::Call { callee, args } => self.call(b, callee, args, ty, at)?
                .ok_or_else(|| error(at, "void call used as a value")),
            ExprKind::Ctor { args, .. } => {
                let mut values = Vec::new();
                for (i, a) in args.iter().enumerate() {
                    let want = if matches!(ty, Ty::Xform(..)) && i == 1 || width(ty).is_some() { Some(&Ty::F32) } else { None };
                    values.push(self.expr(b, &a.value, want)?);
                }
                if matches!(ty, Ty::Xform(..)) && let [point, angle] = values.as_slice() {
                    return self.yaw(b, ty, *point, *angle, at);
                }
                let value = self.vector_or_record(b, ty, args, values, at)?;
                Ok(if matches!(ty, Ty::Geo(Geo::Dir | Geo::Norm, _)) { b.math(M::Normalize, value, &[]) } else { value })
            }
            ExprKind::If { condition, then, otherwise, cases } => {
                let selector = self.expr(b, condition, None)?;
                let h = self.ir_type(ty, at)?;
                let ptr = b.temp(h);
                let stmt = if let Some(cases) = cases {
                    self.switch(b, selector, self.ty(condition)?, cases, then, otherwise, (ptr, ty))?
                } else {
                    let accept = self.arm(b, then, ptr, ty)?;
                    let reject = self.arm(b, otherwise, ptr, ty)?;
                    S::If { condition: selector, accept, reject }
                };
                b.push_stmt(stmt);
                Ok(b.load(ptr))
            }
            ExprKind::Unproved { body, .. } if body.body.stmts.is_empty() => self.expr(b, &body.value, Some(ty)),
            ExprKind::Unproved { body, .. } => {
                let h = self.ir_type(ty, at)?;
                let ptr = b.temp(h);
                let body = self.arm(b, body, ptr, ty)?;
                b.push_stmt(S::Block(body));
                Ok(b.load(ptr))
            }
            ExprKind::FiniteDiff { function, parameter, args } => {
                let f = self.p.fns.get(function.name.as_str()).copied().ok_or_else(|| error(at, "unknown differentiated function"))?;
                let param = loft_check::finite_diff_parameter(f, parameter);
                let handle = self.function(f)?;
                let mut args = self.operands(b, ParameterList::Function(f), args, at)?;
                let orig = args[param];
                let step = loft_check::FINITE_DIFF_STEP;
                let h = b.literal(L::F32(step));
                args[param] = b.bin(BinOp::Add, orig, h);
                let hi = b.call(handle, args.clone(), true).expect("checked finite difference");
                args[param] = b.bin(BinOp::Sub, orig, h);
                let lo = b.call(handle, args, true).expect("checked finite difference");
                let diff = b.bin(BinOp::Sub, hi, lo);
                let denom = b.literal(L::F32(2.0 * step));
                let denom = if let Some(size) = width(ty) { b.push_expr(X::Splat { size: vector_size(size, at)?, value: denom }) } else { denom };
                Ok(b.bin(BinOp::Div, diff, denom))
            }
            ExprKind::String(_) => Err(error(at, "strings are stage-0 values")),
        }
    }

    fn arm(&mut self, b: &mut FnBuilder, arm: &ExprBlock, ptr: E, ty: &Ty) -> Res<naga::Block> {
        b.push_block();
        if !self.block(b, &arm.body, &Ty::Void)? {
            let value = self.expr(b, &arm.value, Some(ty))?;
            b.store(ptr, value);
        }
        Ok(b.pop_block())
    }

    #[allow(clippy::too_many_arguments)]
    fn switch(&mut self, b: &mut FnBuilder, mut selector: E, key_ty: &Ty, cases: &MatchCases,
        first: &ExprBlock, fallback: &ExprBlock, (ptr, ty): (E, &Ty)) -> Res<S>
    {
        let key = selector;
        if *key_ty == Ty::F32 { selector = b.literal(L::U32(0)); }
        let mut out = Vec::new();
        for (i, ((pattern, at), expr)) in cases.arms(&first.value).enumerate() {
            let tag = i as u32 + 1;
            let value = match key_ty {
                Ty::F32 => {
                    let literal = b.literal(L::F32(pattern as f32));
                    let condition = b.bin(BinOp::Eq, key, literal);
                    let accept = b.literal(L::U32(tag));
                    selector = b.push_expr(X::Select { condition, accept, reject: selector });
                    SwitchValue::U32(tag)
                }
                Ty::U32 => SwitchValue::U32(pattern as u32),
                Ty::I32 | Ty::AbstractInt => SwitchValue::I32(pattern as i32),
                Ty::Void | Ty::Bool | Ty::VecN(_) | Ty::Geo(..) | Ty::Xform(..) | Ty::Map(..) | Ty::Row(_)
                | Ty::Struct(_) | Ty::Array(..) | Ty::Frame(_) | Ty::Bsdf | Ty::Id(_) | Ty::Table(_) | Ty::Verdict =>
                    return Err(error(at, format!("unsupported switch selector {key_ty}"))),
            };
            // Build all float selector expressions in the parent block before emitting the switch.
            let body = if i == 0 { self.arm(b, first, ptr, ty)? } else {
                b.push_block();
                let value = self.expr(b, expr, Some(ty))?;
                b.store(ptr, value);
                b.pop_block()
            };
            out.push(SwitchCase { value, body, fall_through: false });
        }
        out.push(SwitchCase { value: SwitchValue::Default, body: self.arm(b, fallback, ptr, ty)?, fall_through: false });
        Ok(S::Switch { selector, cases: out })
    }

    fn place(&mut self, b: &mut FnBuilder, e: &Expr) -> Res<Option<(E, H)>> {
        let pair = match &e.kind {
            ExprKind::Name(name) => match b.lookup(name) {
                Some(&Local::Var(h)) => (b.push_expr(X::LocalVariable(h)), b.function.local_variables[h].ty),
                Some(&Local::Global(h)) => (b.push_expr(X::GlobalVariable(h)), self.out.module.global_variables[h].ty),
                Some(Local::Value(_) | Local::Map(..)) | None => return Ok(None),
            },
            ExprKind::Member(base, member) => {
                // A failed place probe must leave index expressions unevaluated.
                let ty = self.ty(base)?;
                if width(ty).is_some() { return Ok(None); }
                let Some((ptr, base)) = self.place(b, base)? else { return Ok(None); };
                let T::Struct { members, .. } = &self.out.module.types[base].inner else { return Ok(None); };
                let name = if matches!(ty, Ty::Frame(_)) { frame_field(&member.name) } else { &member.name };
                let (i, m) = members.iter().enumerate().find(|(_, m)| m.name.as_deref() == Some(name))
                    .ok_or_else(|| error(member.span, "unknown shader member"))?;
                (b.field(ptr, i as u32), m.ty)
            }
            ExprKind::Index(base, index) => {
                if width(self.ty(base)?).is_some() { return Ok(None); }
                let Some((ptr, base)) = self.place(b, base)? else { return Ok(None); };
                let T::Array { base: item, .. } = self.out.module.types[base].inner else { return Ok(None); };
                let index = self.expr(b, index, None)?;
                (b.push_expr(X::Access { base: ptr, index }), item)
            }
            ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::String(_) | ExprKind::Unary(..)
            | ExprKind::Binary(..) | ExprKind::Ctor { .. } | ExprKind::Call { .. } | ExprKind::If { .. }
            | ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } => return Ok(None),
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
            ExprKind::Index(base, index) => {
                let base = self.expr(b, base, None)?;
                let index = self.expr(b, index, None)?;
                Ok(b.push_expr(X::Access { base, index }))
            }
            ExprKind::Member(base, member) => {
                let v = self.expr(b, base, None)?;
                let ty = self.ty(base)?;
                if width(ty).is_some() {
                    let mut pattern = [SwizzleComponent::X; 4];
                    let len = member.name.len();
                    if !(1..=4).contains(&len) { return Err(error(member.span, "invalid swizzle length")); }
                    for (lane, c) in pattern.iter_mut().zip(member.name.bytes()) {
                        *lane = match c {
                            b'x' | b'r' => SwizzleComponent::X, b'y' | b'g' => SwizzleComponent::Y,
                            b'z' | b'b' => SwizzleComponent::Z, b'w' | b'a' => SwizzleComponent::W,
                            _ => return Err(error(member.span, "invalid swizzle component")),
                        };
                    }
                    return Ok(if len == 1 { b.field(v, pattern[0] as u32) }
                        else { b.push_expr(X::Swizzle { size: vector_size(len as u8, member.span)?, vector: v, pattern }) });
                }
                let h = self.ir_type(ty, base.span)?;
                let name = if matches!(ty, Ty::Frame(_)) { frame_field(&member.name) } else { &member.name };
                let T::Struct { members, .. } = &self.out.module.types[h].inner else { return Err(error(member.span, "expected a shader record")); };
                let i = members.iter().position(|f| f.name.as_deref() == Some(name)).ok_or_else(|| error(member.span, "unknown shader member"))?;
                Ok(b.field(v, i as u32))
            }
            ExprKind::Num { .. } | ExprKind::Bool(_) | ExprKind::String(_) | ExprKind::Unary(..)
            | ExprKind::Binary(..) | ExprKind::Ctor { .. } | ExprKind::Call { .. } | ExprKind::If { .. }
            | ExprKind::Unproved { .. } | ExprKind::FiniteDiff { .. } => Err(error(e.span, "expected a shader access")),
        }
    }

    fn read(&self, b: &mut FnBuilder, ptr: E, physical: H, logical: H, at: Span) -> Res<E> {
        match (&self.out.module.types[physical].inner, &self.out.module.types[logical].inner) {
            (T::Scalar(Scalar::U32), T::Scalar(Scalar::BOOL)) => {
                let value = b.load(ptr);
                let zero = b.literal(L::U32(0));
                Ok(b.bin(BinOp::Ne, value, zero))
            }
            (T::Atomic(a), T::Scalar(c)) if a == c => Ok(b.load(ptr)),
            _ if physical == logical => Ok(b.load(ptr)),
            (T::Struct { members: src, .. }, T::Struct { members: dst, .. }) if src.len() == dst.len() => {
                let mut components = Vec::new();
                for (i, (src, dst)) in src.iter().zip(dst).enumerate() {
                    let ptr = b.field(ptr, i as u32);
                    components.push(self.read(b, ptr, src.ty, dst.ty, at)?);
                }
                Ok(b.push_expr(X::Compose { ty: logical, components }))
            }
            (T::Array { base: src, size: ArraySize::Constant(n), .. }, T::Array { base: dst, size: ArraySize::Constant(m), .. }) if n == m => {
                let mut components = Vec::new();
                for i in 0..n.get() {
                    let ptr = b.field(ptr, i);
                    components.push(self.read(b, ptr, *src, *dst, at)?);
                }
                Ok(b.push_expr(X::Compose { ty: logical, components }))
            }
            _ => Err(error(at, "storage and shader value representations differ")),
        }
    }

    fn name(&mut self, b: &mut FnBuilder, name: &str, ty: &Ty, at: Span) -> Res<E> {
        if let Some(&Local::Value(v) | &Local::Map(v, _)) = b.lookup(name) { return Ok(v); }
        if name == "time" {
            let frame = self.frame(at)?;
            let ptr = b.push_expr(X::GlobalVariable(frame));
            let eye = b.field(ptr, 2);
            let time = b.field(eye, 3);
            return Ok(b.load(time));
        }
        if name == "SceneWorld" { return Ok(b.literal(L::U32(0))); }
        if let Some(i) = self.p.worlds.keys().position(|&n| n == name) { return Ok(b.literal(L::U32(i as u32 + 1))); }
        if let Some(c) = self.p.consts.get(name).copied() {
            if let Some(slot) = self.p.param_slot(name) {
                let row = self.parameter(b, slot as u32, at)?;
                return Ok(b.field(row, 0));
            }
            if !self.constants.insert(name.into()) { return Err(error(at, "cyclic shader constant")); }
            let locals = std::mem::take(&mut b.locals);
            let result = self.expr(b, &c.value, Some(ty));
            b.locals = locals;
            self.constants.remove(name);
            return result;
        }
        Err(error(at, format!("unbound shader value {name}")))
    }

    fn binary(&mut self, b: &mut FnBuilder, op: BinOp, lhs: &Expr, rhs: &Expr, ty: &Ty, at: Span) -> Res<E> {
        let (lt, rt) = (self.ty(lhs)?, self.ty(rhs)?);
        if matches!(lt, Ty::Map(..)) {
            return self.map_apply(b, lhs, rhs, at);
        }
        if matches!(lt, Ty::Xform(..)) {
            let left = self.expr(b, lhs, None)?;
            let right = self.expr(b, rhs, None)?;
            return self.transform(b, left, right, rt, ty, at);
        }
        let vec = width(lt).or_else(|| width(rt));
        let expected = if vec.is_some() { Some(&Ty::F32) }
            else { numeric(ty).or_else(|| numeric(lt)).or_else(|| numeric(rt)) };
        let mut left = self.expr(b, lhs, expected)?;
        if matches!(op, BinOp::And | BinOp::Or) {
            let ptr = b.temp(self.ir_type(&Ty::Bool, at)?);
            b.store(ptr, left);
            b.push_block();
            let value = self.expr(b, rhs, None)?;
            b.store(ptr, value);
            let branch = b.pop_block();
            let empty = naga::Block::new();
            let (accept, reject) = if op == BinOp::And { (branch, empty) } else { (empty, branch) };
            b.push_stmt(S::If { condition: left, accept, reject });
            return Ok(b.load(ptr));
        }
        let shift = matches!(op, BinOp::Shl | BinOp::Shr);
        let mut right = self.expr(b, rhs, if shift { Some(&Ty::U32) } else { expected })?;
        if shift && matches!(rt, Ty::I32) { right = cast(b, right, ScalarKind::Uint); }
        if let Some(n) = vec {
            let size = vector_size(n, at)?;
            for (value, t) in [(&mut left, lt), (&mut right, rt)] {
                if width(t).is_none() { *value = broadcast(b, *value, t, size); }
            }
        }
        let value = b.bin(op, left, right);
        if vec.is_some() && matches!(op, BinOp::Eq | BinOp::Ne) {
            let fun = if op == BinOp::Eq { RelationalFunction::All } else { RelationalFunction::Any };
            return Ok(b.push_expr(X::Relational { fun, argument: value }));
        }
        Ok(value)
    }

    fn operands(&mut self, b: &mut FnBuilder, params: ParameterList<'a>, args: &[Arg], at: Span) -> Res<Vec<E>> {
        let (params, declarations): (_, Vec<_>) = match params {
            ParameterList::Function(f) => (ParameterList::Function(f), f.params.iter().map(|p| p.ty.as_ref()).collect()),
            ParameterList::Struct(fields) => (ParameterList::Struct(fields), fields.iter().map(|f| Some(&f.ty)).collect()),
        };
        let slots = bind_arguments(params, args, at, |i| struct_fields(self.p, self.ty(&args[i].value)?, args[i].value.span))?;
        let expected = declarations.into_iter().map(|t| t.map(|t| resolve(self.p, t)).transpose()).collect::<Res<Vec<_>>>()?;
        let mut by_source = vec![None; args.len()];
        for (slot, want) in slots.iter().zip(&expected) {
            if let Argument::Supplied(i) = *slot { by_source[i] = want.as_ref(); }
        }
        let values = args.iter().zip(by_source).map(|(arg, ty)| self.expr(b, &arg.value, ty)).collect::<Res<Vec<_>>>()?;
        slots.into_iter().zip(&expected).map(|(slot, want)| match slot {
            Argument::Supplied(i) => Ok(values[i]),
            Argument::Spread { argument, field } => Ok(b.field(values[argument], field as u32)),
            Argument::Default(_, e) => {
                let locals = std::mem::take(&mut b.locals);
                let value = self.expr(b, e, want.as_ref());
                b.locals = locals;
                value
            }
        }).collect()
    }

    fn call(&mut self, b: &mut FnBuilder, id: &Ident, args: &[Arg], ty: &Ty, at: Span) -> Res<Option<E>> {
        if let Some(&(_, fields)) = self.p.structs.get(id.name.as_str()) {
            let values = self.operands(b, ParameterList::Struct(fields), args, at)?;
            return self.compose(b, ty, values, at).map(Some);
        }
        if let Some(f) = self.p.fns.get(id.name.as_str()).copied() {
            if *ty == Ty::Bsdf { return Err(error(at, "use a static material lobe list to lower a BSDF")); }
            let handle = self.function(f)?;
            let args = self.operands(b, ParameterList::Function(f), args, at)?;
            return Ok(b.call(handle, args, *ty != Ty::Void));
        }
        let name = builtin_name(&id.name);
        match (name, args) {
            ("global_id", [axis]) => {
                let Some(&Local::Value(base)) = b.lookup("#global_id") else { return Err(error(at, "global_id requires a compute entry")); };
                let index = self.expr(b, &axis.value, Some(&Ty::U32))?;
                return Ok(Some(b.push_expr(X::Access { base, index })));
            }
            ("workgroup_barrier", []) => {
                b.push_stmt(S::ControlBarrier(naga::Barrier::WORK_GROUP));
                return Ok(None);
            }
            ("atomic_add", [dst, val]) => {
                let (pointer, h) = self.place(b, &dst.value)?.ok_or_else(|| error(at, "invalid atomic destination"))?;
                if !matches!(self.out.module.types[h].inner, T::Atomic(_)) { return Err(error(at, "expected an atomic field")); }
                let value = self.expr(b, &val.value, Some(self.ty(&dst.value)?))?;
                b.push_stmt(S::Atomic { pointer, fun: naga::AtomicFunction::Add, value, result: None });
                return Ok(None);
            }
            ("any" | "all", [arg]) => {
                let argument = self.expr(b, &arg.value, None)?;
                let fun = if name == "any" { RelationalFunction::Any } else { RelationalFunction::All };
                return Ok(Some(b.push_expr(X::Relational { fun, argument })));
            }
            ("sun_color" | "sky_zenith" | "sky_horizon" | "has_sky", []) => {
                let slot = match name { "sun_color" => 0, "sky_horizon" => 2, _ => 1 };
                let value = self.parameter(b, slot, at)?;
                if name == "has_sky" {
                    let flag = b.field(value, 3);
                    let zero = b.literal(L::F32(0.0));
                    return Ok(Some(b.bin(BinOp::Ne, flag, zero)));
                }
                use SwizzleComponent::{X as Xc, Y as Yc, Z as Zc};
                return Ok(Some(b.push_expr(X::Swizzle {
                    size: VectorSize::Tri, vector: value, pattern: [Xc, Yc, Zc, Xc],
                })));
            }
            ("sample" | "sample_lod", _) => return self.sample_texture(b, args, ty, at).map(Some),
            _ => {}
        }
        let spec = lookup(name).ok_or_else(|| error(at, format!("unsupported shader call {name}")))?;
        if !(usize::from(spec.min_arity)..=usize::from(spec.max_arity)).contains(&args.len()) {
            return Err(error(at, format!("invalid arity for {name}")));
        }
        if spec.id == Builtin::LoftZero {
            let h = self.ir_type(ty, at)?;
            return Ok(Some(b.push_expr(X::ZeroValue(h))));
        }
        let mut a = Vec::with_capacity(args.len());
        for arg in args {
            let expected = match spec.sig {
                SigRule::Poly(PolyRule::VectorConstructor(_) | PolyRule::Place) => Some(&Ty::F32),
                SigRule::Fixed(_, _) if let ExprKind::Num { value, .. } = arg.value.kind
                    && value > f64::from(i32::MAX) && matches!(spec.id, Builtin::U32 | Builtin::F32) =>
                    Some(if spec.id == Builtin::U32 { &Ty::U32 } else { &Ty::F32 }),
                SigRule::Poly(PolyRule::Componentwise | PolyRule::Mix | PolyRule::Select) =>
                    if width(ty).is_some() { Some(&Ty::F32) } else { numeric(ty) },
                SigRule::Fixed(shapes, _) if shapes.get(a.len()) == Some(&loft_builtins::ArgShape::Float) => Some(&Ty::F32),
                SigRule::Fixed(..) | SigRule::Poly(_) => None,
            };
            let t = self.ty(&arg.value)?;
            let mut value = self.expr(b, &arg.value, expected)?;
            if let SigRule::Poly(PolyRule::Componentwise | PolyRule::Mix) = spec.sig
                && let Some(n) = width(ty) && width(t).is_none()
            {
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
            (Builtin::Vec2 | Builtin::Vec2f | Builtin::Vec3 | Builtin::Vec3f | Builtin::Vec4 | Builtin::Vec4f
            | Builtin::FrameAxes, _) => self.vector_or_record(b, ty, args, a, at)?,
            (Builtin::F32, _) => cast(b, x, ScalarKind::Float),
            (Builtin::I32, _) => cast(b, x, ScalarKind::Sint),
            (Builtin::U32, _) => cast(b, x, ScalarKind::Uint),
            (Builtin::Coords | Builtin::LoftVec, _) => x,
            (Builtin::Select | Builtin::Conditional, _) => {
                if width(ty).is_some() || matches!(ty, Ty::Bool | Ty::U32 | Ty::I32 | Ty::AbstractInt | Ty::F32 | Ty::Id(_)) {
                    b.push_expr(X::Select { condition: a[2], accept: a[1], reject: x })
                } else {
                    let ptr = b.temp(self.ir_type(ty, at)?);
                    b.store(ptr, x);
                    b.push_block();
                    b.store(ptr, a[1]);
                    let accept = b.pop_block();
                    b.push_stmt(S::If { condition: a[2], accept, reject: naga::Block::new() });
                    b.load(ptr)
                }
            }
            (Builtin::Place, _) => {
                let angle = a.get(1).copied().unwrap_or_else(|| b.literal(L::F32(0.0)));
                self.yaw(b, ty, x, angle, at)?
            }
            (Builtin::Inv, _) => {
                let r = b.field(x, 0);
                let r = b.math(M::Transpose, r, &[]);
                let t = b.field(x, 1);
                let t = b.bin(BinOp::Mul, r, t);
                let t = neg(b, t);
                self.compose(b, ty, vec![r, t], at)?
            }
            _ => return Err(error(at, format!("unsupported shader builtin {name}"))),
        };
        Ok(Some(value))
    }

    fn vector_or_record(&mut self, b: &mut FnBuilder, ty: &Ty, args: &[Arg], components: Vec<E>, at: Span) -> Res<E> {
        if let (Some(n), [arg], [value]) = (width(ty), args, components.as_slice()) {
            if width(self.ty(&arg.value)?).is_some() { return Ok(*value); }
            return Ok(b.push_expr(X::Splat { size: vector_size(n, at)?, value: *value }));
        }
        self.compose(b, ty, components, at)
    }

    fn compose(&mut self, b: &mut FnBuilder, ty: &Ty, components: Vec<E>, at: Span) -> Res<E> {
        let ty = self.ir_type(ty, at)?;
        Ok(b.push_expr(X::Compose { ty, components }))
    }

    fn yaw(&mut self, b: &mut FnBuilder, ty: &Ty, point: E, angle: E, at: Span) -> Res<E> {
        let s = b.math(M::Sin, angle, &[]);
        let c = b.math(M::Cos, angle, &[]);
        let ns = neg(b, s);
        let zero = b.literal(L::F32(0.0));
        let one = b.literal(L::F32(1.0));
        let mut cols = Vec::new();
        for col in [[c, zero, ns], [zero, one, zero], [s, zero, c]] {
            cols.push(self.compose(b, &Ty::VecN(3), col.to_vec(), at)?);
        }
        let matrix = insert(&mut self.out.module, T::Matrix {
            columns: VectorSize::Tri, rows: VectorSize::Tri, scalar: Scalar::F32,
        });
        let r = b.push_expr(X::Compose { ty: matrix, components: cols });
        self.compose(b, ty, vec![r, point], at)
    }

    fn transform(&mut self, b: &mut FnBuilder, a: E, c: E, rt: &Ty, ty: &Ty, at: Span) -> Res<E> {
        let r = b.field(a, 0);
        if matches!(rt, Ty::Xform(..)) {
            let cr = b.field(c, 0);
            let rot = b.bin(BinOp::Mul, r, cr);
            let ct = b.field(c, 1);
            let ct = b.bin(BinOp::Mul, r, ct);
            let t = b.field(a, 1);
            let t = b.bin(BinOp::Add, ct, t);
            return self.compose(b, ty, vec![rot, t], at);
        }
        let value = b.bin(BinOp::Mul, r, c);
        if matches!(rt, Ty::Geo(Geo::Pt, _)) {
            let t = b.field(a, 1);
            return Ok(b.bin(BinOp::Add, value, t));
        }
        Ok(value)
    }

    fn map(&mut self, b: &mut FnBuilder, name: &Ident, head: &Expr, stages: &[(Ident, Vec<Expr>)]) -> Res<()> {
        let mut ops: Vec<(&Ident, &[Expr])> = Vec::new();
        let point = if let ExprKind::Call { callee, args } = &head.kind && MAP_OPS.contains(&callee.name.as_str()) {
            let [point] = args.as_slice() else { return Err(error(head.span, "a map head takes one point")); };
            ops.push((callee, &[]));
            &point.value
        } else { head };
        ops.extend(stages.iter().map(|(id, args)| (id, args.as_slice())));
        let mut point = self.expr(b, point, None)?;
        let mut lowered = Vec::new();
        for (id, args) in ops {
            let stage = match (id.name.as_str(), args) {
                ("mirror_x", []) => {
                    let x = b.field(point, 0);
                    let zero = b.literal(L::F32(0.0));
                    let condition = b.bin(BinOp::Ge, x, zero);
                    let accept = b.literal(L::F32(1.0));
                    let reject = b.literal(L::F32(-1.0));
                    let cell = b.push_expr(X::Select { condition, accept, reject });
                    let x = b.math(M::Abs, x, &[]);
                    let y = b.field(point, 1);
                    let z = b.field(point, 2);
                    point = self.compose(b, &Ty::VecN(3), vec![x, y, z], id.span)?;
                    lowered.push(MapStage::Mirror(cell));
                    continue;
                }
                ("translate", [v]) => MapStage::Translate(self.expr(b, v, None)?),
                (axis @ ("rot_x" | "rot_y" | "rot_z"), [angle]) => {
                    let axis = ["rot_x", "rot_y", "rot_z"].iter().position(|&op| op == axis).expect("known rotation");
                    MapStage::Rotate(axis, self.expr(b, angle, Some(&Ty::F32))?)
                }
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
        let point = matches!(self.ty(value)?, Ty::Geo(Geo::Pt, _));
        let mut value = self.expr(b, value, None)?;
        for stage in stages { value = self.map_stage(b, stage, value, point, inverse, at)?; }
        Ok(value)
    }

    fn map_stage(&mut self, b: &mut FnBuilder, stage: MapStage, value: E, point: bool, inverse: bool, at: Span) -> Res<E> {
        match stage {
            MapStage::Translate(t) if point => Ok(b.bin(if inverse { BinOp::Sub } else { BinOp::Add }, value, t)),
            MapStage::Translate(_) => Ok(value),
            MapStage::Mirror(cell) => {
                let one = b.literal(L::F32(1.0));
                let scale = self.compose(b, &Ty::VecN(3), vec![cell, one, one], at)?;
                Ok(b.bin(BinOp::Mul, value, scale))
            }
            MapStage::Rotate(axis, angle) => {
                let angle = if inverse { neg(b, angle) } else { angle };
                let s = b.math(M::Sin, angle, &[]);
                let c = b.math(M::Cos, angle, &[]);
                let mut lanes = [0, 1, 2].map(|i| b.field(value, i));
                let [i, j] = [[1, 2], [0, 2], [0, 1]][axis];
                let ci = b.bin(BinOp::Mul, c, lanes[i]);
                let sj = b.bin(BinOp::Mul, s, lanes[j]);
                let cj = b.bin(BinOp::Mul, c, lanes[j]);
                let si = b.bin(BinOp::Mul, s, lanes[i]);
                lanes[i] = b.bin(BinOp::Add, ci, sj);
                lanes[j] = b.bin(BinOp::Sub, cj, si);
                self.compose(b, &Ty::VecN(3), lanes.to_vec(), at)
            }
        }
    }
}

fn bake_axis(b: &mut FnBuilder, lane: E, extent: u32) -> E {
    let f = cast(b, lane, ScalarKind::Float);
    let half = b.literal(L::F32(0.5));
    let num = b.bin(BinOp::Add, f, half);
    let den = b.literal(L::F32(extent as f32));
    b.bin(BinOp::Div, num, den)
}

fn bake_guard(b: &mut FnBuilder, condition: E, exit: S) {
    let mut accept = naga::Block::new();
    accept.push(exit, b.span);
    b.push_stmt(S::If { condition, accept, reject: naga::Block::new() });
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

fn width(ty: &Ty) -> Option<u8> {
    if let Ty::VecN(n) = ty { Some(*n) } else if matches!(ty, Ty::Geo(..)) { Some(3) } else { None }
}

fn numeric(ty: &Ty) -> Option<&Ty> {
    matches!(ty, Ty::U32 | Ty::I32 | Ty::F32).then_some(ty)
}

fn number(ty: &Ty, n: f64, at: Span) -> Res<L> {
    let valid = match (ty, n) {
        (Ty::F32, n) if (n as f32).is_finite() => L::F32(n as f32),
        (Ty::U32 | Ty::Id(_), n) if (0.0..=f64::from(u32::MAX)).contains(&n) => L::U32(n as u32),
        (Ty::I32 | Ty::AbstractInt, n) if (f64::from(i32::MIN)..=f64::from(i32::MAX)).contains(&n) => L::I32(n as i32),
        _ => return Err(error(at, format!("numeric literal cannot be represented as {ty}"))),
    };
    Ok(valid)
}

fn neg(b: &mut FnBuilder, expr: E) -> E { b.push_expr(X::Unary { op: UnaryOperator::Negate, expr }) }

fn cast(b: &mut FnBuilder, expr: E, kind: ScalarKind) -> E { b.push_expr(X::As { expr, kind, convert: Some(4) }) }

fn broadcast(b: &mut FnBuilder, value: E, ty: &Ty, size: VectorSize) -> E {
    let value = if matches!(ty, Ty::I32 | Ty::U32) { cast(b, value, ScalarKind::Float) } else { value };
    b.push_expr(X::Splat { size, value })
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
