use loft_passes::parse::ast::{Arg, Expr, ExprKind, Item, NumSuffix, Stmt, Ty};
use loft_passes::{
    compile,
    eval::{Eval, RowVal, Val},
    source::Graph,
};
use std::path::{Path, PathBuf};

fn root() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../..")
}

#[test]
fn high_contact_walkers_reverse_with_pinned_feet() {
    check_reversal(&["crab", "hexapod", "quadruped"]);
}

#[test]
fn tripod_reverses_with_pinned_feet() {
    check_reversal(&["tripod"]);
}

#[test]
fn biped_reverses_with_pinned_feet() {
    check_reversal(&["biped"]);
}

#[test]
fn heron_reverses_with_pinned_feet() {
    check_reversal(&["heron"]);
}

fn check_reversal(bodies: &[&str]) {
    for &body in bodies {
        let scene = root().join(format!("scenes/motion_bodies/{body}.loft"));
        let src = Graph::file(&scene, "").unwrap();
        let (mut modules, mut types) =
            loft_passes::front(&src).unwrap_or_else(|d| panic!("{}", d.render(&src)));
        let id = types.len() as u32;
        types.push(Ty::F32);
        for item in modules.iter_mut().flat_map(|m| &mut m.items) {
            let Item::Check(check) = item else { continue };
            if !["upright", "planted", "no_slide", "cadence", "margin_held"]
                .contains(&check.name.name.as_str())
            {
                continue;
            }
            let Some(Stmt::Return(Some(expr), _)) = check.body.stmts.last_mut() else {
                panic!("expected verdict")
            };
            let ExprKind::If {
                then, otherwise, ..
            } = &mut expr.kind
            else {
                panic!("expected conditional verdict")
            };
            for arm in [then, otherwise] {
                let ExprKind::Call { callee, args } = &mut arm.value.kind else {
                    panic!("expected verdict constructor")
                };
                let value = match callee.name.as_str() {
                    "held" => 1.0,
                    "missed" => 0.0,
                    name => panic!("unexpected verdict {name}"),
                };
                callee.name = "vec2".into();
                args.insert(
                    0,
                    Arg {
                        name: None,
                        value: Expr {
                            id,
                            span: arm.value.span,
                            kind: ExprKind::Num {
                                value,
                                suffix: NumSuffix::None,
                                text: value.to_string(),
                                float: true,
                            },
                        },
                    },
                );
            }
        }
        let p = loft_passes::Prog::index(&modules).unwrap();
        let table = p.kind_index("Walker");
        let column = |name| {
            p.kinds["Walker"]
                .row
                .iter()
                .position(|f| f.name.name == name)
                .unwrap()
        };
        let mut ev = Eval::<f32>::new(&p, &types, vec![vec![]; p.kind_order.len()], &[]);
        for item in modules.iter().flat_map(|m| &m.items) {
            if let Item::Build(init) = item {
                ev.call_fn(init, vec![], init.name.span).unwrap();
            }
        }
        let laws = ["step", "present", "audit"].map(|name| &p.laws[name].f);
        let checks = ["planted", "upright", "no_slide"].map(|name| p.checks[name]);
        let (mut forward, mut reverse) = (0.0f32, 0.0f32);
        let dt = 1.0 / 120.0;
        for tick in 0..=480 {
            ev.time = tick as f32 * dt;
            if tick != 0 {
                for law in laws {
                    ev.call_fn(law, vec![Val::Row(table, 0), Val::S(dt)], law.name.span)
                        .unwrap_or_else(|d| panic!("{}", d.render(&src)));
                }
            }
            for check in checks {
                let Val::V(result, _) = ev
                    .call_fn(check, vec![Val::Row(table, 0)], check.name.span)
                    .unwrap()
                else {
                    panic!("expected check result");
                };
                assert_eq!(
                    result[0], 1.0,
                    "{body} {} tick {tick}: {}",
                    check.name.name, result[1]
                );
            }
            let RowVal::F(vx) = ev.tables[table][0][column("vx")] else {
                panic!("expected scalar velocity")
            };
            if tick < 204 {
                forward = forward.max(vx);
            }
            if (204..384).contains(&tick) {
                reverse = reverse.min(vx);
            }
        }
        let state = &ev.tables[table][0];
        println!(
            "{body}: peak forward {forward:.4}, peak reverse {reverse:.4}, steps {:?}, CoP {:?}",
            state[column("steps")],
            state[column("low_margin")]
        );
        for name in ["cadence", "margin_held"] {
            let check = p.checks[name];
            println!(
                "{body} {name}: {:?}",
                ev.call_fn(check, vec![Val::Row(table, 0)], check.name.span)
                    .unwrap()
            );
        }
        assert!(
            forward > 0.05 && reverse < -0.05,
            "{body}: {forward} then {reverse}"
        );
    }
}

