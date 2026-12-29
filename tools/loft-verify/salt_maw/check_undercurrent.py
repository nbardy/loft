# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy"]
# ///
"""Audit both banks from the actual Loft graph and write the soundtrack cues."""
import argparse
import json
from pathlib import Path
import numpy as np
from crossing import read, stats
from negative import SCENE, buffer, warm

def audit(folder, plan_file):
    plan=json.loads(plan_file.read_text())
    folder.mkdir(parents=True,exist_ok=True)
    bite=plan["live"].get("bite_response",0)>0
    if bite:
        from check_bite import measure as check_bite, shallow_crossings
        sweeps=shallow_crossings(folder)
    with warm(folder,SCENE,"256x128") as port:
        result,checks,track,raw_tables=stats(port,plan["live"])
        def history():
            return read(port,"GroundFlow",t=3.479).reshape(313,3072,4)
        flow=history()
        # Every slice, not only the last, must reconcile. In particular
        # a missing boundary flux can cancel out after the second bank.
        volume=flow[:,:,0].sum(axis=1,dtype=float)
        settled=flow[:,:,3].sum(axis=1,dtype=float).cumsum()
        issued=track[:,18]
        if plan["live"].get("clod_share",0)>0:
            # A packed piece owns a disjoint range of release units.
            # Compare its source debit per tick against the visible rows,
            # then predict the evolution of only the remaining loose sand.
            flights=raw_tables[4]
            clods=flights[flights[:,10]==9.]
            if not len(clods):
                raise ValueError("No rigid clods reached Flights")
            solid=read(port,"ClodMass","<u4").reshape(313,3072).astype("i8")
            cumulative=read(port,"Chambers","<u4").reshape(313,3072).astype("i8")
            release=np.diff(cumulative,axis=1,prepend=0)
            units=np.rint(clods[:,9].astype(float)*(1360/96))
            births=np.bincount(clods[:,8].astype(int),weights=units,minlength=313)
            debit=solid.sum(axis=1)
            issued=issued-debit.cumsum()/4096
            checks["disjoint cells"]=bool(np.all(solid<=release))
            checks["clod mass by tick"]=np.array_equal(births,debit)
            checks["finite clod flight"]=np.all((clods[:,7]>0)&(clods[:,7]<7.68))
            checks["launch speed cap"]=np.max(np.linalg.norm(clods[:,4:7],axis=1))<=18.38
            checks["both vents throw clods"]=np.any(clods[:,0]<0) and np.any(clods[:,0]>0)
            result.update(clods=len(clods),clod_m3=float(debit.sum()/4096),
                          peak_clod_speed_mps=float(np.max(np.linalg.norm(clods[:,4:7],axis=1))),
                          clod_fraction=float(debit.sum()/4096/track[-1,18]))
            (folder/"solid_release.json").write_text(json.dumps((debit/4096).tolist()))

        # The two dust tracers start when the skin loses the packet.
        # Landing and the bed ledger still start at the original withdrawal.
        from check_drawdown import shed_volume
        stamp=read(port,"FlightStamp").reshape(-1,4)
        lag,_=shed_volume(stamp,raw_tables[4],read(port,"Sling").reshape(-1,4))
        issued=issued+lag.cumsum()/4096
        drift=np.max(np.abs(volume+settled-issued))/max(1.,issued[-1])
        # A balanced but frozen tracer could also pass the budget. For
        # a closed grid with uniform residence time the exact total is
        # independent of slopes, wind, momentum limiting and advection.
        retained=np.exp(-1/(12*1.63))
        predicted=np.zeros_like(issued)
        for tick,released in enumerate(np.diff(issued),1):
            predicted[tick]=retained*(predicted[tick-1]+released)
        residual=np.max(abs(predicted-volume))/max(1.,predicted.max())
        result['decay_relative']=float(residual)
        checks['decay law']=residual<2.e-5
        cells=flow[:,:,0].reshape(313,48,64)
        # x = 18 + (i - 31.5) * 2.4 m. A single vent cannot reach
        # both of these areas over the first seconds of each opening.
        left=cells[24:66,:,:24].sum(axis=(1,2),dtype=float)
        right=cells[84:114,:,36:].sum(axis=(1,2),dtype=float)
        result.update(left_peak_m3=float(left.max()),right_peak_m3=float(right.max()))
        checks['both banks']=min(left.max(),right.max())>0
        positive=flow[:,:,0]>1e-8
        courant=(np.abs(flow[:,:,1])+np.abs(flow[:,:,2]))[positive]/flow[:,:,0][positive]/(12*2.4)
        result.update(drift_relative=float(drift),max_courant=float(courant.max(initial=0)),
                      peak_tracer_m3=float(volume.max()),settled_tracer_m3=float(settled[-1]))
        checks.update(tracer_budget=drift<3e-6,nonnegative=flow[:,:,[0,3]].min()>=0,
                      bounded_outflow=courant.max(initial=0)<.82001,release=volume.max()>0)
        read(port,"AirFrame",t=12.25)
        checks['seek']=np.array_equal(flow,history())
        # One sample in each bank. Check the actual depth-integrated path,
        # including the requirement that the sun cannot brighten with height
        # as it travels from the surface up into the cloud.
        for second in [3.479,7.93]:
            # crossing.read skips raster passes, including the shadow map.
            # Rerun cast before inspecting ground illumination at this time.
            raw=buffer(port,"BedLight",t=second,live=plan["live"])
            light=np.frombuffer(raw,dtype="<f4").reshape(16,25600)
            checks[f'beam_{second}']=light.min()>=0 and light[0].max()>.038 and np.all(np.diff(light,axis=0)<=1.e-6) and (light[0]-light[-1]).max()>.001
        if plan["live"].get("drawdown", 0) > 0:
            from check_drawdown import measure
            draw, verified = measure(port, plan["live"], folder)
            result.update(draw)
            checks.update(verified)
        if bite:
            checks["shallow and expanding contact"]=sweeps
            extra, verified=check_bite(port,plan["live"])
            result.update(extra)
            checks.update(verified)
        if plan["live"].get("parcel_l", 0) > 0 and not plan["live"].get("clod_share", 0):
            from check_tide import measure as verify_tide
            extra, verified = verify_tide(port, plan["live"])
            result.update(extra)
            checks.update(verified)
        checks={k:bool(v) for k,v in checks.items()}
        report=dict(results=result,checks=checks)
        (folder/"verification.json").write_text(json.dumps(report,indent=2,allow_nan=False)+"\n")
        if not all(checks.values()):
            raise ValueError([k for k,v in checks.items() if not v])
        cues={k:track[:,i].tolist() for k,i in dict(t=0,station=1,aperture=3,issued_m3=18,landed_m3=19).items()}
        cues['hit_s']=result['hit_s']
        (folder/"audio").mkdir(exist_ok=True)
        (folder/"audio/ledger.json").write_text(json.dumps(cues,allow_nan=False)+"\n")
        print(len(checks),"checks passed",result["hit_s"],"s first contact",drift,"relative drift")

if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder",type=Path)
    parser.add_argument("--plan",type=Path,default=Path("scenes/salt_maw/undercurrent.json"))
    args=parser.parse_args()
    audit(args.folder.resolve(),args.plan)
