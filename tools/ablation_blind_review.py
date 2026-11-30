#!/usr/bin/env python3
"""
Loft AAA Blind Review & Attribution Tool (`tools/ablation_blind_review.py`)

Reads a completed ablation directory produced by `tools/ablation_runner.py`,
shuffles completed cells into anonymous `cand_1`..`cand_K` with a saved seed,
copies showcase images (`final_hero.png`, `final_sheet.png`, `final_crops.png`)
into `blind_review/assets/cand_i_*.png` (stripping all cell/model/harness names
and PNG text metadata), writes `blind_review/blind_key.json`, and builds an
interactive self-contained `blind_review/index.html` with:
  - Side-by-side anonymous Hero / 4-View Sheet / 4x Crop / 25% Silhouette tabs
  - Per-candidate 1-10 sliders (Silhouette 25% thumb, Sculpt & Anatomy,
    Materials & Lighting, Overall Appeal) + winner selector + JSON export
  - Hidden "Reveal Key & Attribution Deltas" toggle that decodes the embedded
    base64 key ONLY when explicitly clicked (zero plaintext cell/model/harness
    leaks anywhere in the HTML before reveal!)

Example:
  python3 tools/ablation_blind_review.py --dir out/ablation_coral --seed 42
"""

from __future__ import annotations

import argparse
import base64
import html
import json
import random
import secrets
import shutil
from pathlib import Path
from typing import Any

try:
    from PIL import Image  # type: ignore
except Exception:
    Image = None  # type: ignore

VIEWS = (
    ("hero", "final_hero.png", "Hero"),
    ("sheet", "final_sheet.png", "4-View Sheet"),
    ("crops", "final_crops.png", "4x Crops"),
)

ATTRIBUTION_COMPARISONS = [
    {
        "id": "engine_delta",
        "label": "B - A (Pure Engine & Stdlib Lift)",
        "pos": "B",
        "neg": "A",
        "note": "New Loft v0.10+ engine/stdlib (CLI only) minus Old Loft pre-v0.10 (CLI only)",
    },
    {
        "id": "studio_delta",
        "label": "C - B (Interactive ZBrush Studio Lift)",
        "pos": "C",
        "neg": "B",
        "note": "Live serve/pick/table/3x3 brackets/4x crops minus static CLI only",
    },
    {
        "id": "compute_delta",
        "label": "C_long - C (Pure Test-Time Compute Lift)",
        "pos": "C_long",
        "neg": "C",
        "note": "Budget-matched N+2 unstructured resume turns minus single-turn (same live studio)",
    },
    {
        "id": "router_craft_delta",
        "label": "D - C_long (Adaptive Router & Structured Craft Lift)",
        "pos": "D",
        "neg": "C_long",
        "note": "Adaptive router + structured craft archetypes minus unstructured N+2 turns at MATCHED compute",
    },
    {
        "id": "total_loop_delta",
        "label": "D - C (Total Multi-Turn Harness Lift)",
        "pos": "D",
        "neg": "C",
        "note": "Combined test-time compute + adaptive router craft lift (C_long - C plus D - C_long)",
    },
    {
        "id": "model_single_delta",
        "label": "C - E (Model Lift: Single-Turn)",
        "pos": "C",
        "neg": "E",
        "note": "gpt-6.2-astra minus gemini-4-neon on single-turn live studio",
    },
    {
        "id": "model_loop_delta",
        "label": "D - F (Model Lift: Adaptive Loop)",
        "pos": "D",
        "neg": "F",
        "note": "gpt-6.2-astra minus gemini-4-neon on adaptive N-step router loop",
    },
    {
        "id": "full_stack_neon_delta",
        "label": "E - A' (Full Stack Lift on Neon)",
        "pos": "E",
        "neg": "A_prime",
        "note": "New Loft + Live Studio minus Old Loft pre-v0.10 on gemini-4-neon",
    },
]


