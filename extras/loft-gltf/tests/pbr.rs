use loft_gltf::{AlphaMode, PbrMaterial, PbrVertex, load_pbr, load_pbr_bytes, write_glb};
use serde_json::{Value, json};
use std::{fs, mem};

const PANEL_POSITIONS: [[f32; 3]; 4] = [[0., 0., 0.], [2., 0., 0.], [0., 1., 0.], [2., 1., 0.]];
const PANEL_UV: [[f32; 2]; 4] = [[1., 0.], [0., 0.], [1., 1.], [0., 1.]];
const GLASS_POSITIONS: [[f32; 3]; 3] = [[0., 0., 1.], [2., 0., 1.], [0., 1., 1.]];
const GLASS_UV: [[f32; 2]; 3] = [[0., 1.], [0., 0.], [1., 1.]];
const NORMAL: [f32; 3] = [0., 0., 1.];
const GLASS_TANGENT: [f32; 4] = [0., 1., 0., 1.];
const PIXELS: [u8; 16] = [255, 0, 0, 255, 0, 255, 0, 128, 0, 0, 255, 64, 255, 255, 255, 0];

fn fixture() -> (Value, Vec<u8>) {
    let mut bin = Vec::new();
    for (position, uv) in PANEL_POSITIONS.into_iter().zip(PANEL_UV) {
        bin.extend(position.into_iter().flat_map(f32::to_le_bytes));
        for c in uv {
            bin.extend(((c * f32::from(u16::MAX)) as u16).to_le_bytes());
        }
    }
    let panel_index_offset = bin.len();
    bin.extend([0u16, 1, 2, 2, 1, 3].into_iter().flat_map(u16::to_le_bytes));
    let glass_offset = bin.len();
    for (position, uv) in GLASS_POSITIONS.into_iter().zip(GLASS_UV) {
        bin.extend(position.into_iter().chain(NORMAL).chain(uv).chain(GLASS_TANGENT).flat_map(f32::to_le_bytes));
    }
    let image_offset = bin.len();
    let mut encoder = png::Encoder::new(&mut bin, 2, 2);
    encoder.set_color(png::ColorType::Indexed);
    encoder.set_depth(png::BitDepth::Eight);
    encoder.set_palette(vec![255, 0, 0, 0, 255, 0, 0, 0, 255, 255, 255, 255]);
    encoder.set_trns(vec![255, 128, 64, 0]);
    let mut writer = encoder.write_header().unwrap();
    writer.write_image_data(&[0, 1, 2, 3]).unwrap();
    writer.finish().unwrap();

    let quat = std::f32::consts::FRAC_1_SQRT_2;
    let doc = json!({
        "asset": {"version": "2.0"},
        "extensionsUsed": ["KHR_materials_clearcoat", "KHR_materials_transmission", "KHR_materials_ior"],
        "extensionsRequired": ["KHR_materials_transmission"],
        "buffers": [{"byteLength": bin.len()}],
        "bufferViews": [
            {"buffer": 0, "byteLength": panel_index_offset, "byteStride": 16, "target": 34962},
            {"buffer": 0, "byteOffset": panel_index_offset, "byteLength": 12, "target": 34963},
            {"buffer": 0, "byteOffset": glass_offset, "byteLength": 144, "byteStride": 48, "target": 34962},
            {"buffer": 0, "byteOffset": image_offset, "byteLength": bin.len() - image_offset}
        ],
        "accessors": [
            {"bufferView": 0, "componentType": 5126, "count": 4, "type": "VEC3", "min": [0, 0, 0], "max": [2, 1, 0]},
            {"bufferView": 0, "byteOffset": 12, "componentType": 5123, "normalized": true, "count": 4, "type": "VEC2"},
            {"bufferView": 1, "componentType": 5123, "count": 6, "type": "SCALAR"},
            {"bufferView": 2, "componentType": 5126, "count": 3, "type": "VEC3", "min": [0, 0, 1], "max": [2, 1, 1]},
            {"bufferView": 2, "byteOffset": 12, "componentType": 5126, "count": 3, "type": "VEC3"},
            {"bufferView": 2, "byteOffset": 24, "componentType": 5126, "count": 3, "type": "VEC2"},
            {"bufferView": 2, "byteOffset": 32, "componentType": 5126, "count": 3, "type": "VEC4"}
        ],
        "meshes": [{"name": "Car", "primitives": [
            {"attributes": {"POSITION": 0, "TEXCOORD_0": 1}, "indices": 2, "material": 0},
            {"attributes": {"POSITION": 3, "NORMAL": 4, "TEXCOORD_0": 5, "TANGENT": 6}, "material": 1}
        ]}],
        "materials": [
            {
                "name": "Paint",
                "pbrMetallicRoughness": {
                    "baseColorFactor": [0.75, 0.25, 0.5, 1.0],
                    "baseColorTexture": {"index": 1},
                    "metallicRoughnessTexture": {"index": 0},
                    "metallicFactor": 0.75,
                    "roughnessFactor": 0.25
                },
                "emissiveFactor": [0.125, 0.25, 0.5],
                "emissiveTexture": {"index": 0},
                "extensions": {"KHR_materials_clearcoat": {"clearcoatFactor": 0.75, "clearcoatRoughnessFactor": 0.125}}
            },
            {
                "name": "Glass",
                "alphaMode": "BLEND",
                "doubleSided": true,
                "normalTexture": {"index": 0},
                "pbrMetallicRoughness": {"baseColorFactor": [1.0, 1.0, 1.0, 0.5], "metallicFactor": 0.0, "roughnessFactor": 0.0625},
                "extensions": {"KHR_materials_transmission": {"transmissionFactor": 0.875}, "KHR_materials_ior": {"ior": 1.52}}
            }
        ],
        "textures": [{"source": 0}, {"source": 0}],
        "images": [{"bufferView": 3, "mimeType": "image/png"}],
        "nodes": [
            {"name": "Root", "translation": [10, 20, 30], "rotation": [0.0, 0.0, quat, quat], "scale": [2, 3, 4], "children": [1]},
            {"name": "Vehicle", "mesh": 0, "translation": [1, 2, 3], "scale": [1, 2, 1], "children": [2]},
            {"name": "Instance", "mesh": 0, "matrix": [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 1, -1, 1]},
            {"name": "Inactive", "mesh": 0}
        ],
        "scenes": [{"nodes": [3]}, {"nodes": [0]}],
        "scene": 1
    });
    (doc, bin)
}

