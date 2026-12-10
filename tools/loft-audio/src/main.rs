use std::{
    alloc::{GlobalAlloc, Layout, System},
    cell::Cell,
    collections::BTreeMap,
    env,
    error::Error,
    fmt::Write as _,
    fs,
    hint::black_box,
    path::Path,
    process::ExitCode,
    time::Instant,
};

use loft_audio::{
    AudioSignal, Frame, Renderer, Voice,
    primitives::{
        body::Body,
        space::{ac_couple, linked_knee},
    },
    stereo_ild,
    tier2::{PoseIr, Realization},
    tier2_passivity,
    voices::{engine::closed_valve_1pa, gorilla::STONE, volcano::shock_probe},
    wav,
};

type Result<T> = std::result::Result<T, Box<dyn Error>>;

thread_local! {
    static ALLOCS: Cell<Option<usize>> = const { Cell::new(None) };
}

struct MeteredAllocator;

// Count callback-thread allocation/reallocation requests. System retains
// ownership of layouts and pointers, and the TLS counter allocates no memory.
#[allow(unsafe_code)]
unsafe impl GlobalAlloc for MeteredAllocator {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 {
        count_allocation();
        unsafe { System.alloc(layout) }
    }
    unsafe fn alloc_zeroed(&self, layout: Layout) -> *mut u8 {
        count_allocation();
        unsafe { System.alloc_zeroed(layout) }
    }
    unsafe fn realloc(&self, ptr: *mut u8, layout: Layout, size: usize) -> *mut u8 {
        count_allocation();
        unsafe { System.realloc(ptr, layout, size) }
    }
    unsafe fn dealloc(&self, ptr: *mut u8, layout: Layout) {
        unsafe { System.dealloc(ptr, layout) }
    }
}

#[global_allocator]
static ALLOCATOR: MeteredAllocator = MeteredAllocator;

fn count_allocation() {
    let _ = ALLOCS.try_with(|n| {
        if let Some(x) = n.get() {
            n.set(Some(x + 1));
        }
    });
}

struct Args(BTreeMap<String, String>);

impl Args {
    fn parse() -> Result<Self> {
        let mut cli = env::args().skip(2);
        let mut items = BTreeMap::new();
        while let Some(key) = cli.next() {
            if !key.starts_with("--") || items.contains_key(&key) {
                return Err(format!("unexpected or repeated option {key}").into());
            }
            let value = cli.next().ok_or_else(|| format!("{key} needs a value"))?;
            items.insert(key, value);
        }
        Ok(Self(items))
    }

    fn get(&mut self, key: &str) -> Option<String> {
        self.0.remove(key)
    }

    fn require(&mut self, key: &str) -> Result<String> {
        self.get(key)
            .ok_or_else(|| format!("{key} is required").into())
    }

    fn value<T: std::str::FromStr>(&mut self, key: &str, default: T) -> Result<T>
    where
        T::Err: Error + 'static,
    {
        self.get(key).map_or(Ok(default), |s| Ok(s.parse()?))
    }

    fn done(self) -> Result<()> {
        if let Some(key) = self.0.first_key_value().map(|(k, _)| k) {
            return Err(format!("unexpected option {key}").into());
        }
        Ok(())
    }
}

fn defaults(voice: Voice) -> Vec<f64> {
    voice.parameters().iter().map(|p| p.default).collect()
}

fn parameters(voice: Voice, input: Option<String>) -> Result<Vec<f64>> {
    let mut values = defaults(voice);
    let mut seen = vec![false; values.len()];
    let Some(input) = input else {
        return Ok(values);
    };
    let json = if input.trim_start().starts_with('{') {
        input
    } else {
        fs::read_to_string(input)?
    };
    let json = json.trim();
    let body = json
        .strip_prefix('{')
        .and_then(|s| s.strip_suffix('}'))
        .ok_or("expected JSON object of physical scalars")?
        .trim();
    if !body.is_empty() {
        for field in body.split(',') {
            let (key, value) = field
                .split_once(':')
                .ok_or("invalid parameter JSON member")?;
            let key = key
                .trim()
                .strip_prefix('"')
                .and_then(|s| s.strip_suffix('"'))
                .ok_or("expected quoted parameter key")?;
            let i = voice
                .parameters()
                .iter()
                .position(|p| p.name == key)
                .ok_or_else(|| format!("unknown {voice} parameter {key}"))?;
            if seen[i] {
                return Err(format!("duplicate parameter {key}").into());
            }
            let number = value.trim();
            if !json_number(number) {
                return Err(format!("invalid JSON number for {key}").into());
            }
            values[i] = number.parse()?;
            seen[i] = true;
        }
    }
    Ok(values)
}

