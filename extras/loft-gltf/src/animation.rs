//! CPU reference and offline bake path for animated glTF into the existing PBR tables.
use super::{
    Document, Geometry, Node, PbrMesh, PbrPrimitive, PbrScene, Point, Primitive, assemble, compose, cross,
    dot, generate_frames, hierarchy, read_uri, sub, unit,
};
use serde::Deserialize;
use std::{
    collections::{BTreeMap, BTreeSet},
    fmt,
    path::Path,
};

type Matrix = [f32; 16];
const IDENTITY: Matrix = [1., 0., 0., 0., 0., 1., 0., 0., 0., 0., 1., 0., 0., 0., 0., 1.];

#[derive(Debug, PartialEq)]
pub enum AnimationError {
    Invalid(String),
    Unsupported(String),
    UnknownClip(usize),
}

impl fmt::Display for AnimationError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Invalid(s) => write!(f, "invalid character data: {s}"),
            Self::Unsupported(s) => write!(f, "unsupported character feature: {s}"),
            Self::UnknownClip(i) => write!(f, "unknown animation clip {i}"),
        }
    }
}

impl std::error::Error for AnimationError {}
impl From<String> for AnimationError {
    fn from(s: String) -> Self {
        Self::Invalid(s)
    }
}
impl From<&str> for AnimationError {
    fn from(s: &str) -> Self {
        Self::Invalid(s.to_owned())
    }
}
impl From<serde_json::Error> for AnimationError {
    fn from(e: serde_json::Error) -> Self {
        Self::Invalid(e.to_string())
    }
}
type Result<T> = std::result::Result<T, AnimationError>;

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct SkinInput {
    joints: Vec<usize>,
    inverse_bind_matrices: Option<usize>,
}

struct Skin {
    joints: Vec<usize>,
    inverse: Vec<Matrix>,
}

struct Influences {
    joints: Vec<[u16; 4]>,
    weights: Vec<[f32; 4]>,
}

#[derive(Default)]
struct Morph {
    positions: Vec<Point>,
    normals: Vec<Point>,
    tangents: Vec<Point>,
}

struct Deform {
    influences: Vec<Influences>,
    targets: Vec<Morph>,
    need_normals: bool,
    need_tangents: bool,
}

#[derive(Deserialize)]
struct Sparse {
    count: usize,
    indices: SparseView,
    values: SparseView,
}
#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct SparseView {
    buffer_view: usize,
    #[serde(default)]
    byte_offset: usize,
    component_type: Option<u32>,
}

impl Geometry<'_, '_> {
    fn morph(&self, id: usize, count: usize) -> Result<Vec<Point>> {
        let a = self.accessors.get(id).ok_or("missing morph accessor")?;
        if a.count != count || a.component_type != 5126 || a.shape != "VEC3" || a.normalized {
            return Err("morph must have one float VEC3 per vertex".into());
        }
        let Some(sparse) = &a.sparse else {
            return Ok(self.attribute(id, "morph", "VEC3")?);
        };
        let sparse: Sparse = serde_json::from_value(sparse.clone())?;
        if sparse.count == 0 || sparse.count > count {
            return Err("invalid sparse morph count".into());
        }
        let bytes = |v: &SparseView, n: usize| -> Result<&[u8]> {
            let view = self.views.get(v.buffer_view).ok_or("missing sparse view")?;
            if view.byte_stride.is_some() {
                return Err("strided sparse view".into());
            }
            let len = sparse.count.checked_mul(n).ok_or("sparse size overflow")?;
            Ok(view
                .bytes(self.buffers)?
                .get(v.byte_offset..)
                .and_then(|b| b.get(..len))
                .ok_or("truncated sparse view")?)
        };
        let n = match sparse.indices.component_type {
            Some(5121) => 1,
            Some(5123) => 2,
            Some(5125) => 4,
            _ => return Err("invalid sparse index type".into()),
        };
        let ids = bytes(&sparse.indices, n)?.chunks_exact(n);
        let values = bytes(&sparse.values, 12)?.as_chunks::<12>().0;
        let decode = |b: &[u8]| -> Point {
            std::array::from_fn(|i| f32::from_le_bytes(b[i * 4..i * 4 + 4].try_into().unwrap()))
        };
        let mut out = if a.buffer_view.is_some() {
            let dense = super::Accessor {
                sparse: None,
                buffer_view: a.buffer_view,
                byte_offset: a.byte_offset,
                component_type: 5126,
                count,
                shape: "VEC3".into(),
                normalized: false,
            };
            dense.elements(self.views, self.buffers, 12, "VEC3")?.map(decode).collect()
        } else {
            vec![[0.; 3]; count]
        };
        let mut last = None;
        for (idx, value) in ids.zip(values) {
            let mut word = [0; 4];
            word[..n].copy_from_slice(idx);
            let i = u32::from_le_bytes(word) as usize;
            if i >= count || last.is_some_and(|prev| prev >= i) {
                return Err("unordered or invalid sparse morph index".into());
            }
            out[i] = decode(value);
            last = Some(i);
        }
        if out.iter().flatten().any(|x| !x.is_finite()) {
            return Err("nonfinite morph delta".into());
        }
        Ok(out)
    }