fn assert_close<const N: usize>(actual: [f32; N], expected: [f32; N]) {
    for (a, b) in actual.into_iter().zip(expected) {
        assert!((a - b).abs() < 1e-6, "got {actual:?}, expected {expected:?}");
    }
}

#[test]
fn indexed_glb_paint_glass_and_world_transforms() {
    let (doc, bin) = fixture();
    let bytes = write_glb(&serde_json::to_vec(&doc).unwrap(), &bin).unwrap();
    let scene = load_pbr_bytes(&bytes, None).unwrap();
    assert_eq!(mem::size_of::<PbrVertex>(), 48);
    assert_eq!(mem::align_of::<PbrVertex>(), 16);
    assert_eq!(scene.meshes.len(), 1);
    let mesh = &scene.meshes[0];
    assert_eq!(mesh.name, "Car");
    assert_eq!(mesh.lo, [0., 0., 0.]);
    assert_eq!(mesh.hi, [2., 1., 1.]);
    let [panel, glass] = mesh.primitives.as_slice() else { panic!("expected panel and glass"); };
    let expected_panel: [PbrVertex; 4] = std::array::from_fn(|i| PbrVertex {
        position: PANEL_POSITIONS[i],
        normal: NORMAL,
        uv: PANEL_UV[i],
        tangent: [-1., 0., 0., -1.],
    });
    let expected_glass: [PbrVertex; 3] = std::array::from_fn(|i| PbrVertex {
        position: GLASS_POSITIONS[i],
        normal: NORMAL,
        uv: GLASS_UV[i],
        tangent: GLASS_TANGENT,
    });
    assert_eq!(panel.vertices.as_slice(), expected_panel.as_slice());
    assert_eq!(glass.vertices.as_slice(), expected_glass.as_slice());
    assert_eq!(panel.positions(), PANEL_POSITIONS);
    assert_eq!(panel.indices, [0, 1, 2, 2, 1, 3]);
    assert_eq!(glass.indices, [0, 1, 2]);
    assert_eq!((panel.material, panel.lo, panel.hi), (0, [0., 0., 0.], [2., 1., 0.]));
    assert_eq!((glass.material, glass.lo, glass.hi), (1, [0., 0., 1.], [2., 1., 1.]));
    let expected_bytes: Vec<u8> = [0f32, 0., 1., 0., 0., 1., 0., 1., 0., 1., 0., 1.]
        .into_iter().flat_map(f32::to_le_bytes).collect();
    assert_eq!(glass.vertices[0].to_bytes().as_slice(), expected_bytes.as_slice());
    assert_eq!(glass.vertex_bytes().as_slice(), &bin[76..220]);

    assert_eq!(scene.materials, [
        PbrMaterial {
            name: "Paint".into(),
            base_color: [0.75, 0.25, 0.5, 1.],
            roughness: 0.25,
            metallic: 0.75,
            clearcoat: 0.75,
            clearcoat_roughness: 0.125,
            transmission: 0.,
            ior: 1.5,
            emissive: [0.125, 0.25, 0.5],
            alpha_mode: AlphaMode::Opaque,
            alpha_cutoff: 0.5,
            double_sided: false,
            base_color_tex: Some(1),
            normal_tex: None,
            metallic_roughness_tex: Some(0),
            emissive_tex: Some(0),
        },
        PbrMaterial {
            name: "Glass".into(),
            base_color: [1., 1., 1., 0.5],
            roughness: 0.0625,
            metallic: 0.,
            clearcoat: 0.,
            clearcoat_roughness: 0.,
            transmission: 0.875,
            ior: 1.52,
            emissive: [0.; 3],
            alpha_mode: AlphaMode::Blend,
            alpha_cutoff: 0.5,
            double_sided: true,
            base_color_tex: None,
            normal_tex: Some(0),
            metallic_roughness_tex: None,
            emissive_tex: None,
        },
    ]);
    assert_eq!(scene.textures.len(), 2);
    for texture in &scene.textures {
        assert_eq!((texture.width, texture.height), (2, 2));
        assert_eq!(texture.rgba8, PIXELS);
    }

    let [root, vehicle, instance] = scene.nodes.as_slice() else { panic!("expected selected scene's nodes"); };
    assert_eq!((root.name.as_str(), root.mesh), ("Root", None));
    assert_eq!((vehicle.name.as_str(), vehicle.mesh), ("Vehicle", Some(0)));
    assert_eq!((instance.name.as_str(), instance.mesh), ("Instance", Some(0)));
    assert_close(root.transform, [0., 2., 0., 0., -3., 0., 0., 0., 0., 0., 4., 0., 10., 20., 30., 1.]);
    assert_close(vehicle.transform, [0., 2., 0., 0., -6., 0., 0., 0., 0., 0., 4., 0., 4., 22., 42., 1.]);
    assert_close(instance.transform, [0., 2., 0., 0., -6., 0., 0., 0., 0., 0., 4., 0., -2., 22., 38., 1.]);
}

