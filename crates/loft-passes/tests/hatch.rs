//! An image law adds exactly one module and one pass, and leaves every other module's text alone.
use loft_passes::program::Program;
use std::path::Path;

fn compiled(path: &str) -> Program {
    let root = Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let src = loft_passes::source::Graph::file(&root.join(path), "").unwrap();
    loft_passes::compile(&src, &[]).unwrap_or_else(|d| panic!("{}", d.render(&src))).0
}

/// Catches an image law that perturbs the stock frame (a renamed module, a changed present template) or that
/// lowers to more than one module or pass, which would break the "scenes without it are byte-identical" promise.
#[test]
fn hatch_capsules_is_capsules_plus_one_pass() {
    let base = compiled("stdlib/engines/capsules.loft");
    let hatch = compiled("scenes/styles/hatch_capsules.loft");
    assert_eq!(hatch.modules.len(), base.modules.len() + 1);
    assert_eq!(hatch.passes.len(), base.passes.len() + 1);
    for module in &base.modules {
        let same = hatch.module_named(&module.name).map(|i| &hatch.modules[i].wgsl);
        assert_eq!(same, Some(&module.wgsl), "module `{}` changed", module.name);
    }
}