#[test]
fn dual_quaternion_skin_preserves_radius_and_inverts_rigid_motion() {
    let src = Graph::text(
        &root(),
        Path::new("queue8_skin.loft"),
        r#"
use stdlib::motion::lie::{dq_from_rt, dq_transform_point, q_from_axis_angle, q_id}
use stdlib::motion::skin::{dq_capsule_weight, dq_inv_apply, dq_inverse, dq_skin2_normal, dq_skin2_point}

build fn error() -> v4 {
  let p = [0.0, 0.20, 0.0]
  let q = q_from_axis_angle([1.0, 0.0, 0.0], 2.1816616rad)
  let pose = dq_from_rt(q, [0.3, -0.65, 0.15])
  let inverse = dq_inverse(pose.real, pose.dual)
  let moved = dq_transform_point(pose, p)
  let error = max(length(dq_transform_point(inverse, moved) - p), length(dq_inv_apply(pose.real, pose.dual, moved) - p))
  let middle = dq_skin2_point(p, q_id(), v4(0.0), q, v4(0.0), 0.5)
  let antipodal = dq_skin2_point(p, q_id(), v4(0.0), -q, v4(0.0), 0.5)
  let normal = dq_skin2_normal([0.0, 1.0, 0.0], q_id(), v4(0.0), -q, v4(0.0), 0.5)
  let capsule = dq_capsule_weight([0.5, 0.5, 0.0], v3(0.0), [1.0, 0.0, 0.0], 1m)
  [error, abs(length(middle) - 0.2), max(length(middle - antipodal), length(0.2 * normal - middle)), abs(capsule - 0.5)]
}
"#,
    );
    let (modules, types) =
        loft_passes::front(&src).unwrap_or_else(|d| panic!("{}", d.render(&src)));
    let prog = loft_passes::Prog::index(&modules).unwrap();
    let check = prog.fns["error"];
    let mut ev = Eval::<f32>::new(&prog, &types, vec![], &[]);
    let Val::V(error, _) = ev.call_fn(check, vec![], check.name.span).unwrap() else {
        panic!("expected residuals")
    };
    assert!(error.iter().all(|&error| error <= 1e-6), "{error:?}");
}

#[test]
fn coupled_springs_balance_force_at_peak_and_quarter_period() {
    let src = Graph::text(
        &root(),
        Path::new("coupled_springs.loft"),
        r#"
use stdlib::motion::springs::{coupled_response}

build fn error() -> v4 {
  let k = [6.0, -1.0, 7.0]
  let drag = [0.5, 1.0]
  let c = coupled_response([1.0, 0.0], 2.0, k, drag)
  let s = coupled_response([0.0, 1.0], 2.0, k, drag)
  # If x = c cos(2t) + s sin(2t), velocities are +2s then -2c.
  # Substitution in the original ODE catches a reversed phase lag.
  [2.0*c.x - c.y + s.x - 1.0, 3.0*c.y - c.x + 2.0*s.y,
   2.0*s.x - s.y - c.x, 3.0*s.y - s.x - 2.0*c.y]
}
"#,
    );
    let (modules, types) =
        loft_passes::front(&src).unwrap_or_else(|d| panic!("{}", d.render(&src)));
    let prog = loft_passes::Prog::index(&modules).unwrap();
    let check = prog.fns["error"];
    let mut ev = Eval::<f32>::new(&prog, &types, vec![], &[]);
    let Val::V(error, _) = ev.call_fn(check, vec![], check.name.span).unwrap() else {
        panic!("expected force residuals")
    };
    assert!(error.iter().all(|e| e.abs() < 1e-6), "{error:?}");
}

