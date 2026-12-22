//! Static glTF triangle meshes with GPU-ready vertices and metallic-roughness materials.

#[path = "animation.rs"]
pub mod animation;

use super::{Factors, GltfScene, Mesh, Point, cross, dot, relative_to, sub};
use loft_abi::MeshAsset;
use std::collections::BTreeMap;
use serde::Deserialize;
use std::{borrow::Cow, fs, io::Cursor, path::Path};

/// Vertex offsets in bytes are 0 (position), 12 (normal), 24 (UV), and 32 (tangent).
#[repr(C, align(16))]
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct PbrVertex {
    pub position: [f32; 3],
    pub normal: [f32; 3],
    pub uv: [f32; 2],
    pub tangent: [f32; 4],
}

impl PbrVertex {
    pub fn to_bytes(&self) -> [u8; 48] {
        let mut bytes = [0; 48];
        let components = self.position.into_iter().chain(self.normal).chain(self.uv).chain(self.tangent);
        for (word, value) in bytes.as_chunks_mut::<4>().0.iter_mut().zip(components) {
            *word = value.to_le_bytes();
        }
        bytes
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AlphaMode {
    Opaque,
    Mask,
    Blend,
}

#[derive(Clone, Debug, PartialEq)]
pub struct PbrMaterial {
    pub name: String,
    pub base_color: [f32; 4],
    pub roughness: f32,
    pub metallic: f32,
    pub clearcoat: f32,
    pub clearcoat_roughness: f32,
    pub transmission: f32,
    pub ior: f32,
    pub emissive: [f32; 3],
    pub alpha_mode: AlphaMode,
    pub alpha_cutoff: f32,
    pub double_sided: bool,
    pub base_color_tex: Option<usize>,
    pub normal_tex: Option<usize>,
    pub metallic_roughness_tex: Option<usize>,
    pub emissive_tex: Option<usize>,
}

#[derive(Clone, Debug)]
pub struct PbrTexture {
    pub width: u32,
    pub height: u32,
    /// Row-major RGBA8 samples, starting at the upper-left pixel.
    pub rgba8: Vec<u8>,
}

#[derive(Clone, Debug)]
pub struct PbrPrimitive {
    pub vertices: Vec<PbrVertex>,
    pub indices: Vec<u32>,
    pub material: usize,
    pub lo: [f32; 3],
    pub hi: [f32; 3],
}

impl PbrPrimitive {
    pub fn vertex_bytes(&self) -> Vec<u8> {
        let mut bytes = Vec::with_capacity(self.vertices.len() * 48);
        bytes.extend(self.vertices.iter().flat_map(PbrVertex::to_bytes));
        bytes
    }

    pub fn positions(&self) -> Vec<[f32; 3]> {
        self.vertices.iter().map(|v| v.position).collect()
    }
}

#[derive(Clone, Debug)]
pub struct PbrMesh {
    pub name: String,
    pub primitives: Vec<PbrPrimitive>,
    pub lo: [f32; 3],
    pub hi: [f32; 3],
}

#[derive(Clone, Debug)]
pub struct PbrNode {
    pub name: String,
    pub mesh: Option<usize>,
    /// Column-major local-to-world matrix.
    pub transform: [f32; 16],
}

#[derive(Clone, Debug, Default)]
pub struct PbrScene {
    pub meshes: Vec<PbrMesh>,
    /// glTF material order, followed by the default material if a primitive uses it.
    pub materials: Vec<PbrMaterial>,
    /// glTF texture order, with each texture's source image decoded to RGBA8.
    pub textures: Vec<PbrTexture>,
    /// Nodes reachable from the selected scene, in glTF node index order.
    pub nodes: Vec<PbrNode>,
}

pub fn load_pbr(path: &Path) -> Result<PbrScene, String> {
    let load = || {
        let bytes = fs::read(path).map_err(|e| e.to_string())?;
        load_pbr_bytes(&bytes, Some(path.parent().unwrap_or(Path::new(""))))
    };
    load().map_err(|e| format!("{}: {e}", path.display()))
}

/// Load a GLB or JSON glTF. Relative URIs resolve against `base_dir`.
/// Select the declared default scene, the first scene, or all root nodes when there are no scenes.
pub fn load_pbr_bytes(bytes: &[u8], base_dir: Option<&Path>) -> Result<PbrScene, String> {
    let (doc, bin) = Document::parse(bytes)?;
    doc.check_extensions()?;
    let buffers = doc.read_buffers(bin, |uri| read_uri(uri, base_dir))?;
    assemble(doc, &buffers, base_dir)
}

fn assemble(doc: Document, buffers: &[Cow<'_, [u8]>], base_dir: Option<&Path>) -> Result<PbrScene, String> {
    let nodes = nodes(&doc)?;
    let mut textures: Vec<PbrTexture> = Vec::with_capacity(doc.textures.len());
    let mut decoded_images: Vec<Option<usize>> = vec![None; doc.images.len()];
    for (i, texture) in doc.textures.iter().enumerate() {
        let image = doc.images.get(texture.source).ok_or_else(|| format!("texture {i} has no image"))?;
        let decoded = &mut decoded_images[texture.source];
        if let Some(index) = *decoded {
            textures.push(textures[index].clone());
            continue;
        }
        let bytes = match (image.buffer_view, image.uri.as_deref()) {
            (Some(view), None) => Cow::Borrowed(doc.buffer_views.as_deref().unwrap_or_default().get(view).ok_or("missing image buffer view")?.bytes(buffers)?),
            (None, Some(uri)) => Cow::Owned(read_uri(uri, base_dir)?),
            (Some(_), Some(_)) | (None, None) => return Err(format!("image {} must have one source", texture.source)),
        };
        *decoded = Some(textures.len());
        textures.push(decode_png(&bytes).map_err(|e| format!("image {}: {e}", texture.source))?);
    }

    let geometry = Geometry { buffers, views: doc.buffer_views.as_deref().unwrap_or_default(),
        accessors: doc.accessors.as_deref().unwrap_or_default() };
    let material_count = doc.materials.len();
    let mut materials = doc.materials.into_iter().map(|m| m.load(textures.len())).collect::<Result<Vec<_>, _>>()?;
    let mut needs_default_material = false;
    let source_meshes = doc.meshes.unwrap_or_default();
    let mut meshes = Vec::with_capacity(source_meshes.len());
    for (i, mesh) in source_meshes.into_iter().enumerate() {
        let name = mesh.name.unwrap_or_else(|| i.to_string());
        let mut primitives = Vec::with_capacity(mesh.primitives.len());
        for (j, primitive) in mesh.primitives.iter().enumerate() {
            let material = match primitive.material {
                Some(id) if id < material_count => id,
                Some(id) => return Err(format!("mesh {name:?} primitive {j}: unknown material {id}")),
                None => {
                    needs_default_material = true;
                    material_count
                }
            };
            primitives.push(geometry.primitive(primitive, material).map_err(|e| format!("mesh {name:?} primitive {j}: {e}"))?);
        }
        if primitives.is_empty() {
            return Err(format!("mesh {name:?} has no primitives"));
        }
        let lo = std::array::from_fn(|axis| primitives.iter().map(|p| p.lo[axis]).fold(f32::INFINITY, f32::min));
        let hi = std::array::from_fn(|axis| primitives.iter().map(|p| p.hi[axis]).fold(f32::NEG_INFINITY, f32::max));
        meshes.push(PbrMesh { name, primitives, lo, hi });
    }
    if needs_default_material {
        materials.push(Material::default().load(textures.len())?);
    }
    Ok(PbrScene { meshes, materials, textures, nodes })
}

/// Stage 0 imports named local meshes, independently of scene selection and vertex shading attributes.
pub(super) fn load(path: &Path, out: &mut Vec<Mesh>) -> Result<GltfScene, String> {
    let bytes = fs::read(path).map_err(|e| format!("{}: {e}", path.display()))?;
    let (doc, bin) = Document::parse(&bytes)?;
    if !doc.extensions_used.is_empty() || !doc.extensions_required.is_empty()
        || !doc.skins.is_empty() || !doc.animations.is_empty()
    {
        return Err("import supports static glTF 2.0 meshes without extensions, skins or animation".into());
    }
    if doc.buffers.is_none() {
        return Err("missing buffers".into());
    }
    let buffers = doc.read_buffers(bin, |uri| fs::read(super::relative(path, uri)?).map_err(|e| e.to_string()))?;
    let geometry = Geometry {
        buffers: &buffers,
        views: doc.buffer_views.as_deref().ok_or("missing bufferViews")?,
        accessors: doc.accessors.as_deref().ok_or("missing accessors")?,
    };
    let default = Material::default();
    let mut scene = GltfScene::default();
    let gltf_meshes = doc.meshes.ok_or("missing meshes")?;
    let mut parent = vec![None; doc.nodes.len()];
    for (p, node) in doc.nodes.iter().enumerate() {
        for &child in &node.children {
            if let Some(slot) = parent.get_mut(child) {
                *slot = Some(p);
            }
        }
    }
    let mut mesh_node_names = vec![Vec::<String>::new(); gltf_meshes.len()];
    let mut mesh_group_names = vec![Vec::<String>::new(); gltf_meshes.len()];
    for (idx, node) in doc.nodes.iter().enumerate() {
        let Some(mesh_idx) = node.mesh.filter(|&m| m < gltf_meshes.len()) else { continue };
        if let Some(name) = node.name.as_deref().filter(|s| !s.is_empty())
            && !mesh_node_names[mesh_idx].iter().any(|existing| existing == name)
        {
            mesh_node_names[mesh_idx].push(name.to_owned());
        }
        let mut cur = parent[idx];
        let mut hops = 0usize;
        while let Some(p) = cur {
            if hops >= doc.nodes.len() { break; }
            hops += 1;
            if let Some(group) = doc.nodes[p].name.as_deref().filter(|s| !s.is_empty())
                && !mesh_group_names[mesh_idx].iter().any(|existing| existing == group)
            {
                mesh_group_names[mesh_idx].push(group.to_owned());
            }
            cur = parent[p];
        }
    }
    for (i, mesh) in gltf_meshes.into_iter().enumerate() {
        let mut triangles = Vec::new();
        let mut factors = Vec::new();
        for primitive in mesh.primitives {
            let (positions, indices) = geometry.triangles(&primitive)?;
            let material = match primitive.material {
                Some(id) => doc.materials.get(id).ok_or("unknown material")?,
                None => &default,
            };
            triangles.extend(indices.as_chunks::<3>().0.iter().map(|tri| tri.map(|j| positions[j as usize])));
            factors.push((triangles.len(), material.stage0_factors()?));
        }
        let asset = MeshAsset(u32::try_from(out.len()).map_err(|_| "too many meshes")?);
        let name = mesh.name.unwrap_or_else(|| i.to_string());
        if scene.meshes.insert(name.clone(), asset).is_some() {
            return Err(format!("duplicate mesh name {name}"));
        }
        let node_names = std::mem::take(&mut mesh_node_names[i]);
        let group_names = std::mem::take(&mut mesh_group_names[i]);
        for node_name in &node_names {
            scene.nodes.entry(node_name.clone()).or_insert(asset);
        }
        out.push(Mesh::new(name, node_names, group_names, triangles, factors)?);
    }
    Ok(scene)
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Document {
    asset: Asset,
    #[serde(default, deserialize_with = "present_array")]
    buffers: Option<Vec<Buffer>>,
    #[serde(default, deserialize_with = "present_array")]
    buffer_views: Option<Vec<View>>,
    #[serde(default, deserialize_with = "present_array")]
    accessors: Option<Vec<Accessor>>,
    #[serde(default, deserialize_with = "present_array")]
    meshes: Option<Vec<GltfMesh>>,
    #[serde(default)]
    materials: Vec<Material>,
    #[serde(default)]
    textures: Vec<Texture>,
    #[serde(default)]
    images: Vec<Image>,
    #[serde(default)]
    nodes: Vec<Node>,
    #[serde(default)]
    scenes: Vec<Scene>,
    scene: Option<usize>,
    #[serde(default)]
    extensions_required: Vec<String>,
    #[serde(default)]
    extensions_used: Vec<String>,
    #[serde(default)]
    skins: Vec<serde_json::Value>,
    #[serde(default)]
    animations: Vec<serde_json::Value>,
}

// Stage 0 requires explicit geometry tables. PBR also accepts scenes with no meshes.
// A present table must be an array in either case.
fn present_array<'de, T: Deserialize<'de>, D: serde::Deserializer<'de>>(d: D) -> Result<Option<Vec<T>>, D::Error> {
    Vec::deserialize(d).map(Some)
}

impl Document {
    fn check_extensions(&self) -> Result<(), String> {
        for name in &self.extensions_required {
            if !matches!(name.as_str(), "KHR_materials_clearcoat" | "KHR_materials_transmission" | "KHR_materials_ior") {
                return Err(format!("unsupported required glTF extension {name}"));
            }
        }
        Ok(())
    }

    fn parse(bytes: &[u8]) -> Result<(Self, Option<&[u8]>), String> {
        let (json, bin) = if bytes.starts_with(b"glTF") {
            let (json, bin) = chunks(bytes)?;
            (json, Some(bin))
        } else {
            (bytes, None)
        };
        let doc: Self = serde_json::from_slice(json).map_err(|e| e.to_string())?;
        if doc.asset.version != "2.0" {
            return Err("import requires glTF 2.0".into());
        }
        Ok((doc, bin))
    }

    fn read_buffers<'a>(&self, bin: Option<&'a [u8]>, read: impl Fn(&str) -> Result<Vec<u8>, String>)
        -> Result<Vec<Cow<'a, [u8]>>, String>
    {
        self.buffers.as_deref().unwrap_or_default().iter().enumerate().map(|(i, buffer)| {
            let data = match &buffer.uri {
                Some(uri) => Cow::Owned(read(uri)?),
                None if i == 0 => Cow::Borrowed(bin.ok_or("glTF buffer 0 has no source")?),
                None => return Err(format!("glTF buffer {i} has no source")),
            };
            if data.len() < buffer.byte_length {
                return Err(format!("truncated glTF buffer {i}"));
            }
            // A GLB can pad the BIN chunk beyond the buffer's declared length.
            Ok(match data {
                Cow::Borrowed(bytes) => Cow::Borrowed(&bytes[..buffer.byte_length]),
                Cow::Owned(mut bytes) => {
                    bytes.truncate(buffer.byte_length);
                    Cow::Owned(bytes)
                }
            })
        }).collect()
    }
}

#[derive(Deserialize)]
struct Asset { version: String }
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Buffer { byte_length: usize, uri: Option<String> }
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct View {
    buffer: usize,
    #[serde(default)] byte_offset: usize,
    byte_length: usize,
    byte_stride: Option<usize>,
}

impl View {
    fn bytes<'a>(&self, buffers: &'a [impl AsRef<[u8]>]) -> Result<&'a [u8], &'static str> {
        let buffer = buffers.get(self.buffer).ok_or("missing buffer")?.as_ref();
        let end = self.byte_offset.checked_add(self.byte_length).ok_or("buffer view overflows")?;
        buffer.get(self.byte_offset..end).ok_or("buffer view out of bounds")
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Accessor {
    buffer_view: Option<usize>,
    #[serde(default)] byte_offset: usize,
    component_type: u32,
    count: usize,
    #[serde(rename="type")] shape: String,
    sparse: Option<serde_json::Value>,
    #[serde(default)] normalized: bool,
}

impl Accessor {
    fn elements<'a, B: AsRef<[u8]>>(
        &self,
        views: &[View],
        buffers: &'a [B],
        len: usize,
        shape: &str,
    ) -> Result<impl Iterator<Item = &'a [u8]> + use<'a, B>, &'static str> {
        let view = views.get(self.buffer_view.ok_or("missing buffer view")?).ok_or("missing buffer view")?;
        if self.sparse.is_some() || self.shape != shape {
            return Err("unsupported accessor layout");
        }
        let bytes = view.bytes(buffers)?.get(self.byte_offset..).ok_or("accessor offset out of bounds")?;
        let stride = view.byte_stride.unwrap_or(len);
        if stride < len || self.count == 0
            || (self.count - 1).checked_mul(stride).and_then(|n| n.checked_add(len)).is_none_or(|n| n > bytes.len())
        {
            return Err("accessor out of bounds");
        }
        Ok(bytes.chunks(stride).take(self.count).map(move |x| &x[..len]))
    }
}

#[derive(Deserialize)]
struct GltfMesh { name: Option<String>, primitives: Vec<Primitive>, weights: Option<Vec<f32>> }
#[derive(Deserialize)]
struct Primitive {
    attributes: BTreeMap<String, usize>,
    indices: Option<usize>,
    material: Option<usize>,
    mode: Option<u32>,
    targets: Option<serde_json::Value>,
}

fn chunks(bytes: &[u8]) -> Result<(&[u8], &[u8]), String> {
    let word = |i| bytes.get(i..i + 4).map(|x| u32::from_le_bytes(x.try_into().unwrap()));
    if word(4) != Some(2) || word(8) != u32::try_from(bytes.len()).ok() {
        return Err("invalid glTF binary header".into());
    }
    let mut json = None;
    let mut binary = None;
    let mut start = 12;
    while start < bytes.len() {
        let len = word(start).ok_or("truncated glTF chunk")? as usize;
        let tag = word(start + 4).ok_or("truncated glTF chunk")?;
        let data = bytes.get(start + 8..).and_then(|x| x.get(..len)).ok_or("truncated glTF chunk data")?;
        match tag {
            0x4e4f534a if json.is_none() => json = Some(data),
            0x004e4942 if binary.is_none() => binary = Some(data),
            _ => return Err("unsupported or duplicate glTF chunk".into()),
        }
        start += 8 + len;
    }
    Ok((json.ok_or("no glTF JSON chunk")?, binary.unwrap_or(&[])))
}

#[derive(Default, Deserialize)]
#[serde(rename_all = "camelCase")]
struct Material {
    name: Option<String>,
    #[serde(default)]
    pbr_metallic_roughness: MetallicRoughness,
    normal_texture: Option<TextureInfo>,
    emissive_texture: Option<TextureInfo>,
    emissive_factor: Option<Point>,
    alpha_mode: Option<String>,
    alpha_cutoff: Option<f32>,
    #[serde(default)]
    double_sided: bool,
    #[serde(default)]
    extensions: MaterialExtensions,
}

#[derive(Default, Deserialize)]
#[serde(rename_all = "camelCase")]
struct MetallicRoughness {
    base_color_factor: Option<[f32; 4]>,
    roughness_factor: Option<f32>,
    metallic_factor: Option<f32>,
    base_color_texture: Option<TextureInfo>,
    metallic_roughness_texture: Option<TextureInfo>,
}

#[derive(Default, Deserialize)]
struct MaterialExtensions {
    #[serde(default, rename = "KHR_materials_clearcoat")]
    clearcoat: Clearcoat,
    #[serde(default, rename = "KHR_materials_transmission")]
    transmission: Transmission,
    #[serde(default, rename = "KHR_materials_ior")]
    ior: Ior,
    #[serde(default, rename = "KHR_materials_emissive_strength")]
    emissive_strength: EmissiveStrength,
}

#[derive(Default, Deserialize)]
#[serde(default, rename_all = "camelCase")]
struct EmissiveStrength {
    emissive_strength: Option<f32>,
}

#[derive(Default, Deserialize)]
#[serde(default, rename_all = "camelCase")]
struct Clearcoat {
    clearcoat_factor: f32,
    clearcoat_roughness_factor: f32,
}

#[derive(Default, Deserialize)]
#[serde(default, rename_all = "camelCase")]
struct Transmission {
    transmission_factor: f32,
}

#[derive(Default, Deserialize)]
struct Ior {
    ior: Option<f32>,
}

impl Material {
    fn stage0_factors(&self) -> Result<Factors, String> {
        let pbr = &self.pbr_metallic_roughness;
        if self.normal_texture.is_some() || self.emissive_texture.is_some()
            || self.emissive_factor.is_some_and(|v| v != [0.; 3])
            || self.alpha_mode.as_deref().is_some_and(|s| s != "OPAQUE")
            || pbr.base_color_texture.is_some() || pbr.metallic_roughness_texture.is_some()
        {
            return Err("mesh material requires unsupported textures, emission or blending".into());
        }
        let [r, g, b, _] = pbr.base_color_factor.unwrap_or([1.; 4]);
        Ok(Factors { color: [r, g, b], roughness: pbr.roughness_factor.unwrap_or(1.), metal: pbr.metallic_factor.unwrap_or(1.) })
    }

