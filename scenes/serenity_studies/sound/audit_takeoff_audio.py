#!/usr/bin/env python3
"""Physical acoustics QA, matched spectrograms, and interactive audition HTML
for Serenity's rocket takeoff blast study (audio-sound-direction + volcanic-acoustics)."""
import json
import math
import os
import sys
import wave
from pathlib import Path

import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt
import numpy as np
from scipy import signal


def read_wav16(path: Path):
    with wave.open(str(path), "rb") as wf:
        ch = wf.getnchannels()
        sr = wf.getframerate()
        n = wf.getnframes()
        raw = np.frombuffer(wf.readframes(n), dtype=np.int16).astype(np.float64) / 32768.0
    data = raw.reshape(-1, ch)
    if ch == 1:
        data = np.repeat(data, 2, axis=1)
    return sr, data[:, 0], data[:, 1]


def true_peak_4x(x: np.ndarray) -> float:
    up = signal.resample_poly(x, 4, 1)
    return float(np.max(np.abs(up)))


def flat_top_runs(x: np.ndarray, thresh: float = 0.975) -> int:
    hi = np.abs(x) >= thresh
    runs = 0
    cur = 0
    prev_sign = 0
    for i in range(len(x)):
        if hi[i]:
            sgn = 1 if x[i] >= 0 else -1
            if sgn == prev_sign:
                cur += 1
            else:
                if cur >= 3:
                    runs += 1
                cur = 1
                prev_sign = sgn
        else:
            if cur >= 3:
                runs += 1
            cur = 0
            prev_sign = 0
    if cur >= 3:
        runs += 1
    return runs


def band_shares(sr: int, L: np.ndarray, R: np.ndarray):
    n = len(L)
    win = np.hanning(n)
    fl = np.fft.rfft(L * win)
    fr = np.fft.rfft(R * win)
    p = (np.abs(fl) ** 2 + np.abs(fr) ** 2)
    freqs = np.fft.rfftfreq(n, 1.0 / sr)
    tot = float(np.sum(p)) + 1e-30

    def share(lo, hi):
        m = (freqs >= lo) & (freqs < hi)
        return 100.0 * float(np.sum(p[m])) / tot

    return {
        "sub_20_120": round(share(20, 120), 1),
        "low_120_400": round(share(120, 400), 1),
        "mid_400_1800": round(share(400, 1800), 1),
        "crackle_1800_8000": round(share(1800, 8000), 1),
        "above_8k": round(share(8000, sr / 2), 1),
    }


def analyze_stem(path: Path):
    sr, L, R = read_wav16(path)
    tp = max(true_peak_4x(L), true_peak_4x(R))
    tp_db = 20.0 * math.log10(max(tp, 1e-12))
    dc = max(abs(float(np.mean(L))), abs(float(np.mean(R))))
    flats = flat_top_runs(L) + flat_top_runs(R)
    nans = int(np.sum(~np.isfinite(L)) + np.sum(~np.isfinite(R)))
    # Active blast window: 0.20..2.80 s inside the 5 s takeoff stem (= 13.0..15.6 s in film)
    a, b = int(0.20 * sr), int(2.80 * sr)
    La, Ra = L[a:b], R[a:b]
    rms_act = math.sqrt(0.5 * float(np.mean(La ** 2 + Ra ** 2)) + 1e-30)
    pk_act = float(max(np.max(np.abs(La)), np.max(np.abs(Ra))))
    crest_act = 20.0 * math.log10(max(pk_act, 1e-12) / rms_act)
    corr = float(np.corrcoef(La, Ra)[0, 1])
    # Pressure skewness on high-passed (>150 Hz) active blast: real rocket crackle has S > 0.3
    sos = signal.butter(2, 150, btype="highpass", fs=sr, output="sos")
    hp = signal.sosfilt(sos, 0.5 * (La + Ra))
    mu = float(np.mean(hp))
    sd = float(np.std(hp)) + 1e-12
    skew = float(np.mean(((hp - mu) / sd) ** 3))
    bands = band_shares(sr, La, Ra)
    return {
        "true_peak_lin": round(tp, 4),
        "true_peak_dbtp": round(tp_db, 2),
        "dc_max": round(dc, 6),
        "flat_tops": flats,
        "nans": nans,
        "active_crest_db": round(crest_act, 2),
        "lr_corr": round(corr, 3),
        "crackle_skew": round(skew, 3),
        "bands": bands,
        "pass": (
            nans == 0
            and flats == 0
            and tp <= 0.92
            and dc < 0.002
            and 7.0 <= crest_act <= 16.5
            and corr >= 0.2
        ),
    }


