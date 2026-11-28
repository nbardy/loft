//! Pack one or more [`PbrScene`]s into GPU-ready storage tables matching
//! `stdlib/engines/raster_pbr.loft` (`PbrVertices`, `PbrCorners`, `PbrDraws`, `PbrAlbedoTexels`).

use crate::pbr::{AlphaMode, PbrMaterial, PbrScene, PbrTexture, PbrVertex};
use crate::InstancedMeshPack;
use std::{collections::BTreeMap, ops::Range};

/// Column-major 4x4 identity matrix.
pub const IDENTITY_MAT4: [[f32; 4]; 4] = [
    [1.0, 0.0, 0.0, 0.0], [0.0, 1.0, 0.0, 0.0], [0.0, 0.0, 1.0, 0.0], [0.0, 0.0, 0.0, 1.0],
];

/// 48-byte packed vertex row matching `PbrVertexRow` in `stdlib/engines/raster_pbr.loft`.
#[repr(C, align(16))]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct PackedVertex {
    pub position_normal_x: [f32; 4],
    pub normal_yz_uv: [f32; 4],
    pub tangent: [f32; 4],
}

impl PackedVertex {
    pub fn from_pbr(v: &PbrVertex) -> Self {
        Self {
            position_normal_x: [v.position[0], v.position[1], v.position[2], v.normal[0]],
            normal_yz_uv: [v.normal[1], v.normal[2], v.uv[0], v.uv[1]],
            tangent: v.tangent,
        }
    }

    fn unpack(&self) -> PbrVertex {
        let [x, y, z, nx] = self.position_normal_x;
        let [ny, nz, u, v] = self.normal_yz_uv;
        PbrVertex { position: [x, y, z], normal: [nx, ny, nz], uv: [u, v], tangent: self.tangent }
    }

    pub fn to_bytes(&self) -> [u8; 48] {
        let mut out = [0u8; 48];
        let mut off = 0;
        write_f32_vecs(&mut out, &mut off, &[self.position_normal_x, self.normal_yz_uv, self.tangent]);
        out
    }
}

/// 8-byte triangle corner row matching `PbrCornerRow` in `stdlib/engines/raster_pbr.loft`.
#[repr(C)]
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct PackedCorner {
    pub vertex: u32,
    pub draw_index: u32,
}

impl PackedCorner {
    pub fn to_bytes(&self) -> [u8; 8] {
        let mut out = [0u8; 8];
        out[0..4].copy_from_slice(&self.vertex.to_le_bytes());
        out[4..8].copy_from_slice(&self.draw_index.to_le_bytes());
        out
    }
}

/// 192-byte draw instance row matching `PbrDrawRow` in `stdlib/engines/raster_pbr.loft`.
#[repr(C, align(16))]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct PackedDraw {
    pub model: [[f32; 4]; 4],
    pub prev_model: [[f32; 4]; 4],
    pub base_color: [f32; 4],
    pub pbr_params: [f32; 4],
    pub emissive_flags: [f32; 4],
    pub texel_base: u32,
    pub texel_width: u32,
    pub texel_height: u32,
    pub mip_count: u32,
}

impl PackedDraw {
    pub fn to_bytes(&self) -> [u8; 192] {
        let mut out = [0u8; 192];
        let mut off = 0;
        write_f32_vecs(&mut out, &mut off, &self.model);
        write_f32_vecs(&mut out, &mut off, &self.prev_model);
        write_f32_vecs(&mut out, &mut off, &[self.base_color, self.pbr_params, self.emissive_flags]);
        for word in [self.texel_base, self.texel_width, self.texel_height, self.mip_count] {
            out[off..off + 4].copy_from_slice(&word.to_le_bytes());
            off += 4;
        }
        out
    }
}

const _: () = assert!(std::mem::size_of::<PackedVertex>() == 48);
const _: () = assert!(std::mem::size_of::<PackedCorner>() == 8);
const _: () = assert!(std::mem::size_of::<PackedDraw>() == 192);