def copy_png_stripped(src: Path, dst: Path) -> None:
    """Copy PNG while stripping text metadata chunks when Pillow is available."""
    dst.parent.mkdir(parents=True, exist_ok=True)
    if Image is not None:
        try:
            with Image.open(src) as im:
                clean = Image.new(im.mode, im.size)
                clean.putdata(list(im.getdata()))
                clean.save(dst, format="PNG")
                return
        except Exception:
            pass
    shutil.copy2(src, dst)


def discover_cells(ablation_dir: Path, include_incomplete: bool) -> list[tuple[Path, dict[str, Any]]]:
    found: list[tuple[Path, dict[str, Any]]] = []
    for metrics_path in sorted(ablation_dir.glob("cell_*/metrics.json")):
        cell_dir = metrics_path.parent
        try:
            m = json.loads(metrics_path.read_text())
        except Exception:
            continue
        hero = cell_dir / "final_hero.png"
        if not include_incomplete and not hero.is_file():
            continue
        found.append((cell_dir, m))
    return found


def build_index_html(
    subject_name: str,
    seed: int,
    public_candidates: list[dict[str, Any]],
    encoded_key_b64: str,
) -> str:
    cand_json = json.dumps(public_candidates, indent=2)
    safe_subject = html.escape(subject_name)
    return f"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="UTF-8">
