//! Stage-0 glTF handle (06 §18). Asset indices address the whole bundle.
pub mod instanced;
pub use instanced::{IndirectDrawArgsGpu, InstanceRowGpu, InstancedMeshPack, MeshProtoGpu};
mod pbr;
pub mod pbr_pack;

pub use pbr::animation::{AnimatedScene, AnimationError};
pub use pbr::{
    AlphaMode, PbrMaterial, PbrMesh, PbrNode, PbrPrimitive, PbrScene, PbrTexture, PbrVertex,
    load_pbr, load_pbr_bytes,
};
pub use pbr_pack::{PackedCorner, PackedDraw, PackedVertex, PbrScenePack};
#[doc(hidden)]
pub use pbr::write_glb;

use loft_abi::MeshAsset;
use loft_ir::{Code, Diag, Res, Span};
use std::collections::BTreeMap;

#[derive(Debug, Default)]
pub struct GltfScene {
    pub meshes: BTreeMap<String, MeshAsset>,
    pub nodes: BTreeMap<String, MeshAsset>,
}

impl GltfScene {
    pub fn mesh(&self, name: &str, site: Span) -> Res<MeshAsset> {
        self.meshes.get(name).or_else(|| self.nodes.get(name)).copied().ok_or_else(|| {
            Diag::new(
                Code::E602,
                site,
                format!("no imported mesh named {name:?}"),
                "use a mesh name from this glTF scene",
            )
        })
    }
}

use loft_check::{program::Instance, source::Graph};
use loft_eval::bvh::{Bvh2, Ray};
use loft_parse::ast::*;
use pbr::load;
use std::path::{Path, PathBuf};

type Point = [f32; 3];
type Triangle = [Point; 3];

pub struct Mesh {
    pub name: String,
    pub node_names: Vec<String>,
    pub group_names: Vec<String>,
    pub triangles: Vec<Triangle>,
    tree: Bvh2,
    pub lo: Point,
    pub hi: Point,
    pub color: Point,
    pub roughness: f32,
    pub metal: f32,
    // The end triangle index is exclusive. Each primitive shares one material.
    materials: Vec<(usize, Factors)>,
}

impl Mesh {
    /// Preferred human-readable part name for spatial inspection (first glTF node name, else mesh name).
    pub fn part_name(&self) -> &str {
        self.node_names.first().map(String::as_str).unwrap_or(&self.name)
    }

    fn new(
        name: String,
        node_names: Vec<String>,
        group_names: Vec<String>,
        triangles: Vec<Triangle>,
        materials: Vec<(usize, Factors)>,
    ) -> Result<Self, String> {
        if triangles.is_empty() { return Err("mesh contains no triangles".into()); }
        let mut bounds = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3]);
        let instances = triangles.iter().enumerate().map(|(row, triangle)| {
            let lo = std::array::from_fn(|axis| triangle.iter().map(|p| p[axis]).fold(f32::INFINITY, f32::min));
            let hi = std::array::from_fn(|axis| triangle.iter().map(|p| p[axis]).fold(f32::NEG_INFINITY, f32::max));
            for axis in 0..3 {
                bounds.0[axis] = bounds.0[axis].min(lo[axis]);
                bounds.1[axis] = bounds.1[axis].max(hi[axis]);
            }
            Instance { kind: 0, row: row as u32, lo, hi }
        }).collect::<Vec<_>>();
        let tree = Bvh2::build(&instances).map_err(|e| format!("triangle bounds: {e:?}"))?;
        let Factors { color, roughness, metal } = materials[0].1;
        Ok(Self { name, node_names, group_names, triangles, tree, lo: bounds.0, hi: bounds.1, color, roughness, metal, materials })
    }

    pub fn hit(&self, origin: Point, dir: Point) -> f32 {
        let Ok(ray) = Ray::new(origin, dir, 0.0, f32::INFINITY) else { return -1.; };
        self.tree.trace(ray, |leaf, _| {
            let [a, b, c] = self.triangles[leaf.row_id as usize];
            let edge_a = sub(b, a);
            let edge_b = sub(c, a);
            let p = cross(dir, edge_b);
            let det = dot(edge_a, p);
            if det == 0.0 { return Ok(None); }
            let s = sub(origin, a);
            let u = dot(s, p) / det;
            let q = cross(s, edge_a);
            let v = dot(dir, q) / det;
            Ok::<_, std::convert::Infallible>((u >= 0. && v >= 0. && u + v <= 1.).then(|| dot(edge_b, q) / det))
        }).unwrap().map_or(-1., |(_, t)| t)
    }
}

