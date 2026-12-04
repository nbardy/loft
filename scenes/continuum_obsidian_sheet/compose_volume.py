# /// script
# dependencies = ["pillow"]
# ///
"""Assemble matched lossless captures, verify audit masks and measure visible recession."""
import argparse
import hashlib
import json
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter, ImageChops
from study_capture import face_crop, font

BLOCK = (360, 68, 720, 428)
PAPER, INK, SUB = "#eeeae2", "#1e292c", "#475458"


def rgb(path):
    with Image.open(path) as im:
        return im.convert("RGB")


def linear(i):
    s = i / 255
    return s / 12.92 if s <= .04045 else ((s+.055)/1.055)**2.4


def equivalent_pixels(image, band=0):
    return sum(n*linear(i) for i,n in enumerate(image.getchannel(band).histogram()))


def depth_stats(im):
    hist = im.getchannel(0).histogram()
    return {"max_mm": 96*linear(max(i for i,n in enumerate(hist) if n)),
            "pixels_over_10mm": sum(n for i,n in enumerate(hist) if 96*linear(i)>10),
            "clipped_pixels": hist[255]}


def depth_convergence(native, high):
    # Decode sRGB before box integration. Restrict the score to pixels in
    # the block with a local depth change above the quantized AOV floor.
    gray = native.getchannel(0)
    spread = ImageChops.subtract(gray.filter(ImageFilter.MaxFilter(3)),gray.filter(ImageFilter.MinFilter(3)))
    table = [96*linear(i) for i in range(256)]
    finer = high.getchannel(0).point(table,mode="F").resize(gray.size,Image.Resampling.BOX)
    errors = sorted(abs(table[b]-h) for b,h,e in zip(gray.tobytes(),memoryview(finer.tobytes()).cast("f"),spread.tobytes())
                    if e>=8)
    return {"edge_pixels":len(errors),"mean_absolute_mm":sum(errors)/len(errors),
            "p95_absolute_mm":errors[int(.95*len(errors))],
            "max_absolute_mm":max(errors),"reference_samples_per_delivery_pixel":16}


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def label(draw, xy, s, pts=24, fill=INK, serif=False):
    draw.text(xy, s, font=font(pts, serif), fill=fill, stroke_width=0)


def fit(im, w, h):
    return im.resize((w,h),Image.Resampling.LANCZOS)


