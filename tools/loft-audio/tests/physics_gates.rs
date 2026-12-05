use std::{
    alloc::{GlobalAlloc, Layout, System},
    cell::Cell,
    hint::black_box,
    time::Instant,
};

use loft_audio::{
    Frame, Renderer, Voice,
    primitives::{
        body::Body,
        chamber::{AMBIENT, Chamber, Helmholtz},
        junction::{Load, acoustic_tee, fluid_solid},
        space::HalfBand,
        valve::{Larynx, nozzle},
    },
    stereo_ild,
    tier2::{PoseIr, Realization},
    tier2_passivity,
    voices::{engine::closed_valve_1pa, gorilla::STONE, volcano::shock_probe},
};

thread_local! { static ALLOCS: Cell<Option<usize>> = const { Cell::new(None) }; }

struct Counter;

// Allocation forwarding preserves System's ownership and layout contract.
#[allow(unsafe_code)]
unsafe impl GlobalAlloc for Counter {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        count();
        unsafe { System.alloc(layout) }
    }

    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        count();
        unsafe { System.alloc_zeroed(layout) }
    }

    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, size: usize) -> *mut u8 {
        count();
        unsafe { System.realloc(ptr, layout, size) }
    }

    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        unsafe { System.dealloc(ptr, layout) }
    }
}

fn count() {
    let _ = ALLOCS.try_with(|state| {
        if let Some(n) = state.get() {
            state.set(Some(n + 1));
        }
    });
}

#[global_allocator]
static ALLOCATOR: Counter = Counter;

#[test]
fn junction_conserves_power_and_volume_flow() {
    let p = acoustic_tee([0.6, -0.3, 0.5], [100.0, 350.0, 90.0]);
    assert!((p[0].p - p[1].p).abs() < 1e-13 && (p[1].p - p[2].p).abs() < 1e-13);
    assert!(p.iter().map(|port| port.q).sum::<f64>().abs() < 1e-14);
    assert!(p.iter().map(|port| port.p * port.q).sum::<f64>().abs() < 1e-14);
    let (a, m) = fluid_solid(0.2, 500.0, 0.33);
    assert!((a.p * a.q - m.force * m.velocity).abs() < 1e-12);
}

#[test]
fn chamber_stiff_limit_and_helmholtz_work() {
    let mut c = Chamber::new(0.002, AMBIENT + 500.0, 298.0);
    c.step(0.1, AMBIENT, 1e2, 0.0);
    assert!((c.pressure - AMBIENT).abs() < 0.00001);
    assert!(c.mass > 0.0 && c.temperature > 0.0);

    let mut cavity = Helmholtz::new(0.004, 0.00048, 0.026, 18_000.0);
    let dt = 1.0 / 96000.0;
    let mut work = 0.0;
    for i in 0..400 {
        let load = cavity.load(dt);
        let incident = if i == 0 { 100.0 } else { 0.0 };
        let q = (incident - load.free_pressure) / (load.impedance + 13_000.0);
        work += dt * load.pressure(q) * q;
        cavity.advance(dt, q);
        assert!(work >= -1e-17);
    }
    assert!(work > 0.0);
    let choked = nozzle(0.0002, 3.0 * AMBIENT, AMBIENT, 730.0);
    assert!((choked - nozzle(0.0002, 3.0 * AMBIENT, 0.5 * AMBIENT, 730.0)).abs() < 1e-15);
}

#[test]
fn nonlinear_larynx_checks_work_in_collision_and_reverse_flow() {
    let mut l = Larynx::new(0.000045);
    let dt = 1.0 / 96_000.0;
    let loaded = Load {
        free_pressure: 0.0,
        impedance: 5e5,
    };
    let silence = l.step(dt, 0.0, loaded, [0.0; 3]).unwrap();
    assert_eq!(silence.flow, 0.0);
    assert_eq!(silence.lung_flow, 0.0);
    let mut transfer = f64::INFINITY;
    let mut largest = 0.0_f64;
    for i in 0..2500 {
        let drive = if i < 1200 { 4600.0 } else { -900.0 };
        let rest = if i > 400 && i < 2100 {
            [-0.011; 3]
        } else {
            [0.0; 3]
        };
        let r = l
            .step(dt, drive, loaded, rest)
            .expect("port solve must close its work ledger");
        assert!(r.work_slack_j >= -1e-12);
        transfer = transfer.min(r.flow);
        largest = largest.max(r.flow);
    }
    assert!(transfer < 0.0 && largest > 0.0);
}

