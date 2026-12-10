#!/usr/bin/env python3
"""
Pack Emerge 01's 8 verified gold 48 kHz dry audio stems into GPU-ready Loft table JSON
(`DryVoiceBank`, `DryVoiceDescs`, `SpatialConfig`) for `loft-tools av-bake --tables`.

Run with:
  uv run --offline --with numpy python3 scenes/monolith_golem/pack_dry_voices.py
"""
from __future__ import annotations

import argparse
import json
import math
import wave
from pathlib import Path
import numpy as np

SR = 48_000
BLOCK_SAMPLES = 2000        # 48000 Hz / 24 fps
BUS_HZ = 120.0
CROSSOVER_HZ = 480.0        # Caldera 100x72x108 real-SDF FDTD crossover
RING_LEN = 16384            # 0.341 s max delay (~117 m @ 343 m/s)
TOTAL_CLIP_SAMPLES = 408000 # 8.500 s @ 48 kHz
AMBIENT_GAIN = 0.04
WALL_SIGMA = 58.0           # Hard volcanic basalt caldera walls
DRY_BANK_CAP = 524_288      # Must match spatial_caldera_audio(..., dry_bank_samples=524288)
MAX_JSON_BYTES = 8 * 1024 * 1024

REPO_ROOT = Path(__file__).resolve().parents[2]
PRIMARY_LOFT_ROOT = Path("/Users/nicholasbardy/git/loft")

GOLD_STEMS = {
    "volc_gold": "out/tinker_rollouts/audio_failed_to_gold_dpo_pack/audio/gold/volcano_v3_gold.wav",
    "thud_3d": "out/audio_3d_loft/obsidian_heavy_thud_3d.wav",
    "roar_3d": "out/audio_3d_loft/obsidian_cavern_roar_3d.wav",
    "growl_3d": "out/audio_3d_loft/obsidian_lava_growl_3d.wav",
    "snort_3d": "out/audio_3d_loft/obsidian_nostril_grunt_3d.wav",
    "titan_3d": "out/audio_3d_loft/gorilla_titan_3d.wav",
    "chest_3d": "out/audio_3d_loft/gorilla_chest_grunt_3d.wav",
    "volc_3d": "out/audio_3d_loft/volcano_caldera_3d.wav",
}


def resolve_stem_path(rel: str, root_override: Path | None = None) -> Path:
    candidates = []
    if root_override is not None:
        candidates.append(root_override / rel)
    candidates.append(REPO_ROOT / rel)
    candidates.append(PRIMARY_LOFT_ROOT / rel)
    for cand in candidates:
        if cand.is_file():
            return cand
    raise FileNotFoundError(f"Missing gold stem `{rel}` (searched: {[str(c) for c in candidates]})")


def load_wav_mono(path: Path) -> np.ndarray:
    with wave.open(str(path), "rb") as w:
        sr = w.getframerate()
        ch = w.getnchannels()
        sw = w.getsampwidth()
        nf = w.getnframes()
        if sr != SR:
            raise ValueError(f"Expected {SR} Hz WAV, got {sr} Hz in {path}")
        buf = w.readframes(nf)
    if sw == 2:
        raw = np.frombuffer(buf, dtype=np.int16).astype(np.float64) / 32768.0
    elif sw == 3:
        b = np.frombuffer(buf, dtype=np.uint8).reshape(-1, 3)
        v = b[:, 0].astype(np.int32) | (b[:, 1].astype(np.int32) << 8) | (b[:, 2].astype(np.int32) << 16)
        v = np.where(v >= 0x800000, v - 0x1000000, v)
        raw = v.astype(np.float64) / 8388608.0
    elif sw == 4:
        raw = np.frombuffer(buf, dtype=np.int32).astype(np.float64) / 2147483648.0
    else:
        raise ValueError(f"Unsupported sample width {sw} bytes in {path}")
    if ch == 1:
        mono = raw
    else:
        st = raw.reshape(-1, ch)
        # Mid fold for phase-coherent stems; fall back to channel 0 if anti-phase.
        mid = 0.5 * (st[:, 0] + st[:, 1])
        mono = mid if np.sqrt(np.mean(mid ** 2)) >= 0.25 * np.sqrt(np.mean(st[:, 0] ** 2)) else st[:, 0]
    return mono


def one_pole_hp(x: np.ndarray, fc_hz: float) -> np.ndarray:
    rc = 1.0 / (2.0 * math.pi * fc_hz)
    dt = 1.0 / SR
    a = dt / (rc + dt)
    lp = np.empty_like(x)
    s = 0.0
    for i in range(len(x)):
        s += a * (x[i] - s)
        lp[i] = s
    return x - lp


