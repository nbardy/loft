#!/usr/bin/env node
// Check a scored cut. node verify.js [--timeline FILE] [--out DIR] [--moved]
//   Reads <out>/<picture>-scored.{wav,mp4,json} (score.js), measures it with meter.py (tools/audio_qa) and writes <out>/<picture>-checks.json.
//   --moved   moves the catch 6 frames later in a copy of the timeline (written under <out>/moved/), runs score.js on the copy (one
//             interior bake), and reports where the catch landed in each: one command, no code edit.
const fs = require('node:fs'), path = require('node:path'), os = require('node:os')
const {execFileSync, spawnSync} = require('node:child_process')
const T = require('./timeline.js'), score = require('./score.js'), driver = require('./driver.js')

const HERE = __dirname, RATE = 48000

// What the verification needs to know about a timeline: the cues as cut-time seconds.
function cuesOf(d) {
  const ins = d.segs.slice(d.first, d.last + 1), base = d.insert0 / d.fps, at = (s, f) => base + d.clock(s, f), out = {onsets: [], marks: []}
  for (const s of ins) {
    if (s.catch !== undefined) {
      ;(s.false_starts ?? []).forEach(([a, b], i) => {
        out.onsets.push({name: `false start ${i + 1} on (frame ${a})`, t: at(s, a), lo: 1000, hi: 9000, frame: a, seg: s.name})
        out.marks.push({name: `false start ${i + 1} off (frame ${b})`, t: at(s, b)})
      })
      out.onsets.push({name: `catch (frame ${s.catch})`, t: at(s, s.catch), lo: 1000, hi: 9000, frame: s.catch, seg: s.name})
    }
    if (s.lever_stop !== undefined) out.onsets.push({name: `lever stop (frame ${s.lever_stop})`, t: at(s, s.lever_stop), lo: 900, hi: 1100, frame: s.lever_stop, seg: s.name})
  }
  return out
}

function events(file) { // bake.js events(): AudioEvents rows of 16 words; kind 1 = impact
  const words = new Uint32Array(new Float32Array(JSON.parse(fs.readFileSync(file))).buffer), rows = new Float32Array(words.buffer), out = []
  for (let r = 0; r * 16 < words.length; r++) if ((words[r * 16 + 13] & 255) === 1) out.push({t: rows[r * 16 + 3], J: rows[r * 16 + 7], pos: [rows[r * 16], rows[r * 16 + 1], rows[r * 16 + 2]]})
  return out
}

function measure(o) {
  const d = T.load(o.timeline), rep = JSON.parse(fs.readFileSync(path.join(o.out, path.basename(d.tl.picture).replace(/\.mp4$/, '') + '-scored.json')))
  const cues = cuesOf(d), spf = RATE / d.fps
  const spec = {segments: d.segs.map(s => ({name: s.name, a: s.start / d.fps, b: s.end / d.fps})),
    cuts: d.segs.slice(1).map((s, i) => ({name: `${d.segs[i].name} | ${s.name}`, t: s.start / d.fps})), onsets: cues.onsets,
    launch: {a: d.cutOfFilm(12.5), b: d.cutOfFilm(15)}}
  const specFile = path.join(os.tmpdir(), `cut-spec-${process.pid}.json`)
  fs.writeFileSync(specFile, JSON.stringify(spec))
  const r = spawnSync('uv', ['run', '--quiet', '--script', path.join(HERE, 'meter.py'), rep.wav, specFile], {encoding: 'utf8', maxBuffer: 1 << 26})
  if (r.status !== 0) throw Error('meter.py failed:\n' + r.stderr)
  const m = JSON.parse(r.stdout)
  // The scene's own log: every strike's time against its cue.
  const log = events(rep.interior_stem.replace(/\.wav32f$/, '-events.json')).map(e => ({...e, cut_t: e.t + d.insert0 / d.fps}))
  const near = t => log.reduce((b, e) => Math.abs(e.cut_t - t) < Math.abs(b.cut_t - t) ? e : b)
  const rows = [...cues.onsets, ...cues.marks].map(c => {
    const e = near(c.t), on = m.onsets.find(x => x.name === c.name)
    return {cue: c.name, cue_t: c.t, event_t: e.cut_t, event_minus_cue_ms: 1000 * (e.cut_t - c.t), audio_onset_t: on?.audio_t ?? null,
      audio_minus_cue_ms: on?.audio_t != null ? 1000 * (on.audio_t - c.t) : null, audio_minus_cue_frames: on?.audio_t != null ? (on.audio_t - c.t) * d.fps : null}
  })
  const launchExpected = d.cutOfFilm(rep.launch_ref_film_s)
  const checks = {
    duration: {wav_samples: m.samples, picture_samples: Math.round(Number(execFileSync('ffprobe', ['-v', 'error', '-show_entries', 'format=duration', '-of', 'csv=p=0', rep.picture]).toString()) * RATE),
      mp4_audio_s: Number(execFileSync('ffprobe', ['-v', 'error', '-select_streams', 'a:0', '-show_entries', 'stream=duration', '-of', 'csv=p=0', rep.mp4]).toString())},
    segments: m.segments, cuts: m.cuts, lamp_and_lever_events: rows,
    launch: {measured_t: m.launch.t, expected_t: launchExpected, timeline_film_13_s_at: d.cutOfFilm(d.tl.launch_film_s), film_time_reference_peak_film_s: rep.launch_ref_film_s,
      error_frames: (m.launch.t - launchExpected) * d.fps},
    insert_span_lufs: rep.insert_span_lufs, opening_0_5_lufs: rep.opening_0_5_lufs, interior_gain_db: rep.interior_gain_db, peak: rep.peak}
  fs.writeFileSync(path.join(o.out, path.basename(d.tl.picture).replace(/\.mp4$/, '') + '-checks.json'), JSON.stringify(checks, null, 2))
  return {d, checks, rows}
}

