//! Layer 1 CPU Spatial & Topology X-Ray (`inspect`):
//! exact bounds, shadow density, framing, GLB/manifest mesh manifoldness (`watertight`, `boundary_edges`,
//! `non_manifold_edges`, `euler_chi`, `genus`, `volume_m3`, `bbox`), and SDF/mesh-upgraded pairwise
//! spatial warnings (`almost_touch`, `interpenetrating`, `occluded_origin`, `almost_coaxial`).

use crate::dag::{CompiledEntry, Session, StepOutcome, StepSpec, parse_overrides};
use loft_passes::{
    emit::Aov,
    eval::{Eval, Rigid, RowVal, Val},
    gltf::{self, PbrScene},
    parse::ast::{FnDecl, QueryKind},
    pose_field,
    program::{AuthoredRun, Draw, Orbit, Pass},
    rot,
};
use serde_json::{Value, json};
use std::{
    collections::HashMap,
    fs,
    path::{Path, PathBuf},
};

pub const USAGE: &str = "loft-tools inspect SCENE.loft|MODEL.glb [--t S] [--parts MANIFEST.json] [--almost-touch-mm 5.0]
  [--set K=V] [--json] [--max-shadow-mm F] [--max-l F] [--max-derive-s F] [--strict]";

const DEFAULT_ALMOST_TOUCH_MM: f64 = 5.0;
const NEAR_M: f32 = 0.05;

type Point = [f32; 3];
type Triangle = [Point; 3];

fn sub(a: Point, b: Point) -> Point {
    [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
}
fn add(a: Point, b: Point) -> Point {
    [a[0] + b[0], a[1] + b[1], a[2] + b[2]]
}
fn scale(a: Point, s: f32) -> Point {
    [a[0] * s, a[1] * s, a[2] * s]
}
fn dot(a: Point, b: Point) -> f32 {
    a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
}
fn cross(a: Point, b: Point) -> Point {
    [
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    ]
}
fn len(a: Point) -> f32 {
    dot(a, a).sqrt()
}
fn norm(a: Point) -> Point {
    let l = len(a).max(1e-6);
    [a[0] / l, a[1] / l, a[2] / l]
}
fn r3(v: f32) -> f64 {
    (f64::from(v) * 1000.0).round() / 1000.0
}
fn r3_f64(v: f64) -> f64 {
    (v * 1000.0).round() / 1000.0
}
fn r6_f64(v: f64) -> f64 {
    if v.abs() < 1e-4 && v.abs() > 0.0 {
        (v * 1e9).round() / 1e9
    } else {
        (v * 1e6).round() / 1e6
    }
}
fn v3j(v: Point) -> Value {
    json!([r3(v[0]), r3(v[1]), r3(v[2])])
}
fn bbox_json(lo: Point, hi: Point) -> Value {
    json!({ "lo": v3j(lo), "hi": v3j(hi) })
}
fn bbox_center(lo: Point, hi: Point) -> Point {
    [
        0.5 * (lo[0] + hi[0]),
        0.5 * (lo[1] + hi[1]),
        0.5 * (lo[2] + hi[2]),
    ]
}
fn transform_rigid(r: &Rigid, p: Point) -> Point {
    let q = rot(r, p);
    [q[0] + r.t[0], q[1] + r.t[1], q[2] + r.t[2]]
}
fn transform_m4(m: &[f32; 16], p: Point) -> Point {
    [
        m[0] * p[0] + m[4] * p[1] + m[8] * p[2] + m[12],
        m[1] * p[0] + m[5] * p[1] + m[9] * p[2] + m[13],
        m[2] * p[0] + m[6] * p[1] + m[10] * p[2] + m[14],
    ]
}
fn det3_m4(m: &[f32; 16]) -> f32 {
    let c0 = [m[0], m[1], m[2]];
    let c1 = [m[4], m[5], m[6]];
    let c2 = [m[8], m[9], m[10]];
    dot(c0, cross(c1, c2))
}
fn v3_val(p: Point) -> Val<f32> {
    Val::V(vec![p[0], p[1], p[2]], 0.0)
}

fn is_glb_path(path: &Path) -> bool {
    path.extension()
        .and_then(|e| e.to_str())
        .is_some_and(|e| e.eq_ignore_ascii_case("glb") || e.eq_ignore_ascii_case("gltf"))
}

fn aabb_clearance(a_lo: Point, a_hi: Point, b_lo: Point, b_hi: Point) -> f32 {
    let (mut gap_sq, mut min_pen) = (0.0f32, f32::INFINITY);
    for i in 0..3 {
        let sep = (b_lo[i] - a_hi[i]).max(a_lo[i] - b_hi[i]);
        if sep > 0.0 {
            gap_sq += sep * sep;
        } else {
            min_pen = min_pen.min(-sep);
        }
    }
    if gap_sq > 0.0 {
        gap_sq.sqrt()
    } else {
        -min_pen
    }
}

fn point_aabb_sd(p: Point, lo: Point, hi: Point) -> f32 {
    let (mut out_sq, mut inside) = (0.0f32, f32::NEG_INFINITY);
    for i in 0..3 {
        let d = (lo[i] - p[i]).max(p[i] - hi[i]);
        if d > 0.0 {
            out_sq += d * d;
        }
        inside = inside.max(d);
    }
    if out_sq > 0.0 {
        out_sq.sqrt()
    } else {
        inside
    }
}

fn project_aabb(cam: Orbit, t: f32, aspect: f32, lo: Point, hi: Point) -> (f32, Vec<&'static str>) {
    let eye = cam.eye(t);
    let f = norm(sub(cam.at, eye));
    let s = norm(cross(f, [0.0, 1.0, 0.0]));
    let u = cross(s, f);
    let tan_y = (0.5 * cam.fov).tan().max(1e-4);
    let tan_x = tan_y * aspect;
    let (mut u_min, mut u_max, mut v_min, mut v_max, mut behind) = (
        f32::INFINITY,
        f32::NEG_INFINITY,
        f32::INFINITY,
        f32::NEG_INFINITY,
        false,
    );
    for ix in 0..2 {
        for iy in 0..2 {
            for iz in 0..2 {
                let p = [
                    if ix == 0 { lo[0] } else { hi[0] },
                    if iy == 0 { lo[1] } else { hi[1] },
                    if iz == 0 { lo[2] } else { hi[2] },
                ];
                let d = sub(p, eye);
                let z = dot(d, f);
                if z <= NEAR_M {
                    behind = true;
                    continue;
                }
                u_min = u_min.min(0.5 + 0.5 * (dot(d, s) / (z * tan_x)));
                u_max = u_max.max(0.5 + 0.5 * (dot(d, s) / (z * tan_x)));
                v_min = v_min.min(0.5 - 0.5 * (dot(d, u) / (z * tan_y)));
                v_max = v_max.max(0.5 - 0.5 * (dot(d, u) / (z * tan_y)));
            }
        }
    }
    let mut clip = Vec::new();
    if behind {
        clip.push("behind_camera");
    }
    if u_min < 0.0 {
        clip.push("left");
    }
    if u_max > 1.0 {
        clip.push("right");
    }
    if v_min < 0.0 {
        clip.push("top");
    }
    if v_max > 1.0 {
        clip.push("bottom");
    }
    let v_fill = if v_max.is_finite() {
        (v_max.min(1.0) - v_min.max(0.0)).max(0.0)
    } else {
        0.0
    };
    (v_fill, clip)
}

fn draw_label(d: Draw) -> String {
    match d {
        Draw::Analytic => "Analytic".into(),
        Draw::Traced => "Traced".into(),
        Draw::Surface { nu, nv } => format!("Surface({nu}x{nv})"),
        Draw::Mesh { vertices } => format!("Mesh({vertices}v)"),
    }
}

// ---- Mesh Topology & Manifoldness Analysis ----

#[derive(Clone, Debug)]
pub struct MeshTopology {
    pub vertices: usize,
    pub edges: usize,
    pub triangles: usize,
    pub watertight: bool,
    pub orientable: bool,
    pub boundary_edges: usize,
    pub non_manifold_edges: usize,
    pub components: usize,
    pub euler_chi: i64,
    pub genus: Option<i64>,
    pub volume_m3: f64,
    pub lo: Point,
    pub hi: Point,
}

struct UnionFind {
    parent: Vec<usize>,
}

impl UnionFind {
    fn new(n: usize) -> Self {
        Self {
            parent: (0..n).collect(),
        }
    }
    fn find(&mut self, mut x: usize) -> usize {
        while self.parent[x] != x {
            self.parent[x] = self.parent[self.parent[x]];
            x = self.parent[x];
        }
        x
    }
    fn union(&mut self, a: usize, b: usize) {
        let (ra, rb) = (self.find(a), self.find(b));
        if ra != rb {
            self.parent[rb] = ra;
        }
    }
}

/// Analyze manifoldness, Euler characteristic, genus, signed volume, and AABB of a triangle soup.
/// Spatially welds coincident vertices at 0.01 mm (`1e-5 m`) so flat-shaded glTF splits do not
/// trigger false boundary edges.
pub fn analyze_mesh_triangles(triangles: &[Triangle]) -> MeshTopology {
    const WELD_SCALE: f64 = 1e5; // 0.01 mm
    let mut weld_map: HashMap<(i64, i64, i64), u32> = HashMap::new();
    let mut welded_pts: Vec<[f64; 3]> = Vec::new();
    let mut faces: Vec<[u32; 3]> = Vec::with_capacity(triangles.len());
    let (mut lo, mut hi) = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3]);

    let mut intern = |p: Point| -> u32 {
        let key = (
            (f64::from(p[0]) * WELD_SCALE).round() as i64,
            (f64::from(p[1]) * WELD_SCALE).round() as i64,
            (f64::from(p[2]) * WELD_SCALE).round() as i64,
        );
        *weld_map.entry(key).or_insert_with(|| {
            let id = welded_pts.len() as u32;
            welded_pts.push([f64::from(p[0]), f64::from(p[1]), f64::from(p[2])]);
            id
        })
    };

    for tri in triangles {
        let a = intern(tri[0]);
        let b = intern(tri[1]);
        let c = intern(tri[2]);
        if a == b || b == c || c == a {
            continue;
        }
        for p in tri {
            for axis in 0..3 {
                lo[axis] = lo[axis].min(p[axis]);
                hi[axis] = hi[axis].max(p[axis]);
            }
        }
        faces.push([a, b, c]);
    }

    if faces.is_empty() {
        return MeshTopology {
            vertices: 0,
            edges: 0,
            triangles: 0,
            watertight: false,
            orientable: true,
            boundary_edges: 0,
            non_manifold_edges: 0,
            components: 0,
            euler_chi: 0,
            genus: None,
            volume_m3: 0.0,
            lo: [0.0; 3],
            hi: [0.0; 3],
        };
    }

    let mut undirected: HashMap<(u32, u32), u32> = HashMap::new();
    let mut directed: HashMap<(u32, u32), u32> = HashMap::new();
    let mut used_verts = vec![false; welded_pts.len()];
    let mut uf = UnionFind::new(welded_pts.len());
    let mut vol6 = 0.0f64;

    for &[a, b, c] in &faces {
        used_verts[a as usize] = true;
        used_verts[b as usize] = true;
        used_verts[c as usize] = true;
        uf.union(a as usize, b as usize);
        uf.union(b as usize, c as usize);

        for (u, v) in [(a, b), (b, c), (c, a)] {
            let key = if u < v { (u, v) } else { (v, u) };
            *undirected.entry(key).or_insert(0) += 1;
            *directed.entry((u, v)).or_insert(0) += 1;
        }

        let pa = welded_pts[a as usize];
        let pb = welded_pts[b as usize];
        let pc = welded_pts[c as usize];
        vol6 += pa[0] * (pb[1] * pc[2] - pb[2] * pc[1])
            + pa[1] * (pb[2] * pc[0] - pb[0] * pc[2])
            + pa[2] * (pb[0] * pc[1] - pb[1] * pc[0]);
    }

    let mut boundary_edges = 0usize;
    let mut non_manifold_edges = 0usize;
    for &count in undirected.values() {
        if count == 1 {
            boundary_edges += 1;
        } else if count > 2 {
            non_manifold_edges += 1;
        }
    }
    let orientable = directed.values().all(|&count| count <= 1);
    let vertices = used_verts.iter().filter(|&&u| u).count();
    let edges = undirected.len();
    let tri_count = faces.len();
    let mut roots = std::collections::HashSet::new();
    for (idx, &used) in used_verts.iter().enumerate() {
        if used {
            roots.insert(uf.find(idx));
        }
    }
    let components = roots.len();
    let euler_chi = vertices as i64 - edges as i64 + tri_count as i64;
    let watertight =
        tri_count >= 4 && boundary_edges == 0 && non_manifold_edges == 0 && orientable;
    let two_g = 2 * components as i64 - euler_chi;
    let genus = if watertight && two_g >= 0 && two_g % 2 == 0 {
        Some(two_g / 2)
    } else {
        None
    };

    MeshTopology {
        vertices,
        edges,
        triangles: tri_count,
        watertight,
        orientable,
        boundary_edges,
        non_manifold_edges,
        components,
        euler_chi,
        genus,
        volume_m3: (vol6 / 6.0).abs(),
        lo,
        hi,
    }
}

