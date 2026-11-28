use loft_ir::Code;
use loft_parse::ast::{ExprKind, FnDecl, GPU_HANDLE_PREFIX, Item, NumSuffix, ShaderStage, TyExpr};
use loft_parse::parse;

fn function(item: &Item) -> &FnDecl {
    let Item::Fn(f) = item else { panic!("expected a function, got {item:?}") };
    f
}

#[test]
fn compute_attributes_pad_workgroups_for_naga() {
    for (source, expected) in [
        ("@compute(8, 8, 1) pub fn main() {}", [8, 8, 1]),
        ("@compute(32) pub fn main() {}", [32, 1, 1]),
        ("@compute(32, 32)\npub fn main() {}", [32, 32, 1]),
        ("@compute(0x8, 8u, 1i,) pub fn main() {}", [8, 8, 1]),
    ] {
        let module = parse(0, source, &mut 0).unwrap();
        let f = function(&module.items[0]);
        assert_eq!(module.public.as_slice(), &[f.name.span]);
        assert!(!f.comptime && f.ret.is_none());
        assert_eq!(f.shader_stage().unwrap(), Some(ShaderStage::Compute(expected)));
        let [attr] = f.attrs.as_slice() else { panic!("expected one stage attribute") };
        assert_eq!(attr.name.name, "compute");
        assert_eq!(attr.args.len(), 3);
        for (axis, wanted) in attr.args.iter().zip(expected) {
            assert!(matches!(axis.kind, ExprKind::Num { value, float: false, suffix: NumSuffix::None, .. }
                if (1.0..=65535.0).contains(&value) && value.fract() == 0.0 && value as u32 == wanted));
        }
    }
}

#[test]
fn raster_stage_attributes_have_no_arguments() {
    for (name, stage) in [("vertex", ShaderStage::Vertex), ("fragment", ShaderStage::Fragment)] {
        let source = format!("@{name}\npub fn main(color: v4) -> v4 {{ color }}");
        let module = parse(0, &source, &mut 0).unwrap();
        let f = function(&module.items[0]);
        assert_eq!(module.public.as_slice(), &[f.name.span]);
        assert_eq!(f.shader_stage().unwrap(), Some(stage));
        assert_eq!(f.attrs[0].name.name, name);
        assert!(f.attrs[0].args.is_empty());
        assert!(f.ret.is_some());
    }
}

#[test]
fn entry_parameters_reuse_table_and_named_types() {
    let module = parse(0, "@compute(8) fn main(rows: Table<Row>, other: &Table<data::Row>, \
        color: Image2D<rgba16f>, output: StorageImage2D<rgba16f>, depth: Depth2D, \
        tex_sampler: Sampler, depth_sampler: ComparisonSampler, world: Tlas) {}", &mut 0).unwrap();
    let f = function(&module.items[0]);
    assert!(matches!(&f.params[0].ty, Some(TyExpr::Table(row)) if row.name == "Row"));
    assert!(matches!(&f.params[1].ty, Some(TyExpr::Table(row)) if row.name == "data::Row"));
    for (param, handle) in f.params[2..].iter().zip([
        "Image2D<rgba16f>", "StorageImage2D<rgba16f>", "Depth2D", "Sampler", "ComparisonSampler", "Tlas",
    ]) {
        assert!(matches!(&param.ty, Some(TyExpr::Name(n)) if n.name.strip_prefix(GPU_HANDLE_PREFIX) == Some(handle)));
    }
    let ordinary = parse(0, "fn ordinary(s: Sampler) -> Sampler { s }", &mut 0).unwrap();
    assert!(matches!(&function(&ordinary.items[0]).params[0].ty, Some(TyExpr::Name(n)) if n.name == "Sampler"));
}

#[test]
fn invalid_dimensions_and_conflicting_stages_are_rejected() {
    for args in ["", "0", "-1", "1.0", "1e0", "1m", "size", "(1)", "1 + 1", "1, 1, 1, 1", "65536", "65535, 65535, 65535", "33, 32"] {
        let source = format!("@compute({args}) fn main() {{}}");
        assert!(parse(0, &source, &mut 0).is_err(), "accepted {source}");
    }
    for source in [
        "@compute(8) @compute(8) fn main() {}",
        "@compute(8)\n@fragment fn main() {}",
        "@vertex @fragment fn main() {}",
    ] {
        let error = parse(0, source, &mut 0).unwrap_err();
        assert_eq!(error.code, Code::E003);
        assert_eq!(error.notes.len(), 1);
    }
    for source in ["@vertex(1) fn main() {}", "@fragment const color = 1", "@compute(1); fn main() {}"] {
        assert!(parse(0, source, &mut 0).is_err(), "accepted {source}");
    }
}