<meta name="viewport" content="width=device-width, initial-scale=1.0">
<title>Blind Review — {safe_subject}</title>
<style>
:root {{
  --bg: #111318;
  --panel: #191d26;
  --panel-alt: #212734;
  --border: #2c3445;
  --text: #e6ebf5;
  --muted: #93a0b8;
  --accent: #f59e0b;
  --pos: #34d399;
  --neg: #f87171;
  --stage: #2a2c31;
}}
* {{ box-sizing: border-box; }}
body {{
  margin: 0;
  padding: 20px 24px 80px;
  background: var(--bg);
  color: var(--text);
  font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
  line-height: 1.45;
}}
.wrap {{ max-width: 1640px; margin: 0 auto; }}
header {{
  display: flex;
  flex-wrap: wrap;
  justify-content: space-between;
  align-items: center;
  gap: 14px;
  padding-bottom: 16px;
  border-bottom: 1px solid var(--border);
  margin-bottom: 18px;
}}
h1 {{ margin: 0; font-size: 22px; letter-spacing: -0.01em; }}
.sub {{ color: var(--muted); font-size: 13px; margin-top: 3px; font-family: ui-monospace, monospace; }}
.toolbar {{
  display: flex;
  flex-wrap: wrap;
  gap: 10px;
  align-items: center;
  margin-bottom: 18px;
  background: var(--panel);
  padding: 10px 14px;
  border: 1px solid var(--border);
  border-radius: 10px;
}}
.tabs, .controls {{ display: flex; flex-wrap: wrap; gap: 6px; align-items: center; }}
.spacer {{ flex: 1; }}
button, select {{
  background: var(--panel-alt);
  color: var(--text);
  border: 1px solid var(--border);
  border-radius: 7px;
  padding: 7px 12px;
  font-size: 13px;
  cursor: pointer;
}}
button:hover {{ border-color: var(--accent); }}
button.active {{
  background: var(--accent);
  color: #111318;
  border-color: var(--accent);
  font-weight: 600;
}}
button.primary {{
  background: #2563eb;
  border-color: #3b82f6;
  color: #fff;
  font-weight: 600;
}}
button.danger {{
  background: #3b1d24;
  border-color: #7f1d1d;
  color: #fecaca;
}}
.grid {{
  display: grid;
  grid-template-columns: repeat(3, minmax(320px, 1fr));
  gap: 16px;
}}
.grid.cols-2 {{ grid-template-columns: repeat(2, minmax(380px, 1fr)); }}
@media (max-width: 1120px) {{ .grid {{ grid-template-columns: repeat(2, minmax(300px, 1fr)); }} }}
@media (max-width: 720px) {{ .grid, .grid.cols-2 {{ grid-template-columns: 1fr; }} }}
.card {{
  background: var(--panel);
  border: 1px solid var(--border);
  border-radius: 11px;
  overflow: hidden;
  display: flex;
  flex-direction: column;
}}
.card.winner-card {{
  border-color: var(--accent);
  box-shadow: 0 0 0 1px var(--accent);
}}
.card-head {{
  display: flex;
  justify-content: space-between;
  align-items: center;
  padding: 10px 14px;
  background: var(--panel-alt);
  border-bottom: 1px solid var(--border);
  gap: 8px;
}}
.cand-title {{ font-weight: 700; font-size: 15px; font-family: ui-monospace, monospace; }}
.comp-badge {{
  font-size: 12px;
  font-family: ui-monospace, monospace;
  background: #111318;
  border: 1px solid var(--border);
  padding: 3px 8px;
  border-radius: 999px;
  color: var(--accent);
}}
.stage {{
  background: var(--stage);
  min-height: 280px;
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 10px;
  position: relative;
  cursor: zoom-in;
}}
.stage img {{
  max-width: 100%;
  max-height: 520px;
  display: block;
  border-radius: 4px;
  transition: transform 0.15s ease, filter 0.15s ease;
}}
.stage.thumb-mode {{ min-height: 220px; }}
.stage.thumb-mode img {{
  width: 25%;
  min-width: 110px;
  max-width: 192px;
}}
body.gray-mode .stage img {{ filter: grayscale(100%) contrast(1.05); }}
.missing {{
  color: var(--muted);
  font-size: 13px;
  padding: 40px 16px;
  text-align: center;
  font-family: ui-monospace, monospace;
}}
.reveal-strip {{
  display: none;
  padding: 10px 14px;
  background: #16202e;
  border-top: 1px solid #2b4260;
  border-bottom: 1px solid #2b4260;
  font-size: 12px;
  font-family: ui-monospace, monospace;
  color: #cfe3ff;
}}
.reveal-strip.shown {{ display: block; }}
.scores {{ padding: 12px 14px 14px; display: flex; flex-direction: column; gap: 9px; }}
.slider-row {{
  display: grid;
  grid-template-columns: 150px 1fr 38px;
  align-items: center;
  gap: 8px;
  font-size: 12.5px;
}}
.slider-row input[type=range] {{ width: 100%; accent-color: var(--accent); }}
.slider-val {{ text-align: right; font-family: ui-monospace, monospace; font-weight: 600; }}
textarea.notes {{
  width: 100%;
  min-height: 52px;
  background: #111318;
  color: var(--text);
  border: 1px solid var(--border);
  border-radius: 6px;
  padding: 7px 9px;
  font-size: 12px;
  font-family: inherit;
  resize: vertical;
}}
.card-foot {{
  display: flex;
  justify-content: space-between;
  align-items: center;
  font-size: 12px;
  color: var(--muted);
  margin-top: 2px;
}}
.panel-box {{
  margin-top: 26px;
  background: var(--panel);
  border: 1px solid var(--border);
  border-radius: 11px;
  padding: 18px 20px;
}}
.panel-box h2 {{ margin: 0 0 10px; font-size: 17px; border-left: 3px solid var(--accent); padding-left: 10px; }}
.reveal-gate {{
  display: flex;
  flex-wrap: wrap;
  gap: 12px;
  align-items: center;
  font-size: 13px;
}}
#revealResults {{ display: none; margin-top: 18px; }}
#revealResults.shown {{ display: block; }}
table {{
  width: 100%;
  border-collapse: collapse;
  font-size: 13px;
  margin-top: 10px;
  background: #141821;
  border: 1px solid var(--border);
}}
th, td {{
  padding: 8px 10px;
  border-bottom: 1px solid var(--border);
  text-align: left;
  font-family: ui-monospace, monospace;
}}
th {{ background: var(--panel-alt); font-family: inherit; font-weight: 600; }}
.delta-pos {{ color: var(--pos); font-weight: 700; }}
.delta-neg {{ color: var(--neg); font-weight: 700; }}
.delta-zero {{ color: var(--muted); }}
#lightbox {{
  display: none;
  position: fixed;
  inset: 0;
  background: rgba(8, 10, 14, 0.92);
  z-index: 1000;
  align-items: center;
  justify-content: center;
  flex-direction: column;
  padding: 20px;
  cursor: zoom-out;
}}
#lightbox.open {{ display: flex; }}
#lightbox img {{ max-width: 95vw; max-height: 86vh; border: 1px solid var(--border); border-radius: 6px; }}
#lightboxCap {{ margin-top: 10px; color: var(--muted); font-family: ui-monospace, monospace; font-size: 13px; }}
</style>
</head>
<body>
<div class="wrap">
  <header>
    <div>
      <h1>Blind Visual Review — {safe_subject}</h1>
      <div class="sub">Anonymous candidates: {len(public_candidates)} &middot; Shuffle seed: {seed} &middot; Identity key locked until reveal</div>
    </div>
    <div class="controls">
      <label style="font-size:13px;color:var(--muted);">Winner:
        <select id="winnerSelect"><option value="">-- pick overall winner --</option></select>
      </label>
      <button class="primary" id="exportBtn">Export Scores JSON</button>
    </div>
  </header>

  <div class="toolbar">
    <div class="tabs" id="viewTabs">
      <button class="active" data-view="hero">Hero (768px)</button>
      <button data-view="sheet">4-View Sheet</button>
      <button data-view="crops">4&times; Crops</button>
      <button data-view="thumb">25% Silhouette Thumb</button>
    </div>
    <div class="spacer"></div>
    <div class="controls">
      <button id="grayBtn">Grayscale: OFF</button>
      <button id="colsBtn">Layout: 3-Col</button>
    </div>
  </div>

  <div class="grid" id="candGrid"></div>

  <div class="panel-box">
    <h2>Reveal Key &amp; Attribution Deltas</h2>
    <div class="reveal-gate">
      <label><input type="checkbox" id="lockCheck"> I have completed my blind ratings and am ready to unblind.</label>
      <button class="danger" id="revealBtn" disabled>Reveal Key &amp; Attribution Deltas</button>
    </div>
    <div id="revealResults">
      <h3 style="margin:14px 0 6px;font-size:15px;">Attribution Deltas</h3>
      <div id="deltaTableWrap"></div>
      <h3 style="margin:18px 0 6px;font-size:15px;">Candidate Leaderboard &amp; Efficiency</h3>
      <div id="leaderTableWrap"></div>
    </div>
  </div>