#[test]
fn released_skin_retains_velocity_and_untwists_without_losing_area() {
    let src = Graph::text(
        &root(),
        Path::new("released_skin.loft"),
        r#"
use stdlib::motion::springs::{spring_pulse}
use stdlib::motion::skin::{untwist_disc}

build fn error() -> v4 {
  # A quarter period under a unit equilibrium displacement gives (1,w).
  # Keeping that velocity through the next free quarter gives (1,-w).
  let w = 6.283185307
  let stop = spring_pulse(w*w, 0.25s, 1.0, 0.0, 0.25s)
  let free = spring_pulse(w*w, 0.25s, 1.0, 0.0, 0.5s)
  let drift = spring_pulse(2.0, 0.25s, 0.0, 0.0, 1s)
  let rest = spring_pulse(2.0, 0s, 1.0, 0.0, 1s)
  let p = [0.532, 0.416]
  let uv = untwist_disc(p, 0.56, 0.61rad)
  let back = untwist_disc(uv, 0.56, -0.61rad)
  let pin = untwist_disc([1.1, 0.0], 0.56, 0.61rad)
  let centre = untwist_disc([0.25, 0.0], 0.56, 1.570796327rad)
  # The shear varies fastest between the core and the pinned rim.
  let dx = [0.002, 0.0]
  let dy = [0.0, 0.002]
  let a = (untwist_disc(p+dx, 0.56, 0.61rad) - untwist_disc(p-dx, 0.56, 0.61rad)) / 0.004
  let b = (untwist_disc(p+dy, 0.56, 0.61rad) - untwist_disc(p-dy, 0.56, 0.61rad)) / 0.004
  [length(stop - [1.0, w]) + length(free - [1.0, -w]),
   length(drift - [0.4375, 0.5]) + length(rest),
   length(back - p) + length(pin - [1.1, 0.0]) + length(centre - [0.0, -0.25]),
   abs(a.x*b.y - a.y*b.x - 1.0)]
}
"#,
    );
    let (modules, types) =
        loft_passes::front(&src).unwrap_or_else(|d| panic!("{}", d.render(&src)));
    let prog = loft_passes::Prog::index(&modules).unwrap();
    let check = prog.fns["error"];
    let mut ev = Eval::<f32>::new(&prog, &types, vec![], &[]);
    let Val::V(error, _) = ev.call_fn(check, vec![], check.name.span).unwrap() else {
        panic!("expected residuals")
    };
    assert!(error[..3].iter().all(|&e| e <= 5e-6), "{error:?}");
    assert!(error[3] <= 2e-4, "area drift {error:?}");
}

#[test]
fn compressed_fold_exposes_a_lining_and_meets_the_next_fold_continuously() {
    let src = Graph::text(
        &root(),
        Path::new("overlap_fold.loft"),
        r#"
use stdlib::sdf::shape_detail::{overlap_fold}

build fn error() -> v4 {
  # Four samples along one outward normal must alternate solid and air.
  let bank = overlap_fold(0.45m, 0m, 1m, 1.0, 1.0)
  let air = overlap_fold(0.58m, 0m, 1m, 1.0, 1.0)
  let lip = overlap_fold(1.03m, 0m, 1m, 1.0, 1.0)
  let sky = overlap_fold(1.6m, 0m, 1m, 1.0, 1.0)
  let free = overlap_fold(1.03m, 0m, 1m, 1.0, 0.0)
  let flat = overlap_fold(0.45m, 0m, 0m, 1.0, 1.0)
  let end = overlap_fold(0.45m, 0m, 1m, 0.0, 1.0)
  let far = overlap_fold(3.9999m, 0m, 1m, 1.0, 1.0)
  let deep = overlap_fold(-0.9999m, 0m, 1m, 1.0, 1.0)
  [max(max(bank, lip), max(-air, -sky)), -free,
   max(abs(flat - 0.45), abs(end - 0.45)),
   max(abs(far - 3.9999), abs(deep + 0.9999))]
}
"#,
    );
    let (modules, types) =
        loft_passes::front(&src).unwrap_or_else(|d| panic!("{}", d.render(&src)));
    let prog = loft_passes::Prog::index(&modules).unwrap();
    let check = prog.fns["error"];
    let mut ev = Eval::<f32>::new(&prog, &types, vec![], &[]);
    let Val::V(error, _) = ev.call_fn(check, vec![], check.name.span).unwrap() else {
        panic!("expected fold samples")
    };
    assert!(error[0] < -0.02 && error[1] < -0.4, "{error:?}");
    assert!(error[2] == 0.0 && error[3] <= 1e-6, "{error:?}");
}

fn translating_scene() -> Graph {
    Graph::text(
        &root(),
        Path::new("queue8_translation.loft"),
        r#"
use stdlib::integrators::direct::{sun_sky}
use stdlib::materials::bsdf::{ggx}
use stdlib::sdf::solid::{sphere}
use stdlib::sky::environment::{sky_color}

kind Joint @World (center: p3@World) {
  trace(p) = sphere(p - center, 0.2)
  bound(high) { center + v3(select(-0.2, 0.2, high)) }
  material(p, n) = ggx(rgb(0.4), 0.5, 0.0)
}
kind Traced @World (joint: Joint) {
  trace(p) = sphere(p - Joint[joint].center, 0.35)
  bound(high) { Joint[joint].center + v3(select(-0.35, 0.35, high)) }
  material(p, n) = ggx(rgb(0.8), 0.5, 0.0)
}
law move(j: Joint, dt) writes j.{center} {
  j.center = j.center + [select(0.0, 10.0, time < 0.01), 0.0, 0.0]
}
camera Main { eye: [10, 0, 3]@World, at: [10, 0, 0]@World, fov: 0.6 }
build {
  let joint = emit Joint(center: [0, 0, 0]@World)
  emit Traced(joint: joint)
  emit Joint(center: [0, 1, 0]@World)
  emit Fixed(center: [0, -1, 0]@World)
}
kind Fixed @World (center: p3@World) {
  trace(p) = sphere(p - center, 0.35)
  material(p, n) = ggx(rgb(0.8), 0.5, 0.0)
}
schedule Main {
  run_laws(move)
  use_camera(Main)
  cull_indirect(Joint, Traced, Fixed)
  render_bundle(Vis64) { draw_indirect(Joint, Traced, Fixed) }
  find_shadow_map(Traced, size: 128)
  tile_classify(Vis64, tile: 8)
  shade_tiles(Vis64, light: sun_sky, sun: [-0.45, 0.82, -0.35])
  tonemap_aces(ColorHdr, sky: sky_color)
}
"#,
    )
}

