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

sys.path.insert(0, str(Path(__file__).resolve().parents[2] / 'tools/audio_qa'))
from spectral_metrics import Audio, band_shares, true_peak, integrated_lufs
from math_critic import evaluate_math_signals

OUT = Path(os.environ.get('OUT', 'out/sandworm_atlas')).resolve()
IR = OUT / 'acoustics'
FS = 48_000
C = 343.
RATE = 480
LEAD = .94
DURATION = 13
# Include the air and mechanical state that precedes the cut.
X = np.arange(-round(FS*LEAD), round(FS*(DURATION+.62))) / FS
T = np.arange(FS*DURATION) / FS
CONTROL = np.arange(RATE*DURATION+1) / RATE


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


def window(a, b, c, d):
    return ramp(a, b, X) * (1-ramp(c, d, X))


def trajectory(t, values):
    f = interpolate.PchipInterpolator(t, np.array(values), axis=0)
    return lambda at: f(np.clip(at, t[0], t[-1]))


def controls(frame):
    t = np.array([v['t'] for v in frame])
    assert np.all(np.diff(t) > 0)
    tube = [v['tube'][0] for v in frame]

    def read(pts):
        return trajectory(t, pts)

    camera = read([v['camera'] for v in frame])
    right = read([v['panAxis'] for v in frame])
    aperture = read([s['area'] for s in tube])
    emerged = read([s['open'] for s in tube])
    origin = read([s['centre'] for s in tube])
    direction = read([s['axis'] for s in tube])
    sites = [read([v['vents'][k] for v in frame]) for k in range(2)]
    if any(v['runners'] for v in frame):
        assert all(len(v['runners']) == 1 for v in frame)
        sites.append(read([v['runners'][0] for v in frame]))
    return camera, right, origin, direction, aperture, emerged, sites


def track_rates(source, action):
    clock = load(IR / source / (action+'.json'))
    rate = clock['rate']
    time = np.arange(len(clock['rows']['loft']))/rate
    out = {}
    for k, raw in clock['rows'].items():
        radius = dict(strike=.018, second=.021, rain=.036, loft=.024, skin=.023).get(k, .056)
        y = ndimage.gaussian_filter1d(np.array(raw, dtype=float), radius*rate)
        if y.max() > 0:
            y = np.sqrt(y / y.max())
        out[k] = np.interp(X, time, y, left=0., right=0.)
    return out, clock['profile']


