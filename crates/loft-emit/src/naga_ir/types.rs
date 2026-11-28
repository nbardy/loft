use super::error;
use loft_check::{Prog, check::Ck};
use loft_ir::{Code, Diag, Res, Span, StructLayout};
use loft_parse::ast::{Ty, TyExpr};
use naga::{
    ArraySize, Binding, BuiltIn, Handle, ImageClass, ImageDimension, Interpolation, Module, Scalar,
    ScalarKind, Span as IrSpan, StorageAccess, StorageFormat, StructMember, Type, TypeInner as T,
    VectorSize,
};
use naga::proc::{Alignment, Layouter};
use std::{collections::BTreeMap, num::NonZeroU32};

pub(super) type H = Handle<Type>;

#[derive(Clone, Copy)]
pub(super) enum IoRole {
    VertexIn,
    VertexOut,
    FragmentIn,
    FragmentOut,
}

#[derive(Default)]
pub(super) struct TypeCache {
    records: BTreeMap<(String, bool), Option<H>>,
    layout: Layouter,
}

pub(super) fn resolve(p: &Prog<'_>, ty: &TyExpr) -> Res<Ty> {
    Ck::new(p, &mut Vec::new()).resolve(ty, true)
}

/// The stride and member offsets of an authored storage row.
pub fn struct_layout(p: &Prog<'_>, row: &str, span: Span) -> Res<StructLayout> {
    let mut m = Module::default();
    let ty = TypeCache::default().storage(&mut m, p, row, row, &BTreeMap::new(), span)?;
    let T::Array { base, stride, .. } = m.types[ty].inner else { unreachable!("storage array") };
    let T::Struct { members, .. } = &m.types[base].inner else {
        return Err(error(span, format!("expected a storage record, found {row}")));
    };
    let offsets = members.iter().map(|m| m.offset).collect();
    m.global_variables.append(naga::GlobalVariable {
        name: None, space: naga::AddressSpace::Storage { access: StorageAccess::LOAD },
        binding: Some(naga::ResourceBinding { group: 1, binding: 0 }), ty,
        init: None, memory_decorations: Default::default(),
    }, IrSpan::UNDEFINED);
    super::validate(&m).map_err(|e| Diag::new(Code::E003, span, format!("invalid storage row {row}: {e}"),
        "declare a WGSL host-shareable row"))?;
    Ok(StructLayout { stride_bytes: stride, offsets })
}

pub(super) fn vector_size(n: u8, at: Span) -> Res<VectorSize> {
    match n {
        2 => Ok(VectorSize::Bi),
        3 => Ok(VectorSize::Tri),
        4 => Ok(VectorSize::Quad),
        _ => Err(error(at, format!("invalid vector width {n}"))),
    }
}

pub(super) fn insert(m: &mut Module, inner: T) -> H {
    m.types.insert(Type { name: None, inner }, IrSpan::UNDEFINED)
}

pub fn image(m: &mut Module, dim: ImageDimension, arrayed: bool, class: ImageClass) -> Handle<Type> {
    insert(m, T::Image { dim, arrayed, class })
}

pub fn sampled_image(
    m: &mut Module, dim: ImageDimension, arrayed: bool, kind: ScalarKind, multi: bool,
) -> Handle<Type> {
    image(m, dim, arrayed, ImageClass::Sampled { kind, multi })
}

pub fn storage_image(
    m: &mut Module, dim: ImageDimension, arrayed: bool, format: StorageFormat, access: StorageAccess,
) -> Handle<Type> {
    image(m, dim, arrayed, ImageClass::Storage { format, access })
}

pub fn sampler(m: &mut Module, comparison: bool) -> Handle<Type> {
    insert(m, T::Sampler { comparison })
}

pub fn acceleration_structure(m: &mut Module, vertex_return: bool) -> Handle<Type> {
    insert(m, T::AccelerationStructure { vertex_return })
}

pub(super) fn location_binding(location: u32, ty: &T, interpolate: bool) -> Binding {
    let interpolation = interpolate.then(|| match ty.scalar_kind() {
        Some(ScalarKind::Sint | ScalarKind::Uint) => Interpolation::Flat,
        Some(ScalarKind::Float | ScalarKind::Bool | ScalarKind::AbstractInt | ScalarKind::AbstractFloat)
        | None => Interpolation::Perspective,
    });
    Binding::Location { location, interpolation, sampling: None, blend_src: None, per_primitive: false }
}

impl TypeCache {
    pub fn get(&mut self, m: &mut Module, p: &Prog<'_>, ty: &Ty, at: Span) -> Res<H> {
        self.repr(m, p, ty, false, at)
    }

