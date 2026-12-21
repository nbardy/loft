//! Source rendering shared by stills and clips.
use crate::{budget, budget::Failure, flag, sources};
use loft_cli::{native::{self, Gpu, Loaded, VariantPolicy}, variant_policy, write_png};
use loft_passes::emit::Aov;
use std::{path::{Path, PathBuf}, time::Instant};

pub(crate) fn source_still(scene: &Path, set: &[(String, f64)], t: f32, out: &Path, size: (u32, u32), aov: Aov, max_frame: Option<f64>) -> Result<(), Failure> {
    let src = sources(scene).map_err(Failure::Usage)?;
    let (mut p, _, _) = loft_passes::compile_aov(&src, set, aov).map_err(|d| Failure::Compile(d.render(&src)))?;
    let g = native::gpu().map_err(Failure::Device)?;
    if max_frame.is_some() { budget::timestamps(g.timestamps)?; }
    if !p.dispatches.is_empty() {
        let sampled = native::sample_motion(&g, &p, t).map_err(Failure::Device)?;
        for kind in &sampled {
            for (n, v) in &kind.fields { println!("{}.{n} {v:?}", kind.kind); }
            for (n, v) in &kind.checks { println!("check {n} {v:?}"); }
        }
        p = loft_passes::compile_snapshot_aov(&src, set, &sampled, aov).map_err(|d| Failure::Compile(d.render(&src)))?.0;
    }
    let l = Loaded::with_aov(&g, &p, size, None, aov).map_err(Failure::Device)?;
    l.frame(&g, t);
    if let Some(max) = max_frame { budget::check(&g, &l, max)?; }
    write_png(out, size, &l.pixels(&g).map_err(Failure::Device)?).map_err(Failure::Usage)?;
    println!("wrote {}", out.display());
    Ok(())
}

struct Options {
    scene: PathBuf, out: PathBuf, size: (u32, u32), samples: u32, start: f32, aov: Aov,
    engine: Option<String>, live: Vec<(String, f32)>, tables: Vec<(String, PathBuf)>,
    band_rows: Option<std::num::NonZeroU32>,
    preroll: Option<(String, u32)>, repeat: Option<(String, String, u32)>,
    view: Option<String>, variant: VariantPolicy, max_build: Option<f64>, max_frame: Option<f64>,
}

impl Options {
    fn read(args: &[String]) -> Result<Self, Failure> {
        let mut args = args.to_vec();
        let out = PathBuf::from(flag(&mut args, "--out")?.ok_or_else(|| Failure::Usage("--out is required".into()))?);
        let pos = |s: &str| s.parse::<u32>().ok().filter(|&x| x > 0);
        let size = super::model_size(&mut args)?;
        let mut tables = Vec::new();
        while let Some(pair) = flag(&mut args, "--table")? {
            let (name, file) = pair.split_once('=').filter(|(n, f)| !n.is_empty() && !f.is_empty())
                .ok_or_else(|| Failure::Usage("--table requires NAME=FILE.bin".into()))?;
            if tables.iter().any(|(n, _)| n == name) { return Err(Failure::Usage(format!("duplicate table {name}"))); }
            tables.push((name.to_owned(), PathBuf::from(file)));
        }
        let preroll = flag(&mut args, "--preroll")?.map(|pair| {
            pair.split_once('=').and_then(|(n, c)| Some((n.to_owned(), pos(c)?)))
                .ok_or_else(|| Failure::Usage("--preroll requires PASS=COUNT with a positive count".into()))
        }).transpose()?;
        let repeat = flag(&mut args, "--repeat")?.map(|pair| {
            let bad = || Failure::Usage("--repeat requires FIRST..LAST=COUNT with a positive count".into());
            let (range, count) = pair.split_once('=').ok_or_else(bad)?;
            let (a, b) = range.split_once("..").filter(|(a, b)| !a.is_empty() && !b.is_empty()).ok_or_else(bad)?;
            Ok::<_, Failure>((a.to_owned(), b.to_owned(), pos(count).ok_or_else(bad)?))
        }).transpose()?;
        let finite = |v: String, opt: &str| v.parse::<f64>().ok().filter(|x| x.is_finite() && *x >= 0.0)
            .ok_or_else(|| Failure::Usage(format!("{opt} requires a nonnegative finite number")));
        let samples = flag(&mut args, "--samples")?.map_or(Ok(1), |s| pos(&s).ok_or_else(|| Failure::Usage("--samples requires a positive count".into())))?;
        let aov = flag(&mut args, "--aov")?.map_or(Ok(Aov::Beauty), |v| v.parse().map_err(|e: &str| Failure::Usage(e.into())))?;
        let (engine, view, variant) = (flag(&mut args, "--engine")?, flag(&mut args, "--views")?, variant_policy(&mut args)?);
        let mut live = Vec::new();
        while let Some(pair) = flag(&mut args, "--live")? {
            let (n, v) = pair.split_once('=').ok_or_else(|| Failure::Usage("--live requires PARAM=VALUE".into()))?;
            let v = v.parse::<f32>().ok().filter(|x| x.is_finite()).ok_or_else(|| Failure::Usage("--live requires a finite scalar".into()))?;
            live.push((n.into(), v));
        }
        let max_build = flag(&mut args, "--max-build-ms")?.map(|v| finite(v, "--max-build-ms")).transpose()?;
        let max_frame = flag(&mut args, "--max-frame-ms")?.map(|v| finite(v, "--max-frame-ms")).transpose()?;
        let band_rows = flag(&mut args, "--band-rows")?.map(|v| v.parse().map_err(|_| Failure::Usage("--band-rows requires a positive row count".into()))).transpose()?;
        if band_rows.is_some() && (preroll.is_some() || repeat.is_some() || max_frame.is_some()) {
            return Err(Failure::Usage("--band-rows requires a single untimed frame".into()));
        }
        let start = flag(&mut args, "--time")?.map_or(Ok(0.), |v| finite(v, "--time"))? as f32;
        let [scene] = args.as_slice() else { return Err(Failure::Usage("supply one scene and the output options".into())); };
        if scene.starts_with('-') || !start.is_finite() { return Err(Failure::Usage("expected a scene path and finite frame times".into())); }
        Ok(Self { scene: scene.into(), out, size, samples, start, band_rows, aov, engine, live, tables, preroll, repeat, view, variant, max_build, max_frame })
    }
}

