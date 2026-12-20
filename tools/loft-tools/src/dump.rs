//! Run a scene offscreen and export or stream named GPU buffer tables (JSON, raw f32, or WAV),
//! with exact `(tick, sample_offset, table, value)` WAV non-finite attribution and `--blame-nan` wave bisection.
use crate::{
    dag::{Session, StepOutcome, StepSpec, Warnings, parse_omit_passes, parse_overrides, resolve_omit_waves},
    nan_blame::{self, NanBlameReport},
    render::pack_table_rows,
};
use loft_native::Loaded;
use serde_json::{Value, json};
use std::{
    fs::{self, File},
    io::{BufWriter, Seek, SeekFrom, Write},
    path::{Path, PathBuf},
};

pub const USAGE: &str = "loft-tools dump SCENE.loft (--table NAME=PATH | --table NAME --out PATH | --table NAME --wav PATH) ...
  [--stream] [--wav OUT.wav] [--format f32|wav|wav32f|json] [--frames N] [--fps F] [--start S]
  [--rate HZ] [--channels C] [--samples-per-frame N] [--trim-leading-samples N] [--postroll-frames N]
  [--size WxH] [--tables NAME=PATH.json|MAP.json] [--set K=V] [--live K=V] [--skip-render] [--omit-pass NAME]
  [--blame-nan] [--json]";

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Format {
    Raw,
    WavPcm24,
    WavF32,
    Json,
}

impl Format {
    fn parse(format: Option<&str>, out: &Path) -> Result<Self, String> {
        match format.or_else(|| out.extension().and_then(|ext| ext.to_str())) {
            Some("f32" | "bin" | "raw") | None => Ok(Self::Raw),
            Some("wav" | "pcm24") => Ok(Self::WavPcm24),
            Some("wav32f" | "f32wav") => Ok(Self::WavF32),
            Some("json") => Ok(Self::Json),
            Some(other) => Err(format!("unknown dump format `{other}`")),
        }
    }

    fn is_wav(self) -> bool {
        matches!(self, Self::WavPcm24 | Self::WavF32)
    }
}

#[derive(Clone, Debug)]
struct TableOutput {
    table: String,
    path: PathBuf,
    format: Format,
}

/// Exact location of a non-finite audio sample observed during WAV streaming.
#[derive(Clone, Debug)]
pub(crate) struct NonFiniteWavSample {
    pub tick: u32,
    pub sample_offset: u64,
    pub channel: u16,
    pub table_word_idx: usize,
    pub table: String,
    pub value: f32,
}

impl NonFiniteWavSample {
    pub(crate) fn message(&self) -> String {
        format!(
            "non-finite audio sample in WAV stream: tick={}, sample_offset={}, table={}, value={} (channel={}, table_idx={}, bits=0x{:08x})",
            self.tick,
            self.sample_offset,
            self.table,
            nan_blame::format_non_finite(self.value),
            self.channel,
            self.table_word_idx,
            self.value.to_bits(),
        )
    }

    pub(crate) fn to_json(&self) -> Value {
        json!({
            "tick": self.tick,
            "sample_offset": self.sample_offset,
            "channel": self.channel,
            "table_word_idx": self.table_word_idx,
            "table": self.table,
            "value": nan_blame::format_non_finite(self.value),
            "bits": format!("0x{:08x}", self.value.to_bits()),
        })
    }
}

#[derive(Clone, Debug)]
pub(crate) enum WavPushError {
    NonFinite(NonFiniteWavSample),
    Other(String),
}

impl WavPushError {
    pub(crate) fn into_message(self) -> String {
        match self {
            Self::NonFinite(sample) => sample.message(),
            Self::Other(msg) => msg,
        }
    }
}

