use loft_check::{
    Prog,
    check::check,
    defaults,
    source::{Graph, Provider},
};
use loft_eval::{
    eval::{Eval, Val},
    lip::Iv,
};
use loft_ir::{Code, Span};
use loft_parse::ast::{Item, Module, ScheduleDecl};
use std::{
    collections::HashMap,
    io,
    path::{Path, PathBuf},
};

fn parse_and_check(src: &str) -> (Vec<Module>, Vec<loft_parse::ast::Ty>) {
    let mut next = 0u32;
    let modules = vec![loft_parse::parse(0, src, &mut next).expect("parse")];
    let p = Prog::index(&modules).expect("index");
    let mut types = vec![];
    check(&p, &mut types).expect("check");
    (modules, types)
}

fn check_err(src: &str) -> Code {
    let mut next = 0u32;
    let modules = vec![loft_parse::parse(0, src, &mut next).expect("parse")];
    let p = Prog::index(&modules).expect("index");
    let mut types = vec![];
    check(&p, &mut types).err().expect("expected check error").code
}

#[test]
fn const_and_mutable_arrays_eval_and_lip() {
    let src = r#"
const PALETTE: [f; 4] = [0.1, 0.4, 0.7, 1.0]
const BIG: [u; 6] = [1u, 32u, 136u, 14u, 1u, 1u]

fn pick_palette() -> f {
  PALETTE[2]
}

fn pick_big() -> u {
  BIG[4]
}

fn mutate_local() -> f {
  var arr: [f; 3] = [1.0, 2.0, 3.0]
  arr[1] = 9.0
  arr[0] + arr[1] + arr[2]
}
"#;
    let (modules, types) = parse_and_check(src);
    let p = Prog::index(&modules).expect("index");

    let mut ev = Eval::<f32>::new(&p, &types, vec![], &[]);
    let Val::S(c) = ev.call_fn(p.fns["pick_palette"], vec![], Span::NONE).expect("pick_palette") else {
        panic!("expected f32");
    };
    assert!((c - 0.7).abs() < 1e-6);

    let Val::U(b) = ev.call_fn(p.fns["pick_big"], vec![], Span::NONE).expect("pick_big") else {
        panic!("expected u32");
    };
    assert_eq!(b, 1u32);

    let Val::S(m) = ev.call_fn(p.fns["mutate_local"], vec![], Span::NONE).expect("mutate_local") else {
        panic!("expected f32");
    };
    assert!((m - 13.0).abs() < 1e-6);

    let mut iv_ev = Eval::<Iv>::new(&p, &types, vec![], &[]);
    let Val::S(iv) = iv_ev.call_fn(p.fns["pick_palette"], vec![], Span::NONE).expect("iv pick_palette") else {
        panic!("expected Iv");
    };
    assert!((iv.lo - 0.7).abs() < 1e-6 && (iv.hi - 0.7).abs() < 1e-6 && iv.l == 0.0);
}

#[test]
fn const_array_indexing_in_schedule_meta() {
    let src = r#"
const ENABLED: [bool; 3] = [true, false, true]
target A: rgba16f view
target B: rgba16f view

schedule Main {
  build for i in 0..3 {
    build if ENABLED[i] {
      pass stage reads [A] writes [B] {
        dispatch(cs, B)
      }
    }
  }
  pass present reads [B] writes [Swapchain] {
    draw(vs, fs)
  }
}
"#;
    let mut next = 0u32;
    let mut modules = vec![loft_parse::parse(0, src, &mut next).expect("parse")];
    defaults::schedule(&mut modules, &mut next, None, &[]).expect("expand schedule");
    let sched = modules[0]
        .items
        .iter()
        .find_map(|i| if let Item::Schedule(s) = i { Some(s) } else { None })
        .expect("schedule");
    let labels: Vec<&str> = sched.passes.iter().map(|p| p.label.name.as_str()).collect();
    assert_eq!(labels, vec!["stage__0", "stage__2", "present"]);
}