// Metal recovery can leave a perfectly readable texture with missing strips.
// Compare the system counter around the whole still, before publishing any bytes.
#[cfg(all(target_os = "macos", target_arch = "aarch64"))]
fn recovery_count() -> Result<u64, Failure> {
    let output = std::process::Command::new("/usr/sbin/ioreg")
        .args(["-r", "-c", "IOAccelerator", "-d", "1", "-l", "-w", "0"])
        .output().map_err(|e| Failure::Device(format!("GPU recovery check: {e}")))?;
    if !output.status.success() { return Err(Failure::Device("could not query GPU recovery count".into())); }
    let text = String::from_utf8_lossy(&output.stdout);
    text.lines().filter(|l| l.contains("PerformanceStatistics"))
        .find_map(|l| l.split_once(r#""recoveryCount"="#)?.1.split([',', '}']).next()?.trim().parse().ok())
        .ok_or_else(|| Failure::Device("IOAccelerator did not report recoveryCount".into()))
}

pub(crate) fn run(args: &[String], set: &[(String, f64)]) -> Result<(), Failure> {
    let opts = Options::read(args)?;
    #[cfg(all(target_os = "macos", target_arch = "aarch64"))]
    return logged(&opts, set);
    #[cfg(not(all(target_os = "macos", target_arch = "aarch64")))]
    save(&opts, &render_pixels(&opts, set, &|_, _| true)?)
}

#[cfg(all(target_os = "macos", target_arch = "aarch64"))]
fn logged(opts: &Options, set: &[(String, f64)]) -> Result<(), Failure> {
    use std::{cell::Cell, env, fs, io::Write, os::unix::fs::OpenOptionsExt, time::SystemTime};
    use serde_json::json;
    let began = Instant::now();
    let started = SystemTime::now().duration_since(SystemTime::UNIX_EPOCH).unwrap_or_default().as_millis();
    let before = recovery_count();
    let record = |event: &str, count: Option<u64>, code: Option<u8>| -> std::io::Result<()> {
        let dir = env::home_dir().ok_or_else(|| std::io::Error::other("missing home"))?.join("Library/Logs/Loft");
        fs::create_dir_all(&dir)?;
        let mut file = fs::OpenOptions::new().create(true).append(true).mode(0o600).open(dir.join("renders.jsonl"))?;
        let line = json!({"event":event,"start_ms":started,"pid":std::process::id(),
            "scene":opts.scene,"out":opts.out,"size":opts.size,"band_rows":opts.band_rows,
            "cwd":env::current_dir()?,"argv":env::args().collect::<Vec<_>>(),
            "elapsed_ms":began.elapsed().as_millis(),"exit":code,"gpu_recoveries":count});
        file.write_all(format!("{line}\n").as_bytes())
    };
    if let Err(e) = record("start", before.as_ref().ok().copied(), None) { eprintln!("render log: {e}"); }
    let last = Cell::new(Instant::now());
    let healthy = |wave, y| {
        // Bound polling overhead even for tiny bands. The final check is unconditional.
        if last.get().elapsed().as_millis() < 200 { return true; }
        last.set(Instant::now());
        if let Ok(n) = before && recovery_count().ok() != Some(n) {
            eprintln!("GPU recovery check failed in wave {wave} near row {y}");
            return false;
        }
        true
    };
    let pixels = match &before {
        Err(e) if opts.band_rows.is_some() => Err(e.clone()),
        Err(e) => { eprintln!("GPU recovery monitoring unavailable: {e:?}"); render_pixels(opts, set, &healthy) }
        Ok(_) => render_pixels(opts, set, &healthy),
    };
    let after = recovery_count();
    let result = match (&before, &after) {
        (Ok(a), Ok(b)) if a != b => Err(Failure::Device(format!("GPU recovery during render ({a} -> {b}), refusing partial frame"))),
        (Ok(_), Err(e)) => Err(e.clone()),
        _ => pixels.and_then(|bytes| save(opts, &bytes)),
    };
    let code = result.as_ref().err().map_or(0, |e| e.clone().exit().0);
    if let Err(e) = record("finish", after.ok(), Some(code)) { eprintln!("render log: {e}"); }
    result
}

fn render_pixels(opts: &Options, set: &[(String, f64)], healthy: &dyn Fn(u16, u32) -> bool) -> Result<Vec<u8>, Failure> {
    let began = Instant::now();
    let src = match &opts.engine {
        Some(engine) => {
            if engine.is_empty() || !engine.bytes().all(|c| c.is_ascii_alphanumeric() || c == b'_') {
                return Err(Failure::Usage("expected an engine module name".into()));
            }
            loft_passes::source::Graph::file(&opts.scene, &format!("use stdlib::engines::{engine}"))
        }
        None => sources(&opts.scene),
    }.map_err(Failure::Usage)?;
    let (mut program, _, compiled) = loft_passes::compile_aov(&src, set, opts.aov).map_err(|d| Failure::Compile(d.render(&src)))?;
    if let Some(limit) = opts.max_build {
        let ms = began.elapsed().as_secs_f64() * 1000.0;
        if ms > limit { return Err(Failure::Budget(format!("CPU build {ms:.3} ms exceeds {limit:.3} ms"))); }
    }
    if let Some(view) = &opts.view {
        let name = compiled.modules.iter().flat_map(|m| &m.items).find_map(|it| {
            if let loft_parse::ast::Item::Camera(c) = it { Some(c.name.name.as_str()) } else { None }
        }).unwrap_or("Main");
        if !view.eq_ignore_ascii_case(name) { return Err(Failure::Usage(format!("the compiled scene exports one view, {name}"))); }
    }
    let prog = compiled.prog();
    let live = opts.live.iter().map(|(name, value)| {
        let key = loft_passes::param_key(&compiled.modules, name).map_err(|d| Failure::Compile(d.render(&src)))?;
        Ok((prog.param_word(&key).ok_or_else(|| Failure::Usage(format!("no live scalar param {name}")))?, *value))
    }).collect::<Result<Vec<_>, Failure>>()?;
    let g = native::gpu().map_err(Failure::Device)?;
    if opts.max_frame.is_some() { budget::timestamps(g.timestamps)?; }
    if !program.dispatches.is_empty() {
        let sampled = native::sample_motion_with_params(&g, &program, opts.start, &live).map_err(Failure::Device)?;
        if sampled.iter().any(|s| !s.fields.is_empty()) {
            program = loft_passes::compile_snapshot_aov(&src, set, &sampled, opts.aov).map_err(|d| Failure::Compile(d.render(&src)))?.0;
        }
    }
    let loaded = Loaded::with_policy(&g, &program, opts.size, None, opts.aov, opts.variant).map_err(Failure::Device)?;
    for (word, value) in live { loaded.set_param_word(word, value).map_err(Failure::Usage)?; }
    for (name, path) in &opts.tables {
        let decl = program.compute.tables.get(name).and_then(|id| program.compute.bundle.tables.get(id.0 as usize))
            .ok_or_else(|| Failure::Usage(format!("unknown input table {name}")))?;
        let bytes = std::fs::read(path).map_err(|e| Failure::Usage(format!("{}: {e}", path.display())))?;
        let stride = decl.stride_bytes as usize;
        if stride == 0 || bytes.is_empty() || !bytes.len().is_multiple_of(stride) || bytes.len() / stride > decl.capacity as usize {
            return Err(Failure::Usage(format!("{name} needs 1..={} whole {stride}-byte rows", decl.capacity)));
        }
        loaded.write_table(name, 0, &bytes).map_err(Failure::Device)?;
    }
    if let Some((pass, count)) = &opts.preroll {
        let end = wave(&loaded, "--preroll", pass)?;
        let omit: Vec<_> = loaded.pass_waves().iter().filter_map(|(_, w, _)| (*w > end).then_some(*w)).collect();
        for _ in 0..*count { loaded.try_frame_omitting(&g, opts.start, opts.samples, &omit).map_err(Failure::Device)?; }
    }
    if let Some(ms) = loaded.stats.load_bake_gpu_ms {
        println!("load bake and mips {ms:.3} ms GPU, {} dispatches", loaded.stats.load_bake_commands);
    }
    let pixels = if let Some(rows) = opts.band_rows {
        use loft_passes::program::{AuthoredRun, Pass};
        let mut waves = Vec::new();
        for pass in &program.passes {
            if let Pass::Authored(a) = pass && matches!(a.run, AuthoredRun::FullScreen { .. }) {
                waves.push(wave(&loaded, "--band-rows", &a.label)?);
            }
        }
        if waves.is_empty() { return Err(Failure::Usage("--band-rows needs a full-screen pass".into())); }
        loaded.try_frame_banded(&g, opts.start, opts.samples, rows, &waves, healthy).map_err(Failure::Device)?;
        loaded.pixels(&g).map_err(Failure::Device)?
    } else {
        let (pixels, ms) = frame(&g, &loaded, opts, opts.start)?;
        if let Some((ms, limit)) = ms.zip(opts.max_frame) { budget::measured(ms, limit)?; }
        pixels
    };
    Ok(pixels)
}

fn wave(loaded: &Loaded, option: &str, name: &str) -> Result<u16, Failure> {
    let mut ids = loaded.pass_waves().iter().filter_map(|(n, w, _)| (n == name).then_some(*w));
    match (ids.next(), ids.next()) {
        (Some(w), None) => Ok(w),
        _ => Err(Failure::Usage(format!("{option} needs a unique pass name, got {name}"))),
    }
}

fn frame(g: &Gpu, loaded: &Loaded, opts: &Options, t: f32) -> Result<(Vec<u8>, Option<f64>), Failure> {
    let (first, last, count) = match &opts.repeat {
        None => (0, u16::MAX, 1),
        Some((a, b, n)) => {
            let (lo, hi) = (wave(loaded, "--repeat", a)?, wave(loaded, "--repeat", b)?);
            if lo > hi { return Err(Failure::Usage("--repeat requires passes in schedule order".into())); }
            (lo, hi, *n)
        }
    };
    let end = loaded.pass_waves().iter().map(|p| p.1).max().unwrap_or(0);
    let mut ms = 0.;
    for i in 0..count {
        let omit: Vec<_> = (0..=end).filter(|&w| (i > 0 && w < first) || (i + 1 < count && w > last)).collect();
        loaded.try_frame_omitting(g, t, opts.samples, &omit).map_err(Failure::Device)?;
        if opts.max_frame.is_some() {
            ms += loaded.gpu_ms(g).map_err(Failure::Device)?.ok_or_else(|| Failure::Device("GPU timestamps are unavailable".into()))?.0;
        } else if i % 4 == 3 && i + 1 < count {
            g.device.poll(wgpu::PollType::Wait { submission_index: None, timeout: None }).map_err(|e| Failure::Device(e.to_string()))?;
        }
    }
    Ok((loaded.pixels(g).map_err(Failure::Device)?, opts.max_frame.map(|_| ms)))
}

fn save(opts: &Options, pixels: &[u8]) -> Result<(), Failure> {
    match opts.out.extension().and_then(|x| x.to_str()) {
        Some("png") => write_png(&opts.out, opts.size, pixels).map_err(Failure::Usage),
        Some("webp") => loft_cli::write_still(&opts.out, opts.size, pixels).map_err(Failure::Device),
        _ => Err(Failure::Usage("render --out requires a .png or .webp file".into())),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn still_accepts_diagnostic_aov() {
        let args = ["scene.loft", "--out", "out.png", "--aov", "lipschitz_ratio"].map(str::to_owned);
        assert_eq!(Options::read(&args).unwrap().aov, Aov::LipschitzRatio);
    }
}
