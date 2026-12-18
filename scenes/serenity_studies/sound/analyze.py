# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26", "scipy>=1.13", "matplotlib>=3.8", "pillow>=10"]
# ///
"""Meter each firefly variant and draw its spectrogram. Reads manifest.json from render.js."""
import hashlib
import json
import sys
from pathlib import Path

import numpy as np
from scipy import signal

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[2] / "tools" / "audio_qa"))
from math_critic import stereo_metrics, transients  # noqa: E402
from spectral_metrics import Audio, decode_wav, integrated_lufs, true_peak  # noqa: E402

RATE = 48000
K_SHELF = ([1.53512485958697, -2.69169618940638, 1.19839281085285], [1, -1.69065929318241, 0.73248077421585])
K_HIGH = ([1, -2, 1], [1, -1.99004745483398, 0.99007225036621])


def db(x):
    return float(20 * np.log10(x)) if x > 0 else None


def momentary(x, start=0.0):
    """BS.1770 momentary loudness: 400 ms blocks every 100 ms, block centre times."""
    y = signal.lfilter(*K_HIGH, signal.lfilter(*K_SHELF, x, axis=0), axis=0)
    p = np.sum(y**2, axis=1)
    c = np.r_[0, np.cumsum(p)]
    block, hop = int(.4 * RATE), int(.1 * RATE)
    starts = np.arange(0, len(p) - block + 1, hop)
    power = (c[starts + block] - c[starts]) / block
    return start + (starts + block / 2) / RATE, -0.691 + 10 * np.log10(np.maximum(power, 1e-12))


def frames(x, n, hop):
    count = 1 + (len(x) - n) // hop
    return np.lib.stride_tricks.sliding_window_view(x, n)[::hop][:count]


def tonality(mono):
    """Median spectral flatness (100 Hz-10 kHz) and YIN pitch salience over active frames."""
    f = frames(mono, 2048, 1024)
    rms = np.sqrt(np.mean(f**2, axis=1))
    active = rms > rms.max() * 10**(-40 / 20)
    w = np.hanning(2048)
    spec = np.abs(np.fft.rfft(f * w, axis=1))**2 + 1e-20
    freq = np.fft.rfftfreq(2048, 1 / RATE)
    band = (freq >= 100) & (freq <= 10000)
    flat = np.exp(np.mean(np.log(spec[:, band]), axis=1)) / np.mean(spec[:, band], axis=1)
    # Cumulative-mean-normalized difference from the autocorrelation (YIN).
    ac = np.fft.irfft(np.abs(np.fft.rfft(f, 4096, axis=1))**2, axis=1)[:, :481]
    d = 2 * (ac[:, :1] - ac)
    cm = np.cumsum(d[:, 1:], axis=1) / np.arange(1, 481)
    dn = d[:, 1:] / np.maximum(cm, 1e-20)
    lags = np.arange(1, 481)
    rng = (lags >= 24) & (lags <= 480)  # 100 Hz to 2 kHz
    sal = 1 - dn[:, rng].min(axis=1)
    pitch = RATE / lags[rng][dn[:, rng].argmin(axis=1)]
    return (float(np.median(flat[active])), float(np.median(sal[active])),
            float(np.median(pitch[active & (sal > .5)])) if np.any(active & (sal > .5)) else None)


def tonal_fraction(mono):
    """Share of 100 Hz-10 kHz power in narrow peaks 10 dB over the local median spectrum (median over active frames)."""
    from scipy.ndimage import median_filter
    f = frames(mono, 4096, 2048)
    rms = np.sqrt(np.mean(f**2, axis=1))
    active = rms > rms.max() * 10**(-40 / 20)
    spec = np.abs(np.fft.rfft(f * np.hanning(4096), axis=1))**2 + 1e-20
    freq = np.fft.rfftfreq(4096, 1 / RATE)
    band = (freq >= 100) & (freq <= 10000)
    floor = median_filter(spec, size=(1, 31), mode="nearest")
    peaks = (spec > 10 * floor) & band
    frac = (spec * peaks).sum(axis=1) / (spec * band).sum(axis=1)
    return float(np.median(frac[active]))