fn json_number(mut s: &str) -> bool {
    fn digits(s: &str) -> (&str, &str) {
        let end = s.bytes().take_while(u8::is_ascii_digit).count();
        s.split_at(end)
    }
    s = s.strip_prefix('-').unwrap_or(s);
    let (integer, mut rest) = digits(s);
    if integer.is_empty() || (integer.len() > 1 && integer.starts_with('0')) {
        return false;
    }
    if let Some(fraction) = rest.strip_prefix('.') {
        let (number, tail) = digits(fraction);
        if number.is_empty() {
            return false;
        }
        rest = tail;
    }
    if let Some(exponent) = rest.strip_prefix(['e', 'E']) {
        let (number, tail) = digits(exponent.strip_prefix(['+', '-']).unwrap_or(exponent));
        if number.is_empty() {
            return false;
        }
        rest = tail;
    }
    rest.is_empty()
}

fn dump_params(mut args: Args) -> Result<()> {
    let voice: Voice = args.require("--voice")?.parse()?;
    args.done()?;
    let mut out = format!("{{\"voice\":\"{voice}\",\"params\":[");
    for (i, p) in voice.parameters().iter().enumerate() {
        if i > 0 {
            out.push(',');
        }
        write!(
            out,
            "{{\"name\":\"{}\",\"default\":{},\"lo\":{},\"hi\":{},\"bounds\":{:?}",
            p.name, p.default, p.bounds[0], p.bounds[1], p.bounds
        )?;
        if p.name == "cylinders" {
            out.push_str(",\"choices\":[4,6]");
        }
        out.push('}');
    }
    println!("{out}]}}");
    Ok(())
}

struct Timing {
    values: Vec<f64>,
    rt_allocations: usize,
}

impl Timing {
    fn new(blocks: usize) -> Self {
        Self {
            values: Vec::with_capacity(blocks),
            rt_allocations: 0,
        }
    }

    fn run(&mut self, renderer: &mut Renderer, block: &mut [Frame]) {
        ALLOCS.set(Some(0));
        let start = Instant::now();
        renderer.process(black_box(block));
        let ms = start.elapsed().as_secs_f64() * 1e3;
        self.rt_allocations += ALLOCS.replace(None).unwrap_or_default();
        self.values.push(ms);
    }

    fn report(mut self, rate: u32) -> String {
        let cold = self.values[0];
        let misses = self.values.iter().filter(|&&t| t >= 0.5).count();
        self.values.sort_unstable_by(f64::total_cmp);
        let n = self.values.len();
        let p50 = percentile(&self.values, 0.5);
        let p999 = percentile(&self.values, 0.999);
        let max = self.values[n - 1];
        format!(
            "{{\"frames\":256,\"sample_rate_hz\":{rate},\"blocks\":{n},\"p50_ms\":{p50:.9},\"p99_9_ms\":{p999:.9},\"max_ms\":{max:.9},\"cold_ms\":{cold:.9},\"rt_allocations\":{},\"deadline_misses\":{misses}}}",
            self.rt_allocations
        )
    }
}

fn percentile(s: &[f64], p: f64) -> f64 {
    s[((p * s.len() as f64).ceil() as usize).saturating_sub(1)]
}

fn default_duration(voice: Voice) -> f64 {
    match voice {
        Voice::GorillaRoar => 3.0,
        Voice::ObsidianImpact => 2.5,
        Voice::GorillaFull => 8.0,
        Voice::VolcanoBlast => 5.0,
        Voice::HumanSinging | Voice::CarEngine => 5.0,
        Voice::PrimateCall => 4.2,
    }
}

