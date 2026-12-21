# Salt Maw

[Art direction](NORTH_STAR.md) · [Study notes](RESEARCH.md) · [Results](../../out/sandworm_atlas/trail.html)

Three tongues around a dark throat. Keep the recessed rows of enamel quiet. Save the brightest light for the sky at the horizon and the wet edge of the high tongue.

## Render in Loft

Use the repository root and the local Loft tools. On this Mac run GPU work through the project lock.

```sh
s=scenes/salt_maw
target/lab/loft check --offline "$s/story.loft"
tools/gpu_lock.sh --gpu-burst --gpu-util 35 --cpu-cores 1 \
  target/lab/loft render "$s/story.loft" --time 3.924 --size 967x995 --out out/maw.webp
```

| Scene | What to change |
| --- | --- |
| [story.loft](story.loft) | The whole performance, including the sand, lighting and print. |
| [main.loft](main.loft) | The clay study. Adjust reach, jaw and roll to compare three-quarter silhouettes. |
| [studio.loft](studio.loft) | Isolate Continuum tissue on a curved sample under studio light. |
| [bed.loft](bed.loft) | Study the two openings, wind and returning grains on their own. |
| [response.loft](response.loft) | Measure the sound of the cavity. |

The [earlier study archive](../../tools/loft-verify/salt_maw/README.md) contains independent measurements, batch recipes and the publisher for the offline HTML collection. Rendering these scenes needs only Loft.
