#!/usr/bin/env bash
set -euo pipefail

# Assemble and deploy the static Loft Studies & WebGPU site to the `gh-pages` branch.
# Builds in a temporary directory so your active checkout stays untouched.
#
# Usage:
#   scripts/deploy_pages.sh [--sync-out] [--dry-run]

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SYNC_OUT=0
DRY_RUN=0

for arg in "$@"; do
  case "$arg" in
    --sync-out) SYNC_OUT=1 ;;
    --dry-run)  DRY_RUN=1 ;;
    -h|--help)
      sed -n '3,9p' "$0"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 2
      ;;
  esac
done

cd "$ROOT"

if [[ "$SYNC_OUT" -eq 1 ]]; then
  echo "Syncing standalone studies from out/ into site/studies/..."
  mkdir -p site/studies
  [[ -f out/sandworm_atlas/Salt-Maw.html ]] && cp out/sandworm_atlas/Salt-Maw.html site/studies/salt-maw.html
  [[ -f out/optics_library_aaa/index.html ]] && cp out/optics_library_aaa/index.html site/studies/optics-aaa.html
  if [[ -d out/fired_hearth/rhino_anatomy/Fired-Hearth ]]; then
    rm -rf site/studies/fired-hearth
    cp -R out/fired_hearth/rhino_anatomy/Fired-Hearth site/studies/fired-hearth
  fi
fi

# Verify every relative link and image in site/index.html before publishing.
python3 - <<'PY'
import re
from pathlib import Path

html = Path("site/index.html").read_text()
refs = re.findall(r'(?:src|href)="([^"]+)"', html)
missing = []
checked = 0
for r in refs:
    if r.startswith("http") or r.startswith("#"):
        continue
    clean = r.split("#")[0].split("?")[0]
    if not any(c.exists() for c in (Path("site") / clean, Path(clean))):
        missing.append(r)
    else:
        checked += 1
if missing:
    raise SystemExit(f"Missing site/index.html references: {missing}")
print(f"Verified {checked} relative links and images in site/index.html.")
PY

TMP_DIR="$(mktemp -d /tmp/loft-gh-pages.XXXXXX)"
trap 'rm -rf "$TMP_DIR"' EXIT

touch "$TMP_DIR/.nojekyll"
cp -R site/. "$TMP_DIR/"
mkdir -p "$TMP_DIR/design_docs" "$TMP_DIR/docs"
cp -R design_docs/screen_studies "$TMP_DIR/design_docs/screen_studies"
cp -R design_docs/crystal_palace "$TMP_DIR/design_docs/crystal_palace"
cp -R docs/. "$TMP_DIR/docs/"

SITE_SIZE="$(du -sh "$TMP_DIR" | awk '{print $1}')"
echo "Assembled Pages site: $SITE_SIZE"

if [[ "$DRY_RUN" -eq 1 ]]; then
  echo "Dry run complete (nothing committed or pushed)."
  exit 0
fi

REMOTE_URL="$(git remote get-url origin)"
SOURCE_SHA="$(git rev-parse --short HEAD)"
(
  cd "$TMP_DIR"
  git init -q -b gh-pages
  git remote add origin "$REMOTE_URL"
  git add -A
  git commit -q -m "Deploy Loft GitHub Pages from ${SOURCE_SHA}"
  git push -f origin gh-pages
)

if command -v gh >/dev/null 2>&1; then
  gh api -X PUT repos/nbardy/loft/pages -f build_type=legacy -f 'source[branch]=gh-pages' -f 'source[path]=/' >/dev/null 2>&1 || true
  gh api -X POST repos/nbardy/loft/pages/builds >/dev/null 2>&1 || true
fi

echo "Deployed to https://nbardy.github.io/loft/ (from ${SOURCE_SHA})"