const a = process.argv.slice(2), o = {timeline: path.join(HERE, 'timeline.json'), out: path.join(os.homedir(), 'git/loft/out/serenity-studies/baseline/clips')}
for (let i = 0; i < a.length; i++) {
  if (a[i] === '--timeline') o.timeline = path.resolve(a[++i])
  else if (a[i] === '--out') o.out = path.resolve(a[++i])
  else if (a[i] === '--moved') o.moved = true
  else throw Error(`unknown argument ${a[i]}`)
}
const {checks, rows} = measure(o)
console.log(JSON.stringify({duration: checks.duration, launch: checks.launch, insert_span_lufs: checks.insert_span_lufs, opening_0_5_lufs: checks.opening_0_5_lufs}, null, 1))
console.table(rows.map(r => ({cue: r.cue, cue_t: r.cue_t.toFixed(4), event_ms: r.event_minus_cue_ms.toFixed(3), audio_ms: r.audio_minus_cue_ms?.toFixed(1), audio_frames: r.audio_minus_cue_frames?.toFixed(2)})))
console.table(checks.segments.map(s => ({segment: s.name, lufs: s.lufs?.toFixed(1), rms_dbfs: s.rms_dbfs.toFixed(1), true_peak: s.true_peak_dbtp.toFixed(1), full_scale: s.full_scale_samples})))
console.table(checks.cuts.map(c => ({cut: c.name, t: c.t, groups_in_window: c.groups_in_window, within_10ms: c.groups_within_10ms.length, control_found: c['control_step_0.005_found']})))
if (o.moved) {
  const tl = JSON.parse(fs.readFileSync(o.timeline)), sign = tl.segments.find(s => s.catch !== undefined), was = sign.catch
  sign.catch = was + 6
  const dir = path.join(o.out, 'moved'), file = path.join(dir, 'timeline-catch-moved.json')
  fs.mkdirSync(dir, {recursive: true}); fs.writeFileSync(file, JSON.stringify(tl, null, 2))
  score.build({timeline: file, out: dir})
  const moved = measure({timeline: file, out: dir}), pick = r => r.find(x => x.cue.startsWith('catch'))
  const before = pick(rows), after = pick(moved.rows)
  const proof = {catch_frame: [was, sign.catch], event_t: [before.event_t, after.event_t], event_moved_frames: (after.event_t - before.event_t) * 24,
    audio_onset_t: [before.audio_onset_t, after.audio_onset_t], audio_moved_frames: (after.audio_onset_t - before.audio_onset_t) * 24}
  fs.writeFileSync(path.join(dir, 'moved-proof.json'), JSON.stringify(proof, null, 2))
  console.log(JSON.stringify(proof, null, 1))
}