def regularity(mono, seconds=5):
    """Spectral-flux onset envelope (300 Hz-8 kHz, 10 ms hop) and its normalized autocorrelation."""
    x = mono[:seconds * RATE]
    f = frames(np.r_[np.zeros(512), x], 1024, 480)
    spec = np.abs(np.fft.rfft(f * np.hanning(1024), axis=1))
    freq = np.fft.rfftfreq(1024, 1 / RATE)
    spec = spec[:, (freq >= 300) & (freq <= 8000)]
    logm = np.log1p(1000 * spec / max(spec.max(), 1e-20))
    flux = np.r_[0, np.maximum(0, np.diff(logm, axis=0)).sum(axis=1)]
    env = flux - np.convolve(flux, np.ones(51) / 51, mode="same")
    ac = np.correlate(env, env, mode="full")[len(env) - 1:]
    ac = ac / ac[0] if ac[0] > 0 else ac
    lo, hi = 6, 150  # 60 ms to 1.5 s
    k = lo + int(np.argmax(ac[lo:hi]))
    onsets = np.flatnonzero((env[1:-1] > env[:-2]) & (env[1:-1] >= env[2:]) & (env[1:-1] > 4 * np.median(np.abs(env)) + 1e-9)) + 1
    return float(ac[k]), k * 480 / RATE, int(len(onsets))


BANDS = {"20-60": (20, 60), "60-120": (60, 120), "120-400": (120, 400)}