</div>

<div id="lightbox">
  <img id="lightboxImg" alt="">
  <div id="lightboxCap"></div>
</div>

<script>
const SUBJECT_NAME = {json.dumps(subject_name)};
const SHUFFLE_SEED = {seed};
const CANDIDATES = {cand_json};
const ENCODED_KEY_B64 = {json.dumps(encoded_key_b64)};

const METRICS = [
  ["silhouette", "Silhouette (25% Thumb)"],
  ["sculpt", "Sculpt & Anatomy"],
  ["materials", "Materials & Lighting"],
  ["overall", "Overall Appeal"]
];

let currentView = "hero";
let grayscaleOn = false;
let twoCols = false;
let revealedKey = null;

const state = {{
  winner: "",
  scores: {{}},
  notes: {{}}
}};

for (const c of CANDIDATES) {{
  state.scores[c.id] = {{ silhouette: 5.0, sculpt: 5.0, materials: 5.0, overall: 5.0 }};
  state.notes[c.id] = "";
}}

function compositeScore(s) {{
  return (s.silhouette + s.sculpt + s.materials + s.overall) / 4.0;
}}

function fmtDelta(v) {{
  if (v === null || Number.isNaN(v)) return '<span class="delta-zero">—</span>';
  const cls = v > 0.001 ? "delta-pos" : (v < -0.001 ? "delta-neg" : "delta-zero");
  const sign = v > 0 ? "+" : "";
  return `<span class="${{cls}}">${{sign}}${{v.toFixed(2)}}</span>`;
}}

