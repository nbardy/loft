// timeline.json -> everything the scene and the assembly need. No time lives anywhere else (README.md has the format).
const fs = require('node:fs'), path = require('node:path')

const KIND = {LEVEL: 1, LAMP: 2, CLICK: 3, LEVER: 4, STOP: 6} // interior.wgsl, Cues rows
const need = (cond, msg) => { if (!cond) throw Error('timeline: ' + msg) }

function load(file) {
  const tl = JSON.parse(fs.readFileSync(file, 'utf8')), fps = tl.fps
  need(fps > 0 && Array.isArray(tl.segments), 'fps and segments are required')
  let at = 0
  const segs = tl.segments.map(s => {
    need(Number.isInteger(s.frames) && s.frames > 0, `${s.name}: frames`)
    const o = {...s, kind: s.from === undefined ? 'insert' : 'film', start: at, end: at + s.frames}
    at += s.frames
    if (o.kind === 'film') need(Math.abs((s.to - s.from) * fps - s.frames) < 1e-6, `${s.name}: to - from is not frames / fps`)
    return o
  })
  const first = segs.findIndex(s => s.kind === 'insert'), last = segs.length - 1 - [...segs].reverse().findIndex(s => s.kind === 'insert')
  need(first > 0 && last < segs.length - 1, 'inserts must sit between two film segments')
  need(segs.slice(first, last + 1).every(s => s.kind === 'insert'), 'inserts must be contiguous')
  need(segs[first - 1].to === segs[last + 1].from, 'film-a must end where film-b begins')
  const d = {tl, fps, segs, total: at, first, last, insert0: segs[first].start, insertEnd: segs[last].end,
    cutFilm: segs[first - 1].to, seconds: f => f / fps}
  // Frame f of segment s as seconds on the interior clock (0 = the first insert frame).
  d.clock = (s, f) => (s.start + f - d.insert0) / fps
  // Cut time of a film time that lies in a film segment.
  d.cutOfFilm = ft => {
    const s = segs.find(x => x.kind === 'film' && ft >= x.from - 1e-9 && ft <= x.to + 1e-9)
    need(s, `film time ${ft} is not in a film segment`)
    return s.start / fps + (ft - s.from)
  }
  // Film time held during inserts, and after the picture's last film segment.
  d.filmTime = t => {
    let held = 0
    for (const s of segs) {
      if (t < s.start / fps) break
      held = s.kind === 'film' ? Math.min(s.to, s.from + (t - s.start / fps)) : held
    }
    return held
  }
  d.spanS = (d.insertEnd - d.insert0) / fps
  d.bakeS = d.spanS + tl.interior_tail_s
  return d
}

// Geometry for the microphones is read from interior.loft (`fn plate_c() -> v3 { [..] }`), so the scene is its only copy.
function bodies(loftText) {
  const out = {}
  for (const m of loftText.matchAll(/fn (\w+)_c\(\) -> v3 \{ \[([^\]]+)\] \}/g)) out[m[1]] = m[2].split(',').map(Number)
  need(out.plate && out.tube && out.lever, 'interior.loft has no plate_c, tube_c, lever_c')
  return out
}

