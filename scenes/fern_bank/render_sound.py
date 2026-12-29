# /// script
# requires-python = "==3.12.*"
# dependencies = ["numpy==2.5.5", "scipy==1.18.1", "pillow==13.0.0"]
# ///
"""Fern Bank, 432 frames. A procedural stereo field for the five listener positions.

One seed, no sample or impulse files, no device playback. The source model is
stochastic. The acoustic model uses direct and image paths, individual arrivals
at each ear and a short scattering tail. Absolute SPL is not calibrated.

The programme lasts 864,000 stereo frames. At 7 m expect a lift of
2–4 dB relative to 16 m. At 42 cm depth expect a centroid below 600 Hz, less
than 1% of power above 4 kHz, and closer ear correlation than in the air.
Target -29.5 dBFS RMS over the programme and peaks below -9 dBFS.
"""
from argparse import ArgumentParser
from pathlib import Path
import wave

import numpy as np
from PIL import Image, ImageDraw
from scipy import signal
from scipy.io import wavfile

RATE = 48_000
FPS = 24
CUTS = [0, 108, 180, 276, 348, 432]
T = np.arange(CUTS[-1] * (RATE // FPS)) / RATE
N = len(T)
RNG = np.random.default_rng(20261229)


def rms(x):
    return np.sqrt(np.mean(x*x))


def unit(x):
    return x / rms(x)


def band(x, low, high):
    sos = signal.butter(2, (low, high), btype="bandpass", fs=RATE, output="sos")
    return signal.sosfilt(sos, x, axis=0)


def eddies(low, high, seconds, variation):
    """Independent pressure and turbulence intensity for each physical scale."""
    n = round(18 / seconds) + 4
    t = T / seconds + 1
    k = t.astype(int)
    f = t-k
    a = RNG.normal(size=n)
    v = a[k] + (a[k+1]-a[k])*f*f*(3-2*f)
    p = band(RNG.normal(size=N), low, high)
    return unit(p * (1 + variation*np.tanh(v)))


def bubbles(rate, radius_mm, scatter, companions, delay, depth=0., cycles=3.2):
    """Poisson clusters of pinched air. Radii vary within each impact.

    Small-amplitude spherical bubble resonance, f = sqrt(3γP/ρ)/(2πR).
    Neck closure relaxes toward f. Integrating that instantaneous frequency
    avoids a phase jump. Closely spaced daughters share the pressure transient.
    """
    fr = np.sqrt(3*1.4*(101325+9810*depth)/1000)/(2*np.pi)
    pressure = np.zeros(N)
    packet_time = 0.
    while True:
        packet_time += RNG.exponential(1/rate)
        if packet_time >= 18:
            break
        radius = radius_mm * np.exp(RNG.normal(0, scatter))
        amplitude = RNG.uniform(.32, 1.25)
        for j in range(1 + RNG.poisson(companions)):
            onset = packet_time + (RNG.exponential(delay) if j else 0.)
            first = round(onset*RATE)
            if first >= N:
                continue
            mm = np.clip(radius*np.exp(RNG.normal(-.12 if j else 0., .205)), .66, 11.)
            hz = fr*1000/mm
            tau = RNG.uniform(.61, 1.39)*cycles/hz
            close = tau*RNG.uniform(.5, 1.4)
            t = np.arange(min(N-first, int(8*tau*RATE)))/RATE
            phase = t + RNG.uniform(.05, .19)*close*np.expm1(-t/close)
            shape = np.exp(-t/tau) * np.expm1(-3*hz*t)**2
            amp = amplitude * (RNG.uniform(.22, .79) if j else 1.)
            pressure[first:first+len(t)] += amp * shape * np.sin(2*np.pi*hz*phase)
    return unit(pressure)


def overtopping(seed):
    """A stone intermittently traps a little pool, then water clears its lip.
    One short pulse changes several bubble populations on the same bank.
    """
    rng = np.random.default_rng(seed)
    time = 0.
    flux = np.ones(N)
    while time < 18:
        time += .08+rng.exponential(.59)
        start = round(time*RATE)
        tau = rng.uniform(.018, .094)
        age = (T[start:start+round(9*tau*RATE)]-time)/tau
        flux[start:start+len(age)] += rng.uniform(.46, 1.39)*age**2*np.exp(2-2*age)
    return unit(flux)


def creek(seed):
    # One small obstruction. The closely packed bubbles form a continuous
    # stream and a few larger air pockets make separate, fleeting water notes.
    bed = .29*eddies(156, 635, .59, .19) + .35*eddies(475, 2010, .169, .25)
    flecks = .143*eddies(1320, 4750, .057, .49)
    gravel = .47*bubbles(61, 2.62, .393, 2.42, .009, cycles=4.2)
    ripples = .33*bubbles(136, 1.51, .298, 2.36, .007)
    pockets = .332*bubbles(5.7, 3.69, .324, 2.18, .024, cycles=5.18)
    flash = overtopping(seed)
    details = flash*(flecks+gravel+ripples) + (.71+.29*flash)*pockets
    return unit(band(bed+details, 82, 6200))


def jet():
    # Independent patches of the plunge excite the gorge at different
    # angles. Reusing one random pressure for the whole lip reinforced
    # the strongest wall reflections, giving the fall a metallic timbre.
    plunge = .484*eddies(68, 386, .884, .111) + .51*eddies(265, 1584, .346, .131)
    froth = .199*eddies(872, 4270, .117, .19) + .442*bubbles(396, 3.29, .492, 1.32, .005)
    foam = .302*bubbles(268, 1.68, .361, 1.7, .004)
    return plunge+froth+foam


def path(source, x, z, h, ear):
    """Two ears 17 cm apart. Positive heights are in air, negative in water.

    The air sees a stiff reflecting pool. Below it a pressure-release
    boundary inverts the image. Strata and boulder returns arrive later.
    """
    wet = ear < 0
    assert (h < 0) == wet
    speed = 1481 if wet else 343
    d = np.linalg.norm([x, z, h-ear])
    first = d/speed
    ir = np.zeros((round((first+.38)*RATE), 2))
    taps = np.arange(-8, 9)

    def arrival(dx, dz, dy, gain, layer):
        for channel, offset in enumerate((-.085, .085)):
            length = np.linalg.norm([dx-offset, dz, dy])
            sample = length * RATE/speed
            i = round(sample)
            kernel = np.sinc(taps + (i-sample)) * np.hanning(len(taps))
            side = 1 + (.034 if wet else .23)*(offset/.085)*dx/length
            layer[i+taps, channel] += gain*side*(d/length)*kernel/kernel.sum()

    arrival(x, z, h-ear, 1., ir)
    arrival(x, z, h+ear, -.895 if wet else .189, ir)
    walls = np.zeros_like(ir)
    for image in (-4.36-x, 5.14-x, x+9.50, x-9.50):
        # A small spread in return path mimics the separate reflecting faces
        # of a rough wall, avoiding the tonal echo of one infinite plane.
        for _ in range(5):
            arrival(image+RNG.normal(0, .32), z+RNG.normal(0, .41),
                    h-ear+RNG.normal(0, .19), .113 if wet else .063, walls)
    ir += band(walls, 55, 2440 if wet else 3880)
    delay = np.arange(len(ir))/RATE-first
    rt = .093 if wet else .314
    dt = delay-(.004 if wet else .012)
    decay = np.where(dt > 0., np.exp(-6.91*dt/rt), 0.)
    tail = band(RNG.normal(size=ir.shape)*decay[:, None], 112, 1410 if wet else 2670)
    ir += unit(tail)*(.076 if wet else .197)/np.sqrt(len(ir))
    # Relative levels are set by the listener mix below. Keep the interaural
    # and reflected/direct ratios intact within a path.
    return unit(signal.oaconvolve(source[:, None], ir, axes=0)[:N])


def fade(x):
    u = np.clip(x, 0., 1.)
    return u*u*(3-2*u)


def shift(frame, length):
    return fade((T-frame/FPS)/length+.5)[:, None]


def mix():
    # The same fluid pressure drives the air and immersed impact. Smaller
    # eddies turn over sooner. Fine spatter is lost along the longer path.
    plunge = jet()
    spray = jet()
    left = path(creek(4768), -.82, .63, .052, .39)
    right = path(creek(2181), 1.24, .82, .062, .44)

    def airborne(x, z, ear, rolloff):
        body = path(band(plunge, 48, rolloff), x-.13, z, .28, ear)
        drops = path(band(spray, 72, rolloff), x+.16, z+.19, 1.36, ear)
        return unit(.79*body+.613*drops)

    afar = airborne(-.51, 16., 1.31, 3790)
    close = airborne(-.13, 7., .92, 5290)
    pool = airborne(-.39, 10., .47, 4360)

    # Equal-power change between arrival times, ordinary gain interpolation
    # for the continuous close bank. A single sound crosses the first cut.
    move = shift(108, .893)
    air = .812*np.cos(move*np.pi/2)*afar + 1.267*np.sin(move*np.pi/2)*close
    air += (.519-.142*move)*left + (.394-.083*move)*right
    rise = fade((T-14.5)/3.5)[:, None]
    emerge = (.968+.096*rise)*pool + (.559-.165*rise)*left + (.373+.027*rise)*right

    # Move to the liquid side. A local hydrodynamic field and entrained
    # bubbles persist while the reflected path and the dominant source change.
    core = .62*eddies(51, 251, .73, .279) + .43*eddies(135, 482, .39, .322)
    core += .28*band(plunge, 62, 633)
    bubbling = .79*bubbles(154, 5.35, .38, 2.46, .009, .47)
    bubbling += .36*bubbles(4.17, 6.21, .289, 3.04, .017, .30)
    roll = path(core, .39, 1.97, -.65, -.42)
    pool_bed = path(bubbling, -.52, .48, -.59, -.42)
    skin = .29*plunge + .41*eddies(168, 915, .22, .339)
    skin += .56*bubbles(89, 3.87, .411, 2.21, .012, .08)
    surface = path(band(skin, 87, 1980), .73, .32, -.08, -.18)
    lift = shift(276, .89)
    # A diffuse current below the listener has very little interaural
    # shift. Keep it separate from the delayed returns off the banks.
    current = eddies(84, 417, .253, .194)[:, None]
    submerged = (.561-.057*lift)*roll + .329*current
    submerged += (.35-.095*lift)*pool_bed + (.113+.294*lift)*surface

    dive = shift(180, .438)
    climb = shift(348, .514)
    stereo = np.cos(dive*np.pi/2)*air + np.sin(dive*np.pi/2)*submerged
    stereo = np.cos(climb*np.pi/2)*stereo + np.sin(climb*np.pi/2)*emerge
    stereo *= (fade(T/.41)*fade((T[-1]-T)/.96))[:, None]
    return unit(stereo)*10**(-29.5/20)


def write(stereo, path):
    assert stereo.shape == (864000, 2) and np.isfinite(stereo).all()
    assert np.max(np.abs(stereo)) < 10**(-9/20)
    # 24-bit little-endian PCM, TPDF at one least-significant bit.
    dither = RNG.random(stereo.shape) - RNG.random(stereo.shape)
    pcm = np.rint(stereo*2**23 + dither).astype("<i4")
    pcm[[0, -1]] = 0
    with wave.open(str(path), "wb") as out:
        out.setnchannels(2)
        out.setsampwidth(3)
        out.setframerate(RATE)
        out.writeframes(pcm.view(np.uint8).reshape(-1, 4)[:, :3].tobytes())


def describe(stereo, spectrum):
    db = lambda x: 20*np.log10(x)
    for name, a, b in zip(["All", "16 m", "7 m", "-42 cm", "-18 cm", "Rise"],
                          [0]+CUTS[:-1], [432]+CUTS[1:]):
        y = stereo[a*2000:b*2000]
        f, p = signal.welch(y, RATE, axis=0, nperseg=8192)
        p = p.mean(axis=1)
        p /= p.sum()
        print(f"{name:>6}   {a:3}–{b-1:3}    peak {db(abs(y).max()):6.2f} dBFS  "
              f"RMS {db(rms(y)):6.2f} dBFS   centroid {f@p:5.0f} Hz  "
              f">4 kHz {100*p[f>4000].sum():4.2f}%   LR {np.corrcoef(y.T)[0,1]:.3f}")

    # Log-frequency spectrogram. Time grid at the actual cut frames.
    f, t, spec = signal.stft(stereo.mean(axis=1), RATE, nperseg=4096, noverlap=3376)
    grid = np.geomspace(14000., 50., 352)
    power = np.stack([np.interp(grid, f, abs(col)**2) for col in spec.T], axis=1)
    w = np.clip((10*np.log10(power+1e-14)+112)/61, 0., 1.)
    colors = np.stack((w**2, w**1.22, .086+.62*w), axis=-1)
    sheet = Image.fromarray(np.uint8(colors*255))
    chart = Image.new("RGB", (sheet.width+74, 401), (14, 21, 24))
    chart.paste(sheet, (62, 29))
    draw = ImageDraw.Draw(chart)
    for hz in (50, 125, 250, 500, 1000, 2000, 4000, 8000, 14000):
        y = np.argmin(abs(grid-hz)) + 29
        draw.text((54, y), f"{hz} Hz", fill="white", anchor="rm")
    for frame, label in zip(CUTS, ("16 m", "7 m", "42 cm below", "18 cm below", "Rise")):
        x = int(np.argmin(abs(t-frame/FPS))) + 62
        draw.text((x+6, 8), f"{frame/FPS:g} s     {label}", fill="white")
        draw.line((x, 23, x, 382), fill="#82c8d1")
    chart.save(spectrum, quality=95)


if __name__ == "__main__":
    cli = ArgumentParser(description=__doc__)
    cli.add_argument("--out", type=Path, required=True)
    folder = cli.parse_args().out
    folder.mkdir(parents=True, exist_ok=True)
    wav = folder / "fern_bank_3d.wav"
    write(mix(), wav)
    rate, pcm = wavfile.read(wav)
    assert rate == RATE and len(pcm) == N
    describe(pcm.astype(float)/2**31, folder / "spectrum.webp")
