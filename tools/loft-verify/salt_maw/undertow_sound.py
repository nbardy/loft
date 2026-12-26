# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26", "scipy>=1.13"]
# ///
"""Undercurrent, 348 frames at 24 fps. Run using uv run --offline --script.

Pass OUTPUT --ledger ledger.json for the shot. The JSON holds the Crossing
station and aperture, cumulative issued_m3 and landed_m3, and t (313 values
each from 0 through 26 s at 12 Hz), plus scalar hit_s in scene seconds.
OUTPUT --analytical writes a separately named rehearsal with estimated sand
flux and contact. Neither mode requires a saved impulse response or a GPU.
"""
import argparse
from pathlib import Path

import numpy as np
from scipy import ndimage, signal

import score
from score import FS, filtered, finite, ramp, scale

START = 1.25
FRAMES = 348
END = START + FRAMES / 24
SPAN = 107.83277  # Arc length between banks for Inward's 25.2 m/s, 0.683 rad throw.
BODY = 192.
TICKS = np.arange(313) / 12


def measured(path):
    data = score.load(path)
    t, s, jaw, lost, returned = (finite(np.asarray(data[k], dtype=float))
                                 for k in ('t', 'station', 'aperture', 'issued_m3', 'landed_m3'))
    hit = float(data['hit_s'])
    if any(x.shape != TICKS.shape for x in (t, s, jaw, lost, returned)) or not np.allclose(t, TICKS):
        raise ValueError("Expected 313 observations on the 12 Hz scene clock")
    if not (START < hit < END and np.all(np.diff(s) > 0) and jaw.min() >= 0 and jaw.max() <= 1):
        raise ValueError("Invalid aperture, travel or first contact")
    if any(x[-1] <= 0 or np.any(np.diff(x) < 0) for x in (lost, returned)):
        raise ValueError("Expected cumulative sand volumes")
    # The receipt at tick i counts the material moved during the preceding
    # interval. Locate its rate half a tick earlier, before interpolation.
    # A stray first grain is inaudible. Locate the first five percent of
    # the release leading up to the collar crossing the launch plane.
    released = np.interp(0., s, lost)
    if released <= 0:
        raise ValueError("No sand released before the collar crossed the crest")
    launch = float(np.interp(.05*released, lost, t))
    return s, jaw, 12*np.diff(lost), 12*np.diff(returned), hit, launch


def rehearsal():
    s = 25.2*(TICKS-2.4)
    jaw = ramp(-8, 13, s)*(1-ramp(17, SPAN-14.5, s))
    hit = 6.05
    u = TICKS[1:]-1/24
    flow = np.zeros_like(u)
    for start, stop in ((1.96, 2.4+BODY/25.2), (hit, 2.4+(BODY+SPAN)/25.2)):
        flow += (1+3*np.exp(-((u-start-.38)/.44)**2))*ramp(start-.2, start+.25, u)*(1-ramp(stop-.5, stop+.2, u))
    return s, jaw, flow, np.interp(u-1.3, u, flow, left=0), hit, 1.96


