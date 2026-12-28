"""Expose the new negative from the previous camera, without changing its clock.

Run inside a shared GPU slot. The original negative is left intact.
"""
from pathlib import Path
import argparse
import json

from negative import SCENE, expose, warm

cli = argparse.ArgumentParser(description=__doc__)
cli.add_argument("folder", type=Path)
cli.add_argument("previous", type=Path, help="The previous frames directory")
args = cli.parse_args()
output = args.folder.resolve() / "matched"
output.mkdir(exist_ok=True)
plan = json.loads((args.previous/"plan.json").read_text())
current = json.loads((args.folder/"frames/plan.json").read_text())
plan.update(live=current["live"], title=current["title"])
receipt = output/"plan.json"
if receipt.exists() and json.loads(receipt.read_text()) != plan:
    raise ValueError("Camera or lighting settings changed. Use a new output folder.")
receipt.write_text(json.dumps(plan, indent=2)+"\n")
with warm(output, SCENE, plan["size"]) as port:
    for shot, indices in zip(plan["shots"], ([18, 22, 26, 53], [0, 64, 165]), strict=True):
        for i in indices:
            expose(port, output, plan["live"], shot, i, plan["size"], shot["samples"], True)
