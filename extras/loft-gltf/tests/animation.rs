use loft_gltf::{AnimatedScene, AnimationError, PbrScenePack, load_pbr_bytes, write_glb};
use serde_json::{Value, json};

fn fixture() -> (Value, Vec<u8>) {
    let mut bin = Vec::new();
    let mut views = Vec::new();
    let mut append = |bytes: Vec<u8>| {
        views.push(json!({"buffer":0,"byteOffset":bin.len(),"byteLength":bytes.len()}));
        bin.extend(bytes);
        bin.resize(bin.len().next_multiple_of(4), 0);
    };
    let floats = |values: &[f32]| values.iter().flat_map(|x| x.to_le_bytes()).collect();
    append(floats(&[3., 0., 0., 7., 0., 0., 3., 2., 0.]));
    append(vec![0u8; 12]);
    append([255, 0, 0, 0].repeat(3));
    append(floats(&[1., 0., 0., 0., 0., 1., 0., 0., 0., 0., 1., 0., -2., 0., 0., 1.]));
    append(floats(&[0., 1.]));
    append(floats(&[2., 0., 0., 4., 0., 0.]));
    append(floats(&[0., 0., 0., 1., 0., 0., 1., 0.]));
    append(vec![0]);
    append(floats(&[2., 0., 0.]));
    append(floats(&[0., 0., 1., 1., 1., 0.]));
    let doc = json!({
        "asset":{"version":"2.0"}, "buffers":[{"byteLength":bin.len()}], "bufferViews":views,
        "accessors":[
            {"bufferView":0,"componentType":5126,"type":"VEC3","count":3,"min":[3,0,0],"max":[7,2,0]},
            {"bufferView":1,"componentType":5121,"type":"VEC4","count":3},
            {"bufferView":2,"componentType":5121,"normalized":true,"type":"VEC4","count":3},
            {"bufferView":3,"componentType":5126,"type":"MAT4","count":1},
            {"bufferView":4,"componentType":5126,"type":"SCALAR","count":2,"min":[0],"max":[1]},
            {"bufferView":5,"componentType":5126,"type":"VEC3","count":2},
            {"bufferView":6,"componentType":5126,"type":"VEC4","count":2},
            {"componentType":5126,"type":"VEC3","count":3,"min":[0,0,0],"max":[2,0,0],
             "sparse":{"count":1,"indices":{"bufferView":7,"componentType":5121},"values":{"bufferView":8}}},
            {"bufferView":9,"componentType":5126,"type":"SCALAR","count":6}
        ],
        "meshes":[{"primitives":[{"attributes":{"POSITION":0,"JOINTS_0":1,"WEIGHTS_0":2},"targets":[{"POSITION":7}]}]}],
        "nodes":[
            {"translation":[0,3,0],"children":[1]},
            {"translation":[2,0,0]},
            {"mesh":0,"skin":0,"translation":[100,0,0]},
            {"mesh":0,"translation":[10,0,0],"weights":[0.25]}
        ],
        "scenes":[{"nodes":[0,2,3]}],
        "skins":[{"joints":[1],"inverseBindMatrices":3}],
        "animations":[{"name":"turn","samplers":[
            {"input":4,"output":5},{"input":4,"output":6},{"input":4,"output":8,"interpolation":"CUBICSPLINE"}
        ],"channels":[
            {"sampler":0,"target":{"node":1,"path":"translation"}},
            {"sampler":1,"target":{"node":1,"path":"rotation"}},
            {"sampler":2,"target":{"node":2,"path":"weights"}}
        ]}]
    });
    (doc, bin)
}
fn glb(doc: &Value, bin: &[u8]) -> Vec<u8> {
    write_glb(&serde_json::to_vec(doc).unwrap(), bin).unwrap()
}
fn check(actual: [f32; 3], expected: [f32; 3]) {
    for (a, b) in actual.into_iter().zip(expected) {
        assert!((a - b).abs() < 1e-5, "{actual:?} != {expected:?}");
    }
}

#[test]
fn absolute_sampling_morphs_before_world_skinning_and_preserves_instances() {
    let (doc, bin) = fixture();
    let bytes = glb(&doc, &bin);
    assert!(load_pbr_bytes(&bytes, None).is_err());
    let mut actor = AnimatedScene::from_bytes(&bytes, None).unwrap();
    assert_eq!(actor.clips().collect::<Vec<_>>(), [("turn", 1.)]);
    check(actor.rest().unwrap().meshes[0].primitives[0].vertices[0].position, [3., 3., 0.]);
    for (t, expected) in [(0.5, [3., 5., 0.]), (2., [1., 3., 0.]), (-1., [3., 3., 0.]), (0.5, [3., 5., 0.])] {
        let scene = actor.sample(0, t).unwrap();
        let p = &scene.meshes[0].primitives[0];
        check(p.vertices[0].position, expected);
        check(p.vertices[0].normal, [0., 0., 1.]);
        check(scene.meshes[1].primitives[0].vertices[0].position, [3.5, 0., 0.]);
        assert_eq!(scene.nodes[2].transform[12], 0.);
        assert_eq!(scene.nodes[3].transform[12], 10.);
        let pack = PbrScenePack::pack_single(scene).unwrap();
        assert_eq!(pack.vertices.len(), 6);
        if t == 0.5 {
            check(p.lo, [1., 4., 0.]);
            check(p.hi, [3., 8., 0.]);
        }
    }
    assert!(matches!(actor.sample(1, 0.), Err(AnimationError::UnknownClip(1))));
}

#[test]
fn step_clamps_at_keys_and_malformed_skin_or_clip_is_rejected() {
    let (mut doc, bin) = fixture();
    doc["animations"][0]["samplers"][0]["interpolation"] = json!("STEP");
    let mut actor = AnimatedScene::from_bytes(&glb(&doc, &bin), None).unwrap();
    check(actor.sample(0, 0.5).unwrap().meshes[0].primitives[0].vertices[0].position, [2., 5., 0.]);
    let mut bad = bin.clone();
    bad[36] = 1;
    assert!(matches!(AnimatedScene::from_bytes(&glb(&doc, &bad), None), Err(AnimationError::Invalid(_))));
    doc["animations"][0]["samplers"][0]["interpolation"] = json!("BOUNCE");
    assert!(matches!(AnimatedScene::from_bytes(&glb(&doc, &bin), None), Err(AnimationError::Unsupported(_))));
}