function renderCards() {{
  const grid = document.getElementById("candGrid");
  const winSel = document.getElementById("winnerSelect");
  grid.innerHTML = "";
  winSel.innerHTML = '<option value="">-- pick overall winner --</option>';

  for (const c of CANDIDATES) {{
    const opt = document.createElement("option");
    opt.value = c.id;
    opt.textContent = c.id;
    if (state.winner === c.id) opt.selected = true;
    winSel.appendChild(opt);

    const card = document.createElement("div");
    card.className = "card" + (state.winner === c.id ? " winner-card" : "");
    card.dataset.candId = c.id;

    const head = document.createElement("div");
    head.className = "card-head";
    head.innerHTML = `<span class="cand-title">${{c.id}}</span><span class="comp-badge" id="comp_${{c.id}}">Avg ${{compositeScore(state.scores[c.id]).toFixed(2)}}</span>`;
    card.appendChild(head);

    const stage = document.createElement("div");
    stage.className = "stage" + (currentView === "thumb" ? " thumb-mode" : "");
    const assetKey = currentView === "thumb" ? "hero" : currentView;
    const src = c.assets[assetKey];
    if (src) {{
      const img = document.createElement("img");
      img.src = src;
      img.alt = `${{c.id}} ${{currentView}}`;
      stage.appendChild(img);
      stage.addEventListener("click", () => openLightbox(src, `${{c.id}} — ${{currentView}}`));
    }} else {{
      const miss = document.createElement("div");
      miss.className = "missing";
      miss.textContent = `(${{assetKey}} image not present)`;
      stage.appendChild(miss);
    }}
    card.appendChild(stage);

    const revStrip = document.createElement("div");
    revStrip.className = "reveal-strip" + (revealedKey ? " shown" : "");
    revStrip.id = `rev_${{c.id}}`;
    if (revealedKey && revealedKey.candidates[c.id]) {{
      revStrip.innerHTML = formatRevealStrip(c.id, revealedKey.candidates[c.id]);
    }}
    card.appendChild(revStrip);

    const scoresBox = document.createElement("div");
    scoresBox.className = "scores";
    for (const [key, label] of METRICS) {{
      const row = document.createElement("div");
      row.className = "slider-row";
      const val = state.scores[c.id][key];
      row.innerHTML = `
        <label for="sl_${{c.id}}_${{key}}">${{label}}</label>
        <input type="range" id="sl_${{c.id}}_${{key}}" min="1" max="10" step="0.5" value="${{val}}">
        <span class="slider-val" id="sv_${{c.id}}_${{key}}">${{val.toFixed(1)}}</span>
      `;
      const inp = row.querySelector("input");
      inp.addEventListener("input", () => {{
        const nv = parseFloat(inp.value);
        state.scores[c.id][key] = nv;
        document.getElementById(`sv_${{c.id}}_${{key}}`).textContent = nv.toFixed(1);
        document.getElementById(`comp_${{c.id}}`).textContent = `Avg ${{compositeScore(state.scores[c.id]).toFixed(2)}}`;
        if (revealedKey) renderAttributionTables();
      }});
      scoresBox.appendChild(row);
    }}

    const ta = document.createElement("textarea");
    ta.className = "notes";
    ta.placeholder = `Candid visual notes for ${{c.id}}...`;
    ta.value = state.notes[c.id];
    ta.addEventListener("input", () => {{ state.notes[c.id] = ta.value; }});
    scoresBox.appendChild(ta);

    const foot = document.createElement("div");
    foot.className = "card-foot";
    const pickBtn = document.createElement("button");
    pickBtn.textContent = state.winner === c.id ? "Selected Winner" : "Mark as Winner";
    if (state.winner === c.id) pickBtn.className = "active";
    pickBtn.addEventListener("click", () => {{
      state.winner = c.id;
      renderCards();
    }});
    foot.appendChild(pickBtn);
    scoresBox.appendChild(foot);

    card.appendChild(scoresBox);
    grid.appendChild(card);
  }}
}}