#[derive(Clone, Debug)]
struct Prototype {
    vertices: Range<usize>,
    indices: Vec<u32>,
    material: u32,
    lo: [f32; 3],
    hi: [f32; 3],
}

#[derive(Clone, Debug)]
struct DrawMeta {
    prototype: usize,
    scene_idx: usize,
    rest_model: [[f32; 4]; 4],
    material_name: String,
    transparent: bool,
}

/// Packed multi-scene PBR geometry, draws, and mipmapped sRGB RGBA8 albedo texels
/// ready for upload into `stdlib/engines/raster_pbr.loft`.
#[derive(Clone, Debug)]
pub struct PbrScenePack {
    pub vertices: Vec<PackedVertex>,
    pub corners: Vec<PackedCorner>,
    pub opaque_corner_end: u32,
    pub glass_corner_end: u32,
    pub draws: Vec<PackedDraw>,
    pub albedo_texels: Vec<u32>,
    pub bounds_min: [f32; 3],
    pub bounds_max: [f32; 3],
    pub named_nodes: BTreeMap<(usize, String), Vec<usize>>,
    prototypes: Vec<Prototype>,
    draw_meta: Vec<DrawMeta>,
}

impl PbrScenePack {
    /// Pack a single [`PbrScene`] into GPU-ready tables.
    pub fn pack_single(scene: &PbrScene) -> Result<Self, String> {
        Self::pack(std::slice::from_ref(scene))
    }