    fn deformation(&self, p: &mut Primitive) -> Result<Deform> {
        let a = self
            .accessors
            .get(*p.attributes.get("POSITION").ok_or("missing POSITION")?)
            .ok_or("missing POSITION accessor")?;
        // Validate the base span before allocating any dense sparse-target arrays.
        if a.sparse.is_some() {
            return Err(AnimationError::Unsupported("sparse base geometry".into()));
        }
        let _ = a.elements(self.views, self.buffers, 12, "VEC3")?;
        let count = a.count;
        let mut targets = Vec::new();
        if let Some(value) = p.targets.take() {
            let maps: Vec<BTreeMap<String, usize>> = serde_json::from_value(value)?;
            for map in maps {
                if map.is_empty() {
                    return Err("empty morph target".into());
                }
                let mut m = Morph::default();
                for (name, id) in map {
                    let dest = match name.as_str() {
                        "POSITION" => &mut m.positions,
                        "NORMAL" => &mut m.normals,
                        "TANGENT" => &mut m.tangents,
                        _ => return Err(AnimationError::Unsupported(format!("morph attribute {name}"))),
                    };
                    if !p.attributes.contains_key(&name) {
                        return Err(format!("missing base {name}").into());
                    }
                    *dest = self.morph(id, count)?;
                }
                targets.push(m);
            }
        }
        let mut influences = Vec::new();
        for key in p.attributes.keys() {
            if (key.starts_with("JOINTS_") || key.starts_with("WEIGHTS_"))
                && !matches!(key.as_str(), "JOINTS_0" | "JOINTS_1" | "WEIGHTS_0" | "WEIGHTS_1")
            {
                return Err(AnimationError::Unsupported(key.clone()));
            }
        }
        for set in 0..2 {
            let pair =
                (p.attributes.get(&format!("JOINTS_{set}")), p.attributes.get(&format!("WEIGHTS_{set}")));
            let (j, w) = match pair {
                (None, None) => continue,
                (Some(&j), Some(&w)) if set == influences.len() => (j, w),
                _ => return Err("unpaired or nonconsecutive joint sets".into()),
            };
            let a = self.accessors.get(j).ok_or("missing joint accessor")?;
            let n = match (a.component_type, a.normalized) {
                (5121, false) => 1,
                (5123, false) => 2,
                _ => return Err("JOINTS must be unsigned byte or short".into()),
            };
            let joints: Vec<[u16; 4]> = a
                .elements(self.views, self.buffers, n * 4, "VEC4")?
                .map(|b| {
                    std::array::from_fn(|i| {
                        if n == 1 { b[i] as u16 } else { u16::from_le_bytes([b[2 * i], b[2 * i + 1]]) }
                    })
                })
                .collect();
            let weights = self.attribute::<4>(w, "WEIGHTS", "VEC4")?;
            if joints.len() != count
                || weights.len() != count
                || weights.iter().flatten().any(|v| *v < 0. || *v > 1.)
            {
                return Err("invalid skin weights or joint count".into());
            }
            influences.push(Influences { joints, weights });
        }
        if !influences.is_empty() {
            for i in 0..count {
                let sum = influences.iter().flat_map(|set| set.weights[i]).sum::<f32>();
                if sum <= 0. {
                    return Err("vertex has zero skin weight".into());
                }
                for set in &mut influences {
                    set.weights[i] = set.weights[i].map(|w| w / sum);
                }
            }
        }
        Ok(Deform {
            influences,
            targets,
            need_normals: !p.attributes.contains_key("NORMAL"),
            need_tangents: !p.attributes.contains_key("TANGENT"),
        })
    }
}

