#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow", "numpy"]
# ///
"""Capture the fixed-tick Monolith performance and audit the exact GPU pose words."""
import argparse
from hashlib import sha256
import json
from math import cos, degrees, sin
from pathlib import Path
import subprocess
from time import monotonic

import numpy as np
from PIL import Image

from stone_clearance import floor_audit, rotate, unit
from render_monolith import ROOT, SCENE, image, save_webp, studio

SHOT = SCENE / "fast_motion_preview.loft"
FPS, HZ, COUNT = 24, 96, 192
SIZE = "960x540"
def dump(path, data):
    path.write_text(json.dumps(data, indent=2, allow_nan=False) + "\n")


def peak(values):
    i = int(np.argmax(values))
    return {"max": float(values[i]), "end_tick": i + 1}


def turns(v, stride):
    v = v[::stride].astype(float)
    v /= np.linalg.norm(v, axis=-1, keepdims=True)
    return np.degrees(np.arctan2(np.linalg.norm(np.cross(v[1:], v[:-1]), axis=-1),
                                 (v[1:] * v[:-1]).sum(axis=-1)))


def inspect_keys(path):
    # One image row per tick, one grayscale byte per column, direct f32 little-endian.
    raw = np.asarray(image(path))[:, :, 0].copy()
    keys = raw.view('<f4').reshape(769, 32, 4).astype(float)
    if not (np.isfinite(keys).all() and (keys[:, 28, 3] == 1).all()
            and (keys[:, 3, :] ** 2).sum(axis=1).min() > 0.99):
        raise ValueError(f"Corrupt or incomplete GPU readback: {keys[0, :8].tolist()}")
    answer = {"source": "lossless f32 MotionKeys used by camera and shadow", "ticks": len(keys),
              "tick_hz": HZ, "delivery_fps": FPS, "bone_rate_rad_s": 8,
              "bound_deg_tick": degrees(8/HZ), "bound_deg_frame": degrees(8/FPS), "limbs": {}}
    for limb, label in enumerate(("left_arm", "right_arm", "left_leg", "right_leg")):
        j = 8 + limb*5
        socket, hinge, end, target = [keys[:, j+i, :3] for i in range(4)]
        contact = keys[:, j, 3] > 0.5
        residual = np.linalg.norm(end-target, axis=1)
        runs = np.split(np.flatnonzero(contact), np.flatnonzero(np.diff(np.flatnonzero(contact)) != 1)+1)
        hold = [{"start_tick": int(r[0]), "end_tick": int(r[-1]),
                 "drift_m": float(np.linalg.norm(end[r]-end[r[0]], axis=1).max()),
                 "target_residual_m": float(residual[r].max())} for r in runs if len(r)]
        walk = contact & (np.arange(len(keys)) < 231)
        data = {"plant_runs": hold, "walk_plant_peak_residual_m": float(residual[walk].max()),
                "peak_target_residual_m": float(residual.max()), "links": {}}
        for name, d, length in (("upper", hinge-socket, keys[:, j+1, 3]),
                                ("lower", end-hinge, keys[:, j+2, 3])):
            per_frame = turns(d[:765],4)
            data["links"][name] = {"tick_degrees": peak(turns(d,1)),
                                   "frame_degrees": float(per_frame.max()),
                                   "peak_end_frame": int(np.argmax(per_frame))+1,
                                   "max_length_error_m": float(abs(np.linalg.norm(d, axis=1)-length).max())}
        answer["limbs"][label] = data
    answer["stress"] = {link: peak(turns(keys[:,i,:3],1)) for i,link in ((29,"upper"),(30,"lower"))}
    answer["stress"]["input"] = "equal 0.70 m links, chord through zero and full extension, pole crossing, target jump at 4 s"
    answer["strike_ticks"] = np.flatnonzero(keys[:,28,2]).tolist()
    answer["jaw_peak_m"] = float(keys[:,6,0].max())
    answer["brow_range_m"] = np.ptp(keys[:,6,1]).item()
    answer["walk_com_travel_m"] = float(np.linalg.norm(keys[230,7,:2]-keys[0,7,:2]))
    answer["walk_compression_range_m"] = np.ptp(keys[:231,28,0]).item()
    answer["final_wrist_span_m"] = float(np.linalg.norm(keys[-1,10,:3]-keys[-1,15,:3]))
    largest = max(a["tick_degrees"]["max"] for limb in answer["limbs"].values() for a in limb["links"].values())
    answer["angular_bound_pass"] = max(largest, answer["stress"]["upper"]["max"],
                                      answer["stress"]["lower"]["max"]) <= answer["bound_deg_tick"]+0.001
    answer["ik_snap_count"] = sum(int((turns(keys[:,j+1,:3]-keys[:,j,:3],1) >
        answer["bound_deg_tick"]+0.001).sum()) for root in (8,13,18,23) for j in (root,root+1))
    heading = np.array([sin(-0.92),cos(-0.92)])
    sideways = np.array([heading[1],-heading[0]])
    answer["run_lateral_hip_excursion_m"] = float(np.ptp(keys[:231,0][:,[0,2]] @ sideways))
    # Chord from hind socket midpoint to fore socket midpoint, above the ground plane.
    hip=(keys[:,18,:3]+keys[:,23,:3])*0.5
    shoulder=(keys[:,8,:3]+keys[:,13,:3])*0.5
    spine=(shoulder-hip)[:231]
    pitch=np.degrees(np.arctan2(spine[:,1],spine[:,[0,2]]@heading))
    answer["walk_spine_degrees_above_horizontal"]=[float(pitch.min()),float(pitch.max())]
    progress=hip[:232,[0,2]]@heading
    answer["hip_travel_at_2p4s_m"]=float(np.interp(2.4,np.arange(232)/HZ,progress)-progress[0])
    answer["hip_speed_range_m_s"]=[float(v) for v in (np.diff(progress).min()*HZ,np.diff(progress).max()*HZ)]
    events=[]
    passages=[]
    for j,label in ((23,"RH"),(13,"RF"),(18,"LH"),(8,"LF")):
        holds=keys[:,j,3]>0.5
        catches=np.flatnonzero(holds[1:] & ~holds[:-1])+1
        if label=="RH" and holds[0]:
            catches=np.r_[0,catches]
        for start in catches[catches<=230]:
            events.append((int(start),label))
            if label.endswith("F"):
                span=np.arange(start,np.flatnonzero(~holds[start:])[0]+start)
                if span[-1]>230:
                    continue
                arm=keys[span,j:j+3,:3]
                chord=arm[:,0]-arm[:,2]
                offset=chord[:,[0,2]]@heading
                flex=np.degrees(np.arccos(np.clip((unit(arm[:,1]-arm[:,0])*unit(arm[:,2]-arm[:,1])).sum(axis=1),-1,1)))
                # Front surface of the bridge lies ~0.48 m ahead of the sculpt origin.
                nose=keys[start,4,:3]+rotate(keys[start,5],np.array([0.,0.06,0.29+0.48]))
                digit=keys[start,j+2,:3]+rotate(keys[start,j+4],np.array([0.,-0.32,0.50]))
                passages.append({"hand":label,"ticks":[int(span[0]),int(span[-1])],
                    "shoulder_relative_to_wrist_m":[float(offset[0]),float(offset[-1])],
                    "shoulder_rise_m":float(arm[:,0,1].max()-arm[0,0,1]),
                    "max_column_tilt_deg":float(np.degrees(np.arccos(unit(chord)[:,1])).max()),
                    "elbow_flexion_range_deg":[float(flex.min()),float(flex.max())],
                    "leading_digit_ahead_of_nose_m":float((digit-nose)[[0,2]]@heading)})
    answer["footfalls"]=[{"tick":t,"limb":k} for t,k in sorted(events)]
    answer["forelimb_passages"]=passages
    heat=keys[:,31,2]
    answer["seam_window_s"]=(np.flatnonzero(heat>0)[[0,-1]]/HZ).tolist()
    answer["peak_walk_and_challenge_seam_gate"]=float(max(heat[:231].max(),heat[528:].max()))
    answer["stone_clearance"] = floor_audit(keys, SCENE)
    return answer


