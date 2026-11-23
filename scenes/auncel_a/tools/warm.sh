#!/bin/sh
# Warm the bound-derivation cache (CPU only, no GPU lock) for each "act view look rows" combination given.
# The derivation is keyed by the kind source with params folded in, so each new combination costs ~25 s once.
L=${LOFT:-$HOME/git/_wt/loft-bin/loft-c3660843-auncel}
cd "$(dirname "$0")/.."
start=$(date +%s)
echo "$@" | tr ',' '\n' | xargs -P 4 -I{} sh -c 'set -- {}; '"$L"' check main.loft --set act=$1 --set view=$2 --set look=$3 --set rows=$4 >/dev/null 2>&1 || echo "check failed: {}"'
echo "warm: $(( $(date +%s) - start )) s"
