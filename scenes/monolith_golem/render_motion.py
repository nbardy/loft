#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow", "numpy"]
# ///
"""Capture the fixed-tick Monolith performance and audit the exact GPU pose words."""
import argparse
from hashlib import sha256
import json
from math import degrees
from pathlib import Path
import subprocess
from time import sleep

import numpy as np
from PIL import Image, ImageDraw, ImageFont

from stone_clearance import floor_audit
from render_monolith import ROOT, SCENE, image, save_webp, studio

SHOT = SCENE / "fast_motion_preview.loft"
FPS, HZ, COUNT = 24, 96, 192
SIZE = "768x512"
STORY = {4: "Approach", 12: "Knuckle swing", 24: "Load transfer", 47: "Brake",
         63: "Wind into the plant", 77: "Turn to the lens", 92: "Draw breath",
         102: "Roar", 136: "Left strike", 145: "Right strike", 166: "Arms sweep out", 188: "Challenge"}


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
            "min_slab_floor_margin_mm":1000*(stone["lower_bound"]["y_m"]+0.002),
            "impact_frames":[tick*FPS//HZ for tick in audit["strike_ticks"]],
            "strike_field_mm":[1000*s["at_impact_field_m"] for s in stone["strike_witnesses"]]}


def push_in(path, frame):
    # Ease into the face after the plant, then give back the room used by the open hands.
    def ease(a,b):
        u = min(1.,max(0.,(frame-a)/(b-a)))
        return u*u*(3.-2.*u)
    push = ease(66,95)*(1.-ease(149,169))
    if push>0:
        still = image(path)
        w,h = still.size
        box = (0.046*w*push,0.020*h*push,w*(1.-0.046*push),h*(1.-0.072*push))
        still.resize(still.size,Image.Resampling.LANCZOS,box=box).save(path)


def plate(work, out):
    w,h,cap = 336,224,30
    board = Image.new("RGB",(4*w,3*(h+cap)+48),(23,30,34))
    drawer = ImageDraw.Draw(board)
    font = ImageFont.load_default(size=15)
    drawer.text((12,12),"MONOLITH   /   CONTACT & PERFORMANCE",font=ImageFont.load_default(size=22),fill="#eddfc8")
    for i,(n,label) in enumerate(STORY.items()):
        x,y = i%4*w,48+i//4*(h+cap)
        board.paste(image(work/f"f{n:03}.png").resize((w,h),Image.Resampling.LANCZOS),(x,y))
        drawer.text((x+9,y+h+6),label,font=font,fill="#e6e3d9")
        drawer.text((x+w-9,y+h+6),f"{n/FPS:.2f} s",anchor="ra",font=font,fill="#d2ab7b")
    if out.suffix == ".webp":
        save_webp(board,out)
    else:
        board.save(out)


def encode(work, stem, frames, path):
    subprocess.run(["ffmpeg","-loglevel","error","-y","-framerate","24","-i",str(work/f"{stem}%03d.png"),
        "-frames:v",str(frames),"-c:v","libsvtav1","-preset","10","-crf","42","-pix_fmt","yuv420p",
        "-svtav1-params","lp=2","-movflags","+faststart",str(path)],check=True)
    stream=json.loads(subprocess.check_output(["ffprobe","-v","error","-count_frames","-show_streams","-of","json",str(path)]))["streams"][0]
    assert (stream["codec_name"],stream["r_frame_rate"],int(stream["nb_read_frames"])) == ("av1","24/1",frames)
    summary = {k:stream[k] for k in ("codec_name","r_frame_rate","nb_read_frames","duration","width","height")}
    summary["unique_source_frames"] = len({sha256((work/f"{stem}{i:03}.png").read_bytes()).digest() for i in range(frames)})
    return summary


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive",type=Path)
    parser.add_argument("--review",action="store_true")
    parser.add_argument("--gpu-util",type=int,default=20)
    args=parser.parse_args()
    out=args.archive.resolve()/"renders"
    work=ROOT/".scratch"/"motion_capture"
    out.mkdir(parents=True,exist_ok=True)
    work.mkdir(parents=True,exist_ok=True)
    timings=[]
    gpu=("--gpu-burst","--gpu-util",str(args.gpu_util),"--cpu","5","--max-minutes","5","Monolith pose capture")
    with studio(ROOT/"target/lab/loft-tools",work,30,scene=SHOT,gpu=gpu) as post:
        def capture(n, filename, *, size=SIZE, yaw=0., joints=0.):
            result=post("render",{"t":n/FPS,"size":size,"out":filename,
                "set":{"view_yaw":yaw}, "live":{"audit_hdr":0,"joint_readback":joints}})
            elapsed=result["elapsed_ms"]
            gpu_ms=result["metrics"].get("gpu_ms")
            sleep(max(0.,((gpu_ms or elapsed)*100/args.gpu_util-elapsed)/1000))
            if gpu_ms is not None:
                timings.append(gpu_ms)
        capture(0,"keys.png",size="512x769",joints=1.)
        audit=inspect_keys(work/"keys.png")
        dump((work if args.review else out)/"ik_snap_audit.json",audit)
        measured = motion_metrics(audit)
        if not args.review and (measured["max_plant_drift_mm"]>1.0 or measured["min_slab_floor_margin_mm"]<0.
                or measured["impact_frames"]!=[136,145,153] or max(measured["strike_field_mm"])>=0.):
            raise RuntimeError(f"Scored contact regression: {measured}")
        if not audit["angular_bound_pass"]:
            raise RuntimeError("Measured link angle exceeded the declared bound")
        for n in (STORY if args.review else range(COUNT)):
            capture(n,f"f{n:03}.png")
            push_in(work/f"f{n:03}.png",n)
        if not args.review:
            for n in range(58):
                capture(n,f"w{n:03}.png",yaw=0.42)
    if args.review:
        plate(work,work/"review.png")
        return
    plate(work,out/"motion_contact_12f.webp")
    clips = {name:encode(work,stem,count,out/f"{name}.mp4") for name,stem,count in
             (("acting_v2","f",COUNT),("gorilla_walk_v2","w",58))}
    dump(out.parent/"metrics.json",{"scene":str(SHOT.relative_to(ROOT)),"schedule":"fast_motion_preview",
        "adapter":json.loads(subprocess.check_output(["system_profiler","SPDisplaysDataType","-json"]))["SPDisplaysDataType"][0]["_name"],
        "source_revision":subprocess.check_output(["git","rev-parse","HEAD"],cwd=ROOT,text=True).strip(),
        "backend":"Metal","gpu_shared_percent":args.gpu_util,"exclusive_benchmark":False,
        "render_size":SIZE,"clips":clips,"angular_bound_pass":audit["angular_bound_pass"],"kinematics":measured,
        "gpu_ms_p95_shared":float(np.percentile(timings,95)) if timings else None,
        "storyboard_frames":list(STORY),"pose_samples":769,"rocks":{"slabs":65,"sculpted_head":1}})


if __name__=="__main__":
    main()