    fn repr(&mut self, m: &mut Module, p: &Prog<'_>, ty: &Ty, storage: bool, at: Span) -> Res<H> {
        let inner = match ty {
            Ty::Bool => T::Scalar(if storage { Scalar::U32 } else { Scalar::BOOL }),
            Ty::U32 | Ty::Id(_) => T::Scalar(Scalar::U32),
            Ty::I32 | Ty::AbstractInt => T::Scalar(Scalar::I32),
            Ty::F32 => T::Scalar(Scalar::F32),
            Ty::VecN(n) => T::Vector { size: vector_size(*n, at)?, scalar: Scalar::F32 },
            Ty::Geo(..) => T::Vector { size: VectorSize::Tri, scalar: Scalar::F32 },
            Ty::Xform(..) => {
                let r = insert(m, T::Matrix { columns: VectorSize::Tri, rows: VectorSize::Tri, scalar: Scalar::F32 });
                let t = insert(m, T::Vector { size: VectorSize::Tri, scalar: Scalar::F32 });
                return self.record(m, "LoftXform", [("r", r), ("t", t)], at);
            }
            Ty::Frame(_) => {
                let v = insert(m, T::Vector { size: VectorSize::Tri, scalar: Scalar::F32 });
                return self.record(m, "LoftFrame", ["origin", "tangent", "normal", "binormal"].map(|n| (n, v)), at);
            }
            Ty::Array(elem, n) => {
                let base = self.repr(m, p, elem, storage, at)?;
                let size = NonZeroU32::new(*n).ok_or_else(|| error(at, "empty array"))?;
                return self.array(m, base, ArraySize::Constant(size), at);
            }
            Ty::Struct(name) if name == "World" => T::Scalar(Scalar::U32),
            Ty::Struct(name) | Ty::Row(name) => {
                let key = (name.clone(), storage);
                if let Some(&ty) = self.records.get(&key) {
                    return ty.ok_or_else(|| error(at, format!("recursive shader record {name}")));
                }
                // A row layout must terminate even when a recursive struct has no value constructors.
                self.records.insert(key.clone(), None);
                let fields = if matches!(ty, Ty::Struct(_)) {
                    p.structs.get(name.as_str()).map(|&(_, fields)| fields)
                } else {
                    p.kinds.get(name.as_str()).map(|k| k.row.as_slice())
                }.ok_or_else(|| error(at, format!("unknown record {name}")))?;
                let mut members = Vec::with_capacity(fields.len());
                for field in fields {
                    let ty = resolve(p, &field.ty)?;
                    members.push((field.name.name.as_str(), self.repr(m, p, &ty, storage, field.name.span)?));
                }
                let symbol = format!("loft_type_{name}");
                let ty = self.record(m, &symbol, members, at)?;
                self.records.insert(key, Some(ty));
                return Ok(ty);
            }
            Ty::Void | Ty::Map(..) | Ty::Table(_) | Ty::Bsdf | Ty::Verdict =>
                return Err(error(at, format!("{ty} has no standalone shader value type"))),
        };
        Ok(insert(m, inner))
    }

    pub fn array(&mut self, m: &mut Module, base: H, size: ArraySize, at: Span) -> Res<H> {
        self.layout.update(m.to_ctx()).map_err(|e| error(at, e.to_string()))?;
        let layout = self.layout[base];
        let stride = rounded(layout.alignment, layout.size, at)?;
        if let ArraySize::Constant(n) = size {
            stride.checked_mul(n.get()).ok_or_else(|| error(at, "array layout is too large"))?;
        }
        Ok(insert(m, T::Array { base, size, stride }))
    }

    pub fn record<'n>(
        &mut self, m: &mut Module, name: &str, fields: impl IntoIterator<Item = (&'n str, H)>, at: Span,
    ) -> Res<H> {
        self.bound_record(m, name, fields.into_iter().map(|(n, ty)| (n, ty, None)), at)
    }

    pub fn bound_record<'n>(
        &mut self, m: &mut Module, name: &str,
        fields: impl IntoIterator<Item = (&'n str, H, Option<Binding>)>, at: Span,
    ) -> Res<H> {
        self.layout.update(m.to_ctx()).map_err(|e| error(at, e.to_string()))?;
        let (mut size, mut align) = (0u32, Alignment::ONE);
        let mut members = Vec::new();
        for (name, ty, binding) in fields {
            let layout = self.layout[ty];
            let offset = rounded(layout.alignment, size, at)?;
            align = align.max(layout.alignment);
            size = offset.checked_add(layout.size).ok_or_else(|| error(at, "record layout is too large"))?;
            members.push(StructMember { name: Some(name.into()), ty, binding, offset });
        }
        if members.is_empty() { return Err(error(at, "empty shader record")); }
        let span = rounded(align, size, at)?;
        Ok(m.types.insert(Type { name: Some(name.into()), inner: T::Struct { members, span } }, IrSpan::UNDEFINED))
    }