    /// Pack 1..N [`PbrScene`]s into unified GPU-ready tables. Opaque corners live in
    /// `[0..opaque_corner_end]` and transparent corners in `[opaque_corner_end..glass_corner_end]`.
    pub fn pack(scenes: &[PbrScene]) -> Result<Self, String> {
        let (mut vertices, mut opaque_corners, mut glass_corners) = (Vec::new(), Vec::new(), Vec::new());
        let (mut draws, mut draw_meta, mut albedo_texels) = (Vec::new(), Vec::new(), Vec::new());
        let mut named_nodes: BTreeMap<(usize, String), Vec<usize>> = BTreeMap::new();
        let (mut bounds_min, mut bounds_max, mut has_bounds) = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3], false);

        let mut prototypes = Vec::new();
        let mut material_base = 0usize;
        for (scene_idx, scene) in scenes.iter().enumerate() {
            let mut mesh_used = vec![false; scene.meshes.len()];
            for node in &scene.nodes {
                if let Some(m) = node.mesh {
                    *mesh_used.get_mut(m).ok_or_else(|| format!("scene {scene_idx}: unknown mesh {m}"))? = true;
                }
            }

            let mut mesh_prototypes: Vec<Vec<Option<usize>>> = Vec::with_capacity(scene.meshes.len());
            for (mesh_idx, mesh) in scene.meshes.iter().enumerate() {
                if !mesh_used[mesh_idx] {
                    mesh_prototypes.push(Vec::new());
                    continue;
                }
                let mut ids = Vec::with_capacity(mesh.primitives.len());
                for (prim_idx, prim) in mesh.primitives.iter().enumerate() {
                    let mat = scene.materials.get(prim.material)
                        .ok_or_else(|| format!("scene {scene_idx} mesh {:?} prim {prim_idx}: unknown material", mesh.name))?;
                    if material_is_discarded(mat) || prim.indices.is_empty() {
                        ids.push(None);
                        continue;
                    }
                    if !prim.indices.len().is_multiple_of(3)
                        || prim.indices.iter().any(|&idx| idx as usize >= prim.vertices.len())
                    {
                        return Err(format!("scene {scene_idx} mesh {:?} prim {prim_idx}: invalid triangle indices", mesh.name));
                    }
                    let base = vertices.len();
                    let end = base.checked_add(prim.vertices.len()).ok_or("vertex table overflow")?;
                    u32::try_from(end).map_err(|_| "vertex table exceeds u32 capacity")?;
                    let material = material_base.checked_add(prim.material).and_then(|m| u32::try_from(m).ok())
                        .ok_or("material table exceeds u32 capacity")?;
                    vertices.extend(prim.vertices.iter().map(PackedVertex::from_pbr));
                    ids.push(Some(prototypes.len()));
                    prototypes.push(Prototype {
                        vertices: base..end, indices: prim.indices.clone(), material, lo: prim.lo, hi: prim.hi,
                    });
                }
                mesh_prototypes.push(ids);
            }

            let mut packed_tex: Vec<Option<[u32; 4]>> = vec![None; scene.textures.len()];
            for node in &scene.nodes {
                let Some(mesh_idx) = node.mesh else { continue };
                let node_model = col_major_mat4(node.transform);
                for (prim_idx, prim) in scene.meshes[mesh_idx].primitives.iter().enumerate() {
                    let Some(id) = mesh_prototypes[mesh_idx][prim_idx] else { continue };
                    let prototype = &prototypes[id];
                    let vertex_base = prototype.vertices.start as u32;
                    let mat = &scene.materials[prim.material];
                    let albedo = match mat.base_color_tex {
                        None => [0; 4],
                        Some(tex_idx) => {
                            let slot = packed_tex.get_mut(tex_idx)
                                .ok_or_else(|| format!("scene {scene_idx} material {:?}: unknown texture {tex_idx}", mat.name))?;
                            match *slot {
                                Some(rec) => rec,
                                None => {
                                    let rec = pack_texture(&mut albedo_texels, &scene.textures[tex_idx])?;
                                    *slot = Some(rec);
                                    rec
                                }
                            }
                        }
                    };
                    let draw_usize = draws.len();
                    let draw_index = u32::try_from(draw_usize).map_err(|_| "draw table exceeds u32 capacity")?;
                    let transparent = material_is_transparent(mat);
                    draws.push(PackedDraw {
                        model: node_model,
                        prev_model: node_model,
                        base_color: mat.base_color,
                        pbr_params: [mat.roughness, mat.metallic, mat.clearcoat, mat.clearcoat_roughness],
                        emissive_flags: [mat.emissive[0], mat.emissive[1], mat.emissive[2], 0.0],
                        texel_base: albedo[0],
                        texel_width: albedo[1],
                        texel_height: albedo[2],
                        mip_count: albedo[3],
                    });
                    draw_meta.push(DrawMeta {
                        scene_idx,
                        rest_model: node_model,
                        material_name: mat.name.clone(),
                        prototype: id,
                        transparent,
                    });
                    named_nodes.entry((scene_idx, node.name.clone())).or_default().push(draw_usize);
                    let target = if transparent { &mut glass_corners } else { &mut opaque_corners };
                    target.extend(prototype.indices.iter().map(|&idx| PackedCorner { vertex: vertex_base + idx, draw_index }));
                    expand_aabb(&mut bounds_min, &mut bounds_max, node_model, prim.lo, prim.hi);
                    has_bounds = true;
                }
            }
            material_base = material_base.checked_add(scene.materials.len()).ok_or("material table overflow")?;
        }

        let opaque_corner_end = u32::try_from(opaque_corners.len()).map_err(|_| "corner table exceeds u32 capacity")?;
        opaque_corners.extend(glass_corners);
        let glass_corner_end = u32::try_from(opaque_corners.len()).map_err(|_| "corner table exceeds u32 capacity")?;
        if !has_bounds {
            (bounds_min, bounds_max) = ([0.0; 3], [0.0; 3]);
        }
        if albedo_texels.is_empty() {
            // Keep the storage buffer non-empty (>= 4 bytes) when all materials are factor-only.
            albedo_texels.push(0xFFFF_FFFF);
        }
        Ok(Self {
            vertices, corners: opaque_corners, opaque_corner_end, glass_corner_end,
            draws, albedo_texels, bounds_min, bounds_max, named_nodes, prototypes, draw_meta,
        })
    }

    /// Snapshot every draw's `model` into `prev_model` for clean temporal motion vectors.
    pub fn begin_frame(&mut self) {
        for draw in &mut self.draws {
            draw.prev_model = draw.model;
        }
    }

    /// Override one draw's current world transform. Its prior frame remains available in `prev_model`.
    pub fn set_draw_transform(&mut self, draw_index: usize, model: [[f32; 4]; 4]) {
        self.draws[draw_index].model = model;
    }

    /// Position an entire packed scene by composing `world_from_scene` with each draw's rest transform.
    pub fn set_scene_transform(&mut self, scene_idx: usize, world_from_scene: [[f32; 4]; 4]) {
        for (draw, meta) in self.draws.iter_mut().zip(&self.draw_meta) {
            if meta.scene_idx == scene_idx {
                draw.model = mat4_mul(world_from_scene, meta.rest_model);
            }
        }
    }

    /// Override the world transform for every draw belonging to `(scene_idx, node_name)`.
    pub fn set_node_transform(&mut self, scene_idx: usize, node_name: &str, world_from_node: [[f32; 4]; 4]) {
        if let Some(indices) = self.named_nodes.get(&(scene_idx, node_name.to_owned())) {
            for &draw_index in indices {
                self.draws[draw_index].model = world_from_node;
            }
        }
    }

    /// Tag per-material shader flags (`emissive_flags.w`) from each draw's glTF material name.
    pub fn set_material_flags(&mut self, predicate: impl Fn(&str) -> u32) {
        for (draw, meta) in self.draws.iter_mut().zip(&self.draw_meta) {
            draw.emissive_flags[3] = predicate(&meta.material_name) as f32;
        }
    }

    /// Rest glTF node transform (`scene_from_node`) recorded for `draw_index`.
    pub fn rest_transform(&self, draw_index: usize) -> Option<[[f32; 4]; 4]> {
        self.draw_meta.get(draw_index).map(|m| m.rest_model)
    }

    /// Whether `draw_index` was partitioned into the transparent corner range.
    pub fn is_transparent(&self, draw_index: usize) -> bool {
        self.draw_meta.get(draw_index).is_some_and(|m| m.transparent)
    }

    /// Recompute `bounds_min` and `bounds_max` from the current `draw.model` matrices.
    pub fn recompute_bounds(&mut self) {
        if self.draws.is_empty() {
            (self.bounds_min, self.bounds_max) = ([0.0; 3], [0.0; 3]);
            return;
        }
        let (mut lo, mut hi) = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3]);
        for (draw, meta) in self.draws.iter().zip(&self.draw_meta) {
            let p = &self.prototypes[meta.prototype];
            expand_aabb(&mut lo, &mut hi, draw.model, p.lo, p.hi);
        }
        (self.bounds_min, self.bounds_max) = (lo, hi);
    }

    /// Current world-space [cx, cy, cz, radius] in draw order.
    pub fn draw_bounding_spheres(&self) -> Vec<[f32; 4]> {
        self.draws.iter().zip(&self.draw_meta).map(|(draw, meta)| {
            let p = &self.prototypes[meta.prototype];
            let (mut lo, mut hi) = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3]);
            // Transform the box corners so nested nonuniform scales and shear stay conservative.
            expand_aabb(&mut lo, &mut hi, draw.model, p.lo, p.hi);
            let center = [0, 1, 2].map(|i| lo[i].midpoint(hi[i]));
            let radius_squared = (0..3).map(|i| {
                let c = f64::from(center[i]);
                (c - f64::from(lo[i])).max(f64::from(hi[i]) - c).powi(2)
            }).sum();
            [center[0], center[1], center[2], crate::instanced::outward_radius(radius_squared)]
        }).collect()
    }

    /// Index into `triangle_blas_meshes()` and the instanced prototype table for this draw.
    pub fn draw_prototype(&self, draw_index: usize) -> Option<usize> {
        self.draw_meta.get(draw_index).map(|m| m.prototype)
    }

    /// Local positions and LOD0 indices once per drawable primitive, in prototype ID order.
    pub fn triangle_blas_meshes(&self) -> impl ExactSizeIterator<Item = (Vec<[f32; 3]>, &[u32])> {
        self.prototypes.iter().map(move |p| {
            let positions = self.vertices[p.vertices.clone()].iter().map(|v| {
                let [x, y, z, _] = v.position_normal_x;
                [x, y, z]
            }).collect();
            (positions, p.indices.as_slice())
        })
    }

    /// Snapshot the indexed geometry and current/previous draw transforms. Instance IDs are
    /// draw indices and material IDs index the concatenated source scene material tables.
    /// glTF primitives supply LOD0, so both coarser buckets reuse its indices.
    /// Like [`InstancedMeshPack::add_prototype`], this requires finite positions and
    /// vertex addresses representable by the indirect draw's signed base vertex.
    pub fn to_instanced(&self) -> InstancedMeshPack {
        let mut pack = InstancedMeshPack::new();
        for p in &self.prototypes {
            let vertices: Vec<_> = self.vertices[p.vertices.clone()].iter().map(PackedVertex::unpack).collect();
            pack.add_prototype(&vertices, &p.indices, None, None, p.material);
        }
        for (draw, meta) in self.draws.iter().zip(&self.draw_meta) {
            let material = self.prototypes[meta.prototype].material;
            let id = pack.push_instance(meta.prototype as u32, draw.prev_model, material, draw.emissive_flags[3] as u32);
            pack.set_instance_transform(id, draw.model);
        }
        pack
    }

    pub fn vertices_bytes(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(self.vertices.len() * 48);
        out.extend(self.vertices.iter().flat_map(PackedVertex::to_bytes));
        out
    }

    pub fn corners_bytes(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(self.corners.len() * 8);
        out.extend(self.corners.iter().flat_map(PackedCorner::to_bytes));
        out
    }

    pub fn draws_bytes(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(self.draws.len() * 192);
        out.extend(self.draws.iter().flat_map(PackedDraw::to_bytes));
        out
    }

    pub fn texels_bytes(&self) -> Vec<u8> {
        let mut out = Vec::with_capacity(self.albedo_texels.len() * 4);
        out.extend(self.albedo_texels.iter().flat_map(|t| t.to_le_bytes()));
        out
    }
}

