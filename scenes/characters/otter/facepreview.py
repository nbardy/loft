"""CPU look at the six expressions: translates the generated skull_N of forms.loft to numpy (no GPU).

    uv run --no-project --with numpy --with pillow facepreview.py OUT.png [form] [az]
"""
import re
import sys
import numpy as np
from PIL import Image
import preview as pv
import mkface
import mkforms

src = open("forms.loft").read()
form = int(sys.argv[2]) if len(sys.argv) > 2 else 0
az = float(sys.argv[3]) if len(sys.argv) > 3 else 40.0
i = src.index(f"fn skull_{form}(")
body = src[i:src.index("\n}\n", i)].split("\n")
args = re.match(r"fn skull_\d\(d: rgb, (.*)\) -> f", body[0]).group(1)
names = [a.split(":")[0] for a in args.split(", ")]
code = ["def skull(d, " + ", ".join(names) + "):", "  X, Y, Z = d[..., 0], d[..., 1], d[..., 2]"]
for line in body[1:]:
    line = line.strip()
    if not line:
        continue
    line = re.sub(r"^let (\w+) = ", r"\1 = ", line)
    if line.startswith("qa ="):
        code.append("  qa = np.stack([X, Y, np.abs(Z)], -1)")
        continue
    line = re.sub(r"\bd\.x\b", "X", line)
    line = re.sub(r"\bd\.y\b", "Y", line)
    line = re.sub(r"\bd\.z\b", "Z", line)
    line = re.sub(r"(\[[^\[\]]*\])", lambda m: "np.array(" + m.group(1) + ", np.float32)", line)
    if not line.startswith(("qa =", "cranium", "cheek", "muzzle", "pad", "lobe", "tip", "nostril", "brow", "lid", "corner", "jaw", "mouth", "ear", "skull_all", "head", "nosed", "brows", "lids", "corners", "low")):
        line = "return " + line
    code.append("  " + line)
ns = {"np": np, "el": pv.el, "rbox": pv.rbox, "smin": pv.smin, "smax": pv.smax}
exec("\n".join(code), ns)
skull = ns["skull"]
hd, hl, ky = mkforms.FORMS[form][1:4]
ml = mkforms.FORMS[form][6]
eye_q, eye_r = mkforms.OV.get(form, {}).get("eye", ((0.05 + (0.0838 - 0.05) * ml, 0.0011, 0.0469), 0.0105 * hd))
s = np.array([hd * hl, hd * ky, hd], np.float32)
C5, S5 = 0.9962, 0.0872


def eye_pos(zsign, nod, turn, tilt):
    q = np.array([eye_q[0], eye_q[1], eye_q[2] * zsign])
    h = np.array([C5 * q[0] - S5 * q[1], S5 * q[0] + C5 * q[1], q[2]]) * s
    return pv.hturn(h, nod, turn, tilt)


res = 0.0022
ax = np.arange(-0.13, 0.13, res, dtype=np.float32)
U, W, Vv = np.meshgrid(ax, ax, ax, indexing="ij")
a = np.radians(az)
right = np.array([np.cos(a), 0, -np.sin(a)], np.float32)
cam = np.array([np.sin(a), 0, np.cos(a)], np.float32)
up = np.array([0, 1, 0], np.float32)
P = U[..., None] * right + Vv[..., None] * up + W[..., None] * cam
tiles = []
base_nod, base_turn, base_tilt = 0.3, 0.15, 0.08
for e in range(6):
    f = {k: float(np.interp(e, range(6), [p[j] for p in mkface.P])) for j, k in enumerate(mkface.CH)}
    nod, turn, tilt = base_nod + f["dn"], base_turn + f["dt"], base_tilt + f["dl"]
    fw, upv, rt = pv.hturn([1, 0, 0], nod, turn, tilt), pv.hturn([0, 1, 0], nod, turn, tilt), pv.hturn([0, 0, 1], nod, turn, tilt)
    d = np.stack([P @ fw, P @ upv, P @ rt], -1)
    sd = skull(d, f["bl"], f["br"], f["tl"], f["tr"], f["ll"], f["lr"], f["kl"], f["kr"], f["jw"], f["pf"], f["er"])
    esd = None
    for zs in (1, -1):
        ep = eye_pos(zs, nod, turn, tilt)
        e1 = pv.length(P - ep) - eye_r
        esd = e1 if esd is None else np.minimum(esd, e1)
    def depth(sdf):
        occ = sdf < 0
        return np.where(occ.any(1), occ.shape[1] - 1 - np.argmax(occ[:, ::-1], axis=1), -1)
    fh, fe = depth(sd), depth(esd)
    first = np.maximum(fh, fe)
    mask = first >= 0
    z = np.where(mask, first.astype(np.float32), 0)
    gy, gx = np.gradient(z)
    shade = np.clip(0.62 - 0.30 * gx + 0.30 * gy, 0.08, 1.0)
    shade = np.where((fe >= fh) & (fe >= 0), 0.0, shade)   # eyes in black
    img = np.where(mask, shade, 0.93).T[::-1]
    tiles.append(Image.fromarray((img * 255).astype(np.uint8)).resize((320, 320)))
sheet = Image.new("L", (960, 640), 255)
for k, t in enumerate(tiles):
    sheet.paste(t, ((k % 3) * 320, (k // 3) * 320))
sheet.save(sys.argv[1])
