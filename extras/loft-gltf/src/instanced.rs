//! Shared local-space geometry for indexed draws and triangle acceleration structures.

use crate::{PbrScene, PbrVertex};

/// Index ranges are [first, count], relative to the shared index buffer. The four
/// sphere scalars begin at byte 24 (use scalar lanes in a shader storage struct).
#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct MeshProtoGpu {
    pub lod0: [u32; 2],
    pub lod1: [u32; 2],
    pub lod2: [u32; 2],
    pub local_sphere: [f32; 4],
    pub base_vertex: u32,
    pub material_id: u32,
}

#[repr(C, align(16))]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct InstanceRowGpu {
    pub model: [[f32; 4]; 4],
    pub prev_model: [[f32; 4]; 4],
    pub proto_id: u32,
    pub material_override: u32,
    pub flags: u32,
    pub pad: u32,
}

#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct IndirectDrawArgsGpu {
    pub index_count: u32,
    pub instance_count: u32,
    pub first_index: u32,
    pub base_vertex: i32,
    pub first_instance: u32,
}

const _: () = assert!(size_of::<MeshProtoGpu>() == 48);
const _: () = assert!(size_of::<InstanceRowGpu>() == 144);
const _: () = assert!(size_of::<IndirectDrawArgsGpu>() == 20);

#[derive(Default, Debug)]
pub struct InstancedMeshPack {
    protos: Vec<MeshProtoGpu>,
    instances: Vec<InstanceRowGpu>,
    vertices: Vec<PbrVertex>,
    indices: Vec<u32>,
    positions: Vec<[f32; 3]>,
}

fn word(n: usize) -> u32 {
    u32::try_from(n).expect("mesh pack exceeds u32 addressing")
}

// Round outward so a boundary vertex survives a tangent culling plane.
pub(super) fn outward_radius(radius_squared: f64) -> f32 {
    let radius = radius_squared.sqrt() as f32;
    if f64::from(radius).powi(2) < radius_squared { radius.next_up() } else { radius }
}

impl InstancedMeshPack {
    pub fn new() -> Self {
        Self::default()
    }

    /// Append local triangle indices. An omitted LOD reuses the preceding range.
    /// Panics for nonfinite positions, invalid triangle indices or overflowing addresses.
    pub fn add_prototype(
        &mut self,
        vertices: &[PbrVertex],
        lod0_indices: &[u32],
        lod1_indices: Option<&[u32]>,
        lod2_indices: Option<&[u32]>,
        material_id: u32,
    ) -> u32 {
        let id = word(self.protos.len());
        let base_vertex = word(self.vertices.len());
        let end = self.vertices.len().checked_add(vertices.len()).expect("vertex count overflow");
        assert!(end <= i32::MAX as usize, "indexed draw vertex address overflow");
        let mut total = self.indices.len();
        for indices in [Some(lod0_indices), lod1_indices, lod2_indices].into_iter().flatten() {
            assert!(
                indices.len().is_multiple_of(3) && indices.iter().all(|&i| (i as usize) < vertices.len()),
                "invalid local triangle indices"
            );
            total = total.checked_add(indices.len()).expect("index count overflow");
        }
        word(total);
        let mut lo = [f32::INFINITY; 3];
        let mut hi = [f32::NEG_INFINITY; 3];
        for v in vertices {
            for i in 0..3 {
                assert!(v.position[i].is_finite(), "nonfinite vertex position");
                lo[i] = lo[i].min(v.position[i]);
                hi[i] = hi[i].max(v.position[i]);
            }
        }
        let center = if vertices.is_empty() { [0.; 3] } else { [0, 1, 2].map(|i| lo[i].midpoint(hi[i])) };
        let radius_squared = vertices
            .iter()
            .map(|v| (0..3).map(|i| (f64::from(v.position[i]) - f64::from(center[i])).powi(2)).sum::<f64>())
            .fold(0., f64::max);
        let radius = outward_radius(radius_squared);
        let mut append = |indices: &[u32]| {
            let range = [word(self.indices.len()), word(indices.len())];
            self.indices.extend_from_slice(indices);
            range
        };
        let lod0 = append(lod0_indices);
        let lod1 = lod1_indices.map_or(lod0, &mut append);
        let lod2 = lod2_indices.map_or(lod1, append);
        self.vertices.extend_from_slice(vertices);
        self.positions.extend(vertices.iter().map(|v| v.position));
        self.protos.push(MeshProtoGpu {
            lod0,
            lod1,
            lod2,
            base_vertex,
            material_id,
            local_sphere: [center[0], center[1], center[2], radius],
        });
        id
    }