def make_spectrograms(out_dir: Path, rows: list):
    fig, axes = plt.subplots(len(rows), 1, figsize=(12, 2.55 * len(rows)), sharex=True, dpi=140)
    if len(rows) == 1:
        axes = [axes]
    fig.patch.set_facecolor("#0c0f14")
    for ax, (title, wav_path) in zip(axes, rows):
        sr, L, R = read_wav16(wav_path)
        mono = 0.5 * (L + R)
        f, t, Sxx = signal.spectrogram(mono, fs=sr, nperseg=2048, noverlap=1536, window="hann")
        Sdb = 10.0 * np.log10(Sxx + 1e-13)
        im = ax.pcolormesh(t, f, Sdb, shading="auto", cmap="inferno", vmin=-95, vmax=-20)
        ax.set_yscale("symlog", linthresh=60)
        ax.set_ylim(20, 12000)
        ax.set_yticks([30, 60, 120, 300, 1000, 3000, 8000])
        ax.get_yaxis().set_major_formatter(matplotlib.ticker.ScalarFormatter())
        ax.set_ylabel("Hz", color="#cfd8e3", fontsize=9)
        ax.set_title(title, color="#f2f6fb", fontsize=10.5, loc="left", pad=4)
        ax.set_facecolor("#0c0f14")
        ax.tick_params(colors="#9fb0c3", labelsize=8)
        for sp in ax.spines.values():
            sp.set_color("#253041")
    axes[-1].set_xlabel("Time in 5 s takeoff window (ignition at 0.20 s = film 13.00 s)", color="#cfd8e3", fontsize=9.5)
    plt.tight_layout()
    spec_path = out_dir / "spectrograms.png"
    fig.savefig(spec_path, facecolor=fig.get_facecolor())
    plt.close(fig)
    return spec_path


def write_html(out_dir: Path, variants: list, metrics: dict):
    cards = []
    for v in variants:
        m = metrics[v["id"]]
        b = m["bands"]
        badge = "CONTROL" if v["id"] == "before-whirr" else ("QA PASS" if m["pass"] else "CHECK")
        bcls = "ctrl" if v["id"] == "before-whirr" else ("pass" if m["pass"] else "warn")
        cards.append(f"""
        <article class="card {'hero' if v['id']=='rocket-saturn' else ''}">
          <div class="head">
            <div>
              <h2>{v['label']}</h2>
              <p class="sub">{v['what']}</p>
            </div>
            <span class="badge {bcls}">{badge}</span>
          </div>
          <video controls playsinline preload="metadata" src="{v['mp4']}"></video>
          <div class="aud-row">
            <label>5 s Takeoff Blast (12.8–17.8 s)</label>
            <audio class="sync-stem" controls preload="metadata" src="{v['stemWav']}"></audio>
          </div>
          <div class="aud-row">
            <label>Full 18 s Film (Hand-over + Takeoff) <button class="jump" data-t="12.2">Jump to 12.2 s ▸</button></label>
            <audio class="sync-full" controls preload="metadata" src="{v['fullWav']}"></audio>
          </div>
          <div class="metrics">
            <span><b>True Peak</b> {m['true_peak_dbtp']} dBTP</span>
            <span><b>Crest</b> {m['active_crest_db']} dB</span>
            <span><b>L/R Corr</b> {m['lr_corr']}</span>
            <span><b>Crackle Skew</b> {m['crackle_skew']}</span>
            <span><b>20–120 Hz</b> {b['sub_20_120']}%</span>
            <span><b>120–400 Hz</b> {b['low_120_400']}%</span>
            <span><b>0.4–1.8 kHz</b> {b['mid_400_1800']}%</span>
            <span><b>1.8–8 kHz</b> {b['crackle_1800_8000']}%</span>
          </div>
        </article>""")

    html = f"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<title>Serenity Takeoff Rocket Blast — Audio Audition</title>