    fn load(self, texture_count: usize) -> Result<PbrMaterial, String> {
        let texture = |info: Option<TextureInfo>| {
            info.map(|info| {
                if info.index >= texture_count {
                    return Err(format!("unknown texture {}", info.index));
                }
                if info.tex_coord != 0 {
                    return Err(format!("texture {} requires TEXCOORD_{}", info.index, info.tex_coord));
                }
                Ok(info.index)
            }).transpose()
        };
        let pbr = self.pbr_metallic_roughness;
        Ok(PbrMaterial {
            name: self.name.unwrap_or_default(),
            base_color: pbr.base_color_factor.unwrap_or([1.; 4]),
            roughness: pbr.roughness_factor.unwrap_or(1.),
            metallic: pbr.metallic_factor.unwrap_or(1.),
            clearcoat: self.extensions.clearcoat.clearcoat_factor,
            clearcoat_roughness: self.extensions.clearcoat.clearcoat_roughness_factor,
            transmission: self.extensions.transmission.transmission_factor,
            ior: self.extensions.ior.ior.unwrap_or(1.5),
            emissive: {
                let s = self.extensions.emissive_strength.emissive_strength.unwrap_or(1.0);
                self.emissive_factor.unwrap_or([0.; 3]).map(|v| v * s)
            },
            alpha_mode: match self.alpha_mode.as_deref() {
                None | Some("OPAQUE") => AlphaMode::Opaque,
                Some("MASK") => AlphaMode::Mask,
                Some("BLEND") => AlphaMode::Blend,
                Some(mode) => return Err(format!("invalid alpha mode {mode:?}")),
            },
            alpha_cutoff: self.alpha_cutoff.unwrap_or(0.5),
            double_sided: self.double_sided,
            base_color_tex: texture(pbr.base_color_texture)?,
            normal_tex: texture(self.normal_texture)?,
            metallic_roughness_tex: texture(pbr.metallic_roughness_texture)?,
            emissive_tex: texture(self.emissive_texture)?,
        })
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct TextureInfo {
    index: usize,
    #[serde(default)]
    tex_coord: usize,
}

#[derive(Deserialize)]
struct Texture {
    source: usize,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct Image {
    buffer_view: Option<usize>,
    uri: Option<String>,
}

fn read_uri(uri: &str, base_dir: Option<&Path>) -> Result<Vec<u8>, String> {
    let base_dir = base_dir.ok_or_else(|| format!("relative URI {uri:?} requires a base directory"))?;
    if uri.contains(['?', '#']) {
        return Err(format!("unsupported glTF file URI {uri:?}"));
    }
    let mut decoded = Vec::with_capacity(uri.len());
    let mut bytes = uri.bytes();
    let digit = |byte: Option<u8>| {
        byte.and_then(|b| char::from(b).to_digit(16)).ok_or("invalid glTF URI escape")
    };
    while let Some(byte) = bytes.next() {
        if byte == b'%' {
            decoded.push((digit(bytes.next())? * 16 + digit(bytes.next())?) as u8);
        } else {
            decoded.push(byte);
        }
    }
    let decoded = std::str::from_utf8(&decoded).map_err(|e| format!("glTF URI {uri:?}: {e}"))?;
    let path = relative_to(base_dir, decoded)?;
    fs::read(&path).map_err(|e| format!("{}: {e}", path.display()))
}

fn decode_png(bytes: &[u8]) -> Result<PbrTexture, String> {
    use png::ColorType;

    let mut decoder = png::Decoder::new(Cursor::new(bytes));
    decoder.set_transformations(png::Transformations::EXPAND | png::Transformations::STRIP_16);
    let mut reader = decoder.read_info().map_err(|e| e.to_string())?;
    let size = reader.output_buffer_size().ok_or("PNG is too large")?;
    let mut pixels = vec![0; size];
    let info = reader.next_frame(&mut pixels).map_err(|e| e.to_string())?;
    pixels.truncate(info.buffer_size());
    let rgba8 = match info.color_type {
        ColorType::Rgba => pixels,
        ColorType::Rgb => pixels.as_chunks::<3>().0.iter().flat_map(|p| [p[0], p[1], p[2], 255]).collect(),
        ColorType::Grayscale => pixels.into_iter().flat_map(|y| [y, y, y, 255]).collect(),
        ColorType::GrayscaleAlpha => pixels.as_chunks::<2>().0.iter().flat_map(|p| [p[0], p[0], p[0], p[1]]).collect(),
        // EXPAND resolves palette entries, including tRNS, before returning the frame.
        ColorType::Indexed => return Err("PNG palette did not expand".into()),
    };
    Ok(PbrTexture { width: info.width, height: info.height, rgba8 })
}

struct Geometry<'a, 'b> {
    buffers: &'a [Cow<'b, [u8]>],
    views: &'a [View],
    accessors: &'a [Accessor],
}

impl Geometry<'_, '_> {
    fn attribute<const N: usize>(&self, index: usize, semantic: &str, shape: &str) -> Result<Vec<[f32; N]>, String> {
        let a = self.accessors.get(index).ok_or("missing attribute accessor")?;
        let (size, decode): (usize, fn(&[u8]) -> f32) = match (a.component_type, a.normalized, semantic) {
            (5126, false, _) => (4, |x| f32::from_le_bytes(x.try_into().unwrap())),
            (5121, true, "TEXCOORD_0" | "WEIGHTS") => (1, |x| f32::from(x[0]) / 255.),
            (5123, true, "TEXCOORD_0" | "WEIGHTS") => (2, |x| f32::from(u16::from_le_bytes(x.try_into().unwrap())) / 65535.),
            _ => return Err(format!("unsupported {semantic} component encoding")),
        };
        let elements = a.elements(self.views, self.buffers, N * size, shape)?;
        let values: Vec<[f32; N]> = elements.map(|elem| std::array::from_fn(|i| decode(&elem[i * size..(i + 1) * size]))).collect();
        if !values.iter().flatten().copied().all(f32::is_finite) {
            return Err(format!("{semantic} includes a nonfinite value"));
        }
        Ok(values)
    }

    fn indices(&self, index: Option<usize>, count: usize) -> Result<Vec<u32>, String> {
        let indices: Vec<u32> = if let Some(index) = index {
            let a = self.accessors.get(index).ok_or("missing index accessor")?;
            let size = match (a.component_type, a.normalized) {
                (5121, false) => 1,
                (5123, false) => 2,
                (5125, false) => 4,
                _ => return Err("indices must be unsigned integers".into()),
            };
            a.elements(self.views, self.buffers, size, "SCALAR")?.map(|elem| {
                let mut word = [0; 4];
                word[..size].copy_from_slice(elem);
                u32::from_le_bytes(word)
            }).collect()
        } else {
            (0..u32::try_from(count).map_err(|_| "too many vertices")?).collect()
        };
        if indices.is_empty() || !indices.len().is_multiple_of(3) || indices.iter().any(|&i| i as usize >= count) {
            return Err("invalid triangle indices".into());
        }
        Ok(indices)
    }

    fn triangles(&self, primitive: &Primitive) -> Result<(Vec<Point>, Vec<u32>), String> {
        if primitive.mode.unwrap_or(4) != 4 || primitive.targets.is_some() {
            return Err("mesh must use triangles without morph targets".into());
        }
        let pos = *primitive.attributes.get("POSITION").ok_or("missing POSITION")?;
        let positions = self.attribute(pos, "POSITION", "VEC3")?;
        let indices = self.indices(primitive.indices, positions.len())?;
        Ok((positions, indices))
    }

    fn primitive(&self, primitive: &Primitive, material: usize) -> Result<PbrPrimitive, String> {
        let (positions, indices) = self.triangles(primitive)?;
        let mut vertices = positions.into_iter().map(|position| PbrVertex {
            position, normal: [0.; 3], uv: [0.; 2], tangent: [0.; 4],
        }).collect::<Vec<_>>();
        let has_normals = self.read_attribute(primitive, &mut vertices, "NORMAL", "VEC3", |v, n| v.normal = n)?;
        self.read_attribute(primitive, &mut vertices, "TEXCOORD_0", "VEC2", |v, uv| v.uv = uv)?;
        let has_tangents = self.read_attribute(primitive, &mut vertices, "TANGENT", "VEC4", |v, t| v.tangent = t)?;
        if !has_normals || !has_tangents {
            generate_frames(&mut vertices, &indices, !has_normals, !has_tangents);
        }
        let lo = std::array::from_fn(|axis| vertices.iter().map(|v| v.position[axis]).fold(f32::INFINITY, f32::min));
        let hi = std::array::from_fn(|axis| vertices.iter().map(|v| v.position[axis]).fold(f32::NEG_INFINITY, f32::max));
        Ok(PbrPrimitive { vertices, indices, material, lo, hi })
    }

    fn read_attribute<const N: usize>(
        &self,
        primitive: &Primitive,
        vertices: &mut [PbrVertex],
        semantic: &str,
        shape: &str,
        assign: impl Fn(&mut PbrVertex, [f32; N]),
    ) -> Result<bool, String> {
        let Some(&index) = primitive.attributes.get(semantic) else { return Ok(false); };
        let values = self.attribute(index, semantic, shape)?;
        if vertices.len() != values.len() {
            return Err(format!("{semantic} count differs from POSITION"));
        }
        for (vertex, value) in vertices.iter_mut().zip(values) {
            assign(vertex, value);
        }
        Ok(true)
    }
}

fn unit(v: Point) -> Option<Point> {
    let scale = v.into_iter().map(f32::abs).fold(0., f32::max);
    if scale == 0. || !v.into_iter().all(f32::is_finite) {
        return None;
    }
    let scaled = v.map(|x| x / scale);
    let length = dot(scaled, scaled).sqrt();
    Some(scaled.map(|x| x / length))
}

fn generate_frames(vertices: &mut [PbrVertex], indices: &[u32], normals: bool, tangents: bool) {
    let mut derivatives = if tangents { vec![[[0.; 3]; 2]; vertices.len()] } else { Vec::new() };
    for triangle in indices.as_chunks::<3>().0 {
        let ids = triangle.map(|i| i as usize);
        let [a, b, c] = ids.map(|i| vertices[i]);
        let ab = sub(b.position, a.position);
        let ac = sub(c.position, a.position);
        if normals {
            // The unnormalized cross product weights the normal by twice the triangle area.
            let face = cross(ab, ac);
            for i in ids {
                for (sum, area) in vertices[i].normal.iter_mut().zip(face) {
                    *sum += area;
                }
            }
        }
        if tangents {
            let [u1, v1] = std::array::from_fn(|axis| b.uv[axis] - a.uv[axis]);
            let [u2, v2] = std::array::from_fn(|axis| c.uv[axis] - a.uv[axis]);
            let det = u1 * v2 - u2 * v1;
            if det == 0. || !det.is_finite() {
                continue;
            }
            // Invert the UV Jacobian to obtain the surface derivatives along U and V.
            let t: Point = std::array::from_fn(|i| (ab[i] * v2 - ac[i] * v1) / det);
            let b: Point = std::array::from_fn(|i| (ac[i] * u1 - ab[i] * u2) / det);
            if t.into_iter().chain(b).all(f32::is_finite) {
                for i in ids {
                    for (sum, derivative) in derivatives[i].iter_mut().zip([t, b]) {
                        for (sum, value) in sum.iter_mut().zip(derivative) {
                            *sum += value;
                        }
                    }
                }
            }
        }
    }
    for (i, vertex) in vertices.iter_mut().enumerate() {
        let normal = unit(vertex.normal).unwrap_or([0., 0., 1.]);
        if normals {
            vertex.normal = normal;
        }
        if tangents {
            let [t, b] = derivatives[i];
            let projection = dot(t, normal);
            let (tangent, sign) = if let Some(tangent) = unit(sub(t, normal.map(|x| x * projection))) {
                // Gram–Schmidt fixes the tangent direction before the bitangent yields the sign.
                let sign = if dot(cross(normal, tangent), b) < 0. { -1. } else { 1. };
                (tangent, sign)
            } else {
                let axis = if normal[2].abs() < 0.9 { [0., 0., 1.] } else { [0., 1., 0.] };
                (unit(cross(axis, normal)).expect("fallback axis is transverse"), 1.)
            };
            let [x, y, z] = tangent;
            vertex.tangent = [x, y, z, sign];
        }
    }
}

#[derive(Clone, Deserialize)]
struct Node {
    weights: Option<Vec<f32>>,
    name: Option<String>,
    mesh: Option<usize>,
    skin: Option<usize>,
    #[serde(default)]
    children: Vec<usize>,
    matrix: Option<[f32; 16]>,
    translation: Option<Point>,
    rotation: Option<[f32; 4]>,
    scale: Option<Point>,
}

#[derive(Deserialize)]
struct Scene {
    #[serde(default)]
    nodes: Vec<usize>,
}

fn hierarchy(doc: &Document) -> Result<Vec<(usize, Option<usize>)>, String> {
    let mut is_child = vec![false; doc.nodes.len()];
    for node in &doc.nodes {
        for &child in &node.children {
            let flag = is_child.get_mut(child).ok_or("unknown child node")?;
            if std::mem::replace(flag, true) {
                return Err(format!("node {child} has multiple parents"));
            }
        }
    }
    let selected = doc.scene.or((!doc.scenes.is_empty()).then_some(0));
    let roots = match selected {
        Some(i) => {
            let roots = &doc.scenes.get(i).ok_or("unknown default scene")?.nodes;
            for &root in roots {
                if *is_child.get(root).ok_or("unknown scene root node")? {
                    return Err(format!("scene node {root} has a parent"));
                }
            }
            roots.clone()
        }
        None => (0..is_child.len()).filter(|&i| !is_child[i]).collect(),
    };

    let mut seen = vec![false; doc.nodes.len()];
    let mut order = Vec::new();
    let mut pending = roots.into_iter().map(|i| (i, None)).collect::<Vec<_>>();
    while let Some((i, parent)) = pending.pop() {
        if std::mem::replace(&mut seen[i], true) {
            return Err(format!("node {i} appears twice in the scene"));
        }
        let node = &doc.nodes[i];
        if node.mesh.is_some_and(|m| m >= doc.meshes.as_deref().unwrap_or_default().len()) {
            return Err(format!("node {i} references an unknown mesh"));
        }
        order.push((i, parent));
        pending.extend(node.children.iter().map(|&child| (child, Some(i))));
    }
    if selected.is_none() && seen.contains(&false) {
        return Err("cycle in glTF node hierarchy".into());
    }
    Ok(order)
}

fn compose(parent: [f32; 16], local: [f32; 16]) -> [f32; 16] {
    // The first index is the column, so composition is parent * local.
    std::array::from_fn(|j| (0..4).map(|k| parent[4 * k + j % 4] * local[4 * (j / 4) + k]).sum())
}

fn nodes(doc: &Document) -> Result<Vec<PbrNode>, String> {
    let mut nodes: Vec<Option<PbrNode>> = vec![None; doc.nodes.len()];
    for (i, parent) in hierarchy(doc)? {
        let node = &doc.nodes[i];
        if node.skin.is_some() {
            return Err(format!("node {i} uses unsupported skinning"));
        }
        let local = node.local().map_err(|e| format!("node {i}: {e}"))?;
        let transform = parent.map_or(local, |p| compose(nodes[p].as_ref().unwrap().transform, local));
        if !transform.into_iter().all(f32::is_finite) {
            return Err(format!("nonfinite transform for node {i}"));
        }
        nodes[i] = Some(PbrNode {
            name: node.name.clone().unwrap_or_else(|| i.to_string()),
            mesh: node.mesh,
            transform,
        });
    }
    Ok(nodes.into_iter().flatten().collect())
}

impl Node {
    fn local(&self) -> Result<[f32; 16], &'static str> {
        if let Some(matrix) = self.matrix {
            if self.translation.is_some() || self.rotation.is_some() || self.scale.is_some() {
                return Err("matrix and TRS are mutually exclusive");
            }
            return Ok(matrix);
        }
        let [tx, ty, tz] = self.translation.unwrap_or([0.; 3]);
        let [sx, sy, sz] = self.scale.unwrap_or([1.; 3]);
        let q = self.rotation.unwrap_or([0., 0., 0., 1.]).map(f64::from);
        let norm_sq = q.iter().map(|x| x * x).sum::<f64>();
        if !norm_sq.is_finite() || norm_sq == 0. {
            return Err("invalid rotation quaternion");
        }
        let [x, y, z, w] = q;
        let s = 2. / norm_sq;
        let xx = s * x * x;
        let yy = s * y * y;
        let zz = s * z * z;
        let xy = s * x * y;
        let xz = s * x * z;
        let yz = s * y * z;
        let wx = s * w * x;
        let wy = s * w * y;
        let wz = s * w * z;
        Ok([
            sx * (1. - yy - zz) as f32, sx * (xy + wz) as f32, sx * (xz - wy) as f32, 0.,
            sy * (xy - wz) as f32, sy * (1. - xx - zz) as f32, sy * (yz + wx) as f32, 0.,
            sz * (xz + wy) as f32, sz * (yz - wx) as f32, sz * (1. - xx - yy) as f32, 0.,
            tx, ty, tz, 1.,
        ])
    }
}

/// Frame a JSON document and optional BIN payload as a GLB fixture.
pub fn write_glb(json: &[u8], bin: &[u8]) -> Result<Vec<u8>, String> {
    let padded = |data: &[u8]| {
        u32::try_from(data.len()).ok().and_then(|n| n.checked_next_multiple_of(4)).ok_or("GLB chunk too large")
    };
    let chunks = [(0x4e4f534au32, json, padded(json)?, b' '), (0x004e4942, bin, padded(bin)?, 0)];
    let length = chunks.iter().try_fold(12u32, |len, &(_, _, size, _)| {
        if size == 0 { Some(len) } else { len.checked_add(8)?.checked_add(size) }
    }).ok_or("GLB too large")?;
    let mut bytes = Vec::with_capacity(length as usize);
    bytes.extend(b"glTF");
    bytes.extend(2u32.to_le_bytes());
    bytes.extend(length.to_le_bytes());
    for (tag, data, size, pad) in chunks {
        if size != 0 {
            bytes.extend(size.to_le_bytes());
            bytes.extend(tag.to_le_bytes());
            bytes.extend(data);
            bytes.resize(bytes.len() + (size as usize - data.len()), pad);
        }
    }
    Ok(bytes)
}