// ---- Exact Triangle Distance & Closed-Mesh Point Containment ----

/// Ericson's exact Voronoi-region distance from point `p` to triangle `[a, b, c]`.
fn point_triangle_dist(p: Point, [a, b, c]: Triangle) -> f32 {
    let ab = sub(b, a);
    let ac = sub(c, a);
    let ap = sub(p, a);
    let d1 = dot(ab, ap);
    let d2 = dot(ac, ap);
    if d1 <= 0.0 && d2 <= 0.0 {
        return len(ap);
    }

    let bp = sub(p, b);
    let d3 = dot(ab, bp);
    let d4 = dot(ac, bp);
    if d3 >= 0.0 && d4 <= d3 {
        return len(bp);
    }

    let vc = d1 * d4 - d3 * d2;
    if vc <= 0.0 && d1 >= 0.0 && d3 <= 0.0 {
        let v = d1 / (d1 - d3).max(1e-12);
        return len(sub(p, add(a, scale(ab, v))));
    }

    let cp = sub(p, c);
    let d5 = dot(ab, cp);
    let d6 = dot(ac, cp);
    if d6 >= 0.0 && d5 <= d6 {
        return len(cp);
    }

    let vb = d5 * d2 - d1 * d6;
    if vb <= 0.0 && d2 >= 0.0 && d6 <= 0.0 {
        let w = d2 / (d2 - d6).max(1e-12);
        return len(sub(p, add(a, scale(ac, w))));
    }

    let va = d3 * d6 - d5 * d4;
    if va <= 0.0 && (d4 - d3) >= 0.0 && (d5 - d6) >= 0.0 {
        let denom = ((d4 - d3) + (d5 - d6)).max(1e-12);
        let w = (d4 - d3) / denom;
        return len(sub(p, add(b, scale(sub(c, b), w))));
    }

    let denom = 1.0 / (va + vb + vc).max(1e-12);
    let v = vb * denom;
    let w = vc * denom;
    let closest = add(a, add(scale(ab, v), scale(ac, w)));
    len(sub(p, closest))
}

fn ray_triangle_hit(origin: Point, dir: Point, [a, b, c]: Triangle) -> bool {
    let e1 = sub(b, a);
    let e2 = sub(c, a);
    let pvec = cross(dir, e2);
    let det = dot(e1, pvec);
    if det.abs() < 1e-9 {
        return false;
    }
    let inv_det = 1.0 / det;
    let tvec = sub(origin, a);
    let u = dot(tvec, pvec) * inv_det;
    if !(0.0..=1.0).contains(&u) {
        return false;
    }
    let qvec = cross(tvec, e1);
    let v = dot(dir, qvec) * inv_det;
    if v < 0.0 || u + v > 1.0 {
        return false;
    }
    let t = dot(e2, qvec) * inv_det;
    t > 1e-6
}

/// Majority-voted odd-even ray parity test across 3 irrational directions for robust point-in-mesh.
fn point_in_closed_mesh(tris: &[Triangle], lo: Point, hi: Point, p: Point) -> bool {
    if point_aabb_sd(p, lo, hi) > 0.0 {
        return false;
    }
    const DIRS: [Point; 3] = [
        [0.97312, 0.17134, 0.15381],
        [-0.21417, 0.94613, 0.24285],
        [0.18943, -0.25811, 0.94735],
    ];
    let mut inside_votes = 0u32;
    for dir in DIRS {
        let d = norm(dir);
        let hits = tris
            .iter()
            .filter(|&&tri| ray_triangle_hit(p, d, tri))
            .count();
        if hits & 1 == 1 {
            inside_votes += 1;
        }
    }
    inside_votes >= 2
}

fn point_mesh_unsigned_dist(tris: &[Triangle], p: Point) -> f32 {
    tris.iter()
        .fold(f32::INFINITY, |acc, &tri| acc.min(point_triangle_dist(p, tri)))
}

fn point_mesh_signed_dist(tris: &[Triangle], lo: Point, hi: Point, watertight: bool, p: Point) -> f32 {
    let dist = point_mesh_unsigned_dist(tris, p);
    if watertight && point_in_closed_mesh(tris, lo, hi, p) {
        -dist
    } else {
        dist
    }
}

// ---- Mesh Part Records & GLB / Manifest Loading ----

#[derive(Clone, Debug)]
struct MeshPart {
    name: String,
    mesh_name: String,
    node_names: Vec<String>,
    group_names: Vec<String>,
    triangles: Vec<Triangle>,
    topo: MeshTopology,
    is_solid: bool,
    axis: Option<AxisSpec>,
}

#[derive(Clone, Copy, Debug)]
struct AxisSpec {
    origin: Point,
    dir: Point,
    explicit: bool,
}

#[derive(Clone, Debug)]
struct ManifestPart {
    name: String,
    kind: String,
    bbox: Option<(Point, Point)>,
    origin: Option<Point>,
    axis: Option<AxisSpec>,
    watertight: Option<bool>,
    boundary_edges: Option<usize>,
    non_manifold_edges: Option<usize>,
    euler_chi: Option<i64>,
    genus: Option<i64>,
    volume_m3: Option<f64>,
    opaque: bool,
    mesh_path: Option<PathBuf>,
    triangles: Option<Vec<Triangle>>,
}

fn parse_point3(v: &Value) -> Option<Point> {
    let arr = v.as_array()?;
    if arr.len() < 3 {
        return None;
    }
    Some([
        arr[0].as_f64()? as f32,
        arr[1].as_f64()? as f32,
        arr[2].as_f64()? as f32,
    ])
}

fn parse_bbox_value(v: &Value) -> Option<(Point, Point)> {
    if let Some(obj) = v.as_object() {
        let lo = obj
            .get("lo")
            .or_else(|| obj.get("min"))
            .and_then(parse_point3)?;
        let hi = obj
            .get("hi")
            .or_else(|| obj.get("max"))
            .and_then(parse_point3)?;
        return Some((lo, hi));
    }
    let arr = v.as_array()?;
    if arr.len() == 2 {
        return Some((parse_point3(&arr[0])?, parse_point3(&arr[1])?));
    }
    if arr.len() == 6 {
        let nums: Option<Vec<f32>> = arr.iter().map(|x| x.as_f64().map(|n| n as f32)).collect();
        let nums = nums?;
        return Some(([nums[0], nums[1], nums[2]], [nums[3], nums[4], nums[5]]));
    }
    None
}

