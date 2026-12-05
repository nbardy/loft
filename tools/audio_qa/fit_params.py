# /// script
# requires-python = ">=3.11"
# dependencies = ["numpy>=1.26", "scipy>=1.13", "matplotlib>=3.8", "pillow>=10"]
# ///
"""Fit only the bounded physical scalars listed by loft-audio dump-params."""

import argparse
from concurrent.futures import ThreadPoolExecutor
from dataclasses import dataclass
import json
from pathlib import Path
import subprocess
from tempfile import TemporaryDirectory

import numpy as np
from scipy.io.wavfile import WavFileWarning

from qa_gates import binary_json, number, write_json
from spectral_metrics import (
    Audio, REFERENCE_DIR, REFERENCE_FILES, comparison_sheet, decode_wav, features,
    media_command, spectral_loss,
)


@dataclass(frozen=True)
class ContinuousParameter:
    name: str
    lo: float
    hi: float
    initial: float

    @property
    def free(self):
        return self.lo < self.hi

    @property
    def starting_coordinate(self):
        return (self.initial - self.lo) / (self.hi - self.lo)

    def at(self, coordinate):
        return float(np.clip(self.lo + coordinate * (self.hi - self.lo), self.lo, self.hi))


@dataclass(frozen=True)
class DiscreteParameter:
    name: str
    lo: float
    hi: float
    initial: float
    choices: tuple

    @property
    def free(self):
        return len(self.choices) > 1

    @property
    def starting_coordinate(self):
        return (self.choices.index(self.initial) + 0.5) / len(self.choices)

    def at(self, coordinate):
        return self.choices[min(int(coordinate * len(self.choices)), len(self.choices) - 1)]


def parameter_bounds(data):
    """Read params as a name-keyed object or as descriptors with explicit names."""
    entries = data["params"]
    if isinstance(entries, dict):
        entries = [{"name": name, **descriptor} for name, descriptor in entries.items()]
        if [entry["name"] for entry in entries] != list(data["params"]):
            raise ValueError("parameter descriptor names must match their keys")
    if not isinstance(entries, list) or not entries:
        raise ValueError("dump-params returned no bounded physical parameters")
    parameters = []
    seen = set()
    for entry in entries:
        name = entry["name"]
        if not isinstance(name, str) or not name.strip() or name in seen:
            raise ValueError(f"invalid or duplicate parameter name {name!r}")
        bounds = entry["bounds"] if "bounds" in entry else (entry["lo"], entry["hi"])
        lo, hi = map(number, bounds)
        width = number(hi - lo)
        initial = number(entry.get("default", entry.get("value", lo + width / 2)))
        if not lo <= initial <= hi:
            raise ValueError(f"{name} has invalid bounds or default")
        if "choices" in entry:
            choices = tuple(sorted({number(value) for value in entry["choices"]}))
            if initial not in choices or any(not lo <= value <= hi for value in choices):
                raise ValueError(f"{name} has invalid physical choices or default")
            parameters.append(DiscreteParameter(name, lo, hi, initial, choices))
        else:
            parameters.append(ContinuousParameter(name, lo, hi, initial))
        seen.add(name)
    return parameters


def optimize(parameters, objective, *, generations, population, workers, seed):
    """Differential evolution on the unit box with deterministic batch selection."""
    if population < 4 or generations < 0 or workers < 1 or not parameters:
        raise ValueError("need at least four population slots, one worker and bounded parameters")
    rng = np.random.default_rng(seed)
    free = [param for param in parameters if param.free]
    defaults = {param.name: param.initial for param in parameters}

    def physical(vector):
        return defaults | {param.name: param.at(coordinate) for param, coordinate in zip(free, vector)}

    def evaluate(params):
        try:
            loss = objective(params)
            number(loss["total"])
            return {"params": params, "loss": loss}
        except (OSError, ValueError, WavFileWarning, subprocess.TimeoutExpired) as exc:
            return {"params": params, "error": str(exc)}

    def score(result):
        return result["loss"]["total"] if "loss" in result else np.inf

    if not free:
        result = evaluate(defaults)
        return result, [{"generation": 0, "best_total": score(result) if "loss" in result else None,
                         "trials": [result], "accepted": [0] if "loss" in result else []}]

    size = population
    vectors = rng.random((size, len(free)))
    vectors[0] = [param.starting_coordinate for param in free]
    history = []
    with ThreadPoolExecutor(max_workers=workers) as executor:
        results = list(executor.map(evaluate, [defaults] + [physical(row) for row in vectors[1:]]))
        best = min(results, key=score)
        history.append({"generation": 0, "best_total": score(best) if "loss" in best else None,
                        "trials": results.copy(), "accepted": [i for i, item in enumerate(results) if "loss" in item]})
        for generation in range(1, generations + 1):
            proposals = []
            for index, parent in enumerate(vectors):
                donors = rng.choice(np.delete(np.arange(size), index), 3, replace=False)
                base, plus, minus = vectors[donors]
                mutant = np.clip(base + 0.8 * (plus - minus), 0, 1)
                crossover = rng.random(len(free)) < 0.7
                crossover[rng.integers(len(free))] = True
                proposals.append(np.where(crossover, mutant, parent))
            trials = list(executor.map(evaluate, map(physical, proposals)))
            accepted = []
            for index, trial in enumerate(trials):
                if score(trial) < score(results[index]):
                    vectors[index] = proposals[index]
                    results[index] = trial
                    accepted.append(index)
            best = min(results, key=score)
            history.append({"generation": generation, "best_total": score(best) if "loss" in best else None,
                            "trials": trials, "accepted": accepted})
    return best, history


