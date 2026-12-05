#!/usr/bin/env bash
set -euo pipefail

here="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
export PYTHONDONTWRITEBYTECODE=1
export OPENBLAS_NUM_THREADS="${LOFT_AUDIO_QA_BLAS_THREADS:-1}"
export VECLIB_MAXIMUM_THREADS="${LOFT_AUDIO_QA_BLAS_THREADS:-1}"

case "${1:-}" in
    test)
        shift
        exec uv run --script "$here/tests/test_qa_suite.py" "$@"
        ;;
    fit)
        shift
        exec uv run --script "$here/fit_params.py" "$@"
        ;;
    qa)
        shift
        exec uv run --script "$here/qa_gates.py" "$@"
        ;;
    --help|-h|"")
        cat <<'HELP'
Usage
  run_all.sh test [unittest arguments]
  run_all.sh qa --bin /path/to/loft-audio --wav render.wav [QA arguments]
  run_all.sh fit --bin /path/to/loft-audio --voice VOICE --reference recording.wav [fit arguments]
  run_all.sh --bin /path/to/loft-audio --wav render.wav [QA arguments]
The last form runs the tests before QA. WAV-only and binary-only QA are also supported.
HELP
        ;;
    *)
        uv run --script "$here/tests/test_qa_suite.py"
        exec uv run --script "$here/qa_gates.py" "$@"
        ;;
esac
