"""Dark spot candidates in a native crop. No assumption that a spot is pigment."""
import numpy as np
from scipy import fft, ndimage


DIAMETERS = .46 * 2 ** (np.arange(6) / 2)
THRESHOLDS = (.10, .15, .20)
RADII = np.array([.75, 1.5, 2.5, 4.0])
TRIALS = 99


def _filters(shape, ppm):
    # DCT-II is a reflected extension. Match a Gaussian spot of sigma s with
    # inner/outer blur s/sqrt(2), s*sqrt(2). Its peak DoG is 2/3 - 1/3.
    h, w = shape
    q2 = np.pi**2 * ((np.arange(h)[:, None] / h)**2 + (np.arange(w) / w)**2)
    s2 = (DIAMETERS[:, None, None] * ppm)**2 / (8 * np.log(2))
    return (3 * (np.exp(-q2 * s2 / 4) - np.exp(-q2 * s2))).astype(np.float32)


def _spots(dark, ppm, filters, border, minimum, limit=None):
    # Closing log darkness bridges thin bright hair crossings. Do not mask
    # out pixels here: K uses the overlap area of a rectangular observation.
    close = 2 * round(.15 * ppm) + 1
    field = ndimage.grey_closing(dark.astype(np.float32), size=close)
    response = fft.idctn(fft.dctn(field) * filters, axes=(-2, -1))
    peaks = (response > minimum) & (response == ndimage.maximum_filter(response, 3))
    i, y, x = np.nonzero(peaks[:, border:-border, border:-border])
    x, y = x + border, y + border
    score = response[i, y, x]
    # Curvature ratio >= 1:8 at the maximum rejects long grooves and hairs.
    xx = 2 * score - response[i, y, x+1] - response[i, y, x-1]
    yy = 2 * score - response[i, y+1, x] - response[i, y-1, x]
    xy = (response[i, y+1, x+1] + response[i, y-1, x-1]
          - response[i, y+1, x-1] - response[i, y-1, x+1]) / 4
    keep = xx * yy - xy**2 >= (8 / 81) * (xx + yy)**2
    order = np.flatnonzero(keep)
    order = order[np.argsort(-score[order], kind="stable")]
    accepted = []
    for j in order:
        d = DIAMETERS[i[j]]
        if any((x[j]-a)**2 + (y[j]-b)**2 < (.5 * ppm * (d+c))**2
               for a, b, c, _ in accepted):
            continue
        accepted.append((x[j], y[j], d, score[j]))
        if len(accepted) == limit:
            break
    return np.asarray(accepted, dtype=float).reshape(-1, 4)


def _stats(points, window):
    n = len(points)
    delta = np.abs(points[:, None, :] - points[None, :, :])
    distance = np.hypot(delta[..., 0], delta[..., 1])
    np.fill_diagonal(distance, np.inf)
    # Ordered pairs. Dividing by the fraction of overlapping area removes
    # the rectangular boundary bias, with E[K(r) | N] = pi*r^2 for CSR.
    weights = np.prod(window) / (n * (n-1) * np.prod(1 - delta / window, axis=2))
    return [distance.min(axis=1).mean(), *(weights[distance <= r].sum() for r in RADII)]


def _summary(draws, observed):
    out = dict(draws=len(draws), nn_mean_mm_p025_50_975=None,
               K_mm2_p025_50_975=None, p_nn_le=None, p_K_ge=None)
    if len(draws) != TRIALS:
        out["status"] = "fewer_than_two_spots" if observed is None else "insufficient_candidates"
        return out
    samples = np.asarray(draws)
    intervals = np.percentile(samples, [2.5, 50, 97.5], axis=0).T
    out.update(status="ok", nn_mean_mm_p025_50_975=intervals[0].tolist(),
               K_mm2_p025_50_975=intervals[1:].tolist(),
               p_nn_le=float((1 + (samples[:, 0] <= observed[0]).sum()) / (1 + TRIALS)),
               p_K_ge=((1 + (samples[:, 1:] >= observed[1:]).sum(axis=0)) / (1 + TRIALS)).tolist())
    return out


