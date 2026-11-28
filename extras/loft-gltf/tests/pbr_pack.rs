use loft_gltf::pbr_pack::{
    IDENTITY_MAT4, PackedCorner, PackedDraw, PackedVertex, PbrScenePack, mat4_mul,
};
use loft_gltf::{
    AlphaMode, PbrMaterial, PbrMesh, PbrNode, PbrPrimitive, PbrScene, PbrTexture, PbrVertex,
};
use std::mem;

fn assert_close<const N: usize>(actual: [f32; N], expected: [f32; N]) {
    for (a, b) in actual.into_iter().zip(expected) {
        assert!((a - b).abs() < 1e-5, "got {actual:?}, expected {expected:?}");
    }
}

fn translate(tx: f32, ty: f32, tz: f32) -> [f32; 16] {
    [
        1.0, 0.0, 0.0, 0.0,
        0.0, 1.0, 0.0, 0.0,
        0.0, 0.0, 1.0, 0.0,
        tx, ty, tz, 1.0,
    ]
}

fn translate_mat4(tx: f32, ty: f32, tz: f32) -> [[f32; 4]; 4] {
    [
        [1.0, 0.0, 0.0, 0.0],
        [0.0, 1.0, 0.0, 0.0],
        [0.0, 0.0, 1.0, 0.0],
        [tx, ty, tz, 1.0],
    ]
}

fn unit_triangle(z: f32, material: usize) -> PbrPrimitive {
    let vertices = vec![
        PbrVertex {
            position: [0.0, 0.0, z],
            normal: [0.0, 0.0, 1.0],
            uv: [0.0, 0.0],
            tangent: [1.0, 0.0, 0.0, 1.0],
        },
        PbrVertex {
            position: [1.0, 0.0, z],
            normal: [0.0, 0.0, 1.0],
            uv: [1.0, 0.0],
            tangent: [1.0, 0.0, 0.0, 1.0],
        },
        PbrVertex {
            position: [0.0, 1.0, z],
            normal: [0.0, 0.0, 1.0],
            uv: [0.0, 1.0],
            tangent: [1.0, 0.0, 0.0, 1.0],
        },
    ];
    PbrPrimitive {
        vertices,
        indices: vec![0, 1, 2],
        material,
        lo: [0.0, 0.0, z],
        hi: [1.0, 1.0, z],
    }
}

fn make_material(name: &str, alpha_mode: AlphaMode, transmission: f32, tex: Option<usize>) -> PbrMaterial {
    PbrMaterial {
        name: name.into(),
        base_color: [0.8, 0.6, 0.4, 1.0],
        roughness: 0.35,
        metallic: 0.25,
        clearcoat: 0.5,
        clearcoat_roughness: 0.1,
        transmission,
        ior: 1.5,
        emissive: [0.1, 0.2, 0.3],
        alpha_mode,
        alpha_cutoff: 0.5,
        double_sided: false,
        base_color_tex: tex,
        normal_tex: None,
        metallic_roughness_tex: None,
        emissive_tex: None,
    }
}

#[test]
fn packed_row_sizes_match_raster_pbr_layout() {
    assert_eq!(mem::size_of::<PackedVertex>(), 48);
    assert_eq!(mem::size_of::<PackedCorner>(), 8);
    assert_eq!(mem::size_of::<PackedDraw>(), 192);
    assert_eq!(mem::size_of::<u32>(), 4);

    let src = PbrVertex {
        position: [1.0, 2.0, 3.0],
        normal: [0.0, 1.0, 0.0],
        uv: [0.25, 0.75],
        tangent: [1.0, 0.0, 0.0, -1.0],
    };
    let packed = PackedVertex::from_pbr(&src);
    assert_eq!(packed.to_bytes(), src.to_bytes());

    let corner = PackedCorner { vertex: 42, draw_index: 7 };
    let corner_bytes = corner.to_bytes();
    assert_eq!(u32::from_le_bytes([corner_bytes[0], corner_bytes[1], corner_bytes[2], corner_bytes[3]]), 42);
    assert_eq!(u32::from_le_bytes([corner_bytes[4], corner_bytes[5], corner_bytes[6], corner_bytes[7]]), 7);

    let draw = PackedDraw {
        model: IDENTITY_MAT4,
        prev_model: translate_mat4(5.0, 6.0, 7.0),
        base_color: [0.1, 0.2, 0.3, 0.4],
        pbr_params: [0.5, 0.6, 0.7, 0.8],
        emissive_flags: [1.0, 2.0, 3.0, 1.0],
        texel_base: 16,
        texel_width: 64,
        texel_height: 32,
        mip_count: 7,
    };
    let draw_bytes = draw.to_bytes();
    assert_eq!(draw_bytes.len(), 192);
    let read_u32 = |off: usize| -> u32 {
        u32::from_le_bytes([draw_bytes[off], draw_bytes[off + 1], draw_bytes[off + 2], draw_bytes[off + 3]])
    };
    let read_f32 = |off: usize| -> f32 { f32::from_bits(read_u32(off)) };
    // prev_model translation column sits at byte offset 64 + 48 = 112.
    assert_eq!(read_f32(112).to_bits(), 5.0f32.to_bits());
    assert_eq!(read_f32(116).to_bits(), 6.0f32.to_bits());
    assert_eq!(read_f32(120).to_bits(), 7.0f32.to_bits());
    // albedo descriptor sits at byte offset 176..192.
    assert_eq!(read_u32(176), 16);
    assert_eq!(read_u32(180), 64);
    assert_eq!(read_u32(184), 32);
    assert_eq!(read_u32(188), 7);
}