/// Slice a per-frame interleaved f32 audio table block down to the exact video-frame sample count
/// when the table capacity is padded above `rate / fps`.
pub(crate) fn frame_audio_slice(
    bytes: &[u8],
    rate: u32,
    fps: f64,
    channels: u16,
    explicit_spf: Option<usize>,
) -> Result<&[u8], String> {
    let frame_bytes = usize::from(channels) * 4;
    if frame_bytes == 0 || !bytes.len().is_multiple_of(frame_bytes) {
        return Err(format!(
            "audio table byte length {} is not a multiple of {} bytes per sample frame",
            bytes.len(),
            frame_bytes
        ));
    }
    if let Some(spf) = explicit_spf {
        let want = spf
            .checked_mul(frame_bytes)
            .ok_or("samples-per-frame byte size overflow")?;
        if bytes.len() < want {
            return Err(format!(
                "audio table has {} sample frames, fewer than --samples-per-frame {spf}",
                bytes.len() / frame_bytes
            ));
        }
        return Ok(&bytes[..want]);
    }
    let ratio = f64::from(rate) / fps;
    if ratio.is_finite() && ratio >= 1.0 && (ratio - ratio.round()).abs() < 1e-6 {
        let want = (ratio.round() as usize) * frame_bytes;
        if bytes.len() >= want {
            return Ok(&bytes[..want]);
        }
    }
    Ok(bytes)
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum WavEncoding {
    Pcm24,
    Float32,
}

/// O(1)-memory streaming RIFF WAV writer with leading-sample lookahead trim and optional sample cap.
pub(crate) struct StreamingWavWriter {
    path: PathBuf,
    writer: BufWriter<File>,
    rate: u32,
    channels: u16,
    encoding: WavEncoding,
    remaining_trim: usize,
    max_samples: Option<u64>,
    written_samples: u64,
}

impl StreamingWavWriter {
    pub(crate) fn create(
        path: &Path,
        rate: u32,
        channels: u16,
        encoding: WavEncoding,
        trim_leading_samples: usize,
        max_samples: Option<u64>,
    ) -> Result<Self, String> {
        if rate == 0 || channels == 0 {
            return Err("WAV requires positive sample rate and channel count".into());
        }
        if let Some(parent) = path.parent().filter(|p| !p.as_os_str().is_empty()) {
            fs::create_dir_all(parent).map_err(|e| format!("{}: {e}", parent.display()))?;
        }
        let file = File::create(path).map_err(|e| format!("{}: {e}", path.display()))?;
        let mut writer = BufWriter::new(file);
        let placeholder = wav_header(rate, channels, encoding, 0)?;
        writer
            .write_all(&placeholder)
            .map_err(|e| format!("{}: {e}", path.display()))?;
        Ok(Self {
            path: path.to_path_buf(),
            writer,
            rate,
            channels,
            encoding,
            remaining_trim: trim_leading_samples,
            max_samples,
            written_samples: 0,
        })
    }

    pub(crate) fn push_f32_bytes_at(
        &mut self,
        table: &str,
        tick: u32,
        bytes: &[u8],
    ) -> Result<(), WavPushError> {
        let ch_count = usize::from(self.channels);
        let frame_bytes = ch_count * 4;
        if !bytes.len().is_multiple_of(frame_bytes) {
            return Err(WavPushError::Other(
                "WAV table must contain whole interleaved sample frames".into(),
            ));
        }
        let total_frames = bytes.len() / frame_bytes;
        let skip = self.remaining_trim.min(total_frames);
        self.remaining_trim -= skip;
        let avail = total_frames - skip;
        if avail == 0 {
            return Ok(());
        }
        let take = match self.max_samples {
            Some(cap) => {
                let rem = cap.saturating_sub(self.written_samples);
                usize::try_from(rem).map_or(avail, |r| r.min(avail))
            }
            None => avail,
        };
        if take == 0 {
            return Ok(());
        }
        let slice = &bytes[skip * frame_bytes..(skip + take) * frame_bytes];
        let make_err = |word_i: usize, x: f32| -> WavPushError {
            let frame_in_slice = word_i / ch_count;
            let channel = (word_i % ch_count) as u16;
            let sample_offset = self.written_samples + frame_in_slice as u64;
            let table_word_idx = (skip + frame_in_slice) * ch_count + (word_i % ch_count);
            WavPushError::NonFinite(NonFiniteWavSample {
                tick,
                sample_offset,
                channel,
                table_word_idx,
                table: table.to_owned(),
                value: x,
            })
        };
        match self.encoding {
            WavEncoding::Pcm24 => {
                for (word_i, chunk) in slice.as_chunks::<4>().0.iter().enumerate() {
                    let x = f32::from_le_bytes(*chunk);
                    if !x.is_finite() {
                        return Err(make_err(word_i, x));
                    }
                    let pcm = (f64::from(x.clamp(-1.0, 1.0)) * 8_388_607.0).round() as i32;
                    self.writer
                        .write_all(&pcm.to_le_bytes()[..3])
                        .map_err(|e| WavPushError::Other(format!("{}: {e}", self.path.display())))?;
                }
            }
            WavEncoding::Float32 => {
                for (word_i, chunk) in slice.as_chunks::<4>().0.iter().enumerate() {
                    let x = f32::from_le_bytes(*chunk);
                    if !x.is_finite() {
                        return Err(make_err(word_i, x));
                    }
                }
                self.writer
                    .write_all(slice)
                    .map_err(|e| WavPushError::Other(format!("{}: {e}", self.path.display())))?;
            }
        }
        self.written_samples += take as u64;
        Ok(())
    }

    #[cfg(test)]
    pub(crate) fn push_f32_bytes(&mut self, bytes: &[u8]) -> Result<(), String> {
        self.push_f32_bytes_at("<wav>", 0, bytes)
            .map_err(WavPushError::into_message)
    }

    pub(crate) fn finish(self) -> Result<u64, String> {
        let path = self.path;
        let mut file = self
            .writer
            .into_inner()
            .map_err(|e| format!("{}: {}", path.display(), e.error()))?;
        let header = wav_header(self.rate, self.channels, self.encoding, self.written_samples)?;
        file.seek(SeekFrom::Start(0))
            .and_then(|_| file.write_all(&header))
            .and_then(|_| file.flush())
            .map_err(|e| format!("{}: {e}", path.display()))?;
        Ok(self.written_samples)
    }
}

fn wav_header(
    rate: u32,
    channels: u16,
    encoding: WavEncoding,
    sample_frames: u64,
) -> Result<Vec<u8>, String> {
    match encoding {
        WavEncoding::Pcm24 => {
            const HEADER_SIZE: u32 = 44;
            let block_align = channels
                .checked_mul(3)
                .ok_or("WAV channel count exceeds RIFF limits")?;
            let byte_rate = rate
                .checked_mul(u32::from(block_align))
                .ok_or("WAV byte rate exceeds RIFF limits")?;
            let data_size = u32::try_from(
                sample_frames
                    .checked_mul(u64::from(block_align))
                    .ok_or("WAV data exceeds RIFF limits")?,
            )
            .map_err(|_| "WAV data exceeds RIFF limits")?;
            let riff_size = data_size
                .checked_add(HEADER_SIZE - 8)
                .ok_or("WAV file exceeds RIFF limits")?;
            let mut h = Vec::with_capacity(HEADER_SIZE as usize);
            h.extend(b"RIFF");
            h.extend(riff_size.to_le_bytes());
            h.extend(b"WAVEfmt ");
            h.extend(16_u32.to_le_bytes());
            h.extend(1_u16.to_le_bytes()); // WAVE_FORMAT_PCM
            h.extend(channels.to_le_bytes());
            h.extend(rate.to_le_bytes());
            h.extend(byte_rate.to_le_bytes());
            h.extend(block_align.to_le_bytes());
            h.extend(24_u16.to_le_bytes());
            h.extend(b"data");
            h.extend(data_size.to_le_bytes());
            Ok(h)
        }
        WavEncoding::Float32 => {
            const HEADER_SIZE: u32 = 58;
            let block_align = channels
                .checked_mul(4)
                .ok_or("WAV channel count exceeds RIFF limits")?;
            let byte_rate = rate
                .checked_mul(u32::from(block_align))
                .ok_or("WAV byte rate exceeds RIFF limits")?;
            let data_size = u32::try_from(
                sample_frames
                    .checked_mul(u64::from(block_align))
                    .ok_or("WAV data exceeds RIFF limits")?,
            )
            .map_err(|_| "WAV data exceeds RIFF limits")?;
            let riff_size = data_size
                .checked_add(HEADER_SIZE - 8)
                .ok_or("WAV file exceeds RIFF limits")?;
            let frames_u32 = u32::try_from(sample_frames)
                .map_err(|_| "WAV sample count exceeds RIFF limits")?;
            let mut h = Vec::with_capacity(HEADER_SIZE as usize);
            h.extend(b"RIFF");
            h.extend(riff_size.to_le_bytes());
            h.extend(b"WAVEfmt ");
            h.extend(18_u32.to_le_bytes());
            h.extend(3_u16.to_le_bytes()); // WAVE_FORMAT_IEEE_FLOAT
            h.extend(channels.to_le_bytes());
            h.extend(rate.to_le_bytes());
            h.extend(byte_rate.to_le_bytes());
            h.extend(block_align.to_le_bytes());
            h.extend(32_u16.to_le_bytes());
            h.extend(0_u16.to_le_bytes());
            h.extend(b"fact");
            h.extend(4_u32.to_le_bytes());
            h.extend(frames_u32.to_le_bytes());
            h.extend(b"data");
            h.extend(data_size.to_le_bytes());
            Ok(h)
        }
    }
}

/// Load a table-upload specification from either `NAME=PATH` or `PATH` (JSON map or `{table, rows}`).
pub(crate) fn load_table_spec(spec: &str) -> Result<Vec<(String, Vec<u8>)>, String> {
    if let Some((name, path_str)) = spec.split_once('=') {
        if name.is_empty() || path_str.is_empty() {
            return Err(format!("invalid table upload `{spec}` (expected NAME=PATH)"));
        }
        return Ok(vec![(
            name.to_owned(),
            read_single_table_file(Path::new(path_str), Some(name))?,
        )]);
    }
    let path = Path::new(spec);
    let data: Value = serde_json::from_slice(&fs::read(path).map_err(|e| format!("{spec}: {e}"))?)
        .map_err(|e| format!("{spec}: {e}"))?;
    if let (Some(name), Some(rows)) = (data.get("table").and_then(Value::as_str), data.get("rows")) {
        return Ok(vec![(name.to_owned(), pack_table_rows(rows)?)]);
    }
    let obj = data.as_object().ok_or_else(|| {
        format!("{spec}: --tables needs NAME=PATH, a table map, or {{table, rows}}")
    })?;
    let mut out = Vec::with_capacity(obj.len());
    for (name, val) in obj {
        let bytes = if let Some(p) = val.as_str() {
            read_single_table_file(Path::new(p), Some(name))?
        } else {
            pack_table_rows(val)?
        };
        out.push((name.clone(), bytes));
    }
    Ok(out)
}

pub(crate) fn read_single_table_file(path: &Path, expected_name: Option<&str>) -> Result<Vec<u8>, String> {
    let raw = fs::read(path).map_err(|e| format!("{}: {e}", path.display()))?;
    if matches!(
        path.extension().and_then(|e| e.to_str()),
        Some("bin" | "f32" | "raw")
    ) {
        return Ok(raw);
    }
    let data: Value = serde_json::from_slice(&raw).map_err(|e| format!("{}: {e}", path.display()))?;
    if data.is_array() {
        return pack_table_rows(&data);
    }
    if let Some(rows) = data.get("rows") {
        return pack_table_rows(rows);
    }
    if let Some(name) = expected_name
        && let Some(rows) = data.get(name)
    {
        return pack_table_rows(rows);
    }
    Err(format!(
        "{}: expected JSON array, {{rows}}, or object containing table key",
        path.display()
    ))
}

/// Upload initial tables from a JSON `args.tables` field (map, array of `NAME=PATH`, or path string)
/// directly into a `Loaded` instance, zero-padding fixed-capacity tables cleanly.
pub(crate) fn upload_tables_value(
    loaded: &Loaded,
    program: &loft_passes::program::Program,
    val: &Value,
    resolve_path: impl Fn(&str) -> PathBuf,
) -> Result<(), String> {
    let mut uploads: Vec<(String, Vec<u8>)> = Vec::new();
    if let Some(s) = val.as_str() {
        if let Some((name, p)) = s.split_once('=') {
            uploads.push((
                name.to_owned(),
                read_single_table_file(&resolve_path(p), Some(name))?,
            ));
        } else {
            let p = resolve_path(s);
            uploads.extend(load_table_spec(&p.to_string_lossy())?);
        }
    } else if let Some(arr) = val.as_array() {
        for item in arr {
            let s = item
                .as_str()
                .ok_or("tables array entries must be `NAME=PATH` or `MAP.json` strings")?;
            if let Some((name, p)) = s.split_once('=') {
                uploads.push((
                    name.to_owned(),
                    read_single_table_file(&resolve_path(p), Some(name))?,
                ));
            } else {
                let p = resolve_path(s);
                uploads.extend(load_table_spec(&p.to_string_lossy())?);
            }
        }
    } else if let Some(obj) = val.as_object() {
        for (name, v) in obj {
            let bytes = if let Some(p) = v.as_str() {
                read_single_table_file(&resolve_path(p), Some(name))?
            } else {
                pack_table_rows(v)?
            };
            uploads.push((name.clone(), bytes));
        }
    } else {
        return Err("tables must be a path string, array of NAME=PATH, or object map".into());
    }
    write_uploads(loaded, program, uploads)
}

pub(crate) fn write_uploads(
    loaded: &Loaded,
    program: &loft_passes::program::Program,
    uploads: Vec<(String, Vec<u8>)>,
) -> Result<(), String> {
    for (name, mut bytes) in uploads {
        if let Some(decl) = program
            .compute
            .tables
            .get(name.as_str())
            .and_then(|id| program.compute.bundle.tables.get(id.0 as usize))
            .filter(|d| d.stride_bytes > 0 && d.capacity > 0)
        {
            let stride = decl.stride_bytes as usize;
            let capacity = stride
                .checked_mul(decl.capacity as usize)
                .ok_or("table byte capacity overflow")?;
            if bytes.len() > capacity || !bytes.len().is_multiple_of(stride) {
                return Err(format!(
                    "table `{name}` upload requires whole {stride}-byte rows, up to {} rows (got {} bytes)",
                    decl.capacity,
                    bytes.len()
                ));
            }
            bytes.resize(capacity, 0);
        }
        loaded.write_table(&name, 0, &bytes)?;
    }
    Ok(())
}

struct DumpConfig {
    outputs: Vec<TableOutput>,
    uploads: Vec<String>,
    inline_tables: Option<Value>,
    overrides: Vec<(String, f64)>,
    live: Vec<(String, f32)>,
    size: (u32, u32),
    frames: u32,
    postroll_frames: u32,
    fps: f64,
    start: f64,
    rate: u32,
    channels: u16,
    samples_per_frame: Option<usize>,
    trim_leading_samples: usize,
    stream: bool,
    skip_render: bool,
    omit_passes: Vec<String>,
    blame_nan: bool,
    as_json: bool,
}

fn parse_size_str(s: &str) -> Result<(u32, u32), String> {
    let (w, h) = s.split_once('x').ok_or_else(|| format!("size `{s}` must be WxH"))?;
    let w = w.parse::<u32>().map_err(|_| format!("invalid width `{w}`"))?;
    let h = h.parse::<u32>().map_err(|_| format!("invalid height `{h}`"))?;
    if w == 0 || h == 0 {
        return Err("size must be positive".into());
    }
    Ok((w, h))
}

fn parse_live_kv(kv: &str) -> Result<(String, f32), String> {
    let (k, v) = kv.split_once('=').ok_or("--live needs NAME=VALUE")?;
    if k.is_empty() {
        return Err("--live needs NAME=VALUE".into());
    }
    let val: f32 = v
        .parse()
        .map_err(|_| format!("--live {k}: `{v}` is not a finite number"))?;
    if !val.is_finite() {
        return Err(format!("--live {k}: `{v}` must be finite"));
    }
    Ok((k.to_owned(), val))
}

fn prepare_dump_instance(
    session: &mut Session,
    scene: &Path,
    cfg: &DumpConfig,
    resolve_upload: &impl Fn(&str) -> PathBuf,
    warnings: &mut Warnings,
) -> Result<(std::sync::Arc<crate::dag::CompiledEntry>, Loaded), String> {
    let (entry, loaded) = session.load_fresh_schedule(scene, &cfg.overrides, cfg.size)?;
    warnings.check_bound(entry.global_l_max);
    for (word, value) in warnings.live_words(&entry, &cfg.live)? {
        loaded.set_param_word(word, value)?;
    }
    for spec in &cfg.uploads {
        let loaded_uploads = if let Some((name, p)) = spec.split_once('=') {
            vec![(
                name.to_owned(),
                read_single_table_file(&resolve_upload(p), Some(name))?,
            )]
        } else {
            let p = resolve_upload(spec);
            load_table_spec(&p.to_string_lossy())?
        };
        write_uploads(&loaded, &entry.program, loaded_uploads)?;
    }
    if let Some(val) = &cfg.inline_tables {
        upload_tables_value(&loaded, &entry.program, val, resolve_upload)?;
    }
    Ok((entry, loaded))
}

struct DumpBlameCtx<'a> {
    pass_waves: &'a [(String, u16, bool)],
    base_omit_waves: &'a [u16],
    scan_specs: &'a [nan_blame::TableScanSpec],
    fail_tick: u32,
    focus_table: Option<&'a str>,
}