fn parse_axis_value(v: &Value, default_origin: Point) -> Option<AxisSpec> {
    if let Some(s) = v.as_str() {
        let dir = match s.to_ascii_lowercase().as_str() {
            "x" | "+x" | "-x" => [1.0, 0.0, 0.0],
            "y" | "+y" | "-y" => [0.0, 1.0, 0.0],
            "z" | "+z" | "-z" => [0.0, 0.0, 1.0],
            _ => return None,
        };
        return Some(AxisSpec {
            origin: default_origin,
            dir,
            explicit: true,
        });
    }
    if let Some(dir) = parse_point3(v) {
        if len(dir) > 1e-6 {
            return Some(AxisSpec {
                origin: default_origin,
                dir: norm(dir),
                explicit: true,
            });
        }
        return None;
    }
    let obj = v.as_object()?;
    let dir = obj
        .get("dir")
        .or_else(|| obj.get("direction"))
        .and_then(parse_point3)?;
    if len(dir) <= 1e-6 {
        return None;
    }
    let origin = obj
        .get("origin")
        .or_else(|| obj.get("point"))
        .and_then(parse_point3)
        .unwrap_or(default_origin);
    Some(AxisSpec {
        origin,
        dir: norm(dir),
        explicit: true,
    })
}

fn parse_inline_triangles(v: &Value) -> Option<Vec<Triangle>> {
    let arr = v.as_array()?;
    let mut tris = Vec::with_capacity(arr.len());
    for item in arr {
        let tri = item.as_array()?;
        if tri.len() != 3 {
            return None;
        }
        tris.push([
            parse_point3(&tri[0])?,
            parse_point3(&tri[1])?,
            parse_point3(&tri[2])?,
        ]);
    }
    Some(tris)
}

fn parse_manifest_part(
    obj: &serde_json::Map<String, Value>,
    default_kind: &str,
    base_dir: &Path,
) -> Result<ManifestPart, String> {
    let name = obj
        .get("name")
        .and_then(Value::as_str)
        .ok_or("manifest part missing string `name`")?
        .to_owned();
    let kind = obj
        .get("kind")
        .and_then(Value::as_str)
        .unwrap_or(default_kind)
        .to_ascii_lowercase();
    let bbox = obj
        .get("bbox")
        .or_else(|| obj.get("bounds"))
        .and_then(parse_bbox_value);
    let origin = obj
        .get("origin")
        .or_else(|| obj.get("position"))
        .or_else(|| obj.get("pos"))
        .or_else(|| obj.get("center"))
        .and_then(parse_point3)
        .or_else(|| bbox.map(|(lo, hi)| bbox_center(lo, hi)));
    let axis_origin = origin.unwrap_or([0.0; 3]);
    let axis = obj
        .get("axis")
        .and_then(|v| parse_axis_value(v, axis_origin));
    let is_origin_kind = matches!(
        kind.as_str(),
        "emitter" | "window" | "anchor" | "light" | "camera"
    );
    let opaque = obj
        .get("opaque")
        .and_then(Value::as_bool)
        .unwrap_or(!is_origin_kind);
    let mesh_path = obj
        .get("glb")
        .or_else(|| obj.get("mesh"))
        .and_then(Value::as_str)
        .map(|rel| {
            let p = PathBuf::from(rel);
            if p.is_absolute() { p } else { base_dir.join(p) }
        });
    let triangles = obj.get("triangles").and_then(parse_inline_triangles);

    Ok(ManifestPart {
        name,
        kind,
        bbox,
        origin,
        axis,
        watertight: obj.get("watertight").and_then(Value::as_bool),
        boundary_edges: obj
            .get("boundary_edges")
            .and_then(Value::as_u64)
            .map(|n| n as usize),
        non_manifold_edges: obj
            .get("non_manifold_edges")
            .and_then(Value::as_u64)
            .map(|n| n as usize),
        euler_chi: obj
            .get("euler_chi")
            .or_else(|| obj.get("euler"))
            .and_then(Value::as_i64),
        genus: obj.get("genus").and_then(Value::as_i64),
        volume_m3: obj.get("volume_m3").and_then(Value::as_f64),
        opaque,
        mesh_path,
        triangles,
    })
}

fn load_parts_manifest(path: &Path) -> Result<(Vec<ManifestPart>, Option<PathBuf>), String> {
    let raw = fs::read_to_string(path).map_err(|e| format!("{}: {e}", path.display()))?;
    let val: Value =
        serde_json::from_str(&raw).map_err(|e| format!("{}: invalid JSON: {e}", path.display()))?;
    let base_dir = path.parent().unwrap_or(Path::new("."));
    let mut parts = Vec::new();
    let mut root_glb = None;

    if let Some(arr) = val.as_array() {
        for item in arr {
            let obj = item
                .as_object()
                .ok_or_else(|| format!("{}: manifest array items must be objects", path.display()))?;
            parts.push(parse_manifest_part(obj, "solid", base_dir)?);
        }
    } else if let Some(obj) = val.as_object() {
        if let Some(glb_rel) = obj.get("glb").or_else(|| obj.get("mesh")).and_then(Value::as_str) {
            let p = PathBuf::from(glb_rel);
            root_glb = Some(if p.is_absolute() { p } else { base_dir.join(p) });
        }
        if let Some(arr) = obj.get("parts").and_then(Value::as_array) {
            for item in arr {
                let po = item.as_object().ok_or("manifest `parts` items must be objects")?;
                parts.push(parse_manifest_part(po, "solid", base_dir)?);
            }
        }
        for (key, default_kind) in [("emitters", "emitter"), ("windows", "window"), ("anchors", "anchor")] {
            if let Some(arr) = obj.get(key).and_then(Value::as_array) {
                for item in arr {
                    let po = item
                        .as_object()
                        .ok_or_else(|| format!("manifest `{key}` items must be objects"))?;
                    parts.push(parse_manifest_part(po, default_kind, base_dir)?);
                }
            }
        }
    } else {
        return Err(format!(
            "{}: parts manifest must be a JSON array or object",
            path.display()
        ));
    }
    Ok((parts, root_glb))
}

fn meshes_from_pbr_scene(scene: &PbrScene) -> Vec<MeshPart> {
    let mut out = Vec::new();
    for node in &scene.nodes {
        let Some(mesh_idx) = node.mesh else {
            continue;
        };
        let Some(pbr_mesh) = scene.meshes.get(mesh_idx) else {
            continue;
        };
        let flip = det3_m4(&node.transform) < 0.0;
        let mut tris = Vec::new();
        for prim in &pbr_mesh.primitives {
            for idx in prim.indices.as_chunks::<3>().0 {
                let a = transform_m4(&node.transform, prim.vertices[idx[0] as usize].position);
                let b = transform_m4(&node.transform, prim.vertices[idx[1] as usize].position);
                let c = transform_m4(&node.transform, prim.vertices[idx[2] as usize].position);
                if flip {
                    tris.push([a, c, b]);
                } else {
                    tris.push([a, b, c]);
                }
            }
        }
        let topo = analyze_mesh_triangles(&tris);
        let part_name = if !node.name.is_empty() {
            node.name.clone()
        } else {
            pbr_mesh.name.clone()
        };
        let node_names = if !node.name.is_empty() {
            vec![node.name.clone()]
        } else {
            Vec::new()
        };
        out.push(MeshPart {
            name: part_name,
            mesh_name: pbr_mesh.name.clone(),
            node_names,
            group_names: Vec::new(),
            triangles: tris,
            topo,
            is_solid: true,
            axis: None,
        });
    }
    out
}

fn collect_compiled_meshes(entry: &CompiledEntry) -> Vec<MeshPart> {
    let prog = entry.compiled.prog();
    let mut out = Vec::new();
    let mut used_assets = vec![false; entry.compiled.meshes.len()];

    for (table, kname) in &entry.compiled.drawn {
        let Some(kdecl) = prog.kinds.get(kname.as_str()).copied() else {
            continue;
        };
        if kname != "Mesh" || !kdecl.queries.is_empty() {
            continue;
        }
        let Some(rows) = entry.compiled.tables.get(*table) else {
            continue;
        };
        let pose_fi = pose_field(kdecl);
        for (row_idx, row) in rows.iter().enumerate() {
            let Some(RowVal::U(asset)) = row.get(1) else {
                continue;
            };
            let Some(mesh) = entry.compiled.meshes.get(*asset as usize) else {
                continue;
            };
            used_assets[*asset as usize] = true;
            let pose = pose_fi.map_or_else(
                || Rigid::yaw([0.0; 3], 0.0),
                |fi| {
                    if let RowVal::X(xf) = row[fi] {
                        xf
                    } else {
                        Rigid::yaw([0.0; 3], 0.0)
                    }
                },
            );
            let tris: Vec<Triangle> = mesh
                .triangles
                .iter()
                .map(|tri| {
                    [
                        transform_rigid(&pose, tri[0]),
                        transform_rigid(&pose, tri[1]),
                        transform_rigid(&pose, tri[2]),
                    ]
                })
                .collect();
            let topo = analyze_mesh_triangles(&tris);
            let base = mesh.part_name();
            let part_name = if rows.len() > 1 && entry.compiled.meshes.len() == 1 {
                format!("{base}[{row_idx}]")
            } else {
                base.to_owned()
            };
            out.push(MeshPart {
                name: part_name,
                mesh_name: mesh.name.clone(),
                node_names: mesh.node_names.clone(),
                group_names: mesh.group_names.clone(),
                triangles: tris,
                topo,
                is_solid: true,
                axis: None,
            });
        }
    }

    for (idx, mesh) in entry.compiled.meshes.iter().enumerate() {
        if used_assets[idx] {
            continue;
        }
        let topo = analyze_mesh_triangles(&mesh.triangles);
        out.push(MeshPart {
            name: mesh.part_name().to_owned(),
            mesh_name: mesh.name.clone(),
            node_names: mesh.node_names.clone(),
            group_names: mesh.group_names.clone(),
            triangles: mesh.triangles.clone(),
            topo,
            is_solid: true,
            axis: None,
        });
    }
    out
}

// ---- CPU SDF Evaluator for Exact Proximity & Occlusion ----

struct SdfKindRow {
    lo: Point,
    hi: Point,
    me: Val<f32>,
    to_local: Rigid,
}

struct SdfKindData<'a> {
    trace_fn: &'a FnDecl,
    span: loft_ir::Span,
    rows: Vec<SdfKindRow>,
}

struct CpuSdfContext<'p, 'a> {
    ev: Eval<'p, 'a, f32>,
    kinds: HashMap<usize, SdfKindData<'a>>,
}

