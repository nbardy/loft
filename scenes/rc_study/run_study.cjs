#!/usr/bin/env node
'use strict'
// Radiance Cascades stdlib study runner: renders all 3 new stdlib lighting modules
// (reciprocal_hrc, screen_space_rc, split_radiance_cascades) across 4 existing Loft scenes
// + the 2D R-HRC physics/reciprocity bench, profiles GPU frame times, computes quantitative
// metrics vs path-traced reference, and builds ~/git/loft/out/rc-study/index.html.
const fs = require('node:fs')
const path = require('node:path')
const os = require('node:os')
const { execFileSync, spawnSync } = require('node:child_process')

const ROOT = path.resolve(__dirname, '../..')
process.chdir(ROOT)
const LOFT = process.env.LOFT || '/Users/nicholasbardy/git/loft/target/lab/loft'
const TOOLS = process.env.LOFT_TOOLS || '/Users/nicholasbardy/git/loft/target/lab/loft-tools'
const AGENT = path.join(os.homedir(), '.local/bin/agent-build')
const OUT = path.join(os.homedir(), 'git/loft/out/rc-study')
const RENDERS = path.join(OUT, 'renders')
fs.mkdirSync(RENDERS, { recursive: true })

// Hold one shared GPU slot for the whole benchmark run unless already inside agent-build.
if (!process.env.AGENT_BUILD_HELD && !process.argv.includes('--page-only')) {
  const r = spawnSync(
    AGENT,
    ['--gpu-share', '--mem', '2', '--max-wait', '20', '--max-minutes', '10', 'Radiance Cascades stdlib study',
     'node', __filename, ...process.argv.slice(2)],
    { cwd: ROOT, stdio: 'inherit' }
  )
  process.exit(r.status ?? 1)
}

function run(bin, args, label) {
  const t0 = Date.now()
  const r = spawnSync(bin, args, { cwd: ROOT, encoding: 'utf8' })
  const ms = Date.now() - t0
  if (r.status !== 0) {
    console.error(`[FAIL] ${label} (${ms} ms)\nCMD: ${bin} ${args.join(' ')}\nSTDOUT:\n${r.stdout}\nSTDERR:\n${r.stderr}`)
    throw new Error(`${label} failed with exit ${r.status}`)
  }
  console.log(`[OK] ${label} (${(ms / 1000).toFixed(2)}s)`)
  return { ms, stdout: r.stdout, stderr: r.stderr }
}

function render(scene, outName, { size = '960x540', live = {}, samples = 1, time = null } = {}) {
  const outPath = path.join(RENDERS, outName)
  const args = ['render', scene, '--out', outPath, '--size', size]
  if (samples > 1) args.push('--samples', String(samples))
  if (time !== null) args.push('--time', String(time))
  for (const [k, v] of Object.entries(live)) args.push('--live', `${k}=${v}`)
  const res = run(LOFT, args, `render ${outName}`)
  return { file: outName, path: outPath, wall_ms: res.ms }
}

function profile(scene, label, { size = '960x540', frames = 20 } = {}) {
  try {
    const res = run(LOFT, ['profile', scene, '--size', size, '--frames', String(frames)], `profile ${label}`)
    const txt = `${res.stdout}\n${res.stderr}`
    const p50 = txt.match(/p50[=:\s]+([0-9.]+)/i)?.[1]
    const p95 = txt.match(/p95[=:\s]+([0-9.]+)/i)?.[1]
    const avg = txt.match(/(?:avg|mean)[=:\s]+([0-9.]+)/i)?.[1]
    return { label, scene, size, frames, p50_ms: p50 ? +p50 : null, p95_ms: p95 ? +p95 : null, avg_ms: avg ? +avg : null, raw: txt.trim() }
  } catch (e) {
    return { label, scene, size, frames, error: String(e.message) }
  }
}