def render(binary, voice, params, timeout):
    with TemporaryDirectory(prefix="loft-fit-") as tmp:
        output = Path(tmp) / "candidate.wav"
        media_command(
            str(binary), "render", "--voice", voice, "--params-json", json.dumps(params, allow_nan=False),
            "--out", str(output), timeout=timeout,
        )
        audio = decode_wav(output)
        if not np.isfinite(audio.samples).all() or not np.any(audio.samples):
            raise ValueError("renderer returned silence or nonfinite samples")
        return audio


def reference_audio(path, start, duration):
    reference = decode_wav(path)
    begin = round(start * reference.rate)
    end = len(reference.samples) if duration is None else begin + round(duration * reference.rate)
    if not 0 <= begin < end <= len(reference.samples):
        raise ValueError("reference excerpt must be within the file")
    samples = reference.samples[begin:end]
    if not np.isfinite(samples).all() or not np.any(samples):
        raise ValueError("reference excerpt is silent or contains nonfinite samples")
    return Audio(reference.rate, samples)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bin", required=True, type=Path)
    parser.add_argument("--voice", required=True)
    parser.add_argument("--reference", required=True, type=Path, help="WAV path or a filename in the gorilla study")
    parser.add_argument("--reference-start", type=float, default=0.0, help="target excerpt start in seconds")
    parser.add_argument("--reference-seconds", type=float, help="target excerpt length in seconds")
    parser.add_argument("--generations", default=12, type=int)
    parser.add_argument("--population", default=12, type=int)
    parser.add_argument("--workers", default=2, type=int)
    parser.add_argument("--seed", default=42, type=int)
    parser.add_argument("--timeout", default=120, type=float, help="per-render timeout in seconds")
    parser.add_argument("--out", default=Path("out/audio_qa/fit"), type=Path)
    args = parser.parse_args(argv)
    if (args.population < 4 or args.workers < 1 or args.generations < 0 or args.seed < 0
            or not np.isfinite(args.timeout) or args.timeout <= 0
            or not np.isfinite(args.reference_start)
            or (args.reference_seconds is not None and not np.isfinite(args.reference_seconds))):
        parser.error("invalid optimizer budget, seed, timeout or excerpt")
    binary = args.bin.resolve()
    path = args.reference
    if str(path) in REFERENCE_FILES and not path.is_file():
        path = REFERENCE_DIR / path
    try:
        parameters = parameter_bounds(binary_json(binary, "dump-params", "--voice", args.voice, timeout=args.timeout))
        reference = reference_audio(path, args.reference_start, args.reference_seconds)
        target = features(reference)
    except (OSError, ValueError, KeyError, TypeError, WavFileWarning, subprocess.TimeoutExpired) as exc:
        parser.error(str(exc))

    def objective(params):
        return spectral_loss(features(render(binary, args.voice, params, args.timeout)), target)

    args.out.mkdir(parents=True, exist_ok=True)
    best, history = optimize(parameters, objective, generations=args.generations, population=args.population,
                             workers=args.workers, seed=args.seed)
    report = {
        "voice": args.voice, "reference": str(path.resolve()), "reference_start_s": args.reference_start,
        "reference_seconds": args.reference_seconds, "reference_roughness": target.roughness,
        "bounds": {param.name: [param.lo, param.hi] for param in parameters}, "seed": args.seed,
        "generations": history,
    }
    history_path = args.out / "fit_history.json"
    if "loss" not in best:
        write_json(history_path, dict(report, status="no_successful_render"))
        print(f"No usable render. See {history_path}")
        return 1

    try:
        fitted = render(binary, args.voice, best["params"], args.timeout)
        reproduced = spectral_loss(features(fitted), target)
        if not np.isclose(reproduced["total"], best["loss"]["total"], rtol=1e-6, atol=1e-9):
            raise ValueError(f"best render did not reproduce the selected loss: {reproduced['total']}")
        comparison_sheet(args.out / "fitted_vs_real_ref.webp", [("Fitted render", fitted), ("Field recording", reference)])
        write_json(args.out / "best_params.json", best["params"])
    except (OSError, ValueError, WavFileWarning, subprocess.TimeoutExpired) as exc:
        write_json(history_path, dict(report, status="best_render_failed", error=str(exc)))
        return 1
    write_json(history_path, dict(report, status="complete", best=best))
    print(f"Best loss {best['loss']['total']:.6f}. See {history_path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