fn blame_dump_nan(
    session: &mut Session,
    scene: &Path,
    cfg: &DumpConfig,
    resolve_upload: &impl Fn(&str) -> PathBuf,
    ctx: &DumpBlameCtx<'_>,
) -> Result<Option<NanBlameReport>, String> {
    nan_blame::bisect_wave_for_nan(ctx.pass_waves, ctx.base_omit_waves, ctx.fail_tick, |tick_limit, omit_last| {
        let mut quiet = Warnings::default();
        let (_, probe_loaded) =
            prepare_dump_instance(session, scene, cfg, resolve_upload, &mut quiet)?;
        let gpu = session.gpu()?;
        for idx in 0..tick_limit {
            let t = (cfg.start + f64::from(idx) / cfg.fps) as f32;
            if ctx.base_omit_waves.is_empty() {
                probe_loaded.try_frame_samples(gpu, t, 1)?;
            } else {
                probe_loaded.try_frame_omitting(gpu, t, 1, ctx.base_omit_waves)?;
            }
        }
        let t_last = (cfg.start + f64::from(tick_limit) / cfg.fps) as f32;
        if omit_last.is_empty() {
            probe_loaded.try_frame_samples(gpu, t_last, 1)?;
        } else {
            probe_loaded.try_frame_omitting(gpu, t_last, 1, omit_last)?;
        }
        Ok(nan_blame::scan_loaded_tables(gpu, &probe_loaded, ctx.scan_specs, ctx.focus_table)
            .into_iter()
            .next())
    })
}