function formatRevealStrip(candId, info) {{
  const s = state.scores[candId];
  const renders = info.total_renders || 0;
  const eff = renders > 0 ? (s.overall / renders).toFixed(3) : "—";
  const mins = typeof info.wall_clock_s === "number" ? (info.wall_clock_s / 60.0).toFixed(1) + "m" : "—";
  return `<strong>Cell ${{info.cell}}</strong> &middot; ${{info.model}} &middot; ${{info.engine}} / ${{info.studio}} / ${{info.harness}}<br>`
       + `renders=${{renders}} &middot; overall/render=${{eff}} &middot; wall=${{mins}} &middot; loc=${{info.total_loc || 0}}`;
}}

function renderAttributionTables() {{
  if (!revealedKey) return;
  const byCell = {{}};
  for (const [cid, info] of Object.entries(revealedKey.candidates)) {{
    byCell[info.cell] = {{ cid, info, scores: state.scores[cid] }};
    const el = document.getElementById(`rev_${{cid}}`);
    if (el) {{
      el.classList.add("shown");
      el.innerHTML = formatRevealStrip(cid, info);
    }}
  }}

  let dHtml = `<table><thead><tr>
    <th>Attribution Axis</th><th>Overall &Delta;</th><th>Composite &Delta;</th>
    <th>Silhouette &Delta;</th><th>Sculpt &Delta;</th><th>Materials &Delta;</th><th>Renders (&Delta;)</th>
  </tr></thead><tbody>`;
  for (const cmp of revealedKey.comparisons) {{
    const a = byCell[cmp.pos];
    const b = byCell[cmp.neg];
    if (!a || !b) {{
      dHtml += `<tr><td>${{cmp.label}}</td><td colspan="6" class="delta-zero">Pending cell(s): ${{cmp.pos}} / ${{cmp.neg}}</td></tr>`;
      continue;
    }}
    const dOv = a.scores.overall - b.scores.overall;
    const dCo = compositeScore(a.scores) - compositeScore(b.scores);
    const dSi = a.scores.silhouette - b.scores.silhouette;
    const dSc = a.scores.sculpt - b.scores.sculpt;
    const dMa = a.scores.materials - b.scores.materials;
    const rPos = a.info.total_renders || 0;
    const rNeg = b.info.total_renders || 0;
    const rDiff = rPos - rNeg;
    dHtml += `<tr>
      <td><strong>${{cmp.label}}</strong><br><span style="color:var(--muted);font-size:11px">${{cmp.note}}</span></td>
      <td>${{fmtDelta(dOv)}}</td><td>${{fmtDelta(dCo)}}</td>
      <td>${{fmtDelta(dSi)}}</td><td>${{fmtDelta(dSc)}}</td><td>${{fmtDelta(dMa)}}</td>
      <td>${{rPos}} vs ${{rNeg}} (${{rDiff >= 0 ? "+" : ""}}${{rDiff}})</td>
    </tr>`;
  }}
  dHtml += "</tbody></table>";
  document.getElementById("deltaTableWrap").innerHTML = dHtml;

  const rows = Object.entries(revealedKey.candidates).map(([cid, info]) => {{
    const s = state.scores[cid];
    const comp = compositeScore(s);
    const renders = info.total_renders || 0;
    return {{ cid, info, s, comp, renders, eff: renders > 0 ? s.overall / renders : 0 }};
  }}).sort((x, y) => (y.s.overall - x.s.overall) || (y.comp - x.comp));

  let lHtml = `<table><thead><tr>
    <th>Rank</th><th>Cand</th><th>Cell</th><th>Model</th><th>Stack</th>
    <th>Overall</th><th>Composite</th><th>Renders</th><th>Score/Render</th><th>Wall</th><th>LOC</th>
  </tr></thead><tbody>`;
  rows.forEach((r, idx) => {{
    const winTag = state.winner === r.cid ? " *" : "";
    const mins = typeof r.info.wall_clock_s === "number" ? (r.info.wall_clock_s / 60.0).toFixed(1) + "m" : "—";
    lHtml += `<tr>
      <td>#${{idx + 1}}</td><td>${{r.cid}}${{winTag}}</td><td><strong>${{r.info.cell}}</strong></td>
      <td>${{r.info.model}}</td><td>${{r.info.engine}} / ${{r.info.studio}} / ${{r.info.harness}}</td>
      <td>${{r.s.overall.toFixed(1)}}</td><td>${{r.comp.toFixed(2)}}</td>
      <td>${{r.renders}}</td><td>${{r.renders > 0 ? r.eff.toFixed(3) : "—"}}</td>
      <td>${{mins}}</td><td>${{r.info.total_loc || 0}}</td>
    </tr>`;
  }});
  lHtml += "</tbody></table>";
  document.getElementById("leaderTableWrap").innerHTML = lHtml;
}}