fn bench(mut args: Args) -> Result<()> {
    let voice: Voice = args.require("--voice")?.parse()?;
    let blocks = args.value("--blocks", 1500_usize)?;
    args.done()?;
    if !(1..=20_000).contains(&blocks) {
        return Err("blocks must be 1..=20000".into());
    }
    let mut engine = Renderer::new(
        voice,
        48_000,
        (blocks * 256) as f64 / 48_000.0,
        &defaults(voice),
        None,
    )?;
    let mut frame = [Frame::default(); 256];
    let mut timer = Timing::new(blocks);
    for _ in 0..blocks {
        timer.run(&mut engine, &mut frame);
        if frame
            .iter()
            .any(|f| f.stereo().iter().any(|x| !x.is_finite()))
        {
            return Err("nonfinite RT frame".into());
        }
    }
    println!("{}", timer.report(48_000));
    Ok(())
}

fn active_rms(samples: &[[f64; 2]], rate: u32) -> f64 {
    let power = |block: &[[f64; 2]]| block.iter().flatten().map(|x| x * x).sum::<f64>();
    let blocks = samples.chunks((f64::from(rate) * 0.020).round() as usize);
    let loudest = blocks
        .clone()
        .map(|b| power(b) / b.len() as f64)
        .fold(0.0_f64, f64::max);
    // Match the delivery meter's contiguous active window.
    let threshold = loudest * 0.000316227766;
    let active = |b: &&[[f64; 2]]| power(b) / b.len() as f64 >= threshold;
    let Some(first) = blocks.clone().position(|b| active(&b)) else {
        return 0.0;
    };
    let last = blocks.clone().rposition(|b| active(&b)).unwrap_or(first);
    let (energy, frames) = blocks
        .skip(first)
        .take(last - first + 1)
        .fold((0.0, 0), |(energy, frames), b| {
            (energy + power(b), frames + b.len())
        });
    (energy / (2 * frames) as f64).sqrt()
}

fn delivery_knee(samples: &[[f64; 2]], rate: u32, gain: f64) -> (f64, f64) {
    let mut knee = 0.18;
    let mut headroom = 0.50;
    let mut trial = samples.to_vec();
    for _ in 0..10 {
        for (out, input) in trial.iter_mut().zip(samples) {
            *out = linked_knee(input.map(|v| v * gain), knee, headroom);
        }
        ac_couple(&mut trial, f64::from(rate));
        let rms = active_rms(&trial, rate);
        let peak = wav::peak(&trial);
        if rms == 0.0 || peak <= 5.72 * rms {
            break;
        }
        // Compression can reveal quiet tails and extend the active window.
        // Meter the shaped mix so those samples are part of the calculation.
        let reduction = (5.72 * rms / peak).clamp(0.38, 0.90);
        knee *= reduction;
        headroom *= reduction;
    }
    (knee, headroom)
}

