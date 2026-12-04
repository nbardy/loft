#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow", "numpy"]
# ///
"""Capture the fixed-tick Monolith performance and audit the exact GPU pose words."""
import argparse
from contextlib import ExitStack
from hashlib import sha256
import json
from math import cos, degrees, sin
from pathlib import Path
import subprocess
from time import sleep, monotonic

import numpy as np
from PIL import Image, ImageDraw, ImageFont

from stone_clearance import floor_audit
from render_monolith import ROOT, SCENE, image, save_webp, studio

SHOT = SCENE / "fast_motion_preview.loft"
FPS, HZ, COUNT = 24, 96, 192
SIZE = "960x540"
STORY = {1: "Forelimb catch", 8: "Shoulders rise", 15: "Reach again", 26: "Rear legs gather",
         59: "Brake on the fists", 77: "Gaze lock", 89: "Inhale", 104: "Jaw drop",
         119: "Roar tail", 136: "Left strike", 145: "Right strike", 185: "Challenge"}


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
    vaults = []
    for catch in (0,77,154):
        stance = slice(catch,catch+38)
        shoulder = keys[stance,8,:3]
        fist = keys[stance,10,:3]
        offset = (shoulder[:,[0,2]]-fist[:,[0,2]]) @ heading
        vaults.append({"start_tick":catch, "end_tick":catch+37,
                       "shoulder_rise_m":float(shoulder[:,1].max()-shoulder[0,1]),
                       "shoulder_relative_to_fist_m":[float(offset[0]),float(offset[-1])],
                       "hip_rise_m":float(np.ptp(keys[stance,0,1])),
                       "rear_toe_lift_m":float(np.ptp(keys[stance,20,1]))})
    answer["forelimb_vaults"] = vaults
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


def plate(work, out):
    w,h,cap = 384,216,30
    board = Image.new("RGB",(4*w,3*(h+cap)+48),(23,30,34))
    drawer = ImageDraw.Draw(board)
    font = ImageFont.load_default(size=15)
    drawer.text((12,12),"OBSIDIAN MONOLITH     /     ARM VAULT & PERFORMANCE",font=ImageFont.load_default(size=22),fill="#eddfc8")
    for i,(n,label) in enumerate(STORY.items()):
        x,y = i%4*w,48+i//4*(h+cap)
        board.paste(image(work/f"f{n:03}.png").resize((w,h),Image.Resampling.LANCZOS),(x,y))
        drawer.text((x+9,y+h+6),label,font=font,fill="#e6e3d9")
        drawer.text((x+w-9,y+h+6),f"{n/FPS:.2f} s",anchor="ra",font=font,fill="#d2ab7b")
    if out.suffix == ".webp":
        save_webp(board,out)
    else:
        board.save(out)


def camera(frame, hips, shock):
    t = frame/FPS

    def ease(start, end):
        u = np.clip((t-start)/(end-start), 0., 1.)
        return u*u*(3.-2.*u)

    pivot, inhale = ease(2.32,3.42), ease(3.36,3.94)
    roar, guard, wide = ease(3.91,4.40), ease(4.97,5.55), ease(6.38,7.63)
    # Track a rail through the catches. The extra 28% of body travel registers across the frame.
    hip=hips[frame*4].copy()
    if t<2.4:
        anchors=[0,77,154,230]
        for axis in (0,2):
            rail=np.interp(frame*4,anchors,hips[anchors,axis])
            hip[axis]=hips[230,axis]+0.72*(rail-hips[230,axis])
    # Leave room in front of the gaze, then settle on it during the planted pivot.
    x = hip[0] - 0.15*(1-pivot) - 0.08*pivot
    z = hip[2] + 0.32 + 0.48*pivot
    shake = float(shock)*ease(5.3,5.5)*(1-ease(6.51,6.66))
    yaw = 0.37 - 0.17*ease(0,2.40) - 0.14*pivot - 0.19*wide
    radius = 6.72 - 0.25*ease(0,2.40) - 1.05*pivot - 1.29*inhale - 1.46*roar + 1.77*guard + 2.70*wide
    # Reserve the actual stone fingertips and a strip of ground at both silhouette holds.
    radius += 0.40*(1-inhale) + 0.36*guard*(1-wide) + 0.30*wide
    height = 1.12 + 0.15*ease(0,2.35) - 0.51*pivot + 0.41*roar - 0.15*wide
    return {"view_yaw":float(yaw), "dolly":float(radius), "crane":float(height+0.017*shake*cos(41*t)),
            "track_x":float(x+0.014*shake*sin(37*t)), "track_z":float(z),
            "track_y":float(1.30+0.23*pivot+0.48*inhale+0.07*roar-0.29*guard-0.12*wide)}


