#!/usr/bin/env node
// The page for the scored cut: node report.js [--timeline FILE] → ~/git/loft/out/audio-engine/cut/index.html
// Needs score.js and verify.js to have run (and verify.js --moved for the cue-move row; its proof is read if it exists).
const fs = require('node:fs'), path = require('node:path'), os = require('node:os')
const {spawnSync, execFileSync} = require('node:child_process')
const T = require('./timeline.js'), score = require('./score.js')

const HERE = __dirname, OUT = path.join(os.homedir(), 'git/loft/out/audio-engine/cut'), CLIPS = path.join(os.homedir(), 'git/loft/out/serenity-studies/baseline/clips')
const file = process.argv[2] === '--timeline' ? path.resolve(process.argv[3]) : path.join(HERE, 'timeline.json')
const d = T.load(file), name = path.basename(d.tl.picture).replace(/\.mp4$/, '')
const rep = JSON.parse(fs.readFileSync(path.join(CLIPS, name + '-scored.json'))), chk = JSON.parse(fs.readFileSync(path.join(CLIPS, name + '-checks.json')))
const proofFile = path.join(OUT, 'moved/moved-proof.json'), proof = fs.existsSync(proofFile) ? JSON.parse(fs.readFileSync(proofFile)) : null
const MEDIA = path.join(OUT, 'media')
fs.mkdirSync(MEDIA, {recursive: true})
fs.copyFileSync(path.join(CLIPS, name + '-scored.mp4'), path.join(MEDIA, name + '-scored.mp4'))
fs.copyFileSync(path.join(CLIPS, name + '-sound.mp4'), path.join(MEDIA, name + '-sound.mp4'))
fs.copyFileSync(path.join(OUT, 'bright', name + '-scored.mp4'), path.join(MEDIA, name + '-scored-bright.mp4'))
// The interior stem alone, at its own level (it has none): peak at -1 dBFS, with its 0.5 s run-in.
{
  const w = score.readWav(rep.interior_stem)
  let peak = 0
  for (let i = 0; i < w.frames; i++) peak = Math.max(peak, Math.abs(w.L[i]), Math.abs(w.R[i]))
  const k = 0.891 / peak
  for (let i = 0; i < w.frames; i++) { w.L[i] *= k; w.R[i] *= k }
  score.writeWav(path.join(MEDIA, 'interior-stem.wav'), w.L, w.R)
}
// Measured mode frequencies (modes.py reads the stem; the windows are in modes-spec.json).
const modes = JSON.parse(spawnSync('uv', ['run', '--quiet', '--script', path.join(HERE, 'modes.py'), rep.interior_stem, path.join(HERE, 'modes-spec.json')], {encoding: 'utf8'}).stdout)