impl<'p, 'a> CpuSdfContext<'p, 'a> {
    fn new(entry: &'p CompiledEntry, prog: &'p loft_passes::Prog<'a>) -> Self {
        let mut ev = Eval::<f32>::new(
            prog,
            &entry.compiled.types,
            entry.compiled.tables.clone(),
            &[],
        );
        ev.luts = &entry.compiled.luts;
        let mut kinds = HashMap::new();
        for (kid, kind) in entry.program.kinds.iter().enumerate() {
            if !matches!(kind.draw, Draw::Traced | Draw::Analytic) {
                continue;
            }
            let Some((table, kname)) = entry.compiled.drawn.get(kid) else {
                continue;
            };
            let Some(kdecl) = prog.kinds.get(kname.as_str()).copied() else {
                continue;
            };
            let Some(trace_fn) = kdecl.query(QueryKind::Trace) else {
                continue;
            };
            let pose_fi = pose_field(kdecl);
            let mut rows = Vec::new();
            for inst in entry.program.instances.iter().filter(|i| i.kind == kid as u32) {
                let row = inst.row as usize;
                let pose = pose_fi.map_or_else(
                    || Rigid::yaw([0.0; 3], 0.0),
                    |fi| {
                        if let RowVal::X(xf) = entry.compiled.tables[*table][row][fi] {
                            xf
                        } else {
                            Rigid::yaw([0.0; 3], 0.0)
                        }
                    },
                );
                rows.push(SdfKindRow {
                    lo: inst.lo,
                    hi: inst.hi,
                    me: Val::Row(*table, row),
                    to_local: pose.inv(),
                });
            }
            if !rows.is_empty() {
                kinds.insert(
                    kid,
                    SdfKindData {
                        trace_fn,
                        span: kdecl.name.span,
                        rows,
                    },
                );
            }
        }
        Self { ev, kinds }
    }

    fn eval_kind(&mut self, kid: usize, p: Point) -> Option<f32> {
        let data = self.kinds.get(&kid)?;
        let mut d_min = f32::INFINITY;
        for row in &data.rows {
            // Skip rows whose AABB is farther than our current best positive distance.
            let box_d = point_aabb_sd(p, row.lo, row.hi);
            if d_min.is_finite() && d_min > 0.0 && box_d > d_min + 0.05 {
                continue;
            }
            let pl = transform_rigid(&row.to_local, p);
            if let Ok(Val::S(d)) =
                self.ev
                    .call_fn(data.trace_fn, vec![row.me.clone(), v3_val(pl)], data.span)
                && d.is_finite()
            {
                d_min = d_min.min(d);
            }
        }
        d_min.is_finite().then_some(d_min)
    }

    fn project_to_surface(&mut self, kid: usize, mut p: Point) -> Option<Point> {
        let eps = 1e-4f32;
        for _ in 0..4 {
            let d = self.eval_kind(kid, p)?;
            if d.abs() < 2e-4 {
                return Some(p);
            }
            let dx = self.eval_kind(kid, add(p, [eps, 0.0, 0.0]))?
                - self.eval_kind(kid, sub(p, [eps, 0.0, 0.0]))?;
            let dy = self.eval_kind(kid, add(p, [0.0, eps, 0.0]))?
                - self.eval_kind(kid, sub(p, [0.0, eps, 0.0]))?;
            let dz = self.eval_kind(kid, add(p, [0.0, 0.0, eps]))?
                - self.eval_kind(kid, sub(p, [0.0, 0.0, eps]))?;
            let g = [dx, dy, dz];
            let gl = len(g);
            if gl < 1e-6 {
                break;
            }
            p = sub(p, scale(g, d / gl));
        }
        let d_final = self.eval_kind(kid, p)?;
        (d_final.abs() < 1.5e-3).then_some(p)
    }
}

// ---- Unified Spatial Entities & Contact / Coaxial / Occlusion Checks ----

#[derive(Clone, Copy, Debug)]
enum GeomRef {
    SdfKind(usize),
    MeshIdx(usize),
    AabbOnly,
}

#[derive(Clone, Debug)]
struct SpatialSolid {
    name: String,
    lo: Point,
    hi: Point,
    geom: GeomRef,
    axis: Option<AxisSpec>,
}

#[derive(Clone, Debug)]
struct NamedOrigin {
    name: String,
    origin_kind: String,
    pos: Point,
}

fn infer_axis_from_bbox(lo: Point, hi: Point) -> Option<AxisSpec> {
    let ext = sub(hi, lo);
    let max_e = ext[0].max(ext[1]).max(ext[2]);
    if max_e < 1e-4 {
        return None;
    }
    // Check whether two transverse dimensions match closely (cylinder, pipe, ring, flange, shaft).
    let mut best: Option<(usize, f32)> = None;
    for ax in 0..3 {
        let t1 = ext[(ax + 1) % 3];
        let t2 = ext[(ax + 2) % 3];
        let t_max = t1.max(t2);
        let t_min = t1.min(t2);
        if t_max < 1e-4 {
            continue;
        }
        let rel_diff = (t_max - t_min) / t_max;
        let aspect = ext[ax] / t_max;
        // Cylindrical/mating shapes have roughly circular cross-section (t1 ~= t2) and distinct axial length.
        if rel_diff <= 0.25 && (aspect >= 1.15 || aspect <= 0.85) {
            let score = rel_diff;
            if best.is_none_or(|(_, b)| score < b) {
                best = Some((ax, score));
            }
        }
    }
    let (ax, _) = best?;
    let mut dir = [0.0f32; 3];
    dir[ax] = 1.0;
    Some(AxisSpec {
        origin: bbox_center(lo, hi),
        dir,
        explicit: false,
    })
}

fn axis_label(dir: Point) -> &'static str {
    if dir[0].abs() > 0.995 {
        "x"
    } else if dir[1].abs() > 0.995 {
        "y"
    } else if dir[2].abs() > 0.995 {
        "z"
    } else {
        "custom"
    }
}

fn sample_proximity_points(a_lo: Point, a_hi: Point, b_lo: Point, b_hi: Point, pad: f32) -> Vec<Point> {
    let mut reg_lo = [0.0f32; 3];
    let mut reg_hi = [0.0f32; 3];
    for i in 0..3 {
        let lo = a_lo[i].max(b_lo[i]) - pad;
        let hi = a_hi[i].min(b_hi[i]) + pad;
        if lo <= hi {
            reg_lo[i] = lo;
            reg_hi[i] = hi;
        } else {
            let mid = 0.5 * (a_lo[i].max(b_lo[i]) + a_hi[i].min(b_hi[i]));
            reg_lo[i] = mid - pad;
            reg_hi[i] = mid + pad;
        }
    }
    let mut pts = Vec::with_capacity(5 * 5 * 5 + 4);
    for ix in 0..5 {
        let fx = ix as f32 / 4.0;
        for iy in 0..5 {
            let fy = iy as f32 / 4.0;
            for iz in 0..5 {
                let fz = iz as f32 / 4.0;
                pts.push([
                    reg_lo[0] + (reg_hi[0] - reg_lo[0]) * fx,
                    reg_lo[1] + (reg_hi[1] - reg_lo[1]) * fy,
                    reg_lo[2] + (reg_hi[2] - reg_lo[2]) * fz,
                ]);
            }
        }
    }
    // Add clamped centers of A onto B and B onto A for exact face-to-face contact probes.
    let ca = bbox_center(a_lo, a_hi);
    let cb = bbox_center(b_lo, b_hi);
    pts.push([0, 1, 2].map(|i| cb[i].clamp(a_lo[i], a_hi[i])));
    pts.push([0, 1, 2].map(|i| ca[i].clamp(b_lo[i], b_hi[i])));
    pts.push(scale(add(ca, cb), 0.5));
    pts
}

fn eval_solid_sd(
    solid: &SpatialSolid,
    p: Point,
    sdf_ctx: &mut Option<CpuSdfContext<'_, '_>>,
    meshes: &[MeshPart],
) -> Option<(f32, &'static str)> {
    match solid.geom {
        GeomRef::SdfKind(kid) => sdf_ctx
            .as_mut()
            .and_then(|ctx| ctx.eval_kind(kid, p))
            .map(|d| (d, "sdf")),
        GeomRef::MeshIdx(mi) => {
            let m = &meshes[mi];
            let d = point_mesh_signed_dist(&m.triangles, m.topo.lo, m.topo.hi, m.topo.watertight, p);
            Some((d, "mesh"))
        }
        GeomRef::AabbOnly => Some((point_aabb_sd(p, solid.lo, solid.hi), "aabb")),
    }
}

fn sample_mesh_vertices_near(mesh: &MeshPart, other_lo: Point, other_hi: Point, pad: f32) -> Vec<Point> {
    let mut pts = Vec::new();
    let step = (mesh.triangles.len() / 128).max(1);
    for tri in mesh.triangles.iter().step_by(step) {
        let centroid = scale(add(add(tri[0], tri[1]), tri[2]), 1.0 / 3.0);
        for p in [tri[0], tri[1], tri[2], centroid] {
            if point_aabb_sd(p, other_lo, other_hi) <= pad {
                pts.push(p);
                if pts.len() >= 256 {
                    return pts;
                }
            }
        }
    }
    pts
}

