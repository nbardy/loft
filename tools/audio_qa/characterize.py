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
        indices = np.searchsorted(freq, edges)
        band = slice(indices[0], indices[-1])
        pooled = stereo[band].sum()
        if not pooled or pooled < total*1e-4:
            return None, None
        worst = float(-10*np.log10(np.clip(fold[band].sum()/pooled, 1e-12, 1)))
        bounds = [float(edges[0]), float(edges[-1])]
        for i, (a, b) in enumerate(zip(indices, indices[1:])):
            p = stereo[a:b].sum()
            if p and p >= total * 1e-4:
                loss = -10 * np.log10(np.clip(fold[a:b].sum() / p, 1e-12, 1))
                # Reject chance cancellations in narrow bands with few independent bins.
                effective = p*p / (stereo[a:b]**2).sum()
                if loss > 10 or (1-2*fold[a:b].sum()/p)*np.sqrt(2*effective) > 3.5:
                    if loss > worst:
                        worst = float(loss)
                        bounds = edges[i:i+2].tolist()
        return worst, bounds

    def band(lo, hi):
        a, b = np.searchsorted(freq, [lo, hi])
        x, y = left[max(1, a):b], right[max(1, a):b]
        l, r = (abs(x)**2).sum(), (abs(y)**2).sum()
        if not l * r or l + r < 2e-8 * total:
            return None
        edges = np.geomspace(max(1, lo), hi, 1 + int(np.ceil(12 * np.log2(hi / max(1, lo)))))
        return dict(correlation=float(np.clip((x * y.conj()).real.sum() / np.sqrt(l*r), -1, 1)),
                    ild_db=float(10 * np.log10(l/r)), mono_notch_db=notch(edges)[0])

    loss, bounds = notch(1000 * 2.**(np.arange(-44.5, 25)/12))
    return dict(sub=band(0, 120), mid=band(120, 1800), high=band(1800, max(1801, freq[-1]+1)),
                mono_fold_notch_db=loss, mono_fold_band_hz=bounds)


def _half_power(p, i, direction):
    j = i
    target = p[i] / 2
    while 0 <= j < len(p) and p[j] > target:
        j += direction
    if not 0 <= j < len(p):
        return None
    return j - direction * (target - p[j]) / (p[j-direction] - p[j])


def _filter(x, sr, cutoff, kind):
    # Even reflection makes a cusp at a crossing. Odd reflection continues the slope.
    pad = min(len(x)-1, round(.05*sr))
    sos = signal.butter(4, cutoff, kind, fs=sr, output="sos")
    return signal.sosfiltfilt(sos, x, axis=0, padtype="odd", padlen=pad)


def _decay_q(x, sr, hz, spacing):
    """Fit the interior of a free exponential, rejecting beats and sustained lines."""
    n = len(x)
    if n < sr*.08:
        return None
    half = min(20, spacing*.4, hz*.25, (sr/2-hz)*.8)
    if half <= 0:
        return None
    pad = 0
    if n*half/sr >= 8:
        # A reflected leading impulse would dominate the analytic signal of a quiet comb.
        pad = round(.1*sr)
        x = np.pad(x, pad)
        x = _filter(x, sr, (hz-half, hz+half), "bandpass")
    elif spacing < hz*.5:
        return None
    # For fast single modes the bandpass impulse response would outlast the signal.
    env = abs(signal.hilbert(x))[pad:pad+n]
    start, end = int(.3*n), int(.75*n)
    y = np.log(np.maximum(env[start:end], 1e-30))
    t = np.arange(len(y))/sr
    slope, offset = np.polyfit(t, y, 1)
    if slope*t[-1] > -1 or (y-slope*t-offset).std() > .04:
        return None
    return float(-np.pi*hz/slope)


