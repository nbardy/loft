#!/bin/bash
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
mkdir -p "${1:?pass an external cache directory}"
cd "$1"
rev=994deb4aca3bd455729b4719b3e2ec91d0b83401
digest=480759d7e4723485f9e503bb757d5a3b47a8b21c3e715dfbaa1cc8e5348e738d
archive="OpenRigLogic-$rev.tar.gz"
if [[ ! -f "$archive" ]]; then
  curl -fsSL --retry 3 "https://codeload.github.com/EpicGames/OpenRigLogic/tar.gz/$rev" -o "$archive.part"
  mv "$archive.part" "$archive"
fi
printf '%s  %s\n' "$digest" "$archive" | shasum -a 256 -c -
if [[ ! -d "OpenRigLogic-$rev" ]]; then
  tar xzf "$archive"
fi
# Worktrees are disposable. Reconfigure the CMake cache if its source checkout moved.
set --
if [[ -f build/CMakeCache.txt ]] && ! grep -Fxq "CMAKE_HOME_DIRECTORY:INTERNAL=$here" build/CMakeCache.txt; then
  set -- --fresh
fi
cmake "$@" -G Ninja -S "$here" -B build -DSDK="$PWD/OpenRigLogic-$rev" -DCMAKE_BUILD_TYPE=Release
cmake --build build --parallel "${AGENT_BUILD_CPU_CORES:-2}"
cp "OpenRigLogic-$rev/LICENSE" build/OpenRigLogic.LICENSE
uv run --no-project "$here/verify.py" "$PWD/build"