/// Exact SDF / mesh-upgraded signed clearance (`> 0` gap, `< 0` penetration) between two solids
/// whose AABBs are already within `almost_touch_m`.
fn pairwise_clearance(
    a: &SpatialSolid,
    b: &SpatialSolid,
    aabb_c: f32,
    almost_touch_m: f32,
    sdf_ctx: &mut Option<CpuSdfContext<'_, '_>>,
    meshes: &[MeshPart],
) -> (f32, &'static str) {
    if matches!((a.geom, b.geom), (GeomRef::AabbOnly, GeomRef::AabbOnly)) {
        return (aabb_c, "aabb");
    }

    let pad = almost_touch_m.max(0.005);
    let mut min_gap = f32::INFINITY;
    let mut max_pen = 0.0f32;
    let mut used_exact = false;
    let method = if matches!(a.geom, GeomRef::SdfKind(_)) || matches!(b.geom, GeomRef::SdfKind(_)) {
        "sdf"
    } else if matches!(a.geom, GeomRef::MeshIdx(_)) || matches!(b.geom, GeomRef::MeshIdx(_)) {
        "mesh"
    } else {
        "aabb"
    };

    // 1. Sample mesh vertices of A against B and B against A when meshes are involved.
    if let GeomRef::MeshIdx(mi) = a.geom {
        let near_pts = sample_mesh_vertices_near(&meshes[mi], b.lo, b.hi, pad + 0.01);
        for p in near_pts {
            if let Some((db, _)) = eval_solid_sd(b, p, sdf_ctx, meshes) {
                used_exact = true;
                if db < 0.0 {
                    max_pen = max_pen.max(-db);
                } else {
                    min_gap = min_gap.min(db);
                }
            }
        }
    }
    if let GeomRef::MeshIdx(mi) = b.geom {
        let near_pts = sample_mesh_vertices_near(&meshes[mi], a.lo, a.hi, pad + 0.01);
        for p in near_pts {
            if let Some((da, _)) = eval_solid_sd(a, p, sdf_ctx, meshes) {
                used_exact = true;
                if da < 0.0 {
                    max_pen = max_pen.max(-da);
                } else {
                    min_gap = min_gap.min(da);
                }
            }
        }
    }

    // 2. Sample overlap/proximity slab and project candidate points onto SDF boundaries.
    let grid = sample_proximity_points(a.lo, a.hi, b.lo, b.hi, pad);
    for p in grid {
        let Some((da, _)) = eval_solid_sd(a, p, sdf_ctx, meshes) else {
            continue;
        };
        let Some((db, _)) = eval_solid_sd(b, p, sdf_ctx, meshes) else {
            continue;
        };
        used_exact = true;
        if da < 0.0 && db < 0.0 {
            max_pen = max_pen.max(2.0 * (-da).min(-db));
        }
        if let GeomRef::SdfKind(ka) = a.geom
            && let Some(ctx) = sdf_ctx.as_mut()
            && let Some(pa) = ctx.project_to_surface(ka, p)
            && let Some((db_on_a, _)) = eval_solid_sd(b, pa, sdf_ctx, meshes)
        {
            if db_on_a < 0.0 {
                max_pen = max_pen.max(-db_on_a);
            } else {
                min_gap = min_gap.min(db_on_a);
            }
        }
        if let GeomRef::SdfKind(kb) = b.geom
            && let Some(ctx) = sdf_ctx.as_mut()
            && let Some(pb) = ctx.project_to_surface(kb, p)
            && let Some((da_on_b, _)) = eval_solid_sd(a, pb, sdf_ctx, meshes)
        {
            if da_on_b < 0.0 {
                max_pen = max_pen.max(-da_on_b);
            } else {
                min_gap = min_gap.min(da_on_b);
            }
        }
    }

    if !used_exact {
        return (aabb_c, "aabb");
    }
    if max_pen > 0.0 {
        (-max_pen, method)
    } else if min_gap.is_finite() {
        (min_gap, method)
    } else {
        (aabb_c, "aabb")
    }
}

fn check_almost_coaxial(a: &SpatialSolid, b: &SpatialSolid) -> Option<Value> {
    let ax_a = a.axis.or_else(|| infer_axis_from_bbox(a.lo, a.hi))?;
    let ax_b = b.axis.or_else(|| infer_axis_from_bbox(b.lo, b.hi))?;
    let align = dot(ax_a.dir, ax_b.dir).abs();
    if align < 0.995 {
        return None;
    }
    let diff = sub(ax_b.origin, ax_a.origin);
    let along = dot(diff, ax_a.dir);
    let perp = sub(diff, scale(ax_a.dir, along));
    let offset_m = len(perp);
    if !(0.0005..=0.010).contains(&offset_m) {
        return None;
    }
    // Skip unrelated distant parts unless both carry explicit manifest axes.
    if !(ax_a.explicit && ax_b.explicit) {
        let span_a = len(sub(a.hi, a.lo));
        let span_b = len(sub(b.hi, b.lo));
        let max_sep = 2.0 * span_a.max(span_b) + 0.5;
        if aabb_clearance(a.lo, a.hi, b.lo, b.hi) > max_sep {
            return None;
        }
    }
    Some(json!({
        "kind": "almost_coaxial",
        "a": a.name,
        "b": b.name,
        "axis": v3j(ax_a.dir),
        "axis_label": axis_label(ax_a.dir),
        "offset_m": r3(offset_m),
        "offset_mm": r3_f64(f64::from(offset_m) * 1000.0),
    }))
}

fn mesh_part_json(m: &MeshPart) -> Value {
    json!({
        "name": m.name,
        "mesh_name": m.mesh_name,
        "node_names": m.node_names,
        "group_names": m.group_names,
        "triangles": m.topo.triangles,
        "edges": m.topo.edges,
        "vertices": m.topo.vertices,
        "watertight": m.topo.watertight,
        "orientable": m.topo.orientable,
        "boundary_edges": m.topo.boundary_edges,
        "non_manifold_edges": m.topo.non_manifold_edges,
        "components": m.topo.components,
        "euler_chi": m.topo.euler_chi,
        "genus": m.topo.genus,
        "volume_m3": r6_f64(m.topo.volume_m3),
        "bbox": bbox_json(m.topo.lo, m.topo.hi),
    })
}

fn analyze_spatial_warnings(
    solids: &[SpatialSolid],
    origins: &[NamedOrigin],
    meshes: &[MeshPart],
    sdf_ctx: &mut Option<CpuSdfContext<'_, '_>>,
    almost_touch_mm: f64,
) -> (Vec<Value>, Vec<Value>) {
    let almost_touch_m = (almost_touch_mm / 1000.0) as f32;
    let mut pairs = Vec::new();
    let mut warnings = Vec::new();

    for m in meshes {
        if m.is_solid && !m.topo.watertight {
            warnings.push(json!({
                "kind": "non_watertight_mesh",
                "mesh": m.name,
                "boundary_edges": m.topo.boundary_edges,
                "non_manifold_edges": m.topo.non_manifold_edges,
                "orientable": m.topo.orientable,
                "euler_chi": m.topo.euler_chi,
            }));
        }
    }

    for i in 0..solids.len() {
        for j in (i + 1)..solids.len() {
            let (a, b) = (&solids[i], &solids[j]);
            let aabb_c = aabb_clearance(a.lo, a.hi, b.lo, b.hi);
            let (c, method) = if aabb_c <= almost_touch_m {
                pairwise_clearance(a, b, aabb_c, almost_touch_m, sdf_ctx, meshes)
            } else {
                (aabb_c, "aabb")
            };
            pairs.push(json!({
                "a": a.name,
                "b": b.name,
                "clearance_m": r3(c),
                "clearance_mm": r3_f64(f64::from(c) * 1000.0),
                "method": method,
            }));
            if c < -0.001 {
                warnings.push(json!({
                    "kind": "interpenetrating",
                    "a": a.name,
                    "b": b.name,
                    "depth_m": r3(-c),
                    "depth_mm": r3_f64(f64::from(-c) * 1000.0),
                    "method": method,
                }));
            } else if c > 0.0005 && c <= almost_touch_m {
                warnings.push(json!({
                    "kind": "almost_touch",
                    "a": a.name,
                    "b": b.name,
                    "gap_m": r3(c),
                    "gap_mm": r3_f64(f64::from(c) * 1000.0),
                    "threshold_mm": r3_f64(almost_touch_mm),
                    "method": method,
                }));
            }
            if let Some(coax) = check_almost_coaxial(a, b) {
                warnings.push(coax);
            }
        }
    }

    for orig in origins {
        for solid in solids {
            if orig.name == solid.name {
                continue;
            }
            if point_aabb_sd(orig.pos, solid.lo, solid.hi) > 0.0 {
                continue;
            }
            let hit = match solid.geom {
                GeomRef::SdfKind(kid) => sdf_ctx
                    .as_mut()
                    .and_then(|ctx| ctx.eval_kind(kid, orig.pos))
                    .filter(|&d| d < -1e-4)
                    .map(|d| (-d, "sdf")),
                GeomRef::MeshIdx(mi) => {
                    let m = &meshes[mi];
                    if m.topo.watertight
                        && point_in_closed_mesh(&m.triangles, m.topo.lo, m.topo.hi, orig.pos)
                    {
                        let d = point_mesh_unsigned_dist(&m.triangles, orig.pos);
                        (d > 1e-4).then_some((d, "mesh"))
                    } else {
                        None
                    }
                }
                GeomRef::AabbOnly => {
                    let d = point_aabb_sd(orig.pos, solid.lo, solid.hi);
                    (d < -0.001).then_some((-d, "aabb"))
                }
            };
            if let Some((depth_m, method)) = hit {
                warnings.push(json!({
                    "kind": "occluded_origin",
                    "origin": orig.name,
                    "origin_kind": orig.origin_kind,
                    "pos": v3j(orig.pos),
                    "occluder": solid.name,
                    "depth_m": r3(depth_m),
                    "depth_mm": r3_f64(f64::from(depth_m) * 1000.0),
                    "method": method,
                }));
            }
        }
    }

    (pairs, warnings)
}