#[test]
fn grouped_param_struct_slots_overrides_and_validation() {
    let src = r#"
struct LookCfg {
  exposure: f in 0.0..2.0 = 0.0,
  contrast: f = 1.0,
  tint: rgb = vec3f(1.0, 1.0, 1.0),
}
param look: LookCfg = LookCfg { exposure: 0.15, contrast: 1.18 }

fn get_exposure() -> f {
  look.exposure
}
"#;
    let (modules, types) = parse_and_check(src);
    let p = Prog::index(&modules).expect("index");
    let slots = p.param_slots();
    assert_eq!(slots.len(), 3);
    assert_eq!(slots[0].full_name, "look.exposure");
    assert_eq!(slots[0].slot, 3);
    assert!(slots[0].range.is_some());
    assert!(slots[1].range.is_none());
    assert_eq!(slots[0].width, 1);
    assert_eq!(slots[2].full_name, "look.tint");
    assert_eq!(slots[2].width, 3);
    assert_eq!(p.param_slot("look.contrast"), Some(4));
    assert_eq!(p.struct_param_field("look", "exposure"), Some((3, 1)));
    assert_eq!(p.struct_param_slots("look"), Some(("LookCfg", vec![(3, 1), (4, 1), (5, 3)])));

    let overrides = vec![("look.exposure".to_owned(), 0.75)];
    let mut ev = Eval::<f32>::new(&p, &types, vec![], &overrides);
    let Val::S(val) = ev.call_fn(p.fns["get_exposure"], vec![], Span::NONE).expect("eval") else {
        panic!("expected f32");
    };
    assert!((val - 0.75).abs() < 1e-6);

    let bad = r#"
struct BadCfg {
  count: u = 1u,
}
param bad: BadCfg = BadCfg { count: 2u }
"#;
    assert_eq!(check_err(bad), Code::E003);
}

#[test]
fn dir_and_norm_space_ctors_normalize() {
    let src = r#"
fn make_dir() -> d3@World {
  d3(3.0, 4.0, 0.0)@World
}
fn make_norm() -> n3@World {
  n3(0.0, 5.0, 0.0)@World
}
"#;
    let (modules, types) = parse_and_check(src);
    let p = Prog::index(&modules).expect("index");
    let mut ev = Eval::<f32>::new(&p, &types, vec![], &[]);
    let Val::V(d, _) = ev.call_fn(p.fns["make_dir"], vec![], Span::NONE).expect("make_dir") else {
        panic!("expected vec");
    };
    assert!((d[0] - 0.6).abs() < 1e-6 && (d[1] - 0.8).abs() < 1e-6 && d[2].abs() < 1e-6);

    let Val::V(n, _) = ev.call_fn(p.fns["make_norm"], vec![], Span::NONE).expect("make_norm") else {
        panic!("expected vec");
    };
    assert!(n[0].abs() < 1e-6 && (n[1] - 1.0).abs() < 1e-6 && n[2].abs() < 1e-6);
}

#[test]
fn named_args_on_gpu_fn() {
    let src = r#"
fn sub_pair(a: f, b: f) -> f = a - b
fn test_call() -> f = sub_pair(b: 2.0, a: 10.0)
"#;
    let (modules, types) = parse_and_check(src);
    let p = Prog::index(&modules).expect("index");
    let mut ev = Eval::<f32>::new(&p, &types, vec![], &[]);
    let Val::S(v) = ev.call_fn(p.fns["test_call"], vec![], Span::NONE).expect("test_call") else {
        panic!("expected f32");
    };
    assert!((v - 8.0).abs() < 1e-6);
}

#[test]
fn with_normal_evaluates_inner_lobe_with_normalized_n2() {
    let src = r#"
@lobe
fn echo_normal(n: v3, v: v3, l: v3) -> v4 {
  vec4f(n.x, n.y, n.z, 0.0)
}
fn probe(n2: v3, n: v3, v: v3, l: v3) -> v3 {
  eval_bsdf(with_normal(n2, echo_normal()), n, v, l)
}
"#;
    let (modules, types) = parse_and_check(src);
    let p = Prog::index(&modules).expect("index");
    let mut ev = Eval::<f32>::new(&p, &types, vec![], &[]);
    let args = vec![
        Val::V(vec![0.0, 2.0, 0.0], 0.0),
        Val::V(vec![1.0, 0.0, 0.0], 0.0),
        Val::V(vec![0.0, 0.0, 1.0], 0.0),
        Val::V(vec![0.0, 0.0, 1.0], 0.0),
    ];
    let Val::V(rgb, _) = ev.call_fn(p.fns["probe"], args, Span::NONE).expect("probe") else {
        panic!("expected vec3");
    };
    assert!(rgb[0].abs() < 1e-6 && (rgb[1] - 1.0).abs() < 1e-6 && rgb[2].abs() < 1e-6);
}