def slice_stem(
    mono: np.ndarray,
    start_s: float,
    dur_s: float,
    fade_in_ms: float = 4.0,
    fade_out_ms: float = 35.0,
) -> np.ndarray:
    i0 = max(0, int(round(start_s * SR)))
    n = max(2, int(round(dur_s * SR)))
    seg = mono[i0:i0 + n].copy()
    if len(seg) < n:
        seg = np.pad(seg, (0, n - len(seg)))
    seg -= float(np.mean(seg))
    fi = min(len(seg) // 2, max(1, int(round(fade_in_ms * 0.001 * SR))))
    fo = min(len(seg) // 2, max(1, int(round(fade_out_ms * 0.001 * SR))))
    if fi > 1:
        seg[:fi] *= 0.5 - 0.5 * np.cos(np.linspace(0.0, math.pi, fi))
    if fo > 1:
        seg[-fo:] *= 0.5 + 0.5 * np.cos(np.linspace(0.0, math.pi, fo))
    return seg


def one_pole_lp(x: np.ndarray, fc_hz: float) -> np.ndarray:
    rc = 1.0 / (2.0 * math.pi * fc_hz)
    dt = 1.0 / SR
    a = dt / (rc + dt)
    lp = np.empty_like(x)
    s = 0.0
    for i in range(len(x)):
        s += a * (x[i] - s)
        lp[i] = s
    return lp


def normalize_dry(seg: np.ndarray, target_peak: float = 0.72) -> np.ndarray:
    # Gentle 9.5 kHz air-absorption LP prevents harsh digital slew spikes across stacked dry voices.
    seg = one_pole_lp(seg - float(np.mean(seg)), 9500.0)
    seg = seg - float(np.mean(seg))
    peak = float(np.max(np.abs(seg))) if seg.size else 0.0
    if peak > 1e-9:
        seg = seg * (min(target_peak, 0.72) / peak)
    return np.clip(seg, -0.78, 0.78)


def pack_emerge_tables(out_path: Path, stem_root: Path | None = None) -> dict:
    stems = {key: load_wav_mono(resolve_stem_path(rel, stem_root)) for key, rel in GOLD_STEMS.items()}

    # Map all 8 verified gold stems onto canonical AudioEvent kinds 1..8 (DryVoiceDescs[kind]):
    #   1 AUDIO_KIND_IMPACT        : obsidian_heavy_thud_3d (rim grab + ground slam)
    #   2 AUDIO_KIND_VOCAL_FRAME   : obsidian_cavern_roar_3d + gorilla_titan_3d (hero roar/growl)
    #   3 AUDIO_KIND_VOLCANO_FRAME : volcano_caldera_3d (continuous magma cauldron bed)
    #   4 AUDIO_KIND_BLADE_CLASH   : volcano_v3_gold HP>680Hz (basalt fracture + pyroclastic crack)
    #   5 AUDIO_KIND_BODY_BLOW     : gorilla_chest_grunt_3d + obsidian_heavy_thud_3d (4 chest pounds)
    #   6 AUDIO_KIND_RAGDOLL_HIT   : obsidian_nostril_grunt_3d (flared-nostril snort + vault launch)
    #   7 AUDIO_KIND_DEBRIS_HIT    : obsidian_lava_growl_3d + volcano_v3_gold (ballistic lava bombs)
    #   8 AUDIO_KIND_BLAST_WAVE    : volcano_v3_gold (Beat 3b rift shockwave + Beat 5b detonation)
    slot_specs = [
        (
            1,
            "AUDIO_KIND_IMPACT (obsidian_heavy_thud_3d)",
            normalize_dry(slice_stem(stems["thud_3d"], 2.82, 0.68, fade_in_ms=3.0, fade_out_ms=45.0), 0.88),
            1.00,
        ),
        (
            2,
            "AUDIO_KIND_VOCAL_FRAME (obsidian_cavern_roar_3d + gorilla_titan_3d)",
            normalize_dry(
                0.65 * slice_stem(stems["roar_3d"], 1.56, 1.50, fade_in_ms=15.0, fade_out_ms=65.0)
                + 0.45 * slice_stem(stems["titan_3d"], 0.34, 1.50, fade_in_ms=15.0, fade_out_ms=65.0),
                0.86,
            ),
            0.95,
        ),
        (
            3,
            "AUDIO_KIND_VOLCANO_FRAME (volcano_caldera_3d)",
            normalize_dry(slice_stem(stems["volc_3d"], 0.14, 1.95, fade_in_ms=18.0, fade_out_ms=80.0), 0.82),
            0.85,
        ),
        (
            4,
            "AUDIO_KIND_BLADE_CLASH (volcano_v3_gold HP crackle)",
            normalize_dry(
                slice_stem(one_pole_hp(stems["volc_gold"], 680.0), 0.11, 0.48, fade_in_ms=3.0, fade_out_ms=45.0),
                0.78,
            ),
            0.75,
        ),
        (
            5,
            "AUDIO_KIND_BODY_BLOW (gorilla_chest_grunt_3d + obsidian_heavy_thud_3d)",
            normalize_dry(
                0.62 * slice_stem(stems["chest_3d"], 1.00, 0.38, fade_in_ms=3.0, fade_out_ms=40.0)
                + 0.58 * slice_stem(stems["thud_3d"], 2.42, 0.38, fade_in_ms=3.0, fade_out_ms=40.0),
                0.88,
            ),
            0.95,
        ),
        (
            6,
            "AUDIO_KIND_RAGDOLL_HIT (obsidian_nostril_grunt_3d)",
            normalize_dry(slice_stem(stems["snort_3d"], 1.58, 0.58, fade_in_ms=8.0, fade_out_ms=55.0), 0.84),
            0.88,
        ),
        (
            7,
            "AUDIO_KIND_DEBRIS_HIT (obsidian_lava_growl_3d + volcano_v3_gold)",
            normalize_dry(
                0.55 * slice_stem(stems["growl_3d"], 0.35, 0.62, fade_in_ms=4.0, fade_out_ms=50.0)
                + 0.55 * slice_stem(stems["volc_gold"], 0.12, 0.62, fade_in_ms=4.0, fade_out_ms=50.0),
                0.84,
            ),
            0.90,
        ),
        (
            8,
            "AUDIO_KIND_BLAST_WAVE (volcano_v3_gold detonation)",
            normalize_dry(slice_stem(stems["volc_gold"], 0.11, 1.95, fade_in_ms=3.0, fade_out_ms=75.0), 0.88),
            1.00,
        ),
    ]

    # 16 DryVoiceDescRow entries: [offset: u32, length: u32, base_rate: f32, gain: f32].
    descs = [[{"u32": 0}, {"u32": 0}, float(SR), 0.0] for _ in range(16)]
    bank_chunks: list[np.ndarray] = []
    cursor = 0
    stats = []

    for kind_idx, label, samples, gain in slot_specs:
        if not np.isfinite(samples).all():
            raise ValueError(f"Non-finite samples in slot {kind_idx} ({label})")
        n = int(len(samples))
        descs[kind_idx] = [{"u32": cursor}, {"u32": n}, float(SR), float(gain)]
        bank_chunks.append(samples)
        peak_db = 20.0 * math.log10(max(float(np.max(np.abs(samples))), 1e-12))
        stats.append({
            "kind": kind_idx,
            "label": label,
            "offset": cursor,
            "length": n,
            "dur_s": round(n / SR, 3),
            "peak_dbfs": round(peak_db, 2),
            "gain": gain,
        })
        cursor += n

    if cursor > DRY_BANK_CAP:
        raise ValueError(f"Packed DryVoiceBank ({cursor} samples) exceeds table capacity ({DRY_BANK_CAP})")

    bank_all = np.concatenate(bank_chunks).astype(np.float32)
    # Round to 5 decimals (SNR > 88 dB, compact JSON <= 8 MB).
    bank_list = [round(float(x), 5) for x in bank_all]

    tables_payload = {
        "SpatialConfig": [
            [
                float(SR),
                float(BLOCK_SAMPLES),
                float(BUS_HZ),
                float(CROSSOVER_HZ),
                float(RING_LEN),
                float(TOTAL_CLIP_SAMPLES),
                float(AMBIENT_GAIN),
                float(WALL_SIGMA),
            ]
        ],
        "DryVoiceDescs": descs,
        "DryVoiceBank": bank_list,
    }

    out_path.parent.mkdir(parents=True, exist_ok=True)
    encoded = json.dumps(tables_payload, separators=(",", ":"), allow_nan=False)
    out_path.write_text(encoded, encoding="utf-8")

    byte_size = out_path.stat().st_size
    if byte_size > MAX_JSON_BYTES:
        raise ValueError(f"{out_path} is {byte_size / (1024 * 1024):.2f} MB, exceeding 8.00 MB limit")

    # Round-trip parse verification.
    parsed = json.loads(out_path.read_text(encoding="utf-8"))
    assert list(parsed.keys()) == ["SpatialConfig", "DryVoiceDescs", "DryVoiceBank"]
    assert len(parsed["SpatialConfig"]) == 1 and len(parsed["SpatialConfig"][0]) == 8
    assert len(parsed["DryVoiceDescs"]) == 16
    assert len(parsed["DryVoiceBank"]) == cursor

    return {
        "out_path": str(out_path),
        "total_samples": cursor,
        "total_dur_s": round(cursor / SR, 3),
        "capacity_samples": DRY_BANK_CAP,
        "json_bytes": byte_size,
        "json_mb": round(byte_size / (1024 * 1024), 3),
        "slots": stats,
    }


def main() -> None:
    parser = argparse.ArgumentParser(description="Pack Emerge 01 dry voice stems + SpatialConfig JSON.")
    parser.add_argument(
        "--out",
        type=Path,
        default=REPO_ROOT / "out/emerge_01_hero/emerge_01_tables.json",
        help="Output table-map JSON path for loft-tools av-bake --tables.",
    )
    parser.add_argument(
        "--stem-root",
        type=Path,
        default=None,
        help="Optional root directory containing out/audio_3d_loft and out/tinker_rollouts.",
    )
    args = parser.parse_args()
    summary = pack_emerge_tables(args.out, args.stem_root)
    print(json.dumps(summary, indent=2))


if __name__ == "__main__":
    main()