    /// Return one prototype ID per node primitive, in scene-node then primitive
    /// order. Nodes referencing the same mesh receive the same IDs.
    pub fn add_scene_prototypes(&mut self, scene: &PbrScene) -> Vec<u32> {
        let mut meshes = vec![None; scene.meshes.len()];
        let mut ids = Vec::new();
        for mesh in scene.nodes.iter().filter_map(|node| node.mesh) {
            let shared = meshes[mesh].get_or_insert_with(|| {
                scene.meshes[mesh]
                    .primitives
                    .iter()
                    .map(|p| self.add_prototype(&p.vertices, &p.indices, None, None, word(p.material)))
                    .collect::<Vec<_>>()
            });
            ids.extend_from_slice(shared);
        }
        ids
    }

    /// Borrow tightly packed positions and LOD0 local indices for one BLAS.
    pub fn triangles(&self, proto_id: u32) -> (&[[f32; 3]], &[u32]) {
        let i = proto_id as usize;
        let proto = &self.protos[i];
        let end = self.protos.get(i + 1).map_or(self.positions.len(), |next| next.base_vertex as usize);
        let [first, count] = proto.lod0.map(|n| n as usize);
        (&self.positions[proto.base_vertex as usize..end], &self.indices[first..first + count])
    }

    pub fn push_instance(&mut self, proto_id: u32, model: [[f32; 4]; 4], material_override: u32, flags: u32) -> u32 {
        assert!((proto_id as usize) < self.protos.len(), "unknown prototype");
        let id = word(self.instances.len());
        self.instances.push(InstanceRowGpu { model, prev_model: model, proto_id, material_override, flags, pad: 0 });
        id
    }

    pub fn begin_frame(&mut self) {
        for row in &mut self.instances {
            row.prev_model = row.model;
        }
    }

    pub fn set_instance_transform(&mut self, id: u32, model: [[f32; 4]; 4]) {
        self.instances[id as usize].model = model;
    }

    /// Bucket index is 3 * proto_id + lod. Compute supplies visible instances.
    pub fn indirect_buckets(&self) -> Vec<IndirectDrawArgsGpu> {
        self.protos
            .iter()
            .flat_map(|p| {
                [p.lod0, p.lod1, p.lod2].map(|[first_index, index_count]| IndirectDrawArgsGpu {
                    index_count,
                    instance_count: 0,
                    first_index,
                    base_vertex: p.base_vertex as i32,
                    first_instance: 0,
                })
            })
            .collect()
    }

    pub fn protos_bytes(&self) -> Vec<u8> {
        self.protos
            .iter()
            .flat_map(|p| {
                p.lod0
                    .into_iter()
                    .chain(p.lod1)
                    .chain(p.lod2)
                    .chain(p.local_sphere.map(f32::to_bits))
                    .chain([p.base_vertex, p.material_id])
            })
            .flat_map(u32::to_le_bytes)
            .collect()
    }

    pub fn instances_bytes(&self) -> Vec<u8> {
        self.instances
            .iter()
            .flat_map(|r| {
                r.model.into_iter().chain(r.prev_model).flatten().map(f32::to_bits).chain([
                    r.proto_id,
                    r.material_override,
                    r.flags,
                    r.pad,
                ])
            })
            .flat_map(u32::to_le_bytes)
            .collect()
    }

    pub fn vertices_bytes(&self) -> Vec<u8> {
        self.vertices.iter().flat_map(PbrVertex::to_bytes).collect()
    }

    pub fn indices_bytes(&self) -> Vec<u8> {
        self.indices.iter().copied().flat_map(u32::to_le_bytes).collect()
    }

    pub fn indirect_buckets_bytes(&self) -> Vec<u8> {
        self.indirect_buckets()
            .into_iter()
            .flat_map(|a| [a.index_count, a.instance_count, a.first_index, a.base_vertex as u32, a.first_instance])
            .flat_map(u32::to_le_bytes)
            .collect()
    }
}