#[test]
fn opaque_and_transparent_corners_are_partitioned() {
    let mut masked_out = make_material("Clipped", AlphaMode::Mask, 0.0, None);
    masked_out.base_color[3] = 0.2;
    masked_out.alpha_cutoff = 0.5;

    let scene = PbrScene {
        meshes: vec![PbrMesh {
            name: "Mixed".into(),
            primitives: vec![
                unit_triangle(0.0, 0), // opaque
                unit_triangle(1.0, 1), // blend -> transparent
                unit_triangle(2.0, 2), // transmission -> transparent
                unit_triangle(3.0, 3), // mask below cutoff -> skipped
                unit_triangle(4.0, 4), // mask above cutoff -> opaque
            ],
            lo: [0.0, 0.0, 0.0],
            hi: [1.0, 1.0, 4.0],
        }],
        materials: vec![
            make_material("Stone", AlphaMode::Opaque, 0.0, None),
            make_material("Pane", AlphaMode::Blend, 0.0, None),
            make_material("Lens", AlphaMode::Opaque, 0.85, None),
            masked_out,
            make_material("Leaf", AlphaMode::Mask, 0.0, None),
        ],
        textures: Vec::new(),
        nodes: vec![
            PbrNode { name: "First".into(), mesh: Some(0), transform: translate(0.0, 0.0, 0.0) },
            PbrNode { name: "Second".into(), mesh: Some(0), transform: translate(10.0, 0.0, 0.0) },
        ],
    };

    let pack = PbrScenePack::pack_single(&scene).unwrap();
    // 4 kept primitives * 3 vertices uploaded once despite 2 instancing nodes.
    assert_eq!(pack.vertices.len(), 12);
    // 2 nodes * 4 kept primitives = 8 draws.
    assert_eq!(pack.draws.len(), 8);
    // 2 opaque primitives * 2 nodes * 3 corners = 12 opaque corners.
    assert_eq!(pack.opaque_corner_end, 12);
    // 2 transparent primitives * 2 nodes * 3 corners = 12 glass corners.
    assert_eq!(pack.glass_corner_end, 24);
    assert_eq!(pack.corners.len(), 24);

    let indexed = pack.to_instanced();
    assert_eq!(indexed.vertices_bytes(), pack.vertices_bytes());
    assert_eq!(indexed.indirect_buckets().len(), 12);
    assert_eq!(pack.triangle_blas_meshes().len(), 4);
    for (id, (positions, indices)) in pack.triangle_blas_meshes().enumerate() {
        assert_eq!(indexed.triangles(id as u32), (positions.as_slice(), indices));
        assert_eq!(pack.draw_prototype(id), Some(id));
        assert_eq!(pack.draw_prototype(id + 4), Some(id));
    }

    for corner in &pack.corners[..pack.opaque_corner_end as usize] {
        assert!(!pack.is_transparent(corner.draw_index as usize));
    }
    for corner in &pack.corners[pack.opaque_corner_end as usize..pack.glass_corner_end as usize] {
        assert!(pack.is_transparent(corner.draw_index as usize));
    }

    // Textureless scene keeps a 1-texel fallback so WebGPU bindings stay >= 4 bytes.
    assert_eq!(pack.albedo_texels, [0xFFFF_FFFF]);
    assert_eq!(pack.vertices_bytes().len(), pack.vertices.len() * 48);
    assert_eq!(pack.corners_bytes().len(), pack.corners.len() * 8);
    assert_eq!(pack.draws_bytes().len(), pack.draws.len() * 192);
    assert_eq!(pack.texels_bytes().len(), 4);
}

