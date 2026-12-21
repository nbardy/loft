//! Set LOFT_SEED_CATALOG to an exported seeds.jsonl. This checks source
//! compatibility only. Scheduling, bounds derivation and renders are separate.
use loft_passes::source::Graph;
use std::{fs, path::Path};

#[test]
#[ignore = "requires LOFT_SEED_CATALOG"]
fn catalog_front_end() {
    let catalog = fs::read_to_string(std::env::var_os("LOFT_SEED_CATALOG").unwrap()).unwrap();
    // Keep the compiler's stdlib even when the catalog lives in another checkout.
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..").canonicalize().unwrap();
    let stage = tempfile::tempdir_in(&root).unwrap();
    let mut failures = Vec::new();
    let mut count = 0;
    for (i, line) in catalog.lines().enumerate() {
        let row: serde_json::Value = serde_json::from_str(line).unwrap();
        let dir = stage.path().join(i.to_string());
        fs::create_dir(&dir).unwrap();
        for (name, value) in row["siblings"].as_object().unwrap() {
            assert_eq!(Path::new(name).file_name().unwrap(), name.as_str());
            fs::write(dir.join(name), value.as_str().unwrap()).unwrap();
        }
        let entry = row["entry"].as_str().unwrap();
        assert_eq!(Path::new(entry).file_name().unwrap(), entry);
        let path = dir.join(entry);
        fs::write(&path, row["code"].as_str().unwrap()).unwrap();
        let graph = Graph::file(&path, "").unwrap();
        if let Err(error) = loft_passes::front(&graph) {
            failures.push(format!("{} {} {}", row["environment"], row["split"], error.render(&graph)));
        }
        count += 1;
    }
    assert!(count > 0);
    eprintln!("{} of {count} passed the front end", count - failures.len());
    assert!(failures.is_empty(), "{}", failures.join("\n"));
}