fn translating_bundle(src: &Graph) -> (loft_passes::program::Program, loft_ir::Bundle) {
    let (program, _, code) = compile(src, &[]).unwrap_or_else(|d| panic!("{}", d.render(src)));
    let bundle = loft_passes::bundle::lower(&program, &code, (64, 64), |sun, bounds| {
        let light = bounds.map(|(lo, hi, side)| loft_native::sun_camera(program.sun, lo, hi, side));
        loft_native::frame_bytes(program.camera, program.sun, (64, 64), 0., sun, light)
    })
    .unwrap();
    (program, bundle)
}

#[test]
fn translating_bounds_passes_precede_cull_and_shadow() {
    let (program, bundle) = translating_bundle(&translating_scene());
    assert!(program.module_named("Fixed.bounds").is_none());
    let wave = |entry| {
        bundle
            .passes
            .iter()
            .find_map(|p| match &p.run {
                loft_ir::PassRun::Compute { entry: name, .. } if name == entry => Some(p.wave),
                _ => None,
            })
            .unwrap()
    };
    assert!(wave("refresh_query") < wave("fit") && wave("fit") < wave("cull"));
}

#[test]
#[ignore = "requires a live GPU"]
fn ten_metre_translation_renders_and_casts_a_shadow() {
    use loft_ir::{DepthConvention, GpuFeatures, HostCaps, ImageFormat};
    use loft_runner::{Runner, frame::FrameOptions};
    use std::sync::Arc;

    let (program, bundle) = translating_bundle(&translating_scene());
    let gpu = loft_native::gpu().unwrap();
    let mut runner = Runner::attach(
        Arc::new(gpu.device.clone()),
        Arc::new(gpu.queue.clone()),
        HostCaps {
            depth_convention: DepthConvention::StandardZeroToOne,
            msaa_samples: 1,
            features: GpuFeatures::empty(),
        },
    );
    let target = gpu.device.create_texture(&wgpu::TextureDescriptor {
        label: None,
        size: wgpu::Extent3d {
            width: 64,
            height: 64,
            depth_or_array_layers: 1,
        },
        mip_level_count: 1,
        sample_count: 1,
        dimension: wgpu::TextureDimension::D2,
        format: loft_native::COLOR,
        usage: wgpu::TextureUsages::RENDER_ATTACHMENT,
        view_formats: &[],
    });
    let view = target.create_view(&Default::default());
    let id = runner.load_bundle_for_frame(&bundle, &view, None).unwrap();
    let texture = |format, width| {
        bundle
            .resources
            .textures
            .iter()
            .find(|t| {
                std::mem::discriminant(&t.format) == std::mem::discriminant(&format)
                    && t.extent[0] == width
            })
            .unwrap()
            .table
    };
    let vis = texture(ImageFormat::Rg32Uint, 64);
    let shadow = texture(ImageFormat::Depth32Float, 128);
    let kind = program
        .kinds
        .iter()
        .position(|k| k.name == "Traced")
        .unwrap() as u32;
    for (time, visible) in [(0., false), (1. / 120., true), (2. / 120., true)] {
        let mut enc = gpu.device.create_command_encoder(&Default::default());
        runner
            .encode_frame(id, &mut enc, &view, time, FrameOptions::default())
            .unwrap();
        gpu.queue.submit([enc.finish()]);
        let read = |tid| {
            loft_runner::read_texture(
                &gpu.device,
                &gpu.queue,
                &runner.export_texture(id, tid).unwrap(),
                0,
            )
            .unwrap()
        };
        let pixels = read(vis);
        let index = (32 * 64 + 32) * 8;
        let value = u32::from_le_bytes(pixels[index..index + 4].try_into().unwrap());
        assert_eq!(value, if visible { kind << 24 } else { u32::MAX });
        assert!(
            read(shadow)
                .chunks_exact(4)
                .any(|b| f32::from_le_bytes(b.try_into().unwrap()) < 1.0)
        );
    }
}