#[test]
fn mipmap_chain_generation_and_texel_offsets() {
    // 4x2 black/white checkerboard: linear average of 0.0 and 1.0 is 0.5 -> sRGB 188.
    let mut checker = Vec::with_capacity(4 * 2 * 4);
    for y in 0..2 {
        for x in 0..4 {
            let v = if (x + y) % 2 == 0 { 0u8 } else { 255u8 };
            checker.extend_from_slice(&[v, v, v, 255]);
        }
    }
    let solid_pixel = [128u8, 64, 200, 128];
    let mut solid = Vec::with_capacity(2 * 2 * 4);
    for _ in 0..4 {
        solid.extend_from_slice(&solid_pixel);
    }

    let scene = PbrScene {
        meshes: vec![PbrMesh {
            name: "Textured".into(),
            primitives: vec![
                unit_triangle(0.0, 0),
                unit_triangle(1.0, 1),
                unit_triangle(2.0, 2),
                unit_triangle(3.0, 3),
            ],
            lo: [0.0, 0.0, 0.0],
            hi: [1.0, 1.0, 3.0],
        }],
        materials: vec![
            make_material("CheckerA", AlphaMode::Opaque, 0.0, Some(0)),
            make_material("CheckerB", AlphaMode::Opaque, 0.0, Some(0)), // shares texture 0
            make_material("Solid", AlphaMode::Opaque, 0.0, Some(1)),
            make_material("FactorOnly", AlphaMode::Opaque, 0.0, None),
        ],
        textures: vec![
            PbrTexture { width: 4, height: 2, rgba8: checker },
            PbrTexture { width: 2, height: 2, rgba8: solid },
            // Unused texture (e.g. a normal map) should not consume albedo texel budget.
            PbrTexture { width: 4, height: 4, rgba8: vec![128; 4 * 4 * 4] },
        ],
        nodes: vec![PbrNode { name: "Panel".into(), mesh: Some(0), transform: translate(0.0, 0.0, 0.0) }],
    };

    let pack = PbrScenePack::pack_single(&scene).unwrap();
    // 4x2 -> 8 + 2 + 1 = 11 texels; 2x2 -> 4 + 1 = 5 texels; total = 16 texels.
    assert_eq!(pack.albedo_texels.len(), 16);

    let d0 = &pack.draws[0];
    assert_eq!((d0.texel_base, d0.texel_width, d0.texel_height, d0.mip_count), (0, 4, 2, 3));
    // Shared texture reuses exact texel range.
    let d1 = &pack.draws[1];
    assert_eq!((d1.texel_base, d1.texel_width, d1.texel_height, d1.mip_count), (0, 4, 2, 3));
    // Second texture starts right after the 11-texel mip chain.
    let d2 = &pack.draws[2];
    assert_eq!((d2.texel_base, d2.texel_width, d2.texel_height, d2.mip_count), (11, 2, 2, 2));
    // Factor-only material sets mip_count == 0.
    let d3 = &pack.draws[3];
    assert_eq!((d3.texel_base, d3.texel_width, d3.texel_height, d3.mip_count), (0, 0, 0, 0));

    // Check linear-light mip 1 and mip 2 of the checkerboard (indices 8, 9, 10).
    for &texel in &pack.albedo_texels[8..11] {
        assert_eq!(texel.to_le_bytes(), [188, 188, 188, 255]);
    }
    // Check mip 1 of the solid 2x2 texture (index 15).
    assert_eq!(pack.albedo_texels[15].to_le_bytes(), solid_pixel);
}

