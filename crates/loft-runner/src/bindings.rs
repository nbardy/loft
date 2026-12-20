//! Match each declared slot to the resource type used by this entry point.
use crate::{Result, RunnerError};
use loft_ir::{*, execution::STEP_UNIFORM_BINDING};
use naga::{AddressSpace, ImageClass, ImageDimension, StorageAccess, TypeInner};
use std::collections::BTreeMap;
use wgpu::{BindGroupLayoutEntry as Entry, BindingType as Binding};

pub fn reflect(ir: &naga::Module, usage: &naga::valid::FunctionInfo, pass: &PassDecl) -> Result<BTreeMap<(u32, u32), Entry>> {
    let mut entries = BTreeMap::new();
    for (handle, var) in ir.global_variables.iter() {
        let Some(binding) = var.binding.as_ref().filter(|_| !usage[handle].is_empty()) else { continue };
        let address = (binding.group, binding.binding);
        let mut entry = match var.space {
            AddressSpace::Uniform => {
                let mut e = slot(binding.binding, wgpu::BufferBindingType::Uniform);
                if address == (0, STEP_UNIFORM_BINDING)
                    && let Binding::Buffer { has_dynamic_offset, .. } = &mut e.ty
                {
                    *has_dynamic_offset = true;
                }
                e
            }
            AddressSpace::Storage { access } => slot(binding.binding, wgpu::BufferBindingType::Storage {
                read_only: access == StorageAccess::LOAD,
            }),
            AddressSpace::Handle => {
                let (ty, count) = if let TypeInner::BindingArray { base, size } = ir.types[var.ty].inner {
                    let naga::ArraySize::Constant(count) = size else {
                        return Err(RunnerError::Unsupported("runtime binding array length"));
                    };
                    (base, Some(count))
                } else {
                    (var.ty, None)
                };
                let ty = match ir.types[ty].inner {
                    TypeInner::AccelerationStructure { vertex_return } => Binding::AccelerationStructure { vertex_return },
                    TypeInner::Sampler { comparison } => Binding::Sampler(if comparison {
                        wgpu::SamplerBindingType::Comparison
                    } else {
                        wgpu::SamplerBindingType::Filtering
                    }),
                    TypeInner::Image { dim, arrayed, class } => {
                        let view_dimension = match (dim, arrayed) {
                            (ImageDimension::D1, false) => wgpu::TextureViewDimension::D1,
                            (ImageDimension::D2, false) => wgpu::TextureViewDimension::D2,
                            (ImageDimension::D2, true) => wgpu::TextureViewDimension::D2Array,
                            (ImageDimension::D3, false) => wgpu::TextureViewDimension::D3,
                            (ImageDimension::Cube, false) => wgpu::TextureViewDimension::Cube,
                            (ImageDimension::Cube, true) => wgpu::TextureViewDimension::CubeArray,
                            _ => return Err(RunnerError::AbiMismatch),
                        };
                        use wgpu::TextureSampleType as T;
                        match class {
                            ImageClass::Sampled { kind, multi, .. } => {
                                let sample_type = match kind {
                                    naga::ScalarKind::Float => T::Float { filterable: usage.sampling_set.iter().any(|s| s.image == handle) },
                                    naga::ScalarKind::Sint => T::Sint,
                                    naga::ScalarKind::Uint => T::Uint,
                                    naga::ScalarKind::Bool | naga::ScalarKind::AbstractInt | naga::ScalarKind::AbstractFloat =>
                                        return Err(RunnerError::AbiMismatch),
                                };
                                Binding::Texture { sample_type, view_dimension, multisampled: multi }
                            }
                            ImageClass::Depth { multi } => Binding::Texture { sample_type: T::Depth, view_dimension, multisampled: multi },
                            ImageClass::Storage { format, access } => Binding::StorageTexture {
                                access: if access.contains(StorageAccess::ATOMIC) {
                                    wgpu::StorageTextureAccess::Atomic
                                } else if access == StorageAccess::LOAD {
                                    wgpu::StorageTextureAccess::ReadOnly
                                } else if access == StorageAccess::STORE {
                                    wgpu::StorageTextureAccess::WriteOnly
                                } else {
                                    wgpu::StorageTextureAccess::ReadWrite
                                },
                                format: wgpu_naga_bridge::map_storage_format_from_naga(format),
                                view_dimension,
                            },
                            ImageClass::External => return Err(RunnerError::Unsupported("external video texture")),
                        }
                    }
                    TypeInner::Scalar(_) | TypeInner::Vector { .. } | TypeInner::Matrix { .. }
                    | TypeInner::CooperativeMatrix { .. } | TypeInner::Atomic(_) | TypeInner::Pointer { .. }
                    | TypeInner::ValuePointer { .. } | TypeInner::Array { .. } | TypeInner::Struct { .. }
                    | TypeInner::RayQuery { .. } | TypeInner::BindingArray { .. } => return Err(RunnerError::AbiMismatch),
                };
                Entry { binding: binding.binding, visibility: wgpu::ShaderStages::COMPUTE, ty, count }
            }
            AddressSpace::Function | AddressSpace::Private | AddressSpace::WorkGroup
            | AddressSpace::Immediate | AddressSpace::TaskPayload | AddressSpace::RayPayload
            | AddressSpace::IncomingRayPayload => return Err(RunnerError::AbiMismatch),
        };
        use BindAccess::*;
        use wgpu::BufferBindingType::{Storage, Uniform};
        let access = match entry.ty {
            Binding::Buffer { ty: Uniform, .. } if address == (0, 0) || address == (0, STEP_UNIFORM_BINDING) => None,
            Binding::Buffer { ty: Storage { read_only: true }, .. } if matches!(address, (0, 1 | 2)) => None,
            Binding::Buffer { ty: Storage { read_only: true }, .. } => Some(ReadStorage),
            Binding::Buffer { ty: Storage { read_only: false }, .. } => Some(ReadWriteStorage),
            Binding::Texture { .. } if entry.count.is_some() => Some(BindlessTexArray),
            Binding::Texture { .. } => Some(SampledTex),
            Binding::StorageTexture { .. } => Some(StorageTex),
            Binding::Sampler(_) => Some(Sampler),
            Binding::AccelerationStructure { .. } => Some(AccelerationStructure),
            Binding::Buffer { ty: Uniform, .. } | Binding::ExternalTexture => return Err(RunnerError::AbiMismatch),
        };
        if let Some(access) = access && !pass.bindings.iter()
            .any(|s| (u32::from(s.group), s.slot) == address && s.access == access)
        {
            return Err(RunnerError::AbiMismatch);
        }
        if binding.group != 0 && let Binding::Buffer { min_binding_size, .. } = &mut entry.ty {
            *min_binding_size = wgpu::BufferSize::new(u64::from(ir.types[var.ty].inner.size(ir.to_ctx())));
        }
        entries.insert(address, entry);
    }
    Ok(entries)
}

