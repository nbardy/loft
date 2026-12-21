#!/bin/bash
set -eu
cd "$(dirname "$0")/../../out/astra63_eval/rhino_v9_best"
magick \( front.png hero.png profile.png +append \) \( rear.png right.png back.png +append \) -append -quality 95 turnaround.webp
magick montage face.png mud.png foot.png drum.png tack.png ear.png -tile 2x3 -geometry +0+0 v9_crops.png
magick hero.png time1.png time2.png +append -quality 95 motion.webp
label() {
  magick "$1" -background '#1d2226' -gravity north -splice 0x74 -font '/System/Library/Fonts/Supplemental/Arial Bold.ttf' -fill '#f4e5cf' -pointsize 29 -gravity northwest -annotate +32+19 "$2" miff:-
}
{
  label ../zeroshot_arm3_anything/hero.png "01    Blender + Cycles    /    Arm 3"
  label ../zeroshot_arm2_hybrid/hero_t0.png "02    v8 Hybrid"
  label ../zeroshot_arm1_photoreal/hero.png "03    Standalone Photoreal    /    Arm 1"
  label hero.png "04    v9 Best Unified Master"
} | magick miff:- +append v9_grand_comparison.png
magick far.png -crop 320x180+461+244 +repage -sample 400% zoom.png
{
  label macro.png "01    Macro     /     1.8 m"
  label middle.png "02    Hero     /     5.0 m"
  label far.png "03    Distance     /     14.0 m"
  label zoom.png "04    Distance detail     /     4× pixel enlargement"
} | magick montage miff:- -tile 2x2 -geometry +0+0 distance_aa_study.png