#[test]
fn closed_valve_raw_nyquist_alternation_decays() {
    for rate in [88_200.0, 96_000.0, 192_000.0] {
        let (pressure, peak_flow) = closed_valve_1pa(1024, rate);
        assert_eq!(pressure[0], 1.0);
        assert_eq!(peak_flow, 0.0);
        assert!(pressure.windows(2).all(|x| if x[0].abs() > 1e-12 {
            x[0] * x[1] < 0.0 && x[1].abs() < x[0].abs()
        } else {
            x[1].abs() < 1e-12
        }));
        assert!(pressure.last().unwrap().abs() < 0.0001);
    }
}

#[test]
fn modal_poles_invariant_and_halfband_rejects_aliases() {
    for rate in [44_100.0, 48_000.0, 96_000.0] {
        let body = Body::new(rate, STONE);
        for (actual, mode) in body.frequencies(rate).into_iter().zip(STONE) {
            assert!((actual - mode.hz).abs() < 0.5);
        }
    }
    let hb = HalfBand::default();
    let stop = (3000..=5000)
        .map(|i| hb.gain_at(i as f64 / 10_000.0))
        .fold(0.0_f64, f64::max);
    let pass = (0..=2000)
        .map(|i| (hb.gain_at(i as f64 / 10_000.0) - 1.0).abs())
        .fold(0.0_f64, f64::max);
    eprintln!(
        "half-band stopband from 0.30 cycles/sample = {:.3} dB",
        20.0 * stop.log10()
    );
    assert!(stop <= 1e-4 && pass < 1e-4);
}

#[test]
fn euler_rankine_hugoniot_positivity_and_entropy() {
    let s = shock_probe(640);
    eprintln!(
        "shock {} m/s (RH {} m/s), entropy {}",
        s.measured_speed, s.expected_speed, s.entropy_increase
    );
    assert!((s.measured_speed / s.expected_speed - 1.0).abs() < 0.02);
    assert!((s.conservative_speed / s.expected_speed - 1.0).abs() < 1e-11);
    assert!(s.minima.into_iter().all(|x| x > 0.0) && s.entropy_increase > 0.0);
}

#[test]
fn common_p_disproves_naive_crossfade_and_certifies_arbitrary_pose() {
    let (naive, stable, step_ratio, epsilon) = tier2_passivity(4096);
    assert!((naive - 1.62).abs() < 1e-12);
    assert!(stable <= 1.0 && step_ratio <= 1.0 - epsilon + 1e-12);

    // The two filters are individually contractive at 0.9 but these
    // independent-state crossfade coordinates cannot share this metric.
    let mut invalid = std::array::from_fn(|_| vec![0.0, 0.9, 0.9, 0.0, 0.0, 0.0]);
    invalid[0] = vec![0.9, 1.0, 0.0, 0.9, 0.0, 0.0];
    assert!(Realization::certified(96000, 1.0, 0.01, vec![1.0], invalid).is_err());

    let model = Realization::analytic(96000, 95_000.0);
    let mut bytes = b"LOFTR01\0".to_vec();
    for v in [2_u32, 96000] {
        bytes.extend(v.to_le_bytes());
    }
    for v in [95_000.0, model.margin()] {
        bytes.extend(v.to_le_bytes());
    }
    for &v in model.metric() {
        bytes.extend(v.to_le_bytes());
    }
    for i in 0..4 {
        for &v in model.transition(i).iter().chain([0.0_f64; 3].iter()) {
            bytes.extend(v.to_le_bytes());
        }
    }
    let loaded = PoseIr::from_bytes(&bytes).unwrap();
    assert_eq!(loaded.rate(), 96000);
    bytes.pop();
    assert!(PoseIr::from_bytes(&bytes).is_err());

    let mut raw = b"LOFTIR01".to_vec();
    for v in [96_000_u32, 2, 2, 4, 2, 0] {
        raw.extend(v.to_le_bytes());
    }
    for v in [0.0_f32; 8] {
        raw.extend(v.to_le_bytes());
    }
    for v in [[0.0_f32, 1.0, 0.0, 0.0]; 4]
        .into_iter()
        .flatten()
        .chain([0.9_f32, 0.6, 0.0, 0.0].repeat(4))
    {
        raw.extend(v.to_le_bytes());
    }
    let mut ir = PoseIr::from_bytes(&raw).unwrap();
    assert!(ir.reflection_scale() < 1.0);
    let p = ir.load();
    assert_eq!(ir.advance_flow(p, 1e-3), 0.0);
    ir.pose(1.0, 1.0);
    let p = ir.load();
    assert!(ir.advance_flow(p, 0.0) > 0.0);
}