#[test]
fn frame_animation_updates_model_prev_model_bounds_and_flags() {
    let scene_a = PbrScene {
        meshes: vec![PbrMesh {
            name: "Ground".into(),
            primitives: vec![unit_triangle(0.0, 0)],
            lo: [0.0, 0.0, 0.0],
            hi: [1.0, 1.0, 0.0],
        }],
        materials: vec![make_material("WetSurface", AlphaMode::Opaque, 0.0, None)],
        textures: Vec::new(),
        nodes: vec![PbrNode { name: "Floor".into(), mesh: Some(0), transform: translate(-2.0, 0.0, 0.0) }],
    };

    let scene_b = PbrScene {
        meshes: vec![PbrMesh {
            name: "Prop".into(),
            primitives: vec![unit_triangle(0.0, 0)],
            lo: [0.0, 0.0, 0.0],
            hi: [1.0, 1.0, 0.0],
        }],
        materials: vec![make_material("DryMetal", AlphaMode::Opaque, 0.0, None)],
        textures: Vec::new(),
        nodes: vec![
            PbrNode { name: "Frame".into(), mesh: Some(0), transform: translate(0.0, 1.0, 0.0) },
            PbrNode { name: "Rotor".into(), mesh: Some(0), transform: translate(3.0, 2.0, 4.0) },
        ],
    };

    let mut pack = PbrScenePack::pack(&[scene_a, scene_b]).unwrap();
    assert_eq!(pack.named_nodes.get(&(0, "Floor".into())), Some(&vec![0]));
    assert_eq!(pack.named_nodes.get(&(1, "Frame".into())), Some(&vec![1]));
    assert_eq!(pack.named_nodes.get(&(1, "Rotor".into())), Some(&vec![2]));
    // World AABB spans [-2, 0, 0] to [4, 3, 4].
    assert_close(pack.bounds_min, [-2.0, 0.0, 0.0]);
    assert_close(pack.bounds_max, [4.0, 3.0, 4.0]);

    // Tag material flags via caller-supplied predicate.
    pack.set_material_flags(|name| u32::from(name.contains("Wet")));
    assert_eq!(pack.draws[0].emissive_flags[3].to_bits(), 1.0f32.to_bits());
    assert_eq!(pack.draws[1].emissive_flags[3].to_bits(), 0.0f32.to_bits());
    assert_eq!(pack.draws[2].emissive_flags[3].to_bits(), 0.0f32.to_bits());

    // Frame 1: move scene 1 by (+10, 0, 0), leaving prev_model at rest transforms.
    let rest_frame = pack.rest_transform(1).unwrap();
    let rest_rotor = pack.rest_transform(2).unwrap();
    let shift = translate_mat4(10.0, 0.0, 0.0);
    pack.begin_frame();
    pack.set_scene_transform(1, shift);
    assert_eq!(pack.draws[0].model, pack.draws[0].prev_model);
    assert_eq!(pack.draws[1].prev_model, rest_frame);
    assert_eq!(pack.draws[1].model, mat4_mul(shift, rest_frame));
    assert_eq!(pack.draws[2].prev_model, rest_rotor);
    assert_eq!(pack.draws[2].model, mat4_mul(shift, rest_rotor));

    // Frame 2: advance prev_model and override just the "Rotor" node.
    let frame1_rotor = pack.draws[2].model;
    let custom_rotor = translate_mat4(20.0, 5.0, -3.0);
    pack.begin_frame();
    pack.set_node_transform(1, "Rotor", custom_rotor);
    assert_eq!(pack.draws[2].prev_model, frame1_rotor);
    assert_eq!(pack.draws[2].model, custom_rotor);
    // Unchanged draws have prev_model == model after begin_frame.
    assert_eq!(pack.draws[1].prev_model, pack.draws[1].model);

    pack.recompute_bounds();
    assert_close(pack.bounds_min, [-2.0, 0.0, -3.0]);
    assert_close(pack.bounds_max, [21.0, 6.0, 0.0]);

    // The snapshot follows public draw edits as well as the transform setters.
    let mut shear = custom_rotor;
    shear[0][0] = -2.;
    shear[1][0] = 1.;
    shear[1][1] = 4.;
    pack.set_draw_transform(2, shear);
    pack.draws[2].model[3][0] = 30.;
    let spheres = pack.draw_bounding_spheres();
    assert_eq!(spheres.len(), 3);
    assert_close(spheres[2], [29.5, 7., -3., 2.5]);
    let indexed = pack.to_instanced();
    let instances = indexed.instances_bytes();
    let rows = instances.as_chunks::<144>().0;
    let draw = pack.draws[2].to_bytes();
    assert_eq!(rows.len(), 3);
    assert_eq!(&rows[2][..128], &draw[..128]);
    assert_eq!(pack.draw_prototype(2), Some(1));
    assert_eq!(u32::from_le_bytes(rows[2][128..132].try_into().unwrap()), 1);
    assert_eq!(u32::from_le_bytes(rows[2][132..136].try_into().unwrap()), 1);
}

#[test]
fn pbr_pack_source_has_no_domain_specific_words() {
    let source = include_str!("../src/pbr_pack.rs");
    let words: Vec<String> = source
        .split(|c: char| !c.is_ascii_alphanumeric() && c != '_')
        .filter(|w| !w.is_empty())
        .map(str::to_ascii_lowercase)
        .collect();
    let forbidden = [
        "car",
        "track",
        "vir",
        "wheel",
        "chassis",
        "asphalt",
        "vehicle",
        "woodblock_pigment",
        "spectral_dielectric",
        "creatureheader",
        "sun_sky",
    ];
    for word in forbidden {
        assert!(
            !words.iter().any(|token| token == word),
            "found domain-specific word {word:?} in extras/loft-gltf/src/pbr_pack.rs"
        );
    }
}