pub fn slot(binding: u32, ty: wgpu::BufferBindingType) -> Entry {
    Entry {
        binding,
        visibility: wgpu::ShaderStages::COMPUTE,
        ty: Binding::Buffer { ty, has_dynamic_offset: false, min_binding_size: None },
        count: None,
    }
}

pub fn dynamic_uniform_slot(binding: u32, min_size: Option<wgpu::BufferSize>) -> Entry {
    Entry {
        binding,
        visibility: wgpu::ShaderStages::COMPUTE | wgpu::ShaderStages::VERTEX_FRAGMENT,
        ty: Binding::Buffer { ty: wgpu::BufferBindingType::Uniform, has_dynamic_offset: true, min_binding_size: min_size },
        count: None,
    }
}

pub fn merge_bindings(
    reflected: &mut BTreeMap<(u32, u32), Entry>,
    stage: BTreeMap<(u32, u32), Entry>,
    visibility: wgpu::ShaderStages,
) -> Result<()> {
    for (address, mut entry) in stage {
        entry.visibility = visibility;
        let merged = reflected.entry(address).or_insert(entry);
        if merged.ty != entry.ty || merged.count != entry.count {
            return Err(RunnerError::AbiMismatch);
        }
        merged.visibility |= visibility;
    }
    Ok(())
}

pub fn layout(device: &wgpu::Device, entries: &[Entry]) -> wgpu::BindGroupLayout {
    device.create_bind_group_layout(&wgpu::BindGroupLayoutDescriptor { label: None, entries })
}

pub fn group(device: &wgpu::Device, layout: &wgpu::BindGroupLayout, entries: &[wgpu::BindGroupEntry<'_>]) -> wgpu::BindGroup {
    device.create_bind_group(&wgpu::BindGroupDescriptor { label: None, layout, entries })
}

pub(crate) fn group_resources(
    device: &wgpu::Device, layout: &wgpu::BindGroupLayout, resources: &[wgpu::BindingResource<'_>],
) -> wgpu::BindGroup {
    let entries: Vec<_> = resources.iter().enumerate()
        .map(|(i, resource)| wgpu::BindGroupEntry { binding: i as u32, resource: resource.clone() })
        .collect();
    group(device, layout, &entries)
}

pub(crate) fn validator(features: wgpu::Features, downlevel: wgpu::DownlevelFlags) -> naga::valid::Validator {
    wgpu_naga_bridge::create_validator(features, downlevel, naga::valid::ValidationFlags::all())
}