def ringing(core, f_lo=60., f_hi=8000., top_k=8):
    """Find lines above a ±¼-octave floor. Track them independently of peak ranking."""
    x, sr = core.samples, core.rate
    n = 2*round(sr*.25)
    if n < 16 or len(x) < sr/20 or not x.any():
        return []
    padded = np.pad(x, ((n//2, n//2), (0, 0)))
    f, p = signal.welch(padded, sr, nperseg=n, nfft=4*n, detrend=False, axis=0)
    p = p.mean(axis=1)
    db = 10*np.log10(np.maximum(p, 1e-30))
    indices, _ = signal.find_peaks(db, height=db.max()-35, prominence=4)
    candidates = []
    for i in indices[np.argsort(-p[indices])]:
        hz = f[i]
        if not f_lo <= hz <= f_hi:
            continue
        a, b = np.searchsorted(f, hz * 2.**np.array([-.25, .25]))
        prom = db[i] - np.median(db[a:b])
        if prom < 8 or any(abs(hz-f[j]) < max(3*f[1], hz*.005) for j, _ in candidates):
            continue
        lo, hi = _half_power(p, i, -1), _half_power(p, i, 1)
        if lo is None or hi is None or (hi-lo)*f[1] > hz/8:
            continue
        candidates.append((i, prom))
    if not candidates:
        return []
    # Require actual lower partials. A single detected F0 cannot explain itself.
    freqs = np.array([f[i] for i, _ in candidates])
    harmonic = set()
    for base in freqs:
        orders = np.rint(freqs/base)
        match = (orders <= 16) & (abs(freqs-orders*base) <= np.maximum(1, .006*freqs))
        if len(set(orders[match])) >= 3:
            harmonic.update(freqs[match])

    size = min(len(x), round(.2*sr))
    bins, _, z = signal.stft(x.T, sr, nperseg=size, boundary=None, padded=False)
    power = np.mean(abs(z)**2, axis=0)
    energy = power.sum(axis=0)
    power = power[:, energy > energy.max()*10**-3.5]
    y = x[:, (x*x).sum(axis=0).argmax()]
    peaks = []
    # Rank by level and contrast together, so a quiet harmonic cannot monopolize the list.
    ranked = sorted(candidates, key=lambda v: db[v[0]] + v[1], reverse=True)
    for i, prom in ranked[:top_k]:
        hz = f[i]
        a, b = np.searchsorted(bins, hz * 2.**np.array([-.25, .25]))
        # At low frequencies the octave can contain only the Hann main lobe.
        local = power[max(0, min(a, round(hz/bins[1])-4)):max(b, round(hz/bins[1])+5)]
        if not local.size:
            continue
        tol = max(3, hz*.015)
        close = abs(bins-hz) <= max(tol, bins[1]/2)
        track = bins[close][power[close].argmax(axis=0)]
        strength = power[close].max(axis=0)
        seen = ((strength > 4*np.median(local, axis=0)) & (strength > .001*strength.max())
                & (abs(track-hz) <= max(3, .01*hz)))
        persistence = seen.mean()
        drift = 100*np.std(track[seen])/hz if seen.any() else None
        kind = "unexplained_ring"
        if hz in harmonic:
            kind = "harmonic"
        elif seen.sum() >= 3 and persistence >= .5 and drift <= 1:
            kind = "stationary_drone"
        spacing = min((abs(hz-other) for other in freqs if other != hz), default=np.inf)
        q = _decay_q(y, sr, hz, spacing)
        if q is not None:
            kind = "unexplained_ring"
        peaks.append(dict(hz=float(hz), prominence_db=float(prom), kind=kind,
                          level_db=float(db[i]), persistence=float(persistence),
                          drift_pct=drift, q_est=q))
    return peaks


def shared_modes(rows):
    """Cluster independent file labels, never counting sections or repeated peaks twice."""
    lines = [(p["hz"], r["label"]) for r in rows if "section_s" not in r
             for p in r.get("tones", []) if p.get("tail_stationary") or (
                 p["persistence"] >= .5 and p["drift_pct"] is not None and
                 p["drift_pct"] <= 1 and p["q_est"] is None)]
    groups = []
    while len(lines) >= 3:
        windows = [[(f, name) for f, name in lines if abs(f-hz) <= .015*hz] for hz, _ in lines]
        group = max(windows, key=lambda w: len({name for _, name in w}))
        names = sorted({name for _, name in group})
        if len(names) < 3:
            break
        # Keep the reported center within 1.5% of both ends, including skewed clusters.
        observed = [f for f, _ in group]
        center = np.clip(np.median(observed), max(observed)/1.015, min(observed)/.985)
        groups.append(dict(kind="shared_cavity_mode", hz=float(center),
                           stems=names))
        lines = [item for item in lines if item not in group]
    return groups


def spectrum_metrics(core):
    f, z = _spectrum(core)
    return dict(bands_pct=dict(zip(BANDS, (100*_bands(f, z)).tolist())),
                stereo=_stereo(f, z), tones=ringing(core))


def _timbre(core):
    x, sr = core.samples, core.rate
    result = dict(centroid_hz=None, rolloff95_hz=None, slope_db_oct=None, flatness=None,
                  centroid_drift_hz_s=None, drone_index=None, dyn_db={})
    if len(x) < 8 or not x.any():
        return result
    n = min(len(x), max(8, round(.1*sr)))
    # Include the last complete frame even when the hop doesn't divide the clip.
    starts = np.unique(np.r_[np.arange(0, len(x)-n+1, n//2), len(x)-n])
    frames = np.lib.stride_tricks.sliding_window_view(x, n, axis=0)[starts]
    f = fft.rfftfreq(n, 1/sr)
    power = np.mean(abs(fft.rfft(frames*signal.windows.hann(n, sym=False)))**2, axis=1)
    power[:, 1:(n+1)//2] *= 2
    energy = power.sum(axis=1)
    active = energy > energy.max()*10**-3.5
    if not active.any():
        return result
    for key, a, b in (("sub", 0, 120), ("mid", 120, 1800), ("hi", 1800, np.inf)):
        levels = power[:, (f >= a) & (f < b)].sum(axis=1)
        db = 10*np.log10(np.maximum(levels[active], energy.max()*1e-12))
        result["dyn_db"][key] = float(np.diff(np.percentile(db, [10, 95]))[0])
    p = power[active].mean(axis=0)
    result.update(centroid_hz=float(f @ p/p.sum()),
                  rolloff95_hz=float(f[np.searchsorted(np.cumsum(p), .95*p.sum())]),
                  flatness=float(np.exp(np.mean(np.log(np.maximum(p/p.mean(), 1e-20))))))
    if active.sum() >= 3:
        e = energy[active]
        track = (power[active] @ f)/e
        result["centroid_drift_hz_s"] = float(np.polyfit(starts[active]/sr, track, 1, w=np.sqrt(e))[0])
        spectra = power[active]/e[:, None]
        flux = np.mean(abs(np.diff(np.log1p(1000*spectra), axis=0)).sum(axis=1))
        dominant = f[spectra.argmax(axis=1)]
        fixed = np.mean(abs(dominant-f[p.argmax()]) <= .01*f[p.argmax()])
        result["drone_index"] = float(fixed/(1 + flux/100))
    if result["flatness"] >= .02 and sr >= 12000:
        edges = 60*2.**(np.arange(21)/3)
        # Average density, not integrated energy. Pink has equal energy per octave.
        density = np.array([np.mean(p[a:b]) for a, b in zip(np.searchsorted(f, edges[:-1]),
                           np.searchsorted(f, edges[1:])) if b > a])
        if len(density) == 20 and density.min() > 0:
            result["slope_db_oct"] = float(np.polyfit(np.log2(edges[:-1]), 10*np.log10(density), 1)[0])
    return result


def _rms(x, block):
    starts = np.arange(0, len(x), block)
    return np.sqrt(np.add.reduceat((x*x).mean(axis=1), starts) / np.minimum(block, len(x)-starts))


def _envelope(audio):
    sr, x = audio.rate, audio.samples
    out = dict(attack_ms=None, t60_s=None, fit_r2=None)
    if not x.any():
        return out
    env = ndimage.maximum_filter1d(abs(x).max(axis=1), max(1, round(sr*.001)))
    peak = env.argmax()
    front = np.r_[0., env[:peak+1]/env[peak]]
    # Last crossings avoid timing a previous event as part of this attack.
    def crossing(threshold):
        i = np.flatnonzero(front < threshold)[-1]
        return i+(threshold-front[i])/(front[i+1]-front[i])
    out["attack_ms"] = float(1000*(crossing(.9)-crossing(.1))/sr)
    block = max(1, round(.005*sr))
    rms = _rms(x[peak:], block)
    if len(rms) < 12 or not rms.max():
        return out
    sq = rms**2
    sq[-1] *= (len(x)-peak-block*(len(rms)-1))/block
    energy = np.cumsum(sq[::-1])[::-1]
    db = 10*np.log10(np.maximum(energy/energy[0], 1e-20))
    levels = 10*np.log10(np.maximum(ndimage.uniform_filter1d(sq, 5), 1e-20))
    fits = []
    for drop in (25, 35):
        ids = np.flatnonzero((db <= -5) & (db >= -drop))
        if len(ids) < 8 or db[-1] > -drop:
            break
        y = db[ids]
        duration = ids*block/sr
        slope, intercept = np.polyfit(duration, y, 1)
        if slope >= 0 or not y.var():
            return out
        r2 = 1-(y-slope*duration-intercept).var()/y.var()
        # Integrated energy always falls. Check actual pressure for re-excitation.
        segment = levels[ids]
        if (r2 < .95 or -60/slope > 2.5*len(x)/sr or
                levels[ids[0]] - levels[np.argmax(db <= -drop)] < drop-6 or
                segment[0]-segment[-1] < drop-8 or
                np.any(segment-ndimage.minimum_filter1d(segment, 11, origin=5, mode="nearest") > 3)):
            return out
        fits.append((-60/slope, r2))
    if fits and abs(fits[0][0]/fits[-1][0]-1) <= .25:
        out.update(t60_s=float(fits[-1][0]), fit_r2=float(fits[-1][1]))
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
    if sr <= 3000 or len(x) < 64:
        return None
    high = _filter(x, sr, 300, "highpass")
    # Finite endpoints need not be zero crossings even with odd extension.
    margin = min(round(.05*sr), len(x)//10)
    active = sm.active_slice(audio)
    interior = high[max(active.start, margin):min(active.stop, len(x)-margin)]
    moments = _moments(interior if interior.size else high[active])
    # Resolve sparse impulse pairs on the original waveform. Filtering creates
    # pre-ringing that the short window would count as separate arrivals.
    span = x[active]
    sparse = np.count_nonzero(span) < .1*span.size
    n = min(len(x)//2, 64 if sparse else 512)
    hop = n//8 if sparse else n//4
    # Reject sub-bass before windowing. Even a Hann leaks enough into the
    # first high bins to pass a local MAD test on an otherwise noiseless bed.
    f, _, z = signal.stft((x if sparse else high).T, sr, nperseg=n, noverlap=n-hop, boundary=None, padded=False)
    magnitude = np.sqrt((abs(z[:, f >= 1500])**2).mean(axis=0))
    flux = np.maximum(0, np.diff(np.log1p(100*magnitude))).mean(axis=0)
    width = min(round(.2*sr/hop), len(flux)) | 1
    median = ndimage.median_filter(flux, width)
    mad = ndimage.median_filter(abs(flux-median), width)
    distance = max(1, round(sr*(.0015 if sparse else .015)/hop))
    hits, _ = signal.find_peaks(flux, height=np.maximum(1e-4, median+4.5*1.4826*mad),
                                prominence=3*mad, distance=distance)
    return dict(**moments, burst_count=len(hits), burst_rate_hz=len(hits)*sr/len(x))


def _pitch(core, f0_min=65):
    sr = core.rate
    x = core.samples[:, np.argmax((core.samples**2).sum(axis=0))]
    size, hop = round(.05*sr), max(1, round(.005*sr))
    out = dict(f0_hz=None, jitter_local_pct=None, pitch_span_semitones=None,
               voiced_fraction=None, hnr_db=None, hnr_saturated=None)
    if size < 16 or len(x) < size or not x.any():
        return out
    # Raw impulse trains lose ACF support after just one sample of timing variation.
    impulsive = np.count_nonzero(x) < .05*len(x)
    if impulsive and sr > 3000:
        x = _filter(x, sr, 1200, "lowpass")
    frames = np.lib.stride_tricks.sliding_window_view(x, size)[::hop]
    energies = frames.var(axis=1)
    ids = np.flatnonzero(energies > energies.max()*.01)
    periods = np.full(len(frames), np.nan)
    scores = []
    lag = np.arange(int(sr/f0_min)+3)
    for index in ids:
        y = frames[index] - frames[index].mean()
        ac = signal.correlate(y, y, method="fft")[size-1:size-1+len(lag)]
        sq = np.r_[0., np.cumsum(y*y)]
        # Never normalize FFT roundoff in a silent overlap into a voiced frame.
        left, right = sq[size-lag], sq[-1]-sq[lag]
        supported = np.minimum(left, right) > .01*sq[-1]
        ac = np.divide(ac, np.sqrt(left*right), out=np.zeros_like(ac), where=supported)
        peaks, _ = signal.find_peaks(ac, height=.7)
        peaks = peaks[peaks >= max(2, int(sr/1000))]
        if not len(peaks):
            continue
        i = peaks[np.argmax(ac[peaks] >= .95*ac[peaks].max())]
        a, b, c = ac[i-1:i+2]
        d = .5*(a-c)/(a-2*b+c) if a-2*b+c else 0.
        if sr/(i+d) < f0_min:
            continue
        periods[index] = i+d
        scores.append(b-.25*(a-c)*d)
    if len(scores) < 3 or len(scores) < .5*len(ids):
        return out
    r = np.clip(np.median(scores), 1e-6, 1-1e-6)
    rates = sr/periods[np.isfinite(periods)]
    out.update(f0_hz=float(np.median(rates)), voiced_fraction=len(scores)/len(ids),
               pitch_span_semitones=float(12*np.log2(np.percentile(rates, 99)/np.percentile(rates, 1))),
               hnr_db=float(10*np.log10(r/(1-r))), hnr_saturated=bool(r >= 1-1e-5))
    if impulsive:
        peaks, _ = signal.find_peaks(x, height=.25*x.max(), distance=.7*np.nanmedian(periods))
        periods = np.diff(peaks)
    if len(periods) >= 3:
        triples = np.lib.stride_tricks.sliding_window_view(periods, 3)
        valid = triples[triples.max(axis=1) < 2**.15*triples.min(axis=1)]
        if len(valid):
            out["jitter_local_pct"] = float(100*np.mean(abs(valid[:, 1]-valid.mean(axis=1)))/valid.mean())
    return out


def characterize(audio: sm.Audio, *, spectrum=None):
    """Standalone calls include the spectrum. Audits store shared quantities only once."""
    core = _active(audio)
    shared = spectrum_metrics(core) if spectrum is None else spectrum
    bands = np.array(list(shared["bands_pct"].values()))
    body = bands[2:4].sum()
    roughness = None
    if len(core.samples) >= core.rate/4 and core.samples.any() and core.rate > 1500:
        # Avoid normalizing filter leakage when no audible carriers are present.
        roughness = float(sm.roughness_band(core).sum()) if bands[4:6].sum() > .0001 else 0.
    timbre = _timbre(core)
    if timbre["drone_index"] is not None:
        # Broadband energy can dominate the loudest bin even under a locked whine.
        for p in shared["tones"]:
            if p["kind"] == "stationary_drone":
                locked = p["persistence"] * (1-p["drift_pct"]) * min(1, p["prominence_db"]/24)
                timbre["drone_index"] = max(timbre["drone_index"], locked)
    return dict(**(shared if spectrum is None else {}), **timbre, **_envelope(audio), **_pitch(core),
                pressure_full=_moments(core.samples), pressure_gt300hz=_crackle(audio),
                hf_body_db=sm.db(np.sqrt(bands[5]/body)) if body else None,
                roughness_20_120hz=roughness)


def _correlation(a, b):
    n = min(len(a), len(b))
    if n >= 3 and min(a[:n].std(), b[:n].std()) > 1e-8:
        return float(np.corrcoef(a[:n], b[:n])[0, 1])
    return None


def _align(clips, block):
    env = [_rms(c.samples, block) for c in clips]
    a, b = [np.log1p(100*e/e.max()) for e in env]
    limit = min(200, min(len(a), len(b))//2)
    # Positive lag means the event occurs later in the reference.
    scores = []
    for lag in range(-limit, limit+1):
        r = _correlation(a[max(0, -lag):], b[max(0, lag):])
        if r is not None:
            scores.append((r, -abs(lag), lag))
    if not scores:
        return None, None
    r, _, lag = max(scores)
    return r, lag


def compare_to_reference(cand: sm.Audio, ref: sm.Audio, mode="auto"):
    """Keep the v1 codec score. Style uses audible content and aligned event timing."""
    rate = min(cand.rate, ref.rate)
    def common(a):
        return sm.resample(a, rate) if a.rate != rate else a

    # Codec regression trims at the native rate before resampling, as in v1.
    clips = [common(_active(a)) for a in (cand, ref)]
    if not all(c.samples.any() for c in clips):
        raise ValueError("reference comparison requires non-silent audio")
    block = max(1, round(.01*rate))
    corr = _correlation(*[_rms(c.samples, block) for c in clips])
    ratio = (len(cand.samples)/cand.rate)/(len(ref.samples)/ref.rate)
    if mode == "auto":
        mode = "codec" if .95 <= ratio <= 1.05 and corr is not None and corr > .95 else "style"
    if mode not in ("codec", "style"):
        raise ValueError("unknown reference mode")
    style = mode == "style"
    lag = None
    excluded = []
    note = None
    if style:
        if .49*rate <= 30:
            raise ValueError("style comparison requires Nyquist above 30 Hz")
        infra = 100*_bands(*_spectrum(clips[1]))[0]
        note = f"raw reference {infra:.2f}% below 25 Hz excluded"
        hi = min(16000, .49*rate)
        clips = [sm.Audio(rate, _filter(common(c).samples, rate, (30, hi), "bandpass"))
                 for c in (cand, ref)]
        if not all(c.samples.any() for c in clips):
            raise ValueError("no comparable passband energy")
        corr, lag = _align(clips, block)
        if corr is not None and corr > .5 and .8 <= ratio <= 1.25:
            # Crop matched events only. Keep unrelated style distributions intact.
            offsets = [max(0, -lag)*block, max(0, lag)*block]
            n = min(len(c.samples)-a for c, a in zip(clips, offsets))
            clips = [sm.Audio(rate, c.samples[a:a+n]) for c, a in zip(clips, offsets)]
            # Remove unmatched pre-roll pilots from a strong event match. Use
            # the same bounds on both sides so the STFT grids stay synchronized.
            if lag and corr > .9:
                env = [_rms(c.samples, block) for c in clips]
                overlap = np.flatnonzero(np.minimum(*[e/e.max() for e in env]) > .02)
                if len(overlap):
                    start = max(0, overlap[0]-2)*block
                    stop = (overlap[-1]+3)*block
                    clips = [sm.Audio(rate, c.samples[start:stop]) for c in clips]
                    corr = _correlation(*[_rms(c.samples, block) for c in clips])
        elif not .8 <= ratio <= 1.25:
            corr = lag = None
        clips = [_active(c) for c in clips]
        excluded = ["<25 Hz", f">{hi/1000:g} kHz"]
    for i, clip in enumerate(clips):
        rms = np.sqrt(np.mean(clip.samples**2))
        if not rms:
            raise ValueError("no comparable passband energy")
        clips[i] = sm.Audio(rate, clip.samples/rms)
    distances = []
    for n in sm.WINDOWS:
        power = np.array([np.mean(sm.stft(c.samples, n)**2, axis=0) for c in clips])
        if style:
            freq = fft.rfftfreq(n, 1/rate)
            power = power[:, (freq >= 30) & (freq <= hi)]
            if not power.size:
                continue
        floor = max(1e-8, 1e-6*power.max()) if style else 1e-10
        db = 10*np.log10(np.maximum(power, floor))
        distances.append(float(np.mean(abs(db[0]-db[1]))))
    powers = []
    for clip in clips:
        freq, z = _spectrum(clip)
        if style:
            z[(freq < 30) | (freq > hi)] = 0
        powers.append(_bands(freq, z))
    powers = np.array(powers)
    db = 10*np.log10(powers+1e-4 if style else np.maximum(powers, 1e-10))
    delta = db[0]-db[1]
    summary, deltas = [], {}
    for i, band in enumerate(BANDS):
        if style and (i == 0 or powers[:, i].max() < .001):
            if i:
                excluded.append(band)
            continue
        deltas[band] = float(delta[i])
    for i in np.argsort(-abs(delta)):
        supported = powers[:, i].min() >= .001 if style else powers[:, i].max() >= 1e-4
        if BANDS[i] in deltas and abs(delta[i]) >= 3 and supported:
            summary.append(f"{delta[i]:+.1f} dB {'excess' if delta[i] > 0 else 'short'} in {LABELS[i]}")
    return dict(mode=mode, log_stft_distance_db=float(np.mean(distances)), band_delta_db=deltas,
                envelope_correlation=corr, best_lag_ms=None if lag is None else lag*block*1000/rate,
                uninformative=excluded, ref_safety_note=note, summary=summary)
