#!/usr/bin/env bash
# Run under the CPU simulation reservation after checking the small
# proofs. Only a complete set can replace the public edition.
set -euo pipefail
cd "$(dirname "$0")/../../.."
export OUT="${OUT:-$PWD/out/sandworm_atlas}" MAGICK_THREAD_LIMIT=1
src="$OUT/tmp/pdfs"
pdf="$src/Salt-Maw.pdf"
test -s "$src/book.json"
stamp="$(shasum -a 256 "$pdf" "$src/book.json" | shasum -a 256 | cut -c1-16)"
mkdir -p "$OUT/output/pdf" "$OUT/book/$stamp"
cd "$OUT/book/$stamp"
for n in $(seq 1 16); do
    id="$(printf '%02d' "$n")"
    if [[ -s $id.webp && -s $id-page.webp && -s $id-mini.webp ]]; then continue; fi
    printf 'Page %s\n' "$id"
    # Write all three scales separately from the lossless print.
    pdftoppm -f "$n" -l "$n" -scale-to 4320 -singlefile "$pdf" |
      magick -limit thread 1 ppm:- -quality 95 \
        \( +clone -resize 1536x1024 -write "$id-page.next.webp" +delete \) \
        \( +clone -resize 252x168 -write "$id-mini.next.webp" +delete \) \
        "$id.next.webp"
    for size in '' '-page' '-mini'; do
        mv "$id$size.next.webp" "$id$size.webp"
    done
done
for size in '' '-page' '-mini'; do
    case "$size" in
        '') dims=4320x2880 ;;
        -page) dims=1536x1024 ;;
        -mini) dims=252x168 ;;
    esac
    spec="$(magick identify -ping -format '%wx%h\n' ??"$size".webp | sort -u)"
    [[ "$spec" == "$dims" ]] || { echo "Mismatched book pages $spec" >&2; exit 1; }
done
cp "$src/book.json" index.json
cp "$pdf" "$OUT/output/pdf/Salt-Maw.next.pdf"
mv "$OUT/output/pdf/Salt-Maw.next.pdf" "$OUT/output/pdf/Salt-Maw.pdf"
printf '%s\n' "$stamp" > ../edition.next
mv ../edition.next ../edition.txt
printf 'Complete    %s\n' "$stamp"