<style>
  body {{ margin:0; font:14px/1.45 -apple-system,BlinkMacSystemFont,Segoe UI,sans-serif; background:#0b0e14; color:#e6edf5; }}
  main {{ max-width:1280px; margin:0 auto; padding:24px 20px 56px; }}
  h1 {{ margin:0 0 6px; font-size:24px; letter-spacing:-.02em; }}
  .lead {{ color:#9fb0c3; margin:0 0 22px; max-width:860px; }}
  .grid {{ display:grid; grid-template-columns:repeat(auto-fit,minmax(540px,1fr)); gap:18px; }}
  .card {{ background:#121722; border:1px solid #222c3c; border-radius:12px; padding:16px; display:flex; flex-direction:column; gap:12px; }}
  .card.hero {{ border-color:#f0a44b; box-shadow:0 0 0 1px rgba(240,164,75,.28); }}
  .head {{ display:flex; justify-content:space-between; align-items:flex-start; gap:12px; }}
  h2 {{ margin:0; font-size:17px; }}
  .sub {{ margin:3px 0 0; color:#93a4b8; font-size:13px; }}
  .badge {{ font:600 11px/1 ui-monospace,monospace; padding:5px 8px; border-radius:6px; white-space:nowrap; }}
  .badge.pass {{ background:#133322; color:#6ce6a0; border:1px solid #225c3d; }}
  .badge.ctrl {{ background:#2b1f22; color:#f2a3a3; border:1px solid #59333a; }}
  .badge.warn {{ background:#362912; color:#f5c56b; border:1px solid #694e1c; }}
  video {{ width:100%; border-radius:8px; background:#000; }}
  .aud-row {{ display:flex; flex-direction:column; gap:4px; }}
  .aud-row label {{ font-size:12px; color:#a9b8ca; display:flex; justify-content:space-between; align-items:center; }}
  audio {{ width:100%; height:34px; }}
  button.jump {{ background:#1e293b; color:#ffd08a; border:1px solid #334155; border-radius:5px; padding:2px 8px; cursor:pointer; font-size:11px; }}
  button.jump:hover {{ background:#29374f; }}
  .metrics {{ display:grid; grid-template-columns:repeat(4,1fr); gap:6px; font:11px/1.3 ui-monospace,monospace; background:#0d1119; padding:8px 10px; border-radius:8px; border:1px solid #1d2636; }}
  .metrics b {{ display:block; color:#7e92a8; font-weight:500; }}
  .spec {{ margin-top:26px; background:#121722; border:1px solid #222c3c; border-radius:12px; padding:16px; }}
  .spec img {{ width:100%; border-radius:8px; display:block; }}
</style>
</head>
<body>
<main>
  <h1>Serenity Takeoff Rocket Blast — Synced Picture &amp; Audio Audition</h1>
  <p class="lead">Compare the old <code>film.js</code> FM whirr + sine chord against three physical aerospace-acoustics takeoffs (Friedlander N-wave shock front + Ffowcs-Williams positive-skewed supersonic Mach-wave crackle + broadband sub-bass thunder) muxed directly onto <code>jet-final-volumetric.mp4</code> (ignition at 0.20 s) and spliced cleanly after the 0–12.78 s Hand-over opening.</p>
  <section class="grid">{''.join(cards)}</section>
  <section class="spec">
    <h2 style="margin-bottom:10px">Matched Time-Frequency Spectrograms (Notice Zero Horizontal Synth/Buzz Lines on New Takes)</h2>
    <img src="spectrograms.png" alt="Matched takeoff spectrograms">
  </section>
</main>
<script>
  let playing = null;
  document.querySelectorAll('audio,video').forEach(el => {{
    el.addEventListener('play', () => {{
      if (playing && playing !== el) {{
        if (playing.className && playing.className === el.className && !playing.ended) {{
          try {{ el.currentTime = playing.currentTime; }} catch {{}}
        }}
        playing.pause();
      }}
      playing = el;
    }});
  }});
  document.querySelectorAll('button.jump').forEach(btn => {{
    btn.onclick = () => {{
      const aud = btn.closest('.aud-row').querySelector('audio');
      aud.currentTime = parseFloat(btn.dataset.t);
      aud.play();
    }};
  }});
</script>
</body>
</html>"""
    (out_dir / "index.html").write_text(html, encoding="utf-8")


def main():
    manifest = json.loads(Path(sys.argv[1]).read_text())
    out_dir = Path(manifest["outDir"])
    variants = manifest["variants"]
    metrics = {}
    spec_rows = []
    for v in variants:
        stem_path = out_dir / v["stemWav"]
        m = analyze_stem(stem_path)
        metrics[v["id"]] = m
        spec_rows.append((f"{v['label']} — 20–120 Hz: {m['bands']['sub_20_120']}% | 1.8–8 kHz: {m['bands']['crackle_1800_8000']}% | Skew: {m['crackle_skew']} | Crest: {m['active_crest_db']} dB", stem_path))
        print(f"QA {v['id']:22s}: pass={m['pass']} TP={m['true_peak_dbtp']}dBTP crest={m['active_crest_db']}dB corr={m['lr_corr']} skew={m['crackle_skew']} bands={m['bands']}")

    make_spectrograms(out_dir, spec_rows)
    write_html(out_dir, variants, metrics)
    (out_dir / "qa.json").write_text(json.dumps(metrics, indent=2), encoding="utf-8")
    print(f"Wrote {out_dir / 'index.html'}")


if __name__ == "__main__":
    main()