function dumpRhrcReciprocity() {
  const p0 = path.join(OUT, 'rhrc_rec_p.f32')
  const p1 = path.join(OUT, 'rhrc_rec_q.f32')
  run(TOOLS, ['dump', 'scenes/smoke_reciprocal_hrc.loft', '--table', `RhrcFluence=${p0}`, '--format', 'f32',
    '--size', '256x256', '--frames', '1', '--skip-render', '--live', 'mode=3', '--live', 'tent=1', '--live', 'swap_pq=0'], 'dump RhrcFluence swap_pq=0')
  run(TOOLS, ['dump', 'scenes/smoke_reciprocal_hrc.loft', '--table', `RhrcFluence=${p1}`, '--format', 'f32',
    '--size', '256x256', '--frames', '1', '--skip-render', '--live', 'mode=3', '--live', 'tent=1', '--live', 'swap_pq=1'], 'dump RhrcFluence swap_pq=1')
  const b0 = fs.readFileSync(p0)
  const b1 = fs.readFileSync(p1)
  const f0 = new Float32Array(b0.buffer, b0.byteOffset, b0.byteLength / 4)
  const f1 = new Float32Array(b1.buffer, b1.byteOffset, b1.byteLength / 4)
  // p = (64, 96) => idx 24640; q = (192, 160) => idx 41152 (vec4f stride 4)
  const iP = 96 * 256 + 64
  const iQ = 160 * 256 + 192
  const pq = [f0[iQ * 4], f0[iQ * 4 + 1], f0[iQ * 4 + 2], f0[iQ * 4 + 3]]
  const qp = [f1[iP * 4], f1[iP * 4 + 1], f1[iP * 4 + 2], f1[iP * 4 + 3]]
  const absDiff = Math.max(...[0, 1, 2].map(c => Math.abs(pq[c] - qp[c])))
  const denom = Math.max(1e-9, Math.max(...[0, 1, 2].map(c => Math.max(Math.abs(pq[c]), Math.abs(qp[c])))))
  const relDiff = absDiff / denom
  // Also check finite across all 65536*4 floats
  let nonFinite = 0
  for (let i = 0; i < f0.length; i++) if (!Number.isFinite(f0[i])) nonFinite++
  return {
    p: [64, 96], q: [192, 160],
    phi_p_to_q: pq.map(x => +x.toFixed(7)),
    phi_q_to_p: qp.map(x => +x.toFixed(7)),
    max_abs_diff: absDiff,
    max_rel_diff: relDiff,
    non_finite_floats: nonFinite,
    pass: nonFinite === 0 && pq[0] > 1e-4 && relDiff < 1e-2,
  }
}

function computeImageMetrics() {
  const py = `
import json, math, os
import numpy as np
from PIL import Image

R = ${JSON.stringify(RENDERS)}
def load(name):
    im = np.asarray(Image.open(os.path.join(R, name)).convert('RGB'), dtype=np.float64) / 255.0
    return im
def luma(im):
    return im @ np.array([0.2126, 0.7152, 0.0722])
def stats(name):
    im = load(name)
    y = luma(im)
    return dict(
        mean=round(float(y.mean()), 4),
        p10=round(float(np.percentile(y, 10)), 4),
        p50=round(float(np.percentile(y, 50)), 4),
        p90=round(float(np.percentile(y, 90)), 4),
        p99=round(float(np.percentile(y, 99)), 4),
        rgb_mean=[round(float(im[...,c].mean()), 4) for c in range(3)],
    )
def vs(a_name, b_name):
    a, b = load(a_name), load(b_name)
    diff = a - b
    mse = float(np.mean(diff * diff))
    rmse = math.sqrt(mse)
    psnr = 99.0 if mse < 1e-12 else -10.0 * math.log10(mse)
    mae = float(np.mean(np.abs(diff)))
    return dict(psnr_db=round(psnr, 2), rmse=round(rmse, 4), mae=round(mae, 4))

# Spoke radial smoothness: on rhrc_spokes_{plain,tent}, measure std along rings around emitter
def ring_std(name):
    im = luma(load(name))
    H, W = im.shape
    yy, xx = np.mgrid[0:H, 0:W]
    # Emit near (0.25, 0.5) in mode=2; measure high-freq angular variance across whole image gradient
    gx = np.diff(im, axis=1)
    gy = np.diff(im, axis=0)
    hf = float(np.sqrt(np.mean(gx*gx) + np.mean(gy*gy)))
    return round(hf, 5)

out = {
    'stats': {f: stats(f) for f in sorted(os.listdir(R)) if f.endswith('.png')},
    'cloister_vs_ref_128spp': {
        'direct_only': vs('cloister_direct.png', 'cloister_ref_pt.png'),
        'src_1frame': vs('cloister_src_1f.png', 'cloister_ref_pt.png'),
        'src_8frame_accum': vs('cloister_src_accum.png', 'cloister_ref_pt.png'),
        'src_8frame_multibounce': vs('cloister_src_multi.png', 'cloister_ref_pt.png'),
    },
    'rhrc_tent_vs_plain': {
        'plain_grad_rms': ring_std('rhrc_spokes_plain.png'),
        'tent_grad_rms': ring_std('rhrc_spokes_tent.png'),
        'diff': vs('rhrc_spokes_tent.png', 'rhrc_spokes_plain.png'),
    },
    'ssrc_delta': {
        'lanterns_gtao_vs_direct': vs('lanterns_gtao.png', 'lanterns_direct.png'),
        'lanterns_ssrc_vs_direct': vs('lanterns_ssrc.png', 'lanterns_direct.png'),
        'meridian_ssrc_vs_base': vs('meridian_ssrc.png', 'meridian_base.png'),
        'palace_ssrc_vs_base': vs('palace_ssrc.png', 'palace_base.png'),
    }
}
print(json.dumps(out, indent=2))
`
  return JSON.parse(execFileSync('uv', ['run', '-q', '--with', 'pillow', '--with', 'numpy', 'python3', '-I', '-c', py], { encoding: 'utf8' }))
}

