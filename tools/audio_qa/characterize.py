"""Acoustic fingerprints and level-independent comparison of spectral_metrics.Audio."""
from __future__ import annotations

import numpy as np
from scipy import fft, ndimage, signal

if __package__:
    from . import spectral_metrics as sm
else:
    import spectral_metrics as sm

BANDS = ("infrasound_lt_25hz", "deep_25_50hz", "punch_50_120hz", "low_mid_120_400hz",
         "mid_400_1800hz", "presence_1800_8000hz", "air_gt_8000hz")
EDGES = (0, 25, 50, 120, 400, 1800, 8000, np.inf)
LABELS = ("<25 Hz infrasound", "25–50 Hz deep bass", "50–120 Hz punch", "120–400 Hz body",
          "400–1800 Hz mids", "1.8–8 kHz crackle", "8 kHz+ air")


def _active(audio):
    if not np.isfinite(audio.samples).all():
        raise ValueError("nonfinite audio")
    return sm.Audio(audio.rate, audio.samples[sm.active_slice(audio)].astype(float, copy=False))


def _spectrum(core):
    # Rectangular active-span DFT conserves energy even on the very first sample.
    n = len(core.samples)
    bins = fft.rfftfreq(n, 1 / core.rate)
    z = fft.rfft(core.samples, axis=0) / n
    z[1:(n + 1) // 2] *= np.sqrt(2)
    return bins, z


def _bands(freq, z):
    power = np.mean(abs(z)**2, axis=1)
    ix = np.searchsorted(freq, EDGES)
    totals = np.array([power[a:b].sum() for a, b in zip(ix, ix[1:])])
    return totals / totals.sum() if totals.sum() else totals


def _stereo(freq, z):
    if z.shape[1] != 2:
        return None
    left, right = z.T
    stereo = (abs(left)**2 + abs(right)**2) / 2
    fold = abs((left + right) / 2)**2
    total = stereo.sum()

    def notch(edges):
        worst = None
        indices = np.searchsorted(freq, edges)
        for a, b in zip(indices, indices[1:]):
            p = stereo[a:b].sum()
            if p and p >= total * 1e-4:
                loss = -10 * np.log10(np.clip(fold[a:b].sum() / p, 1e-12, 1))
                worst = max(worst or 0., float(loss))
        return worst

    def band(lo, hi):
        a, b = np.searchsorted(freq, [lo, hi])
        x, y = left[max(1, a):b], right[max(1, a):b]
        l, r = (abs(x)**2).sum(), (abs(y)**2).sum()
        if not l * r or l + r < 2e-8 * total:
            return None
        edges = np.geomspace(max(1, lo), hi, 1 + int(np.ceil(3 * np.log2(hi / max(1, lo)))))
        return dict(correlation=float(np.clip((x * y.conj()).real.sum() / np.sqrt(l*r), -1, 1)),
                    ild_db=float(10 * np.log10(l/r)), mono_notch_db=notch(edges))

    return dict(sub=band(0, 120), mid=band(120, 1800), high=band(1800, max(1801, freq[-1]+1)),
                mono_fold_notch_db=notch(np.geomspace(80, 4000, 18)))


def _half_power(p, i, direction):
    j = i
    target = p[i] / 2
    while 0 <= j < len(p) and p[j] > target:
        j += direction
    if not 0 <= j < len(p):
        return None
    return j - direction * (target - p[j]) / (p[j-direction] - p[j])


def ringing(core, f_lo=60., f_hi=8000., top_k=5):
    """Welch modes at least 8 dB over local median. Flag window-limited widths."""
    sr = core.rate
    n = 2*round(sr * .25)
    if n < 16 or len(core.samples) < sr / 20 or not core.samples.any():
        return []
    # Centre a window at t=0. Dropping that window erases short ring-downs.
    x = np.pad(core.samples, ((n//2, n//2), (0, 0)))
    f, p = signal.welch(x, sr, nperseg=n, nfft=4*n, detrend=False, axis=0)
    p = p.mean(axis=1)
    df = f[1]
    db = 10 * np.log10(np.maximum(p, 1e-30))
    floor = ndimage.median_filter(db[::4], 2 * round(120 / (4*df)) + 1)
    prom = db - np.interp(f, f[::4], floor)
    indices, _ = signal.find_peaks(p, height=p.max() * 1e-6)
    indices = indices[(f[indices] >= f_lo) & (f[indices] <= f_hi) & (prom[indices] >= 8)]
    peaks = []
    for i in indices[np.argsort(-prom[indices])]:
        if any(abs(f[i] - peak["hz"]) < 30 for peak in peaks):
            continue
        lo, hi = _half_power(p, i, -1), _half_power(p, i, 1)
        if lo is None or hi is None:
            continue
        width = (hi - lo) * df
        if width > 30:
            continue
        peaks.append(dict(hz=round(float(f[i]), 2), prominence_db=round(float(prom[i]), 2),
                          level_db=round(float(db[i]), 2), bandwidth_hz=round(float(width), 3),
                          q_est=round(float(f[i] / width), 2),
                          resolution_limited=bool(width <= 3*sr/min(n, len(core.samples)))))
        if len(peaks) >= top_k:
            break
    return peaks


def spectrum_metrics(core):
    """Active-span quantities shared with safety gates. Sum power before folding."""
    f, z = _spectrum(core)
    return dict(bands_pct=dict(zip(BANDS, (100 * _bands(f, z)).tolist())),
                stereo=_stereo(f, z), ringing_peaks=ringing(core))


def _timbre(core):
    x, sr = core.samples, core.rate
    result = dict(centroid_hz=None, rolloff85_hz=None, rolloff95_hz=None,
                  slope_db_oct=None, flatness=None, centroid_drift_hz_s=None)
    if len(x) < 8 or not x.any():
        return result
    n = min(len(x), max(8, round(.05*sr)))
    f, t, spec = signal.stft(x.T, sr, nperseg=n, boundary="zeros", padded=True)
    power = (abs(spec)**2).mean(axis=0)
    power[1:(n+1)//2] *= 2
    energy = power.sum(axis=0)
    active = (energy >= energy.max()*10**-3.5) & (t > 0) & (t <= (len(x)-n/2)/sr)
    if active.sum() >= 3:
        track = (f @ power[:, active]) / energy[active]
        result["centroid_drift_hz_s"] = float(np.polyfit(t[active], track, 1)[0])
    # Average full windows for steady tones. Keep the boundary for impulses.
    p = power[:, active].mean(axis=1) if active.any() else power.mean(axis=1)
    cdf = np.cumsum(p) / p.sum()
    result.update(centroid_hz=float(f @ p / p.sum()),
                  rolloff85_hz=float(f[np.searchsorted(cdf, .85)]),
                  rolloff95_hz=float(f[np.searchsorted(cdf, .95)]),
                  flatness=float(np.exp(np.mean(np.log(np.maximum(p/p.mean(), 1e-20))))))
    valid = (f >= 60) & (f <= 6000)
    if valid.sum() >= 3 and sr >= 12000:
        result["slope_db_oct"] = float(np.polyfit(np.log2(f[valid]),
                                                 10*np.log10(np.maximum(p[valid], p.max()*1e-12)), 1)[0])
    return result


def _rms(x, block):
    starts = np.arange(0, len(x), block)
    return np.sqrt(np.add.reduceat((x*x).mean(axis=1), starts) / np.minimum(block, len(x)-starts))


def _envelope(audio):
    sr, x = audio.rate, audio.samples
    out = dict(attack_ms=None, t60_s=None, fit_r2=None)
    if not x.any():
        return out
    # A later, louder hit can move a global 90% crossing by many seconds.
    # Find the first substantial crest on the active span, then time its front.
    active = x[sm.active_slice(audio)]
    env = ndimage.maximum_filter1d(abs(active).max(axis=1), max(1, round(sr*.001)), mode="constant")
    crests, _ = signal.find_peaks(np.r_[0, env, 0], height=.25*env.max(), prominence=.1*env.max())
    front = env[:crests[0]]
    start, end = [np.argmax(front >= k*front.max()) for k in (.1, .9)]
    out["attack_ms"] = float(1000 * (end - start) / sr)
    block = max(1, round(.01 * sr))
    rms = _rms(x[:len(x)//block*block], block) if len(x) >= block else np.array([])
    if not len(rms) or not rms.max():
        return out
    db = 20 * np.log10(np.maximum(rms[rms.argmax():] / rms.max(), 1e-12))
    stop = np.flatnonzero(db <= -35)
    if len(stop):
        # Stop at the first 35 dB drop so later events cannot extend the fit.
        section = db[:stop[0]]
        if len(section) >= 6 and section.min() <= -30:
            y = section[np.argmax(section <= -5):]
            if len(y) < 6:
                return out
            times = np.arange(len(y)) * block/sr
            slope, offset = np.polyfit(times, y, 1)
            if slope < 0 and y.var() > 0:
                residual = y - (slope * times + offset)
                out.update(t60_s=float(-60/slope), fit_r2=float(1 - residual.var()/y.var()))
    return out


def _moments(x):
    centered = x - x.mean(axis=0)
    rms = np.sqrt(np.mean(centered**2))
    if not rms:
        return dict(skewness=None, excess_kurtosis=None)
    z = centered/rms
    return dict(skewness=float(np.mean(z**3)), excess_kurtosis=float(np.mean(z**4)-3))


def _crackle(audio):
    x, sr = audio.samples, audio.rate
    if sr <= 600 or len(x) < 4:
        return None
    sos = signal.butter(4, 300, "highpass", fs=sr, output="sos")
    high = signal.sosfiltfilt(sos, x, axis=0, padlen=min(len(x)-1, 15))
    block = max(1, round(sr*.001))
    env = _rms(high, block)
    floor = max(4*np.median(env), .1*env.max(), 1e-12)
    hits, _ = signal.find_peaks(np.r_[0, env, 0], height=floor, prominence=floor/2,
                                distance=max(1, round(sr*.005/block)))
    return dict(**_moments(high), burst_count=len(hits), burst_rate_hz=len(hits)*sr/len(x),
                burst_crest_db=sm.db(env.max()/np.sqrt(np.mean(high**2))) if env.max() else None)


def _pitch(core):
    sr = core.rate
    x = core.samples[:, np.argmax((core.samples**2).sum(axis=0))]
    size, hop = round(.1*sr), max(1, round(.025*sr))
    out = dict(f0_hz=None, jitter_cv_pct=None, voiced_fraction=None, hnr_db=None)
    if size < 16 or len(x) < size or not x.any():
        return out
    frames = np.lib.stride_tricks.sliding_window_view(x, size)[::hop]
    energies = frames.var(axis=1)
    rates, scores = [], []
    for frame in frames[energies > energies.max()*.01]:
        y = frame - frame.mean()
        ac = signal.correlate(y, y, method="fft")[size-1:size+sr//25+1]
        sq = np.r_[0., np.cumsum(y*y)]
        lag = np.arange(len(ac))
        # A lag can shift a lone impulse completely out of one overlap.
        # Dividing FFT roundoff by nearly zero then invents strong periodicity.
        left, right = sq[size-lag], sq[-1]-sq[lag]
        supported = np.minimum(left, right) > .01*sq[-1]
        ac = np.divide(ac, np.sqrt(left*right), out=np.zeros_like(ac), where=supported)
        peaks, _ = signal.find_peaks(ac, height=0)
        peaks = peaks[peaks >= max(2, int(sr/1000))]
        if not len(peaks):
            scores.append(0.)
            continue
        # Prefer the shortest near-optimal period over a multiple with slightly better bin alignment.
        i = peaks[np.argmax(ac[peaks] >= .95*ac[peaks].max())]
        a, b, c = ac[i-1:i+2]
        d = .5*(a-c)/(a-2*b+c) if a-2*b+c else 0.
        scores.append(float(b))
        if b >= .7:
            rates.append(sr/(i+d))
    if scores:
        r = np.clip(np.median(scores), 1e-6, 1-1e-6)
        out.update(voiced_fraction=len(rates)/len(scores), hnr_db=float(10*np.log10(r/(1-r))))
        if len(rates) >= 3 and out["voiced_fraction"] >= .5:
            out.update(f0_hz=float(np.median(rates)), jitter_cv_pct=float(100*np.std(rates)/np.mean(rates)))
    return out


def characterize(audio: sm.Audio, *, spectrum=None):
    """Measure one clip. Undefined quantities are None, including unvoiced F0."""
    core = _active(audio)
    if spectrum is None:
        spectrum = spectrum_metrics(core)
    mod = {"4_20hz": None, "20_120hz": None}
    if len(core.samples) >= core.rate/4 and core.samples.any() and core.rate > 240:
        env = np.abs(signal.hilbert(core.samples, axis=0))
        env = sm.resample(sm.Audio(core.rate, env), 1000).samples
        f, p = signal.welch(env, 1000, nperseg=min(1000, len(env)), nfft=1000, axis=0)
        p = p.sum(axis=1) / np.sum(env.mean(axis=0)**2)
        mod = {"4_20hz": float(p[(f >= 4) & (f < 20)].sum()),
               "20_120hz": float(p[(f >= 20) & (f <= 120)].sum())}
    return dict(**spectrum, **_timbre(core), **_envelope(audio), **_pitch(core),
                pressure_full=_moments(audio.samples), pressure_gt300hz=_crackle(audio),
                modulation=mod)


def compare_to_reference(cand: sm.Audio, ref: sm.Audio):
    """Compare active-RMS matched events over their common bandwidth and elapsed time."""
    rate = min(cand.rate, ref.rate)
    clips = []
    for audio in (cand, ref):
        core = _active(audio)
        if core.rate != rate:
            core = sm.resample(core, rate)
        rms = np.sqrt(np.mean(core.samples**2))
        if not rms:
            raise ValueError("reference comparison requires non-silent audio")
        clips.append(sm.Audio(rate, core.samples/rms))
    distances = []
    for n in sm.WINDOWS:
        # Average power over time before logging. Temporal order belongs to the envelope score.
        db = [10*np.log10(np.maximum(np.mean(sm.stft(c.samples, n)**2, axis=0), 1e-10)) for c in clips]
        distances.append(float(np.mean(abs(db[0]-db[1]))))
    powers = np.array([_bands(*_spectrum(c)) for c in clips])
    cand_db, ref_db = 10*np.log10(np.maximum(powers, 1e-10))
    delta = cand_db - ref_db
    summary = []
    for i in np.argsort(-abs(delta)):
        if abs(delta[i]) >= 3 and powers[:, i].max() >= 1e-4:
            summary.append(f"{delta[i]:+.1f} dB {'excess' if delta[i] > 0 else 'short'} in {LABELS[i]}")
    env = [_rms(c.samples, max(1, round(.01*rate))) for c in clips]
    n = min(map(len, env))
    corr = None
    if n >= 3 and all(e[:n].std() > 1e-8 for e in env):
        corr = float(np.corrcoef(env[0][:n], env[1][:n])[0, 1])
    return dict(log_stft_distance_db=float(np.mean(distances)), band_delta_db=dict(zip(BANDS, delta.tolist())),
                envelope_correlation=corr, summary=summary)
