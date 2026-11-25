"""Generate a round through the compact public API."""
from generate import BALL, OTTER, HERE, write
from final_sources import final_library, final_scene
from masks import append_masks

def generate_candidates(rnd, dry, wet, cases, masks=()):
    folder = HERE/'rounds'/rnd
    folder.mkdir(parents=True,exist_ok=True)
    study=(HERE/'history/r03.loft').read_text()
    (folder/'fur.loft').write_text(final_library(study,dry,wet))
    for stem, label, animal, density, moisture in cases:
        src=final_scene(animal,density,moisture) if density else (OTTER if animal else BALL)
        write(folder,stem,label,src)
    if masks: append_masks(folder,masks)
    return folder