fn sub(a: Point, b: Point) -> Point { std::array::from_fn(|i| a[i] - b[i]) }
fn dot(a: Point, b: Point) -> f32 { a.into_iter().zip(b).map(|(x, y)| x * y).sum() }
fn cross([x, y, z]: Point, [a, b, c]: Point) -> Point { [y * c - z * b, z * a - x * c, x * b - y * a] }

pub fn words(meshes: &[Mesh]) -> Vec<f32> {
    let mut data = vec![0.; 8 * meshes.len()];
    for (i, mesh) in meshes.iter().enumerate() {
        let off = data.len() as u32;
        data[i * 8..i * 8 + 8].copy_from_slice(&[
            f32::from_bits(off), f32::from_bits(mesh.triangles.len() as u32),
            mesh.color[0], mesh.color[1], mesh.color[2], mesh.roughness, mesh.metal, 0.,
        ]);
        data.extend(mesh.triangles.iter().flatten().flatten().copied());
        // These offsets are private to the emitted mesh module and its LUT.
        // The header's inline material keeps the single-primitive path direct.
        let header = data.len();
        data[i * 8 + 7] = f32::from_bits(header as u32);
        let nodes = header + 3;
        let leaves = nodes + mesh.tree.nodes().len() * 8;
        let materials = leaves + mesh.tree.leaves().len();
        data.extend([
            f32::from_bits(nodes as u32),
            f32::from_bits(leaves as u32),
            f32::from_bits(if mesh.materials.len() > 1 { materials as u32 } else { 0 }),
        ]);
        for node in mesh.tree.nodes() {
            data.extend(node.lo);
            data.extend(node.hi);
            data.extend([f32::from_bits(node.left_or_first), f32::from_bits(node.count)]);
        }
        data.extend(mesh.tree.leaves().iter().map(|leaf| f32::from_bits(leaf.row_id)));
        if mesh.materials.len() > 1 {
            data.push(f32::from_bits(mesh.materials.len() as u32));
            for &(end, f) in &mesh.materials {
                data.push(f32::from_bits(end as u32));
                data.extend(f.color);
                data.extend([f.roughness, f.metal]);
            }
        }
    }
    data
}

#[derive(Clone, Copy)]
struct Factors {
    color: Point,
    roughness: f32,
    metal: f32,
}

fn relative(path: &Path, value: &str) -> Result<PathBuf, String> {
    relative_to(path.parent().unwrap_or(Path::new("")), value)
}

fn relative_to(base_dir: &Path, value: &str) -> Result<PathBuf, String> {
    let child = Path::new(value);
    if child.is_absolute() || value.contains(':') {
        return Err("glTF paths must be local and relative to the containing file".into());
    }
    Ok(base_dir.join(child))
}