/// Multiply two column-major 4x4 matrices (`a * b`).
pub fn mat4_mul(a: [[f32; 4]; 4], b: [[f32; 4]; 4]) -> [[f32; 4]; 4] {
    std::array::from_fn(|col| {
        std::array::from_fn(|row| {
            a[0][row] * b[col][0] + a[1][row] * b[col][1] + a[2][row] * b[col][2] + a[3][row] * b[col][3]
        })
    })
}

fn write_f32_vecs(out: &mut [u8], off: &mut usize, vecs: &[[f32; 4]]) {
    for group in vecs {
        for value in group {
            out[*off..*off + 4].copy_from_slice(&value.to_le_bytes());
            *off += 4;
        }
    }
}

fn col_major_mat4(raw: [f32; 16]) -> [[f32; 4]; 4] {
    std::array::from_fn(|col| std::array::from_fn(|row| raw[col * 4 + row]))
}

fn transform_point(m: [[f32; 4]; 4], p: [f32; 3]) -> [f32; 3] {
    [
        m[0][0] * p[0] + m[1][0] * p[1] + m[2][0] * p[2] + m[3][0],
        m[0][1] * p[0] + m[1][1] * p[1] + m[2][1] * p[2] + m[3][1],
        m[0][2] * p[0] + m[1][2] * p[1] + m[2][2] * p[2] + m[3][2],
    ]
}

