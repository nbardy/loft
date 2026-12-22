# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy"]
# ///
"""Read back the working film graph, including signed GPU deposits and visible geometry."""
import argparse
from contextlib import closing
import csv
import http.client
import json
from pathlib import Path

import numpy as np

from sweep import SCENE, warm


def read(port, table, dtype="<f4", **push):
    # Integer atomics can be NaN if read as floats. Keep the original words.
    args = dict(table=table, format="raw", skip_render=True, **push)
    with closing(http.client.HTTPConnection("127.0.0.1", port, timeout=280)) as c:
        c.request("POST", "/dump", body=json.dumps(args), headers={"Content-Type":"application/json"})
        r = c.getresponse()
        data = r.read()
        if r.status != 200 or data.startswith(b'{"error"'):
            raise RuntimeError((table, data[:500]))
    a = np.frombuffer(data, dtype=dtype)
    if not np.isfinite(a).all():
        raise ValueError(f"nonfinite {table}")
    return a


def bed_at(xyz, bed):
    xx, zz = bed[0, :, 0], bed[:, 0, 2]
    x, z = xyz[..., 0], xyz[..., 2]
    i = np.clip(np.searchsorted(xx, x)-1, 0, len(xx)-2)
    j = np.clip(np.searchsorted(zz, z)-1, 0, len(zz)-2)
    u = (x-xx[i])/(xx[i+1]-xx[i])
    v = (z-zz[j])/(zz[j+1]-zz[j])
    y = bed[:, :, 1]
    return ((1-u)*y[j, i]+u*y[j, i+1])*(1-v)+((1-u)*y[j+1, i]+u*y[j+1, i+1])*v


def contact(port, times):
    rows = []
    for t in times:
        nodes = read(port, "Shell", t=float(t)).reshape(-1, 8)
        bed = nodes[150721:200322].reshape(193, 257, 8)
        outside = nodes[:417*241].reshape(417,241,8)
        skin = outside[::2,::2,:3]
        gap = skin[...,1]-bed_at(skin, bed)
        # Only the second bank matters for first contact. Some rear
        # rings are deliberately inside the launch tunnel at this point.
        near = np.where(skin[...,0]>-2, gap, np.inf)
        j, k = np.unravel_index(near.argmin(), near.shape)
        x, y, z = skin[j,k]
        rows.append([t, near[j,k], x,y,z, 2*j, 2*k, gap.min(), gap.max(),
                     gap[0].mean(), np.max(bed[...,6]), np.min(bed[...,6])])
    return rows