const esc = s => String(s).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/"/g, '&quot;')
const n = (x, k = 1) => x === null || x === undefined || Number.isNaN(x) ? '–' : Number(x).toFixed(k)
const cues = s => {
  const bits = []
  if (s.interior_db !== undefined) bits.push(`tone ${s.interior_db >= 0 ? '+' : ''}${s.interior_db} dB`)
  if (s.false_starts) bits.push(`false starts ${s.false_starts.map(([a, b]) => `${a}–${b}`).join(', ')}`, `catch ${s.catch}`, `warm until ${s.warm_until}`, `white by ${s.white_by}`)
  if (s.lever_start !== undefined) bits.push(`lever ${s.lever_start}–${s.lever_stop}`, `${s.detents} detents`, s.estimated ? '<b>estimated</b>' : '')
  if (s.mic) bits.push(`mic ${s.mic.near ? `${s.mic.m} m from the ${s.mic.near}` : 'cabin centre'}`)
  if (s.kind === 'film') bits.push(`film ${s.from}–${s.to} s`)
  return bits.filter(Boolean).join('; ') || '–'
}
const seg = chk.segments
const html = `<!DOCTYPE html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light dark">
<title>Serenity: the cut, scored on the audio engine</title>
<style>
:root{--bg:#fff;--fg:#1b1d21;--dim:#5f6670;--line:#dcdfe4;--bad:#b3261e}
@media(prefers-color-scheme:dark){:root{--bg:#0f1114;--fg:#d9dde3;--dim:#8d96a3;--line:#262b32;--bad:#ff8a80}}
body{margin:0;background:var(--bg);color:var(--fg);font:16px/1.5 -apple-system,system-ui,sans-serif}
main{max-width:900px;margin:0 auto;padding:20px 16px 48px}
h1{font-size:22px;margin:0 0 8px}h2{font-size:17px;margin:0 0 4px}
section{border-top:1px solid var(--line);padding:18px 0}
audio,video{width:100%;display:block;margin:2px 0 8px}video{background:#000}
.label{margin:10px 0 0;font-size:13px;color:var(--dim)}.note{color:var(--dim);margin:4px 0}
.scroll{overflow-x:auto}table{border-collapse:collapse;font-size:13px}th,td{text-align:left;padding:3px 10px 3px 0;border-bottom:1px solid var(--line);white-space:nowrap}th{font-weight:500;color:var(--dim)}td.w{white-space:normal}
code{font-size:.9em}
</style></head><body><main>
<h1>Serenity: the cut, scored on the audio engine</h1>
<p>The 28.5 s cut (<code>${esc(name)}.mp4</code>): the film to 10.625 s, four close-ups, the film from 10.625 s. Film stretches use the opening's engine chamber (${esc(path.basename(rep.chamber))}) mixed with the film's other stems at the matched loudness of the opening page, mapped through <code>timeline.json</code>. The inserts have one engine scene of the cabin heard from inside (<code>interior.loft</code>). <b>Nobody has listened to this yet.</b> The cockpit's lever cues are estimates from frames that are being redone.</p>
<section><h2>The scored cut</h2>
<video controls playsinline preload="metadata" src="media/${name}-scored.mp4"></video>
<p class="label">The same with the bright shell as the chamber</p>
<video controls playsinline preload="metadata" src="media/${name}-scored-bright.mp4"></video>
<p class="label">The placeholder score (${name}-sound.mp4), for comparison</p>
<video controls playsinline preload="metadata" src="media/${name}-sound.mp4"></video>
<p class="label">The interior stem alone (peak set to −1 dBFS; it has no level of its own). Clock 0 is 0.5 s in; hull tone throughout, the lamp at 4.4 to 6.8 s, the lever at 9.3 to 9.8 s.</p>
<audio controls preload="none" src="media/interior-stem.wav"></audio></section>
<section><h2>The timeline</h2><p class="note"><code>cut/timeline.json</code>; frames are relative to each segment. Change one number and run <code>score.js</code>.</p>
<div class="scroll"><table><tr><th>segment</th><th>starts</th><th>frames</th><th>cues</th></tr>
${d.segs.map(s => `<tr><td>${esc(s.name)}</td><td>${n(s.start / d.fps, 3)} s</td><td>${s.frames}</td><td class="w">${cues(s)}</td></tr>`).join('\n')}</table></div>
<p class="note">Interior gain ${n(rep.interior_gain_db, 2)} dB (insert span ${n(rep.insert_span_lufs, 1)} LUFS, ${n(rep.opening_0_5_lufs - rep.insert_span_lufs, 1)} LU under the opening's ${n(rep.opening_0_5_lufs, 1)}); chamber gain ${n(rep.chamber_gain_db, 2)} dB; peak ${n(20 * Math.log10(rep.peak), 2)} dBFS.</p></section>
<section><h2>Meters per segment</h2><div class="scroll"><table><tr><th>segment</th><th>LUFS</th><th>rms dBFS</th><th>true peak dBTP</th><th>samples at full scale</th></tr>
${seg.map(s => `<tr><td>${esc(s.name)}</td><td>${n(s.lufs)}</td><td>${n(s.rms_dbfs)}</td><td>${n(s.true_peak_dbtp)}</td><td>${s.full_scale_samples}</td></tr>`).join('\n')}</table></div></section>
<section><h2>Cues against the sound</h2><div class="scroll"><table><tr><th>cue</th><th>cue time s</th><th>scene event − cue, ms</th><th>audio onset − cue, ms</th><th>frames</th></tr>
${chk.lamp_and_lever_events.map(r => `<tr><td>${esc(r.cue)}</td><td>${n(r.cue_t, 4)}</td><td>${n(r.event_minus_cue_ms, 3)}</td><td>${n(r.audio_minus_cue_ms)}</td><td>${n(r.audio_minus_cue_frames, 2)}</td></tr>`).join('\n')}</table></div>
<p class="note">Launch: the loudest 100 ms of the film's mix is at film ${n(chk.launch.film_time_reference_peak_film_s, 2)} s, which the timeline puts at ${n(chk.launch.expected_t, 2)} s; measured ${n(chk.launch.measured_t, 2)} s (${n(chk.launch.error_frames, 1)} frames). Film 13.0 s is at ${n(chk.launch.timeline_film_13_s_at, 2)} s.</p>
<div class="scroll"><table><tr><th>cut</th><th>t s</th><th>clicks found within 10 ms</th><th>detector sees a 0.005 step</th></tr>
${chk.cuts.map(c => `<tr><td>${esc(c.name)}</td><td>${c.t}</td><td>${c.groups_within_10ms.length}</td><td>${c['control_step_0.005_found']}</td></tr>`).join('\n')}</table></div>
${proof ? `<p class="note">Moving the catch from frame ${proof.catch_frame[0]} to ${proof.catch_frame[1]} in a copy of the timeline and running <code>verify.js --moved</code>: the scene's catch event moved ${n(proof.event_moved_frames, 2)} frames and the audio onset ${n(proof.audio_moved_frames, 2)} frames (${n(proof.audio_onset_t[0], 4)} s to ${n(proof.audio_onset_t[1], 4)} s). No code was edited.</p>` : ''}</section>
<section><h2>Bodies: predicted and measured modes</h2><p class="note">Predicted from <code>plate_hz</code>, <code>shell_hz</code> and the free-bar formula f = (β<sub>n</sub>L)² / 2π · h c / (L² √12) (β<sub>n</sub>L = 4.730, 7.853, 10.996; c = 5048 m/s). Measured: loudest bin within 3 % in a Hann-windowed FFT of the stem (0.2 s, so the two lowest plate modes are smeared; the tube's 2091 Hz row found the plate's (3, 2) mode at 2152 Hz, which is louder).</p>
${modes.map(m => `<div class="scroll"><table><tr><th>${esc(m.name)}</th><th>predicted Hz</th><th>measured Hz</th><th>error</th></tr>${m.rows.map(r => `<tr><td></td><td>${n(r.predicted_hz)}</td><td>${n(r.measured_hz)}</td><td>${n(r.error_pct, 2)} %</td></tr>`).join('')}</table></div>`).join('\n')}</section>
</main></body></html>
`
fs.writeFileSync(path.join(OUT, 'index.html'), html)
console.log('wrote', path.join(OUT, 'index.html'))