pub fn lower(src: &Graph, modules: &mut [Module]) -> Res<Vec<Mesh>> {
    fn error(span: Span, message: impl Into<String>) -> Diag {
        Diag::new(Code::E602, span, message, "use a supported static glTF triangle mesh")
    }
    fn string(arg: &Arg) -> Res<String> {
        if let ExprKind::String(value) = &arg.value.kind {
            serde_json::from_str(value).map_err(|e| error(arg.value.span, format!("invalid string: {e}")))
        } else {
            Err(error(arg.value.span, "expected a quoted path or mesh name"))
        }
    }
    fn expr(e: &mut Expr, handles: &BTreeMap<String, PathBuf>, scenes: &BTreeMap<PathBuf, GltfScene>) -> Res<()> {
        match &mut e.kind {
            ExprKind::Call { callee, args } if callee.name == ".mesh" => {
                let [receiver, name] = args.as_slice() else { return Err(error(e.span, "mesh takes one name")); };
                let ExprKind::Name(handle) = &receiver.value.kind else { return Err(error(e.span, "bind the import before looking up its meshes")); };
                let path = handles.get(handle).ok_or_else(|| error(e.span, format!("unknown glTF handle {handle}")))?;
                let index = scenes[path].mesh(&string(name)?, name.value.span)?.0;
                e.kind = ExprKind::Num { value: index.into(), suffix: NumSuffix::None, text: index.to_string(), float: false };
            }
            ExprKind::Call { args, .. } | ExprKind::Ctor { args, .. } | ExprKind::FiniteDiff { args, .. } =>
                args.iter_mut().try_for_each(|a| expr(&mut a.value, handles, scenes))?,
            ExprKind::Unary(_, a) | ExprKind::Member(a, _) => expr(a, handles, scenes)?,
            ExprKind::Binary(_, a, b) | ExprKind::Index(a, b) => {
                expr(a, handles, scenes)?;
                expr(b, handles, scenes)?;
            }
            ExprKind::If { .. } | ExprKind::Unproved { .. } | ExprKind::Num { .. } | ExprKind::Bool(_)
            | ExprKind::String(_) | ExprKind::Name(_) => {}
        }
        Ok(())
    }
    fn block(src: &Graph, b: &mut Block, mut handles: BTreeMap<String, PathBuf>,
        scenes: &mut BTreeMap<PathBuf, GltfScene>, meshes: &mut Vec<Mesh>) -> Res<()> {
        let mut stmts = Vec::with_capacity(b.stmts.len());
        for mut stmt in std::mem::take(&mut b.stmts) {
            match &mut stmt {
                Stmt::Let { name, mutable: false, ty: None, value: Expr {
                    kind: ExprKind::Call { callee, args }, span, ..
                } } if callee.name == "import_gltf" => {
                    let [arg] = args.as_slice() else { return Err(error(*span, "import_gltf takes one path")); };
                    let source = src.source_path(span.file);
                    let path = relative(source, &string(arg)?).map_err(|e| error(*span, e))?;
                    if !scenes.contains_key(&path) {
                        scenes.insert(path.clone(), load(&path, meshes).map_err(|e| error(*span, e))?);
                    }
                    handles.insert(name.name.clone(), path);
                    continue;
                }
                Stmt::Let { value, name, .. } => {
                    expr(value, &handles, scenes)?;
                    handles.remove(&name.name);
                }
                Stmt::Emit { fields, .. } => fields.iter_mut().try_for_each(|(_, e)| expr(e, &handles, scenes))?,
                Stmt::ImportTable { index, .. } => expr(index, &handles, scenes)?,
                Stmt::For { body, var, .. } | Stmt::Each { body, var, .. } => {
                    let mut inner = handles.clone();
                    inner.remove(&var.name);
                    block(src, body, inner, scenes, meshes)?;
                }
                Stmt::If { then, otherwise, .. } => {
                    block(src, then, handles.clone(), scenes, meshes)?;
                    if let Some(otherwise) = otherwise { block(src, otherwise, handles.clone(), scenes, meshes)?; }
                }
                Stmt::Assign { .. } | Stmt::Map { .. } | Stmt::Return(..) | Stmt::Expr(_) => {}
            }
            stmts.push(stmt);
        }
        b.stmts = stmts;
        Ok(())
    }
    let mut meshes = Vec::new();
    let mut scenes = BTreeMap::new();
    for item in modules.iter_mut().flat_map(|m| &mut m.items) {
        if let Item::Build(f) | Item::Fn(f) = item && f.comptime {
            block(src, &mut f.body, BTreeMap::new(), &mut scenes, &mut meshes)?;
        }
    }
    Ok(meshes)
}
