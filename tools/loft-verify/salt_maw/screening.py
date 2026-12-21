"""Make an AV1 screening copy and extract the cut sheet from the actual decode."""
import argparse
import json
import os
from pathlib import Path
import struct
import subprocess
import wave


def run(*cmd):
    print(" ".join(map(str,cmd[:4])),flush=True)
    subprocess.run(cmd,check=True)


def png(file, dims):
    with file.open("rb") as f:
        assert f.read(8)==b"\x89PNG\r\n\x1a\n",file
        f.seek(16)
        assert struct.unpack(">II",f.read(8))==tuple(dims),file
        f.seek(-8,2)
        assert f.read()==bytes.fromhex("49454e44ae426082"),file


def encode(folder, out):
    plan=json.loads((folder/"plan.json").read_text())
    w,h=map(int,plan["size"].split("x"))
    fps=plan["fps"]
    frames=[]
    cuts=[]
    out.mkdir(exist_ok=True,parents=True)
    # Publish the original frames without copying each large PNG. The
    # sequence survives removal of the temporary warm-render directory.
    seq=out/"frames"
    seq.mkdir(exist_ok=True)
    os.environ["MAGICK_THREAD_LIMIT"]="1"
    for q in plan["shots"]:
        start=len(frames)
        for i in range(q["frames"]):
            file=folder/f'{q["name"]}-{i:04}.png'
            png(file,(w,h))
            dest=seq/f'{len(frames):04}.png'
            if not dest.exists():
                os.link(file,dest)
            if not dest.samefile(file):
                raise ValueError(f"Frame already in use: {dest}")
            frames.append(file)
        k=start+int(q["frames"]*.51)
        cut=dict(name=q["name"],frame=start,count=q["frames"],at=start/fps,still=k,
                 start=q["start"],end=q["end"],samples=q["samples"])
        cuts.append(cut)
        run("magick",frames[k],"-quality","95",out/(q["name"]+".webp"))
    (out/"cuts.json").write_text(json.dumps(cuts,indent=2)+"\n")
    (out/"crossing.json").write_text(json.dumps(plan,indent=2)+"\n")
    audio=out/"crossing.wav"
    movie=out/(plan["title"].split(" · ")[-1].replace(" ","-")+".mp4")
    n=len(frames)
    common=["ffmpeg","-hide_banner","-loglevel","error","-y","-threads","1","-filter_threads","1"]
    # Break prediction at edits. Otherwise the last frames of the close-up
    # borrow bright blocks of sky from the incoming wide view.
    # Fast spinning silhouettes against sky can leave floating blocks in
    # predicted frames. Keep single-shot motion studies frame-independent.
    gop = "1" if len(cuts) == 1 else "120"
    boundaries=",".join(str(q["at"]) for q in cuts)
    run(*common,"-framerate",str(fps),"-i",seq/"%04d.png","-i",audio,
        "-map","0:v:0","-map","1:a:0","-c:v","libsvtav1","-crf","42","-preset","10",
        "-svtav1-params","lp=2:tune=0:enable-variance-boost=1:variance-boost-strength=3:variance-octile=4","-pix_fmt","yuv420p10le","-color_primaries","bt709",
        "-vf","scale=out_color_matrix=bt709:flags=accurate_rnd+full_chroma_int",
        "-color_trc","bt709","-colorspace","bt709","-g",gop,"-force_key_frames",boundaries,"-c:a","aac","-b:a","256k",
        "-ar","48000","-metadata","title="+plan["title"],"-movflags","+faststart",movie)
    probe=json.loads(subprocess.check_output(["ffprobe","-v","error","-show_streams","-show_format","-of","json",movie]))
    v,a=probe["streams"]
    assert v["codec_name"]=="av1" and int(v["nb_frames"])==n
    assert v["width"]==w and v["height"]==h and v["r_frame_rate"]==f"{fps}/1"
    assert a["codec_name"]=="aac" and int(a["sample_rate"])==48000 and a["channels"]==2
    assert abs(float(a["duration"])-n/fps)<.025
    assert abs(float(v["duration"])-n/fps)<.001
    header=movie.read_bytes()[:1048576]
    assert 0<header.find(b"moov")<header.find(b"mdat")
    # Sample ins, centres and outs from the distribution file.
    selection="+".join(f"eq(n\\,{i})" for q in cuts
                       for i in [q["frame"],q["still"],q["frame"]+q["count"]-1])
    run(*common,"-xerror","-i",movie,"-filter_complex_threads","1","-filter_complex",
        f"[0:v]select={selection},scale=464:232:flags=lanczos,tile=3x{len(cuts)}[sheet]",
        "-map","[sheet]","-frames:v","1","-threads","1","-c:v","ppm",folder/"decode.ppm",
        "-map","0:a","-acodec","pcm_s16le",folder/"decode.wav")
    # Use the same WebP encoder as the stills on ffmpeg builds without libwebp.
    run("magick",folder/"decode.ppm","-quality","95",out/"continuity.webp")
    with wave.open(str(folder/"decode.wav")) as f:
        assert abs(f.getnframes()-n*48000/fps)<=1024
    run(*common,"-xerror","-i",movie,"-f","null","-")
    probe["exposures"]=sum(q["frames"]*q["samples"] for q in plan["shots"])
    (out/"verification.json").write_text(json.dumps(probe,indent=2)+"\n")
    print(movie,n,"frames",n/fps,"seconds",probe["exposures"],"Loft samples",movie.stat().st_size,"bytes")


if __name__=="__main__":
    ap=argparse.ArgumentParser(description=__doc__)
    ap.add_argument("negative",type=Path)
    ap.add_argument("output",type=Path)
    args=ap.parse_args()
    encode(args.negative,args.output)