def stats(port, p):
    x = read(port, "Crossing", live=p, t=7.4).reshape(313,32).astype('d')
    key = read(port, "FlightStamp").reshape(-1,4)
    issue = read(port, "Issued", "<u4").astype("i8")
    landed = read(port, "Landed", "<u4").astype("i8")
    slide = read(port, "Slide", "<i4").reshape(313,48,64)
    flux = read(port, "Shove", "<i4").reshape(313,48,64,4)
    sand = read(port, "SandPatch").reshape(313,48,64,2)[...,0]
    flights = read(port, "Flights").reshape(-1,12)
    spine = read(port, "BurrowSpine").reshape(-1,12)[:100794].reshape(314,321,12)
    locked=p["action"]>=6
    spacing=.65 if locked else .25
    dl = np.linalg.norm(np.diff(spine[:, :, :3], axis=1), axis=2)
    hit = x[-1,16]
    # Count bank losses in the very same integer units that are
    # consumed by both airborne material and short-range bank creep.
    inventory = slide.sum(axis=(1,2),dtype='i8').cumsum()
    exact = inventory + issue - landed[:313].cumsum()
    volume = sand.sum(axis=(1,2), dtype='d')*float(key[0,2])**2
    deposit_error = np.max(abs(volume-inventory/4096))
    throw = flux.sum(axis=(1,2), dtype="i8")/4096
    feed = x[:,8]
    paid = x[:,14]
    cut = x[:,15]
    lead = x[0,31]
    q = np.arange(313)/12
    second = q > hit+2
    front = flights[:,0] > -2
    grains = flights[:,9] > 0
    landing = (flights[:,3]+flights[:,7])[grains]
    carried = read(port,"Sling").reshape(-1,4)[:,3]
    pulse = (flights[:,0]>-2) & (flights[:,3]>=hit) & (flights[:,3]<hit+.45)
    after = (flights[:,3] > hit+2) & grains
    mass = flights[:,9].astype('d')*1360/393216
    summary = dict(hit_s=hit, lead=lead, A=x[0,28], B=x[0,29], C=x[0,30],
        supported_m=x[120,20], engaged_m=x[120,21], first_feed_s=q[feed>0].min(initial=26.),
        cut_10m=feed[120], cut_15m=feed[180], cut_26m=feed[-1], turns_10=x[120,9]/np.pi/2,
        rpm_peak=np.max(abs(x[:,11]))*30/np.pi,
        peak_mw=x[:,23].max(), ledger_mw=12*np.max(np.diff(paid)),
        hit_x=x[0,24], hit_z=x[0,25], hit_mps=x[0,26], incident_t=x[0,27]/1000,
        pulse_m3=mass[pulse].sum(), latched_m3=mass[carried>0].sum(),
        rides_s=(flights[carried>0,3]-carried[carried>0]).max(initial=0.), input_mj=paid[-1], useful_mj=cut[-1],
        seat_m=x[120,7], feed_mps=x[120,10], stall_mps=x[120,11]*lead-x[120,10],
        swept_m3=throw[:,0].sum(), drill_m3=throw[second,0].sum(),
        front_m3=mass[front].sum(), lift_m3=issue[-1]/4096,
        back_m3=mass[~front].sum(), drill_air_m3=mass[after].sum(),
        return_m3=landed[:313].sum()/4096, out_m3=landed[313]/4096, late_m3=landed[314]/4096,
        max_rise_m=np.max(flights[:,5].astype('d')**2/19.62),
        end_s=landing.max(initial=0.), peak_up_m3=np.max(-inventory)/4096,
        min_bed_m=sand.min(),max_bed_m=sand.max(), lost_units=np.abs(exact).max(),
        packet_error_m3=abs(mass.sum()-issue[-1]/4096), grid_error_m3=deposit_error,
        chord_mm=1000*np.max(abs(dl-spacing)),
        z_push_m4s=throw[second,2].sum()/16)
    summary = {k:float(v) for k,v in summary.items()}
    # Test all samples, including the first partial substep. Negative
    # rotation is legal for the selected left-handed thread.
    checks = {
        "mass at every tick": (exact == 0).all() and landed.sum()==issue[-1],
        "mass represented by packets": summary["packet_error_m3"]<.001,
        "mass retained through repose": deposit_error < .1,
        "curve sampling": summary["chord_mm"]<.5,
        "no unloaded thrust": np.all(np.diff(feed)[x[1:,21]==0]==0),
        "monotone distance": (np.diff(feed)>=0).all(),
        "motor power": summary["peak_mw"]<=p["drive.power_mw"]+.003,
        "frame ledger": summary["ledger_mw"]<=p["drive.power_mw"]+.12,
        "capture before release": np.all(carried<=flights[:,3]),
        "screw speed": summary["rpm_peak"]<=p["screw.rpm"]+.001,
        "no unpaid entry": np.all(feed[q<=hit]==0) and np.all((cut>=0)&(cut<=paid+.01)),
        "no super-feed": np.all(feed<=np.maximum(0.,lead*x[:,9])+.002),
    }
    if locked:
        # These are measured poses, including both buried ends. A
        # monotone motor ledger alone cannot detect a stalled head.
        step=x[1:,4]-x[:-1,4]
        rpm=np.diff(x[:,5])*360/np.pi
        lead_m=round(p["screw.starts"])*p["screw.pitch_m"]
        expected=60*p["jump.mps"]/lead_m if lead_m and p["screw.height_m"] else 0.
        links=spine[1:].astype("d")
        sample_speed=12*np.linalg.norm(np.diff(links[:,:,:3],axis=0),axis=2)
        turn=links[:,:,11]
        summary.update(min_mps=float(12*min(step)),max_mps=float(12*max(step)),
                       min_chord_mps=float(sample_speed.min()),max_chord_mps=float(sample_speed.max()),
                       rpm=float(rpm.mean()),max_error_rpm=float(abs(rpm-expected).max()),
                       body_m=float(links[0,-1,3]-16))
        checks["fixed speed"]=max(abs(step*12-p["jump.mps"]))<.002
        checks["all sections moving"]=np.max(abs(sample_speed-p["jump.mps"]))<.025
        if p["action"]==7:
            # Check actual local rates, including peak traction and the held neck.
            rates=np.diff(turn,axis=0)*360/np.pi
            peak=float(rates.flat[np.argmax(abs(rates))])
            neck=float(abs(rates[:,links[0,:,3]>=176]).max())
            station=x[:,4,None]+links[:,:,3]-192
            air=(station>6)&(station<x[:,3,None]-6)
            free=float(abs(turn[air]-p["jump.roll"]).max())
            summary.update(rpm=peak,max_error_rpm=abs(peak-expected),neck_rpm=neck,free_roll_rad=free)
            checks["traction peak"]=abs(peak-expected)<.002*abs(expected)+.001
            checks["held head"]=neck<.001 and abs(rpm).max()<.001
            checks["unloaded span"]=free<.0001
        else:
            checks["pitch lock"]=summary["max_error_rpm"]<.01 and np.max(abs(turn-x[:,5,None]))<.0001
        checks["length"]=abs(summary["body_m"]-192)<.001
        checks["receiver reached"]=3.25<hit<8.55
        checks["aperture"]=np.all((x[:,6]>=0)&(x[:,6]<=1))
        if np.max(np.abs(read(port,"Shell",t=5.).reshape(-1,8)[:150721,:3]))>280:
            raise ValueError("unbounded jaw deformation")
    if p.get("jump.drag_s",0)>0:
        # A spring can retreat even if the powered ledger is monotone.
        # Measure the actual leading station across the first two seconds.
        window=(q[1:]>hit)&(q[1:]<=hit+2)
        speed=12*np.diff(x[:,4])[window]
        summary["min_entry_mps"]=float(speed.min())
        summary["carry_1s_m"]=float(np.interp(hit+1,q,x[:,7]))
        checks["no recoil at entry"]=np.all(speed>0)
        checks["passive carry retained"]=np.all(np.diff(x[:,7])>=0)
    track = np.column_stack([q, x[:,4:16], x[:,17], throw[:,0], throw[:,1:]/16,
        issue/4096, landed[:313].cumsum()/4096, inventory/4096, volume, sand.min((1,2)),sand.max((1,2)),x[:,20:24]])
    return summary, checks, track, (x, issue, slide, sand, flights, flux, carried)