    pub fn io_struct(
        &mut self, m: &mut Module, p: &Prog<'_>, name: &str, role: IoRole, at: Span,
    ) -> Res<H> {
        let key = (name.to_owned(), false);
        if let Some(&ty) = self.records.get(&key) {
            return ty.ok_or_else(|| error(at, format!("recursive shader record {name}")));
        }
        self.records.insert(key.clone(), None);
        let (_, fields) = p.structs.get(name).copied().ok_or_else(|| error(at, format!("unknown record {name}")))?;
        let mut resolved = Vec::with_capacity(fields.len());
        for field in fields {
            let ty = resolve(p, &field.ty)?;
            let handle = self.repr(m, p, &ty, false, field.name.span)?;
            resolved.push((field.name.name.as_str(), ty, handle));
        }
        let pos_idx = matches!(role, IoRole::VertexOut | IoRole::FragmentIn).then(|| {
            resolved.iter().position(|(n, t, _)| *t == Ty::VecN(4) && matches!(*n, "pos" | "position" | "frag_coord"))
                .or_else(|| matches!(role, IoRole::VertexOut).then(|| resolved.iter().position(|(_, t, _)| *t == Ty::VecN(4))).flatten())
        }).flatten();
        if matches!(role, IoRole::VertexOut) && pos_idx.is_none() {
            return Err(error(at, "vertex output struct requires a vec4 position field"));
        }
        let mut next_loc = 0u32;
        let members = resolved.into_iter().enumerate().map(|(i, (fname, fty, h))| {
            let binding = match role {
                IoRole::VertexIn if fty == Ty::U32 && matches!(fname, "vi" | "vertex_index" | "vertex_id") =>
                    Binding::BuiltIn(BuiltIn::VertexIndex),
                IoRole::VertexIn if fty == Ty::U32 && matches!(fname, "ii" | "instance_index" | "instance_id") =>
                    Binding::BuiltIn(BuiltIn::InstanceIndex),
                IoRole::VertexOut | IoRole::FragmentIn if pos_idx == Some(i) =>
                    Binding::BuiltIn(BuiltIn::Position { invariant: false }),
                IoRole::FragmentIn if fty == Ty::Bool && fname == "front_facing" =>
                    Binding::BuiltIn(BuiltIn::FrontFacing),
                IoRole::FragmentOut if fty == Ty::F32 && matches!(fname, "depth" | "frag_depth") =>
                    Binding::BuiltIn(BuiltIn::FragDepth),
                IoRole::VertexIn | IoRole::FragmentOut => {
                    let loc = next_loc;
                    next_loc += 1;
                    location_binding(loc, &m.types[h].inner, false)
                }
                IoRole::VertexOut | IoRole::FragmentIn => {
                    let loc = next_loc;
                    next_loc += 1;
                    location_binding(loc, &m.types[h].inner, true)
                }
            };
            (fname, h, Some(binding))
        }).collect::<Vec<_>>();
        let handle = self.bound_record(m, &format!("loft_type_{name}"), members, at)?;
        self.records.insert(key, Some(handle));
        Ok(handle)
    }

    pub fn storage(
        &mut self, m: &mut Module, p: &Prog<'_>, table: &str, row: &str, atomics: &BTreeMap<&str, Scalar>, at: Span,
    ) -> Res<H> {
        let ty = if p.structs.contains_key(row) { Ty::Struct(row.into()) } else { Ty::Row(row.into()) };
        let mut base = self.repr(m, p, &ty, true, at)?;
        if !atomics.is_empty() {
            let T::Struct { members, .. } = &m.types[base].inner else { return Err(error(at, "expected a storage record")); };
            let mut fields = members.iter().map(|f| (f.name.clone().unwrap_or_default(), f.ty)).collect::<Vec<_>>();
            for (name, ty) in &mut fields {
                if let Some(&scalar) = atomics.get(name.as_str()) { *ty = insert(m, T::Atomic(scalar)); }
            }
            base = self.record(m, &format!("loft_storage_{table}"), fields.iter().map(|(n, t)| (n.as_str(), *t)), at)?;
        }
        self.array(m, base, ArraySize::Dynamic, at)
    }

    pub fn frame_uniform(&mut self, m: &mut Module, at: Span) -> Res<H> {
        let mat = insert(m, T::Matrix { columns: VectorSize::Quad, rows: VectorSize::Quad, scalar: Scalar::F32 });
        let f4 = insert(m, T::Vector { size: VectorSize::Quad, scalar: Scalar::F32 });
        let u4 = insert(m, T::Vector { size: VectorSize::Quad, scalar: Scalar::U32 });
        self.record(m, "FrameUniform", [
            ("view_proj", mat), ("inv_view_proj", mat), ("eye", f4), ("sun", f4),
            ("size", u4), ("cold", u4), ("light_vp", mat),
        ], at)
    }
}

fn rounded(align: Alignment, size: u32, at: Span) -> Res<u32> {
    size.checked_add(align * 1 - 1).ok_or_else(|| error(at, "shader layout is too large"))?;
    Ok(align.round_up(size))
}
