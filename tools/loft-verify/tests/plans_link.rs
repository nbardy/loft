//! P10 (metaengine §6): the shared plan reader refuses nothing that the corpus builds. Every gate scene, and the
//! stock engines that scenes select by suffix, lowers to a bundle that `link` accepts, with no device.
use loft_passes::source::Graph;
use std::path::Path;

fn links(label: &str, src: &Graph, set: &[(String, f64)]) {
    let (program, _, _) = loft_passes::compile(src, set).unwrap_or_else(|d| panic!("{label}: {}", d.render(src)));
    let plan = loft_cli::native::plan(&program, (1280, 800)).unwrap_or_else(|e| panic!("{label} is refused: {e}"));
    assert!(plan.contains("pass "), "{label}: a plan with no passes");
}

#[test]
fn every_corpus_bundle_links() {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let gates: serde_json::Value = serde_json::from_slice(&std::fs::read(root.join("engines/gates.json")).unwrap()).unwrap();
    for scene in gates["scenes"].as_array().unwrap() {
        let file = scene["file"].as_str().unwrap();
        let set: Vec<_> = scene["set"].as_object().unwrap().iter().map(|(k, v)| (k.clone(), v.as_f64().unwrap())).collect();
        links(&format!("{file} {set:?}"), &Graph::file(&root.join(file), "").unwrap(), &set);
    }
    for engine in ["reference", "woodblock", "spectral_caustic"] {
        let suffix = format!("use stdlib::engines::{engine}");
        links(engine, &Graph::file(&root.join("scenes/lipschitz_bound_mutant.loft"), &suffix).unwrap(), &[]);
    }
}