fn integrate_manifest_parts(
    manifest_parts: &[ManifestPart],
    root_glb: Option<&Path>,
    meshes: &mut Vec<MeshPart>,
    solids: &mut Vec<SpatialSolid>,
    origins: &mut Vec<NamedOrigin>,
) -> Result<Vec<Value>, String> {
    if let Some(glb_path) = root_glb {
        let pbr = gltf::load_pbr(glb_path)?;
        meshes.extend(meshes_from_pbr_scene(&pbr));
    }

    let mut manifest_json = Vec::with_capacity(manifest_parts.len());
    for part in manifest_parts {
        let mut matched_mesh_idx = meshes.iter().position(|m| {
            m.name == part.name
                || m.mesh_name == part.name
                || m.node_names.iter().any(|n| n == &part.name)
        });

        if matched_mesh_idx.is_none() {
            if let Some(tris) = &part.triangles {
                let topo = analyze_mesh_triangles(tris);
                let idx = meshes.len();
                meshes.push(MeshPart {
                    name: part.name.clone(),
                    mesh_name: part.name.clone(),
                    node_names: vec![part.name.clone()],
                    group_names: Vec::new(),
                    triangles: tris.clone(),
                    topo,
                    is_solid: part.opaque,
                    axis: part.axis,
                });
                matched_mesh_idx = Some(idx);
            } else if let Some(glb_path) = &part.mesh_path {
                let pbr = gltf::load_pbr(glb_path)?;
                let loaded = meshes_from_pbr_scene(&pbr);
                let first_idx = meshes.len();
                let mut found = None;
                for (offset, mut mp) in loaded.into_iter().enumerate() {
                    if mp.name == part.name || mp.mesh_name == part.name {
                        mp.is_solid = part.opaque;
                        mp.axis = mp.axis.or(part.axis);
                        found = Some(first_idx + offset);
                    }
                    meshes.push(mp);
                }
                matched_mesh_idx = found.or((meshes.len() > first_idx).then_some(first_idx));
            }
        }

        if let Some(mi) = matched_mesh_idx {
            meshes[mi].is_solid = part.opaque;
            if part.axis.is_some() {
                meshes[mi].axis = part.axis;
            }
        }

        let is_origin = matches!(
            part.kind.as_str(),
            "emitter" | "window" | "anchor" | "light" | "camera"
        );
        let eff_bbox = matched_mesh_idx
            .map(|mi| (meshes[mi].topo.lo, meshes[mi].topo.hi))
            .or(part.bbox);
        let eff_origin = part
            .origin
            .or_else(|| eff_bbox.map(|(lo, hi)| bbox_center(lo, hi)));

        if is_origin {
            if let Some(pos) = eff_origin {
                origins.push(NamedOrigin {
                    name: part.name.clone(),
                    origin_kind: part.kind.clone(),
                    pos,
                });
            }
        } else if part.opaque
            && let Some((lo, hi)) = eff_bbox
        {
            let geom = matched_mesh_idx.map_or(GeomRef::AabbOnly, GeomRef::MeshIdx);
            if let Some(existing) = solids.iter_mut().find(|s| s.name == part.name) {
                if part.axis.is_some() {
                    existing.axis = part.axis;
                }
            } else {
                solids.push(SpatialSolid {
                    name: part.name.clone(),
                    lo,
                    hi,
                    geom,
                    axis: part.axis,
                });
            }
        }

        let mut rec = json!({
            "name": part.name,
            "kind": part.kind,
            "opaque": part.opaque,
        });
        if let Some((lo, hi)) = eff_bbox {
            rec["bbox"] = bbox_json(lo, hi);
        }
        if let Some(pos) = eff_origin {
            rec["origin"] = v3j(pos);
        }
        if let Some(ax) = part.axis {
            rec["axis"] = v3j(ax.dir);
        }
        if let Some(mi) = matched_mesh_idx {
            let t = &meshes[mi].topo;
            rec["watertight"] = json!(t.watertight);
            rec["boundary_edges"] = json!(t.boundary_edges);
            rec["non_manifold_edges"] = json!(t.non_manifold_edges);
            rec["euler_chi"] = json!(t.euler_chi);
            rec["genus"] = json!(t.genus);
            rec["volume_m3"] = json!(r6_f64(t.volume_m3));
        } else {
            if let Some(w) = part.watertight {
                rec["watertight"] = json!(w);
            }
            if let Some(b) = part.boundary_edges {
                rec["boundary_edges"] = json!(b);
            }
            if let Some(nm) = part.non_manifold_edges {
                rec["non_manifold_edges"] = json!(nm);
            }
            if let Some(chi) = part.euler_chi {
                rec["euler_chi"] = json!(chi);
            }
            if let Some(g) = part.genus {
                rec["genus"] = json!(g);
            }
            if let Some(v) = part.volume_m3 {
                rec["volume_m3"] = json!(r6_f64(v));
            }
        }
        manifest_json.push(rec);
    }

    Ok(manifest_json)
}