def compose(station, aperture, issue, landing, hit, launch):
    rng = np.random.default_rng(9807)
    t = np.arange(round(END*FS))/FS
    s = np.interp(t, TICKS, station)
    jaw = score.trajectory(TICKS, aperture)(t)
    cut = ramp(4.18, 4.46, t)

    def flow(rate):
        active = rate[rate > 0]
        power = ndimage.gaussian_filter1d(rate, 1.15) / np.percentile(active, 85)
        return np.sqrt(np.interp(t, TICKS[1:]-1/24, 2*power/(1+power)))

    def air(lo, hi):
        return scale(filtered(rng.standard_normal(len(t)), [lo, hi], 'bandpass'))

    def stereo(x, pan):
        return np.column_stack((np.sqrt(1-pan)*x, np.sqrt(1+pan)*x))

    def pulse(at, attack, decay):
        age = np.maximum(0, t-at)
        return -np.expm1(-age/attack)*np.exp(-age/decay)

    def time_at(q):
        return float(np.interp(q, station, TICKS))

    # Three independently fluttering valves. A short pulse excites a darker
    # constriction at small apertures and a brighter, breathier open mouth.
    lung = 37+24*jaw-18*ramp(3.04, 5.65, t)+2.2*air(.65, 3.8)
    folds = np.zeros_like(t)
    for rate in (.925, 1., 1.046):
        phase = np.cumsum(lung*rate*(1+.105*air(4, 33))) * (2*np.pi/FS)
        folds += np.maximum(0, np.sin(phase))**7 * (.82+.22*air(3, 17))
    drive = scale(folds-folds.mean()) + .47*air(70, 1400)
    throat = scale(filtered(drive, [48, 158], 'bandpass'))
    narrow = scale(filtered(drive, [174, 288], 'bandpass'))
    open_mouth = scale(filtered(drive, [315, 587], 'bandpass'))
    voice = .61*throat + .47*((1-jaw)*narrow + jaw*open_mouth) + .12*air(521, 1850)
    voice *= jaw**1.23*(1-.36*cut)*(.93+.16*air(.8, 4.2))

    # Keep a field microphone between the banks through the camera cut.
    # Invert the arc-length chart to get the travelling collar in metres.
    # Resampling on arrival supplies its Doppler shift exactly once.
    x = np.linspace(0, 88.43369, 512)
    slope = np.tan(.683)
    k = 9.81/(25.2*np.cos(.683))**2
    arc = np.r_[0, np.cumsum(np.hypot(1., slope-k*(x[1:]+x[:-1])/2)*np.diff(x))]
    dx = np.interp(s, arc, x)
    y = 28.80025 + dx*(slope-.5*k*dx)
    distance = np.sqrt((dx-44)**2+(y-10)**2+26**2)
    arrival = t+distance/score.C
    mouth = stereo(np.interp(t, arrival, voice*41/distance, left=0),
                   np.interp(t, arrival, .011*(dx-44)))

    # Both banks are roughly 52 m away. A ground pulse travels ahead of the
    # airborne grit. Keep the two arrivals distinct even at the second bank.
    blast = np.zeros_like(mouth)
    for at, side, weight, sink in ((launch, -.42, .84, .66), (hit, .49, 1.12, 1.18)):
        thud = pulse(at+.047, .018*sink, .52*sink)*(.86*air(36, 88/sink)+.46*air(89, 195))
        fracture = pulse(at+.15, .006, .142)*(.51*air(172, 688)+.23*air(750, 3250/sink))
        collapse = pulse(at+.39*sink, .082, .84*sink)*(.61*air(49, 125)+.25*air(192, 475))
        blast += stereo(weight*(thud+fracture+collapse), side)

    # A thread passes a bank every 63 m of travel. The ridges loading the
    # second bank are further back on the same shaft.
    body = np.zeros_like(mouth)
    for q, side in ((0, -.46), (SPAN, .46)):
        u = s-q
        engaged = ramp(-18, 3, u)*(1-ramp(BODY-13, BODY+3, u))
        ridge = (.5+.5*np.cos(2*np.pi*u/63+.19*air(.4, 1.6)))**3
        wear = .21*air(39, 92)+.154*air(113, 318)+.066*air(396, 861)
        grind = wear*engaged*(.56+.91*ridge+.13*air(2, 12))
        body += stereo(np.interp(t-.094, t, grind, left=0), side)

    # Issued material drives the sheets, returning grains drive short,
    # uncorrelated bursts in the foreground even after the spine is gone.
    sheet = np.interp(t-.15, t, flow(issue), left=0)
    rain = np.interp(t-.15, t, flow(landing), left=0)
    gust = .86+.17*air(.4, 2.8)
    dust = stereo(sheet*(.18*air(88, 295)+.094*air(401, 1281)), -.38+.76*ramp(hit-.1, 10.6, t))
    dust += stereo(rain*(.097*air(162, 772)+.044*air(761, 2350)), -.3+.66*ramp(hit, 11.7, t))
    wind = stereo(gust*(.062*air(74, 282)+.019*air(804, 1770)), .16*air(.42, .92).clip(-3, 3))
    for ear in range(2):
        taps = rng.random(len(t)) < .0018
        clumps = np.sqrt(ndimage.uniform_filter1d(taps.astype(float), 432)/.0018)
        dust[:, ear] += (.031*sheet+.032*rain)*(.35+.65*clumps)*air(1200, 5220)
        wind[:, ear] += gust*(.048*air(118, 401)+.014*air(1147, 4011))

    # The open ends no longer support the walls as the last segment passes.
    # Follow each slump with loose grains striking the lee slope.
    for q, side, strength in ((BODY, -.49, .54), (BODY+SPAN, .51, .83)):
        release = time_at(q)
        sink = pulse(release+.047, .071, .47)*(.41*air(41, 83)+.19*air(85, 207))
        scatter = pulse(release+.15, .12, .36)*(.21*air(277, 671)+.065*air(1257, 3070))
        blast += stereo(strength*(sink+scatter*rain), side)

    direct = finite(mouth+blast+body+dust+wind)
    # Short, absorptive dune returns, with the far wall across the listener.
    reflected = filtered(direct, 704, 'lowpass')
    room = np.zeros_like(direct)
    for delay, gain in ((.039, .134), (.114, .086), (.207, .063), (.384, .031)):
        offset = round(delay*FS)
        room[offset:] += gain*reflected[:-offset, ::-1]
    stems = dict(mouth=mouth, banks=blast, body=body, sand=dust, wind=wind, echoes=room)
    cues = dict(lift=launch, open=time_at(13), hit=hit, reentry=time_at(SPAN),
                tail_leaves=time_at(BODY), tail_enters=time_at(BODY+SPAN))
    return {k: finite(v[round(START*FS):]) for k, v in stems.items()}, cues


if __name__ == '__main__':
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument('output', type=Path)
    mode = cli.add_mutually_exclusive_group(required=True)
    mode.add_argument('--ledger', type=Path)
    mode.add_argument('--analytical', action='store_true')
    args = cli.parse_args()
    name = 'rehearsal' if args.analytical else 'Undercurrent'
    dest = args.output / name
    dest.parent.mkdir(parents=True, exist_ok=True)
    stems, events = compose(*(rehearsal() if args.analytical else measured(args.ledger)))
    master = finite(sum(stems.values()))
    highpass = signal.butter(4, 32, 'highpass', fs=FS, output='sos')
    master, gains = score.print_mix(signal.sosfiltfilt(highpass, master, axis=0))
    if master.shape != (FRAMES*FS//24, 2):
        raise ValueError("Picture and sound clocks differ")
    delivered = score.store(dest.with_suffix('.wav'), master)
    np.savez(dest.with_suffix('.npz'), **{k: v.astype(np.float32) for k, v in stems.items()})
    receipt = dict(source='analytical' if args.analytical else args.ledger.name,
                   scene_s=events, frame={k: round((v-START)*24, 2) for k, v in events.items()},
                   ground_delay_s=.047, sand_delay_s=.15, gains=gains, **score.measure(delivered))
    score.save(dest.with_suffix('.json'), receipt)
    print(dest, receipt['frame'], 'peak', receipt['true_peak'], 'crest', receipt['crest_db'])