struct MemProvider {
    files: HashMap<PathBuf, String>,
}

impl Provider for MemProvider {
    fn read(&self, path: &Path) -> io::Result<(PathBuf, String)> {
        self.files
            .get(path)
            .cloned()
            .map(|text| (path.to_path_buf(), text))
            .ok_or_else(|| io::Error::new(io::ErrorKind::NotFound, format!("missing {}", path.display())))
    }
}

#[test]
fn parameterized_schedule_no_duplicate_cull_and_disambiguates_repeat_calls() {
    let mut files = HashMap::new();
    files.insert(PathBuf::from("/ws/stdlib/core.loft"), String::new());
    files.insert(
        PathBuf::from("/ws/stdlib/engines/realtime.loft"),
        "target ColorHdr: rgba16f view\npub schedule Realtime {\n  pass cull reads [] writes [ColorHdr] { dispatch(cs, ColorHdr) }\n  pass present reads [ColorHdr] writes [Swapchain] { draw(vs, fs) }\n}\n".to_owned(),
    );
    files.insert(
        PathBuf::from("/ws/lib/passes.loft"),
        "pub schedule my_pipe(dst) {\n  pass cull reads [] writes [dst] { dispatch(cs, dst) }\n}\n\
         pub schedule blur(src, dst) {\n  pass blur_pass reads [src] writes [dst] { dispatch(bcs, dst) }\n}\n".to_owned(),
    );
    files.insert(
        PathBuf::from("/ws/scene.loft"),
        "use self::lib::passes::{my_pipe, blur}\n\
         target A: rgba16f view\ntarget B: rgba16f view\ntarget C: rgba16f view\n\
         schedule Main {\n  my_pipe(A)\n  blur(A, B)\n  blur(B, C)\n  pass present reads [C] writes [Swapchain] { draw(vs, fs) }\n}\n".to_owned(),
    );
    let graph = Graph::load(Path::new("/ws"), Path::new("scene.loft"), &MemProvider { files }, "");
    let (modules, _) = graph.parsed().expect("linked schedule");
    let sched: &ScheduleDecl = modules
        .iter()
        .flat_map(|m| &m.items)
        .find_map(|i| if let Item::Schedule(s) = i { Some(s) } else { None })
        .expect("schedule");
    let labels: Vec<&str> = sched.passes.iter().map(|p| p.label.name.as_str()).collect();
    assert_eq!(labels, vec!["cull", "blur_pass", "blur_pass__2", "present"]);
    assert!(!sched.implicit);
}

#[test]
fn fuse_block_checks_and_rejects_invalid_forms() {
    let ok = r#"
target Beauty: rgba16f view
fn grade(p: v4, e: f) -> v4 = p * e
fn halo_fn(p: v4, g: f) -> v4 = p * g
fn tone(p: v4, c: f) -> v4 = p * c

schedule Main {
  fuse tile -> Swapchain {
    let base = Beauty |> grade(1.0)
    let halo = base |> halo_fn(0.2)
    base + halo |> tone(1.2)
  }
}
"#;
    let (_modules, _types) = parse_and_check(ok);

    let dup_let = r#"
target Beauty: rgba16f view
schedule Main {
  fuse tile -> Swapchain {
    let base = Beauty |> grade(1.0)
    let base = base |> tone(1.0)
    base |> tone(1.0)
  }
}
"#;
    assert_eq!(check_err(dup_let), Code::E011);

    let empty = r#"
schedule Main {
  fuse {
  }
}
"#;
    assert_eq!(check_err(empty), Code::E520);

    let unbound_mid = r#"
target Beauty: rgba16f view
schedule Main {
  fuse tile -> Swapchain {
    Beauty |> grade(1.0)
    Beauty |> tone(1.0)
  }
}
"#;
    assert_eq!(check_err(unbound_mid), Code::E520);
}