fn execute_dump(
    session: &mut Session,
    scene: &Path,
    cfg: &DumpConfig,
    resolve_upload: impl Fn(&str) -> PathBuf,
) -> Result<(Vec<String>, Value), String> {
    if cfg.outputs.is_empty() {
        return Err("dump requires at least one table output (--table NAME=PATH or --table NAME --out/--wav PATH)".into());
    }
    if cfg.frames == 0 || !cfg.fps.is_finite() || cfg.fps <= 0.0 || !cfg.start.is_finite() {
        return Err("dump requires positive --frames and --fps and finite --start".into());
    }
    if cfg.rate == 0 || cfg.channels == 0 {
        return Err("dump requires positive --rate and --channels".into());
    }
    let total_frames = cfg
        .frames
        .checked_add(cfg.postroll_frames)
        .ok_or("frames + postroll_frames overflow")?;
    let last_t = cfg.start + f64::from(total_frames - 1) / cfg.fps;
    if !(last_t as f32).is_finite() {
        return Err("dump frame time is non-finite".into());
    }

    let mut warnings = Warnings::default();
    let (entry, loaded) =
        prepare_dump_instance(session, scene, cfg, &resolve_upload, &mut warnings)?;
    let pass_waves = loaded.pass_waves().to_vec();
    let scan_specs = nan_blame::float_table_specs(&entry);
    let omit_waves = resolve_omit_waves(&pass_waves, cfg.skip_render, &cfg.omit_passes)?;

    // Determine exact sample-count cap when compensating lookahead trim with postroll frames.
    let wav_max_samples = if cfg.stream && cfg.trim_leading_samples > 0 && cfg.postroll_frames > 0 {
        if let Some(spf) = cfg.samples_per_frame {
            Some(u64::from(cfg.frames) * spf as u64)
        } else {
            let ratio = f64::from(cfg.rate) / cfg.fps;
            if ratio.is_finite() && ratio >= 1.0 && (ratio - ratio.round()).abs() < 1e-6 {
                Some(u64::from(cfg.frames) * ratio.round() as u64)
            } else {
                None
            }
        }
    } else {
        None
    };

    let mut stream_wavs: Vec<(String, StreamingWavWriter)> = Vec::new();
    let mut stream_raws: Vec<(String, PathBuf, BufWriter<File>)> = Vec::new();
    let mut final_outputs: Vec<&TableOutput> = Vec::new();

    for out in &cfg.outputs {
        if cfg.stream && out.format.is_wav() {
            let enc = match out.format {
                Format::WavPcm24 => WavEncoding::Pcm24,
                Format::WavF32 => WavEncoding::Float32,
                Format::Raw | Format::Json => unreachable!(),
            };
            stream_wavs.push((
                out.table.clone(),
                StreamingWavWriter::create(
                    &out.path,
                    cfg.rate,
                    cfg.channels,
                    enc,
                    cfg.trim_leading_samples,
                    wav_max_samples,
                )?,
            ));
        } else if cfg.stream && out.format == Format::Raw {
            if let Some(parent) = out.path.parent().filter(|p| !p.as_os_str().is_empty()) {
                fs::create_dir_all(parent).map_err(|e| format!("{}: {e}", parent.display()))?;
            }
            let file = File::create(&out.path).map_err(|e| format!("{}: {e}", out.path.display()))?;
            stream_raws.push((out.table.clone(), out.path.clone(), BufWriter::new(file)));
        } else {
            final_outputs.push(out);
        }
    }

    let mut stream_non_finite: Option<NonFiniteWavSample> = None;
    {
        let gpu = session.gpu()?;
        'frames: for index in 0..total_frames {
            let t = (cfg.start + f64::from(index) / cfg.fps) as f32;
            if omit_waves.is_empty() {
                loaded.try_frame_samples(gpu, t, 1)?;
            } else {
                loaded.try_frame_omitting(gpu, t, 1, &omit_waves)?;
            }
            for (table, writer) in &mut stream_wavs {
                let bytes = loaded.read_table_bytes(gpu, table)?;
                let slice = frame_audio_slice(
                    &bytes,
                    cfg.rate,
                    cfg.fps,
                    cfg.channels,
                    cfg.samples_per_frame,
                )?;
                if let Err(err) = writer.push_f32_bytes_at(table, index, slice) {
                    match err {
                        WavPushError::NonFinite(sample) => {
                            stream_non_finite = Some(sample);
                            break 'frames;
                        }
                        WavPushError::Other(msg) => return Err(msg),
                    }
                }
            }
            for (table, path, writer) in &mut stream_raws {
                let bytes = loaded.read_table_bytes(gpu, table)?;
                writer
                    .write_all(&bytes)
                    .map_err(|e| format!("{}: {e}", path.display()))?;
            }
        }
    }

    if let Some(sample) = stream_non_finite {
        let blame = if cfg.blame_nan {
            blame_dump_nan(
                session,
                scene,
                cfg,
                &resolve_upload,
                &DumpBlameCtx {
                    pass_waves: &pass_waves,
                    base_omit_waves: &omit_waves,
                    scan_specs: &scan_specs,
                    fail_tick: sample.tick,
                    focus_table: Some(&sample.table),
                },
            )?
        } else {
            None
        };
        if cfg.as_json {
            let payload = json!({
                "ok": false,
                "finite_ok": false,
                "error": sample.message(),
                "wav_non_finite": sample.to_json(),
                "nan_blame": blame.as_ref().map(NanBlameReport::to_json),
            });
            println!("{}", serde_json::to_string_pretty(&payload).map_err(|e| e.to_string())?);
        }
        return Err(match blame {
            Some(b) => format!("{} | blame-nan: {}", sample.message(), b.summary()),
            None => sample.message(),
        });
    }

    let mut written_wav_samples: Vec<u64> = Vec::new();
    for (_, writer) in stream_wavs {
        written_wav_samples.push(writer.finish()?);
    }
    for (_, path, mut writer) in stream_raws {
        writer
            .flush()
            .map_err(|e| format!("{}: {e}", path.display()))?;
    }

    let last_tick = total_frames - 1;
    let mut deferred_non_finite: Option<(String, usize, f32, String)> = None;
    {
        let gpu = session.gpu()?;
        for out in final_outputs {
            if let Some(parent) = out.path.parent().filter(|p| !p.as_os_str().is_empty()) {
                fs::create_dir_all(parent).map_err(|e| format!("{}: {e}", parent.display()))?;
            }
            match out.format {
                Format::Json => {
                    let values = loaded.read_table_f32(gpu, &out.table)?;
                    if let Some((idx, &val)) = values.iter().enumerate().find(|(_, v)| !v.is_finite())
                    {
                        let msg = format!(
                            "table `{}` contains non-finite f32 word at tick={}, first_idx={}, value={} (bits=0x{:08x}) that JSON cannot represent",
                            out.table,
                            last_tick,
                            idx,
                            nan_blame::format_non_finite(val),
                            val.to_bits(),
                        );
                        deferred_non_finite = Some((out.table.clone(), idx, val, msg));
                        break;
                    }
                    let json = serde_json::to_vec(&values).map_err(|e| e.to_string())?;
                    fs::write(&out.path, json)
                        .map_err(|e| format!("{}: {e}", out.path.display()))?;
                }
                Format::Raw => {
                    let bytes = loaded.read_table_bytes(gpu, &out.table)?;
                    fs::write(&out.path, bytes)
                        .map_err(|e| format!("{}: {e}", out.path.display()))?;
                }
                Format::WavPcm24 | Format::WavF32 => {
                    let bytes = loaded.read_table_bytes(gpu, &out.table)?;
                    let enc = match out.format {
                        Format::WavPcm24 => WavEncoding::Pcm24,
                        Format::WavF32 => WavEncoding::Float32,
                        Format::Raw | Format::Json => unreachable!(),
                    };
                    let mut writer = StreamingWavWriter::create(
                        &out.path,
                        cfg.rate,
                        cfg.channels,
                        enc,
                        cfg.trim_leading_samples,
                        None,
                    )?;
                    if let Err(err) = writer.push_f32_bytes_at(&out.table, last_tick, &bytes) {
                        match err {
                            WavPushError::NonFinite(sample) => {
                                deferred_non_finite = Some((
                                    sample.table.clone(),
                                    sample.table_word_idx,
                                    sample.value,
                                    sample.message(),
                                ));
                                break;
                            }
                            WavPushError::Other(msg) => return Err(msg),
                        }
                    }
                    written_wav_samples.push(writer.finish()?);
                }
            }
        }
    }

    if let Some((table, idx, val, msg)) = deferred_non_finite {
        let blame = if cfg.blame_nan {
            blame_dump_nan(
                session,
                scene,
                cfg,
                &resolve_upload,
                &DumpBlameCtx {
                    pass_waves: &pass_waves,
                    base_omit_waves: &omit_waves,
                    scan_specs: &scan_specs,
                    fail_tick: last_tick,
                    focus_table: Some(&table),
                },
            )?
        } else {
            None
        };
        if cfg.as_json {
            let payload = json!({
                "ok": false,
                "finite_ok": false,
                "error": msg,
                "table": table,
                "first_idx": idx,
                "value": nan_blame::format_non_finite(val),
                "nan_blame": blame.as_ref().map(NanBlameReport::to_json),
            });
            println!("{}", serde_json::to_string_pretty(&payload).map_err(|e| e.to_string())?);
        }
        return Err(match blame {
            Some(b) => format!("{msg} | blame-nan: {}", b.summary()),
            None => msg,
        });
    }

    let mut nan_blame_json = Value::Null;
    if cfg.blame_nan {
        let hits = {
            let gpu = session.gpu()?;
            nan_blame::scan_loaded_tables(gpu, &loaded, &scan_specs, None)
        };
        if let Some(first_hit) = hits.first() {
            let blame = blame_dump_nan(
                session,
                scene,
                cfg,
                &resolve_upload,
                &DumpBlameCtx {
                    pass_waves: &pass_waves,
                    base_omit_waves: &omit_waves,
                    scan_specs: &scan_specs,
                    fail_tick: last_tick,
                    focus_table: Some(&first_hit.table),
                },
            )?;
            if let Some(report) = blame {
                nan_blame_json = report.to_json();
                if cfg.as_json {
                    let payload = json!({
                        "ok": false,
                        "finite_ok": false,
                        "nan_blame": nan_blame_json,
                    });
                    println!(
                        "{}",
                        serde_json::to_string_pretty(&payload).map_err(|e| e.to_string())?
                    );
                }
                return Err(format!("non-finite float table detected | blame-nan: {}", report.summary()));
            }
        }
    }

    let artifacts: Vec<String> = cfg
        .outputs
        .iter()
        .map(|o| o.path.display().to_string())
        .collect();
    let metrics = json!({
        "ok": true,
        "finite_ok": true,
        "warnings": warnings,
        "frames": cfg.frames,
        "postroll_frames": cfg.postroll_frames,
        "fps": cfg.fps,
        "start": cfg.start,
        "stream": cfg.stream,
        "skip_render": cfg.skip_render,
        "omitted_waves": omit_waves,
        "wav_samples": written_wav_samples,
        "artifacts": artifacts,
        "nan_blame": nan_blame_json,
    });
    Ok((artifacts, metrics))
}