fn render(mut args: Args) -> Result<()> {
    let started = Instant::now();
    let voice: Voice = args.require("--voice")?.parse()?;
    let rate = args.value("--rate", 48_000_u32)?;
    let duration = args.value("--duration", default_duration(voice))?;
    let out = args.require("--out")?;
    let dry = args.get("--dry-wav");
    let wet = args.get("--wet-wav");
    let signal_out = args.get("--signals-out");
    let param = parameters(voice, args.get("--params-json"))?;
    let ir = args
        .get("--pose-ir")
        .map(|f| -> Result<_> { Ok(PoseIr::from_bytes(&fs::read(f)?)?) })
        .transpose()?;
    args.done()?;
    let reflection_scale = ir.as_ref().map(PoseIr::reflection_scale);
    let mut renderer = Renderer::new(voice, rate, duration, &param, ir)?;
    let count = (duration * f64::from(rate)).round() as usize;
    let mut frames = vec![Frame::default(); count];
    let mut timer = Timing::new(count.div_ceil(256));
    let mut buffer = [Frame::default(); 256];
    for block in frames.chunks_mut(256) {
        timer.run(&mut renderer, &mut buffer);
        block.copy_from_slice(&buffer[..block.len()]);
    }
    let finite = frames
        .iter()
        .all(|f| f.stereo().iter().all(|x| x.is_finite()));
    if !finite {
        return Err("source produced nonfinite state or a rejected port solve".into());
    }

    let mut raw: Vec<_> = frames.iter().map(|f| f.stereo()).collect();
    let source_peak = wav::peak(&raw);
    let gain = 0.92 / source_peak.max(0.000001);
    let (knee, headroom) = delivery_knee(&raw, rate, gain);
    let mut dry_samples = dry.as_ref().map(|_| Vec::with_capacity(count));
    let mut wet_samples = wet.as_ref().map(|_| Vec::with_capacity(count));
    for (sample, frame) in raw.iter_mut().zip(&frames) {
        let scaled = sample.map(|v| v * gain);
        let shaped = linked_knee(scaled, knee, headroom);
        // Stems carry the same speaker-linked gain as the master and sum to it.
        let index = usize::from(scaled[1].abs() > scaled[0].abs());
        let linked = if scaled[index] == 0.0 {
            1.0
        } else {
            shaped[index] / scaled[index]
        };
        if let Some(data) = &mut dry_samples {
            data.push(frame.dry.map(|v| v * gain * linked));
        }
        if let Some(data) = &mut wet_samples {
            data.push(frame.wet.map(|v| v * gain * linked));
        }
        *sample = shaped;
    }
    ac_couple(&mut raw, f64::from(rate));
    let mut energy = [0.0; 2];
    for sample in &raw {
        for i in 0..2 {
            energy[i] += sample[i] * sample[i];
        }
    }
    let peak = wav::peak(&raw);
    // One constant master gain leaves the modeled front and its spectral
    // balance intact and reserves adjacent-sample headroom for AAC overshoot.
    let max_step = raw
        .windows(2)
        .flat_map(|pair| (0..2).map(move |ear| (pair[1][ear] - pair[0][ear]).abs()))
        .fold(0.0_f64, f64::max);
    let trim = (0.74 / peak.max(0.05)).min(0.29 / max_step.max(0.05));
    raw.iter_mut().flatten().for_each(|x| *x *= trim);
    wav::write(Path::new(&out), rate, &raw)?;
    for (path, data) in dry
        .into_iter()
        .zip(dry_samples)
        .chain(wet.into_iter().zip(wet_samples))
    {
        let mut data = data;
        ac_couple(&mut data, f64::from(rate));
        data.iter_mut().flatten().for_each(|x| *x *= trim);
        wav::write(Path::new(&path), rate, &data)?;
    }
    if let Some(path) = signal_out {
        export_signals(&path, &frames, rate)?;
    }

    let wall = started.elapsed().as_secs_f64() * 1e3;
    let mut sorted = timer.values.clone();
    sorted.sort_unstable_by(f64::total_cmp);
    let p50 = percentile(&sorted, 0.5);
    let peak_dbtp = 20.0 * (peak * trim).max(1e-15).log10();
    let crest_db = 20.0
        * (peak
            / ((energy[0] + energy[1]) / (2 * count) as f64)
                .sqrt()
                .max(1e-15))
        .max(1e-15)
        .log10();
    let ild_db = 10.0 * (energy[1].max(1e-30) / energy[0].max(1e-30)).log10();
    let timing = timer.report(rate);
    let handoff = renderer
        .handoff_error()
        .map_or_else(|| "null".into(), |x| x.to_string());
    let reflection = reflection_scale.map_or_else(|| "null".into(), |x| x.to_string());
    println!(
        "{{\"voice\":\"{voice}\",\"rate_hz\":{rate},\"frames\":{count},\"wall_ms\":{wall:.6},\"rt_block_256_ms\":{p50:.9},\"peak_dbtp\":{peak_dbtp:.6},\"crest_db\":{crest_db:.6},\"ild_db\":{ild_db:.6},\"finite\":{finite},\"rt_benchmark\":{timing},\"handoff_relative_error\":{handoff},\"pose_reflection_scale\":{reflection}}}"
    );
    Ok(())
}

fn export_signals(path: &str, frames: &[Frame], rate: u32) -> Result<()> {
    let mut json = format!(
        "{{\"source_rate_hz\":{rate},\"channels\":2,\"duration_s\":{},\"columns\":[\"rumble_signal\",\"roar_peak_signal\",\"impact_shock\",\"padding\"],\"stride_bytes\":16,\"rates\":{{",
        frames.len() as f64 / f64::from(rate)
    );
    for (i, hz) in [24, 96].into_iter().enumerate() {
        if i > 0 {
            json.push(',');
        }
        write!(
            json,
            "\"{hz}\":{{\"table\":\"AudioSignals\",\"replace\":true,\"rows\":["
        )?;
        let rate = rate as usize;
        for row in 0..(frames.len() * hz).div_ceil(rate) {
            if row > 0 {
                json.push(',');
            }
            let start = row * rate / hz;
            let end = ((row + 1) * rate / hz).min(frames.len());
            let s = frames[start..end]
                .iter()
                .fold(AudioSignal::default(), |a, b| a.max(b.signal));
            write!(
                json,
                "[{:.8},{:.8},{:.8},0]",
                s.rumble_signal, s.roar_peak_signal, s.impact_shock
            )?;
        }
        json.push_str("]}");
    }
    json.push_str("}}\n");
    fs::write(path, json)?;
    Ok(())
}