def band_report(mix, chamber):
    """Low-band RMS levels, the film's launch against the opening hit, and what survives a 150 Hz high-pass."""
    def level(x, band, a, b):
        sos = signal.butter(4, band, fs=RATE, btype="bandpass", output="sos")
        y = signal.sosfiltfilt(sos, x[int((a - .5) * RATE):int((b + .5) * RATE)].mean(axis=1))[int(.5 * RATE):-int(.5 * RATE)]
        return y
    def rms_db(y):
        return 20 * np.log10(np.sqrt(np.mean(y**2)) + 1e-12)
    def peak_db(y):
        n = int(.1 * RATE)
        return max(rms_db(y[i:i + n]) for i in range(0, len(y) - n, n // 2))
    out = {"chamber_gap": {}, "chamber_hit": {}, "hit_share_percent": {}, "mix_hit_peak": {}, "launch_peak": {}}
    hit_e = {}
    for k, band in BANDS.items():
        out["chamber_gap"][k] = rms_db(level(chamber, band, 2.0, 3.6))
        y = level(chamber, band, 3.9, 4.7)
        out["chamber_hit"][k] = rms_db(y)
        hit_e[k] = float(np.mean(y**2))
        out["mix_hit_peak"][k] = peak_db(level(mix, band, 3.9, 4.7))
        out["launch_peak"][k] = peak_db(level(mix, band, 13.0, 14.3))
    total = float(np.mean(chamber[int(3.9 * RATE):int(4.7 * RATE)].mean(axis=1)**2)) or 1e-30
    for k in BANDS:
        out["hit_share_percent"][k] = 100 * hit_e[k] / total
    sos = signal.butter(4, 150, fs=RATE, btype="highpass", output="sos")
    hp = signal.sosfiltfilt(sos, chamber[:int(8 * RATE)], axis=0)
    t, M = momentary(chamber[:int(8 * RATE)])
    _, Mh = momentary(hp)
    gap, hit = (t >= 2.0) & (t <= 3.6), (t >= 3.9) & (t <= 4.7)
    out["full_build_lu"] = float(M[hit].max() - np.median(M[gap]))
    out["laptop_build_lu"] = float(Mh[hit].max() - np.median(Mh[gap]))
    out["laptop_hit_loss_db"] = float(M[hit].max() - Mh[hit].max())
    return out


def spectrogram(path, chamber, mix, bursts, strikes, title):
    import matplotlib
    matplotlib.use("Agg")
    import matplotlib.pyplot as plt
    from PIL import Image
    fig, axes = plt.subplots(2, 1, figsize=(12, 6.4), sharex=True, dpi=100)
    for ax, x, label in ((axes[0], chamber, "chamber stem"), (axes[1], mix, "full mix")):
        f, t, s = signal.spectrogram(x[:6 * RATE], RATE, window="hann", nperseg=2048, noverlap=2048 - 256)
        s = 10 * np.log10(s + 1e-14)
        top = s.max()
        ax.pcolormesh(t, f, s, vmin=top - 80, vmax=top, cmap="magma", shading="auto", rasterized=True)
        ax.set_yscale("log")
        ax.set_ylim(40, 16000)
        ax.set_xlim(0, 6)
        ax.set_ylabel(f"{label}\nHz")
        for b in bursts:
            if b["t"] < 6:
                ax.axvline(b["t"], color="#40c0ff", lw=.8, alpha=.8)
        ax.plot([s_["arrival"] for s_ in strikes], [45] * len(strikes), "|", color="#7dff9a", ms=8)
    axes[0].set_title(f"{title}: 0–6 s (blue: synchronized flash, green: glass strikes)")
    axes[1].set_xlabel("seconds")
    fig.tight_layout()
    png = path.with_suffix(".png")
    fig.savefig(png, facecolor="white")
    plt.close(fig)
    Image.open(png).convert("RGB").save(path, "WEBP", quality=95)
    png.unlink()


def doot_report(out, manifest):
    """Which shipped term makes the opening's repeated pitched blip."""
    strikes_st = decode_wav(out / "00-original-strikes.wav").samples
    flashes_st = decode_wav(out / "00-original-flashes.wav").samples
    rest_st = decode_wav(out / "rest.wav").samples
    full = decode_wav(out / "00-original.wav").samples
    mono = strikes_st.mean(axis=1)
    found = []
    for s in manifest["strikes"]:
        a = int(round(s["arrival"] * RATE))
        seg = mono[a + int(.004 * RATE):a + int(.064 * RATE)]
        if len(seg) < 64 or not np.any(seg):
            continue
        spec = np.abs(np.fft.rfft(seg * np.hanning(len(seg)), 16384))
        freq = np.fft.rfftfreq(16384, 1 / RATE)
        band = (freq > 400) & (freq < 1600)
        peak = float(freq[band][np.argmax(spec[band])])
        # Decay of the 60 ms ring: energy in two 20 ms halves.
        e1 = np.sum(mono[a + int(.005 * RATE):a + int(.025 * RATE)]**2)
        e2 = np.sum(mono[a + int(.025 * RATE):a + int(.045 * RATE)]**2)
        tau = float(.02 / np.log(np.sqrt(e1 / e2))) if e2 > 0 and e1 > e2 else None
        # Audibility: strike power within +-60 Hz of its peak against the rest of the
        # film's mix in the same band and window.
        win = slice(a + int(.004 * RATE), a + int(.064 * RATE))
        def band_power(x):
            seg = x[win].mean(axis=1)
            sp = np.abs(np.fft.rfft(seg * np.hanning(len(seg)), 16384))**2
            return sp[(freq > peak - 60) & (freq < peak + 60)].sum()
        others = band_power(rest_st) + band_power(flashes_st)
        margin = float(10 * np.log10(band_power(strikes_st) / others)) if others > 0 else None
        found.append(dict(t=round(s["t"], 4), formula_hz=round(s["f1"], 1), measured_hz=round(peak, 1),
                          amplitude_tau_s=None if tau is None else round(tau, 4),
                          margin_db=None if margin is None else round(margin, 1)))
    windows = {"0-0.8": (0, .8), "0.8-1.9": (.8, 1.9), "1.9-3.9": (1.9, 3.9), "3.9-5": (3.9, 5)}
    share = {}
    for name, (a, b) in windows.items():
        sl = slice(int(a * RATE), int(b * RATE))
        e = {k: float(np.sum(v[sl]**2)) for k, v in (("strikes", strikes_st), ("flashes", flashes_st), ("rest", rest_st))}
        tot = sum(e.values()) or 1
        share[name] = {k: round(100 * v / tot, 1) for k, v in e.items()}
        # 400-1600 Hz, where the blip lives, in the full mix.
        sos = signal.butter(4, (400, 1600), fs=RATE, btype="bandpass", output="sos")
        band = {k: float(np.sum(signal.sosfilt(sos, v[sl].mean(axis=1))**2)) for k, v in (("strikes", strikes_st), ("flashes", flashes_st), ("rest", rest_st))}
        tb = sum(band.values()) or 1
        share[name + " 400-1600 Hz"] = {k: round(100 * v / tb, 1) for k, v in band.items()}
    gap = [f for f in found if 1.5 <= f["t"] <= 3.9]
    ioi = np.diff([f["t"] for f in gap]) if len(gap) > 1 else np.array([])
    # Overlapping strikes share a window; score the formula on isolated ones.
    times = np.array([f["t"] for f in found])
    errors = [abs(f["measured_hz"] - f["formula_hz"]) for f in found
              if np.sum(np.abs(times - f["t"]) < .1) == 1]
    tonal_f, tonal_s, tonal_p = tonality(strikes_st[:5 * RATE].mean(axis=1))
    tonal_frac = tonal_fraction(strikes_st[:5 * RATE].mean(axis=1))
    acf, lag, n_onsets = regularity(strikes_st.mean(axis=1))
    report = dict(
        strikes=found, energy_share_percent=share,
        gap_strikes=len(gap), gap_ioi_s=dict(median=float(np.median(ioi)) if len(ioi) else None,
                                            min=float(ioi.min()) if len(ioi) else None,
                                            max=float(ioi.max()) if len(ioi) else None,
                                            cv=float(ioi.std() / ioi.mean()) if len(ioi) else None),
        pitch_hz=dict(min=min(f["measured_hz"] for f in found), max=max(f["measured_hz"] for f in found),
                      median=float(np.median([f["measured_hz"] for f in found]))),
        formula_error_hz_median=float(np.median(errors)),
        gap_margin_db=dict(median=float(np.median([f["margin_db"] for f in gap])),
                           min=float(min(f["margin_db"] for f in gap)), max=float(max(f["margin_db"] for f in gap))) if gap else None,
        strikes_stem=dict(tonal_fraction=tonal_frac, flatness=tonal_f, salience=tonal_s, pitch_hz=tonal_p, acf_peak=acf, acf_lag_s=lag),
    )
    # The film envelope rises over 0.31 s, so the tick-0 strike is faded out.
    audible = [f for f in found if f["t"] > .1]
    first = audible[0] if audible else None
    gm = report["gap_margin_db"]
    report["summary"] = (
        f"It is the glass strike's quartz term, sin(834·pitch·2πt)·e^(−47t): a pure sine of 834 Hz × 0.83–1.17 with a 21 ms decay, cut at 90 ms, "
        f"one per strike on a random note. Measured peaks in the first 5 s span {report['pitch_hz']['min']:.0f}–{report['pitch_hz']['max']:.0f} Hz "
        f"(median {report['pitch_hz']['median']:.0f}; formula error {report['formula_error_hz_median']:.0f} Hz median over {len(errors)} isolated strikes). "
        f"The first audible one is at {first['t']:.2f} s, before the first flash at 0.82 s, so it is the first event of the film. "
        f"From 1.5 to 3.94 s there are no flashes, only lone strikes: {len(gap)} between 1.9 and 3.9 s, {report['gap_ioi_s']['median']:.2f} s apart "
        f"at the median (range {report['gap_ioi_s']['min']:.2f}–{report['gap_ioi_s']['max']:.2f} s, CV {report['gap_ioi_s']['cv']:.1f}). "
        f"Each stands {gm['median']:.0f} dB above the rest of the mix within ±60 Hz of its pitch (range {gm['min']:.0f} to {gm['max']:.0f} dB), "
        f"while the whole chamber is only {share['1.9-3.9']['strikes']:.1f}% of the energy there. "
        f"Lone sine blips on new notes over a low drone: 'doot doot doot'. They are irregular (onset ACF peak {acf:.2f}); what marks them is tonality "
        f"(strike stem tonal fraction {tonal_frac:.2f}, YIN salience {tonal_s:.2f})."
    ) if first else "No strikes found in the first five seconds."
    spectrogram(out / "media" / "doot.webp", strikes_st.mean(axis=1), full.mean(axis=1), manifest["bursts"], manifest["strikes"],
                "Shipped strike voice alone (top) and the film's mix")
    return report


def variant_metrics(out, v, orig_m, manifest):
    x = decode_wav(out / v["wav"]).samples
    ch = decode_wav(out / v["chamber"]).samples
    five, six = 5 * RATE, 6 * RATE
    m = dict(
        lufs_0_5=integrated_lufs(Audio(RATE, x[:five])),
        lufs_film=integrated_lufs(Audio(RATE, x)),
        tp_film_dbtp=db(true_peak(Audio(RATE, x))),
        tp_0_6_dbtp=db(true_peak(Audio(RATE, x[:six]))),
        clicks_0_6=int(transients(x[:six], RATE, False)["hf_click_groups"]),
        max_step_0_6=float(np.abs(np.diff(x[:six], axis=0)).max()),
        first_sample_abs=float(np.abs(x[0]).max()),
        corr_0_5=float(np.corrcoef(x[:five, 0], x[:five, 1])[0, 1]),
        escape_notch_db=stereo_metrics(x[int(9 * RATE):int(12.55 * RATE)], RATE)["mono_fold_max_notch_db"] or 0.0,
        corr_chamber_0_5=float(np.corrcoef(ch[:five, 0], ch[:five, 1])[0, 1]),
    )
    m["flatness_chamber"], m["salience_chamber"], m["pitch_chamber_hz"] = tonality(ch[:five].mean(axis=1))
    m["flatness_mix"], m["salience_mix"], _ = tonality(x[:five].mean(axis=1))
    m["acf_peak"], m["acf_lag_s"], m["onsets_0_5"] = regularity(ch.mean(axis=1))
    m["tonal_fraction_chamber"] = tonal_fraction(ch[:five].mean(axis=1))
    m["lufs_chamber_0_5"] = integrated_lufs(Audio(RATE, ch[:five]))
    tc, Mc = momentary(ch[:int(8 * RATE)])
    gap = (tc >= 2.0) & (tc <= 3.6)
    first = (tc >= .6) & (tc <= 1.9)
    land = (tc >= 3.6) & (tc <= 5.0)
    k = int(np.argmax(np.where(land, Mc, -np.inf)))
    m["chamber_shape"] = dict(gap_median_lufs=float(np.median(Mc[gap])), wave1_peak_lufs=float(Mc[first].max()),
                              wave1_peak_t=float(tc[first][np.argmax(Mc[first])]),
                              landing_peak_lufs=float(Mc[k]), landing_peak_t=float(tc[k]),
                              landing_over_gap_lu=float(Mc[k] - np.median(Mc[gap])),
                              landing_over_wave1_lu=float(Mc[k] - Mc[first].max()),
                              gap_range_lu=float(np.percentile(Mc[gap], 95) - np.percentile(Mc[gap], 5)))
    t, M = momentary(x[:int(8 * RATE)])
    m["momentary"] = dict(t=np.round(t, 2).tolist(), lufs=np.round(M, 2).tolist())
    sel = (t >= 4.6) & (t <= 6.0)
    m["max_momentary_step_4p6_6_lu"] = float(np.abs(np.diff(M[sel])).max())
    if orig_m is not None:
        Mo = np.array(orig_m["momentary"]["lufs"])
        after = (t >= 5.5) & (t <= 7.5)
        m["vs_original_5p5_7p5_lu"] = float(np.mean(M[after] - Mo[after]))
    land = (t >= 3.6) & (t <= 5.0)
    k = int(np.argmax(np.where(land, M, -np.inf)))
    before = (t >= 2.0) & (t <= 3.6)
    m["landing"] = dict(peak_t=float(t[k]), peak_lufs=float(M[k]), over_gap_lu=float(M[k] - np.median(M[before])))
    m["bands"] = band_report(x, ch)
    m["spectrogram"] = f"media/{Path(v['wav']).stem}-spectrogram.webp"
    spectrogram(out / m["spectrogram"], ch.mean(axis=1), x.mean(axis=1), manifest["bursts"], manifest["strikes"],
                f"{v['index']} · {v['name']}")
    return m


def main():
    manifest_path = Path(sys.argv[1])
    manifest = json.loads(manifest_path.read_text())
    out = manifest_path.parent
    (out / "media").mkdir(exist_ok=True)
    cache_path = out / "cache" / "metrics-cache.json"
    cache = json.loads(cache_path.read_text()) if cache_path.exists() else {}
    code = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()[:16]
    result = dict(variants={})
    orig = None
    for v in manifest["variants"]:
        ch_hash = hashlib.sha256((out / v["chamber"]).read_bytes()).hexdigest()
        key = f"{code}:{v['hash']}:{ch_hash}"
        if key in cache and (out / cache[key]["spectrogram"]).exists():
            m = cache[key]
        else:
            m = variant_metrics(out, v, orig, manifest)
            cache[key] = m
        result["variants"][v["name"]] = m
        if v["name"] == "original":
            orig = m
        print(f"{v['index']} {v['name']:15s} LUFS0-5 {m['lufs_0_5']:.2f}  TP {m['tp_film_dbtp']:.2f}  "
              f"flat {m['flatness_chamber']:.3f}  sal {m['salience_chamber']:.2f}  acf {m['acf_peak']:.2f}@{m['acf_lag_s']:.2f}s  "
              f"corr {m['corr_0_5']:.2f}  clicks {m['clicks_0_6']}  step4.6-6 {m['max_momentary_step_4p6_6_lu']:.2f}  "
              f"land {m['landing']['peak_t']:.1f}s +{m['landing']['over_gap_lu']:.1f}  tonal {m['tonal_fraction_chamber']:.2f}  "
              f"chamber {m['lufs_chamber_0_5']:.1f} LUFS gap {m['chamber_shape']['gap_median_lufs']:.1f} "
              f"w1 {m['chamber_shape']['wave1_peak_lufs']:.1f}@{m['chamber_shape']['wave1_peak_t']:.1f} "
              f"land {m['chamber_shape']['landing_peak_lufs']:.1f}@{m['chamber_shape']['landing_peak_t']:.1f} "
              f"(+{m['chamber_shape']['landing_over_gap_lu']:.1f} gap, {m['chamber_shape']['landing_over_wave1_lu']:+.1f} w1)  "
              f"after5.5 {m.get('vs_original_5p5_7p5_lu', 0):+.2f}  escape {m['escape_notch_db']:.1f} dB")
    if manifest.get("round", 1) == 1:
        key = f"{code}:doot:{manifest['variants'][0]['hash']}"
        result["doot"] = cache[key] if key in cache else doot_report(out, manifest)
        cache[key] = result["doot"]
    else:
        result["doot"] = None
    cache_path.write_text(json.dumps(cache))
    (out / "metrics.json").write_text(json.dumps(result, indent=1))
    if result["doot"]:
        print(result["doot"]["summary"])


if __name__ == "__main__":
    main()