#[derive(Deserialize)]
struct ClipInput {
    name: Option<String>,
    samplers: Vec<Sampler>,
    channels: Vec<Channel>,
}
#[derive(Deserialize)]
struct Sampler {
    input: usize,
    output: usize,
    interpolation: Option<String>,
}
#[derive(Deserialize)]
struct Channel {
    sampler: usize,
    target: Target,
}
#[derive(Deserialize)]
struct Target {
    node: usize,
    path: String,
}

enum Interpolation {
    Step,
    Linear,
    Cubic,
}
#[derive(PartialEq)]
enum Property {
    Translation,
    Scale,
    Rotation,
    Weights,
}

struct Track {
    node: usize,
    property: Property,
    interpolation: Interpolation,
    time: Vec<f32>,
    values: Vec<f32>,
}

struct Clip {
    name: String,
    end: f32,
    tracks: Vec<Track>,
}

impl Clip {
    fn decode(input: ClipInput, g: &Geometry<'_, '_>, nodes: &[Node]) -> Result<Self> {
        let mut tracks = Vec::new();
        let mut seen = BTreeSet::new();
        let mut end = 0.0_f32;
        for channel in input.channels {
            let Target { node, path } = channel.target;
            let target = nodes.get(node).ok_or("unknown channel node")?;
            if !seen.insert((node, path.clone())) {
                return Err("duplicate animation channel".into());
            }
            let s = input.samplers.get(channel.sampler).ok_or("unknown sampler")?;
            let time: Vec<f32> = g.attribute::<1>(s.input, "time", "SCALAR")?.into_iter().flatten().collect();
            if time[0] < 0. || time.windows(2).any(|t| t[0] >= t[1]) {
                return Err("invalid key times".into());
            }
            end = end.max(time[time.len() - 1]);
            let (interpolation, stride) = match s.interpolation.as_deref().unwrap_or("LINEAR") {
                "LINEAR" => (Interpolation::Linear, 1),
                "STEP" => (Interpolation::Step, 1),
                "CUBICSPLINE" if time.len() >= 2 => (Interpolation::Cubic, 3),
                "CUBICSPLINE" => return Err("spline requires two keys".into()),
                other => return Err(AnimationError::Unsupported(format!("interpolation {other}"))),
            };
            let (property, width, values): (_, usize, Vec<f32>) = match path.as_str() {
                "translation" | "scale" => (
                    if path == "translation" { Property::Translation } else { Property::Scale },
                    3,
                    g.attribute::<3>(s.output, &path, "VEC3")?.into_iter().flatten().collect(),
                ),
                "rotation" => (
                    Property::Rotation,
                    4,
                    g.attribute::<4>(s.output, &path, "VEC4")?.into_iter().flatten().collect(),
                ),
                "weights" => (
                    Property::Weights,
                    target.weights.as_ref().ok_or("node has no targets")?.len(),
                    g.attribute::<1>(s.output, &path, "SCALAR")?.into_iter().flatten().collect(),
                ),
                _ => return Err(AnimationError::Unsupported(format!("channel {path}"))),
            };
            if target.matrix.is_some() && property != Property::Weights {
                return Err("TRS channel on matrix node".into());
            }
            if width == 0
                || time.len().checked_mul(stride).and_then(|n| n.checked_mul(width)) != Some(values.len())
            {
                return Err(format!("wrong output count for {path}").into());
            }
            if property == Property::Rotation {
                for key in values.chunks_exact(4 * stride) {
                    let q = &key[4 * (stride / 2)..][..4];
                    if (q.iter().map(|x| x * x).sum::<f32>() - 1.).abs() > 0.002 {
                        return Err("rotation key is not a unit quaternion".into());
                    }
                }
            }
            tracks.push(Track { node, property, interpolation, time, values });
        }
        if tracks.is_empty() {
            return Err("empty clip".into());
        }
        Ok(Self { name: input.name.unwrap_or_default(), end, tracks })
    }
}

