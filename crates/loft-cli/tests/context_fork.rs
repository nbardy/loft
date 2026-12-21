use std::{fs, path::Path, process::{Command, Output}};

const ROOT: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/../..");
const GUIDE: &str = include_str!("../../../docs/context.md");

fn run(cwd: &Path, args: &[&str]) -> Output {
    Command::new(env!("CARGO_BIN_EXE_loft"))
        .current_dir(cwd)
        .args(args)
        .output()
        .unwrap()
}

fn stdout(output: Output) -> String {
    assert!(output.status.success(), "{}", String::from_utf8_lossy(&output.stderr));
    String::from_utf8(output.stdout).unwrap()
}

#[test]
fn context_is_compact_and_every_loft_fence_checks() {
    let root = Path::new(ROOT);
    let context = stdout(run(root, &["context"]));
    assert_eq!(context, stdout(run(root, &["context", "--section", "core"])));
    let words = context.split_whitespace().count();
    assert!(words <= 1800, "default core context has {words} words");
    assert!(context.starts_with("# Loft Core Spec (v2.1 + Execution v4)\n"));
    assert!(context.contains("loft spec [core|schedule|lighting|sdf|materials|audio|neural|cli]"));
    assert!(context.contains("loft context --section bandlimit|pbr|engines|styles|passes|geometry|sculpt|cull|motion|all"));
    assert!(context.contains("field_cinema"));
    assert!(context.contains("forward_film"));

    // Consumer-repo self-discovery: works from outside the Loft workspace!
    let outside = tempfile::tempdir().unwrap();
    let outside_core = stdout(run(outside.path(), &["context"]));
    assert_eq!(outside_core, context);
    let web = stdout(run(outside.path(), &["docs", "web"]));
    assert_eq!(web, stdout(run(outside.path(), &["spec", "schedule"])));
    assert_eq!(web, stdout(run(outside.path(), &["context", "--guide", "web"])));
    let bandlimit_guide = stdout(run(outside.path(), &["context", "--guide", "bandlimit"]));
    assert_eq!(bandlimit_guide, stdout(run(outside.path(), &["spec", "materials"])));
    let guide_list = stdout(run(outside.path(), &["context", "--guide", "list"]));
    assert!(guide_list.contains("materials"));
    assert!(guide_list.contains("schedule"));
    let engines = stdout(run(outside.path(), &["context", "--section", "engines"]));
    assert!(engines.contains("pub schedule field_cinema("));
    assert!(engines.contains("pub schedule forward_film("));
    assert!(engines.contains("pub schedule Realtime"));
    let bandlimit_sec = stdout(run(outside.path(), &["context", "--section", "bandlimit"]));
    assert!(bandlimit_sec.contains("pub fn bl_wave_gain("));
    assert!(bandlimit_sec.contains("pub fn mc_edge("));
    let builtins = context.lines().find_map(|line| line.strip_prefix("Builtins (always in scope, never imported): ")).unwrap();
    for name in ["held", "missed"] {
        assert!(builtins.split_whitespace().any(|word| word == name));
    }
    assert!(context.contains("Types: f32 u32 i32"));

    let all = stdout(run(root, &["context", "--section", "all"]));
    assert!(all.starts_with("# Loft Core Spec (v2.1 + Execution v4)\n"));
    assert!(all.contains("pub fn sphere[S](v:v3@S,r:f)->f\n"));
    assert!(all.contains("pub kind Sun@World(dir:d3@World,color:rgb)"));
    assert!(all.contains("pub schedule Realtime"));
    assert!(all.contains("pub schedule SpectralCaustic {type Radiance=v4; orbit("));
    // Pass calls keep their arguments; a bare `find_shadow_map` hid its required `size:`.
    assert!(all.contains("find_shadow_map(Casters,size:1024)"));
    // A schedule function is a signature. Its body once printed here without its parameters, WGSL fragments and all.
    assert!(all.contains("pub schedule tile_classify(vis,tile=8)\n"));
    assert!(!all.contains("core/classify.wgsl"));
    assert!(all.contains("# Hit.t is -1 on a miss and -2 on unresolved marches.\npub struct Hit"));
    // Lobes print at material-call arity; the declared n, v, l tail made models pass six arguments to ggx.
    assert!(all.contains("pub lobe ggx(albedo:rgb,rough:f,metal:f)\n"));
    assert!(all.contains("pub lobe lambert(albedo:rgb)\n"));
    assert!(all.contains("pub law step(w:Walker,dt:s) writes w.{"));

    let passes = stdout(run(root, &["context", "--section", "passes"]));
    assert!(passes.contains("pub schedule Realtime"));
    assert!(!passes.contains("pub fn sphere"));
    let pbr = stdout(run(root, &["context", "--section", "pbr"]));
    assert!(pbr.contains("pub lobe ggx_bump(albedo:rgb,rough:f,metal:f,tilt:rgb)\n"));
    assert!(pbr.contains("pub fn cloth_bump("));
    assert!(pbr.contains("pub fn bl_footprint_width("));
    assert!(pbr.contains("pub schedule pbr_pack_lighting("));
    let styles = stdout(run(root, &["context", "--section", "styles"]));
    assert!(styles.contains("pub fn cloth_bump("));
    let invalid = run(root, &["context", "--section", "unknown"]);
    assert_eq!(invalid.status.code(), Some(5));

    let scratch = tempfile::tempdir().unwrap();
    let scene = scratch.path().join("snippet.loft");
    let mut count = 0;
    for fence in GUIDE.split("\n```loft\n").skip(1) {
        let (snippet, _) = fence.split_once("\n```").expect("closing Loft fence");
        fs::write(&scene, snippet).unwrap();
        stdout(run(root, &["check", scene.to_str().unwrap()]));
        count += 1;
    }
    assert!(count > 0, "no Loft examples to check");
}