#[test]
fn stereo_linked_dynamics_retains_ild() {
    for angle in [-60_f64, 60.0] {
        let ild = stereo_ild(Voice::GorillaRoar, 24_000, angle.to_radians());
        eprintln!("binaural at {angle:+} deg: {ild:.4} dB");
        assert!(ild.abs() >= 6.0 && ild.signum() == angle.signum());
    }
}

#[test]
fn gorilla_exhalation_stays_connected_before_the_room_return() {
    let voice = Voice::GorillaRoar;
    let parameters: Vec<_> = voice.parameters().iter().map(|p| p.default).collect();
    let mut renderer = Renderer::new(voice, 48_000, 3.0, &parameters, None).unwrap();
    let mut block = [Frame::default(); 960];
    let mut energy = [0.0_f64; 150];
    for window in &mut energy {
        renderer.process(&mut block);
        *window = block.iter().map(|f| f.dry[1].powi(2)).sum();
    }
    let peak = energy.iter().copied().fold(0.0, f64::max);
    // A missing breath in the old source lasted 300 ms and its room tail
    // masked the break. Check each dry 20 ms window across the loaded arc.
    for (i, &power) in energy.iter().enumerate().take(103).skip(14) {
        assert!(power > peak * 0.001, "glottal dropout at {} ms", i * 20);
    }
}

#[test]
fn flagship_callbacks_are_finite_and_zero_alloc_and_fit_the_median_budget() {
    for voice in Voice::ALL {
        let params: Vec<_> = voice.parameters().iter().map(|p| p.default).collect();
        let mut renderer = Renderer::new(voice, 48_000, 2.0, &params, None).unwrap();
        if let Some(error) = renderer.handoff_error() {
            eprintln!("{voice} handoff relative error {error}");
            assert!(error < 0.02);
        }
        let mut block = [Frame::default(); 256];
        let mut timings = [0.0; 360];
        let mut peak = 0.0_f64;
        let mut allocations = 0;
        for ms in &mut timings {
            ALLOCS.set(Some(0));
            let start = Instant::now();
            renderer.process(black_box(&mut block));
            *ms = start.elapsed().as_secs_f64() * 1e3;
            allocations += ALLOCS.replace(None).unwrap();
            for x in block.iter().flat_map(|f| f.stereo()) {
                assert!(x.is_finite(), "{voice}");
                peak = peak.max(x.abs());
            }
        }
        assert!(peak > 1e-6, "{voice} rendered silence");
        assert_eq!(allocations, 0, "{voice}");
        let cold = timings[0];
        timings.sort_unstable_by(f64::total_cmp);
        eprintln!(
            "{voice} cold={cold:.6} p50={:.6} max={:.6} ms ({} budget misses)",
            timings[179],
            timings[359],
            timings.iter().filter(|&&t| t >= 0.5).count()
        );
        assert!(timings[179] < 0.5, "{voice} median above RT budget");
    }
}
