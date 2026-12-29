#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# CPU only. Add --with-scene after generating the Wave 1 runtime tables.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
exec uv run --no-project --offline python tests/heads_wave1_fixtures/gate.py "$@"