fn expand_aabb(lo_out: &mut [f32; 3], hi_out: &mut [f32; 3], m: [[f32; 4]; 4], lo: [f32; 3], hi: [f32; 3]) {
    for mask in 0u8..8 {
        let p = [
            if mask & 1 == 0 { lo[0] } else { hi[0] },
            if mask & 2 == 0 { lo[1] } else { hi[1] },
            if mask & 4 == 0 { lo[2] } else { hi[2] },
        ];
        for ((min_v, max_v), w) in lo_out.iter_mut().zip(hi_out.iter_mut()).zip(transform_point(m, p)) {
            *min_v = min_v.min(w);
            *max_v = max_v.max(w);
        }
    }
}

fn material_is_transparent(mat: &PbrMaterial) -> bool {
    mat.transmission > 0.0 || match mat.alpha_mode {
        AlphaMode::Opaque | AlphaMode::Mask => false,
        AlphaMode::Blend => true,
    }
}

fn material_is_discarded(mat: &PbrMaterial) -> bool {
    match mat.alpha_mode {
        AlphaMode::Mask => mat.base_color[3] < mat.alpha_cutoff,
        AlphaMode::Opaque | AlphaMode::Blend => false,
    }
}

fn srgb_to_linear_lut() -> [f32; 256] {
    std::array::from_fn(|i| {
        let s = i as f32 / 255.0;
        if s <= 0.04045 { s / 12.92 } else { ((s + 0.055) / 1.055).powf(2.4) }
    })
}