def compose(controls, archive, photo):
    out, final = archive / "renders", archive / "evidence/final"
    runs = [controls/"baseline", controls/"final", final]
    names = ["v1.2", "Study 01", "Volume-carved"]
    heroes = [rgb(r/"hero.png") for r in runs]
    blocks = [rgb(r/"specimens.png").crop(BLOCK) for r in runs]
    depth = rgb(final/"depth.png").crop(BLOCK)
    # The first two controls never displace this solid. Their geometric
    # recession is identically zero; a bump/height channel would be misleading.
    depths = [Image.new("RGB",depth.size),Image.new("RGB",depth.size),depth]
    w = 490
    xs = [224+i*(w+10) for i in range(3)]
    plate = Image.new("RGB",(xs[-1]+w+32,2240),PAPER)
    d = ImageDraw.Draw(plate)
    label(d,(30,18),"Obsidian in carved basalt",56,serif=True)
    label(d,(32,95),"Monolith Golem   /   66 stones   ·   32 samples per pixel   ·   matched camera, seed and exposure",24,SUB)
    for x,name in zip(xs,names,strict=True):
        label(d,(x,150),name,32,serif=True)
    y=202
    for title,caption,row in [("Monolith","Full figure",heroes),("Face","2.5× crop",[face_crop(h) for h in heroes]),
                              ("Beveled block","Film Studio",blocks),("Recession","0–96 mm",depths)]:
        d.line((32,y,plate.width-32,y),fill="#afb3ad",width=1)
        label(d,(32,y+18),title,28,serif=True)
        label(d,(32,y+63),caption,21,SUB)
        if title=="Recession":
            label(d,(32,y+113),"Both controls",19,SUB)
            label(d,(32,y+139),"are 0 mm by",19,SUB)
            label(d,(32,y+165),"construction.",19,SUB)
        for x,im in zip(xs,row,strict=True):
            plate.paste(fit(im,w,w),(x,y+4))
        y+=w+14
    # The depth row shares the beauty crop and a fixed linear metre scale.
    plate=plate.crop((0,0,plate.width,min(plate.height,y)))
    sheet = out/"volume_carved_obsidian_sheet.webp"
    plate.save(sheet,quality=95,method=6)

    detail = Image.new("RGB",(1600,3400),PAPER)
    d = ImageDraw.Draw(detail)
    label(d,(32,22),"Inside the fracture",58,serif=True)
    label(d,(34,103),"Depth, geometric normals and visibility sampled on the same carved surface.",25,SUB)
    y=170
    def row(title, items, h):
        nonlocal y
        label(d,(32,y),title,31,serif=True)
        y+=58
        cell=(1536-12*(len(items)-1))//len(items)
        for idx,(im,caption) in enumerate(items):
            x=32+idx*(cell+12)
            # Preserve the complete camera gate and each specimen's aspect.
            box=Image.new("RGB",(cell,h),"#202628")
            tile=im.copy()
            tile.thumbnail((cell,h),Image.Resampling.LANCZOS)
            box.paste(tile,((cell-tile.width)//2,(h-tile.height)//2))
            detail.paste(box,(x,y))
            label(d,(x,y+h+6),caption,20,SUB)
        y+=h+58
    def specimen(name):
        return rgb(final/(name+".png")).crop(BLOCK)
    def raw(name):
        return rgb(final/(name+".png"))
    row("The exposed glass",[(rgb(photo),"Tumbled obsidian · reference photograph"),
                            (raw("specimens"),"Film Studio · sphere and beveled block"),
                            (raw("rake"),"Grazing strip · same solids")],310)
    row("Surface recession and fracture walls",[(face_crop(raw("hero_depth")),"Face · 0–96 mm"),
          (depth,"Block · 0–96 mm"),(specimen("normal"),"Geometric wall normal"),
          (specimen("boundary"),"Red vein · green rind · blue breccia")],345)
    row("Optics and geometric evidence",[(specimen("albedo"),"Linear albedo"),
           (specimen("roughness"),"Perceptual roughness"),(specimen("outline_loss"),"Lost silhouette coverage"),
           (specimen("self_shadow"),"Same-block shadow · light-facing walls")],345)
    row("Fixed physical windows",[(raw(f"scale_{s}"),f"{s:,} mm") for s in (12,96,480,1800,10000)],180)
    row("Anchored fracture detail",[(raw(f"zoom_{s}"),f"{s:,} mm") for s in (1800,480,96,24,6)],180)
    row("Independent stone histories",[(raw(k),f"Seed {i}") for i,k in enumerate(("scale_480","seed_2","seed_3"),1)],268)
    details = out/"volume_carved_detail_aov.webp"
    detail.crop((0,0,1600,y)).save(details,quality=95,method=6)

    masks=[]
    source={}
    for name,run in zip(names,runs,strict=True):
        fps = []
        if run==final:
            for group in ("hero","studio"):
                fps.extend(json.loads((run/(group+".json")).read_text())["frames"])
        else:
            fps = ["hero","specimens"]
        for frame in fps:
            im=rgb(run/(frame+"_hdr.png"))
            counts=im.getcolors(2)
            if counts is None or any(c not in ((0,0,0),(255,0,255)) for _,c in counts):
                raise ValueError(f"Malformed HDR mask {name}/{frame}")
            masks.append({"variant":name,"frame":frame,"pixels":im.width*im.height,
                          "nonfinite":sum(n for n,c in counts if c==(255,0,255))})
        source[name] = {key: digest(run/(key+".png")) for key in ("hero","specimens")}
    finer = raw("depth_2x").crop(tuple(2*i for i in BLOCK))
    evidence = {"block_depth_aa":depth_convergence(depth,finer),"block_depth":depth_stats(depth), "portrait_depth":depth_stats(raw("hero_depth")),
                "face_crop_depth":depth_stats(face_crop(raw("hero_depth"))),
                "block_outline_pixels_removed":equivalent_pixels(specimen("outline_loss")),
                "block_self_shadow_pixels":equivalent_pixels(specimen("self_shadow")),
                "block_boundary_pixels":{k:equivalent_pixels(specimen("boundary"),i) for i,k in
                                         enumerate(("quenched","hackly","breccia"))}}
    assert all(evidence[k]["pixels_over_10mm"]>0 for k in ("block_depth","face_crop_depth"))
    assert min(evidence["block_outline_pixels_removed"],evidence["block_self_shadow_pixels"],
               *evidence["block_boundary_pixels"].values())>0
    nonfinite=sum(m["nonfinite"] for m in masks)
    assert nonfinite==0
    native = {kind: json.loads((final/(kind+".json")).read_text()) for kind in ("hero","studio")}
    report=dict(mode="multi_bounce_hdr",render_commits={kind:r["commit"] for kind,r in native.items()},
                shared_gpu=True,path_batches=len(native["hero"]["frames"]["hero"]["path_samples"]),
                analytic_bounds=json.loads((archive/"evidence/lipschitz.json").read_text()),hero_spp=32,hero_camera_time_s=7.31,hero_size=heroes[0].size,
                face_crop=[409,246,969,806],block_crop=BLOCK,base_parts=66,seed=1,
                controls={"v1.2":"7d5cc9f4","study_01":"454a136b","source":str(controls)},
                depth_unit="96 mm × inverse_sRGB(byte / 255); depth is minus the parent field at the carved hit",
                historical_depth="Exact analytical zero from the two undisplaced forms",
                hdr_masks=masks,nonfinite_hdr_pixels=nonfinite,audited_hdr_pixels=sum(m["pixels"] for m in masks),
                geometry=evidence,removal_lipschitz=2.90,source_sha256=source,
                files={p.name:{"size":rgb(p).size,"sha256":digest(p)} for p in (sheet,details)})
    moments = (archive/"evidence/moments.log").read_text().splitlines()
    if moments[-1]!="PASS":
        raise ValueError("The native Continuum moment gate did not pass")
    flat = next(json.loads(line) for line in moments if line.startswith('{"frame": 1,'))
    report["native_moment_gate"] = {"adapter":next(line for line in moments if line.startswith("Adapter ")),
                                  "flat_min_normal_dot":min(flat["projection_dots"]),
                                  "max_donor_wrap_error":flat["max_wrap_error"]}
    witness = archive/"evidence/portrait_witness.json"
    if witness.exists():
        report["direct_portrait_comparison"] = json.loads(witness.read_text())
    (out/"metrics.json").write_text(json.dumps(report,indent=2)+"\n")
    return evidence


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    for p in ("controls","archive","photo"):
        parser.add_argument(p,type=Path)
    args=parser.parse_args()
    print(json.dumps(compose(args.controls,args.archive,args.photo),indent=2))