pub fn run(session: &mut Session, scene: &Path, step: &StepSpec) -> Result<StepOutcome, String> {
    let t = step.args.get("t").and_then(Value::as_f64).unwrap_or(0.0) as f32;
    let overrides = step
        .args
        .get("set")
        .map(parse_overrides)
        .unwrap_or_default();
    let max_shadow_mm = step.args.get("max_shadow_mm").and_then(Value::as_f64);
    let max_l_cap = step.args.get("max_l").and_then(Value::as_f64);
    let max_derive_s = step.args.get("max_derive_s").and_then(Value::as_f64);
    let almost_touch_mm = step
        .args
        .get("almost_touch_mm")
        .and_then(Value::as_f64)
        .unwrap_or(DEFAULT_ALMOST_TOUCH_MM);
    if !almost_touch_mm.is_finite() || almost_touch_mm < 0.5 {
        return Err("--almost-touch-mm must be a finite number >= 0.5".into());
    }
    let strict = step
        .args
        .get("strict")
        .and_then(Value::as_bool)
        .unwrap_or(false);
    let parts_path = step
        .args
        .get("parts")
        .and_then(Value::as_str)
        .map(PathBuf::from);
    let (manifest_parts, root_glb) = match &parts_path {
        Some(p) => load_parts_manifest(p)?,
        None => (Vec::new(), None),
    };

    // Fast path: direct `.glb` / `.gltf` inspection without compiling a `.loft` scene.
    if is_glb_path(scene) {
        let pbr = gltf::load_pbr(scene)?;
        let mut meshes = meshes_from_pbr_scene(&pbr);
        let mut solids = Vec::new();
        let mut origins = Vec::new();
        for (mi, m) in meshes.iter().enumerate() {
            if m.is_solid && m.topo.triangles > 0 {
                solids.push(SpatialSolid {
                    name: m.name.clone(),
                    lo: m.topo.lo,
                    hi: m.topo.hi,
                    geom: GeomRef::MeshIdx(mi),
                    axis: m.axis,
                });
            }
        }
        let manifest_json = integrate_manifest_parts(
            &manifest_parts,
            root_glb.as_deref(),
            &mut meshes,
            &mut solids,
            &mut origins,
        )?;
        let mut no_sdf = None;
        let (pairs, warnings) =
            analyze_spatial_warnings(&solids, &origins, &meshes, &mut no_sdf, almost_touch_mm);
        let watertight_meshes = meshes.iter().filter(|m| m.topo.watertight).count();
        let mesh_json: Vec<Value> = meshes.iter().map(mesh_part_json).collect();
        let ok = warnings.is_empty();
        let status = if strict && !ok { "fail" } else { "ok" }.to_owned();
        let mut metrics = json!({
            "scene": scene.display().to_string(),
            "almost_touch_mm": r3_f64(almost_touch_mm),
            "meshes": mesh_json,
            "pairwise": pairs,
            "warnings": warnings,
            "summary": {
                "ok": ok,
                "warning_count": warnings.len(),
                "watertight_meshes": watertight_meshes,
                "total_meshes": meshes.len(),
            },
        });
        if !manifest_json.is_empty() {
            metrics["parts"] = Value::Array(manifest_json);
        }
        return Ok(StepOutcome {
            id: step.id.clone(),
            tool: step.tool.clone(),
            status,
            elapsed_ms: 0.0,
            artifacts: vec![],
            metrics,
            message: (strict && !ok).then(|| format!("{} spatial/topology warning(s)", warnings.len())),
        });
    }

    let entry = session.compile(scene, &overrides, Aov::Beauty)?;
    let p = &entry.program;
    let total_derive_s: f64 =
        (entry.report.kinds.iter().map(|k| k.derive_s).sum::<f64>() * 1000.0).round() / 1000.0;

    let mut boxes = Vec::new();
    let (mut slo, mut shi) = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3]);
    let mut global_l_max = 0.0f32;
    for (id, k) in p.kinds.iter().enumerate() {
        let (mut lo, mut hi, mut n) = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3], 0usize);
        for inst in p.instances.iter().filter(|i| i.kind == id as u32) {
            n += 1;
            for a in 0..3 {
                lo[a] = lo[a].min(inst.lo[a]);
                hi[a] = hi[a].max(inst.hi[a]);
                slo[a] = slo[a].min(inst.lo[a]);
                shi[a] = shi[a].max(inst.hi[a]);
            }
        }
        if n > 0 {
            let l_max = k.lipschitz.iter().copied().fold(0.0f32, f32::max);
            global_l_max = global_l_max.max(l_max);
            boxes.push((id, k.name.clone(), lo, hi, n, k.draw, l_max));
        }
    }
    let radius = if slo[0].is_finite() {
        let d = sub(shi, slo);
        0.5 * len(d) + 0.05
    } else {
        0.0
    };
    let shadow_radius = p
        .passes
        .iter()
        .find_map(|pass| {
            let Pass::Shadow(ids) = pass else {
                return None;
            };
            let (mut lo, mut hi) = ([f32::INFINITY; 3], [f32::NEG_INFINITY; 3]);
            for inst in p.instances.iter().filter(|i| ids.contains(&i.kind)) {
                for a in 0..3 {
                    lo[a] = lo[a].min(inst.lo[a]);
                    hi[a] = hi[a].max(inst.hi[a]);
                }
            }
            lo[0].is_finite().then(|| {
                let d = sub(hi, lo);
                0.5 * len(d) + 0.05
            })
        })
        .unwrap_or(radius);
    let shadow_mm = if p.shadow_size > 0 {
        2.0 * shadow_radius * 1000.0 / p.shadow_size as f32
    } else {
        0.0
    };

    let mut gpu_tables = Vec::new();
    let mut gpu_table_kib = 0.0f64;
    for (name, tid) in &p.compute.tables {
        if let Some(tbl) = p.compute.bundle.tables.iter().find(|t| t.id == *tid) {
            let kib =
                (f64::from(tbl.capacity) * f64::from(tbl.stride_bytes) / 1024.0 * 10.0).round()
                    / 10.0;
            gpu_table_kib += kib;
            gpu_tables.push(json!({
                "name": name,
                "capacity": tbl.capacity,
                "stride_bytes": tbl.stride_bytes,
                "kib": kib,
            }));
        }
    }
    let authored_passes: Vec<Value> = p
        .passes
        .iter()
        .filter_map(|pass| {
            let Pass::Authored(a) = pass else {
                return None;
            };
            let info = match &a.run {
                AuthoredRun::Compute { entry, .. } => {
                    json!({ "label": a.label, "kind": "compute", "entry": entry })
                }
                AuthoredRun::FullScreen {
                    vertex,
                    fragment,
                    targets,
                } => json!({
                    "label": a.label,
                    "kind": "draw",
                    "vertex": vertex,
                    "fragment": fragment,
                    "vertices": targets.as_ref().and_then(|t| t.vertices).unwrap_or(3),
                    "colors": targets.as_ref().map(|t| &t.colors),
                    "depth": targets.as_ref().and_then(|t| t.depth.as_deref()),
                }),
            };
            Some(info)
        })
        .collect();

    let mut kinds = Vec::new();
    let eye = p.camera.eye(t);
    let mut min_eye_dist = f32::INFINITY;
    for (_, name, lo, hi, rows, draw, l_max) in &boxes {
        let (fill, clip) = project_aabb(p.camera, t, 16.0 / 9.0, *lo, *hi);
        min_eye_dist = min_eye_dist.min(point_aabb_sd(eye, *lo, *hi).max(0.0));
        let rep = entry.report.kinds.iter().find(|k| k.name == *name);
        let derive_s = rep.map_or(0.0, |r| (r.derive_s * 1000.0).round() / 1000.0);
        let bound_evals = rep.map_or(0, |r| r.evals);
        kinds.push(json!({
            "name": name,
            "draw": draw_label(*draw),
            "rows": rows,
            "l_max": r3(*l_max),
            "derive_s": derive_s,
            "bound_evals": bound_evals,
            "bbox": bbox_json(*lo, *hi),
            "lo": v3j(*lo),
            "hi": v3j(*hi),
            "screen_v_fill": r3(fill),
            "clipped_edges": clip,
        }));
    }

    // Collect GLB/imported mesh parts + CPU SDF evaluator + manifest parts.
    let prog = entry.compiled.prog();
    let mut sdf_ctx = Some(CpuSdfContext::new(&entry, &prog));
    let mut meshes = collect_compiled_meshes(&entry);
    let mut solids = Vec::new();
    for (kid, name, lo, hi, _, draw, _) in &boxes {
        if matches!(draw, Draw::Mesh { .. }) && !meshes.is_empty() {
            // Imported GLB node groups replace the opaque `Mesh` wrapper with per-node topology & geometry.
            continue;
        }
        let geom = if sdf_ctx.as_ref().is_some_and(|c| c.kinds.contains_key(kid)) {
            GeomRef::SdfKind(*kid)
        } else {
            GeomRef::AabbOnly
        };
        solids.push(SpatialSolid {
            name: name.clone(),
            lo: *lo,
            hi: *hi,
            geom,
            axis: None,
        });
    }
    for (mi, m) in meshes.iter().enumerate() {
        if m.is_solid && m.topo.triangles > 0 {
            solids.push(SpatialSolid {
                name: m.name.clone(),
                lo: m.topo.lo,
                hi: m.topo.hi,
                geom: GeomRef::MeshIdx(mi),
                axis: m.axis,
            });
        }
    }

    let mut origins = Vec::new();
    if !solids.is_empty() {
        origins.push(NamedOrigin {
            name: "camera_eye".into(),
            origin_kind: "camera".into(),
            pos: eye,
        });
    }
    let manifest_json = integrate_manifest_parts(
        &manifest_parts,
        root_glb.as_deref(),
        &mut meshes,
        &mut solids,
        &mut origins,
    )?;

    let (pairs, mut warnings) =
        analyze_spatial_warnings(&solids, &origins, &meshes, &mut sdf_ctx, almost_touch_mm);

    let near_clip_risk = min_eye_dist.is_finite() && min_eye_dist < NEAR_M * 1.5;
    if near_clip_risk {
        warnings.push(json!({
            "kind": "near_clip_risk",
            "min_eye_dist_m": r3(min_eye_dist),
            "near_m": r3(NEAR_M),
        }));
    }
    let (_, scene_clip) = if slo[0].is_finite() {
        project_aabb(p.camera, t, 16.0 / 9.0, slo, shi)
    } else {
        (0.0, Vec::new())
    };
    let camera = json!({
        "t": r3(t),
        "eye": v3j(eye),
        "at": v3j(p.camera.at),
        "fov_deg": r3(p.camera.fov.to_degrees()),
        "near_m": r3(NEAR_M),
        "min_eye_dist_m": min_eye_dist.is_finite().then(|| r3(min_eye_dist)),
        "near_clip_risk": near_clip_risk,
        "clipped_edges": scene_clip,
    });

    let mut fails = Vec::new();
    if let Some(lim) = max_shadow_mm
        && f64::from(shadow_mm) > lim
    {
        fails.push(format!(
            "shadow_mm_per_texel {shadow_mm:.2} > max_shadow_mm {lim:.2}"
        ));
    }
    if let Some(lim) = max_l_cap
        && f64::from(global_l_max) > lim
    {
        fails.push(format!("global_l_max {global_l_max:.3} > max_l {lim:.3}"));
    }
    if let Some(lim) = max_derive_s
        && total_derive_s > lim
    {
        fails.push(format!(
            "total_derive_s {total_derive_s:.3} > max_derive_s {lim:.3}"
        ));
    }
    if strict && !warnings.is_empty() {
        fails.push(format!("{} spatial/topology warning(s)", warnings.len()));
    }

    let watertight_meshes = meshes.iter().filter(|m| m.topo.watertight).count();
    let mesh_json: Vec<Value> = meshes.iter().map(mesh_part_json).collect();
    let status = if fails.is_empty() { "ok" } else { "fail" }.to_owned();
    let mut metrics = json!({
        "t": r3(t),
        "almost_touch_mm": r3_f64(almost_touch_mm),
        "scene_radius_m": r3(radius),
        "shadow_radius_m": r3(shadow_radius),
        "shadow_size": p.shadow_size,
        "shadow_mm_per_texel": r3(shadow_mm),
        "global_l_max": r3(global_l_max),
        "total_derive_s": total_derive_s,
        "gpu_table_kib": (gpu_table_kib * 10.0).round() / 10.0,
        "gpu_tables": gpu_tables,
        "authored_passes": authored_passes,
        "camera": camera,
        "kinds": kinds,
        "meshes": mesh_json,
        "pairwise": pairs,
        "warnings": warnings,
        "summary": {
            "ok": warnings.is_empty() && fails.is_empty(),
            "warning_count": warnings.len(),
            "watertight_meshes": watertight_meshes,
            "total_meshes": meshes.len(),
        },
    });
    if !manifest_json.is_empty() {
        metrics["parts"] = Value::Array(manifest_json);
    }

    Ok(StepOutcome {
        id: step.id.clone(),
        tool: step.tool.clone(),
        status,
        elapsed_ms: 0.0,
        artifacts: vec![],
        metrics,
        message: if fails.is_empty() {
            None
        } else {
            Some(fails.join("; "))
        },
    })
}

fn parse_cli_args(args: &[String]) -> Result<(PathBuf, Value), String> {
    let mut owned = args.to_vec();
    let overrides = loft_cli::overrides(&mut owned)?;
    let mut scene: Option<PathBuf> = None;
    let mut t: f64 = 0.0;
    let mut parts: Option<String> = None;
    let mut almost_touch_mm: f64 = DEFAULT_ALMOST_TOUCH_MM;
    let mut max_shadow_mm: Option<f64> = None;
    let mut max_l: Option<f64> = None;
    let mut max_derive_s: Option<f64> = None;
    let mut strict = false;

    let mut i = 0usize;
    let next_val = |i: &mut usize, flag: &str, list: &[String]| -> Result<String, String> {
        let v = list
            .get(*i + 1)
            .filter(|a| !a.starts_with("--"))
            .ok_or_else(|| format!("{flag} requires a value"))?;
        *i += 2;
        Ok(v.clone())
    };
    while i < owned.len() {
        let tok = owned[i].as_str();
        match tok {
            "--json" => i += 1,
            "--strict" => {
                strict = true;
                i += 1;
            }
            "--t" | "--time" => {
                t = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --t")?;
            }
            "--parts" => parts = Some(next_val(&mut i, tok, &owned)?),
            "--almost-touch-mm" => {
                almost_touch_mm = next_val(&mut i, tok, &owned)?
                    .parse()
                    .map_err(|_| "invalid --almost-touch-mm")?;
            }
            "--max-shadow-mm" => {
                max_shadow_mm = Some(
                    next_val(&mut i, tok, &owned)?
                        .parse()
                        .map_err(|_| "invalid --max-shadow-mm")?,
                );
            }
            "--max-l" => {
                max_l = Some(
                    next_val(&mut i, tok, &owned)?
                        .parse()
                        .map_err(|_| "invalid --max-l")?,
                );
            }
            "--max-derive-s" => {
                max_derive_s = Some(
                    next_val(&mut i, tok, &owned)?
                        .parse()
                        .map_err(|_| "invalid --max-derive-s")?,
                );
            }
            other if other.starts_with('-') => {
                return Err(format!("unknown inspect option {other}\n{USAGE}"));
            }
            pos => {
                if scene.replace(PathBuf::from(pos)).is_some() {
                    return Err(format!("unexpected extra positional argument `{pos}`\n{USAGE}"));
                }
                i += 1;
            }
        }
    }

    let scene = scene.ok_or_else(|| format!("usage: {USAGE}"))?;
    let mut map = serde_json::Map::new();
    map.insert("t".into(), json!(t));
    map.insert("almost_touch_mm".into(), json!(almost_touch_mm));
    if let Some(p) = parts {
        map.insert("parts".into(), json!(p));
    }
    if let Some(v) = max_shadow_mm {
        map.insert("max_shadow_mm".into(), json!(v));
    }
    if let Some(v) = max_l {
        map.insert("max_l".into(), json!(v));
    }
    if let Some(v) = max_derive_s {
        map.insert("max_derive_s".into(), json!(v));
    }
    if strict {
        map.insert("strict".into(), json!(true));
    }
    if !overrides.is_empty() {
        let mut set_map = serde_json::Map::new();
        for (k, v) in overrides {
            set_map.insert(k, json!(v));
        }
        map.insert("set".into(), Value::Object(set_map));
    }
    Ok((scene, Value::Object(map)))
}