def motion_metrics(audit):
    limbs = audit["limbs"].values()
    links = [link for limb in limbs for link in limb["links"].values()]
    contacts = [run for limb in limbs for run in limb["plant_runs"]]
    stone = audit["stone_clearance"]
    return {"max_tick_turn_deg":max(link["tick_degrees"]["max"] for link in links),
            "max_frame_turn_deg":max(link["frame_degrees"] for link in links),
            "max_plant_drift_mm":1000*max(run["drift_m"] for run in contacts),
            "max_knuckle_surface_drift_mm":1000*max(r["max_world_drift_m"] for r in stone["terminal_knuckle_witnesses"]),
            "min_slab_floor_margin_mm":1000*(stone["lower_bound"]["y_m"]+0.002),
            "impact_frames":[tick*FPS//HZ for tick in audit["strike_ticks"]],
            "strike_field_mm":[1000*s["at_impact_field_m"] for s in stone["strike_witnesses"]]}


def cameras():
    # Fixed marks on a one-metre deck register the entire walking distance.
    def at(yaw,x,y,z,r,h):
        return dict(view_yaw=yaw,track_x=x,track_y=y,track_z=z,dolly=r,crane=h)
    return {"side":at(-0.92-np.pi/2,0.57,1.51,-1.26,10.4,2.03),
            "quarter":at(-1.96,0.42,1.48,-1.14,10.6,2.65),
            "turn":at(-0.43,-0.48,1.52,-0.08,7.5,1.58),
            "roar":at(-0.12,-0.05,2.27,0.61,3.80,2.10),
            "beat":at(0.15,-0.04,1.62,0.16,6.95,2.10),
            "challenge":at(-0.15,-0.05,1.53,0.0,8.20,1.66)}


def full_view(n):
    for end,name in ((58,"quarter"),(82,"turn"),(124,"roar"),(158,"beat"),(192,"challenge")):
        if n<end:
            return name


def capture(work, review, gpu_util, signals):
    views=cameras()
    proof=range(59)  # Include the first 24 Hz exposure past the 2.4 s measurement.
    wanted=[(v,n) for v in ("side","quarter") for n in proof]
    wanted.extend((full_view(n),n) for n in range(COUNT))
    if review:
        wanted=[(v,n) for v,n in wanted if n in (0,6,12,18,24,36,48,58,74,82,96,104,119,137,151,185)]
    wanted=list(dict.fromkeys(wanted))
    gpu=("--gpu-burst","--gpu-util",str(gpu_util),"--cpu","10","--max-minutes","5","Grounded gorilla stride")
    pending=[("keys",0)] if not (work/"keys.png").exists() else []
    pending+=[(v,n) for v,n in wanted if not (work/f"{v}{n:03}.png").exists()]
    pending+=[("skull",n) for n in (range(82,124) if not review else (82,96,104,119))
              if not (work/f"skull{n:03}.png").exists()]
    pending+=[("heat",n) for n in (0,24,56,78,85,93,104,117,129,137,185)
              if not (work/f"heat{n:03}.png").exists()]
    if not (work/"muted104.png").exists():
        pending.append(("muted",104))
    while pending:
        with studio(ROOT/"target/lab/loft-tools",work,60,scene=SHOT,gpu=gpu) as post:
            start=monotonic()
            # A motion-only preview uses full drive inside the authored vocal window.
            packet=signals["rates"]["24"] if signals else {
                "table":"AudioSignals","replace":True,"rows":[[1.,1.,0.,0.] for _ in range(COUNT)]}
            post("table",packet)
            while pending and monotonic()-start<200:
                v,n=pending.pop(0)
                key=v=="keys"
                filename="keys.png" if key else f"{v}{n:03}.png"
                selected=full_view(n) if v in ("heat","muted") else "roar" if v=="skull" else v
                view={} if key else views[selected]
                if v=="muted":
                    post("table",{**packet,"rows":[[0.,0.,0.,0.] for _ in range(COUNT)]})
                mode=1 if key else 3 if v=="skull" else 4 if v in ("heat","muted") else 0
                result=post("render",{"size":"512x769" if key else SIZE,"t":n/FPS,
                    "out":"exposure.next.png","set":view,
                    "live":{"joint_readback":mode,"audit_hdr":0}})
                (work/"exposure.next.png").replace(work/filename)
                if key or n%24==0:
                    print(filename,result["metrics"].get("gpu_ms"),flush=True)
                if key:
                    work.joinpath("adapter.json").write_text(json.dumps(post.ready))
    audit=inspect_keys(work/"keys.png")
    measured=motion_metrics(audit)
    masks={}
    for path in sorted(work.glob("skull*.png")):
        y,x=np.nonzero(np.asarray(image(path))[:,:,0]>127)
        masks[path.stem[5:]]=[int(x.min()),int(y.min()),int(x.max()),int(y.max())]
    audit["skull_bounds_inclusive_px"]=masks
    audit["emission_pixels"]={}
    for path in sorted([*work.glob("heat*.png"),work/"muted104.png"]):
        counts=(np.asarray(image(path))>127).sum(axis=(0,1))
        audit["emission_pixels"][path.stem]=dict(zip(("skull","body","eyes"),map(int,counts)))
    audit["camera_overrides"]=views
    audit["source_revision"]=subprocess.check_output(["git","rev-parse","HEAD"],cwd=ROOT,text=True).strip()
    dump(work/"audit.json",audit)
    print(json.dumps({**measured,"pitch":audit["walk_spine_degrees_above_horizontal"],
                      "footfalls":audit["footfalls"],"passages":audit["forelimb_passages"]},indent=1),flush=True)
    return audit


def encode(paths, output, waveform=None):
    cmd=["ffmpeg","-v","error","-y","-f","image2pipe","-framerate",str(FPS),"-i","pipe:0"]
    if waveform:
        cmd+=["-i",str(waveform),"-map","0:v","-map","1:a","-c:a","aac","-ac","2","-ar","48000","-b:a","192k"]
    cmd+=["-t",str(len(paths)/FPS),"-c:v","libx264","-threads","2","-pix_fmt","yuv420p",
          "-crf","18","-movflags","+faststart",str(output)]
    with subprocess.Popen(cmd,stdin=subprocess.PIPE) as proc:
        for p in paths:
            proc.stdin.write(p.read_bytes())
        proc.stdin.close()
        if proc.wait():
            raise RuntimeError("H.264 encode failed")
    probe=json.loads(subprocess.check_output(["ffprobe","-v","error","-count_frames","-show_streams",
                    "-of","json",str(output)]))["streams"][0]
    assert (probe["codec_name"],probe["pix_fmt"],int(probe["nb_read_frames"]))==("h264","yuv420p",len(paths))
    blob=output.read_bytes()
    offset=0
    atoms=[]
    while offset<len(blob):
        size=int.from_bytes(blob[offset:offset+4],"big")
        assert size>=8
        atoms.append(blob[offset+4:offset+8].decode("ascii"))
        offset+=size
    assert atoms.index("moov")<atoms.index("mdat")
    subprocess.run(["ffmpeg","-v","error","-xerror","-threads","2","-i",str(output),"-f","null","-"],check=True)
    return {**{k:probe[k] for k in ("codec_name","pix_fmt","width","height","duration","nb_read_frames")},
            "encoder":"libx264","crf":18,"atoms":atoms,"sha256":sha256(blob).hexdigest()}


def sheet(work,ref,out):
    real=image(ref)
    w,h=real.size
    board=Image.new("RGB",(w,2*h))
    board.paste(real)
    for i,n in enumerate(np.linspace(0,58,12).round().astype(int)):
        box=(i%4*w//4,h+i//4*h//3,(i%4+1)*w//4,h+(i//4+1)*h//3)
        cell=image(work/f"side{n:03}.png").resize((box[2]-box[0],box[3]-box[1]),Image.Resampling.LANCZOS)
        board.paste(cell,box)
    save_webp(board,out)


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive",type=Path)
    parser.add_argument("--ref",type=Path,required=True)
    parser.add_argument("--wav",type=Path)
    parser.add_argument("--signals",type=Path)
    parser.add_argument("--review",action="store_true")
    parser.add_argument("--gpu-util",type=int,default=50)
    args=parser.parse_args()
    digest=sha256()
    for source in sorted([*SCENE.glob("*.wgsl"),*SCENE.glob("*.loft"),Path(__file__),ROOT/"stdlib/motion/solve.loft"]):
        digest.update(source.read_bytes())
    if args.signals:
        digest.update(args.signals.read_bytes())
    work=ROOT/".scratch"/"stride"/digest.hexdigest()[:12]
    work.mkdir(parents=True,exist_ok=True)
    archive=args.archive.resolve()
    out=archive/"renders"
    out.mkdir(parents=True,exist_ok=True)
    signals=json.loads(args.signals.read_text()) if args.signals else None
    if signals and args.wav:
        assert sha256(args.wav.read_bytes()).hexdigest()==signals["source_sha256"]
    print(work,flush=True)
    audit=capture(work,args.review,args.gpu_util,signals)
    if args.review:
        return
    measured=motion_metrics(audit)
    assert max(measured["max_plant_drift_mm"],measured["max_knuckle_surface_drift_mm"])<1
    assert audit["angular_bound_pass"] and audit["ik_snap_count"]==0
    for support in audit["forelimb_passages"]:
        before,after=support["shoulder_relative_to_wrist_m"]
        assert before<0<after and support["leading_digit_ahead_of_nose_m"]>0
        assert support["max_column_tilt_deg"]<22 and max(support["elbow_flexion_range_deg"])<25
    assert measured["min_slab_floor_margin_mm"]>=0 and max(measured["strike_field_mm"])<0
    assert [e["limb"] for e in audit["footfalls"]]==["RH","RF","LH","LF"]*2+["RH","RF"]
    assert 3.5<=audit["hip_travel_at_2p4s_m"]<=4.5
    assert min(audit["walk_spine_degrees_above_horizontal"])>=25 and max(audit["walk_spine_degrees_above_horizontal"])<=35
    assert min(b[1] for b in audit["skull_bounds_inclusive_px"].values())>0
    assert audit["peak_walk_and_challenge_seam_gate"]==0
    sources=audit["emission_pixels"]
    assert all(v["body"]==0 for v in sources.values())
    assert all(sources[v]["skull"]==0 for v in ("heat000","heat024","heat056","heat078","heat129","heat137","heat185","muted104"))
    assert max(sources[v]["skull"] for v in ("heat093","heat104","heat117"))>0
    sheet(work,args.ref,out/"stride_vs_real_ref_sheet.webp")
    clips={"gorilla_real_stride_h264":encode([work/f"{v}{n:03}.png" for v in ("side","quarter") for n in range(59)],out/"gorilla_real_stride_h264.mp4"),
           "gorilla_full_arc_fast_h264":encode([work/f"{full_view(n)}{n:03}.png" for n in range(COUNT)],out/"gorilla_full_arc_fast_h264.mp4",args.wav)}
    dump(out/"ik_stride_audit.json",audit)
    dump(archive/"metrics.json",{"scene":str(SHOT.relative_to(ROOT)),"revision":audit["source_revision"],
         "adapter":json.loads((work/"adapter.json").read_text()),"gpu_share_percent":args.gpu_util,
         "kinematics":measured,"snaps":audit["ik_snap_count"],"travel_m":audit["hip_travel_at_2p4s_m"],
         "clips":clips,"waveform":str(args.wav) if args.wav else None,"signals":str(args.signals) if signals else None})


if __name__=="__main__":
    main()