pub fn run(session: &mut Session, scene: &Path, step: &StepSpec) -> Result<StepOutcome, String> {
    let args = &step.args;
    let stream = args.get("stream").and_then(Value::as_bool).unwrap_or(false);
    let fmt_override = args.get("format").and_then(Value::as_str);
    let wav_arg = args.get("wav").and_then(Value::as_str);
    let out_arg = args.get("out").and_then(Value::as_str);
    let mut outputs = Vec::new();
    if let Some(table_val) = args.get("table") {
        if let Some(name) = table_val.as_str() {
            if let Some(wav_rel) = wav_arg {
                let p = session.resolve_out(wav_rel);
                let fmt = match fmt_override {
                    Some(f) => Format::parse(Some(f), &p)?,
                    None => Format::WavPcm24,
                };
                outputs.push(TableOutput { table: name.to_owned(), path: p, format: fmt });
            }
            if let Some(out_rel) = out_arg {
                let p = session.resolve_out(out_rel);
                let fmt = Format::parse(fmt_override, &p)?;
                outputs.push(TableOutput { table: name.to_owned(), path: p, format: fmt });
            }
        } else if let Some(map) = table_val.as_object() {
            for (name, path_v) in map {
                let rel = path_v
                    .as_str()
                    .ok_or_else(|| format!("table `{name}` output path must be a string"))?;
                let p = session.resolve_out(rel);
                let fmt = Format::parse(fmt_override, &p)?;
                outputs.push(TableOutput { table: name.clone(), path: p, format: fmt });
            }
        } else {
            return Err("dump `table` must be a table name string or {table: path} object".into());
        }
    }
    if let Some(extra) = args.get("outputs").and_then(Value::as_object) {
        for (name, path_v) in extra {
            let rel = path_v
                .as_str()
                .ok_or_else(|| format!("outputs `{name}` path must be a string"))?;
            let p = session.resolve_out(rel);
            let fmt = Format::parse(fmt_override, &p)?;
            outputs.push(TableOutput { table: name.clone(), path: p, format: fmt });
        }
    }

    let size = match args.get("size").and_then(Value::as_str) {
        Some(s) => parse_size_str(s)?,
        None => (64, 64),
    };
    let frames = args.get("frames").and_then(Value::as_u64).unwrap_or(1) as u32;
    let postroll_frames = args.get("postroll_frames").and_then(Value::as_u64).unwrap_or(0) as u32;
    let fps = args.get("fps").and_then(Value::as_f64).unwrap_or(60.0);
    let start = args.get("start").and_then(Value::as_f64).unwrap_or(0.0);
    let rate = args.get("rate").and_then(Value::as_u64).unwrap_or(48000) as u32;
    let default_ch = if stream || wav_arg.is_some() { 2 } else { 1 };
    let channels = args.get("channels").and_then(Value::as_u64).unwrap_or(default_ch) as u16;
    let samples_per_frame = args.get("samples_per_frame").and_then(Value::as_u64).map(|n| n as usize);
    let trim_leading_samples = args.get("trim_leading_samples").and_then(Value::as_u64).unwrap_or(0) as usize;
    let skip_render = args.get("skip_render").and_then(Value::as_bool).unwrap_or(false);
    let blame_nan = args.get("blame_nan").and_then(Value::as_bool).unwrap_or(false);
    let omit_passes = parse_omit_passes(args.get("omit_pass"))?;
    let overrides = args.get("set").map(parse_overrides).unwrap_or_default();
    let mut live = Vec::new();
    if let Some(obj) = args.get("live").and_then(Value::as_object) {
        for (k, v) in obj {
            if let Some(n) = v.as_f64() {
                live.push((k.clone(), n as f32));
            }
        }
        live.sort_by(|a, b| a.0.cmp(&b.0));
    }

    let cfg = DumpConfig {
        outputs,
        uploads: Vec::new(),
        inline_tables: args.get("tables").cloned(),
        overrides,
        live,
        size,
        frames,
        postroll_frames,
        fps,
        start,
        rate,
        channels,
        samples_per_frame,
        trim_leading_samples,
        stream,
        skip_render,
        omit_passes,
        blame_nan,
        as_json: false,
    };
    let out_dir = session.out_dir.clone();
    let (artifacts, metrics) = execute_dump(session, scene, &cfg, |p| {
        let pb = PathBuf::from(p);
        if pb.is_absolute() || pb.exists() { pb } else { out_dir.join(pb) }
    })?;
    Ok(StepOutcome {
        id: step.id.clone(),
        tool: step.tool.clone(),
        status: "ok".into(),
        elapsed_ms: 0.0,
        artifacts,
        metrics,
        message: None,
    })
}