pub fn cli(args: &[String]) -> Result<bool, String> {
    let (scene, step_args) = parse_cli_args(args)?;
    let mut session = Session::new(PathBuf::from("out/loft_tools"))?;
    let step = StepSpec {
        id: "inspect".into(),
        tool: "inspect".into(),
        scene: None,
        after: vec![],
        gate: false,
        cache: false,
        args: step_args,
    };
    let out = run(&mut session, &scene, &step)?;
    println!(
        "{}",
        serde_json::to_string_pretty(&out.metrics).map_err(|e| e.to_string())?
    );
    Ok(out.status == "fail")
}

#[cfg(test)]
mod tests {
    use super::*;

    fn unit_box_tris(lo: Point, hi: Point) -> Vec<Triangle> {
        let c = [
            [lo[0], lo[1], lo[2]],
            [hi[0], lo[1], lo[2]],
            [hi[0], hi[1], lo[2]],
            [lo[0], hi[1], lo[2]],
            [lo[0], lo[1], hi[2]],
            [hi[0], lo[1], hi[2]],
            [hi[0], hi[1], hi[2]],
            [lo[0], hi[1], hi[2]],
        ];
        let idx = [
            [0, 2, 1], [0, 3, 2], // -Z
            [4, 5, 6], [4, 6, 7], // +Z
            [0, 1, 5], [0, 5, 4], // -Y
            [3, 6, 2], [3, 7, 6], // +Y
            [0, 4, 7], [0, 7, 3], // -X
            [1, 2, 6], [1, 6, 5], // +X
        ];
        idx.into_iter().map(|[a, b, d]| [c[a], c[b], c[d]]).collect()
    }

    fn torus_tris(major: f32, minor: f32, nu: usize, nv: usize) -> Vec<Triangle> {
        let pt = |i: usize, j: usize| -> Point {
            let u = (i % nu) as f32 * std::f32::consts::TAU / nu as f32;
            let v = (j % nv) as f32 * std::f32::consts::TAU / nv as f32;
            let r = major + minor * v.cos();
            [r * u.cos(), minor * v.sin(), r * u.sin()]
        };
        let mut tris = Vec::with_capacity(nu * nv * 2);
        for i in 0..nu {
            for j in 0..nv {
                let (p00, p10, p11, p01) = (pt(i, j), pt(i + 1, j), pt(i + 1, j + 1), pt(i, j + 1));
                tris.push([p00, p10, p11]);
                tris.push([p00, p11, p01]);
            }
        }
        tris
    }

    #[test]
    fn topology_measures_watertight_cube_open_box_nonmanifold_and_torus() {
        let cube = unit_box_tris([0.0; 3], [1.0; 3]);
        let t = analyze_mesh_triangles(&cube);
        assert!(t.watertight);
        assert_eq!(t.vertices, 8);
        assert_eq!(t.triangles, 12);
        assert_eq!(t.boundary_edges, 0);
        assert_eq!(t.non_manifold_edges, 0);
        assert_eq!(t.euler_chi, 2);
        assert_eq!(t.genus, Some(0));
        assert!((t.volume_m3 - 1.0).abs() < 1e-6);

        // Remove 1 face (2 triangles) -> 4 boundary edges, not watertight.
        let open = &cube[..10];
        let to = analyze_mesh_triangles(open);
        assert!(!to.watertight);
        assert_eq!(to.boundary_edges, 4);
        assert_eq!(to.genus, None);

        // Add a 3rd fin triangle sharing an edge -> non-manifold edge.
        let mut nm = cube.clone();
        nm.push([[0.0, 0.0, 0.0], [1.0, 0.0, 0.0], [0.5, -0.5, 0.5]]);
        let tn = analyze_mesh_triangles(&nm);
        assert!(!tn.watertight);
        assert!(tn.non_manifold_edges >= 1);

        // Torus -> genus 1, euler_chi 0, watertight.
        let torus = torus_tris(0.5, 0.15, 16, 12);
        let tt = analyze_mesh_triangles(&torus);
        assert!(tt.watertight);
        assert_eq!(tt.euler_chi, 0);
        assert_eq!(tt.genus, Some(1));
        assert_eq!(tt.boundary_edges, 0);
    }

    #[test]
    fn spatial_warnings_catch_almost_touch_interpenetrating_occluded_and_coaxial() {
        // Coupling ring centered at (0, 0.1, 0), feed line shifted +2 mm in X (almost_coaxial)
        // and 3 mm gap in Y (almost_touch), plus a block overlapping by 5 mm, plus an emitter inside coupling!
        let coupling_tris = unit_box_tris([-0.10, 0.05, -0.10], [0.10, 0.15, 0.10]);
        let coupling_topo = analyze_mesh_triangles(&coupling_tris);
        let feed_tris = unit_box_tris([-0.02 + 0.002, 0.153, -0.02], [0.02 + 0.002, 0.653, 0.02]);
        let feed_topo = analyze_mesh_triangles(&feed_tris);
        let clash_tris = unit_box_tris([0.095, 0.06, -0.04], [0.20, 0.14, 0.04]);
        let clash_topo = analyze_mesh_triangles(&clash_tris);

        let meshes = vec![
            MeshPart {
                name: "coupling".into(),
                mesh_name: "coupling".into(),
                node_names: vec!["coupling".into()],
                group_names: vec![],
                triangles: coupling_tris,
                topo: coupling_topo,
                is_solid: true,
                axis: Some(AxisSpec { origin: [0.0, 0.1, 0.0], dir: [0.0, 1.0, 0.0], explicit: true }),
            },
            MeshPart {
                name: "feedLine".into(),
                mesh_name: "feedLine".into(),
                node_names: vec!["feedLine".into()],
                group_names: vec![],
                triangles: feed_tris,
                topo: feed_topo,
                is_solid: true,
                axis: Some(AxisSpec { origin: [0.002, 0.403, 0.0], dir: [0.0, 1.0, 0.0], explicit: true }),
            },
            MeshPart {
                name: "bracket".into(),
                mesh_name: "bracket".into(),
                node_names: vec!["bracket".into()],
                group_names: vec![],
                triangles: clash_tris,
                topo: clash_topo,
                is_solid: true,
                axis: None,
            },
        ];
        let solids: Vec<SpatialSolid> = meshes
            .iter()
            .enumerate()
            .map(|(mi, m)| SpatialSolid {
                name: m.name.clone(),
                lo: m.topo.lo,
                hi: m.topo.hi,
                geom: GeomRef::MeshIdx(mi),
                axis: m.axis,
            })
            .collect();
        let origins = vec![
            NamedOrigin {
                name: "ring_leak".into(),
                origin_kind: "emitter".into(),
                pos: [0.0, 0.10, 0.0], // deeply inside coupling (-0.05 m)
            },
            NamedOrigin {
                name: "clear_window".into(),
                origin_kind: "window".into(),
                pos: [0.0, 0.80, 0.0], // outside all solids
            },
        ];

        let mut no_sdf = None;
        let (_pairs, warnings) =
            analyze_spatial_warnings(&solids, &origins, &meshes, &mut no_sdf, 5.0);

        assert!(
            warnings.iter().any(|w| w["kind"] == "almost_touch"
                && w["a"] == "coupling"
                && w["b"] == "feedLine"),
            "expected almost_touch warning, got {warnings:?}"
        );
        assert!(
            warnings.iter().any(|w| w["kind"] == "almost_coaxial"
                && w["a"] == "coupling"
                && w["b"] == "feedLine"),
            "expected almost_coaxial warning, got {warnings:?}"
        );
        assert!(
            warnings.iter().any(|w| w["kind"] == "interpenetrating"
                && w["a"] == "coupling"
                && w["b"] == "bracket"),
            "expected interpenetrating warning, got {warnings:?}"
        );
        assert!(
            warnings.iter().any(|w| w["kind"] == "occluded_origin"
                && w["origin"] == "ring_leak"
                && w["occluder"] == "coupling"),
            "expected occluded_origin warning for ring_leak, got {warnings:?}"
        );
        assert!(
            !warnings
                .iter()
                .any(|w| w["kind"] == "occluded_origin" && w["origin"] == "clear_window"),
            "clear_window must not be flagged occluded"
        );
    }

    #[test]
    fn cli_and_manifest_parsing_handle_flags_in_any_order() {
        let dir = tempfile::tempdir().unwrap();
        let mpath = dir.path().join("parts.manifest.json");
        fs::write(
            &mpath,
            serde_json::to_string(&json!({
                "schema": "loft.parts.v1",
                "parts": [
                    { "name": "housing", "kind": "solid", "axis": [0, 1, 0], "bbox": { "lo": [-0.2, 0.0, -0.2], "hi": [0.2, 0.4, 0.2] }, "watertight": true, "volume_m3": 0.064 },
                    { "name": "beacon_emitter", "kind": "emitter", "bbox": { "lo": [-0.01, 0.19, -0.01], "hi": [0.01, 0.21, 0.01] } }
                ]
            }))
            .unwrap(),
        )
        .unwrap();

        let (parts, glb) = load_parts_manifest(&mpath).unwrap();
        assert!(glb.is_none());
        assert_eq!(parts.len(), 2);
        assert!(parts[0].opaque);
        assert!(!parts[1].opaque);

        let args = vec![
            "--json".into(),
            "--parts".into(),
            mpath.display().to_string(),
            "--almost-touch-mm".into(),
            "7.5".into(),
            "scenes/demo.loft".into(),
            "--t".into(),
            "1.5".into(),
        ];
        let (scene, parsed) = parse_cli_args(&args).unwrap();
        assert_eq!(scene, PathBuf::from("scenes/demo.loft"));
        assert_eq!(parsed["almost_touch_mm"], json!(7.5));
        assert_eq!(parsed["t"], json!(1.5));
    }
}
