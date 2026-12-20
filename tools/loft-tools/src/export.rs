//! Export the live, sculpted scalar field sampled by the volume draw pass.
use crate::{
    dag::{Session, StepOutcome, StepSpec, parse_overrides},
    render::pack_table_rows,
};
use loft_ir::{DepthConvention, GpuFeatures, HostCaps, IrTy, ParamId, ParamMeta};
use loft_passes::{
    bundle,
    emit::Aov,
    program::{Pass, Program},
};
use loft_runner::{Runner, frame::FrameOptions};
use serde_json::{Value, json};
use std::{collections::HashMap, fs, io::Write, path::Path, sync::Arc};

type Point = [f32; 3];
type Bounds = (Point, Point);

fn checked_bounds(lo: Point, hi: Point) -> Result<Bounds, String> {
    if (0..3).all(|i| lo[i].is_finite() && hi[i].is_finite() && hi[i] > lo[i]) {
        Ok((lo, hi))
    } else {
        Err("bounds need six finite values with a positive extent on every axis".into())
    }
}

fn shader_bound(source: &str, name: &str) -> Option<Point> {
    let read = |expr: &str| {
        let args = expr
            .trim()
            .strip_prefix("vec3<f32>(")?
            .trim_end_matches(';')
            .strip_suffix(')')?;
        let nums: Vec<f32> = args
            .split(',')
            .map(|v| {
                let v = v.trim();
                v.strip_prefix("f32(")
                    .and_then(|s| s.strip_suffix(')'))
                    .unwrap_or(v)
                    .trim_end_matches('f')
                    .parse()
                    .ok()
            })
            .collect::<Option<_>>()?;
        nums.try_into().ok()
    };
    let assignment = format!("let {name} =");
    let direct = source
        .lines()
        .find_map(|l| l.trim().strip_prefix(&assignment).and_then(read));
    direct.or_else(|| {
        ["vc_", "vol_"].iter().find_map(|prefix| {
            let (_, body) = source.split_once(&format!("fn {prefix}{name}()"))?;
            read(body.split_once("return ")?.1.split(';').next()?)
        })
    })
}

fn volume_bounds(program: &Program) -> Option<Bounds> {
    program.passes.iter().find_map(|p| {
        let Pass::Authored(a) = p else { return None };
        let label = a.label.rsplit("::").next()?;
        if !label.starts_with("vol_bake") && !label.starts_with("vol_draw") {
            return None;
        }
        let source = &program.modules[a.module].wgsl;
        Some((shader_bound(source, "bmin")?, shader_bound(source, "bmax")?))
    })
}

fn inputs(value: &Value) -> Result<Vec<(String, Vec<u8>)>, String> {
    let data: Value;
    let value = if let Some(path) = value.as_str() {
        data = serde_json::from_slice(&fs::read(path).map_err(|e| format!("{path}: {e}"))?)
            .map_err(|e| format!("{path}: {e}"))?;
        &data
    } else {
        value
    };
    if value.is_array() {
        return Ok(vec![("VolSculptOps".into(), pack_table_rows(value)?)]);
    }
    if let (Some(table), Some(rows)) = (
        value.get("table").and_then(Value::as_str),
        value.get("rows"),
    ) {
        return Ok(vec![(table.into(), pack_table_rows(rows)?)]);
    }
    value
        .as_object()
        .ok_or("tables must be a table map or sculpt row array")?
        .iter()
        .map(|(k, v)| Ok((k.clone(), pack_table_rows(v)?)))
        .collect()
}

fn read_field(
    g: &loft_native::Gpu,
    p: &Program,
    t: f32,
    uploads: Vec<(String, Vec<u8>)>,
) -> Result<Vec<f32>, String> {
    let size = (64, 64);
    let frame = |sun, shadow: Option<(Point, Point, u32)>| {
        loft_native::frame_bytes(
            p.camera,
            p.sun,
            size,
            t,
            sun,
            shadow.map(|(lo, hi, s)| loft_native::sun_camera(p.sun, lo, hi, s)),
        )
    };
    let mut features = GpuFeatures::empty();
    features.set(
        GpuFeatures::F16,
        g.device.features().contains(wgpu::Features::SHADER_F16),
    );
    features.set(
        GpuFeatures::RAY_QUERY,
        g.device
            .features()
            .contains(wgpu::Features::EXPERIMENTAL_RAY_QUERY),
    );
    let params = p
        .params
        .iter()
        .enumerate()
        .map(|(i, &v)| ParamMeta {
            id: ParamId(i as u32),
            name: i.to_string(),
            ty: IrTy::F32,
            offset_bytes: i as u32 * 4,
            default: [v, 0., 0., 0.],
            range: None,
        })
        .collect();
    let plan = bundle::lower_program(
        p,
        params,
        size,
        bundle::Options {
            nonce: None,
            overdraw: false,
            picture_only: true,
            segment_tiles: false,
            hardware_ray_query: loft_runner::ray_query::has_aabb_capacity(
                &g.device,
                p.instances.len(),
            ),
            precision: loft_native::precision(),
            features,
            ..Default::default()
        },
        frame,
    )?;
    let mut runner = Runner::attach(
        Arc::new(g.device.clone()),
        Arc::new(g.queue.clone()),
        HostCaps {
            depth_convention: DepthConvention::StandardZeroToOne,
            msaa_samples: 1,
            features,
        },
    );
    let target = g.device.create_texture(&wgpu::TextureDescriptor {
        label: Some("volume export"),
        size: wgpu::Extent3d {
            width: size.0,
            height: size.1,
            depth_or_array_layers: 1,
        },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: loft_native::COLOR,
        usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
        view_formats: &[],
    });
    let view = target.create_view(&Default::default());
    let err = |e: loft_runner::RunnerError| format!("volume readback: {e:?}");
    let id = runner
        .load_bundle_for_frame(&plan.bundle, &view, None)
        .map_err(err)?;
    if runner.load_stage_count(id).map_err(err)? > 0 {
        let mut enc = g.device.create_command_encoder(&Default::default());
        runner.encode_load(id, &mut enc, None).map_err(err)?;
        g.queue.submit([enc.finish()]);
    }
    for (name, mut bytes) in uploads {
        let tid = plan
            .named_tables
            .get(&name)
            .ok_or_else(|| format!("unknown table {name}"))?;
        let decl = p
            .compute
            .tables
            .get(&name)
            .and_then(|id| p.compute.bundle.tables.get(id.0 as usize))
            .ok_or_else(|| format!("{name} is not an authored table"))?;
        let stride = decl.stride_bytes as usize;
        let capacity = stride
            .checked_mul(decl.capacity as usize)
            .ok_or("table size overflow")?;
        if stride == 0 || !bytes.len().is_multiple_of(stride) || bytes.len() > capacity {
            return Err(format!(
                "{name} expects whole {stride}-byte rows, up to {} rows",
                decl.capacity
            ));
        }
        bytes.resize(capacity, 0);
        runner.write_table_bytes(id, *tid, 0, &bytes).map_err(err)?;
    }
    let main = plan
        .bundle
        .resources
        .frame
        .as_ref()
        .ok_or("missing frame uniform")?
        .main;
    let uniform = |table| {
        let mut bytes = frame(table != main, plan.shadow);
        // The fourth cold word carries the native runner's samples-per-pixel count.
        bytes[188..192].copy_from_slice(&1u32.to_le_bytes());
        bytes
    };
    let mut enc = g.device.create_command_encoder(&Default::default());
    runner
        .encode_frame(
            id,
            &mut enc,
            &view,
            f64::from(t),
            FrameOptions {
                uniform: Some(&uniform),
                ..Default::default()
            },
        )
        .map_err(err)?;
    g.queue.submit([enc.finish()]);
    let tid = plan
        .named_tables
        .get("VolField")
        .ok_or("VolField missing from bundle")?;
    let buf = runner
        .export_buffer(id, *tid)
        .ok_or("missing VolField buffer")?;
    let bytes = loft_runner::read_buffer(&g.device, &g.queue, &buf).map_err(err)?;
    Ok(bytes
        .as_chunks::<4>()
        .0
        .iter()
        .copied()
        .map(f32::from_le_bytes)
        .collect())
}