pub fn cli(args: &[String]) -> Result<bool, String> {
    let mut args = args.to_vec();
    let overrides = loft_cli::overrides(&mut args)?;
    if overrides
        .iter()
        .any(|(key, value)| key.is_empty() || !value.is_finite())
    {
        return Err("--set expects a name and a finite value".into());
    }
    let (scene, rest) = args.split_first().ok_or(USAGE)?;
    let (cfg, _) = parse_cli_options(rest, overrides)?;
    let mut session = Session::new(PathBuf::from("out/loft_tools"))?;
    let (_, metrics) = execute_dump(&mut session, Path::new(scene), &cfg, |p| PathBuf::from(p))?;
    if cfg.as_json {
        println!(
            "{}",
            serde_json::to_string_pretty(&metrics).map_err(|e| e.to_string())?
        );
    }
    Ok(false)
}

fn parse_cli_options(
    options: &[String],
    overrides: Vec<(String, f64)>,
) -> Result<(DumpConfig, ()), String> {
    let mut primary_table: Option<String> = None;
    let mut out_path: Option<PathBuf> = None;
    let mut wav_path: Option<PathBuf> = None;
    let mut format_str: Option<String> = None;
    let mut table_pairs: Vec<(String, PathBuf)> = Vec::new();
    let mut uploads: Vec<String> = Vec::new();
    let mut live: Vec<(String, f32)> = Vec::new();
    let mut omit_passes: Vec<String> = Vec::new();
    let mut frames: u32 = 1;
    let mut postroll_frames: u32 = 0;
    let mut fps: f64 = 60.0;
    let mut start: f64 = 0.0;
    let mut rate: u32 = 48000;
    let mut channels: Option<u16> = None;
    let mut samples_per_frame: Option<usize> = None;
    let mut trim_leading_samples: usize = 0;
    let mut size: (u32, u32) = (64, 64);
    let mut stream = false;
    let mut skip_render = false;
    let mut blame_nan = false;
    let mut as_json = false;

    let mut i = 0;
    let next_val = |i: &mut usize, flag: &str| -> Result<&str, String> {
        let v = options
            .get(*i + 1)
            .filter(|a| !a.starts_with("--"))
            .ok_or_else(|| format!("{flag} requires a value"))?;
        *i += 2;
        Ok(v.as_str())
    };
    while i < options.len() {
        let flag = options[i].as_str();
        match flag {
            "--stream" => {
                stream = true;
                i += 1;
            }
            "--skip-render" => {
                skip_render = true;
                i += 1;
            }
            "--blame-nan" => {
                blame_nan = true;
                i += 1;
            }
            "--json" => {
                as_json = true;
                i += 1;
            }
            "--table" => {
                let v = next_val(&mut i, flag)?;
                if let Some((name, path)) = v.split_once('=') {
                    if name.is_empty() || path.is_empty() {
                        return Err(format!("invalid --table `{v}` (expected NAME=PATH)"));
                    }
                    table_pairs.push((name.to_owned(), PathBuf::from(path)));
                } else if primary_table.replace(v.to_owned()).is_some() {
                    return Err("duplicate bare --table (use --table NAME=PATH for multiple outputs)".into());
                }
            }
            "--out" => {
                let v = next_val(&mut i, flag)?;
                if out_path.replace(PathBuf::from(v)).is_some() {
                    return Err("duplicate dump option --out".into());
                }
            }
            "--wav" => {
                let v = next_val(&mut i, flag)?;
                if wav_path.replace(PathBuf::from(v)).is_some() {
                    return Err("duplicate dump option --wav".into());
                }
            }
            "--format" => {
                let v = next_val(&mut i, flag)?;
                if format_str.replace(v.to_owned()).is_some() {
                    return Err("duplicate dump option --format".into());
                }
            }
            "--frames" => {
                let v = next_val(&mut i, flag)?;
                frames = v.parse().map_err(|_| "invalid --frames")?;
            }
            "--postroll-frames" => {
                let v = next_val(&mut i, flag)?;
                postroll_frames = v.parse().map_err(|_| "invalid --postroll-frames")?;
            }
            "--fps" => {
                let v = next_val(&mut i, flag)?;
                fps = v.parse().map_err(|_| "invalid --fps")?;
            }
            "--start" => {
                let v = next_val(&mut i, flag)?;
                start = v.parse().map_err(|_| "invalid --start")?;
            }
            "--rate" => {
                let v = next_val(&mut i, flag)?;
                rate = v.parse().map_err(|_| "invalid --rate")?;
            }
            "--channels" => {
                let v = next_val(&mut i, flag)?;
                channels = Some(v.parse().map_err(|_| "invalid --channels")?);
            }
            "--samples-per-frame" => {
                let v = next_val(&mut i, flag)?;
                samples_per_frame = Some(v.parse().map_err(|_| "invalid --samples-per-frame")?);
            }
            "--trim-leading-samples" => {
                let v = next_val(&mut i, flag)?;
                trim_leading_samples = v.parse().map_err(|_| "invalid --trim-leading-samples")?;
            }
            "--size" => {
                let v = next_val(&mut i, flag)?;
                size = parse_size_str(v)?;
            }
            "--tables" => {
                let v = next_val(&mut i, flag)?;
                uploads.push(v.to_owned());
            }
            "--live" => {
                let v = next_val(&mut i, flag)?;
                live.push(parse_live_kv(v)?);
            }
            "--omit-pass" => {
                let v = next_val(&mut i, flag)?;
                omit_passes.push(v.to_owned());
            }
            other => return Err(format!("unknown dump option {other}")),
        }
    }

    let mut outputs = Vec::new();
    for (table, path) in table_pairs {
        let format = Format::parse(format_str.as_deref(), &path)?;
        outputs.push(TableOutput { table, path, format });
    }
    if let Some(wav) = &wav_path {
        let table = primary_table.clone().ok_or("--wav requires --table NAME")?;
        let format = match format_str.as_deref() {
            Some(f) => Format::parse(Some(f), wav)?,
            None => Format::WavPcm24,
        };
        outputs.push(TableOutput { table, path: wav.clone(), format });
    }
    if let Some(out) = &out_path {
        let table = primary_table.clone().ok_or("--out requires --table NAME")?;
        let format = Format::parse(format_str.as_deref(), out)?;
        outputs.push(TableOutput { table, path: out.clone(), format });
    }
    if outputs.is_empty() {
        return Err(USAGE.into());
    }
    let channels = channels.unwrap_or_else(|| if stream || wav_path.is_some() { 2 } else { 1 });
    live.sort_by(|a, b| a.0.cmp(&b.0));

    Ok((
        DumpConfig {
            outputs,
            uploads,
            inline_tables: None,
            overrides,
            live,
            size,
            frames,
            postroll_frames,
            fps,
            start,
            rate,
            channels,
            samples_per_frame,
            trim_leading_samples,
            stream,
            skip_render,
            omit_passes,
            blame_nan,
            as_json,
        },
        (),
    ))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn streaming_wav_pcm24_trims_leading_and_caps_postroll_exact() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("master.wav");
        let mut w =
            StreamingWavWriter::create(&path, 48000, 2, WavEncoding::Pcm24, 144, Some(4000))
                .unwrap();
        let mut block = Vec::with_capacity(2000 * 8);
        for i in 0..2000u32 {
            let l = (i as f32 / 2000.0) * 0.5;
            let r = -l;
            block.extend_from_slice(&l.to_le_bytes());
            block.extend_from_slice(&r.to_le_bytes());
        }
        w.push_f32_bytes(&block).unwrap();
        w.push_f32_bytes(&block).unwrap();
        w.push_f32_bytes(&block).unwrap();
        let written = w.finish().unwrap();
        assert_eq!(written, 4000);

        let raw = fs::read(&path).unwrap();
        assert_eq!(&raw[0..4], b"RIFF");
        assert_eq!(&raw[8..16], b"WAVEfmt ");
        let fmt_tag = u16::from_le_bytes([raw[20], raw[21]]);
        let ch = u16::from_le_bytes([raw[22], raw[23]]);
        let rate = u32::from_le_bytes([raw[24], raw[25], raw[26], raw[27]]);
        let bits = u16::from_le_bytes([raw[34], raw[35]]);
        let data_bytes = u32::from_le_bytes([raw[40], raw[41], raw[42], raw[43]]);
        assert_eq!((fmt_tag, ch, rate, bits), (1, 2, 48000, 24));
        assert_eq!(data_bytes, 4000 * 6);
        assert_eq!(raw.len(), 44 + 4000 * 6);

        let s0_bytes = [
            raw[44],
            raw[45],
            raw[46],
            if raw[46] & 0x80 != 0 { 0xFF } else { 0x00 },
        ];
        let s0 = i32::from_le_bytes(s0_bytes) as f64 / 8_388_607.0;
        let expected = (144.0 / 2000.0) * 0.5;
        assert!((s0 - expected).abs() < 1e-6, "got {s0}, expected {expected}");
    }

    #[test]
    fn streaming_wav_reports_exact_tick_sample_offset_table_and_value_on_non_finite() {
        let dir = tempfile::tempdir().unwrap();
        let path = dir.path().join("bad.wav");
        let mut w =
            StreamingWavWriter::create(&path, 48000, 2, WavEncoding::Pcm24, 0, None).unwrap();
        // Tick 0: 4 clean stereo sample frames.
        let clean = vec![0u8; 4 * 8];
        w.push_f32_bytes_at("AudioOutBlock", 0, &clean).unwrap();
        // Tick 1: frame 2 right channel is -Inf -> global sample_offset = 4 + 2 = 6, channel = 1.
        let mut bad = Vec::new();
        for _ in 0..2 {
            bad.extend_from_slice(&0.1f32.to_le_bytes());
            bad.extend_from_slice(&0.1f32.to_le_bytes());
        }
        bad.extend_from_slice(&0.2f32.to_le_bytes());
        bad.extend_from_slice(&f32::NEG_INFINITY.to_le_bytes());
        let err = w
            .push_f32_bytes_at("AudioOutBlock", 1, &bad)
            .unwrap_err()
            .into_message();
        assert!(err.contains("tick=1"), "expected tick=1 in `{err}`");
        assert!(
            err.contains("sample_offset=6"),
            "expected sample_offset=6 in `{err}`"
        );
        assert!(
            err.contains("table=AudioOutBlock"),
            "expected table=AudioOutBlock in `{err}`"
        );
        assert!(err.contains("value=-Inf"), "expected value=-Inf in `{err}`");
    }

    #[test]
    fn frame_audio_slice_handles_exact_padded_and_small_tables() {
        let padded = vec![0u8; 2048 * 8];
        let sliced = frame_audio_slice(&padded, 48000, 24.0, 2, None).unwrap();
        assert_eq!(sliced.len(), 2000 * 8);

        let small = vec![0u8; 16 * 8];
        let kept = frame_audio_slice(&small, 48000, 24.0, 2, None).unwrap();
        assert_eq!(kept.len(), 16 * 8);

        assert!(frame_audio_slice(&small, 48000, 24.0, 2, Some(32)).is_err());
    }

    #[test]
    fn parse_cli_supports_multi_table_stream_wav_live_omit_and_blame_nan() {
        let args: Vec<String> = [
            "--table",
            "AudioOutBlock",
            "--wav",
            "out/master.wav",
            "--table",
            "AudioSignals=out/signals.json",
            "--stream",
            "--frames",
            "205",
            "--postroll-frames",
            "1",
            "--fps",
            "24",
            "--start",
            "0.5",
            "--trim-leading-samples",
            "144",
            "--live",
            "gain=0.8",
            "--skip-render",
            "--omit-pass",
            "debug_overlay",
            "--blame-nan",
            "--json",
        ]
        .into_iter()
        .map(str::to_owned)
        .collect();
        let (cfg, ()) = parse_cli_options(&args, vec![]).unwrap();
        assert!(cfg.stream && cfg.skip_render && cfg.blame_nan && cfg.as_json);
        assert_eq!(cfg.frames, 205);
        assert_eq!(cfg.postroll_frames, 1);
        assert_eq!(cfg.channels, 2);
        assert_eq!(cfg.trim_leading_samples, 144);
        assert_eq!(cfg.outputs.len(), 2);
        assert_eq!(cfg.live, vec![("gain".to_owned(), 0.8)]);
        assert_eq!(cfg.omit_passes, vec!["debug_overlay".to_owned()]);
    }
}