#[test]
fn relative_gltf_png_and_degenerate_uv_frame() {
    let (mut doc, mut bin) = fixture();
    let image_offset = doc["bufferViews"][3]["byteOffset"].as_u64().unwrap() as usize;
    bin.truncate(image_offset);
    // Lift vertex 3 so the incident triangles of vertex 1 have different areas.
    bin[56..60].copy_from_slice(&2f32.to_le_bytes());
    doc["accessors"][0]["max"][2] = json!(2);
    doc["meshes"][0]["primitives"][0] = json!({"attributes": {"POSITION": 0}, "indices": 2});
    doc["buffers"][0] = json!({"uri": "mesh.bin", "byteLength": bin.len()});
    doc["bufferViews"].as_array_mut().unwrap().truncate(3);
    doc["images"][0] = json!({"uri": "paint%20panel.png"});
    doc["materials"][0]["alphaMode"] = json!("MASK");
    doc["materials"][0]["alphaCutoff"] = json!(0.25);

    let mut image = Vec::new();
    let mut encoder = png::Encoder::new(&mut image, 2, 2);
    encoder.set_color(png::ColorType::GrayscaleAlpha);
    encoder.set_depth(png::BitDepth::Sixteen);
    let mut writer = encoder.write_header().unwrap();
    writer.write_image_data(&[16, 255, 255, 255, 64, 3, 128, 4, 171, 6, 64, 7, 254, 8, 0, 9]).unwrap();
    writer.finish().unwrap();

    let dir = std::env::temp_dir().join(format!("loft-gltf-pbr-{}", std::process::id()));
    fs::create_dir(&dir).unwrap();
    let mesh_path = dir.join("mesh.bin");
    let png_path = dir.join("paint panel.png");
    let gltf_path = dir.join("car.gltf");
    fs::write(&mesh_path, bin).unwrap();
    fs::write(&png_path, image).unwrap();
    fs::write(&gltf_path, serde_json::to_vec(&doc).unwrap()).unwrap();
    let scene = load_pbr(&gltf_path);
    for path in [mesh_path, png_path, gltf_path] {
        fs::remove_file(path).unwrap();
    }
    fs::remove_dir(dir).unwrap();

    let scene = scene.unwrap();
    assert_eq!(scene.textures[1].rgba8, [16, 16, 16, 255, 64, 64, 64, 128, 171, 171, 171, 64, 254, 254, 254, 0]);
    assert_eq!(scene.materials[0].alpha_mode, AlphaMode::Mask);
    assert_eq!(scene.materials[0].alpha_cutoff.to_bits(), 0.25f32.to_bits());
    let panel = &scene.meshes[0].primitives[0];
    assert_eq!(panel.material, 2);
    assert_eq!(scene.materials.len(), 3);
    assert_eq!(scene.materials[panel.material].base_color, [1.; 4]);
    assert_eq!(panel.vertices[1].uv, [0.; 2]);
    assert_close(panel.vertices[1].normal, [-1. / 3., -2. / 3., 2. / 3.]);
    let inv_sqrt_5 = 5f32.sqrt().recip();
    assert_close(panel.vertices[1].tangent, [2. * inv_sqrt_5, -inv_sqrt_5, 0., 1.]);
}

