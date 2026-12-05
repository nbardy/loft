#!/usr/bin/env -S uv run --script
# /// script
# dependencies = ["pillow", "numpy", "scipy"]
# ///
"""Capture, audit and assemble the 24 Hz hero movie using resumable GPU bursts."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import subprocess
from time import monotonic, sleep
from shutil import copy2
from wave import open as open_wave

import numpy as np
from PIL import Image, ImageDraw, ImageFont
from scipy.signal import correlate, correlation_lags, resample_poly

from render_motion import inspect_keys, motion_metrics, encode, dump
from render_monolith import ROOT, SCENE, image, studio, save_webp

BEATS = {8: "Arm vault", 86: "Inhale", 113: "Open-mouth roar", 183: "Challenge"}
CONTACT = {1:"Knuckle catch",8:"Shoulder vault",28:"Second plant",52:"Braking",
           67:"Pivot",86:"Look-up inhale",98:"Jaw opens",113:"Crimson roar",
           136:"Left chest beat",145:"Right chest beat",153:"Final chest beat",183:"Challenge"}
MOVIE = "obsidian_golem_epic_aaa_h264.mp4"
CONTROLS = {"cold": (0,0,0), "inhale": (1,0,0), "roar": (1,1,0), "impact": (1,1,1)}


def checksum(path):
    return sha256(path.read_bytes()).hexdigest()


def plate(work, output, frames, stills):
    w, h = (1920, 1080) if stills else (480, 270)
    cols = 2 if stills else 4
    bar = 0 if stills else 26
    board = Image.new("RGB", (cols*w, (len(frames)//cols)*(h+bar)), "#171c22")
    draw = ImageDraw.Draw(board)
    font = ImageFont.load_default(size=24 if stills else 14)
    for i, n in enumerate(frames):
        x, y = i%cols*w, i//cols*(h+bar)
        source = work/(f"hero{n:03}.png" if stills else f"f{n:03}.png")
        board.paste(image(source).resize((w,h),Image.Resampling.LANCZOS),(x,y))
        if not stills:
            draw.text((x+12,y+h+bar//2),CONTACT[n]+f"    {n/24:.3f} s",anchor="lm",font=font,fill="#dad7d0")
    save_webp(board,output)


def audio_alignment(path, wav):
    with open_wave(str(wav)) as source:
        assert (source.getsampwidth(), source.getframerate(), source.getnchannels()) == (4,48000,2)
        reference=np.frombuffer(source.readframes(source.getnframes()),"<i4").reshape(-1,2)/2147483648
    decoded=np.frombuffer(subprocess.check_output(["ffmpeg","-v","error","-i",path,"-map","0:a:0",
        "-f","f32le","-acodec","pcm_f32le","-"]),"<f4").reshape(-1,2)
    length=len(reference)
    assert len(decoded)>=length
    data=decoded[:length]
    offsets=[]
    for channel in range(2):
        cross=correlate(data[:,channel],reference[:,channel],mode="full",method="fft")
        offsets.append(int(correlation_lags(length,length)[np.argmax(cross)]))
    if offsets != [0,0]: raise ValueError(f"Decoded audio offset in samples: {offsets}")
    return {"presentation_samples_per_channel":length,"decoded_samples_including_aac_padding":len(decoded),
            "measured_lag_samples_lr":offsets,"decoded_sample_peak":float(np.abs(data).max()),
            "decoded_dc_lr":data.mean(axis=0,dtype=float).tolist(),
            "decoded_true_peak_4x_lr":np.abs(resample_poly(data,4,1,axis=0)).max(axis=0).tolist(),
            "decoded_mono_correlation":float(np.corrcoef(data.T)[0,1])}


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive",type=Path)
    parser.add_argument("audio_dir",type=Path)
    parser.add_argument("phase",choices=["proof","bake","assemble"])
    args=parser.parse_args()
    out=args.archive.resolve()/"renders"
    out.mkdir(parents=True,exist_ok=True)
    signal=args.audio_dir/"audio_signals.json"
    wav=args.audio_dir/"roar_master_v3.wav"
    signals=json.loads(signal.read_text())
    assert signals["source_sha256"]==checksum(wav)
    packet=signals["rates"]["24"]
    assert np.shape(packet["rows"])==(192,4)
    digest=sha256(signal.read_bytes()+b"native-24hz-8spp-16spp-v1")
    for folder in (SCENE,ROOT/"stdlib"):
        for src in sorted(folder.rglob("*")):
            if src.suffix in (".loft",".wgsl"):
                digest.update(src.read_bytes())
    digest.update((ROOT/"target/lab/loft-tools").read_bytes())
    work=ROOT/".scratch"/"epic"/digest.hexdigest()[:16]
    work.mkdir(parents=True,exist_ok=True)
    print(work,flush=True)
    if args.phase=="assemble":
        stats=json.loads((work/"capture.json").read_text())
        files=[f"f{n:03}.png" for n in range(192)]+[f"hero{n:03}.png" for n in BEATS]
        if not all(name in stats and stats[name]["sha256"]==checksum(work/name) for name in files):
            raise ValueError("Incomplete capture")
        plate(work,out/"epic_hero_contact_12f.webp",CONTACT,False)
        plate(work,out/"epic_hero_stills_4k.webp",list(BEATS),True)
        detail=out/"hero_frames"
        detail.mkdir(exist_ok=True)
        for n,label in BEATS.items():
            save_webp(image(work/f"hero{n:03}.png"),detail/(label.lower().replace(" ","_")+".webp"))
        clip=encode(work,192,out/MOVIE,wav.read_bytes())
        streams=json.loads(subprocess.check_output(["ffprobe","-v","error","-show_entries",
            "stream=codec_name,pix_fmt,start_time,duration,width,height,sample_rate,channels,nb_frames",
            "-of","json",out/MOVIE]))["streams"]
        assert all(float(st["start_time"])==0 and float(st["duration"])==8 for st in streams)
        assert int(streams[0]["nb_frames"])==192 and (clip["width"],clip["height"])==(960,540)
        adapter=json.loads(subprocess.check_output(["system_profiler","SPDisplaysDataType","-json"]))["SPDisplaysDataType"][0]["_name"]
        alignment=audio_alignment(out/MOVIE,wav)
        audit=inspect_keys(work/"keys.png")
        metrics=motion_metrics(audit)
        assert audit["ik_snap_count"]==0 and metrics["max_plant_drift_mm"]<1
        assert metrics["max_knuckle_surface_drift_mm"]<1 and metrics["impact_frames"]==[136,145,153]
        clearances={n:stats[f"skull{n:03}.png"]["skull_headroom_px"] for n in range(91,131)}
        treatment={}
        previous=None
        for tag in CONTROLS:
            pixels=np.asarray(image(work/f"control_{tag}.png"),dtype=np.int16)
            if previous is not None:
                delta=np.abs(pixels-previous).max(axis=2)
                treatment[tag]={"pixels_over_4_dn":int((delta>4).sum()),"largest_difference_dn":int(delta.max())}
                if treatment[tag]["pixels_over_4_dn"]==0: raise ValueError(f"No effect for {tag}")
            previous=pixels
        report={"source_revision":subprocess.check_output(["git","rev-parse","HEAD"],cwd=ROOT,text=True).strip(),
                "source_digest":work.name,"engine":"multi_bounce_hdr","gpu":"Apple Metal, shared burst (50%)",
                "adapter":adapter,"ffprobe_streams":streams,"clip":clip,
                "shared_movie_gpu_ms_p95":float(np.percentile([stats[f"f{n:03}.png"]["gpu_ms_shared"] for n in range(192)],95)),"source_wav_sha256":checksum(wav),"source_signals_sha256":checksum(signal),"audio":alignment,
                "crown_headroom_px":{"by_frame":clearances,"minimum":min(clearances.values())},
                "controlled_signal_interventions":{"frame":113,"input_rows":CONTROLS,"successive_differences":treatment},
                "kinematics":metrics,"ik_snaps":audit["ik_snap_count"],"keyframe_numbers":list(BEATS),
                "linear_hdr_nonfinite_pixels":sum(stats[name]["invalid"] for name in files),
                "linear_hdr_pixels_checked":sum(stats[name]["pixels"] for name in files),
                "spp":{"movie":8,"hero":16},"contact_frames":CONTACT,"captures":stats}
        dump(out/"metrics.json",report)
        evidence=out.parent/"evidence"
        evidence.mkdir(exist_ok=True)
        for name in ("keys.png","audit.png","crown.png","proof.png",*(f"control_{k}.png" for k in CONTROLS)):
            copy2(work/name,evidence/name)
        dump(evidence/"pose_audit.json",audit)
        print(json.dumps({k:v for k,v in report.items() if k!="captures"},indent=2))
        return
    stats_path=work/"capture.json"
    stats=json.loads(stats_path.read_text()) if stats_path.exists() else {}
    jobs=[("keys.png",0,"512x769",8,1,0)]
    if args.phase=="proof":
        jobs += [(f"proof{n:03}.png",n,"640x360",8,0,0) for n in BEATS]
        jobs += [("crown.png",113,"960x540",8,2,0),("audit.png",113,"640x360",8,0,1)]
    else:
        jobs += [(f"f{n:03}.png",n,"960x540",8,0,0) for n in range(192)]
        jobs += [(f"hero{n:03}.png",n,"1920x1080",16,0,0) for n in BEATS]
        jobs += [(f"skull{n:03}.png",n,"960x540",8,2,0) for n in range(91,131)]
        jobs += [(f"control_{tag}.png",113,"640x360",8,0,0) for tag in CONTROLS]
    jobs=[job for job in jobs if not (job[0] in stats and (work/job[0]).exists() and
                                       checksum(work/job[0])==stats[job[0]]["sha256"])]
    gpu=("--gpu-burst","--gpu-util","50","--cpu","10","--max-minutes","5","Caldera frame batch")
    while jobs:
        with studio(ROOT/"target/lab/loft-tools",work,10,scene=SCENE/"epic_movie.loft",gpu=gpu) as post:
            started=monotonic()
            post("table",packet)
            while jobs and monotonic()-started<200:
                name,n,size,spp,diag,audit=jobs[0]
                if name.startswith("control_"):
                    tag=Path(name).stem.removeprefix("control_")
                    trial=list(packet["rows"])
                    trial[n]=[*CONTROLS[tag],0]
                    post("table",{**packet,"rows":trial})
                when=monotonic()
                reply=post("render",{"t":n/24,"size":size,"out":"next.png",
                    "live":{"audit_hdr":audit,"path_count":spp,"hero_readback":diag}})
                img=np.asarray(image(work/"next.png"))
                invalid=int((img==[255,0,255]).all(axis=2).sum()) if diag==0 else 0
                if invalid or (audit and img.any()): raise ValueError(f"{name} HDR audit failed: {invalid}")
                row={"frame":n,"size":size,"spp":spp,"invalid":invalid,"pixels":int(img.shape[0]*img.shape[1]),
                     "gpu_ms_shared":reply["metrics"].get("gpu_ms")}
                if diag==2:
                    ys=np.nonzero(img[:,:,0]>127)[0]
                    row["skull_headroom_px"]=int(ys.min())
                    if row["skull_headroom_px"]<8: raise ValueError(row)
                (work/"next.png").replace(work/name)
                row["sha256"]=checksum(work/name)
                stats[name]=row
                temp=stats_path.with_suffix(".next");dump(temp,stats);temp.replace(stats_path)
                jobs.pop(0)
                if diag or n%12==0 or not name.startswith("f"): print(name,row,flush=True)
                if row["gpu_ms_shared"]: sleep(max(0,2*row["gpu_ms_shared"]/1000-(monotonic()-when)))
    if args.phase=="proof":
        board=Image.new("RGB",(1280,720))
        for i,n in enumerate(BEATS):
            board.paste(image(work/f"proof{n:03}.png"),(640*(i%2),360*(i//2)))
        board.save(work/"proof.png")
        print("Pose",motion_metrics(inspect_keys(work/"keys.png")),flush=True)
    print("Complete",args.phase,work,flush=True)


if __name__=="__main__":
    main()