impl Track {
    fn apply(&self, nodes: &mut [Node], seconds: f32) {
        let node = &mut nodes[self.node];
        let out: &mut [f32] = match self.property {
            Property::Translation => node.translation.get_or_insert([0.; 3]),
            Property::Rotation => node.rotation.get_or_insert([0.; 4]),
            Property::Scale => node.scale.get_or_insert([1.; 3]),
            Property::Weights => node.weights.as_mut().unwrap(),
        };
        let n = out.len();
        let hi = self.time.partition_point(|&t| t <= seconds);
        let lo = hi.saturating_sub(1);
        let cubic = matches!(self.interpolation, Interpolation::Cubic);
        let key = |i: usize| if cubic { (3 * i + 1) * n } else { i * n };
        let a = &self.values[key(lo)..][..n];
        if hi == 0 || hi == self.time.len() || matches!(self.interpolation, Interpolation::Step) {
            out.copy_from_slice(a);
            return;
        }
        let b = &self.values[key(hi)..][..n];
        let dt = self.time[hi] - self.time[lo];
        let t = (seconds - self.time[lo]) / dt;
        let (mut u, mut v) = (1. - t, t);
        if cubic {
            let t2 = t * t;
            let t3 = t2 * t;
            for k in 0..n {
                let left = self.values[key(lo) + n + k];
                let right = self.values[key(hi) - n + k];
                out[k] = (2. * t3 - 3. * t2 + 1.) * a[k]
                    + (t3 - 2. * t2 + t) * dt * left
                    + (3. * t2 - 2. * t3) * b[k]
                    + (t3 - t2) * dt * right;
            }
            // Node::local normalizes the quaternion after Hermite evaluation.
            return;
        }
        if self.property == Property::Rotation {
            let d = a.iter().zip(b).map(|(x, y)| x * y).sum::<f32>();
            if d.abs() < 0.9995 {
                let angle = d.abs().acos();
                u = (u * angle).sin() / angle.sin();
                v = (v * angle).sin() / angle.sin();
            }
            if d < 0. {
                v = -v;
            }
        }
        for i in 0..n {
            out[i] = u * a[i] + v * b[i];
        }
    }
}

/// Samples absolute clip time into reusable PBR meshes. Each node has independent pose storage.
pub struct AnimatedScene {
    bind: Vec<PbrMesh>,
    nodes: Vec<Node>,
    order: Vec<(usize, Option<usize>)>,
    visible: Vec<usize>,
    deformations: Vec<Vec<Deform>>,
    skins: Vec<Skin>,
    clips: Vec<Clip>,
    frame: PbrScene,
}