// The Cues table: row 0 = [rows, 0, 0, 0]; then rows [kind, t, a, b]. Rows of a kind are in time order.
function cues(d) {
  const {tl, segs} = d, rows = []
  const R = tl.level_ramp_s, ramp = tl.lamp.ramp_ms / 1000
  // LEVEL: a knot pair across each insert boundary, so the tone steps by a ramp, not an edge.
  const lin = db => 10 ** (db / 20), ins = segs.slice(d.first, d.last + 1)
  need(ins.every(s => typeof s.interior_db === 'number'), 'every insert needs interior_db')
  rows.push([KIND.LEVEL, 0, lin(ins[0].interior_db), 0])
  for (let k = 1; k < ins.length; k++) {
    const t = d.clock(ins[k], 0)
    rows.push([KIND.LEVEL, t - R / 2, lin(ins[k - 1].interior_db), 0], [KIND.LEVEL, t + R / 2, lin(ins[k].interior_db), 0])
  }
  for (const s of ins) {
    const T = f => d.clock(s, f), L = tl.lamp
    if (s.catch !== undefined) {
      const fs_ = s.false_starts ?? []
      need(fs_.every(([a, b], i) => a < b && (i === 0 || fs_[i - 1][1] < a) && b < s.catch), `${s.name}: false starts must be ordered and end before the catch`)
      need(s.catch < s.warm_until && s.warm_until < s.white_by && s.white_by <= s.frames, `${s.name}: catch < warm_until < white_by <= frames`)
      for (const [a, b] of fs_) {
        rows.push([KIND.LAMP, T(a), 0, 0], [KIND.LAMP, T(a) + ramp, L.false_start_x, L.false_start_x],
                  [KIND.LAMP, T(b), L.false_start_x, L.false_start_x], [KIND.LAMP, T(b) + ramp, 0, 0])
        rows.push([KIND.CLICK, T(a), ...L.false_start_clicks], [KIND.CLICK, T(b), ...L.false_start_clicks])
      }
      rows.push([KIND.LAMP, T(s.catch), 0, 0], [KIND.LAMP, T(s.catch) + ramp, L.warm, L.warm], [KIND.LAMP, T(s.warm_until), L.warm, L.warm],
                [KIND.LAMP, T(s.white_by), L.faint_hum, L.faint_buzz], [KIND.LAMP, T(s.frames), L.faint_hum, L.faint_buzz],
                [KIND.LAMP, T(s.frames) + 0.03, 0, 0])
      rows.push([KIND.CLICK, T(s.catch), ...L.catch_click])
    }
    if (s.lever_start !== undefined) {
      need(s.lever_start < s.lever_stop && s.lever_stop <= s.frames && s.detents >= 0, `${s.name}: lever_start < lever_stop <= frames`)
      rows.push([KIND.LEVER, T(s.lever_start), T(s.lever_stop), s.detents], [KIND.STOP, T(s.lever_stop), ...tl.lever.stop_weights])
    }
  }
  // Time order within a kind (the scene's knots() relies on it); a stable sort keeps same-time rows in the order written.
  rows.sort((p, q) => p[0] - q[0] || p[1] - q[1])
  for (let k = 1; k < rows.length; k++) if (rows[k][0] === rows[k - 1][0] && [1, 2].includes(rows[k][0]))
    need(rows[k][1] >= rows[k - 1][1], 'knots out of order')
  need(rows.length <= 63, 'at most 63 cue rows')
  const out = new Float32Array(64 * 4)
  out.set([rows.length, 0, 0, 0], 0)
  rows.forEach((r, i) => out.set(r, 4 * (i + 1)))
  return {table: out, rows}
}

// CameraTrack rows (20 floats each) for ticks 0..cap-1 at 96 Hz: one fixed microphone per insert, held before the first and after the last.
function camera(d, geometry, cap) {
  const cam = new Float32Array(cap * 20), sub = (a, b) => a.map((v, i) => v - b[i]), norm = v => { const n = Math.hypot(...v); return v.map(x => x / n) }
  const cross = (a, b) => [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
  const mics = d.segs.slice(d.first, d.last + 1).map(s => {
    const m = s.mic
    need(m, `${s.name}: mic`)
    if (m.near) {
      need(geometry[m.near], `${s.name}: mic near ${m.near}`)
      const body = geometry[m.near], from = norm(m.from), eye = body.map((v, i) => v + m.m * from[i])
      return {s, eye, fwd: norm(sub(body, eye))}
    }
    return {s, eye: m.at, fwd: norm(m.facing)}
  })
  for (let k = 0; k < cap; k++) {
    const t = k / 96, mic = [...mics].reverse().find(x => t >= d.clock(x.s, 0) - 1e-9) ?? mics[0], up = [0, 0, 1], right = norm(cross(mic.fwd, up))
    cam.set([...mic.eye, t, ...mic.fwd, 0, ...right, 1, ...up, 0, 0, 0, 0, 343], k * 20)
  }
  return cam
}

module.exports = {load, bodies, cues, camera, KIND}