def bore(dry, diving):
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
            weight *= ramp(mid[i-1],mid[i],X)
        if i+1 < len(keys):
            weight *= 1.-ramp(mid[i],mid[i+1],X)
        # Avoid having two direct peaks as the virtual tract changes
        # length. Shift the drive by the change in acoustic distance.
        dt = np.interp(X,mid,delays)-g['direct']
        input_p = np.interp(X-dt,X,weight*low,left=0.,right=0.)
        voiced += finite(signal.fftconvolve(input_p,ir)[:len(X)])
        direct += np.interp(X-np.interp(X,mid,delays),X,weight*dry,left=0.,right=0.)
    wet = split(voiced, 'lowpass')
    high = split(direct, 'highpass')
    # A single gain for all poses preserves aperture level differences.
    gain = rms(split(direct,'lowpass'))/rms(wet)
    return gain*wet + high, gain*wet, np.concatenate([np.r_[a,np.zeros(FS//5)] for a in ir_data]), gain


def radiate(mono, source, camera, right, *, height=0., image=0., axis=None, close=False):
    """Two ears, a delayed source in motion and a lossy ground image."""
    eye = camera(CONTROL)
    pan = right(CONTROL)
    pan /= length(pan)[:,None]
    assert np.isfinite(eye).all()
    pair = np.zeros((len(T),2))
    logs = []
    soft = filtered(mono, 720., 'lowpass', 2) if image else None
    for ear in range(2):
        p = eye + (-.087 if ear == 0 else .087)*pan
        for bounce in range(2 if image else 1):
            root = CONTROL.copy()
            for _ in range(9):
                pos = source(root)
                pos[:,1] += height
                if bounce:
                    pos[:,1] = -pos[:,1]
                diff = pos-p
                radius = length(diff)
                previous = root
                root = CONTROL-radius/C
            residual = np.max(np.abs(root-previous))*FS
            if residual > .12 or np.any(np.diff(root) <= 0):
                raise ValueError(f'Noncausal motion or unresolved arrival {residual}')
            unit = diff/np.maximum(.02,radius)[:,None]
            az = np.sum(pan*unit,axis=1)
            spread = 1. + (.26 if ear==1 else -.26)*az
            if axis is not None:
                facing = -np.sum(unit*axis(root),axis=1)
                spread *= .83 + .28*np.maximum(-.47, facing)
            # An extended surface source approaches a finite solid angle.
            size = 15. if close else 41.
            att = (np.hypot(90.,size)/np.hypot(radius,size))**.74
            level = spread*att*(image if bounce else 1.)
            grid = np.interp(T, CONTROL, root)
            pair[:,ear] += np.interp(T, CONTROL, level)*np.interp(grid, X, soft if bounce else mono)
            if ear==0 and not bounce:
                logs = {
                    'distance_m':[float(radius.min()),float(radius.max())],
                    'max_residual_samples':float(residual),
                    'at':[[float(t),float(np.interp(t,root,CONTROL))] for t in
                        (1.,1.53,2.28,3.58,6.61,6.982,7.03,8.37,9.92,11.4)]
                }
    return finite(pair),logs


def compose(frames, action, table='portproof'):
    dive = action == 'Spring'
    camera,right,origin,axis,area,exposed,sites = controls(frames)
    rate,profile = track_rates(table,action)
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
    openness = np.clip(area(X)/320.,0.,1.)
    da = np.gradient(ndimage.gaussian_filter1d(area(X[::100]),.043*RATE),1/RATE)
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
    output,wet,impulses,gain = bore(dry,dive)
    air_gate = np.clip(exposed(X),0.,1.)**.67
    mouth,travel = radiate(output*air_gate,origin,camera,right,image=.184,axis=axis)

    # First pressure front, disturbance at the shoulder, noise from
    # broken chips and finally the lighter curtain falling in its wake.
    first,bank = sites[:2]
    attack = .65*rate['loft']+.34*rate['strike']
    roll = .52*window(-.51,.853,1.24,1.92)+.66*attack
    deep = roll*(.63*texture(22,51)+.376*texture(53,119)) * swell(1.2,4.3)
    breakage = attack*(.23*texture(79,179)+.282*texture(164,397)+.122*clumps(228,709,417.))
    front,shock = radiate(deep+breakage,first,camera,right,height=.37,image=.14)

    coarse,fine=rate['coarse'],rate['fine']
    dust = (.29*attack+.129*rate['skin']+.11*coarse)*texture(271,827)
    dust += (.121*attack+.082*coarse+.061*fine)*swell(3.,10.)*texture(970,2650)
    dust += (.036*rate['skin']+.022*coarse+.013*fine)*texture(2180,5100)
    dust += .153*coarse*clumps(81,377,207.)+.145*rate['skin']*texture(94,301)
    curtain,drop = radiate(dust,first,camera,right,height=6.71,image=.16)

    if dive:
        plunge = .64*rate['second']+.21*rate['dive']
        shock2 = plunge*(.76*texture(22,55)+.41*texture(44,143)+.23*clumps(142,367,198.))
        blow = (rate['rain']*.42+plunge*.47)*(.55*texture(265,912)+.242*texture(843,3011))
        scrape = .04*rate['rain']*texture(2243,4470)
        tremor = .31*window(6.21,7.83,9.88,12.47)*texture(23.,65.)
        event = shock2+blow+scrape+tremor
    else:
        sand = rate['debit']*swell(1.27,5.46)
        load = rate['inlet']
        pulse = rate['gut']
        tumble = .266*texture(27,95)+.19*texture(143,392)+.15*clumps(494,1640,880.)
        scrape = .075*texture(1126,3067)+.021*texture(3052,5184)
        event = sand*(tumble+scrape)+load*(.29*texture(65,165)+.149*texture(182,795))
        event += pulse*(.27*texture(28,74)+.184*clumps(98,231,69.))
    sink,hit = radiate(event,bank,camera,right,height=.67,image=.142)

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
        r = length(craft(X)[:,[0,2]])
        gust = X-1.126-r/71.
        trim = ramp(0.,.3384,gust)-ramp(.3384,1.3392,gust)
        flap = (.018+.033*trim)*swell(5.06,12.16)
        canvas = flap*(texture(134,387)+.58*clumps(269,759,135.))+.010*texture(935,2960)
        boat,cloth = radiate(canvas,craft,camera,right,height=2.307,image=.1,close=True)
        wind += boat
    stems = dict(mouth=mouth,front=front,curtain=curtain,bank=sink,wind=wind)
    states = dict(dry=dry,driven=wet,transfer=impulses)
    # Isolated stem measurements also have names such as mouth and
    # bank. Keep the arrival data separate when those files are opened.
    paths = dict(mouth=travel,first=shock,fall=drop,bank=hit)
    if len(sites)==3:
        paths['sail'] = cloth
    log = dict(action=action,events=profile,paths=paths,acoustic_gain=gain)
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


def print_mix(stems):
    # A constant relative gain between the two banks. Low-frequency
    # pressure saturates gradually. No release envelope or noise gate.
    signal_ = .83*stems['mouth']+stems['front']+.91*stems['curtain']+stems['bank']+stems['wind']
    fade = ramp(0.,.121,T)*(1.-ramp(12.72,12.998,T))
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


def score(name,folder,action):
    folder.mkdir(exist_ok=True,parents=True)
    data=load(OUT/name/'bounds.json')
    stems,fields,log = compose(data,action)
    for key,x in {**stems,**fields}.items():
        audition(folder,key,x,log)
    mix,params=print_mix(stems)
    mix=store(folder/'master_3d.wav',mix)
    log['mono']=measure(store(folder/'mono.wav',mix.mean(axis=1)))
    log['master']=params
    save(folder/'breakdown.json', log)
    audit(folder,name,folder/'master_3d.wav',False)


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
    for s in (1.46,3.92,7.18,9.18,11.28):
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
            case 'render': score(name,folder,options[name])
            case 'mux': mux(name,folder)
            case 'check': audit(folder,name,folder/'master_3d.wav')
            case _: raise ValueError(f'Unknown action {mode}')


if __name__=='__main__':
    main()