impl AnimatedScene {
    /// Parse glTF 2 JSON or GLB. Relative URIs require a base directory.
    pub fn from_bytes(bytes: &[u8], base_dir: Option<&Path>) -> Result<Self> {
        let (mut doc, bin) = Document::parse(bytes)?;
        doc.check_extensions().map_err(AnimationError::Unsupported)?;
        let buffers = doc.read_buffers(bin, |uri| read_uri(uri, base_dir))?;
        let order = hierarchy(&doc)?;
        let mut visible: Vec<_> = order.iter().map(|&(i, _)| i).collect();
        visible.sort_unstable();
        let g = Geometry {
            buffers: &buffers,
            views: doc.buffer_views.as_deref().unwrap_or_default(),
            accessors: doc.accessors.as_deref().unwrap_or_default(),
        };
        let mut skins = Vec::new();
        for value in std::mem::take(&mut doc.skins) {
            let skin: SkinInput = serde_json::from_value(value)?;
            let mut seen = BTreeSet::new();
            if skin.joints.is_empty() || skin.joints.iter().any(|&j| j >= doc.nodes.len() || !seen.insert(j))
            {
                return Err("invalid or duplicate skin joint".into());
            }
            let inverse = match skin.inverse_bind_matrices {
                Some(a) => g.attribute::<16>(a, "inverse bind", "MAT4")?,
                None => vec![IDENTITY; skin.joints.len()],
            };
            if inverse.len() < skin.joints.len() {
                return Err("missing inverse bind matrix".into());
            }
            skins.push(Skin { joints: skin.joints, inverse });
        }
        let mut deformations = Vec::new();
        let mut defaults = Vec::new();
        for mesh in doc.meshes.as_deref_mut().unwrap_or_default() {
            let parts = mesh.primitives.iter_mut().map(|p| g.deformation(p)).collect::<Result<Vec<_>>>()?;
            let n = parts.iter().map(|d| d.targets.len()).max().unwrap_or(0);
            if parts.iter().any(|d| !d.targets.is_empty() && d.targets.len() != n) {
                return Err("morph counts differ within mesh".into());
            }
            let w = mesh.weights.take().unwrap_or_else(|| vec![0.; n]);
            if w.len() != n {
                return Err("invalid mesh weight count".into());
            }
            defaults.push(w);
            deformations.push(parts);
        }
        let mut nodes = doc.nodes.clone();
        for (i, node) in nodes.iter_mut().enumerate() {
            let Some(m) = node.mesh else {
                if node.skin.is_some() || node.weights.is_some() {
                    return Err("missing mesh for skin or morph".into());
                }
                continue;
            };
            let w = defaults.get(m).ok_or("unknown mesh")?;
            if node.weights.get_or_insert_with(|| w.clone()).len() != w.len() {
                return Err("invalid node weight count".into());
            }
            if let Some(s) = node.skin {
                let skin = skins.get(s).ok_or("unknown skin")?;
                if visible.binary_search(&i).is_ok()
                    && skin.joints.iter().any(|j| visible.binary_search(j).is_err())
                {
                    return Err("joint outside selected scene".into());
                }
                for p in &deformations[m] {
                    if p.influences.is_empty()
                        || p.influences
                            .iter()
                            .flat_map(|set| set.joints.iter().flatten())
                            .any(|&j| j as usize >= skin.joints.len())
                    {
                        return Err("missing or out-of-range skin joints".into());
                    }
                }
                // Retain the original rig above. Only the bind mesh enters the static PBR path.
                doc.nodes[i].skin = None;
            }
        }
        let clips = std::mem::take(&mut doc.animations)
            .into_iter()
            .map(|v| Clip::decode(serde_json::from_value(v)?, &g, &nodes))
            .collect::<Result<Vec<_>>>()?;
        let mut frame = assemble(doc, &buffers, base_dir)?;
        let bind = std::mem::take(&mut frame.meshes);
        for node in &mut frame.nodes {
            if let Some(mesh) = node.mesh {
                node.mesh = Some(frame.meshes.len());
                frame.meshes.push(bind[mesh].clone());
            }
        }
        Ok(Self { bind, nodes, order, visible, deformations, skins, clips, frame })
    }

    /// Clip names and end times in seconds, in file order.
    pub fn clips(&self) -> impl ExactSizeIterator<Item = (&str, f32)> {
        self.clips.iter().map(|c| (c.name.as_str(), c.end))
    }

    /// Evaluate authored TRS and morph defaults with no clip applied.
    pub fn rest(&mut self) -> Result<&PbrScene> {
        self.pose(self.nodes.clone())
    }

    /// Evaluate the clip at an absolute time, clamping tracks outside the key range.
    pub fn sample(&mut self, clip: usize, seconds: f32) -> Result<&PbrScene> {
        if !seconds.is_finite() {
            return Err("nonfinite playback time".into());
        }
        let c = self.clips.get(clip).ok_or(AnimationError::UnknownClip(clip))?;
        let mut nodes = self.nodes.clone();
        for track in &c.tracks {
            track.apply(&mut nodes, seconds);
        }
        self.pose(nodes)
    }

