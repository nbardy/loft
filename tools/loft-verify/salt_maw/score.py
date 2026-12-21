# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26", "scipy>=1.13"]
# ///
"""Listen at the moving camera. The input is a measured movie and its sand receipts."""
import json
import os
from pathlib import Path
import sys
import subprocess

import numpy as np
from scipy import interpolate, signal, ndimage
from scipy.io import wavfile

sys.path.insert(0, str(Path(__file__).resolve().parents[3] / 'tools/audio_qa'))
from spectral_metrics import Audio, band_shares, true_peak, integrated_lufs
from math_critic import evaluate_math_signals

OUT = Path(os.environ.get('OUT', 'out/sandworm_atlas')).resolve()
IR = OUT / 'acoustics'
FS = 48_000
C = 343.
RATE = 480
LEAD = .94


def load(path):
    return json.loads(path.read_text())


def save(path, data):
    path.write_text(json.dumps(data, indent=2, allow_nan=False) + '\n')


def finite(x):
    if not np.isfinite(x).all():
        raise FloatingPointError("Nonfinite source or pressure state")
    return x


def ramp(a, b, x):
    u = np.clip((x-a)/(b-a), 0., 1.)
    return u*u*(3.-2.*u)


def length(v):
    return np.linalg.norm(v, axis=-1)


def rms(a):
    return float(np.sqrt(np.mean(a**2)))


def db(g):
    return float(20*np.log10(max(1.e-12, g)))


def scale(a):
    r = rms(a)
    if not 1.e-15 < r < 1.e7:
        raise ValueError(f"Invalid energy {r}")
    return a/r


def filtered(a, freq, shape, order=3):
    sos = signal.butter(order, freq, btype=shape, fs=FS, output='sos')
    return finite(signal.sosfilt(sos, finite(a), axis=0))


def split(a, shape):
    # LR4. Two identical Butterworth sections preserve the same phase
    # on both sides of the direct / wave-equation crossover.
    return filtered(filtered(a, 90., shape, 2), 90., shape, 2)


def trajectory(t, values):
    f = interpolate.PchipInterpolator(t, np.array(values), axis=0)
    return lambda at: f(np.clip(at, t[0], t[-1]))


def controls(frame):
    t = np.array([v['t'] for v in frame])
    assert np.all(np.diff(t) > 0)
    tube = [v['tube'][0] for v in frame]

    def read(pts):
        return trajectory(t, pts)

    aperture = read([s['area'] for s in tube])
    emerged = read([s['open'] for s in tube])
    origin = read([s['centre'] for s in tube])
    direction = read([s['axis'] for s in tube])
    sites = [read([v['vents'][k] for v in frame]) for k in range(2)]
    if any(v['runners'] for v in frame):
        assert all(len(v['runners']) == 1 for v in frame)
        sites.append(read([v['runners'][0] for v in frame]))
    return origin, direction, aperture, emerged, sites


def playback(frames, cuts):
    """Project the action continuously and each camera only on its own cut."""
    # A sparse uncut study still spans thirteen seconds.
    duration = sum(row['n'] for row in cuts)/24 if cuts else 13.
    starts = [0.]
    if cuts:
        assert len(frames) == round(duration*24)
        for row in cuts:
            starts.append(starts[-1]+row['n']/24)
        times = [row['a'] for row in cuts]+[cuts[-1]['b']]
        assert all(c['b']==d['a'] for c,d in zip(cuts,cuts[1:]))
    else:
        cuts = [dict(name='Uncut', n=len(frames), a=0., b=duration)]
        starts.append(duration)
        times = starts
    # Extrapolate the physical clock to cover the sound in flight before
    # the first frame. Do not hold a single grain in place during pre-roll.
    slope = np.diff(times)/np.diff(starts)
    assert np.all(slope>0)
    padded = [times[0]-slope[0],*times,times[-1]+slope[-1]]
    def advance(t):
        return np.interp(t,[-1.,*starts,duration+1],padded)
    t0 = -.125 if times[0]>0 else 0.
    T = np.arange(round(FS*t0),round(FS*duration))/FS
    X = np.arange(-round(FS*LEAD),round(FS*(duration+.62)))/FS
    total = np.zeros_like(T)
    positions = []
    j = 0
    overlap = .04
    def fade(t):
        return .5-.5*np.cos(np.pi*np.clip(.5+.5*t/overlap,0.,1.))
    for i,row in enumerate(cuts):
        group = frames[j:j+row['n']]
        j += row['n']
        a,b = starts[i:i+2]
        sim = np.array([x['t'] for x in group])
        assert np.all(np.diff(sim)>0)
        at = a+(sim-row['a'])/slope[i]
        if row['name']!='Uncut':
            assert np.max(abs(at-(a+np.arange(row['n'])/24)))<1.e-8
        lo = t0 if i==0 else a-overlap
        hi = duration if i==len(cuts)-1 else b+overlap
        interval = slice(round((lo-t0)*FS),round((hi-t0)*FS))
        grid = np.arange(int(np.floor(lo*RATE)),int(np.ceil(hi*RATE))+1)/RATE
        eye = trajectory(at,[v['camera'] for v in group])(grid)
        pan = trajectory(at,[v['panAxis'] for v in group])(grid)
        pan /= length(pan)[:,None]
        weight = np.ones_like(T[interval])
        if i>0:
            weight *= fade(T[interval]-a)
        if i+1<len(cuts):
            weight *= 1.-fade(T[interval]-b)
        total[interval] += weight
        positions.append((row['name'],interval,grid,eye,pan,weight))
    assert j==len(frames) and np.max(abs(total-1.))<1.e-10
    return X,T,advance,positions