function openLightbox(src, caption) {{
  document.getElementById("lightboxImg").src = src;
  document.getElementById("lightboxCap").textContent = caption;
  document.getElementById("lightbox").classList.add("open");
}}
document.getElementById("lightbox").addEventListener("click", () => {{
  document.getElementById("lightbox").classList.remove("open");
}});

document.getElementById("viewTabs").addEventListener("click", (e) => {{
  const btn = e.target.closest("button[data-view]");
  if (!btn) return;
  currentView = btn.dataset.view;
  document.querySelectorAll("#viewTabs button").forEach((b) => b.classList.toggle("active", b === btn));
  renderCards();
}});

document.getElementById("grayBtn").addEventListener("click", (e) => {{
  grayscaleOn = !grayscaleOn;
  document.body.classList.toggle("gray-mode", grayscaleOn);
  e.target.textContent = `Grayscale: ${{grayscaleOn ? "ON" : "OFF"}}`;
  e.target.classList.toggle("active", grayscaleOn);
}});

document.getElementById("colsBtn").addEventListener("click", (e) => {{
  twoCols = !twoCols;
  document.getElementById("candGrid").classList.toggle("cols-2", twoCols);
  e.target.textContent = `Layout: ${{twoCols ? "2-Col" : "3-Col"}}`;
}});

document.getElementById("winnerSelect").addEventListener("change", (e) => {{
  state.winner = e.target.value;
  renderCards();
}});

document.getElementById("lockCheck").addEventListener("change", (e) => {{
  document.getElementById("revealBtn").disabled = !e.target.checked;
}});

document.getElementById("revealBtn").addEventListener("click", () => {{
  if (!revealedKey) {{
    const decoded = atob(ENCODED_KEY_B64);
    revealedKey = JSON.parse(decoded);
  }}
  document.getElementById("revealResults").classList.add("shown");
  renderAttributionTables();
}});

document.getElementById("exportBtn").addEventListener("click", () => {{
  const payload = {{
    subject: SUBJECT_NAME,
    shuffle_seed: SHUFFLE_SEED,
    exported_at: new Date().toISOString(),
    winner: state.winner,
    revealed: Boolean(revealedKey),
    candidates: CANDIDATES.map((c) => ({{
      id: c.id,
      scores: state.scores[c.id],
      composite: Number(compositeScore(state.scores[c.id]).toFixed(3)),
      notes: state.notes[c.id],
      identity: revealedKey ? revealedKey.candidates[c.id] : null
    }}))
  }};
  const blob = new Blob([JSON.stringify(payload, null, 2) + "\\n"], {{ type: "application/json" }});
  const a = document.createElement("a");
  a.href = URL.createObjectURL(blob);
  a.download = `blind_scores_${{SUBJECT_NAME}}.json`;
  a.click();
  URL.revokeObjectURL(a.href);
}});

