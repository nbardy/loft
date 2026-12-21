# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26", "scipy>=1.13"]
# ///
"""Sound edit for the crossing. Input is the actual Loft bed and drive ledger."""
import argparse
import json
from pathlib import Path

import numpy as np
from scipy import ndimage

import score as mix


def compose(plan, ledger, hit):
    shots=plan["shots"]
    rate=plan["fps"]
    fs=mix.FS
    rng=np.random.default_rng(7019)
    t=np.arange(sum(q["frames"] for q in shots)*fs//rate)/fs
    position=0.
    clock=np.zeros_like(t)
    # Use an auditory bridge over time elisions. Abrupt steps in the
    # unwrapped drive angle would otherwise click on a picture cut.
    for q in shots:
        dt=q["frames"]/rate
        u=np.clip((t-position)/dt,0.,1.)
        m=(t>=position)&(t<position+dt)
        clock[m]=q["start"]+u[m]*(q["end"]-q["start"])
        position+=dt
    def smooth(x,s):
        n=max(1,int(fs*s))
        return ndimage.uniform_filter1d(ndimage.uniform_filter1d(x,n),n)
    def read(x,decay=.036):
        return smooth(np.interp(clock,ledger["t"],x),decay)

    def air(lo,hi,order=3):
        return mix.scale(mix.filtered(rng.normal(size=t.size),[lo,hi],"bandpass",order))
    def gate(a,b,c,d):
        return mix.ramp(a,b,t)*(1-mix.ramp(c,d,t))
    def pulse(at,attack,decay):
        age=np.maximum(0.,t-at)
        return (1-np.exp(-age/attack))*np.exp(-age/decay)
    def pan(x,p):
        return np.column_stack((x*np.sqrt(1-p),x*np.sqrt(1+p)))
    def broad(x,scatter,lo,hi):
        return np.column_stack([x*(air(lo,hi)+np.roll(scatter,lag)) for lag in (0,19)])
    def beat(a):
        return np.interp(a,clock,t)

    grain=read(np.maximum(0,np.gradient(ledger["issued_m3"],ledger["t"])),.093)
    return_rate=read(np.maximum(0,np.gradient(ledger["landed_m3"],ledger["t"])),.131)
    cut=read(ledger["cut"])
    angle=read(ledger["angle"])
    # The running sum can leave a negative round-off residue when the jaw shuts.
    aperture=np.clip(read(ledger["aperture"]),0.,1.)
    torque=read(ledger["torque_MNm"],.09)
    flow=np.sqrt(np.maximum(0,grain/540.))
    rain=np.sqrt(np.maximum(0,return_rate/540.))
    onset=beat(hit)+.074
    crack=beat(1.96)+.063
    p=-.32+.61*mix.ramp(beat(2.13),beat(6.06),t)
    eddy=.71+.18*air(.22,1.72,2)+.048*air(2.5,5.1,2)
    wind=broad(.048*eddy,air(265,1180),98,440)+broad(.017*eddy,air(1280,4410),1690,6940)
    rumble=(.12+.29*gate(.12,crack,crack+.11,crack+.78))*air(29,71)
    slide=flow*(.22*air(72,240)+.11*air(280,975))
    bank=pan(rumble+slide,p*.67)+broad(.036*flow,air(480,1720),480,3580)
    # Departure and return have different rates. Trigger separate grain
    # strikes so the hiss lingers even when the motor is already buried.
    rain*=1.-.67*mix.ramp(67.,76.,cut)
    bank+=broad(.042*rain,air(373,1430),641,4900)
    for ear in range(2):
        impulses=rng.normal(size=t.size)*(rng.random(size=t.size)<.0035)
        # An isolated sample sounds like a damaged speaker. Give every
        # grain a short packet of moving neighbours and a finite onset.
        envelope=smooth(np.abs(impulses),.0038)
        taps=air(1050,5440)*np.sqrt(np.maximum(0.,envelope))
        bank[:,ear]+=.012*mix.scale(taps)*(.6*rain+flow)

    # Three folds feeding the existing Loft impulse responses. The bank
    # of responses is a timbral reference from the earlier jaw poses.
    fundamental=31.+17.*aperture+1.4*air(.9,5.,2)-7*mix.ramp(3.2,5.,clock)
    phase=np.cumsum(fundamental)*2*np.pi/fs
    voice=np.zeros_like(t)
    for i in range(3):
        angle_i=phase*(1+i*.017)+.45*air(2.,13.)+i*2.09
        breath=air(45,590)
        folds=(np.maximum(0.,np.sin(angle_i))**4-.1875)
        voice+=(.83+.22*air(1.8,7.7))*folds+.118*breath*(.43+folds)
    cavity=mix.bore(voice,True,t,clock)[0]
    jaw=pan((.47*mix.scale(cavity)+.146*air(97,337)+.071*air(280,1140))*aperture**1.46,p)
    loose=(.68*air(51,115)+.22*air(196,722))*pulse(crack,.023,.49)
    body=pan(loose,p)
    impacts=((crack,.64,.51),(onset,1.46,.75),(onset+.39,.53,.38),(beat(7.92),.51,.59))
    if plan["live"]["action"]>=6:
        # The already turning ridge sweeps both banks. Air and grains
        # carry the motion through the entry without a motor start.
        angle=read(ledger["roll"],.008)
        if plan["live"]["action"]==7:
            # Each crest passes the bank once per pitch of forward travel.
            angle=read(ledger["station"])*2*np.pi/(plan["live"]["screw.pitch_m"]*abs(plan["live"]["screw.starts"]))
        impacts=((crack,.46,.42),(onset,.53,.24))
        rush=gate(crack-.39,crack+.15,beat(hit+6.5),beat(hit+8.))
        body+=pan(rush*(.18*air(51,188)+.084*air(260,1180)),p)
    elif plan["live"].get("jump.drag_s",0)>0:
        # Carry the incoming hiss through the cut. No second ignition.
        speed=read(np.gradient(ledger["station"],ledger["t"]),.075)
        rush=np.clip(speed/27.,0.,1.)*gate(onset-.83,onset-.017,onset+.39,onset+2.)
        body+=pan(rush*(.33*air(51,188)+.17*air(260,1180)),p)
        impacts=((crack,.64,.51),(onset,.82,.35))
        cut+=read(ledger["seat"])
        angle=read(ledger["roll"])
    for at,gain,duration in impacts:
        age=np.maximum(0.,t-at)
        bend=2*np.pi*(31.*age+6.3*(1-np.exp(-age/.098)))
        low=(.77*np.sin(bend+.17*air(1,9))+.61*air(32,88))*pulse(at,.014,duration)
        high=(.51*air(75,410)+.19*air(531,2610))*pulse(at+.009,.003,.171)
        body+=gain*pan(low+high,.53*p)
    # The three starts pass the listener at three times shaft frequency.
    # Diffuse friction is broad. Its modulation retains the actual slip.
    th=abs(round(plan["live"]["screw.starts"]))*angle
    rib=(.5+.5*np.cos(th+.24*np.sin(angle)))**3
    weight=np.sqrt(np.maximum(0.,torque)/690.)*(1-mix.ramp(43.,71.,cut))
    if plan["live"]["action"]>=6:
        weight=.52*np.minimum(1.3,flow)
    loaded=weight*(.71+.55*rib+.087*air(2,12))
    grind=(.34*air(26,64)+.192*air(65,176)+.073*air(139,391))*loaded
    shaft=pan(grind,.18*np.sin(angle)+.055)
    shaft+=broad(.048*loaded,air(440,1320),316,1101)
    sound=wind+bank+jaw+body+shaft
    # Discrete, quiet dune returns. A dry, open valley has little tail.
    direct=mix.filtered(sound,650,"lowpass",2)
    for delay,gain in ((.041,.12),(.146,.089),(.293,.054),(.461,.03)):
        offset=round(fs*delay)
        sound[offset:]+=gain*direct[:-offset,::-1]
    result,log=mix.print_mix(sound)
    log.update(landing=onset,rupture=crack,seconds=len(t)/fs)
    return result,log


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("plan",type=Path)
    parser.add_argument("ledger",type=Path)
    parser.add_argument("output",type=Path)
    args=parser.parse_args()
    plan=json.loads(args.plan.read_text())
    data=np.genfromtxt(args.ledger/"fossil.csv",names=True,delimiter=",")
    run=mix.load(args.ledger/"checks.json")
    assert not run["failures"]
    audio,record=compose(plan,data,run["rows"][0]["hit_s"])
    args.output.mkdir(parents=True,exist_ok=True)
    stem=args.output/"crossing.wav"
    mix.store(stem,audio)
    mix.save(args.output/"mix.json",record)
    mix.audit(args.output,"crossing",stem)