#[test]
fn stage0_keeps_primitive_material_ranges_and_rejects_pbr_extensions() {
    use loft_check::source::Graph;
    use loft_gltf::{lower, words};
    use loft_ir::Code;
    use std::path::Path;

    let assets = Path::new(env!("CARGO_MANIFEST_DIR")).join("../../crates/loft-passes/tests/d1_assets");
    let import = |name: &str| {
        let graph = Graph::file(&assets.join(name), "").unwrap();
        let (mut modules, _) = graph.parsed().unwrap();
        lower(&graph, &mut modules)
    };
    let meshes = import("primitives.loft").unwrap();
    let [mesh] = meshes.as_slice() else { panic!("expected one named mesh") };
    assert_eq!(mesh.triangles.len(), 2);
    let packed = words(&meshes);
    let header = packed[7].to_bits() as usize;
    let materials = packed[header + 2].to_bits() as usize;
    assert_eq!(packed[materials].to_bits(), 2);
    for (row, end, color) in [(materials + 1, 1, [1., 0., 0.]), (materials + 7, 2, [0., 1., 0.])] {
        assert_eq!(packed[row].to_bits(), end);
        assert_eq!(packed[row + 1..row + 4], color);
    }

    assert!(load_pbr(&assets.join("clearcoat.gltf")).is_ok());
    let Err(diag) = import("clearcoat.loft") else { panic!("stage 0 accepted an extension") };
    assert_eq!(diag.code, Code::E602);
}