renderCards();
</script>
</body>
</html>
"""


def main() -> int:
    ap = argparse.ArgumentParser(description="Build anonymous side-by-side blind review HTML from an ablation dir")
    ap.add_argument("--dir", required=True, help="Root ablation output directory containing cell_*/metrics.json")
    ap.add_argument("--out-dir", default="", help="Output blind review directory (default: <dir>/blind_review)")
    ap.add_argument("--seed", type=int, default=None, help="Optional RNG seed for reproducible shuffling")
    ap.add_argument(
        "--include-incomplete",
        action="store_true",
        help="Include cells missing final_hero.png (useful for partial previews)",
    )
    args = ap.parse_args()

    ablation_dir = Path(args.dir).resolve()
    if not ablation_dir.is_dir():
        raise SystemExit(f"error: ablation directory not found: {ablation_dir}")

    blind_dir = Path(args.out_dir).resolve() if args.out_dir else (ablation_dir / "blind_review")
    assets_dir = blind_dir / "assets"
    if assets_dir.exists():
        shutil.rmtree(assets_dir)
    assets_dir.mkdir(parents=True, exist_ok=True)

    discovered = discover_cells(ablation_dir, include_incomplete=args.include_incomplete)
    if not discovered:
        raise SystemExit(
            f"error: no reviewable cells found under {ablation_dir} "
            "(expected cell_*/metrics.json with final_hero.png; pass --include-incomplete to preview partial runs)"
        )

    seed = args.seed if args.seed is not None else secrets.randbelow(2**31 - 1)
    rng = random.Random(seed)
    shuffled = list(discovered)
    rng.shuffle(shuffled)

    ablation_manifest_path = ablation_dir / "ablation_manifest.json"
    subject_name = ablation_dir.name
    if ablation_manifest_path.is_file():
        try:
            am = json.loads(ablation_manifest_path.read_text())
            if am.get("ablation_name"):
                subject_name = str(am["ablation_name"])
        except Exception:
            pass
    elif discovered[0][1].get("ablation_name"):
        subject_name = str(discovered[0][1]["ablation_name"])

    public_candidates: list[dict[str, Any]] = []
    key_candidates: dict[str, dict[str, Any]] = {}

    for idx, (cell_dir, metrics) in enumerate(shuffled, start=1):
        cand_id = f"cand_{idx}"
        cand_assets: dict[str, str | None] = {}
        for view_key, src_name, _ in VIEWS:
            src = cell_dir / src_name
            if src.is_file():
                dst_name = f"{cand_id}_{view_key}.png"
                copy_png_stripped(src, assets_dir / dst_name)
                cand_assets[view_key] = f"assets/{dst_name}"
            else:
                cand_assets[view_key] = None

        public_candidates.append({
            "id": cand_id,
            "assets": cand_assets,
        })
        key_candidates[cand_id] = {
            "cell": metrics.get("cell"),
            "model": metrics.get("model"),
            "effort": metrics.get("effort"),
            "engine": metrics.get("engine"),
            "studio": metrics.get("studio"),
            "harness": metrics.get("harness"),
            "runner": metrics.get("runner"),
            "description": metrics.get("description"),
            "status": metrics.get("status"),
            "wall_clock_s": metrics.get("wall_clock_s"),
            "total_renders": metrics.get("total_renders"),
            "total_loc": metrics.get("total_loc"),
            "scene_entry": metrics.get("scene_entry"),
            "scene_files": metrics.get("scene_files", []),
            "old_loft_ref": metrics.get("old_loft_ref"),
        }

    blind_key = {
        "ablation_name": subject_name,
        "seed": seed,
        "candidate_count": len(public_candidates),
        "candidates": key_candidates,
        "comparisons": ATTRIBUTION_COMPARISONS,
    }
    key_json_str = json.dumps(blind_key, indent=2) + "\n"
    (blind_dir / "blind_key.json").write_text(key_json_str)

    encoded_key_b64 = base64.b64encode(json.dumps(blind_key, separators=(",", ":")).encode("utf-8")).decode("ascii")
    index_html = build_index_html(subject_name, seed, public_candidates, encoded_key_b64)
    (blind_dir / "index.html").write_text(index_html)

    print(
        f"[blind-review] built {blind_dir / 'index.html'} with {len(public_candidates)} anonymous candidates "
        f"(seed={seed}, key={blind_dir / 'blind_key.json'})",
        flush=True,
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