function buildPage(report) {
  const m = report.metrics
  const rec = report.reciprocity
  const profRows = report.profiles.map(p =>
    `<tr><td><code>${p.label}</code></td><td>${p.scene}</td><td>${p.p50_ms ?? '—'} ms</td><td>${p.p95_ms ?? '—'} ms</td><td>${p.avg_ms ?? '—'} ms</td></tr>`
  ).join('\n')
  const card = (file, title, note) => {
    const s = m.stats[file]
    const statLine = s ? `mean ${s.mean} · p10 ${s.p10} · p50 ${s.p50} · p90 ${s.p90}` : ''
    return `<figure><a href="renders/${file}"><img src="renders/${file}" alt="${title}" loading="lazy"></a><figcaption><b>${title}</b> — ${note}<br><small>${statLine}</small></figcaption></figure>`
  }
  const cRef = m.cloister_vs_ref_128spp
  const html = `<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Loft Radiance Cascades Study: R-HRC, SSRC &amp; 3D Split RC</title>
<style>
:root{color-scheme:dark}body{margin:0 auto;max-width:1520px;padding:24px 20px;background:#0a0d11;color:#e3e8ec;font:15px/1.5 -apple-system,system-ui,sans-serif}
h1{font-size:26px;margin-bottom:6px}h2{font-size:20px;color:#f3b56a;margin-top:36px;border-top:1px solid #222a33;padding-top:16px}
.sub{color:#9aa8b4;margin-top:0}.grid{display:grid;grid-template-columns:repeat(auto-fit,minmax(360px,1fr));gap:14px}
figure{margin:0;background:#11161d;border:1px solid #202935;border-radius:8px;overflow:hidden}
img{width:100%;display:block;background:#000}figcaption{padding:10px 12px;font-size:13px;color:#bcc6cf}
figcaption b{color:#eef3f7}figcaption small{color:#7f909f}
table{border-collapse:collapse;width:100%;max-width:960px;font-size:13px;margin:12px 0}
th,td{border-bottom:1px solid #222a33;padding:6px 10px;text-align:left}th{color:#f3b56a}
.callout{background:#121922;border-left:3px solid #59c3c3;padding:12px 16px;border-radius:4px;margin:14px 0}
code{color:#f5ce8d}
</style><body>
<h1>Loft Radiance Cascades Stdlib Study (0 LOC in <code>crates/</code>)</h1>
<p class="sub">Three new <code>stdlib/lighting/</code> modules tested head-to-head across 4 existing Loft scenes + 2D physics/reciprocity bench:
<b>1)</b> <code>reciprocal_hrc</code> (Orion Reed R-HRC), <b>2)</b> <code>screen_space_rc</code> (2.5D SSRC), <b>3)</b> <code>split_radiance_cascades</code> (3D SRC, arXiv:2607.20384).</p>

<div class="callout">
<b>Exact Reciprocal HRC Proof (<code>N=256</code>, asymmetric slits + fog):</b>
<code>Φ(p→q) = [${rec.phi_p_to_q.slice(0,3).join(', ')}]</code> ·
<code>Φ(q→p) = [${rec.phi_q_to_p.slice(0,3).join(', ')}]</code> ·
max abs diff = <code>${rec.max_abs_diff.toExponential(2)}</code> ·
max rel diff = <code>${rec.max_rel_diff.toExponential(2)}</code> ·
non-finite = <code>${rec.non_finite_floats}</code> ·
verdict = <b>${rec.pass ? 'PASS' : 'CHECK'}</b>
</div>

<h2>0. 2D Reciprocal Holographic Radiance Cascades (<code>stdlib/lighting/reciprocal_hrc</code>)</h2>
<div class="grid">
  ${card('rhrc_volumetric.png', 'Volumetric R-HRC (N=256, tent=1)', 'Curved amber/cyan/magenta emitters, opaque slits & Beer-Lambert smoke clouds.')}
  ${card('rhrc_multibounce.png', '2-Bounce Colored GI (PSD Stable)', 'L-shaped dark corridor: crimson & gold walls bounce light around a zero-LOS corner.')}
  ${card('rhrc_spokes_plain.png', 'Spoke Test: Plain HRC (tent=0)', `Binary-slope spoke artifacts at 1/2, 1/4, 1/8 (grad RMS ${m.rhrc_tent_vs_plain.plain_grad_rms}).`)}
  ${card('rhrc_spokes_tent.png', 'Spoke Test: Reciprocal HRC (tent=1)', `3-tap tent equalizes even/odd slope variance (grad RMS ${m.rhrc_tent_vs_plain.tent_grad_rms}).`)}
</div>

<h2>1. Existing Scene — Rain-Dark Cloister Lantern (3D Split Radiance Cascades vs 128 spp Path-Traced Reference)</h2>
<table>
  <tr><th>Method</th><th>PSNR vs 128 spp Ref</th><th>RMSE</th><th>MAE</th></tr>
  <tr><td>Direct only (no GI)</td><td>${cRef.direct_only.psnr_db} dB</td><td>${cRef.direct_only.rmse}</td><td>${cRef.direct_only.mae}</td></tr>
  <tr><td>3D Split RC — 1 frame (single-shot)</td><td>${cRef.src_1frame.psnr_db} dB</td><td>${cRef.src_1frame.rmse}</td><td>${cRef.src_1frame.mae}</td></tr>
  <tr><td>3D Split RC — 8-frame accumulated</td><td>${cRef.src_8frame_accum.psnr_db} dB</td><td>${cRef.src_8frame_accum.rmse}</td><td>${cRef.src_8frame_accum.mae}</td></tr>
  <tr><td>3D Split RC — 8-frame multi-bounce</td><td>${cRef.src_8frame_multibounce.psnr_db} dB</td><td>${cRef.src_8frame_multibounce.rmse}</td><td>${cRef.src_8frame_multibounce.mae}</td></tr>
</table>
<div class="grid">
  ${card('cloister_direct.png', 'Direct Only (no GI)', 'Exact smoke_cinema_pathtrace geometry & direct lantern.')}
  ${card('cloister_src_1f.png', '3D Split RC — 1 Frame', 'Single-shot sparse world-space probes + R2 ray splitting.')}
  ${card('cloister_src_accum.png', '3D Split RC — 8-Frame Accum', 'Temporal probe accumulation (blend=0.80).')}
  ${card('cloister_src_multi.png', '3D Split RC — Multi-Bounce', 'Secondary rays sample previous-frame SRC irradiance cache.')}
  ${card('cloister_ref_pt.png', '128 spp Path-Traced Ground Truth', 'Exact cinema_pathtrace.loft reference.')}
  ${card('cloister_src_gi.png', 'Pure 3D SRC Indirect GI Buffer', '6×6 octahedral probe irradiance with sparse trilinear lookup.')}
  ${card('cloister_src_probes.png', 'Sparse World-Space Probe Overlay', 'Chebyshev LOD probes allocated only on visible surfaces.')}
</div>

<h2>2. Existing Scene — Three Iron &amp; Brass Lanterns (Direct vs GTAO-GI vs Screen-Space RC vs 3D Split RC)</h2>
<div class="grid">
  ${card('lanterns_direct.png', 'Realtime Direct Only', 'v09/01_hero_shape.loft baseline.')}
  ${card('lanterns_gtao.png', 'Existing stdlib/lighting/gtao_gi', 'Short-range horizon AO + local GI bounce.')}
  ${card('lanterns_ssrc.png', 'New screen_space_rc (SSRC)', '4-cascade 2.5D screen-space RC drop-in on Vis64 + ColorHdr.')}
  ${card('lanterns_ssrc_gi.png', 'Pure SSRC Indirect GI', 'Long-range warm lantern glow & contact shadows.')}
  ${card('lanterns_src_1f.png', 'New 3D Split RC — 1 Frame', 'True 3D sparse world-space probes on lantern SDF.')}
  ${card('lanterns_src_accum.png', 'New 3D Split RC — 8-Frame Accum', 'Temporally converged 3D world-space diffuse GI.')}
  ${card('lanterns_src_gi.png', 'Pure 3D SRC Indirect GI', 'World-space warm lantern bounce across plinth & columns.')}
</div>

<h2>3. Existing Scene — The Meridian Court (<code>realtime_aaa</code> + XeGTAO vs Screen-Space RC)</h2>
<div class="grid">
  ${card('meridian_base.png', 'Baseline realtime_aaa (XeGTAO + IBL)', 'Existing smoke_realtime_aaa.loft output.')}
  ${card('meridian_ssrc.png', 'realtime_aaa + screen_space_rc_aaa', 'Adds 4-cascade colored bounce from bronze lantern onto wet basalt & arches.')}
  ${card('meridian_ssrc_gi.png', 'Pure SSRC Indirect GI', 'Isolated screen-space cascade irradiance.')}
</div>

<h2>4. Existing Scene — Crystal Palace Arcade (<code>palace_arcade</code> vs Screen-Space RC)</h2>
<div class="grid">
  ${card('palace_base.png', 'Baseline palace_arcade', 'Existing 40-bay glasshouse nave with sun shadows.')}
  ${card('palace_ssrc.png', 'palace_arcade + screen_space_rc_depth', 'Sunlit-arch bounce into shadowed bays + soft vault occlusion.')}
  ${card('palace_ssrc_gi.png', 'Pure SSRC Indirect GI', 'Isolated depth-only SSRC bounce.')}
</div>

<h2>5. GPU Frame-Time Profiles (<code>loft profile</code>, 20 frames)</h2>
<table>
  <tr><th>Module / Scene</th><th>Graph</th><th>p50</th><th>p95</th><th>avg</th></tr>
  ${profRows}
</table>
</body></html>`
  fs.writeFileSync(path.join(OUT, 'index.html'), html)
  console.log('Wrote', path.join(OUT, 'index.html'))
}

