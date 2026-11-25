"""Generate red-emission coverage scenes beside the selected beauty round."""
from pathlib import Path
import sys

def write_masks(from_round, out, prefix=""):
    out.mkdir(exist_ok=True)
    for file in list(from_round.glob("*.loft")):
        if file.stem.startswith("zmask_"):
            continue
        text = file.read_text()
        if "\nschedule " not in text:
            if out != from_round:
                (out / file.name).write_text(text)
            continue
        text = text.replace("use stdlib::integrators", "use stdlib::materials::bsdf::{emit_lobe}\nuse stdlib::integrators", 1)
        if "ball" in file.stem:
            start = text.index("  material(p, n)")
            end = text.index("\n}",start)
            text = text[:start] + "  material(p, n) = emit_lobe([4.0, 0.0, 0.0])" + text[end:]
        else:
            start = text.index("    let s1 = streak")
            end = text.index("\n  }",start)
            text = text[:start] + "    emit_lobe([4.0, 0.0, 0.0] * (1.0 - step(0.5, nose)))" + text[end:]
        (out / (prefix + file.name)).write_text("# Fur coverage mask for " + file.stem + "\n" + text)


if __name__ == "__main__":
    from_round = Path(sys.argv[1])
    out = Path("masks_" + from_round.name)
    write_masks(from_round, out)