#[test]
fn docs_and_context_ship_the_spec_cards_and_aliases() {
    let outside = tempfile::tempdir().unwrap();
    let read = |args: &[&str]| stdout(run(outside.path(), args));
    let list = read(&["docs"]);
    assert_eq!(list, read(&["context", "--guide", "list"]));
    let root = Path::new(ROOT);
    for topic in ["core", "schedule", "lighting", "sdf", "materials", "audio", "neural", "cli"] {
        assert!(list.lines().any(|line| line.split_whitespace().next() == Some(topic)), "missing topic {topic}");
        let expected = fs::read_to_string(root.join(format!("docs/spec_cards/{topic}.md"))).unwrap();
        assert_eq!(read(&["spec", topic]), expected);
        assert_eq!(read(&["docs", topic]), expected);
        assert_eq!(read(&["context", "--guide", topic]), expected);
    }
    assert_eq!(read(&["context", "--guide", "textures"]), read(&["docs", "micro"]));
    assert_eq!(read(&["docs", "engines"]), read(&["spec", "schedule"]));
    assert_eq!(run(outside.path(), &["docs", "unknown"]).status.code(), Some(5));
}

#[test]
fn fork_is_editable_and_compiles_from_outside_the_workspace() {
    let root = Path::new(ROOT);
    let scratch = tempfile::tempdir().unwrap();
    let fork = scratch.path().join("my_engine.loft");
    let dest = fork.to_str().unwrap();
    let import = stdout(run(root, &["fork", "engines/realtime", dest]));
    assert_eq!(import.trim(), "use self::my_engine");
    let stock = fs::read_to_string(root.join("stdlib/engines/realtime.loft")).unwrap();
    assert_eq!(fs::read_to_string(&fork).unwrap(), stock);

    let edited = stock.replace("size: 1024", "size: 512");
    assert_ne!(edited, stock);
    fs::write(&fork, &edited).unwrap();
    stdout(run(scratch.path(), &["check", dest]));
    let scene = scratch.path().join("scene.loft");
    fs::write(&scene, format!("{import}
use stdlib::sdf::solid::{{sphere}}
use stdlib::materials::bsdf::{{lambert}}
kind Ball @World () {{
  trace(p) = sphere(p - [0, 0, 0]@World, 0.4)
  material(p, n) = lambert([0.4, 0.3, 0.2])
}}
build {{ emit Ball() }}
")).unwrap();
    stdout(run(scratch.path(), &["check", scene.to_str().unwrap()]));

    let clobber = run(root, &["fork", "stdlib/engines/realtime.loft", dest]);
    assert_eq!(clobber.status.code(), Some(5));
    assert_eq!(fs::read_to_string(&fork).unwrap(), edited);
    stdout(run(root, &["fork", "stdlib::engines::realtime", dest, "--force"]));
    assert_eq!(fs::read_to_string(&fork).unwrap(), stock);
}

#[test]
fn sibling_imports_keep_their_bindings_after_relocation() {
    let root = Path::new(ROOT);
    let scratch = tempfile::tempdir().unwrap();
    let dest = scratch.path().join("my_pipeline.loft");
    stdout(run(root, &["fork", "post/pipeline", dest.to_str().unwrap()]));
    let forked = fs::read_to_string(&dest).unwrap();
    assert!(!forked.contains("\nuse self::"), "expected all sibling imports rebased:\n{forked}");
    assert!(forked.contains("use stdlib::post::looks::{PostPipelineRow}"));
    assert!(forked.contains("use stdlib::post::lut3d::{Lut3dRow}"));
    assert!(forked.contains("use stdlib::post::lut::{lut3d_pass}"));
}
