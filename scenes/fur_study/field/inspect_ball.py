"""Estimate outlines between rounds. The final measurement uses emitted masks."""
import sys
from measure import ROOT, cache, largest, luminance, nd, np, outline, read

for scene in sorted((ROOT / sys.argv[1]).glob('*ball*.loft')):
    path = cache(scene) / 'frame_000.png'
    if not path.exists():
        continue
    rgb = read(path)
    warm = rgb[:,:,0] - rgb[:,:,2]
    background = np.maximum(warm[:,:1], warm[:,-1:])
    mask = warm > np.maximum(background + 1/255, 0.012)
    # Across the five-pixel sky gradient the tan distant horizon can match
    # the darkest fur. Interpolate only where neighbouring rows agree.
    for y in np.flatnonzero(background[:,0] > 0.012):
        mask[y] |= mask[max(0,y-5)] & mask[min(len(mask)-1,y+5)]
    print(scene.stem, round(outline(mask)), largest(mask & (luminance(rgb)>0.8)))