    fn pose(&mut self, nodes: Vec<Node>) -> Result<&PbrScene> {
        let mut world = vec![IDENTITY; nodes.len()];
        for &(i, parent) in &self.order {
            let local = nodes[i].local()?;
            world[i] = parent.map_or(local, |p| compose(world[p], local));
            if world[i].iter().any(|v| !v.is_finite()) {
                return Err("nonfinite pose transform".into());
            }
        }
        let palettes = self
            .skins
            .iter()
            .map(|s| {
                s.joints.iter().zip(&s.inverse).map(|(&j, &inv)| compose(world[j], inv)).collect::<Vec<_>>()
            })
            .collect::<Vec<_>>();
        for (node, &i) in self.frame.nodes.iter_mut().zip(&self.visible) {
            let src = &nodes[i];
            let palette = src.skin.map(|s| palettes[s].as_slice());
            // Joint matrices include the entire parent chain. Applying the mesh transform
            // a second time breaks assets where the mesh is offset from its skeleton.
            node.transform = if palette.is_some() { IDENTITY } else { world[i] };
            let (Some(output), Some(input)) = (node.mesh, src.mesh) else { continue };
            let mesh = &mut self.frame.meshes[output];
            mesh.lo = [f32::INFINITY; 3];
            mesh.hi = [f32::NEG_INFINITY; 3];
            for ((p, base), d) in
                mesh.primitives.iter_mut().zip(&self.bind[input].primitives).zip(&self.deformations[input])
            {
                d.apply(p, base, src.weights.as_deref().unwrap_or_default(), palette)?;
                for k in 0..3 {
                    mesh.lo[k] = mesh.lo[k].min(p.lo[k]);
                    mesh.hi[k] = mesh.hi[k].max(p.hi[k]);
                }
            }
        }
        Ok(&self.frame)
    }
}

impl Deform {
    fn apply(
        &self,
        p: &mut PbrPrimitive,
        base: &PbrPrimitive,
        weights: &[f32],
        palette: Option<&[Matrix]>,
    ) -> Result<()> {
        p.vertices.copy_from_slice(&base.vertices);
        for (target, &weight) in self.targets.iter().zip(weights) {
            if weight == 0. {
                continue;
            }
            for (v, d) in p.vertices.iter_mut().zip(&target.positions) {
                for (x, delta) in v.position.iter_mut().zip(d) {
                    *x += weight * delta;
                }
            }
            for (v, d) in p.vertices.iter_mut().zip(&target.normals) {
                for (x, delta) in v.normal.iter_mut().zip(d) {
                    *x += weight * delta;
                }
            }
            for (v, d) in p.vertices.iter_mut().zip(&target.tangents) {
                for (x, delta) in v.tangent.iter_mut().zip(d) {
                    *x += weight * delta;
                }
            }
        }
        p.lo = [f32::INFINITY; 3];
        p.hi = [f32::NEG_INFINITY; 3];
        for (i, vertex) in p.vertices.iter_mut().enumerate() {
            let mut m = IDENTITY;
            if let Some(matrices) = palette {
                m = [0.; 16];
                for set in &self.influences {
                    for (j, w) in set.joints[i].into_iter().zip(set.weights[i]) {
                        if w > 0. {
                            for (x, value) in m.iter_mut().zip(matrices[j as usize]) {
                                *x += w * value;
                            }
                        }
                    }
                }
            }
            let vector = |v: Point| -> Point {
                std::array::from_fn(|k| m[k] * v[0] + m[k + 4] * v[1] + m[k + 8] * v[2])
            };
            let pos = vector(vertex.position);
            for k in 0..3 {
                let x = pos[k] + m[12 + k];
                if !x.is_finite() {
                    return Err("nonfinite posed position".into());
                }
                vertex.position[k] = x;
                p.lo[k] = p.lo[k].min(x);
                p.hi[k] = p.hi[k].max(x);
            }
            if self.need_normals {
                vertex.normal = [0.; 3];
                continue;
            }
            // Inverse-transpose with the length factored out. Mirror the tangent sign too.
            let [a, b, c] = [0, 4, 8].map(|k| [m[k], m[k + 1], m[k + 2]]);
            let cof = [cross(b, c), cross(c, a), cross(a, b)];
            let det = dot(a, cof[0]);
            if det == 0. || !det.is_finite() {
                return Err("singular skin normal matrix".into());
            }
            let n = unit(std::array::from_fn(|k| {
                det.signum() * (0..3).map(|j| cof[j][k] * vertex.normal[j]).sum::<f32>()
            }))
            .ok_or("invalid posed normal")?;
            vertex.normal = n;
            if !self.need_tangents {
                let [x, y, z, w] = vertex.tangent;
                let t = vector([x, y, z]);
                let [x, y, z] = unit(sub(t, n.map(|v| v * dot(t, n)))).ok_or("invalid posed tangent")?;
                vertex.tangent = [x, y, z, w * det.signum()];
            }
        }
        if self.need_normals || self.need_tangents {
            generate_frames(
                &mut p.vertices,
                &p.indices,
                self.need_normals,
                self.need_normals || self.need_tangents,
            );
        }
        Ok(())
    }
}