fn linear_to_srgb_u8(v: f32) -> u8 {
    let c = v.clamp(0.0, 1.0);
    let s = if c <= 0.0031308 { 12.92 * c } else { 1.055 * c.powf(1.0 / 2.4) - 0.055 };
    (s.clamp(0.0, 1.0) * 255.0).round() as u8
}

/// Pack an sRGB RGBA8 texture and its full mip chain (largest first) into `texels`.
fn pack_texture(texels: &mut Vec<u32>, texture: &PbrTexture) -> Result<[u32; 4], String> {
    if texture.width == 0 || texture.height == 0 {
        return Ok([0; 4]);
    }
    let (w0, h0) = (texture.width as usize, texture.height as usize);
    let expected = w0.checked_mul(h0).and_then(|n| n.checked_mul(4)).ok_or("texture dimensions overflow")?;
    if texture.rgba8.len() < expected {
        return Err(format!("truncated RGBA8 texture: expected {expected} bytes, got {}", texture.rgba8.len()));
    }
    let base = u32::try_from(texels.len()).map_err(|_| "albedo texel table exceeds u32 capacity")?;
    let linear_lut = srgb_to_linear_lut();
    let (pixels, _) = texture.rgba8[..expected].as_chunks::<4>();
    let mut prev_start = texels.len();
    texels.extend(pixels.iter().copied().map(u32::from_le_bytes));

    let (mut w, mut h, mut levels) = (w0, h0, 1u32);
    while w > 1 || h > 1 {
        let (nw, nh) = ((w / 2).max(1), (h / 2).max(1));
        let next_start = texels.len();
        texels.reserve(nw * nh);
        for y in 0..nh {
            let (y0, y1) = (y * h / nh, (y + 1) * h / nh);
            for x in 0..nw {
                let (x0, x1) = (x * w / nw, (x + 1) * w / nw);
                let inv = 1.0 / ((x1 - x0) * (y1 - y0)) as f32;
                let mut sum = [0.0f32; 4];
                for sy in y0..y1 {
                    let row = prev_start + sy * w;
                    for sx in x0..x1 {
                        let [r, g, b, a] = texels[row + sx].to_le_bytes();
                        sum[0] += linear_lut[usize::from(r)];
                        sum[1] += linear_lut[usize::from(g)];
                        sum[2] += linear_lut[usize::from(b)];
                        sum[3] += f32::from(a) / 255.0;
                    }
                }
                texels.push(u32::from_le_bytes([
                    linear_to_srgb_u8(sum[0] * inv),
                    linear_to_srgb_u8(sum[1] * inv),
                    linear_to_srgb_u8(sum[2] * inv),
                    ((sum[3] * inv).clamp(0.0, 1.0) * 255.0).round() as u8,
                ]));
            }
        }
        (prev_start, w, h, levels) = (next_start, nw, nh, levels + 1);
    }
    u32::try_from(texels.len()).map_err(|_| "albedo texel table exceeds u32 capacity")?;
    Ok([base, texture.width, texture.height, levels])
}