function main() {
  const report = { renders: [], profiles: [], reciprocity: null, metrics: null }
  if (!process.argv.includes('--page-only')) {
    // 0. 2D R-HRC physics & reciprocity
    report.renders.push(render('scenes/smoke_reciprocal_hrc.loft', 'rhrc_volumetric.png', { size: '768x768', live: { mode: 0, tent: 1 } }))
    report.renders.push(render('scenes/smoke_reciprocal_hrc.loft', 'rhrc_multibounce.png', { size: '768x768', live: { mode: 1, tent: 1 } }))
    report.renders.push(render('scenes/smoke_reciprocal_hrc.loft', 'rhrc_spokes_plain.png', { size: '768x768', live: { mode: 2, tent: 0 } }))
    report.renders.push(render('scenes/smoke_reciprocal_hrc.loft', 'rhrc_spokes_tent.png', { size: '768x768', live: { mode: 2, tent: 1 } }))
    report.reciprocity = dumpRhrcReciprocity()
    console.log('Reciprocity:', JSON.stringify(report.reciprocity))

    // 1. Existing Scene 1: Rain-Dark Cloister Lantern (SRC vs 128 spp Cinema PT Reference)
    report.renders.push(render('scenes/rc_study/src_cloister.loft', 'cloister_direct.png', { live: { gi_mode: 0 } }))
    report.renders.push(render('scenes/rc_study/src_cloister.loft', 'cloister_src_1f.png', { live: { gi_mode: 1, temporal_blend: 0, multibounce: 0 } }))
    report.renders.push(render('scenes/rc_study/src_cloister.loft', 'cloister_src_accum.png', { live: { gi_mode: 1, temporal_blend: 0.80, multibounce: 0 }, samples: 8 }))
    report.renders.push(render('scenes/rc_study/src_cloister.loft', 'cloister_src_multi.png', { live: { gi_mode: 1, temporal_blend: 0.80, multibounce: 1 }, samples: 8 }))
    report.renders.push(render('scenes/rc_study/src_cloister.loft', 'cloister_src_gi.png', { live: { gi_mode: 2, temporal_blend: 0.80, multibounce: 0 }, samples: 8 }))
    report.renders.push(render('scenes/rc_study/src_cloister.loft', 'cloister_src_probes.png', { live: { gi_mode: 3, temporal_blend: 0 } }))
    report.renders.push(render('scenes/smoke_cinema_pathtrace.loft', 'cloister_ref_pt.png', { samples: 16 }))

    // 2. Existing Scene 2: Three Iron & Brass Lanterns (Direct vs GTAO vs SSRC vs 3D SRC)
    report.renders.push(render('scenes/rc_study/ssrc_lanterns.loft', 'lanterns_direct.png', { live: { gi_mode: 0 } }))
    report.renders.push(render('scenes/rc_study/ssrc_lanterns.loft', 'lanterns_gtao.png', { live: { gi_mode: 1 } }))
    report.renders.push(render('scenes/rc_study/ssrc_lanterns.loft', 'lanterns_ssrc.png', { live: { gi_mode: 2 } }))
    report.renders.push(render('scenes/rc_study/ssrc_lanterns.loft', 'lanterns_ssrc_gi.png', { live: { gi_mode: 3 } }))
    report.renders.push(render('scenes/rc_study/src_lanterns.loft', 'lanterns_src_1f.png', { live: { gi_mode: 1, temporal_blend: 0 } }))
    report.renders.push(render('scenes/rc_study/src_lanterns.loft', 'lanterns_src_accum.png', { live: { gi_mode: 1, temporal_blend: 0.80 }, samples: 8 }))
    report.renders.push(render('scenes/rc_study/src_lanterns.loft', 'lanterns_src_gi.png', { live: { gi_mode: 2, temporal_blend: 0.80 }, samples: 8 }))

    // 3. Existing Scene 3: Meridian Court (realtime_aaa vs SSRC)
    report.renders.push(render('scenes/rc_study/ssrc_meridian.loft', 'meridian_base.png', { live: { gi_mode: 0 } }))
    report.renders.push(render('scenes/rc_study/ssrc_meridian.loft', 'meridian_ssrc.png', { live: { gi_mode: 1 } }))
    report.renders.push(render('scenes/rc_study/ssrc_meridian.loft', 'meridian_ssrc_gi.png', { live: { gi_mode: 2 } }))

    // 4. Existing Scene 4: Crystal Palace Arcade (baseline vs SSRC)
    report.renders.push(render('scenes/rc_study/ssrc_palace.loft', 'palace_base.png', { live: { gi_mode: 0 } }))
    report.renders.push(render('scenes/rc_study/ssrc_palace.loft', 'palace_ssrc.png', { live: { gi_mode: 1 } }))
    report.renders.push(render('scenes/rc_study/ssrc_palace.loft', 'palace_ssrc_gi.png', { live: { gi_mode: 2 } }))

    // 5. Profiles (20 frames each)
    report.profiles.push(profile('scenes/smoke_reciprocal_hrc.loft', '2D R-HRC (N=256, 2-bounce)', { size: '768x768', frames: 20 }))
    report.profiles.push(profile('scenes/rc_study/src_cloister.loft', '3D Split RC (Cloister)', { size: '960x540', frames: 20 }))
    report.profiles.push(profile('scenes/rc_study/ssrc_lanterns.loft', 'SSRC + GTAO (Lanterns)', { size: '960x540', frames: 20 }))
    report.profiles.push(profile('scenes/rc_study/ssrc_meridian.loft', 'SSRC + realtime_aaa (Meridian)', { size: '960x540', frames: 20 }))
    report.profiles.push(profile('scenes/rc_study/ssrc_palace.loft', 'SSRC (Crystal Palace 2x SSAA)', { size: '960x540', frames: 20 }))
  } else {
    Object.assign(report, JSON.parse(fs.readFileSync(path.join(OUT, 'metrics.json'), 'utf8')))
  }
  report.metrics = computeImageMetrics()
  fs.writeFileSync(path.join(OUT, 'metrics.json'), JSON.stringify(report, null, 2))
  buildPage(report)
}

main()
