use loft_gltf::{
    IndirectDrawArgsGpu, InstanceRowGpu, InstancedMeshPack, MeshProtoGpu, PbrMesh, PbrNode, PbrPrimitive, PbrScene,
    PbrVertex, pbr_pack::IDENTITY_MAT4,
};
use std::mem::offset_of;

fn vertices() -> [PbrVertex; 3] {
    [[-2., 3., 7.], [4., 3., 7.], [1., 7., 7.]].map(|position| PbrVertex {
        position,
        normal: [0., 0., 1.],
        uv: [0.25, 0.75],
        tangent: [1., 0., 0., 1.],
    })
}

fn words(bytes: &[u8]) -> Vec<u32> {
    let (words, tail) = bytes.as_chunks::<4>();
    assert!(tail.is_empty());
    words.iter().copied().map(u32::from_le_bytes).collect()
}

#[test]
fn gpu_rows_and_local_bounds() {
    assert_eq!(
        (size_of::<MeshProtoGpu>(), size_of::<InstanceRowGpu>(), size_of::<IndirectDrawArgsGpu>()),
        (48, 144, 20)
    );
    assert_eq!(offset_of!(MeshProtoGpu, local_sphere), 24);
    assert_eq!(offset_of!(InstanceRowGpu, proto_id), 128);
    assert_eq!(offset_of!(IndirectDrawArgsGpu, base_vertex), 12);
    let mut pack = InstancedMeshPack::new();
    let v = vertices();
    pack.add_prototype(&v, &[0, 1, 2], None, None, 9);
    let p = words(&pack.protos_bytes());
    assert_eq!(&p[..6], &[0, 3, 0, 3, 0, 3]);
    assert_eq!(&p[6..9], &[1.0f32, 5., 7.].map(f32::to_bits));
    let expected = 13f64.sqrt();
    let r = f64::from(f32::from_bits(p[9]));
    assert!(r >= expected && r - expected < 1e-6);
    assert_eq!(&p[10..], &[0, 9]);
    assert_eq!(pack.vertices_bytes(), v.each_ref().map(PbrVertex::to_bytes).concat());
}

#[test]
fn repeated_mesh_nodes_share_primitives_and_blas_inputs() {
    let v = vertices();
    let p =
        PbrPrimitive { vertices: v.to_vec(), indices: vec![2, 1, 0], material: 0, lo: [-2., 3., 7.], hi: [4., 7., 7.] };
    let mesh = PbrMesh { name: String::new(), lo: p.lo, hi: p.hi, primitives: vec![p.clone(), p] };
    let nodes = [Some(0), None, Some(0)]
        .into_iter()
        .enumerate()
        .map(|(i, mesh)| {
            let mut transform = *IDENTITY_MAT4.as_flattened().first_chunk::<16>().unwrap();
            transform[12] = i as f32;
            PbrNode { name: i.to_string(), mesh, transform }
        })
        .collect();
    let scene = PbrScene { meshes: vec![mesh], nodes, materials: vec![], textures: vec![] };
    let mut pack = InstancedMeshPack::new();
    assert_eq!(pack.add_scene_prototypes(&scene), [0, 1, 0, 1]);
    assert_eq!(pack.protos_bytes().len(), 96);
    assert_eq!(pack.vertices_bytes().len(), 6 * 48);
    for id in [0, 1] {
        let (positions, indices) = pack.triangles(id);
        assert_eq!(positions, &v.map(|v| v.position));
        assert_eq!(indices, [2, 1, 0]);
    }
}

#[test]
fn previous_transform_changes_only_at_frame_boundary() {
    let mut pack = InstancedMeshPack::new();
    let proto = pack.add_prototype(&vertices(), &[0, 1, 2], None, None, 7);
    let mut model = IDENTITY_MAT4;
    model[3][0] = 4.;
    let id = pack.push_instance(proto, model, 17, 3);
    let initial = words(&pack.instances_bytes());
    assert_eq!(&initial[..16], &initial[16..32]);
    model[3][0] = 9.;
    pack.set_instance_transform(id, model);
    pack.begin_frame();
    for x in [11., 13.] {
        model[3][0] = x;
        pack.set_instance_transform(id, model);
        let row = words(&pack.instances_bytes());
        assert_eq!((row[12], row[28]), (x.to_bits(), 9f32.to_bits()));
        assert_eq!(&row[32..], &[proto, 17, 3, 0]);
    }
}

#[test]
fn buckets_use_local_indices_and_reuse_missing_lods() {
    let mut pack = InstancedMeshPack::new();
    pack.add_prototype(&vertices(), &[0, 1, 2], Some(&[2, 1, 0]), None, 0);
    pack.add_prototype(&vertices(), &[1, 2, 0], None, Some(&[]), 0);
    assert_eq!(words(&pack.indices_bytes()), [0, 1, 2, 2, 1, 0, 1, 2, 0]);
    assert_eq!(pack.triangles(1).1, [1, 2, 0]);
    let expected =
        [[3, 0, 0, 0, 0], [3, 0, 3, 0, 0], [3, 0, 3, 0, 0], [3, 0, 6, 3, 0], [3, 0, 6, 3, 0], [0, 0, 9, 3, 0]];
    assert_eq!(words(&pack.indirect_buckets_bytes()), expected.as_flattened());
    assert_eq!(
        pack.indirect_buckets()[3],
        IndirectDrawArgsGpu { index_count: 3, instance_count: 0, first_index: 6, base_vertex: 3, first_instance: 0 }
    );
}