def _hair_sensitivity(y, spots, border, ppm, seed):
    # A bright strand can create a dark ridge beside it after local filtering.
    # Reject a corridor around extended white top-hat responses. The remaining
    # window is irregular, so its translation weights must change too.
    light = np.log(np.maximum(y, 1e-4))
    white = ndimage.white_tophat(light, size=2*round(.20*ppm)+1)
    labels, _ = ndimage.label(white>.20, structure=np.ones((3,3)))
    ids = [j for j, box in enumerate(ndimage.find_objects(labels), 1)
           if max(part.stop-part.start for part in box) >= 2*ppm]
    keep = np.ones(y.shape, bool)
    if ids:
        keep = ndimage.distance_transform_edt(~np.isin(labels, ids)) > .50*ppm
    keep = keep[border:-border, border:-border]
    ij = spots[:,[1,0]].astype(int) - border
    good = ij[keep[tuple(ij.T)]]
    n = len(good)
    window = np.argwhere(keep)
    if not len(window):
        raise ValueError('Hair control excluded entire observation window')
    result = dict(veto_fraction=1-keep.mean(), count=n, density_mm2=n*ppm**2/len(window),
                  method='Exclude 0.50 mm near bright lines (log top-hat >0.20, span >=2 mm). Pixel-mask CSR.')
    if n < 2:
        return dict(result, status='fewer_than_two_spots')
    shape = tuple(2*np.array(keep.shape)-1)
    overlap = np.rint(fft.irfft2(abs(fft.rfft2(keep.astype(float),s=shape))**2,s=shape))
    def masked_stats(points):
        delta = points[:, None, :]-points[None, :, :]
        d = np.hypot(delta[:,:,0],delta[:,:,1])/ppm
        np.fill_diagonal(d,np.inf)
        pairs = overlap[delta[:,:,0],delta[:,:,1]]
        weights = len(window)**2 / (n*(n-1)*pairs*ppm**2)
        return [d.min(axis=1).mean(), *(weights[d<=r].sum() for r in RADII)]
    observed = masked_stats(good)
    rng = np.random.default_rng(seed)
    draws = [masked_stats(window[rng.choice(len(window),n,replace=False)]) for _ in range(TRIALS)]
    return dict(result, status='ok', nn_mean_mm=observed[0], K_mm2=observed[1:],
                poisson=_summary(draws,observed))


def measure(y, ppm, seed):
    """Return JSON-ready statistics and [x_px, y_px, FWHM_mm] crop pixel centers."""
    border = int(np.ceil(DIAMETERS[-1] * ppm / 2))
    window = (np.array(y.shape[::-1]) - 2 * border) / ppm
    if min(window) <= RADII[-1] or border < 1:
        raise ValueError("Spot window must span more than 4 mm on both axes after trimming")
    filters = _filters(y.shape, ppm)
    candidates = _spots(-np.log(np.maximum(y, 1e-4)), ppm, filters, border, THRESHOLDS[0])
    spots = candidates[candidates[:, 3] > THRESHOLDS[1], :3]
    n = len(spots)
    observed, poisson, fbm, attempts = None, [], [], 0
    if n >= 2:
        observed = _stats(spots[:, :2] / ppm, window)
        rng = np.random.default_rng(seed)
        poisson = [_stats(rng.random((n, 2)) * window, window) for _ in range(TRIALS)]
        # Finite periodic fBm surrogate, H=.5. Match count by rank *after*
        # identical detection and suppression. Field amplitude then cancels.
        h, w = y.shape
        f2 = fft.fftfreq(h)[:, None]**2 + fft.rfftfreq(w)**2
        f2[0, 0] = np.inf
        amplitude = (f2**(-.75)).astype(np.float32)
        while len(fbm) < TRIALS and attempts < TRIALS * 2:
            attempts += 1
            noise = rng.standard_normal(y.shape, dtype=np.float32)
            field = fft.irfft2(fft.rfft2(noise) * amplitude, s=y.shape)
            peaks = _spots(field, ppm, filters, border, 0, n)
            if len(peaks) == n:
                fbm.append(_stats(peaks[:, :2] / ppm, window))
    result = dict(
        count=n, density_mm2=float(n / window.prod()), border_px=border, window_mm=window.tolist(),
        diameter_mm_p10_50_90=np.percentile(spots[:, 2], [10, 50, 90]).tolist() if n else [None]*3,
        nn_mean_mm=float(observed[0]) if observed else None, radii_mm=RADII.tolist(),
        K_mm2=[float(k) for k in observed[1:]] if observed else [None]*len(RADII),
        threshold_counts={f"{t:.2f}": int((candidates[:, 3] > t).sum()) for t in THRESHOLDS},
        detector=dict(signal="-ln(max(Y,1e-4))", square_closing_px=2 * round(.15 * ppm) + 1,
                      gaussian_FWHM_mm=DIAMETERS.tolist(), score="3*DoG(s/sqrt(2),s*sqrt(2))",
                      threshold_gt=.15, min_curvature_ratio=.125, suppression="nonoverlapping FWHM discs"),
        spatial="Rectangular translation K, ordered pairs N(N-1). Raw NN vs same window. Pointwise +1 tails.",
        nulls="Fixed N uniform CSR; periodic Gaussian PSD f^-3, DC=0, strongest N detected peaks.",
        seed=int(seed), poisson=_summary(poisson, observed), fbm=dict(_summary(fbm, observed), attempts=attempts),
        hair_sensitivity=_hair_sensitivity(y, spots, border, ppm, seed+1000))
    return result, spots