def run(folder, p, quick):
    folder.mkdir(parents=True, exist_ok=True)
    # The warm runner retains overrides. Restore omitted controls on
    # every case, especially on the replay following "no pulse".
    p = {"jump.retain":.71,"jump.percussion":.042,"swirl":0.,"dust_coat":0.} | p
    variants = {"Fossil":{}, "brake":{"drive.power_mw":0}, "reverse":{"jump.reverse":1},
                "smooth":{"screw.height_m":0}, "rings":{"screw.starts":0},
                "no grip":{"screw.grip":0}, "stopped":{"screw.rpm":0},
                "intact":{"screw.cuts":0, "screw.twin":0}, "right":{"screw.starts":-p["screw.starts"]},
                "no transfer":{"jump.transfer":0}, "no pockets":{"jump.retain":0},
                "no pulse":{"jump.percussion":0},
                "optics":{"swirl":1-p["swirl"],"dust_coat":2.8-p["dust_coat"]}, "replay":{}}
    if p["action"]>=6:
        variants={"Fossil":{}, "right":variants["right"], "rings":variants["rings"],
                  ("alternate lead" if p["action"]==7 else "long lead"):{"screw.pitch_m":42 if p["action"]==7 else 10.5},"replay":{}}
        if p.get("roof_depth_m",0)>0:
            variants={"Fossil":{}, "no roof":{"roof_depth_m":0}, **variants}
    elif quick:
        variants = {k:variants[k] for k in ["Fossil","brake","reverse","replay"]}
    rows, failures = [], []
    with warm(folder, SCENE, "256x144") as port:
        for label, overrides in variants.items():
            m, checks, track, state = stats(port,p|overrides)
            if label=="Fossil":
                ref = state
                if p["action"]<6: checks["nominal stroke"] = m["cut_10m"] > 0
                checks["nonzero spray on both banks"] = min(m["front_m3"],m["back_m3"])>0
            elif label=="no roof":
                # Isolate extra launch pressure with the very same speed,
                # trajectory, packet settings and camera. Compare before
                # either take could possibly touch the receiving bank.
                checks["same spine drive"]=np.array_equal(state[0],ref[0])
                checks["early pressure transfer"]=state[1][36]<ref[1][36]
            elif label in ("optics","replay"):
                for a, b, name in zip(ref, state, ["Crossing","Issued","Slide","SandPatch","Flights","Shove","Sling"]):
                    checks[label+" "+name] = np.array_equal(a,b)
            elif label in ("brake","reverse","smooth","rings","no grip","stopped"):
                checks["only a working thread can advance"] = m["cut_26m"]==0
            elif label=="no transfer":
                checks["no transfer control"] = m["lift_m3"]==m["swept_m3"]==0
            elif label=="no pockets":
                checks["no carry with pockets off"] = m["latched_m3"]==0
            elif label=="no pulse":
                checks["suppress pressure only"] = (p["jump.percussion"]==0 or m["pulse_m3"] < rows[0]["pulse_m3"])
            elif label=="right":
                if p["action"]>=6: checks["opposite hand"]=m["rpm"]*rows[0]["rpm"]<0
                else: checks["opposite hand"] = m["turns_10"]*rows[0]["turns_10"]<0 and m["cut_10m"]>0
            name = label.lower().replace(" ","_")
            np.savetxt(folder/(name+".csv"), track, delimiter=",",fmt="%.7f",comments="",
                header="t,station,roll,aperture,seat,cut,angle,mps,omega,thrust_MN,torque_MNm,motor_MJ,work_MJ,fall_fraction,swept_m3,east,lateral,lift,issued_m3,landed_m3,inventory_m3,bed_m3,min_m,max_m,normal_m,load_m,profile_m,max_MW")
            if label in ("Fossil","brake"):
                times = np.r_[np.arange(-5,12)/24 + m["hit_s"], 7.55,8.5,9.,10.,11.,12.,13.,14.,15.,16.,17.,18.,19.,21.]
                np.savetxt(folder/(name+"_contact.csv"), contact(port,times), delimiter=",",
                    header="t,front_gap,x,y,z,row,ring,min_gap,max_gap,tail_gap,rise,dip",comments="",fmt="%.6f")
            rows.append({"name":label, **m})
            failures += [(label,k) for k,ok in checks.items() if not ok]
            print(label,*(f"{k}={m[k]:.4f}" for k in ("cut_10m","swept_m3","lift_m3","grid_error_m3","chord_mm")),flush=True)
    with (folder/"matrix.csv").open("w") as f:
        output = csv.DictWriter(f, fieldnames=list(rows[0]))
        output.writeheader()
        output.writerows(rows)
    (folder/"checks.json").write_text(json.dumps(dict(rows=rows,failures=failures),indent=2)+"\n")
    if failures:
        raise SystemExit(str(failures))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("plan", type=Path)
    parser.add_argument("folder",type=Path)
    parser.add_argument("--quick", action="store_true")
    args = parser.parse_args()
    obj = json.loads(args.plan.read_text())
    run(args.folder, obj["live"] if "shots" in obj else obj["steps"][0]["args"]["live"], args.quick)