def encode(work, frames, path, waveform):
    subprocess.run(["ffmpeg","-loglevel","error","-y","-framerate",str(FPS),"-i",str(work/"f%03d.png"),
        "-i","pipe:0","-map","0:v","-map","1:a","-t",f"{frames/FPS:.9f}",
        "-c:v","libx264","-preset","medium","-crf","17","-threads","2","-pix_fmt","yuv420p",
        "-c:a","aac","-ar","48000","-ac","2","-b:a","192k","-movflags","+faststart",str(path)],input=waveform,check=True)
    streams=json.loads(subprocess.check_output(["ffprobe","-v","error","-count_frames","-show_streams",
        "-of","json",str(path)]))["streams"]
    v,a=streams
    assert (v["codec_name"],v["pix_fmt"],v["r_frame_rate"],int(v["nb_read_frames"])) == ("h264","yuv420p","24/1",frames)
    assert (a["codec_name"],a["sample_rate"],a["channels"]) == ("aac","48000",2)
    blob=path.read_bytes()
    tags=[]
    offset=0
    while offset<len(blob):
        length=int.from_bytes(blob[offset:offset+4],"big")
        assert length>=8
        tags.append(blob[offset+4:offset+8].decode("ascii"))
        offset+=length
    assert tags.index("moov")<tags.index("mdat")
    return {**{k:v[k] for k in ("codec_name","pix_fmt","r_frame_rate","nb_read_frames","duration","width","height")},
            "audio":"AAC stereo 48 kHz","atoms":tags,
            "unique_source_frames":len({sha256((work/f"f{i:03}.png").read_bytes()).digest() for i in range(frames)})}


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive",type=Path)
    parser.add_argument("--signals",type=Path,required=True)
    parser.add_argument("--wav",type=Path,required=True)
    parser.add_argument("--review",action="store_true")
    parser.add_argument("--gpu-util",type=int,default=50)
    args=parser.parse_args()
    out=args.archive.resolve()/"renders"
    work=ROOT/".scratch"/"director"
    out.mkdir(parents=True,exist_ok=True)
    signals=json.loads(args.signals.read_text())
    # The audio lane can replace its master during a long GPU queue. Mux the verified bytes.
    waveform=args.wav.read_bytes()
    assert signals["source_sha256"]==sha256(waveform).hexdigest()
    revision=subprocess.check_output(["git","rev-parse","HEAD"],cwd=ROOT,text=True).strip()
    if not args.review:
        # Include working sources so a local edit invalidates the cache before it is committed.
        digest=sha256(args.signals.read_bytes())
        digest.update((ROOT/"target/lab/loft-tools").read_bytes())
        for folder in (SCENE,ROOT/"stdlib"):
            for source in sorted(folder.rglob("*")):
                if source.suffix in (".py",".loft",".wgsl"):
                    digest.update(str(source.relative_to(ROOT)).encode())
                    digest.update(source.read_bytes())
        work=work/digest.hexdigest()[:20]
    work.mkdir(parents=True,exist_ok=True)
    packet=signals["rates"]["24"]
    rows=np.asarray(packet["rows"])
    assert rows.shape==(COUNT,4) and np.isfinite(rows).all()
    timings=[]
    gpu=("--gpu-burst","--gpu-util",str(args.gpu_util),"--cpu","10","--max-minutes","5","Monolith director capture")
    with ExitStack() as batch:
        def start_batch():
            return batch.enter_context(studio(ROOT/"target/lab/loft-tools",work,60,scene=SHOT,gpu=gpu))
        post=start_batch()
        admitted_at=monotonic()
        def capture(n,filename,size=SIZE,settings=None,readback=False):
            start=monotonic()
            staged="capture.next.png"
            result=post("render",{"t":n/FPS,"size":size,"out":staged,"set":settings or {},
                "live":{"audit_hdr":0,"joint_readback":float(readback)}})
            (work/staged).replace(work/filename)
            duration=result["metrics"].get("gpu_ms")
            if duration is not None:
                timings.append(duration)
                sleep(max(0.,duration/(10*args.gpu_util)-(monotonic()-start)))
        capture(0,"keys.png","512x769",readback=True)
        audit=inspect_keys(work/"keys.png")
        keys=np.asarray(image(work/"keys.png"))[:,:,0].copy().view("<f4").reshape(769,32,4)
        measured=motion_metrics(audit)
        camera_frames=[camera(n,keys[:,0,:3],rows[n,2]) for n in range(COUNT)]
        audit["camera"]={"fov_vertical_deg":32,"sample_hz":FPS,"native_camera_overrides":camera_frames}
        audit["audio"]={"sha256":signals["source_sha256"],"file":args.wav.name,"bands_hz":[[30,180],[400,2800]],
                        "frame_rows":rows[:,:3].tolist()}
        dump(work/"audit.json",audit)
        print(json.dumps({**measured,"vaults":audit["forelimb_vaults"]}),flush=True)
        if not args.review and (max(measured["max_plant_drift_mm"],measured["max_knuckle_surface_drift_mm"])>=1
                or measured["min_slab_floor_margin_mm"]<0 or not audit["angular_bound_pass"]
                or max(measured["strike_field_mm"])>=0 or min(v["shoulder_rise_m"] for v in audit["forelimb_vaults"])<0.20):
            raise RuntimeError("GPU pose missed a scored contact or hoist; inspect .scratch/director/audit.json")
        camera_bounds={}
        for i,n in enumerate(STORY if args.review else range(COUNT)):
            # set overrides compile native camera matrices. Evict old views before filling GPU memory.
            if monotonic()-admitted_at>215:
                batch.close()
                post=start_batch()
                admitted_at=monotonic()
                post("table",packet)
            if i%6==0:
                post("reload")
                post("table",packet)
            filename=f"f{n:03}.png"
            if args.review or not (work/filename).exists():
                capture(n,filename,settings=camera_frames[n])
            if not args.review and n in STORY:
                mask_path=f"mask{n:03}.png"
                if not (work/mask_path).exists():
                    capture(n,mask_path,settings=camera_frames[n],readback=2)
                mask=np.asarray(image(work/mask_path))[:,:,0]>127
                y,x=np.nonzero(mask)
                camera_bounds[str(n)]={"bounds_px_inclusive":[int(x.min()),int(y.min()),int(x.max()),int(y.max())],
                                       "coverage_percent":float(100*mask.mean())}
            if i%24==0:
                print(f"Captured frame {n}",flush=True)
        if not args.review:
            audit["camera"]["actor_visibility_at_story_frames"]=camera_bounds
            # Hold pose, lens and exposure fixed; intervene on one uploaded band at a time.
            frame=104
            post("reload")
            probe_images=[]
            for tag,low,high in (("rest",0.,0.),("reach",1.,0.),("voice",1.,1.)):
                trial=rows.copy()
                trial[frame,:2]=[low,high]
                post("table",{**packet,"rows":trial.tolist()})
                path=f"probe_{tag}.png"
                capture(frame,path,settings=camera_frames[frame])
                probe_images.append(np.asarray(image(work/path),dtype=float))
            bench={}
            rest,reach,voice=probe_images
            for tag,base,change in (("rumble_only",rest,reach),("roar_only",reach,voice)):
                delta=np.abs(change-base).max(axis=2)
                bench[tag]={"changed_pixels_over_4_dn":int((delta>4).sum()),"peak_difference_dn":int(delta.max())}
                if not (delta>4).any():
                    raise RuntimeError(f"Uploaded {tag} band did not change the held native frame")
            audit["held_pose_lava_probe"]={"frame":frame,"interventions":bench,"units":"decoded 8-bit sRGB"}
    if args.review:
        plate(work,work/"review.png")
        return
    plate(work,out/"director_contact_12f.webp")
    clips={name:encode(work,count,out/f"{name}.mp4",waveform) for name,count in
           (("cinematic_director_cut_fast_h264",COUNT),("gorilla_arm_vault_run_h264",58))}
    dump(out/"ik_camera_audit.json",audit)
    dump(out.parent/"metrics.json",{"scene":str(SHOT.relative_to(ROOT)),"size":SIZE,"clips":clips,
        "revision":revision,
        "adapter":json.loads(subprocess.check_output(["system_profiler","SPDisplaysDataType","-json"]))["SPDisplaysDataType"][0]["_name"],
        "shared_gpu_util_percent":args.gpu_util,"exclusive_benchmark":False,"kinematics":measured,
        "snaps":audit["ik_snap_count"],"vaults":audit["forelimb_vaults"],"lateral_hip_excursion_m":audit["run_lateral_hip_excursion_m"],
        "wav_sha256":signals["source_sha256"],"storyboard_frames":list(STORY),
        "gpu_ms_p95_shared":float(np.percentile(timings,95)) if timings else None})


if __name__=="__main__":
    main()
