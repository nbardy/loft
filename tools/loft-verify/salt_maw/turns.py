"""Measure the exact 12 × 8 dive settings in the small Loft contact scene."""
import csv
import json
import math
from pathlib import Path
import sys

from sweep import plates, post, warm


def measure(port, p):
    rig = [
        [p["drive.power_mw"], p["drive.packing"], p["drive.pull"], 0],
        [p["action"], p["reach"], p["bias"], p["arch_roll"]],
        [p["arch"], 57.758126106093016, 19.615325311917427, p["kick"]],
        [.85, 0, 0, 0],
        [p["screw."+k] for k in ["height_m","pitch_m","starts","width"]],
        [p["screw."+k] for k in ["rake","cuts","twin","phase"]],
        [p["screw.engage"],p["screw.rpm"],p["screw.grip"],0],
    ]
    post(port, "/table", {"table":"Rigging", "rows":rig})
    bed = post(port, "/dump", {"table":"BoreLog", "t":10, "skip_render":True})["values"]
    gear = post(port, "/dump", {"table":"Shaft"})["values"]
    assert len(gear) == 313*4 and len(bed) == 313*16
    assert all(math.isfinite(x) for x in bed+gear)
    lead = p["screw.pitch_m"] * p["screw.starts"]
    coupled = p["screw.engage"] > .5
    for i in range(1,313):
        prev, now = 16*i-16, 16*i
        travel, volume, spoil, cut = bed[now+8:now+12]
        angle, ideal, energy, grip = gear[i*4:i*4+4]
        assert 0 <= spoil <= volume+.0001 and travel >= bed[prev+8] and cut >= bed[prev+11]
        if not coupled:
            assert angle == energy == ideal == 0
            continue
        if p["drive.power_mw"] == 0 or i <= 157:
            assert travel == angle == cut == energy == 0
        if p["screw.height_m"] == 0 or lead == 0 or p["screw.grip"] == 0 or p["screw.rpm"] == 0:
            assert travel == 0
        assert abs(travel-ideal*grip)<.001, (i, travel, ideal, grip)
        assert abs(angle*lead/math.tau-ideal)<.001
        assert 0 <= cut <= energy+.005
        assert energy-gear[i*4-2] <= p["drive.power_mw"]/24+.01
        assert abs(angle-gear[i*4-4]) <= math.tau*p["screw.rpm"]/1440+1.e-5
        assert (travel-bed[prev+8])*24 <= abs(lead)*p["screw.rpm"]/60+.001
    return bed, gear


def main(folder):
    plan = json.loads(Path("scenes/salt_maw/screwwide.json").read_text())
    _, args = next(plates(plan, ["bite"]))
    folder.mkdir(parents=True,exist_ok=True)
    with warm(folder,"scenes/salt_maw/contact.loft","64x36") as port, (folder/"turns.csv").open("w") as csv_file:
        out = csv.writer(csv_file)
        out.writerow(["view","t_s","starts","pitch_m","lead_m","rpm","grip","turns","advance_m","swept_m3","spoil_m3","cut_MJ","input_MJ"])
        trials = 0
        for view in args["sheet"]:
            p = args["live"] | view["live"]
            bed, gear = measure(port, p)
            trials += 1
            code = view["label"].split()[0]
            if code.endswith("4"):
                rev, other = measure(port, p | {"screw.starts":-p["screw.starts"]})
                assert max(abs(x-y) for x,y in zip(bed[8::16],rev[8::16]))<.001
                assert max(abs(x+y) for x,y in zip(gear[::4],other[::4]))<.0001
                assert bed[16*240+8] > 0
                trials += 1
            if code=="A4":
                for k in ["height_m","starts","grip","rpm"]:
                    measure(port, p | {"screw."+k:0})
                    trials += 1
                with (folder/"long-lead.csv").open("w") as run:
                    track = csv.writer(run)
                    track.writerow(["t_s","rad","advance_m","volume_m3","spoil_m3","cut_MJ","input_MJ"])
                    for i in range(313):
                        track.writerow([i/24,gear[i*4],*bed[16*i+8:16*i+12],gear[i*4+2]])
            t = view["t"]*24
            i = int(t)
            def at(data, stride, index):
                k = i*stride+index
                return data[k]+(t-i)*(data[k+stride]-data[k])
            starts,pitch = p["screw.starts"],p["screw.pitch_m"]
            out.writerow([code,view["t"],starts,pitch,round(starts*pitch,4),p["screw.rpm"],
                          round(at(gear,4,3),4),round(at(gear,4,0)/math.tau,5),
                          *[round(at(bed,16,j),4) for j in range(8,12)],round(at(gear,4,2),4)])
        print(f"{trials} cases, {trials*313} poses, all feed and work bounds pass")


if __name__ == "__main__":
    main(Path(sys.argv[1]))
