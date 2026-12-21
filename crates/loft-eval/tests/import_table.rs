use loft_check::{Prog, check, source::Graph};
use loft_eval::eval::{Eval, RowVal};
use loft_ir::Span;
use loft_parse::ast::Item;
use std::{fs, path::PathBuf, sync::atomic::{AtomicU64, Ordering}};

struct TempDir(PathBuf);
impl TempDir {
    fn new() -> Self {
        static SEQ: AtomicU64 = AtomicU64::new(0);
        let dir = std::env::temp_dir().join(format!("loft_imp_{}_{}", std::process::id(), SEQ.fetch_add(1, Ordering::Relaxed)));
        fs::create_dir_all(&dir).unwrap();
        Self(dir)
    }
}
impl Drop for TempDir {
    fn drop(&mut self) { let _ = fs::remove_dir_all(&self.0); }
}

fn eval_import(loft_src: &str, kind_name: &str, bytes: &[u8]) -> loft_ir::Res<Vec<Vec<RowVal>>> {
    let dir = TempDir::new();
    let scene = dir.0.join("scene.loft");
    fs::write(&scene, loft_src).unwrap();
    fs::write(dir.0.join("t.bin"), bytes).unwrap();
    let graph = Graph::file(&scene, "").unwrap();
    let (modules, _next) = graph.parsed().unwrap();
    let p = Prog::index(&modules).unwrap();
    let mut types = vec![];
    check::check(&p, &mut types).unwrap();
    let build_fn = modules.iter().flat_map(|m| &m.items).find_map(|i| if let Item::Build(f) = i { Some(f) } else { None }).unwrap();
    let mut ev = Eval::<f32>::new(&p, &types, vec![vec![]; p.kind_order.len()], &[]);
    ev.source = Some(&graph);
    ev.call_fn(build_fn, vec![], Span::NONE)?;
    Ok(ev.tables.swap_remove(p.kind_index(kind_name)))
}

#[test]
fn rejects_corrupt_sample_tables_and_preserves_sparse_defaults() {
    let src_k = "kind K @World (x: f, y: v3 = [1, 2, 3]) {}\nbuild { import_table(\"t.bin\", K, 0u) }";
    let src_q = "kind Q @World (q: f, y: v3 = [1, 2, 3]) {}\nbuild { import_table(\"t.bin\", Q, 0u) }";
    let mut bytes = b"LOFTTAB1\x01\0\0\0\x02\0\x01x\x01\x01y\x03\x01".to_vec();
    bytes.extend_from_slice(&(-0.0f32).to_le_bytes());

    let rows = eval_import(src_k, "K", &bytes).unwrap();
    assert!(matches!(rows[0].as_slice(), [RowVal::F(x), RowVal::V(y)] if x.is_sign_negative() && y == &[1.0, 2.0, 3.0]));
    assert!(eval_import(src_k, "K", &bytes[..bytes.len() - 1]).unwrap_err().msg.contains("truncated"));
    assert!(eval_import(src_q, "Q", &bytes).unwrap_err().msg.contains("layout"));
    bytes[0] = 0;
    assert!(eval_import(src_k, "K", &bytes).unwrap_err().msg.contains("magic"));
}