fn probe(mut args: Args) -> Result<()> {
    let name = args.require("--test")?;
    let voice: Voice = args
        .get("--voice")
        .unwrap_or_else(|| "gorilla_roar".to_owned())
        .parse()?;
    let default_steps = if name == "closed_valve_1pa" {
        256
    } else {
        1024
    };
    let steps = args.value("--steps", default_steps)?;
    let rates = args
        .get("--rates")
        .unwrap_or_else(|| "44100,48000,96000".into());
    let angle = args.value("--azimuth-deg", 60.0_f64)?;
    let out = args.get("--out");
    args.done()?;
    if !(3..=16_384).contains(&steps) || !(-180.0..=180.0).contains(&angle) {
        return Err("probe steps must be 3..=16384 and azimuth must be within ±180 degrees".into());
    }
    let result = match name.as_str() {
        "closed_valve_1pa" => {
            let (trace, flow) = closed_valve_1pa(steps, 96_000.0);
            format!(
                "{{\"pressure_pa\":{trace:?},\"microstep_rate_hz\":96000,\"peak_closed_flow_m3_s\":{flow}}}"
            )
        }
        "modal_poles" => {
            let mut entries = Vec::new();
            for rate in rates.split(',') {
                let fs: u32 = rate.parse()?;
                if !(6000..=384_000).contains(&fs) {
                    return Err("modal probe rate outside 6000..=384000 Hz".into());
                }
                let hz = Body::new(f64::from(fs), STONE).frequencies(f64::from(fs));
                entries.push(format!("\"{fs}\":{hz:?}"));
            }
            format!("{{\"poles_hz\":{{{}}}}}", entries.join(","))
        }
        "stereo_ild" => {
            let ild = stereo_ild(voice, steps, angle.to_radians());
            format!("{{\"ild_db\":{ild},\"azimuth_deg\":{angle}}}")
        }
        "euler_shock" => {
            let s = shock_probe(steps);
            format!(
                "{{\"rankine_hugoniot_speed_m_s\":{},\"shock_speed_m_s\":{},\"conservative_speed_m_s\":{},\"min_density\":{},\"min_pressure\":{},\"min_energy\":{},\"entropy_increase\":{}}}",
                s.expected_speed,
                s.measured_speed,
                s.conservative_speed,
                s.minima[0],
                s.minima[1],
                s.minima[2],
                s.entropy_increase
            )
        }
        "tier2_passivity" => {
            let (naive, valid, ratio, epsilon) = tier2_passivity(steps);
            let model = Realization::analytic(96_000, 95_000.0);
            let p: Vec<_> = model.metric().chunks_exact(2).collect();
            let t: Vec<Vec<_>> = (0..4)
                .map(|i| model.transition(i).chunks_exact(3).collect())
                .collect();
            format!(
                "{{\"p\":{p:?},\"pose_transitions\":{t:?},\"epsilon\":{epsilon},\"counterexample\":{{\"output_energy\":{naive},\"contractive\":false}},\"switched_output_energy\":{valid},\"max_step_energy_ratio\":{ratio}}}"
            )
        }
        _ => return Err(format!("unknown probe {name}").into()),
    };
    if let Some(out) = out {
        fs::write(out, format!("{result}\n"))?;
    }
    println!("{result}");
    Ok(())
}

fn run() -> Result<()> {
    let command = env::args().nth(1);
    match command.as_deref() {
        Some("render") => render(Args::parse()?),
        Some("probe") => probe(Args::parse()?),
        Some("dump-params") => dump_params(Args::parse()?),
        Some("bench") => bench(Args::parse()?),
        _ => Err("usage: loft-audio render|probe|dump-params|bench [options]".into()),
    }
}

fn main() -> ExitCode {
    match run() {
        Ok(()) => ExitCode::SUCCESS,
        Err(e) => {
            eprintln!("loft-audio: {e}");
            ExitCode::FAILURE
        }
    }
}