#[derive(Default)]
struct MeshData {
    positions: Vec<Point>,
    normals: Vec<Point>,
    indices: Vec<u32>,
}

const CORNERS: [[usize; 3]; 8] = [
    [0, 0, 0],
    [1, 0, 0],
    [1, 1, 0],
    [0, 1, 0],
    [0, 0, 1],
    [1, 0, 1],
    [1, 1, 1],
    [0, 1, 1],
];
const EDGES: [[usize; 2]; 12] = [
    [0, 1],
    [1, 2],
    [2, 3],
    [3, 0],
    [4, 5],
    [5, 6],
    [6, 7],
    [7, 4],
    [0, 4],
    [1, 5],
    [2, 6],
    [3, 7],
];

fn sub(a: Point, b: Point) -> Point {
    std::array::from_fn(|i| a[i] - b[i])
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
fn unit(a: Point) -> Point {
    let len = dot(a, a).sqrt();
    if len > 0.0 {
        a.map(|x| x / len)
    } else {
        [0.; 3]
    }
}

fn extract_isosurface(grid: &[f32], n: usize, lo: Point, hi: Point, iso: f32) -> MeshData {
    let cell: Point = std::array::from_fn(|i| (hi[i] - lo[i]) / n as f32);
    let sample = |[x, y, z]: [usize; 3]| grid[(z * n + y) * n + x];
    let gradient = |p: [usize; 3]| -> Point {
        std::array::from_fn(|axis| {
            let mut l = p;
            let mut r = p;
            l[axis] = l[axis].saturating_sub(1);
            r[axis] = (r[axis] + 1).min(n - 1);
            (sample(r) - sample(l)) / ((r[axis] - l[axis]) as f32 * cell[axis])
        })
    };
    let mut mesh = MeshData::default();
    let mut welded = HashMap::new();
    let mut face_normals: Vec<Point> = Vec::new();
    for z in 0..n - 1 {
        for y in 0..n - 1 {
            for x in 0..n - 1 {
                let corners = CORNERS.map(|[a, b, c]| [x + a, y + b, z + c]);
                let values = corners.map(sample);
                let case = values
                    .iter()
                    .enumerate()
                    .fold(0, |bits, (i, v)| bits | (usize::from(*v < iso) << i));
                let mask = EDGE_TABLE[case];
                if mask == 0 {
                    continue;
                }
                let mut ids = [0; 12];
                for (e, [a, b]) in EDGES.into_iter().enumerate() {
                    if mask & (1 << e) == 0 {
                        continue;
                    }
                    let pa = corners[a];
                    let pb = corners[b];
                    let axis = (0..3).find(|&i| pa[i] != pb[i]).expect("cube edge");
                    let t = (iso - values[a]) / (values[b] - values[a]);
                    // Exact isovalues at lattice points weld across all three incident edge axes.
                    let (base, tag) = if t <= 0.0 {
                        (pa, 3)
                    } else if t >= 1.0 {
                        (pb, 3)
                    } else {
                        (pa.min(pb), axis as u8)
                    };
                    let key = (base[0] as u32, base[1] as u32, base[2] as u32, tag);
                    ids[e] = *welded.entry(key).or_insert_with(|| {
                        let id = mesh.positions.len() as u32;
                        mesh.positions.push(std::array::from_fn(|i| {
                            lo[i]
                                + (0.5 + pa[i] as f32 + t * (pb[i] as f32 - pa[i] as f32)) * cell[i]
                        }));
                        // At a grid edge trilinear interpolation reduces to its two endpoint gradients.
                        let ga = gradient(pa);
                        let gb = gradient(pb);
                        mesh.normals
                            .push(unit(std::array::from_fn(|i| ga[i] + t * (gb[i] - ga[i]))));
                        face_normals.push([0.; 3]);
                        id
                    });
                }
                for tri in TRI_TABLE[case].as_chunks::<3>().0.iter().take_while(|v| v[0] >= 0) {
                    let mut idx = [
                        ids[tri[0] as usize],
                        ids[tri[1] as usize],
                        ids[tri[2] as usize],
                    ];
                    let [p0, p1, p2] = idx.map(|i| mesh.positions[i as usize]);
                    let mut face = cross(sub(p1, p0), sub(p2, p0));
                    if dot(face, face) <= 0.0 {
                        continue;
                    }
                    let alignment: f32 = idx
                        .iter()
                        .map(|&i| dot(face, mesh.normals[i as usize]))
                        .sum();
                    if alignment < 0.0 {
                        idx.swap(1, 2);
                        face = face.map(|v| -v);
                    }
                    for i in idx {
                        for (sum, v) in face_normals[i as usize].iter_mut().zip(face) {
                            *sum += v;
                        }
                    }
                    mesh.indices.extend(idx);
                }
            }
        }
    }
    for (normal, face) in mesh.normals.iter_mut().zip(face_normals) {
        if dot(*normal, *normal) <= 0.0 {
            let fn_unit = unit(face);
            *normal = if dot(fn_unit, fn_unit) > 0.0 { fn_unit } else { [0.0, 1.0, 0.0] };
        }
    }
    mesh
}

fn write_glb(path: &Path, mesh: &MeshData) -> Result<usize, String> {
    if mesh.indices.is_empty() {
        return Err("isovalue has no triangles inside the sampled volume".into());
    }
    let count = mesh.positions.len();
    let mut lo = [f32::INFINITY; 3];
    let mut hi = [f32::NEG_INFINITY; 3];
    for p in &mesh.positions {
        for i in 0..3 {
            lo[i] = lo[i].min(p[i]);
            hi[i] = hi[i].max(p[i]);
        }
    }
    let attr_len = count * 12;
    let bin_len = 2 * attr_len + 4 * mesh.indices.len();
    let doc = json!({
        "asset":{"version":"2.0","generator":"loft-tools export"},
        "scene":0,"scenes":[{"nodes":[0]}],"nodes":[{"name":"VolField","mesh":0}],
        "materials":[{"name":"LoftResin","pbrMetallicRoughness":{"baseColorFactor":[0.78,0.74,0.70,1.0],"metallicFactor":0.0,"roughnessFactor":0.55}}],
        "meshes":[{"primitives":[{"attributes":{"POSITION":0,"NORMAL":1},"indices":2,"material":0,"mode":4}]}],
        "accessors":[{"bufferView":0,"componentType":5126,"count":count,"type":"VEC3","min":lo,"max":hi},
                     {"bufferView":1,"componentType":5126,"count":count,"type":"VEC3"},
                     {"bufferView":2,"componentType":5125,"count":mesh.indices.len(),"type":"SCALAR"}],
        "bufferViews":[{"buffer":0,"byteOffset":0,"byteLength":attr_len,"target":34962},
                       {"buffer":0,"byteOffset":attr_len,"byteLength":attr_len,"target":34962},
                       {"buffer":0,"byteOffset":2*attr_len,"byteLength":4*mesh.indices.len(),"target":34963}],
        "buffers":[{"byteLength":bin_len}]
    });
    let mut json = serde_json::to_vec(&doc).map_err(|e| e.to_string())?;
    json.resize(json.len().next_multiple_of(4), b' ');
    let len = u32::try_from(28 + json.len() + bin_len).map_err(|_| "GLB exceeds 4 GiB")?;
    let mut file = Vec::with_capacity(len as usize);
    for word in [0x46546c67, 2, len, json.len() as u32, 0x4e4f534a] {
        file.extend(word.to_le_bytes());
    }
    file.extend(json);
    file.extend((bin_len as u32).to_le_bytes());
    file.extend(0x004e4942u32.to_le_bytes());
    for v in mesh.positions.iter().chain(&mesh.normals).flatten() {
        file.extend(v.to_le_bytes());
    }
    for i in &mesh.indices {
        file.extend(i.to_le_bytes());
    }
    let parent = path
        .parent()
        .filter(|p| !p.as_os_str().is_empty())
        .unwrap_or(Path::new("."));
    fs::create_dir_all(parent).map_err(|e| e.to_string())?;
    let mut tmp = tempfile::NamedTempFile::new_in(parent).map_err(|e| e.to_string())?;
    tmp.write_all(&file).map_err(|e| e.to_string())?;
    tmp.persist(path)
        .map_err(|e| format!("{}: {e}", path.display()))?;
    Ok(len as usize)
}

pub fn run(session: &mut Session, scene: &Path, step: &StepSpec) -> Result<StepOutcome, String> {
    let args = &step.args;
    let out = session.resolve_out(
        args.get("out")
            .and_then(Value::as_str)
            .ok_or("export requires out")?,
    );
    let entry = session.compile(
        scene,
        &args.get("set").map(parse_overrides).unwrap_or_default(),
        Aov::Beauty,
    )?;
    let p = &entry.program;
    let table = p
        .compute
        .tables
        .get("VolField")
        .and_then(|id| p.compute.bundle.tables.get(id.0 as usize))
        .ok_or("scene has no VolField table")?;
    let n = f64::from(table.capacity).cbrt().round() as usize;
    if n < 2 || n.pow(3) != table.capacity as usize || table.stride_bytes != 4 {
        return Err("VolField must be a cubic scalar f32 grid".into());
    }
    let mut warnings = Vec::new();
    let (lo, hi) = if let Some(v) = args.get("bounds") {
        let v = v
            .as_array()
            .filter(|v| v.len() == 6)
            .ok_or("bounds must be [x0,y0,z0,x1,y1,z1]")?;
        let f = |i: usize| {
            v[i].as_f64()
                .map(|v| v as f32)
                .ok_or("bounds require numbers")
        };
        ([f(0)?, f(1)?, f(2)?], [f(3)?, f(4)?, f(5)?])
    } else {
        volume_bounds(p).unwrap_or_else(|| {
        warnings.push("VolField shader bounds unavailable; using standard 1.5 m bounds. Supply --bounds to override.");
        ([-0.75,0.0,-0.75],[0.75,1.5,0.75])
    })
    };
    checked_bounds(lo, hi)?;
    let number = |key: &str| -> Result<f32, String> {
        let v = args
            .get(key)
            .map_or(Some(0.0), Value::as_f64)
            .map(|v| v as f32);
        v.filter(|v| v.is_finite())
            .ok_or_else(|| format!("{key} must be finite"))
    };
    let iso = number("iso")?;
    let uploads = args
        .get("tables")
        .map(inputs)
        .transpose()?
        .unwrap_or_default();
    let grid = read_field(session.gpu()?, p, number("t")?, uploads)?;
    if grid.len() != n.pow(3) || grid.iter().any(|v| !v.is_finite()) {
        return Err("invalid VolField readback size or non-finite samples".into());
    }
    let mesh = extract_isosurface(&grid, n, lo, hi, iso);
    let bytes = write_glb(&out, &mesh)?;
    Ok(StepOutcome {
        id: step.id.clone(),
        tool: step.tool.clone(),
        status: "ok".into(),
        elapsed_ms: 0.,
        artifacts: vec![out.display().to_string()],
        message: None,
        metrics: json!({"vol_n":n,"bounds":[lo,hi],"iso":iso,"vertices":mesh.positions.len(),"triangles":mesh.indices.len()/3,"bytes":bytes,"warnings":warnings}),
    })
}

pub fn cli(args: &[String]) -> Result<bool, String> {
    let scene = Path::new(
        args.first()
            .ok_or("export requires SCENE.loft --out ASSET.glb")?,
    );
    let mut opts = json!({"set":{}});
    let (flags, rest) = args[1..].as_chunks::<2>();
    for flag in flags {
        let val = &flag[1];
        let number = |v: &str| {
            v.parse::<f64>()
                .ok()
                .filter(|f| f.is_finite())
                .ok_or_else(|| format!("invalid number {v}"))
        };
        match flag[0].as_str() {
            "--out" | "--tables" => opts[&flag[0][2..]] = json!(val),
            "--t" | "--iso" => opts[&flag[0][2..]] = json!(number(val)?),
            "--bounds" => {
                opts["bounds"] = json!(val.split(',').map(number).collect::<Result<Vec<_>, _>>()?)
            }
            "--set" => {
                let (k, v) = val.split_once('=').ok_or("--set expects K=V")?;
                opts["set"][k] = json!(number(v)?);
            }
            flag => return Err(format!("unknown export option {flag}")),
        }
    }
    if !rest.is_empty() {
        return Err("export option missing its value".into());
    }
    let mut session = Session::new(".".into())?;
    let step = StepSpec {
        id: "export".into(),
        tool: "export".into(),
        scene: None,
        after: vec![],
        gate: false,
        cache: false,
        args: opts,
    };
    let out = run(&mut session, scene, &step)?;
    println!(
        "{}",
        serde_json::to_string_pretty(&out).map_err(|e| e.to_string())?
    );
    Ok(false)
}

// Classic Lorensen–Cline case numbering, as tabulated in CASESCLASSIC.
#[rustfmt::skip]
const EDGE_TABLE: [u16;256] = [
    0x000, 0x109, 0x203, 0x30a, 0x406, 0x50f, 0x605, 0x70c, 0x80c, 0x905, 0xa0f, 0xb06, 0xc0a, 0xd03, 0xe09, 0xf00,
    0x190, 0x099, 0x393, 0x29a, 0x596, 0x49f, 0x795, 0x69c, 0x99c, 0x895, 0xb9f, 0xa96, 0xd9a, 0xc93, 0xf99, 0xe90,
    0x230, 0x339, 0x033, 0x13a, 0x636, 0x73f, 0x435, 0x53c, 0xa3c, 0xb35, 0x83f, 0x936, 0xe3a, 0xf33, 0xc39, 0xd30,
    0x3a0, 0x2a9, 0x1a3, 0x0aa, 0x7a6, 0x6af, 0x5a5, 0x4ac, 0xbac, 0xaa5, 0x9af, 0x8a6, 0xfaa, 0xea3, 0xda9, 0xca0,
    0x460, 0x569, 0x663, 0x76a, 0x066, 0x16f, 0x265, 0x36c, 0xc6c, 0xd65, 0xe6f, 0xf66, 0x86a, 0x963, 0xa69, 0xb60,
    0x5f0, 0x4f9, 0x7f3, 0x6fa, 0x1f6, 0x0ff, 0x3f5, 0x2fc, 0xdfc, 0xcf5, 0xfff, 0xef6, 0x9fa, 0x8f3, 0xbf9, 0xaf0,
    0x650, 0x759, 0x453, 0x55a, 0x256, 0x35f, 0x055, 0x15c, 0xe5c, 0xf55, 0xc5f, 0xd56, 0xa5a, 0xb53, 0x859, 0x950,
    0x7c0, 0x6c9, 0x5c3, 0x4ca, 0x3c6, 0x2cf, 0x1c5, 0x0cc, 0xfcc, 0xec5, 0xdcf, 0xcc6, 0xbca, 0xac3, 0x9c9, 0x8c0,
    0x8c0, 0x9c9, 0xac3, 0xbca, 0xcc6, 0xdcf, 0xec5, 0xfcc, 0x0cc, 0x1c5, 0x2cf, 0x3c6, 0x4ca, 0x5c3, 0x6c9, 0x7c0,
    0x950, 0x859, 0xb53, 0xa5a, 0xd56, 0xc5f, 0xf55, 0xe5c, 0x15c, 0x055, 0x35f, 0x256, 0x55a, 0x453, 0x759, 0x650,
    0xaf0, 0xbf9, 0x8f3, 0x9fa, 0xef6, 0xfff, 0xcf5, 0xdfc, 0x2fc, 0x3f5, 0x0ff, 0x1f6, 0x6fa, 0x7f3, 0x4f9, 0x5f0,
    0xb60, 0xa69, 0x963, 0x86a, 0xf66, 0xe6f, 0xd65, 0xc6c, 0x36c, 0x265, 0x16f, 0x066, 0x76a, 0x663, 0x569, 0x460,
    0xca0, 0xda9, 0xea3, 0xfaa, 0x8a6, 0x9af, 0xaa5, 0xbac, 0x4ac, 0x5a5, 0x6af, 0x7a6, 0x0aa, 0x1a3, 0x2a9, 0x3a0,
    0xd30, 0xc39, 0xf33, 0xe3a, 0x936, 0x83f, 0xb35, 0xa3c, 0x53c, 0x435, 0x73f, 0x636, 0x13a, 0x033, 0x339, 0x230,
    0xe90, 0xf99, 0xc93, 0xd9a, 0xa96, 0xb9f, 0x895, 0x99c, 0x69c, 0x795, 0x49f, 0x596, 0x29a, 0x393, 0x099, 0x190,
    0xf00, 0xe09, 0xd03, 0xc0a, 0xb06, 0xa0f, 0x905, 0x80c, 0x70c, 0x605, 0x50f, 0x406, 0x30a, 0x203, 0x109, 0x000,
];
#[rustfmt::skip]
const TRI_TABLE: [[i8;16];256] = [
    [-1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [0, 8, 3, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [0, 1, 9, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [1, 8, 3, 9, 8, 1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [1, 2, 10, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [0, 8, 3, 1, 2, 10, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [9, 2, 10, 0, 2, 9, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [2, 8, 3, 2, 10, 8, 10, 9, 8, -1, -1, -1, -1, -1, -1, -1],
    [3, 11, 2, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [0, 11, 2, 8, 11, 0, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [1, 9, 0, 2, 3, 11, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [1, 11, 2, 1, 9, 11, 9, 8, 11, -1, -1, -1, -1, -1, -1, -1],
    [3, 10, 1, 11, 10, 3, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [0, 10, 1, 0, 8, 10, 8, 11, 10, -1, -1, -1, -1, -1, -1, -1],
    [3, 9, 0, 3, 11, 9, 11, 10, 9, -1, -1, -1, -1, -1, -1, -1],
    [9, 8, 10, 10, 8, 11, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [4, 7, 8, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [4, 3, 0, 7, 3, 4, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [0, 1, 9, 8, 4, 7, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [4, 1, 9, 4, 7, 1, 7, 3, 1, -1, -1, -1, -1, -1, -1, -1],
    [1, 2, 10, 8, 4, 7, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [3, 4, 7, 3, 0, 4, 1, 2, 10, -1, -1, -1, -1, -1, -1, -1],
    [9, 2, 10, 9, 0, 2, 8, 4, 7, -1, -1, -1, -1, -1, -1, -1],
    [2, 10, 9, 2, 9, 7, 2, 7, 3, 7, 9, 4, -1, -1, -1, -1],
    [8, 4, 7, 3, 11, 2, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [11, 4, 7, 11, 2, 4, 2, 0, 4, -1, -1, -1, -1, -1, -1, -1],
    [9, 0, 1, 8, 4, 7, 2, 3, 11, -1, -1, -1, -1, -1, -1, -1],
    [4, 7, 11, 9, 4, 11, 9, 11, 2, 9, 2, 1, -1, -1, -1, -1],
    [3, 10, 1, 3, 11, 10, 7, 8, 4, -1, -1, -1, -1, -1, -1, -1],
    [1, 11, 10, 1, 4, 11, 1, 0, 4, 7, 11, 4, -1, -1, -1, -1],
    [4, 7, 8, 9, 0, 11, 9, 11, 10, 11, 0, 3, -1, -1, -1, -1],
    [4, 7, 11, 4, 11, 9, 9, 11, 10, -1, -1, -1, -1, -1, -1, -1],
    [9, 5, 4, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [9, 5, 4, 0, 8, 3, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [0, 5, 4, 1, 5, 0, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [8, 5, 4, 8, 3, 5, 3, 1, 5, -1, -1, -1, -1, -1, -1, -1],
    [1, 2, 10, 9, 5, 4, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [3, 0, 8, 1, 2, 10, 4, 9, 5, -1, -1, -1, -1, -1, -1, -1],
    [5, 2, 10, 5, 4, 2, 4, 0, 2, -1, -1, -1, -1, -1, -1, -1],
    [2, 10, 5, 3, 2, 5, 3, 5, 4, 3, 4, 8, -1, -1, -1, -1],
    [9, 5, 4, 2, 3, 11, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [0, 11, 2, 0, 8, 11, 4, 9, 5, -1, -1, -1, -1, -1, -1, -1],
    [0, 5, 4, 0, 1, 5, 2, 3, 11, -1, -1, -1, -1, -1, -1, -1],
    [2, 1, 5, 2, 5, 8, 2, 8, 11, 4, 8, 5, -1, -1, -1, -1],
    [10, 3, 11, 10, 1, 3, 9, 5, 4, -1, -1, -1, -1, -1, -1, -1],
    [4, 9, 5, 0, 8, 1, 8, 10, 1, 8, 11, 10, -1, -1, -1, -1],
    [5, 4, 0, 5, 0, 11, 5, 11, 10, 11, 0, 3, -1, -1, -1, -1],
    [5, 4, 8, 5, 8, 10, 10, 8, 11, -1, -1, -1, -1, -1, -1, -1],
    [9, 7, 8, 5, 7, 9, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [9, 3, 0, 9, 5, 3, 5, 7, 3, -1, -1, -1, -1, -1, -1, -1],
    [0, 7, 8, 0, 1, 7, 1, 5, 7, -1, -1, -1, -1, -1, -1, -1],
    [1, 5, 3, 3, 5, 7, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [9, 7, 8, 9, 5, 7, 10, 1, 2, -1, -1, -1, -1, -1, -1, -1],
    [10, 1, 2, 9, 5, 0, 5, 3, 0, 5, 7, 3, -1, -1, -1, -1],
    [8, 0, 2, 8, 2, 5, 8, 5, 7, 10, 5, 2, -1, -1, -1, -1],
    [2, 10, 5, 2, 5, 3, 3, 5, 7, -1, -1, -1, -1, -1, -1, -1],
    [7, 9, 5, 7, 8, 9, 3, 11, 2, -1, -1, -1, -1, -1, -1, -1],
    [9, 5, 7, 9, 7, 2, 9, 2, 0, 2, 7, 11, -1, -1, -1, -1],
    [2, 3, 11, 0, 1, 8, 1, 7, 8, 1, 5, 7, -1, -1, -1, -1],
    [11, 2, 1, 11, 1, 7, 7, 1, 5, -1, -1, -1, -1, -1, -1, -1],
    [9, 5, 8, 8, 5, 7, 10, 1, 3, 10, 3, 11, -1, -1, -1, -1],
    [5, 7, 0, 5, 0, 9, 7, 11, 0, 1, 0, 10, 11, 10, 0, -1],
    [11, 10, 0, 11, 0, 3, 10, 5, 0, 8, 0, 7, 5, 7, 0, -1],
    [11, 10, 5, 7, 11, 5, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [10, 6, 5, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [0, 8, 3, 5, 10, 6, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [9, 0, 1, 5, 10, 6, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [1, 8, 3, 1, 9, 8, 5, 10, 6, -1, -1, -1, -1, -1, -1, -1],
    [1, 6, 5, 2, 6, 1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [1, 6, 5, 1, 2, 6, 3, 0, 8, -1, -1, -1, -1, -1, -1, -1],
    [9, 6, 5, 9, 0, 6, 0, 2, 6, -1, -1, -1, -1, -1, -1, -1],
    [5, 9, 8, 5, 8, 2, 5, 2, 6, 3, 2, 8, -1, -1, -1, -1],
    [2, 3, 11, 10, 6, 5, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [11, 0, 8, 11, 2, 0, 10, 6, 5, -1, -1, -1, -1, -1, -1, -1],
    [0, 1, 9, 2, 3, 11, 5, 10, 6, -1, -1, -1, -1, -1, -1, -1],
    [5, 10, 6, 1, 9, 2, 9, 11, 2, 9, 8, 11, -1, -1, -1, -1],
    [6, 3, 11, 6, 5, 3, 5, 1, 3, -1, -1, -1, -1, -1, -1, -1],
    [0, 8, 11, 0, 11, 5, 0, 5, 1, 5, 11, 6, -1, -1, -1, -1],
    [3, 11, 6, 0, 3, 6, 0, 6, 5, 0, 5, 9, -1, -1, -1, -1],
    [6, 5, 9, 6, 9, 11, 11, 9, 8, -1, -1, -1, -1, -1, -1, -1],
    [5, 10, 6, 4, 7, 8, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [4, 3, 0, 4, 7, 3, 6, 5, 10, -1, -1, -1, -1, -1, -1, -1],
    [1, 9, 0, 5, 10, 6, 8, 4, 7, -1, -1, -1, -1, -1, -1, -1],
    [10, 6, 5, 1, 9, 7, 1, 7, 3, 7, 9, 4, -1, -1, -1, -1],
    [6, 1, 2, 6, 5, 1, 4, 7, 8, -1, -1, -1, -1, -1, -1, -1],
    [1, 2, 5, 5, 2, 6, 3, 0, 4, 3, 4, 7, -1, -1, -1, -1],
    [8, 4, 7, 9, 0, 5, 0, 6, 5, 0, 2, 6, -1, -1, -1, -1],
    [7, 3, 9, 7, 9, 4, 3, 2, 9, 5, 9, 6, 2, 6, 9, -1],
    [3, 11, 2, 7, 8, 4, 10, 6, 5, -1, -1, -1, -1, -1, -1, -1],
    [5, 10, 6, 4, 7, 2, 4, 2, 0, 2, 7, 11, -1, -1, -1, -1],
    [0, 1, 9, 4, 7, 8, 2, 3, 11, 5, 10, 6, -1, -1, -1, -1],
    [9, 2, 1, 9, 11, 2, 9, 4, 11, 7, 11, 4, 5, 10, 6, -1],
    [8, 4, 7, 3, 11, 5, 3, 5, 1, 5, 11, 6, -1, -1, -1, -1],
    [5, 1, 11, 5, 11, 6, 1, 0, 11, 7, 11, 4, 0, 4, 11, -1],
    [0, 5, 9, 0, 6, 5, 0, 3, 6, 11, 6, 3, 8, 4, 7, -1],
    [6, 5, 9, 6, 9, 11, 4, 7, 9, 7, 11, 9, -1, -1, -1, -1],
    [10, 4, 9, 6, 4, 10, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [4, 10, 6, 4, 9, 10, 0, 8, 3, -1, -1, -1, -1, -1, -1, -1],
    [10, 0, 1, 10, 6, 0, 6, 4, 0, -1, -1, -1, -1, -1, -1, -1],
    [8, 3, 1, 8, 1, 6, 8, 6, 4, 6, 1, 10, -1, -1, -1, -1],
    [1, 4, 9, 1, 2, 4, 2, 6, 4, -1, -1, -1, -1, -1, -1, -1],
    [3, 0, 8, 1, 2, 9, 2, 4, 9, 2, 6, 4, -1, -1, -1, -1],
    [0, 2, 4, 4, 2, 6, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [8, 3, 2, 8, 2, 4, 4, 2, 6, -1, -1, -1, -1, -1, -1, -1],
    [10, 4, 9, 10, 6, 4, 11, 2, 3, -1, -1, -1, -1, -1, -1, -1],
    [0, 8, 2, 2, 8, 11, 4, 9, 10, 4, 10, 6, -1, -1, -1, -1],
    [3, 11, 2, 0, 1, 6, 0, 6, 4, 6, 1, 10, -1, -1, -1, -1],
    [6, 4, 1, 6, 1, 10, 4, 8, 1, 2, 1, 11, 8, 11, 1, -1],
    [9, 6, 4, 9, 3, 6, 9, 1, 3, 11, 6, 3, -1, -1, -1, -1],
    [8, 11, 1, 8, 1, 0, 11, 6, 1, 9, 1, 4, 6, 4, 1, -1],
    [3, 11, 6, 3, 6, 0, 0, 6, 4, -1, -1, -1, -1, -1, -1, -1],
    [6, 4, 8, 11, 6, 8, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [7, 10, 6, 7, 8, 10, 8, 9, 10, -1, -1, -1, -1, -1, -1, -1],
    [0, 7, 3, 0, 10, 7, 0, 9, 10, 6, 7, 10, -1, -1, -1, -1],
    [10, 6, 7, 1, 10, 7, 1, 7, 8, 1, 8, 0, -1, -1, -1, -1],
    [10, 6, 7, 10, 7, 1, 1, 7, 3, -1, -1, -1, -1, -1, -1, -1],
    [1, 2, 6, 1, 6, 8, 1, 8, 9, 8, 6, 7, -1, -1, -1, -1],
    [2, 6, 9, 2, 9, 1, 6, 7, 9, 0, 9, 3, 7, 3, 9, -1],
    [7, 8, 0, 7, 0, 6, 6, 0, 2, -1, -1, -1, -1, -1, -1, -1],
    [7, 3, 2, 6, 7, 2, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [2, 3, 11, 10, 6, 8, 10, 8, 9, 8, 6, 7, -1, -1, -1, -1],
    [2, 0, 7, 2, 7, 11, 0, 9, 7, 6, 7, 10, 9, 10, 7, -1],
    [1, 8, 0, 1, 7, 8, 1, 10, 7, 6, 7, 10, 2, 3, 11, -1],
    [11, 2, 1, 11, 1, 7, 10, 6, 1, 6, 7, 1, -1, -1, -1, -1],
    [8, 9, 6, 8, 6, 7, 9, 1, 6, 11, 6, 3, 1, 3, 6, -1],
    [0, 9, 1, 11, 6, 7, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [7, 8, 0, 7, 0, 6, 3, 11, 0, 11, 6, 0, -1, -1, -1, -1],
    [7, 11, 6, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [7, 6, 11, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [3, 0, 8, 11, 7, 6, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [0, 1, 9, 11, 7, 6, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [8, 1, 9, 8, 3, 1, 11, 7, 6, -1, -1, -1, -1, -1, -1, -1],
    [10, 1, 2, 6, 11, 7, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [1, 2, 10, 3, 0, 8, 6, 11, 7, -1, -1, -1, -1, -1, -1, -1],
    [2, 9, 0, 2, 10, 9, 6, 11, 7, -1, -1, -1, -1, -1, -1, -1],
    [6, 11, 7, 2, 10, 3, 10, 8, 3, 10, 9, 8, -1, -1, -1, -1],
    [7, 2, 3, 6, 2, 7, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [7, 0, 8, 7, 6, 0, 6, 2, 0, -1, -1, -1, -1, -1, -1, -1],
    [2, 7, 6, 2, 3, 7, 0, 1, 9, -1, -1, -1, -1, -1, -1, -1],
    [1, 6, 2, 1, 8, 6, 1, 9, 8, 8, 7, 6, -1, -1, -1, -1],
    [10, 7, 6, 10, 1, 7, 1, 3, 7, -1, -1, -1, -1, -1, -1, -1],
    [10, 7, 6, 1, 7, 10, 1, 8, 7, 1, 0, 8, -1, -1, -1, -1],
    [0, 3, 7, 0, 7, 10, 0, 10, 9, 6, 10, 7, -1, -1, -1, -1],
    [7, 6, 10, 7, 10, 8, 8, 10, 9, -1, -1, -1, -1, -1, -1, -1],
    [6, 8, 4, 11, 8, 6, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [3, 6, 11, 3, 0, 6, 0, 4, 6, -1, -1, -1, -1, -1, -1, -1],
    [8, 6, 11, 8, 4, 6, 9, 0, 1, -1, -1, -1, -1, -1, -1, -1],
    [9, 4, 6, 9, 6, 3, 9, 3, 1, 11, 3, 6, -1, -1, -1, -1],
    [6, 8, 4, 6, 11, 8, 2, 10, 1, -1, -1, -1, -1, -1, -1, -1],
    [1, 2, 10, 3, 0, 11, 0, 6, 11, 0, 4, 6, -1, -1, -1, -1],
    [4, 11, 8, 4, 6, 11, 0, 2, 9, 2, 10, 9, -1, -1, -1, -1],
    [10, 9, 3, 10, 3, 2, 9, 4, 3, 11, 3, 6, 4, 6, 3, -1],
    [8, 2, 3, 8, 4, 2, 4, 6, 2, -1, -1, -1, -1, -1, -1, -1],
    [0, 4, 2, 4, 6, 2, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [1, 9, 0, 2, 3, 4, 2, 4, 6, 4, 3, 8, -1, -1, -1, -1],
    [1, 9, 4, 1, 4, 2, 2, 4, 6, -1, -1, -1, -1, -1, -1, -1],
    [8, 1, 3, 8, 6, 1, 8, 4, 6, 6, 10, 1, -1, -1, -1, -1],
    [10, 1, 0, 10, 0, 6, 6, 0, 4, -1, -1, -1, -1, -1, -1, -1],
    [4, 6, 3, 4, 3, 8, 6, 10, 3, 0, 3, 9, 10, 9, 3, -1],
    [10, 9, 4, 6, 10, 4, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [4, 9, 5, 7, 6, 11, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [0, 8, 3, 4, 9, 5, 11, 7, 6, -1, -1, -1, -1, -1, -1, -1],
    [5, 0, 1, 5, 4, 0, 7, 6, 11, -1, -1, -1, -1, -1, -1, -1],
    [11, 7, 6, 8, 3, 4, 3, 5, 4, 3, 1, 5, -1, -1, -1, -1],
    [9, 5, 4, 10, 1, 2, 7, 6, 11, -1, -1, -1, -1, -1, -1, -1],
    [6, 11, 7, 1, 2, 10, 0, 8, 3, 4, 9, 5, -1, -1, -1, -1],
    [7, 6, 11, 5, 4, 10, 4, 2, 10, 4, 0, 2, -1, -1, -1, -1],
    [3, 4, 8, 3, 5, 4, 3, 2, 5, 10, 5, 2, 11, 7, 6, -1],
    [7, 2, 3, 7, 6, 2, 5, 4, 9, -1, -1, -1, -1, -1, -1, -1],
    [9, 5, 4, 0, 8, 6, 0, 6, 2, 6, 8, 7, -1, -1, -1, -1],
    [3, 6, 2, 3, 7, 6, 1, 5, 0, 5, 4, 0, -1, -1, -1, -1],
    [6, 2, 8, 6, 8, 7, 2, 1, 8, 4, 8, 5, 1, 5, 8, -1],
    [9, 5, 4, 10, 1, 6, 1, 7, 6, 1, 3, 7, -1, -1, -1, -1],
    [1, 6, 10, 1, 7, 6, 1, 0, 7, 8, 7, 0, 9, 5, 4, -1],
    [4, 0, 10, 4, 10, 5, 0, 3, 10, 6, 10, 7, 3, 7, 10, -1],
    [7, 6, 10, 7, 10, 8, 5, 4, 10, 4, 8, 10, -1, -1, -1, -1],
    [6, 9, 5, 6, 11, 9, 11, 8, 9, -1, -1, -1, -1, -1, -1, -1],
    [3, 6, 11, 0, 6, 3, 0, 5, 6, 0, 9, 5, -1, -1, -1, -1],
    [0, 11, 8, 0, 5, 11, 0, 1, 5, 5, 6, 11, -1, -1, -1, -1],
    [6, 11, 3, 6, 3, 5, 5, 3, 1, -1, -1, -1, -1, -1, -1, -1],
    [1, 2, 10, 9, 5, 11, 9, 11, 8, 11, 5, 6, -1, -1, -1, -1],
    [0, 11, 3, 0, 6, 11, 0, 9, 6, 5, 6, 9, 1, 2, 10, -1],
    [11, 8, 5, 11, 5, 6, 8, 0, 5, 10, 5, 2, 0, 2, 5, -1],
    [6, 11, 3, 6, 3, 5, 2, 10, 3, 10, 5, 3, -1, -1, -1, -1],
    [5, 8, 9, 5, 2, 8, 5, 6, 2, 3, 8, 2, -1, -1, -1, -1],
    [9, 5, 6, 9, 6, 0, 0, 6, 2, -1, -1, -1, -1, -1, -1, -1],
    [1, 5, 8, 1, 8, 0, 5, 6, 8, 3, 8, 2, 6, 2, 8, -1],
    [1, 5, 6, 2, 1, 6, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [1, 3, 6, 1, 6, 10, 3, 8, 6, 5, 6, 9, 8, 9, 6, -1],
    [10, 1, 0, 10, 0, 6, 9, 5, 0, 5, 6, 0, -1, -1, -1, -1],
    [0, 3, 8, 5, 6, 10, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [10, 5, 6, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [11, 5, 10, 7, 5, 11, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [11, 5, 10, 11, 7, 5, 8, 3, 0, -1, -1, -1, -1, -1, -1, -1],
    [5, 11, 7, 5, 10, 11, 1, 9, 0, -1, -1, -1, -1, -1, -1, -1],
    [10, 7, 5, 10, 11, 7, 9, 8, 1, 8, 3, 1, -1, -1, -1, -1],
    [11, 1, 2, 11, 7, 1, 7, 5, 1, -1, -1, -1, -1, -1, -1, -1],
    [0, 8, 3, 1, 2, 7, 1, 7, 5, 7, 2, 11, -1, -1, -1, -1],
    [9, 7, 5, 9, 2, 7, 9, 0, 2, 2, 11, 7, -1, -1, -1, -1],
    [7, 5, 2, 7, 2, 11, 5, 9, 2, 3, 2, 8, 9, 8, 2, -1],
    [2, 5, 10, 2, 3, 5, 3, 7, 5, -1, -1, -1, -1, -1, -1, -1],
    [8, 2, 0, 8, 5, 2, 8, 7, 5, 10, 2, 5, -1, -1, -1, -1],
    [9, 0, 1, 5, 10, 3, 5, 3, 7, 3, 10, 2, -1, -1, -1, -1],
    [9, 8, 2, 9, 2, 1, 8, 7, 2, 10, 2, 5, 7, 5, 2, -1],
    [1, 3, 5, 3, 7, 5, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [0, 8, 7, 0, 7, 1, 1, 7, 5, -1, -1, -1, -1, -1, -1, -1],
    [9, 0, 3, 9, 3, 5, 5, 3, 7, -1, -1, -1, -1, -1, -1, -1],
    [9, 8, 7, 5, 9, 7, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [5, 8, 4, 5, 10, 8, 10, 11, 8, -1, -1, -1, -1, -1, -1, -1],
    [5, 0, 4, 5, 11, 0, 5, 10, 11, 11, 3, 0, -1, -1, -1, -1],
    [0, 1, 9, 8, 4, 10, 8, 10, 11, 10, 4, 5, -1, -1, -1, -1],
    [10, 11, 4, 10, 4, 5, 11, 3, 4, 9, 4, 1, 3, 1, 4, -1],
    [2, 5, 1, 2, 8, 5, 2, 11, 8, 4, 5, 8, -1, -1, -1, -1],
    [0, 4, 11, 0, 11, 3, 4, 5, 11, 2, 11, 1, 5, 1, 11, -1],
    [0, 2, 5, 0, 5, 9, 2, 11, 5, 4, 5, 8, 11, 8, 5, -1],
    [9, 4, 5, 2, 11, 3, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [2, 5, 10, 3, 5, 2, 3, 4, 5, 3, 8, 4, -1, -1, -1, -1],
    [5, 10, 2, 5, 2, 4, 4, 2, 0, -1, -1, -1, -1, -1, -1, -1],
    [3, 10, 2, 3, 5, 10, 3, 8, 5, 4, 5, 8, 0, 1, 9, -1],
    [5, 10, 2, 5, 2, 4, 1, 9, 2, 9, 4, 2, -1, -1, -1, -1],
    [8, 4, 5, 8, 5, 3, 3, 5, 1, -1, -1, -1, -1, -1, -1, -1],
    [0, 4, 5, 1, 0, 5, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [8, 4, 5, 8, 5, 3, 9, 0, 5, 0, 3, 5, -1, -1, -1, -1],
    [9, 4, 5, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [4, 11, 7, 4, 9, 11, 9, 10, 11, -1, -1, -1, -1, -1, -1, -1],
    [0, 8, 3, 4, 9, 7, 9, 11, 7, 9, 10, 11, -1, -1, -1, -1],
    [1, 10, 11, 1, 11, 4, 1, 4, 0, 7, 4, 11, -1, -1, -1, -1],
    [3, 1, 4, 3, 4, 8, 1, 10, 4, 7, 4, 11, 10, 11, 4, -1],
    [4, 11, 7, 9, 11, 4, 9, 2, 11, 9, 1, 2, -1, -1, -1, -1],
    [9, 7, 4, 9, 11, 7, 9, 1, 11, 2, 11, 1, 0, 8, 3, -1],
    [11, 7, 4, 11, 4, 2, 2, 4, 0, -1, -1, -1, -1, -1, -1, -1],
    [11, 7, 4, 11, 4, 2, 8, 3, 4, 3, 2, 4, -1, -1, -1, -1],
    [2, 9, 10, 2, 7, 9, 2, 3, 7, 7, 4, 9, -1, -1, -1, -1],
    [9, 10, 7, 9, 7, 4, 10, 2, 7, 8, 7, 0, 2, 0, 7, -1],
    [3, 7, 10, 3, 10, 2, 7, 4, 10, 1, 10, 0, 4, 0, 10, -1],
    [1, 10, 2, 8, 7, 4, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [4, 9, 1, 4, 1, 7, 7, 1, 3, -1, -1, -1, -1, -1, -1, -1],
    [4, 9, 1, 4, 1, 7, 0, 8, 1, 8, 7, 1, -1, -1, -1, -1],
    [4, 0, 3, 7, 4, 3, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [4, 8, 7, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [9, 10, 8, 10, 11, 8, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [3, 0, 9, 3, 9, 11, 11, 9, 10, -1, -1, -1, -1, -1, -1, -1],
    [0, 1, 10, 0, 10, 8, 8, 10, 11, -1, -1, -1, -1, -1, -1, -1],
    [3, 1, 10, 11, 3, 10, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [1, 2, 11, 1, 11, 9, 9, 11, 8, -1, -1, -1, -1, -1, -1, -1],
    [3, 0, 9, 3, 9, 11, 1, 2, 9, 2, 11, 9, -1, -1, -1, -1],
    [0, 2, 11, 8, 0, 11, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [3, 2, 11, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [2, 3, 8, 2, 8, 10, 10, 8, 9, -1, -1, -1, -1, -1, -1, -1],
    [9, 10, 2, 0, 9, 2, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [2, 3, 8, 2, 8, 10, 0, 1, 8, 1, 10, 8, -1, -1, -1, -1],
    [1, 10, 2, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [1, 3, 8, 9, 1, 8, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [0, 9, 1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [0, 3, 8, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
    [-1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1, -1],
];

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn sphere_exports_closed_ccw_mesh_with_exact_accessor_bounds() {
        let n = 24;
        let coord = |i| -1.5 + 3.0 * (i as f32 + 0.5) / n as f32;
        let grid: Vec<f32> = (0..n * n * n)
            .map(|i| {
                let p = [coord(i % n), coord(i / n % n), coord(i / n / n)];
                dot(p, p).sqrt() - 1.0
            })
            .collect();
        let mesh = extract_isosurface(&grid, n, [-1.5; 3], [1.5; 3], 0.0);
        assert!(mesh.indices.len() > 1000);
        let mut edges = HashMap::new();
        for &[a, b, c] in mesh.indices.as_chunks::<3>().0 {
            let [p, q, r] = [a, b, c].map(|i| mesh.positions[i as usize]);
            assert!(dot(cross(sub(q, p), sub(r, p)), p) > 0.0);
            for (i, j) in [(a, b), (b, c), (c, a)] {
                *edges.entry((i.min(j), i.max(j))).or_insert(0) += 1;
            }
        }
        assert!(edges.values().all(|&v| v == 2));
        assert!(
            mesh.positions
                .iter()
                .zip(&mesh.normals)
                .all(|(&p, &n)| dot(p, n) > 0.9)
        );
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("sphere.glb");
        let len = write_glb(&path, &mesh).unwrap();
        let bytes = fs::read(path).unwrap();
        let word = |i| u32::from_le_bytes(bytes[i..i + 4].try_into().unwrap()) as usize;
        assert_eq!(&bytes[..4], b"glTF");
        assert_eq!((word(4), word(8), bytes.len()), (2, len, len));
        let json_end = 20 + word(12);
        assert_eq!(json_end % 4, 0);
        assert_eq!(&bytes[16..20], b"JSON");
        let doc: Value = serde_json::from_slice(&bytes[20..json_end]).unwrap();
        assert_eq!(word(json_end) % 4, 0);
        assert_eq!(json_end + 8 + word(json_end), len);
        assert_eq!(&bytes[json_end + 4..json_end + 8], b"BIN\0");
        let bin = &bytes[json_end + 8..];
        for axis in 0..3 {
            let coord =
                |p: &[u8; 12]| f32::from_le_bytes(p[axis * 4..axis * 4 + 4].try_into().unwrap());
            let coords = bin[..mesh.positions.len() * 12].as_chunks::<12>().0.iter().map(coord);
            let min = coords.clone().fold(f32::INFINITY, f32::min);
            let max = coords.fold(f32::NEG_INFINITY, f32::max);
            assert_eq!(doc["accessors"][0]["min"][axis], json!(min));
            assert_eq!(doc["accessors"][0]["max"][axis], json!(max));
            assert!((min + 1.0).abs() < 0.01 && (max - 1.0).abs() < 0.01);
        }
    }

    #[test]
    fn marching_cubes_tables_are_consistent_across_all_256_cases() {
        for case in 0..256 {
            let mask = EDGE_TABLE[case];
            let tris = TRI_TABLE[case];
            let len = tris.iter().position(|&e| e < 0).unwrap_or(tris.len());
            assert_eq!(len % 3, 0, "case {case} triangle list not multiple of 3");
            assert_eq!(len == 0, mask == 0, "case {case} mask/tri mismatch");
            let mut used = 0u16;
            for &e in &tris[..len] {
                assert!((0..12).contains(&e), "case {case} edge {e} out of range");
                used |= 1 << (e as u16);
            }
            assert_eq!(used, mask, "case {case} used edges != EDGE_TABLE");
        }
    }
}
