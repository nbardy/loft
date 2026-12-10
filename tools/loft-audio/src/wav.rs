use std::{
    fs::File,
    io::{self, BufWriter, Write},
    path::Path,
};

/// Stereo 24-bit PCM. The bounded master is measured before quantization.
pub fn write(path: &Path, rate: u32, samples: &[[f64; 2]]) -> io::Result<()> {
    let bytes = u32::try_from(samples.len() * 6).map_err(io::Error::other)?;
    let mut f = BufWriter::new(File::create(path)?);
    f.write_all(b"RIFF")?;
    f.write_all(&(36 + bytes).to_le_bytes())?;
    f.write_all(b"WAVEfmt ")?;
    f.write_all(&16_u32.to_le_bytes())?;
    f.write_all(&1_u16.to_le_bytes())?;
    f.write_all(&2_u16.to_le_bytes())?;
    f.write_all(&rate.to_le_bytes())?;
    f.write_all(&(rate * 6).to_le_bytes())?;
    f.write_all(&6_u16.to_le_bytes())?;
    f.write_all(&24_u16.to_le_bytes())?;
    f.write_all(b"data")?;
    f.write_all(&bytes.to_le_bytes())?;
    for x in samples.iter().flatten() {
        let pcm = (x.clamp(-1.0, 1.0) * 8_388_607.0).round() as i32;
        f.write_all(&pcm.to_le_bytes()[..3])?;
    }
    f.flush()
}

pub fn peak(samples: &[[f64; 2]]) -> f64 {
    const RADIUS: usize = 16;
    let taps: [[f64; 2 * RADIUS]; 3] = std::array::from_fn(|phase| {
        let fractional = (phase + 1) as f64 * 0.25;
        let mut kernel = std::array::from_fn(|i| {
            let x = i as f64 - (RADIUS - 1) as f64 - fractional;
            let p = std::f64::consts::PI * x;
            let w = p / RADIUS as f64;
            p.sin() / p * (0.42 + 0.5 * w.cos() + 0.08 * (2.0 * w).cos())
        });
        let sum: f64 = kernel.iter().sum();
        kernel.iter_mut().for_each(|x| *x /= sum);
        kernel
    });
    let mut peak = 0.0_f64;
    for (i, frame) in samples.iter().enumerate() {
        peak = peak.max(frame[0].abs()).max(frame[1].abs());
        for h in &taps {
            let mut y = [0.0; 2];
            for (j, tap) in h.iter().enumerate() {
                if let Some(s) = samples.get((i + j).wrapping_sub(RADIUS - 1)) {
                    y[0] += s[0] * tap;
                    y[1] += s[1] * tap;
                }
            }
            peak = peak.max(y[0].abs()).max(y[1].abs());
        }
    }
    peak
}
