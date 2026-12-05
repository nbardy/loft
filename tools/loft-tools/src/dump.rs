//! Run a scene offscreen and export the final contents of a named buffer table.
use crate::render::pack_table_rows;
use loft_native::Loaded;
use serde_json::Value;
use std::{collections::BTreeMap, fs, io::Write, path::Path};

pub const USAGE: &str = "loft-tools dump SCENE.loft --table NAME --out PATH [--format f32|wav|json] [--frames N] [--fps F] [--rate HZ] [--channels C] [--tables UPLOAD.json] [--set K=V]";

enum Format {
    Raw,
    Wav,
    Json,
}

impl Format {
    fn parse(format: Option<&str>, out: &Path) -> Result<Self, String> {
        match format.or_else(|| out.extension().and_then(|ext| ext.to_str())) {
            Some("f32" | "bin") | None => Ok(Self::Raw),
            Some("wav") => Ok(Self::Wav),
            Some("json") => Ok(Self::Json),
            Some(other) => Err(format!("unknown dump format `{other}`")),
        }
    }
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
    let (scene, options) = args.split_first().ok_or(USAGE)?;
    let mut flags = BTreeMap::new();
    let mut pairs = options.chunks_exact(2);
    for pair in pairs.by_ref() {
        let flag = pair[0].as_str();
        if !matches!(
            flag,
            "--table"
                | "--out"
                | "--format"
                | "--frames"
                | "--fps"
                | "--rate"
                | "--channels"
                | "--tables"
        ) {
            return Err(format!("unknown dump option {flag}"));
        }
        if pair[1].starts_with("--") {
            return Err(format!("{flag} requires a value"));
        }
        if flags.insert(flag, pair[1].as_str()).is_some() {
            return Err(format!("duplicate dump option {flag}"));
        }
    }
    if let [flag] = pairs.remainder() {
        return Err(format!("{flag} requires a value"));
    }
    let option = |name| flags.get(name).copied();
    let table = option("--table").ok_or(USAGE)?;
    let out = Path::new(option("--out").ok_or(USAGE)?);
    let format = Format::parse(option("--format"), out)?;
    let frames: u32 = option("--frames")
        .unwrap_or("1")
        .parse()
        .map_err(|_| "invalid --frames")?;
    let fps: f32 = option("--fps")
        .unwrap_or("60")
        .parse()
        .map_err(|_| "invalid --fps")?;
    let rate: u32 = option("--rate")
        .unwrap_or("48000")
        .parse()
        .map_err(|_| "invalid --rate")?;
    let channels: u16 = option("--channels")
        .unwrap_or("1")
        .parse()
        .map_err(|_| "invalid --channels")?;
    if frames == 0 || !fps.is_finite() || fps <= 0.0 || !((frames - 1) as f32 / fps).is_finite() {
        return Err("dump requires positive --frames and --fps with finite frame times".into());
    }
    if rate == 0 || channels == 0 {
        return Err("dump requires positive --rate and --channels".into());
    }

    let src = loft_cli::sources(Path::new(scene))?;
    let (program, _, _) = loft_passes::compile(&src, &overrides).map_err(|d| d.render(&src))?;
    let gpu = loft_native::gpu()?;
    let loaded = Loaded::for_schedule(&gpu, &program, (64, 64))?;
    if let Some(path) = option("--tables") {
        upload(&loaded, path)?;
    }
    for index in 0..frames {
        loaded.try_frame_samples(&gpu, index as f32 / fps, 1)?;
    }

    match format {
        Format::Json => {
            let values = loaded.read_table_f32(&gpu, table)?;
            if values.iter().any(|v| !v.is_finite()) {
                return Err("JSON cannot represent non-finite f32 words".into());
            }
            let json = serde_json::to_vec(&values).map_err(|e| e.to_string())?;
            fs::write(out, json).map_err(|e| format!("{}: {e}", out.display()))?;
        }
        Format::Raw => {
            let bytes = loaded.read_table_bytes(&gpu, table)?;
            fs::write(out, bytes).map_err(|e| format!("{}: {e}", out.display()))?;
        }
        Format::Wav => {
            let bytes = loaded.read_table_bytes(&gpu, table)?;
            write_wav(out, &bytes, rate, channels)?;
        }
    }
    Ok(false)
}

fn upload(loaded: &Loaded, path: &str) -> Result<(), String> {
    let data: Value = serde_json::from_slice(&fs::read(path).map_err(|e| format!("{path}: {e}"))?)
        .map_err(|e| format!("{path}: {e}"))?;
    let write = |name, rows| loaded.write_table(name, 0, &pack_table_rows(rows)?);
    if let (Some(name), Some(rows)) = (data.get("table").and_then(Value::as_str), data.get("rows"))
    {
        return write(name, rows);
    }
    for (name, rows) in data
        .as_object()
        .ok_or("--tables needs a table map or a {table, rows} object")?
    {
        write(name, rows)?;
    }
    Ok(())
}

fn write_wav(path: &Path, bytes: &[u8], rate: u32, channels: u16) -> Result<(), String> {
    const HEADER_SIZE: usize = 58;
    let block_align = channels
        .checked_mul(4)
        .ok_or("WAV channel count exceeds RIFF limits")?;
    let byte_rate = rate
        .checked_mul(u32::from(block_align))
        .ok_or("WAV byte rate exceeds RIFF limits")?;
    let data_size = u32::try_from(bytes.len()).map_err(|_| "WAV data exceeds RIFF limits")?;
    let riff_size = data_size
        .checked_add(HEADER_SIZE as u32 - 8)
        .ok_or("WAV file exceeds RIFF limits")?;
    if !data_size.is_multiple_of(u32::from(block_align)) {
        return Err("WAV table must contain whole interleaved sample frames".into());
    }

    let mut header = Vec::with_capacity(HEADER_SIZE);
    header.extend(b"RIFF");
    header.extend(riff_size.to_le_bytes());
    header.extend(b"WAVEfmt ");
    header.extend(18_u32.to_le_bytes());
    header.extend(3_u16.to_le_bytes()); // WAVE_FORMAT_IEEE_FLOAT
    header.extend(channels.to_le_bytes());
    header.extend(rate.to_le_bytes());
    header.extend(byte_rate.to_le_bytes());
    header.extend(block_align.to_le_bytes());
    header.extend(32_u16.to_le_bytes());
    header.extend(0_u16.to_le_bytes());
    header.extend(b"fact");
    header.extend(4_u32.to_le_bytes());
    header.extend((data_size / u32::from(block_align)).to_le_bytes());
    header.extend(b"data");
    header.extend(data_size.to_le_bytes());
    fs::File::create(path)
        .and_then(|mut file| {
            file.write_all(&header)?;
            file.write_all(bytes)
        })
        .map_err(|e| format!("{}: {e}", path.display()))
}