def track_rates(source, action, sim):
    clock = load(IR / source / (action+'.json'))
    rate = clock['rate']
    time = np.arange(len(clock['rows']['loft']))/rate
    out = {}
    for k, raw in clock['rows'].items():
        radius = dict(strike=.018, second=.021, rain=.036, loft=.024, skin=.023).get(k, .056)
        y = ndimage.gaussian_filter1d(np.array(raw, dtype=float), radius*rate)
        if y.max() > 0:
            y = np.sqrt(y / y.max())
        out[k] = np.interp(sim, time, y, left=0., right=0.)
    return out, clock['profile']


def bore(dry, diving, X, sim):
    # Crossfade inputs so that a reflection from the previous pose
    # can finish at its own date. The first probe is at the mouth.
    keys = ['seed','breach','release','sky']
    keys += ['dive'] if diving else ['bow','bank','sieve','shut','rise']
    models = [load(IR / (key+'.json')) for key in keys]
    mid = np.array([m['t'] for m in models])
    assert np.all(np.diff(mid) > 0)
    delays = np.array([m['direct'] for m in models])
    low = split(dry, 'lowpass')
    voiced = np.zeros_like(X)
    direct = np.zeros_like(X)
    arrival = np.interp(sim,mid,delays)
    ir_data = []
    for i,(key,g) in enumerate(zip(keys,models)):
        raw = np.fromfile(IR/(key+'.bin'), dtype='<f4').reshape(-1,4)
        assert g['steps'] == 1152 and abs(g['dt']*1800.-1.) < 1.e-8
        sample = raw[:g['steps'],0].astype(float)
        finite(sample)
        # Weight by step width. A discrete unit sample must keep its
        # integral, even when the time grid changes under the convolution.
        ir = signal.resample_poly(sample,80,3,window=('kaiser',8.6))*(3/80)
        ir_data.append(ir)
        weight = np.ones_like(X)
        if i > 0:
            weight *= ramp(mid[i-1],mid[i],sim)
        if i+1 < len(keys):
            weight *= 1.-ramp(mid[i],mid[i+1],sim)
        # Avoid having two direct peaks as the virtual tract changes
        # length. Shift the drive by the change in acoustic distance.
        dt = arrival-g['direct']
        input_p = np.interp(X-dt,X,weight*low,left=0.,right=0.)
        voiced += finite(signal.fftconvolve(input_p,ir)[:len(X)])
        direct += np.interp(X-arrival,X,weight*dry,left=0.,right=0.)
    wet = split(voiced, 'lowpass')
    high = split(direct, 'highpass')
    # A single gain for all poses preserves aperture level differences.
    gain = rms(split(direct,'lowpass'))/rms(wet)
    return gain*wet + high, gain*wet, np.concatenate([np.r_[a,np.zeros(FS//5)] for a in ir_data]), gain


def radiate(mono, source, X, T, advance, listeners, *, height=0., image=0., axis=None, close=False):
    """Each listener hears one moving source and its lossy ground image."""
    pair = np.zeros((len(T),2))
    logs = []
    soft = filtered(mono, 720., 'lowpass', 2) if image else None
    for name,interval,clock,eye,pan,weight in listeners:
        times = T[interval]
        log = {'name':name, 'max_residual_samples':0.}
        for ear in range(2):
            p = eye + (-.087 if ear == 0 else .087)*pan
            for bounce in range(2 if image else 1):
                root = clock.copy()
                for _ in range(10):
                    pos = source(advance(root))
                    pos[:,1] += height
                    if bounce:
                        pos[:,1] = -pos[:,1]
                    diff = pos-p
                    radius = length(diff)
                    previous = root
                    root = clock-radius/C
                residual = float(np.max(np.abs(root-previous))*FS)
                if residual > .12 or np.any(np.diff(root) <= 0):
                    raise ValueError(f'Noncausal motion or unresolved arrival {name} {residual}')
                log['max_residual_samples'] = max(log['max_residual_samples'],residual)
                unit = diff/np.maximum(.02,radius)[:,None]
                az = np.sum(pan*unit,axis=1)
                spread = 1. + (.26 if ear==1 else -.26)*az
                if axis is not None:
                    facing = -np.sum(unit*axis(advance(root)),axis=1)
                    spread *= .83 + .28*np.maximum(-.47, facing)
                # An extended surface source approaches a finite solid angle.
                size = 15. if close else 41.
                att = (np.hypot(90.,size)/np.hypot(radius,size))**.74
                level = spread*att*(image if bounce else 1.)
                grid = np.interp(times,clock,root)
                dry = np.interp(grid,X,soft if bounce else mono,left=0.,right=0.)
                pair[interval,ear] += weight*np.interp(times,clock,level)*dry
                if ear==0 and not bounce:
                    log['distance_m'] = [float(radius.min()),float(radius.max())]
                    log['at'] = [[float(t),float(np.interp(t,root,clock))] for t in
                         (1.,1.53,2.28,3.58,6.61,6.982,7.03,8.37,9.92,11.4)
                         if root[0]<=t<=root[-1]]
        logs.append(log)
    return finite(pair),logs


def friction(contact, X, T, sim, emit):
    """Independent scratch attacks at each measured gate and bed site."""
    rng = np.random.default_rng(435121)
    bed = contact['bed']
    lips = contact.get('lips')
    bank = np.zeros((len(T),2))
    rake = np.zeros_like(bank)
    paths = []
    rate = bed['rate']
    stamps = (np.arange(len(bed['work']))-.5)/rate
    peak = max(max(bed['press']),max(bed['ease']))
    def pressure(q):
        y = ndimage.gaussian_filter1d(np.array(q),.028*rate)
        return np.sqrt(np.interp(sim,stamps,y,left=0.,right=0.)/peak)

    def rough(lo,hi):
        return scale(filtered(rng.standard_normal(len(X)),[lo,hi],'bandpass',2))

    for site in bed['sites']:
        load,release = pressure(site['press']),pressure(site['ease'])
        def at(t):
            return np.tile(np.array(site['position'],float),(len(t),1))
        slip = np.clip(1.+.424*rough(3.3,17),.06,1.88)
        hard = .159*rough(59,137) + .238*rough(147,524) + .115*rough(630,1530)
        tail = .103*rough(239,851) + .052*rough(913,2623)
        wave = load*slip*hard + release*tail
        x,path = emit(wave,at)
        bank += x
        paths.append(path)
    if lips:
        for lane,track in enumerate(lips['tracks']):
            route = trajectory(lips['start']+np.arange(len(track['position']))/lips['rate'],track['position'])
            events = np.array(track['inlet'])
            assert sim[0]<events.min() and sim[-1]>events.max()
            # Linear deposition conserves pulse area across a sample boundary.
            q = (np.interp(events,sim,X)-X[0])*FS
            j = np.floor(q).astype(int)
            u = q-j
            mass = rng.uniform(-1,1,len(q))
            mass *= np.exp(.82*rng.normal(size=len(mass)))
            pulse = np.zeros_like(X)
            np.add.at(pulse,j,mass*(1.-u))
            np.add.at(pulse,j+1,mass*u)
            assert abs(pulse.sum()-mass.sum())<1.e-8
            # Fixed impulse energy. Preserve the different quantities
            # crossing each stream, including in the slow shots.
            tint = 1.+.097*(lane-1)
            y = filtered(pulse,[149*tint,629*tint],'bandpass',2)
            z = filtered(pulse,[861*tint,2687*tint],'bandpass',2)
            air = filtered(pulse,[2411*tint,4913*tint],'bandpass',2)
            hiss = .94*y+.288*z+.067*air
            x,path = emit(hiss,route,close=True,image=.078)
            rake += x
            paths.append(path)
    return bank,rake,paths


def ripple(pad, rng, crossing):
    # The mouth is metres across. Eleven elastic strips bend successively
    # along a crease. Their phases lose coherence during the release.
    output = np.zeros_like(pad)
    n = 11
    for j in range(n):
        start = round(crossing*FS*(j+rng.uniform(.04,.96))/n)
        step = rng.uniform(.81,1.24)
        length = min(len(pad)-start,round(len(pad)/step))
        if length<=0:
            continue
        # Pitch is resampled at source. The moving listener contributes
        # the only Doppler shift, after the segments are summed.
        age = np.arange(length)*step
        gain = (1 if rng.uniform()>.5 else -1)*rng.uniform(.64,1.23)
        output[start:start+length] += gain*np.interp(age,np.arange(len(pad)),pad)
    return output/np.sqrt(n)


def folds(valves, X, T, sim, emit, width=0.):
    """A crease releases on a material patch, then rings in auditory time."""
    pitch = valves['pitch']
    vents = valves['passes']
    assert len(vents)==3 and .2<pitch<.84 and np.min(np.diff(sim))>0.
    field = np.zeros((len(T),2))
    paths = []
    for i,edge in enumerate(vents):
        t = np.arange(len(edge['position']))/valves['rate']
        route = trajectory(t,edge['position'])
        pressure = np.zeros_like(X)
        air = np.interp(sim,t,edge['open'])
        times = []
        events = edge['events']
        for k,event in enumerate(events):
            if event['t']<sim[0] or event['t']>sim[-1]:
                continue
            # Seed per event. Removing the pre-roll or starting at the
            # second bank should not change the timbre of later creases.
            rng = np.random.default_rng([73290,i,k])
            speed = event['speed']
            a = np.interp(event['t'],sim,X)
            start = np.searchsorted(X,a)
            stop = np.searchsorted(X,a+.557)
            age = X[start:stop]-a
            load = abs(speed)/4.5
            c = np.clip((46.,42.5,49.2)[i]+2.91*load+rng.normal(0.,2.88),39.,57.)
            f = c/(2.*pitch)
            fall = rng.uniform(.054,.126)*(1. if speed>0 else .79)
            phase = (age+.0041*(-np.expm1(-age/.023)))*2.*np.pi*f
            # Unequal local thickness spreads the upper modes. A faster
            # opening excites more of the rough edge of each wrinkle.
            pad = np.sin(phase)*np.exp(-age/fall)
            for n,amp,ratio in [(2,.621,.73),(3,.536,.61),(5,.319,.40),(8,.17,.26)]:
                ring = phase*rng.uniform(n-.34,n+.34)+rng.uniform(-np.pi,np.pi)
                pad += amp*np.sin(ring)*np.exp(-age/(fall*ratio))
            grit = rng.standard_normal(age.size)
            scuff = filtered(grit,[189.,1647.],'bandpass',2)
            pad += (1.+.648*load)*scuff*np.exp(-age/.022)
            onset = ramp(0.,rng.uniform(.0018,.0065),age)
            gain = .22*load**.84*rng.uniform(.72,1.26)
            pad *= onset*(1.-ramp(.47,.55,age))
            crossing = width*np.interp(event['t'],t,edge['radius'])/c
            if crossing>0:
                pad = ripple(pad,rng,crossing)
            pressure[start:stop] += np.sign(speed)*gain*pad
            times.append([k,float(a),float(f),float(gain),float(crossing)])
        # The rolled edge can go under before the attached sound dies.
        closed = filtered(pressure,83.,'lowpass',2)
        output = pressure*air+.195*closed*(1.-air)
        pair,path = emit(output,route,image=.133,close=True)
        field += pair
        paths.append(dict(events=times,path=path,rms=rms(pair)))
    return field,paths


def compose(frames, action, table='portproof', contact=None, cuts=(), lead=(), anatomy=None, width=0.):
    dive = action == 'Spring'
    X,T,advance,listeners = playback(frames,cuts)
    sim = advance(X)
    origin,axis,area,exposed,sites = controls([*lead,*frames])
    rate,profile = track_rates(table,action,sim)
    def emit(wave,source,**kwargs):
        return radiate(wave,source,X,T,advance,listeners,**kwargs)
    def window(a,b,c,d):
        return ramp(a,b,sim)*(1-ramp(c,d,sim))
    rng = np.random.default_rng(757321)
    def texture(lo,hi,kind=3):
        return scale(filtered(rng.standard_normal(len(X)), [lo,hi],'bandpass',kind))

    def clumps(lo,hi,density):
        # A granular stream of pulse clusters. Each pulse changes sign
        # independently. Cluster ages follow a renewal process.
        events = rng.random(len(X)) < density/FS
        impulses = events*rng.uniform(-1,1,len(X))
        return scale(filtered(impulses,[lo,hi],'bandpass',2))

    def swell(a,b):
        return np.clip(1+.19*texture(a,b,2),.42,1.76)

    # Dry pressure at the entrance of the throat. Couple the expiratory
    # edge to volume change and the inspiratory one to falling sand.
    openness = np.clip(area(sim)/320.,0.,1.)
    da = np.gradient(ndimage.gaussian_filter1d(area(sim[::100]),.043*RATE),1/RATE)
    velocity = np.interp(X,X[::100],np.abs(da))
    movement = np.sqrt(np.clip(velocity/210.,0.,1.5))
    fill = rate['inlet']*.23+rate['gut']*.22
    throat = (.26*openness + .55*movement + fill)*swell(.84,3.21)
    # A pulse is a rolling failure of one soft fold, with no periodic
    # oscillator. The midrange breath fills the gaps between failures.
    pulse = clumps(24,78,41.)
    breath = .43*texture(30,119)+.39*pulse+.276*texture(84,273)
    breath += .149*swell(4.1,12.7)*texture(208,510)
    breath += .089*texture(489,1089)+.026*texture(1176,2290)
    dry = filtered(throat*breath,21.,'highpass',2)
    output,wet,impulses,gain = bore(dry,dive,X,sim)
    air_gate = np.clip(exposed(sim),0.,1.)**.67
    mouth,travel = emit(output*air_gate,origin,image=.184,axis=axis)

    # First pressure front, disturbance at the shoulder, noise from
    # broken chips and finally the lighter curtain falling in its wake.
    first,bank = sites[:2]
    attack = .65*rate['loft']+.34*rate['strike']
    roll = .52*window(-.51,.853,1.24,1.92)+.66*attack
    deep = roll*(.63*texture(22,51)+.376*texture(53,119)) * swell(1.2,4.3)
    breakage = attack*(.23*texture(79,179)+.282*texture(164,397)+.122*clumps(228,709,417.))
    front,shock = emit(deep+breakage,first,height=.37,image=.14)

    coarse,fine=rate['coarse'],rate['fine']
    dust = (.29*attack+.129*rate['skin']+.11*coarse)*texture(271,827)
    dust += (.121*attack+.082*coarse+.061*fine)*swell(3.,10.)*texture(970,2650)
    dust += (.036*rate['skin']+.022*coarse+.013*fine)*texture(2180,5100)
    dust += .153*coarse*clumps(81,377,207.)+.145*rate['skin']*texture(94,301)
    curtain,drop = emit(dust,first,height=6.71,image=.16)

    if dive:
        plunge = .64*rate['second']+.21*rate['dive']
        shock2 = plunge*(.76*texture(22,55)+.41*texture(44,143)+.23*clumps(142,367,198.))
        blow = (rate['rain']*.42+plunge*.47)*(.55*texture(265,912)+.242*texture(843,3011))
        scrape = .04*rate['rain']*texture(2243,4470)
        tremor = .31*window(6.21,7.83,9.88,12.47)*texture(23.,65.)
        event = shock2+blow+scrape+tremor
    else:
        sand = rate['debit']*swell(1.27,5.46)
        # Preserve the data reader for the measured contact tracks below.
        inlet = rate['inlet']
        pulse = rate['gut']
        tumble = .266*texture(27,95)+.19*texture(143,392)+.15*clumps(494,1640,880.)
        scrape = .075*texture(1126,3067)+.021*texture(3052,5184)
        event = sand*(tumble+scrape)+inlet*(.29*texture(65,165)+.149*texture(182,795))
        event += pulse*(.27*texture(28,74)+.184*clumps(98,231,69.))
    sink,hit = emit(event,bank,height=.67,image=.142)

    # Wide, partly correlated wind carries the apparent wind at the sail.
    # A close camera picks up the short, light sound from the rig.
    breeze = .029*texture(90,295)+.017*texture(401,991)+.006*texture(1612,3646)
    wind = np.zeros((len(T),2))
    for channel in range(2):
        tide = (.052*texture(91,438)+.027*texture(413,1319)+.011*texture(1734,3637))*swell(.46,1.63)
        haze = (.095*attack+.057*coarse+.081*rate['rain']+.07*rate['debit'])*texture(161,1214)
        wind[:,channel] = np.interp(T,X,breeze+tide)+np.interp(T-.245,X,haze)
    if len(sites)==3:
        craft = sites[2]
        r = length(craft(sim)[:,[0,2]])
        gust = sim-1.126-r/71.
        trim = ramp(0.,.3384,gust)-ramp(.3384,1.3392,gust)
        flap = (.018+.033*trim)*swell(5.06,12.16)
        canvas = flap*(texture(134,387)+.58*clumps(269,759,135.))+.010*texture(935,2960)
        boat,cloth = emit(canvas,craft,height=2.307,image=.1,close=True)
        wind += boat
    stems = dict(mouth=mouth,front=front,curtain=curtain,bank=sink,wind=wind)
    states = dict(dry=dry,driven=wet,transfer=impulses)
    # Isolated stem measurements also have names such as mouth and
    # bank. Keep the arrival data separate when those files are opened.
    paths = dict(mouth=travel,first=shock,fall=drop,bank=hit)
    if len(sites)==3:
        paths['sail'] = cloth
    if contact:
        data=load(IR/contact/(action+'-contact.json'))
        bank,rake,paths['friction'] = friction(data,X,T,sim,emit)
        stems['pressure'] = bank
        if not dive:
            stems['inlet'] = rake
    if anatomy:
        measurement=load(OUT/'motion'/(anatomy+'.json'))
        assert measurement['action']==action
        stems['folds'],paths['folds'] = folds(measurement['valves'],X,T,sim,emit,width)
    log = dict(action=action,events=profile,paths=paths,acoustic_gain=gain,contact=contact,table=table)
    return stems,states,log


def measure(a):
    finite(a)
    if a.ndim == 1:
        a = a[:,None]
    audio = Audio(FS,a)
    peak = true_peak(audio)
    mono = a.mean(axis=1)
    flat = np.abs(a)>=.975
    runs = flat[2:] & flat[1:-1] & flat[:-2] & ((a[2:]*a[1:-1])>0) & ((a[:-2]*a[1:-1])>0)
    channels = []
    for x in a.T:
        channels.append({'mean':float(np.mean(x)),'rms':rms(x),'peak':float(np.abs(x).max()),
            'step':float(np.abs(np.diff(x)).max())})
    # First half of the crest, opening pressure and contact in the trough.
    active = {}
    for name,t0,t1 in [('vent',1.2,2.86),('hang',3.50,4.62),('bank',7.,10.6)]:
        win = mono[round(t0*FS):round(t1*FS)]
        if len(win)>FS//3 and rms(win)>1.e-7:
            active[name] = {'level_db':db(rms(win)),'crest_db':db(abs(win).max()/rms(win))}
    return dict(samples=len(a),true_peak=peak,channels=channels,flat_top=int(np.count_nonzero(runs)),
        stereo_corr=float(np.corrcoef(a.T)[0,1]) if a.shape[1]==2 else None,
        crest_db=db(abs(a).max()/rms(mono)),bands=band_shares(audio).tolist(),active=active)


def channels(a):
    return a[:,None] if a.ndim==1 else a


def store(track,x):
    finite(x)
    assert true_peak(Audio(FS,channels(x)))<.92
    wavfile.write(track,FS,x.astype(np.float32))
    fs,data = wavfile.read(track)
    assert fs==FS and data.shape==x.shape
    finite(data)
    return data.astype(float)


def combine(stems):
    x = .83*stems['mouth']+stems['front']+.91*stems['curtain']+stems['bank']+stems['wind']
    if 'pressure' in stems:
        x += .861*stems['pressure']
    if 'inlet' in stems:
        x += .76*stems['inlet']
    if 'folds' in stems:
        x += stems['folds']
    return x


def print_mix(signal_):
    # A constant relative gain between the two banks. Low-frequency
    # pressure saturates gradually. No release envelope or noise gate.
    T = np.arange(len(signal_))/FS
    duration = len(signal_)/FS
    fade = ramp(0.,.121,T)*(1.-ramp(duration-.28,duration-.002,T))
    signal_ = filtered(signal_,19.,'highpass',2)
    drive = .225/rms(signal_)
    print_ = np.tanh(signal_*drive)*fade[:,None]
    level = integrated_lufs(Audio(FS,print_))
    gain = min(10**((-19.7-level)/20), .81/true_peak(Audio(FS,print_)))
    return finite(print_*gain),dict(drive=drive,linear_gain=gain)


def audit(folder,name,track,require=True):
    fs,x=wavfile.read(track)
    assert fs==FS
    body=measure(x.astype(float))
    report=evaluate_math_signals(track,'sandworm')
    report['channels_and_windows']=body
    save(folder/(name+'-check.json'), report)
    print(name, report['math_score'], report['loudness'],report['defects'])
    print('stereo',body['stereo_corr'],'peak',body['true_peak'],'step',
        max(v['step'] for v in body['channels']), 'active',body['active'])
    if require:
        assert report['pass'] and body['flat_top']==0 and body['true_peak']<=.92
        assert .2<=body['stereo_corr']<=.992
        assert max(abs(v['mean']) for v in body['channels'])<.002
        assert 7<=report['loudness']['active_crest_db']<=16
        assert max(v['step'] for v in body['channels'])<=.24
    return report


def audition(folder,name,x,log):
    # Isolated states at a conservative level to allow direct comparison.
    finite(x)
    g=min(.064/rms(x),.48/true_peak(Audio(FS,channels(x))))
    sample=store(folder/(name+'.wav'),x*g)
    log[name]={**measure(sample),'gain':g}


def record(name,folder,signal_,log):
    mix,params=print_mix(signal_)
    mix=store(folder/'master_3d.wav',mix)
    log['mono']=measure(store(folder/'mono.wav',mix.mean(axis=1)))
    log['master']=params
    save(folder/'breakdown.json', log)
    audit(folder,name,folder/'master_3d.wav',False)


def score(name,folder,action,contact=None,anatomy=None,width=0.):
    folder.mkdir(exist_ok=True,parents=True)
    data=load(OUT/name/'bounds.json')
    stems,fields,log = compose(data,action,contact=contact,anatomy=anatomy,width=width)
    for key,x in {**stems,**fields}.items():
        audition(folder,key,x,log)
    record(name,folder,combine(stems),log)


def compare_creases(name,folder):
    folder.mkdir(exist_ok=True,parents=True)
    motion = load(OUT/'motion'/(name+'.json'))
    frames = load(OUT/name/'bounds.json')
    X,T,advance,listeners = playback(frames,())
    sim = advance(X)
    def emit(wave,source,**kwargs):
        return radiate(wave,source,X,T,advance,listeners,**kwargs)
    stems = folder.with_name(name+'-folds')
    data = load(stems/'breakdown.json')
    def read(key):
        fs,x = wavfile.read(stems/(key+'.wav'))
        assert fs==FS and x.shape==(len(T),2)
        return x.astype(float)/data[key]['gain']
    without = combine({k:read(k) for k in ('mouth','front','curtain','bank','wind','pressure','inlet') if k in data})
    body = {}
    for key,width in [('point',0.),('short',.203),('wide',.61)]:
        signal_,paths = folds(motion['valves'],X,T,sim,emit,width)
        if width==0:
            assert np.max(abs(signal_-read('folds')))<1.e-6
        # Keep all audition gains identical so the quietest release
        # cannot win by an increase of gain in the master.
        level = data['folds']['gain']
        solo = store(folder/(key+'.wav'),signal_*level)
        blend = store(folder/(key+'-mix.wav'),.233*(without+signal_))
        centre = signal_.mean(axis=1)
        envelope = np.sqrt(np.mean(np.square(centre.reshape(-1,480)),axis=1))
        rough = rms(np.diff(envelope))/rms(envelope)
        print(key,tuple(rms(a) for a in signal_.T),rough)
        body[key] = dict(paths=paths,roughness=rough,rms=rms(signal_),solo=measure(solo),mix=measure(blend))
    save(folder/'comparison.json',body)


def edit(name,folder):
    folder.mkdir(exist_ok=True,parents=True)
    edit = load(OUT/(name+'-cuts.json'))
    clock = edit['clock']
    data = load(OUT/name/'bounds.json')
    previous = []
    log = {'clock':clock}
    parts = []
    start = 0
    for action in ('Draw','Spring'):
        cuts = [c for c in edit['cuts'] if c['action']==action]
        end = start + sum(c['n'] for c in cuts)
        frames = data[start:end]
        # The two actions have identical poses until 4.56 s. Borrow
        # this measured lead-in for the direct path into the second one.
        lead = [p for p in previous if frames[0]['t']-1.2<p['t']<frames[0]['t']-1.e-5]
        if lead:
            assert frames[0]['t']<4.56
        anatomy = edit.get('anatomy',{}).get(action)
        stems,fields,body = compose(frames,action,clock,clock,cuts,lead,anatomy,edit.get('width',0.))
        for key,x in stems.items():
            body[key] = {'rms':rms(x),'peak':float(abs(x).max())}
        parts.append(combine(stems))
        log[action] = body
        del fields,stems
        previous = frames
        start = end
    assert start==len(data)
    first,second = parts
    n = FS//8
    assert len(first)+len(second)-n==len(data)*2000
    u = np.linspace(0,np.pi/2,n)[:,None]
    bridge = np.cos(u)*first[-n:] + np.sin(u)*second[:n]
    joined = np.concatenate([first[:-n],bridge,second[n:]])
    record(name,folder,joined,log)


def mux(name,folder,out=None):
    path=OUT/(out or (name+'-mix.mp4'))
    source=OUT/(name+'.mp4')
    track=folder/'master_3d.wav'
    expected=load(OUT/name/'manifest.json')
    n=len(expected)*2000
    audio=wavfile.read(track,mmap=True)[1]
    assert audio.shape==(n,2)
    audit(folder,name,track)
    options=['ffmpeg','-nostdin','-y','-v','error','-threads','2']
    subprocess.run(options+['-i',str(source),'-i',str(track),'-map','0:v:0','-map','1:a:0',
        '-c:v','copy','-c:a','aac','-ar','48000','-ac','2','-b:a','256k','-movflags','+faststart',str(path)],check=True)
    probe=json.loads(subprocess.check_output(['ffprobe','-v','error','-threads','2',
        '-count_frames','-show_entries','stream=codec_name,codec_type,pix_fmt,width,height,duration,nb_read_frames,start_time,sample_rate,channels,avg_frame_rate',
        '-of','json',str(path)]))
    video,sound=probe['streams']
    assert video['codec_name']=='av1' and video['pix_fmt']=='yuv420p'
    assert int(video['nb_read_frames'])==len(expected)
    assert video['avg_frame_rate']=='24/1' and int(video['width'])==1920 and int(video['height'])==1080
    assert sound['codec_name']=='aac' and sound['channels']==2 and sound['sample_rate']=='48000'
    for stream in (video,sound):
        assert float(stream['start_time'])==0. and abs(float(stream['duration'])-n/FS)<.0001
    decoded=subprocess.check_output(options+['-i',str(path),'-vn','-c:a','pcm_f32le','-f','f32le','-'])
    raw=np.frombuffer(decoded,dtype='<f4').reshape(-1,2).astype(float)
    assert n<=len(raw)<n+1024
    probe['discarded_encoder_padding']=len(raw)-n
    raw=raw[:n]
    finite(raw)
    wavfile.write(folder/'decoded_3d.wav',FS,raw.astype(np.float32))
    audit(folder,name+'-mux',folder/'decoded_3d.wav')
    # Every packet must preserve the start transient. Measure lag on
    # the active attack rather than on the near-silent fade.
    timing=[]
    times=[1.46,3.92,7.18,9.18,11.28]
    itinerary=OUT/(name+'-cuts.json')
    if itinerary.exists():
        a=0
        for row in load(itinerary)['cuts']:
            if row['action']=='Spring' and a==572:
                times.append(a/24-.25)
            times.append((a+.5*row['n'])/24-.25)
            a+=row['n']
        assert a*2000==n
        times.append(a/24-.61)
    for s in sorted(times):
        a=round(s*FS)
        ref=audio[a:a+FS//2].mean(axis=1)
        same=raw[a-96:a+FS//2+96].mean(axis=1)
        lag=int(np.argmax(signal.correlate(same,ref,mode='valid'))-96)
        timing.append([s,lag])
        assert abs(lag)<=1
    probe['lags']=timing
    save(folder/'mux.json',probe)


def main():
    options={'longbreath':'Draw','farspring':'Spring','draught':'Draw','descent':'Spring'}
    mode,*names=sys.argv[1:]
    for name in names:
        folder=OUT/'sound'/name
        match mode:
            case 'render' if name in ('draught','descent'): score(name,folder,options[name],'toneproof',name,.61)
            case 'render': score(name,folder,options[name])
            case 'contact': score(name,folder.with_name(name+'-rough'),options[name],'toneproof')
            case 'folds': score(name,folder.with_name(name+'-folds'),options[name],'toneproof',name)
            case 'compare': compare_creases(name,folder.with_name(name+'-creases'))
            case 'edit': edit(name,folder)
            case 'mux': mux(name,folder)
            case 'check': audit(folder,name,folder/'master_3d.wav')
            case _: raise ValueError(f'Unknown action {mode}')


if __name__=='__main__':
    main()
